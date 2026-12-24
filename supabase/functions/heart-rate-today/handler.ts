import { GoogleError, GoogleHealthClient, refreshAccessToken } from "../_shared/google.ts";
import { readHeartRateToday } from "../_shared/heart_rate.ts";
import { createQueueStore, QueueError } from "../_shared/queue.ts";
import {
  createServiceClient,
  errorResponse,
  HttpError,
  jsonResponse,
  preflightOrMethod,
  requireEnv,
  requireUserId,
} from "../_shared/supabase.ts";

/** Today's heart rate for the signed-in user, read from Google Health and not stored. */
export async function handler(req: Request): Promise<Response> {
  const early = preflightOrMethod(req);
  if (early) return early;
  try {
    const userId = await requireUserId(req);
    const client = createServiceClient();
    const { data, error } = await client.rpc("try_start_heart_rate", { p_user_id: userId });
    if (error || typeof data !== "boolean") throw new HttpError(500, "internal_error");
    if (!data) throw new HttpError(429, "heart_rate_rate_limited");
    const store = createQueueStore(client, userId);
    try {
      // Checks health consent and the connection before it reads the token.
      const context = await store.userContext(userId);
      const signal = AbortSignal.timeout(20000);
      const tokens = await refreshAccessToken(
        context.refreshToken,
        {
          clientId: requireEnv("GOOGLE_OAUTH_CLIENT_ID"),
          clientSecret: requireEnv("GOOGLE_OAUTH_CLIENT_SECRET"),
        },
        fetch,
        signal,
      );
      if (tokens.refreshToken && tokens.refreshToken !== context.refreshToken) {
        await store.rotateToken(userId, context, tokens.refreshToken, tokens.scopes);
      }
      const health = new GoogleHealthClient(tokens.accessToken, fetch, signal);
      return jsonResponse(await readHeartRateToday(health, context.timeZone, Date.now()));
    } catch (error) {
      if (error instanceof QueueError && !error.transient) throw new HttpError(409, error.code);
      if (error instanceof GoogleError) {
        if (error.code === "invalid_grant") {
          await store.revoke(userId);
          throw new HttpError(409, "connection_inactive");
        }
        if (error.code === "google_http_403") throw new HttpError(409, "heart_rate_access");
        throw new HttpError(502, "google_unavailable");
      }
      throw error;
    }
  } catch (error) {
    return errorResponse(error);
  }
}
