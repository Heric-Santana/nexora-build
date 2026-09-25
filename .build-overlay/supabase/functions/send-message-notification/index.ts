import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "npm:@supabase/supabase-js@2.57.4";

type ServiceAccount = {
  client_email: string;
  private_key: string;
  token_uri?: string;
};

const jsonHeaders = { "Content-Type": "application/json" };

function base64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
}

function encodeJson(value: unknown): string {
  return base64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function pemBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----|-----END PRIVATE KEY-----|\s/g, "");
  return Uint8Array.from(atob(body), (char) => char.charCodeAt(0));
}

async function createAccessToken(account: ServiceAccount): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encodeJson({ alg: "RS256", typ: "JWT" })}.${encodeJson({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: account.token_uri ?? "https://oauth2.googleapis.com/token",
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
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  );
  const assertion = `${unsigned}.${base64Url(new Uint8Array(signature))}`;
  const response = await fetch(account.token_uri ?? "https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  if (!response.ok) throw new Error(`oauth_${response.status}`);
  const payload = await response.json();
  return payload.access_token;
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return new Response(JSON.stringify({ error: "method_not_allowed" }), {
      status: 405,
      headers: jsonHeaders,
    });
  }

  const authHeader = req.headers.get("Authorization") ?? "";
  const jwt = authHeader.replace(/^Bearer\s+/i, "");
  const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
  const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
  const admin = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: authData, error: authError } = await admin.auth.getUser(jwt);
  if (authError || !authData.user) {
    return new Response(JSON.stringify({ error: "unauthorized" }), {
      status: 401,
      headers: jsonHeaders,
    });
  }

  const body = await req.json().catch(() => ({}));
  const conversationId = String(body.conversation_id ?? "");
  if (!/^[0-9a-f-]{36}$/i.test(conversationId)) {
    return new Response(JSON.stringify({ error: "invalid_payload" }), {
      status: 400,
      headers: jsonHeaders,
    });
  }

  const senderId = authData.user.id;
  const { data: senderMembership } = await admin
    .from("conversation_members")
    .select("conversation_id")
    .eq("conversation_id", conversationId)
    .eq("user_id", senderId)
    .maybeSingle();
  if (!senderMembership) {
    return new Response(JSON.stringify({ error: "forbidden" }), {
      status: 403,
      headers: jsonHeaders,
    });
  }

  const { data: members } = await admin
    .from("conversation_members")
    .select("user_id, muted_until")
    .eq("conversation_id", conversationId)
    .neq("user_id", senderId);
  const now = Date.now();
  const recipientIds = (members ?? [])
    .filter((member) => !member.muted_until || new Date(member.muted_until).getTime() <= now)
    .map((member) => member.user_id);
  if (recipientIds.length === 0) {
    return new Response(JSON.stringify({ delivered: 0 }), { headers: jsonHeaders });
  }

  const { data: blocks } = await admin
    .from("blocked_users")
    .select("blocker_id")
    .eq("blocked_id", senderId)
    .in("blocker_id", recipientIds);
  const blocked = new Set((blocks ?? []).map((row) => row.blocker_id));
  const allowedRecipients = recipientIds.filter((id) => !blocked.has(id));
  const { data: tokens } = await admin
    .from("push_tokens")
    .select("token")
    .in("user_id", allowedRecipients);
  if (!tokens?.length) {
    return new Response(JSON.stringify({ delivered: 0 }), { headers: jsonHeaders });
  }

  const rawAccount = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!rawAccount) {
    return new Response(JSON.stringify({ error: "firebase_not_configured" }), {
      status: 503,
      headers: jsonHeaders,
    });
  }
  const accessToken = await createAccessToken(JSON.parse(rawAccount));
  let delivered = 0;
  const invalidTokens: string[] = [];
  await Promise.all(tokens.map(async ({ token }) => {
    const response = await fetch(
      "https://fcm.googleapis.com/v1/projects/nexora-43b43/messages:send",
      {
        method: "POST",
        headers: {
          Authorization: `Bearer ${accessToken}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          message: {
            token,
            notification: {
              title: "Nexora",
              body: "Você recebeu uma nova mensagem",
            },
            android: {
              priority: "high",
              notification: { channel_id: "nexora_messages", sound: "default" },
            },
          },
        }),
      },
    );
    if (response.ok) {
      delivered += 1;
      return;
    }
    const errorText = await response.text();
    if (response.status === 404 || errorText.includes("UNREGISTERED")) {
      invalidTokens.push(token);
    }
  }));

  if (invalidTokens.length > 0) {
    await admin.from("push_tokens").delete().in("token", invalidTokens);
  }
  return new Response(JSON.stringify({ delivered }), { headers: jsonHeaders });
});
