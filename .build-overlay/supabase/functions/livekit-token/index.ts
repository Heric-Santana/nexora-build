const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
};

const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), {
  status,
  headers: { ...corsHeaders, "Content-Type": "application/json" },
});

const base64url = (bytes: Uint8Array) => {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replaceAll("=", "");
};

const encodeJson = (value: unknown) => base64url(new TextEncoder().encode(JSON.stringify(value)));

async function signJwt(payload: Record<string, unknown>, secret: string) {
  const header = encodeJson({ alg: "HS256", typ: "JWT" });
  const body = encodeJson(payload);
  const data = `${header}.${body}`;
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, new TextEncoder().encode(data));
  return `${data}.${base64url(new Uint8Array(signature))}`;
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);

  const authorization = req.headers.get("Authorization");
  if (!authorization) return json({ error: "unauthorized" }, 401);

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const livekitUrl = Deno.env.get("LIVEKIT_URL");
  const apiKey = Deno.env.get("LIVEKIT_API_KEY");
  const apiSecret = Deno.env.get("LIVEKIT_API_SECRET");
  if (!supabaseUrl || !anonKey) return json({ error: "supabase_not_configured" }, 503);
  if (!livekitUrl || !apiKey || !apiSecret) return json({ error: "livekit_not_configured" }, 503);

  let callId: string;
  try {
    const body = await req.json();
    callId = String(body.call_id ?? "");
  } catch {
    return json({ error: "invalid_body" }, 400);
  }
  if (!/^[0-9a-f-]{36}$/i.test(callId)) return json({ error: "invalid_call_id" }, 400);

  const commonHeaders = { apikey: anonKey, Authorization: authorization };
  const [userResponse, callResponse] = await Promise.all([
    fetch(`${supabaseUrl}/auth/v1/user`, { headers: commonHeaders }),
    fetch(`${supabaseUrl}/rest/v1/calls?id=eq.${encodeURIComponent(callId)}&select=id,caller_id,callee_id,status`, {
      headers: commonHeaders,
    }),
  ]);
  if (!userResponse.ok) return json({ error: "unauthorized" }, 401);
  if (!callResponse.ok) return json({ error: "call_lookup_failed" }, 502);

  const user = await userResponse.json();
  const calls = await callResponse.json();
  const call = calls[0];
  if (!call || ![call.caller_id, call.callee_id].includes(user.id)) {
    return json({ error: "call_not_found" }, 404);
  }
  if (!["ringing", "active"].includes(call.status)) return json({ error: "call_closed" }, 409);

  const now = Math.floor(Date.now() / 1000);
  const token = await signJwt({
    iss: apiKey,
    sub: user.id,
    nbf: now - 5,
    exp: now + 3600,
    video: {
      roomJoin: true,
      room: `nexora-${call.id}`,
      canPublish: true,
      canSubscribe: true,
    },
  }, apiSecret);

  return json({ url: livekitUrl, token });
});
