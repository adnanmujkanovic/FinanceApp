-- 0012: family hub. Savings goals get a look (icon, colour) and a deadline, the family gets a shared calendar,
-- and the AI advisor stores its reports.

alter table public.pots add column icon text not null default 'target';
alter table public.pots add column color text not null default 'green';
alter table public.pots add column deadline timestamptz;

create table public.family_events (
  id               uuid primary key default gen_random_uuid(),
  household_id     uuid not null references public.households(id) on delete cascade,
  title            text not null,
  starts_at        timestamptz not null,
  ends_at          timestamptz,
  all_day          boolean not null default false,
  kind             text not null default 'other',          -- trip | kids | family | other
  location         text not null default '',
  driver_member_id uuid,                                    -- who takes them
  attendee_ids     text not null default '',                -- comma separated member ids: who is going
  note             text not null default '',
  pot_id           uuid,                                    -- savings goal this trip is paid from
  deleted          boolean not null default false,
  updated_at       timestamptz not null default now()
);
create index family_events_household_start_idx on public.family_events (household_id, starts_at);
create trigger family_events_keep_newer before update on public.family_events
  for each row execute function public.keep_newer();
alter table public.family_events enable row level security;
create policy family_events_all on public.family_events
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));

-- One row per advisor report. Written by the `advise` edge function under the caller's JWT.
create table public.advice (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  created_at   timestamptz not null default now(),
  summary      text not null default '',
  items        jsonb not null default '[]'::jsonb,
  split        jsonb not null default '[]'::jsonb,
  model        text not null default ''
);
create index advice_household_idx on public.advice (household_id, created_at desc);
alter table public.advice enable row level security;
create policy advice_read on public.advice
  for select to authenticated using (household_id in (select public.my_household_ids()));
create policy advice_insert on public.advice
  for insert to authenticated with check (household_id in (select public.my_household_ids()));
