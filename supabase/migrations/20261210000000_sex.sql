-- Optional sex, used only to compare the cardio fitness score (VO2 max) with
-- published norms for the person's age and sex. People set or clear it
-- themselves in Settings.
alter table public.profiles
  add column sex text check (sex in ('female', 'male'));

grant update (sex) on public.profiles to authenticated;
