import { inRange, searchNearby, type Nearby } from "./google";
export { Limits } from "./limits";

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const bodyLimit = 1024;

async function readNearby(request: Request): Promise<Nearby | null> {
  if (!request.body || Number(request.headers.get("Content-Length")) >= bodyLimit) return null;
  // Bound the actual bytes even if the caller omits Content-Length.
  const bytes = new Uint8Array(bodyLimit);
  let length = 0;
  for await (const chunk of request.body) {
    if (length + chunk.byteLength >= bodyLimit) return null;
    bytes.set(chunk, length);
    length += chunk.byteLength;
  }
  const json = new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(bytes.subarray(0, length));
  const { lat, lng, radius }: Record<string, unknown> = JSON.parse(json);
  if (!inRange(lat, 90) || !inRange(lng, 180)) return null;
  if (typeof radius !== "number" || !Number.isFinite(radius)) return null;
  return { lat, lng, radius: Math.max(25, Math.min(radius, 100)) };
}

async function hash(salt: string, value: string): Promise<string> {
  const input = new TextEncoder().encode(salt + value);
  const digest = await crypto.subtle.digest("SHA-256", input);
  return Array.from(new Uint8Array(digest), byte => byte.toString(16).padStart(2, "0")).join("");
}

function json(body: unknown, status = 200): Response {
  return Response.json(body, { status, headers: { "Cache-Control": "no-store" } });
}

export default {
  async fetch(request: Request, env: Cloudflare.Env) {
    if (request.method !== "POST" || new URL(request.url).pathname !== "/v1/nearby") {
      return new Response(null, { status: 404 });
    }
    const install = request.headers.get("X-Centre-Install")?.toLowerCase();
    const nearby = install && uuid.test(install) ? await readNearby(request).catch(() => null) : null;
    if (!nearby || !install) return json({ error: "bad_request" }, 400);

    const { GOOGLE_PLACES_KEY: key, HASH_SALT: salt } = env;
    const fallback = { source: "apple", reason: "google_error" };
    if (!key?.trim() || !salt?.trim()) return json(fallback);

    try {
      const [deviceHash, ipHash] = await Promise.all([
        hash(salt, install),
        hash(salt, request.headers.get("CF-Connecting-IP") ?? ""),
      ]);
      const reason = await env.LIMITS.getByName("global").reserve(deviceHash, ipHash);
      if (reason) return json({ source: "apple", reason });
      const { places, total } = await searchNearby(nearby, key);
      return json({ source: "google", places, total });
    } catch {
      // A failed reservation must never allow a lookup. Never log request data.
      return json(fallback);
    }
  },
} satisfies ExportedHandler<Cloudflare.Env>;
