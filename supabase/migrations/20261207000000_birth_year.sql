-- Optional birth year, used only for the app's own cardio fitness (VO2 max) estimate
-- when Fitbit does not provide one. People set or clear it themselves in Settings.
alter table public.profiles
  add column birth_year smallint check (birth_year between 1900 and 2015);

grant update (birth_year) on public.profiles to authenticated;
