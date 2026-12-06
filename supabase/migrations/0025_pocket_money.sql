-- 0025: a ledger for the children's pocket money (chore rewards, monthly money, spending, cash paid out).
create table public.pocket_entries (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  child         text not null,
  amount_fening bigint not null,            -- positive = money in, negative = money out
  note          text not null default '',
  occurred_at   timestamptz not null default now(),
  deleted       boolean not null default false,
  updated_at    timestamptz not null default now()
);
create index pocket_entries_h on public.pocket_entries (household_id, updated_at);
create trigger pocket_entries_keep_newer before update on public.pocket_entries for each row execute function public.keep_newer();
alter table public.pocket_entries enable row level security;
create policy pocket_entries_all on public.pocket_entries for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
