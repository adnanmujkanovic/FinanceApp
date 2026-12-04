-- 0029: weekly repeating events. The app creates the next weeks as ordinary events that share a series id.
alter table public.family_events add column if not exists repeat_weekly boolean not null default false;
alter table public.family_events add column if not exists series_id uuid;
