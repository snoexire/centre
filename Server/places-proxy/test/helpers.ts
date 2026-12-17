import { env } from "cloudflare:workers";
import { reset, runInDurableObject } from "cloudflare:test";
import { afterEach, beforeEach, vi } from "vitest";
import worker from "../src/index";

export const location = { lat: 22.3, lng: 114.17, radius: 60 };
export const id = "ad000000-1234-4abc-8811-0123456789ab";
export const ip = "192.0.2.17";
export const google = vi.fn<typeof fetch>();
export const limits = () => env.LIMITS.getByName("global");
export const snapshot = () => runInDurableObject(limits(), async (_, { storage }) =>
  Object.fromEntries(await storage.list<number>()));
export const seed = (counts: Record<string, number>) =>
  runInDurableObject(limits(), (_, { storage }) => storage.put(counts));

export function at(instant: string) {
  vi.spyOn(Date, "now").mockReturnValue(Date.parse(instant));
}

beforeEach(() => {
  at("2030-06-15T10:00:00Z");
  google.mockReset().mockImplementation(async () => Response.json({ places: [] }));
  vi.stubGlobal("fetch", google);
});

afterEach(async () => {
  vi.unstubAllGlobals();
  vi.restoreAllMocks();
  await reset();
});

interface Options {
  body?: string | ReadableStream<Uint8Array>;
  install?: string | null;
  address?: string;
  method?: string;
  path?: string;
}

export async function post({
  body = JSON.stringify(location), install = id, address = ip, method = "POST", path = "/v1/nearby",
}: Options = {}, bindings: Cloudflare.Env = env) {
  const headers = new Headers({ "Content-Type": "application/json", "CF-Connecting-IP": address });
  if (install !== null) headers.set("X-Centre-Install", install);
  const request = new Request("https://worker.test" + path, {
    method, headers, body: method === "GET" ? undefined : body,
  });
  return worker.fetch(request, bindings);
}

export async function lookup(options?: Options) {
  const response = await post(options);
  return response.json();
}
