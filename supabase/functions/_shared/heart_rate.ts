import { addDays, dayBounds, localDate } from "./dates.ts";
import { type GoogleHealthClient, record } from "./google.ts";

export const WINDOW_SECONDS = 600;

export interface HeartRateToday {
  /** The user's local day, midnight to midnight, as UTC instants. */
  day_start: string;
  day_end: string;
  /** The newest single reading of today or yesterday. */
  latest: { at: string; bpm: number } | null;
  /** Ten-minute averages of today. Windows without readings are absent. */
  points: { at: string; bpm: number }[];
  /** Lowest and highest single readings of today, and the mean of [points]. */
  low: number | null;
  average: number | null;
  high: number | null;
}

interface Window {
  start: number;
  end: number;
  average: number;
  low: number;
  high: number;
}

function bpm(value: unknown): number | undefined {
  // int64 values arrive as strings, doubles as numbers.
  const number = typeof value === "string" && value.trim() ? Number(value) : value;
  return typeof number === "number" && number >= 1 && number <= 300 ? number : undefined;
}

export function heartRateWindows(payload: Record<string, unknown>): Window[] {
  const points = Array.isArray(payload.rollupDataPoints) ? payload.rollupDataPoints : [];
  const windows: Window[] = [];
  for (const item of points) {
    const point = record(item);
    const value = record(point.heartRate);
    const start = Date.parse(String(point.startTime));
    const end = Date.parse(String(point.endTime));
    const average = bpm(value.beatsPerMinuteAvg);
    if (!Number.isFinite(start) || !Number.isFinite(end) || average === undefined) continue;
    windows.push({
      start,
      end,
      average,
      low: bpm(value.beatsPerMinuteMin) ?? average,
      high: bpm(value.beatsPerMinuteMax) ?? average,
    });
  }
  return windows.sort((a, b) => a.start - b.start);
}

export function newestSample(
  payload: Record<string, unknown>,
): { at: number; bpm: number } | undefined {
  let newest: { at: number; bpm: number } | undefined;
  for (const item of Array.isArray(payload.dataPoints) ? payload.dataPoints : []) {
    const reading = record(record(item).heartRate);
    const at = Date.parse(String(record(reading.sampleTime).physicalTime));
    const value = bpm(reading.beatsPerMinute);
    if (!Number.isFinite(at) || value === undefined) continue;
    if (!newest || at > newest.at) newest = { at, bpm: Math.round(value) };
  }
  return newest;
}

/** Reads today's heart rate from Google Health. Nothing is stored. */
export async function readHeartRateToday(
  health: Pick<GoogleHealthClient, "heartRateRollUp" | "heartRateSamples">,
  timeZone: string,
  now: number,
): Promise<HeartRateToday> {
  const date = localDate(now, timeZone);
  const day = dayBounds(date, timeZone);
  const yesterday = dayBounds(addDays(date, -1), timeZone);
  // Yesterday too, so that a reading from before midnight still counts as the latest.
  // A day is a whole number of windows, so today's windows still start at midnight.
  const windows = heartRateWindows(
    await health.heartRateRollUp(yesterday.start, now, WINDOW_SECONDS),
  );
  const last = windows.at(-1);
  // The newest reading is inside the last window that has any.
  const latest = last
    ? newestSample(await health.heartRateSamples(last.start, Math.min(last.end, now)))
    : undefined;
  const today = windows.filter((window) => window.start >= day.start);
  return {
    day_start: new Date(day.start).toISOString(),
    day_end: new Date(day.end).toISOString(),
    latest: latest ? { at: new Date(latest.at).toISOString(), bpm: latest.bpm } : null,
    points: today.map((window) => ({
      at: new Date(window.start).toISOString(),
      bpm: Math.round(window.average),
    })),
    low: today.length ? Math.round(Math.min(...today.map((window) => window.low))) : null,
    average: today.length
      ? Math.round(today.reduce((sum, window) => sum + window.average, 0) / today.length)
      : null,
    high: today.length ? Math.round(Math.max(...today.map((window) => window.high))) : null,
  };
}
