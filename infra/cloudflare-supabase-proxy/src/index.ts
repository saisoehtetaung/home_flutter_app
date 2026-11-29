/**
 * Reverse proxy for Supabase Auth / REST / Realtime / Storage / Functions.
 *
 * Clients call https://api.yourdomain.com/... and this Worker forwards to
 * https://YOUR_PROJECT_REF.supabase.co/... so traffic never hits a blocked
 * *.supabase.co hostname from the device.
 */

export interface Env {
  SUPABASE_URL: string;
  ALLOWED_ORIGINS?: string;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);

    if (url.pathname === "/__health") {
      return Response.json({ status: "ok", upstream: env.SUPABASE_URL });
    }

    if (request.method === "OPTIONS") {
      return handlePreflight(request, env);
    }

    if (request.headers.get("Upgrade")?.toLowerCase() === "websocket") {
      return handleWebSocket(request, env);
    }

    return handleHttp(request, env);
  },
};

async function handleHttp(request: Request, env: Env): Promise<Response> {
  const incoming = new URL(request.url);
  const upstreamBase = new URL(env.SUPABASE_URL);
  const upstream = new URL(incoming.pathname + incoming.search, upstreamBase);

  const headers = new Headers(request.headers);
  headers.set("Host", upstreamBase.hostname);
  stripCloudflareHeaders(headers);

  const init: RequestInit = {
    method: request.method,
    headers,
    redirect: "manual",
  };
  if (request.method !== "GET" && request.method !== "HEAD") {
    init.body = request.body;
    // @ts-expect-error duplex is required for streaming request bodies in CF Workers
    init.duplex = "half";
  }

  const upstreamResponse = await fetch(upstream.toString(), init);
  const responseHeaders = new Headers(upstreamResponse.headers);
  addCorsHeaders(responseHeaders, request, env);
  responseHeaders.set("X-Proxied-By", "home-supabase-proxy");

  const location = responseHeaders.get("Location");
  if (location?.includes(upstreamBase.hostname)) {
    responseHeaders.set(
      "Location",
      location.replace(upstreamBase.hostname, incoming.hostname),
    );
  }

  return new Response(upstreamResponse.body, {
    status: upstreamResponse.status,
    statusText: upstreamResponse.statusText,
    headers: responseHeaders,
  });
}

async function handleWebSocket(request: Request, env: Env): Promise<Response> {
  const incoming = new URL(request.url);
  const upstreamBase = new URL(env.SUPABASE_URL);
  const upstream = new URL(incoming.pathname + incoming.search, upstreamBase);
  upstream.protocol = upstream.protocol === "https:" ? "wss:" : "ws:";

  const headers = new Headers(request.headers);
  headers.set("Host", upstreamBase.hostname);
  stripCloudflareHeaders(headers);

  return fetch(upstream.toString(), {
    headers,
    // Cloudflare Workers WebSocket proxying: pass through the upgrade.
  } as RequestInit);
}

function handlePreflight(request: Request, env: Env): Response {
  const headers = new Headers();
  addCorsHeaders(headers, request, env);
  headers.set("Access-Control-Allow-Methods", "GET,HEAD,POST,PUT,PATCH,DELETE,OPTIONS");
  headers.set(
    "Access-Control-Allow-Headers",
    request.headers.get("Access-Control-Request-Headers") ?? "*",
  );
  headers.set("Access-Control-Max-Age", "86400");
  return new Response(null, { status: 204, headers });
}

function addCorsHeaders(headers: Headers, request: Request, env: Env): void {
  const origin = request.headers.get("Origin");
  if (!origin) {
    return;
  }
  const allowed = (env.ALLOWED_ORIGINS ?? "")
    .split(",")
    .map((value) => value.trim())
    .filter(Boolean);

  if (allowed.length === 0 || allowed.includes("*") || allowed.includes(origin)) {
    headers.set("Access-Control-Allow-Origin", allowed.includes("*") ? "*" : origin);
    headers.set("Vary", "Origin");
    headers.set("Access-Control-Allow-Credentials", "true");
  }
}

function stripCloudflareHeaders(headers: Headers): void {
  for (const key of [
    "cf-connecting-ip",
    "cf-ray",
    "cf-visitor",
    "cf-ipcountry",
    "cf-worker",
    "x-forwarded-proto",
    "x-real-ip",
  ]) {
    headers.delete(key);
  }
}
