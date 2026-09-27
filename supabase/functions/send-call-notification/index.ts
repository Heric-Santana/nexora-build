import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.57.4";

type ServiceAccount = {
  client_email: string;
  private_key: string;
  project_id: string;
  token_uri?: string;
};

const response = (body: unknown, status = 200) => new Response(
  JSON.stringify(body),
  { status, headers: { "Content-Type": "application/json" } },
);

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

const encodeJson = (value: unknown) => base64Url(new TextEncoder().encode(JSON.stringify(value)));

function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(body), (char) => char.charCodeAt(0));
}

async function createAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const tokenUri = account.token_uri ?? "https://oauth2.googleapis.com/token";
  const unsigned = `${encodeJson({ alg: "RS256", typ: "JWT" })}.${encodeJson({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: tokenUri,
    iat: now,
    exp: now + 3600,
  })}`;
  const key = await crypto.subtle.importKey(
    "pkcs8",
    pemBytes(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned));
  const oauth = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: `${unsigned}.${base64Url(new Uint8Array(signature))}`,
    }),
  });
  if (!oauth.ok) throw new Error(`oauth_${oauth.status}`);
  return (await oauth.json()).access_token;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return response({ error: "method_not_allowed" }, 405);
  const jwt = (req.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  const admin = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    { auth: { persistSession: false, autoRefreshToken: false } },
  );
  const { data: authData, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !authData.user) return response({ error: "unauthorized" }, 401);

  const body = await req.json().catch(() => ({}));
  const callId = String(body.call_id ?? "");
  const event = String(body.event ?? "");
  if (!/^[0-9a-f-]{36}$/i.test(callId) || !["ring", "ended"].includes(event)) {
    return response({ error: "invalid_payload" }, 400);
  }

  const { data: call } = await admin
    .from("calls")
    .select("id, caller_id, conversation_id, kind, status, conversations(kind,title)")
    .eq("id", callId)
    .maybeSingle();
  if (!call) return response({ error: "call_not_found" }, 404);

  const { data: participants } = await admin
    .from("call_participants")
    .select("user_id,status")
    .eq("call_id", callId);
  const requesterId = authData.user.id;
  const participantIds = (participants ?? []).map((item) => item.user_id as string);
  const isCaller = requesterId === call.caller_id;
  if (!isCaller && !participantIds.includes(requesterId)) {
    return response({ error: "forbidden" }, 403);
  }
  if (event === "ring" && (!isCaller || call.status !== "ringing")) {
    return response({ error: "forbidden" }, 403);
  }

  let targetIds = event === "ring"
    ? (participants ?? []).filter((item) => item.status === "ringing").map((item) => item.user_id as string)
    : [...participantIds, call.caller_id as string];
  targetIds = [...new Set(targetIds)].filter((id) => id !== requesterId);
  if (event === "ring" && targetIds.length) {
    const { data: blocked } = await admin
      .from("blocked_users")
      .select("blocker_id")
      .in("blocker_id", targetIds)
      .eq("blocked_id", call.caller_id);
    const blockedIds = new Set((blocked ?? []).map((item) => item.blocker_id as string));
    targetIds = targetIds.filter((id) => !blockedIds.has(id));
  }
  if (!targetIds.length) return response({ delivered: 0 });

  const [{ data: tokens }, { data: callerProfile }] = await Promise.all([
    admin.from("push_tokens").select("token,user_id").in("user_id", targetIds),
    admin.from("profiles").select("full_name,username").eq("id", call.caller_id).maybeSingle(),
  ]);
  if (!tokens?.length) return response({ delivered: 0 });

  const rawAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!rawAccount) return response({ error: "firebase_not_configured" }, 503);
  const account = JSON.parse(rawAccount) as ServiceAccount;
  const accessToken = await createAccessToken(account);
  const callerName = callerProfile?.full_name?.trim() ||
    (callerProfile?.username ? `@${callerProfile.username}` : "Contato Nexora");
  const conversation = call.conversations as { kind?: string; title?: string } | null;
  const displayName = conversation?.kind === "group" && conversation.title
    ? `${callerName} · ${conversation.title}`
    : callerName;
  const invalidTokens: string[] = [];
  let delivered = 0;

  await Promise.all(tokens.map(async ({ token }) => {
    const fcm = await fetch(
      `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
      {
        method: "POST",
        headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token,
            data: {
              type: event === "ring" ? "incoming_call" : "call_ended",
              call_id: call.id,
              conversation_id: call.conversation_id,
              caller_name: displayName,
              kind: call.kind,
            },
            android: {
              priority: "HIGH",
              ttl: event === "ring" ? "60s" : "0s",
              collapse_key: `call_${call.id}`,
            },
          },
        }),
      },
    );
    if (fcm.ok) delivered += 1;
    else {
      const errorText = await fcm.text();
      if (fcm.status === 404 || errorText.includes("UNREGISTERED")) invalidTokens.push(token);
    }
  }));

  if (invalidTokens.length) await admin.from("push_tokens").delete().in("token", invalidTokens);
  return response({ delivered });
});
