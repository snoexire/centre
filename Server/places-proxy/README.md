# Centre Places proxy

This Cloudflare Worker makes worldwide Nearby Search requests for Centre. The Google key stays in Cloudflare. The iOS app will use the Worker URL in brief 2.

Send `POST /v1/nearby` with a random UUID in `X-Centre-Install` and a JSON body under 1,024 bytes. Latitude and longitude must be finite and within ±90° and ±180° respectively. The Worker clamps the radius to 25–100 metres.

- A successful lookup returns HTTP 200 with `source: "google"` and up to twenty places, nearest first. Each has `id`, `name`, `type`, `lat`, `lng` and `distance` in metres.
- HTTP 200 with `source: "apple"` tells the app to use Apple Maps silently. The reason is `month_limit`, `day_limit`, `device_limit`, `ip_limit` or `google_error`. Missing secrets and storage failures also use `google_error`.
- Invalid input gets HTTP 400 with `{"error":"bad_request"}`. Other methods and paths get 404.

## Test locally

Use Node.js 24 with npm. From the repository root, run

```sh
cd Server/places-proxy
npm install
npm test
```

The test script generates runtime types in `.wrangler/`, runs strict TypeScript checks and uses Cloudflare's Workers Vitest pool with local SQLite storage and a mocked Google fetch. No account or secrets are needed. The pinned pool package prints a deprecation warning. The npm overrides apply security fixes to its existing transitive dependencies.

For a local smoke test, start with the empty example on a fresh checkout.

```sh
cp -n .dev.vars.example .dev.vars
npx wrangler dev
```

In a second terminal, run

```sh
curl -i http://localhost:8787/v1/nearby \
  -H 'Content-Type: application/json' \
  -H 'X-Centre-Install: ad000000-1234-4abc-8811-0123456789ab' \
  --data '{"lat":-33.87,"lng":151.21,"radius":50}'
```

With empty secrets the response is HTTP 200 and `{"source":"apple","reason":"google_error"}`. Leave the secrets empty locally. Local storage has its own counters, so a live key here would spend from the same Google allowance outside the production count.

## Set up production

1. Create a Google Cloud project, enable billing and enable **Places API (New)** only. Create an API key restricted to that API. In Google Maps Platform → Quotas, select the **Nearby Search requests per day** quota and set it to **170**. Verify the daily unit. [Google's quota guide](https://developers.google.com/maps/documentation/places/web-service/usage-and-billing) also describes per-minute limits.
2. Create a free Cloudflare account. From this directory, run `npx wrangler login`.
3. Run `npx wrangler secret put GOOGLE_PLACES_KEY` and paste the restricted key at the prompt. Run `npx wrangler secret put HASH_SALT` and enter a long, random string. Keep both values out of source control.
4. Run `npm run deploy`. Save the resulting Worker URL for the app in brief 2.

## Limits and privacy

One SQLite-backed Durable Object named `global` checks all four counters and increments them together. Refused requests change none. Each admitted request makes a single Google attempt with a five-second timeout. Even a failed attempt consumes its reservation.

| Setting | Default | Resets at midnight |
| --- | ---: | --- |
| `MONTH_LIMIT` | 5,000 | First day of each Pacific month |
| `DAY_LIMIT` | 170 | Pacific time |
| `DEVICE_DAY_LIMIT` | 20 | Hong Kong time |
| `IP_DAY_LIMIT` | 60 | Hong Kong time |

Pacific time uses `America/Los_Angeles` with daylight saving. At 00:30 in Hong Kong on the first, the global counters still belong to the previous Pacific month.

**Protect the monthly allowance.** [Nearby Search Pro includes 5,000 free events per month](https://developers.google.com/maps/billing-and-pricing/pricing). [Google shares that allowance across projects on the billing account and resets it on Pacific time](https://developers.google.com/maps/billing-and-pricing/overview). Reserve the full allowance for this Worker or lower `MONTH_LIMIT` to the remaining amount. Keep the same production object and its storage across deployments. A [daily quota](https://developers.google.com/maps/billing-and-pricing/manage-costs) of 170 alone permits 5,270 calls in 31 days.

The Worker sends only coordinates and radius from the client, requests English results without a region restriction and selects only ID, display name, primary type and location. It logs no request data and caches no results. The object receives salted SHA-256 hashes of the lowercase UUID and connecting IP. It stores only dated counters. A daily alarm removes day keys older than two days and month keys older than two months.

[Workers Free](https://developers.cloudflare.com/workers/platform/limits/) allows 100,000 requests per day and 10 ms CPU per invocation. [Durable Objects Free](https://developers.cloudflare.com/durable-objects/platform/pricing/) allows 100,000 requests, 5 million SQLite rows read and 100,000 rows written per day. Alarm invocations count as requests. Refused lookups still use Cloudflare capacity. If Cloudflare rejects traffic before the Worker runs, the app may receive a platform error instead of the Apple response.
