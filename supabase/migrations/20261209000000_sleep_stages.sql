-- The night's sleep stages in order, from Google Health's sleep.stages list:
-- [{"start": "<ISO instant>", "end": "<ISO instant>", "stage": "deep|light|rem|awake"}].
-- Null when the night has no stage timeline (classic sleep, a nap, or Google left it out).
alter table public.daily_metrics
  add column sleep_stages jsonb check (
    sleep_stages is null or case
      when jsonb_typeof(sleep_stages) = 'array' then jsonb_array_length(sleep_stages) <= 400
      else false
    end
  );
