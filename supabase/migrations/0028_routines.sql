-- 0028: routine checklists (school mornings, Friday pickup). Ticks are kept on each phone; the list syncs.
create table public.routines (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name         text not null,
  steps        text not null default '',
  weekdays     text not null default '2,3,4,5,6',
  assignee     text not null default '',
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);
create index routines_h on public.routines (household_id, updated_at);
create trigger routines_keep_newer before update on public.routines for each row execute function public.keep_newer();
alter table public.routines enable row level security;
create policy routines_all on public.routines for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
