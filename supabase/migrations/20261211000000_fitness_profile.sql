-- Optional sex, height and weight. Like Fitbit without GPS runs, the app then
-- estimates cardio fitness (VO2 max) from resting heart rate, age, sex, BMI and
-- activity when Fitbit does not provide a value. People set or clear these
-- themselves in Settings.
alter table public.profiles
  add column sex text check (sex in ('female', 'male')),
  add column height_cm smallint check (height_cm between 100 and 250),
  add column weight_kg numeric(4,1) check (weight_kg between 25 and 300);

grant update (sex, height_cm, weight_kg) on public.profiles to authenticated;
