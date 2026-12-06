-- 0014: calendar events can carry an icon (volleyball, microphone...) and say which child they are for.
alter table public.family_events add column icon text not null default '';
alter table public.family_events add column kids text not null default '';   -- comma separated names, e.g. "Ema, Lana"
