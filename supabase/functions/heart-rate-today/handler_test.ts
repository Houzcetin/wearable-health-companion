import { handler } from "./handler.ts";
import { assert, assertEquals } from "../_shared/test_helpers.ts";

const USER = "00000000-0000-4000-8000-000000000001";

interface Options {
  allowed?: boolean;
  consent?: boolean;
  status?: string;
  token?: () => Response;
  health?: () => Response;
}

/** Runs one request against stubbed Supabase and Google; returns the write calls too. */
async function run(options: Options = {}, headers: HeadersInit = { Authorization: "Bearer jwt" }) {
  const originalGet = Deno.env.get;
  const originalFetch = globalThis.fetch;
  const settings: Record<string, string> = {
    SUPABASE_URL: "https://example.test",
    SUPABASE_ANON_KEY: "synthetic-anon-key",
    SUPABASE_SERVICE_ROLE_KEY: "synthetic-service-key",
    GOOGLE_OAUTH_CLIENT_ID: "client",
    GOOGLE_OAUTH_CLIENT_SECRET: "secret",
  };
  const calls: string[] = [];
  const now = Date.now();
  Deno.env.get = (name) => settings[name];
  globalThis.fetch = (input, init) => {
    const url = new URL(String(input));
    const method = init?.method ?? "GET";
    calls.push(`${method} ${url.hostname}${url.pathname}`);
    const reply = (): Response => {
      if (url.hostname === "oauth2.googleapis.com") {
        return options.token?.() ?? Response.json({ access_token: "access", expires_in: 3600 });
      }
      if (url.hostname === "health.googleapis.com") {
        if (options.health) return options.health();
        return url.pathname.endsWith(":rollUp")
          ? Response.json({
            rollupDataPoints: [{
              startTime: new Date(now - 300000).toISOString(),
              endTime: new Date(now + 300000).toISOString(),
              heartRate: { beatsPerMinuteAvg: 70, beatsPerMinuteMin: 60, beatsPerMinuteMax: 80 },
            }],
          })
          : Response.json({
            dataPoints: [{
              heartRate: {
                sampleTime: { physicalTime: new Date(now - 60000).toISOString() },
                beatsPerMinute: "72",
              },
            }],
          });
      }
      if (url.pathname === "/auth/v1/user") return Response.json({ id: USER });
      if (url.pathname.endsWith("/try_start_heart_rate")) {
        assertEquals(JSON.parse(String(init?.body)), { p_user_id: USER });
        return Response.json(options.allowed ?? true);
      }
      if (url.pathname.endsWith("/profiles")) {
        return Response.json([{
          timezone: "UTC",
          health_consent_at: options.consent === false ? null : "2026-01-01T00:00:00Z",
        }]);
      }
      if (url.pathname.endsWith("/health_connections") && method === "GET") {
        return Response.json([{
          status: options.status ?? "active",
          health_user_id: "health-user",
          scopes: [],
        }]);
      }
      if (url.pathname.endsWith("/get_health_refresh_token")) return Response.json("refresh");
      return new Response(null, { status: 204 });
    };
    return Promise.resolve(reply());
  };
  try {
    const response = await handler(
      new Request("https://example.test/heart", { method: "POST", headers }),
    );
    return { status: response.status, body: await response.json(), calls };
  } finally {
    Deno.env.get = originalGet;
    globalThis.fetch = originalFetch;
  }
}

Deno.test("returns today's heart rate and writes nothing but the cooldown", async () => {
  const { status, body, calls } = await run();
  assertEquals(status, 200);
  assertEquals(body.latest.bpm, 72);
  const writes = calls.filter((call) => call.includes("example.test") && !call.startsWith("GET"));
  assertEquals(writes, [
    "POST example.test/rest/v1/rpc/try_start_heart_rate",
    "POST example.test/rest/v1/rpc/get_health_refresh_token",
  ]);
});

Deno.test("refuses a missing token and the cooldown before reaching Google", async () => {
  assertEquals((await run({}, {})).status, 401);
  const limited = await run({ allowed: false });
  assertEquals([limited.status, limited.body], [429, { error: "heart_rate_rate_limited" }]);
  assert(!limited.calls.some((call) => call.includes("googleapis")));
});

Deno.test("needs health consent and an active connection", async () => {
  const consent = await run({ consent: false });
  assertEquals([consent.status, consent.body], [409, { error: "health_consent_required" }]);
  assert(!consent.calls.some((call) => call.includes("get_health_refresh_token")));
  const inactive = await run({ status: "revoked" });
  assertEquals([inactive.status, inactive.body], [409, { error: "connection_inactive" }]);
});

Deno.test("maps Google failures, stores a rotated token and marks a revoked grant", async () => {
  const revoked = await run({
    token: () => Response.json({ error: "invalid_grant" }, { status: 400 }),
  });
  assertEquals([revoked.status, revoked.body], [409, { error: "connection_inactive" }]);
  assert(revoked.calls.includes("PATCH example.test/rest/v1/health_connections"));
  const denied = await run({ health: () => Response.json({ error: {} }, { status: 403 }) });
  assertEquals([denied.status, denied.body], [409, { error: "heart_rate_access" }]);
  const down = await run({ health: () => Response.json({ error: {} }, { status: 503 }) });
  assertEquals([down.status, down.body], [502, { error: "google_unavailable" }]);
  const rotated = await run({
    token: () => Response.json({ access_token: "a", expires_in: 3600, refresh_token: "new" }),
  });
  assertEquals(rotated.status, 200);
  assert(rotated.calls.includes("POST example.test/rest/v1/rpc/store_health_connection"));
});
