import { GoogleHealthClient } from "./google.ts";
import { heartRateWindows, newestSample, readHeartRateToday } from "./heart_rate.ts";
import { assert, assertEquals } from "./test_helpers.ts";

const at = (iso: string) => Date.parse(iso);
const window = (startTime: string, endTime: string, avg: number, min: number, max: number) => ({
  startTime,
  endTime,
  heartRate: { beatsPerMinuteAvg: avg, beatsPerMinuteMin: min, beatsPerMinuteMax: max },
});
const sample = (physicalTime: string, beatsPerMinute: unknown) => ({
  heartRate: { sampleTime: { physicalTime, utcOffset: "10800s" }, beatsPerMinute },
});

Deno.test("windows without readings and invalid values are skipped", () => {
  assertEquals(
    heartRateWindows({
      rollupDataPoints: [
        window("2026-12-23T08:10:00Z", "2026-12-23T08:20:00Z", 70.4, 61, 90),
        { startTime: "2026-12-23T08:20:00Z", endTime: "2026-12-23T08:30:00Z" },
        window("2026-12-23T08:00:00Z", "2026-12-23T08:10:00Z", 64, 60, 70),
        window("2026-12-23T08:30:00Z", "2026-12-23T08:40:00Z", 0, 0, 0),
        window("bad", "2026-12-23T08:40:00Z", 60, 60, 60),
        null,
      ],
    }).map((item) => item.average),
    [64, 70.4],
  );
  assertEquals(heartRateWindows({}), []);
});

Deno.test("the newest reading wins whatever the order, with int64 strings", () => {
  assertEquals(
    newestSample({
      dataPoints: [
        sample("2026-12-23T08:05:00Z", "71"),
        sample("2026-12-23T08:09:12Z", "74"),
        sample("2026-12-23T08:09:30Z", "0"),
        sample("2026-12-23T08:07:00Z", "72"),
        sample("bad", "90"),
      ],
    }),
    { at: at("2026-12-23T08:09:12Z"), bpm: 74 },
  );
  assertEquals(newestSample({ dataPoints: [sample("2026-12-23T08:00:00Z", "")] }), undefined);
});

Deno.test("today uses the profile time zone and the documented requests", async () => {
  const calls: { url: URL; body: unknown }[] = [];
  const fetcher: typeof fetch = (input, init) => {
    const url = new URL(String(input));
    calls.push({ url, body: init?.body ? JSON.parse(String(init.body)) : undefined });
    return Promise.resolve(Response.json(
      url.pathname.endsWith(":rollUp")
        ? {
          rollupDataPoints: [
            // 23:50 on the day before in Istanbul: not part of today.
            window("2026-12-22T20:50:00Z", "2026-12-22T21:00:00Z", 90, 40, 190),
            window("2026-12-22T21:00:00Z", "2026-12-22T21:10:00Z", 60, 52, 66),
            window("2026-12-23T08:00:00Z", "2026-12-23T08:10:00Z", 81, 70, 136),
          ],
        }
        : { dataPoints: [sample("2026-12-23T08:03:00Z", "72")] },
    ));
  };
  const result = await readHeartRateToday(
    new GoogleHealthClient("token", fetcher),
    "Europe/Istanbul",
    at("2026-12-23T08:05:00Z"),
  );
  assertEquals(result, {
    day_start: "2026-12-22T21:00:00.000Z",
    day_end: "2026-12-23T21:00:00.000Z",
    latest: { at: "2026-12-23T08:03:00.000Z", bpm: 72 },
    points: [
      { at: "2026-12-22T21:00:00.000Z", bpm: 60 },
      { at: "2026-12-23T08:00:00.000Z", bpm: 81 },
    ],
    low: 52,
    average: 71,
    high: 136,
  });
  assertEquals(calls[0].url.pathname, "/v4/users/me/dataTypes/heart-rate/dataPoints:rollUp");
  assertEquals(calls[0].body, {
    range: { startTime: "2026-12-21T21:00:00.000Z", endTime: "2026-12-23T08:05:00.000Z" },
    windowSize: "600s",
  });
  assertEquals(
    calls[1].url.searchParams.get("filter"),
    'heart_rate.sample_time.physical_time >= "2026-12-23T08:00:00.000Z" AND ' +
      'heart_rate.sample_time.physical_time < "2026-12-23T08:05:00.000Z"',
  );
});

Deno.test("no readings make one request; yesterday's reading is still the latest", async () => {
  let samples = 0;
  const health = (points: unknown[]) => ({
    heartRateRollUp: () => Promise.resolve({ rollupDataPoints: points }),
    heartRateSamples: () => {
      samples++;
      return Promise.resolve({ dataPoints: [sample("2026-12-22T22:03:00Z", "66")] });
    },
  });
  const now = at("2026-12-23T00:20:00Z");
  const empty = await readHeartRateToday(health([]), "UTC", now);
  assertEquals([empty.latest, empty.points, empty.low, empty.average], [null, [], null, null]);
  assertEquals(samples, 0);
  const old = await readHeartRateToday(
    health([window("2026-12-22T22:00:00Z", "2026-12-22T22:10:00Z", 66, 60, 70)]),
    "UTC",
    now,
  );
  assertEquals(old.latest, { at: "2026-12-22T22:03:00.000Z", bpm: 66 });
  assert(old.points.length === 0 && old.high === null);
});
