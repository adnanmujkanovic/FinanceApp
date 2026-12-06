-- 0004: credit cards, recurring income sources (salary, rent from tenants) and loans.

-- Credit cards are accounts that may go negative up to a limit (stored in overdraft_limit_fening).
alter table public.accounts drop constraint accounts_type_check;
alter table public.accounts add constraint accounts_type_check
  check (type in ('cash', 'current', 'overdraft', 'credit'));

create table public.income_sources (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  name          text not null,
  amount_fening bigint not null,
  day_of_month  int not null default 1 check (day_of_month between 1 and 31),
  account_id    uuid references public.accounts(id) on delete set null,
  member_id     uuid references public.members(id) on delete set null,
  active        boolean not null default true,
  updated_at    timestamptz not null default now()
);

create table public.loans (
  id                     uuid primary key default gen_random_uuid(),
  household_id           uuid not null references public.households(id) on delete cascade,
  name                   text not null,
  lender                 text not null default '',
  original_fening        bigint not null,
  balance_fening         bigint not null,
  apr_percent            double precision not null default 0,
  monthly_payment_fening bigint not null default 0,
  day_of_month           int not null default 1 check (day_of_month between 1 and 31),
  account_id             uuid references public.accounts(id) on delete set null,
  active                 boolean not null default true,
  updated_at             timestamptz not null default now()
);

create index income_sources_household_idx on public.income_sources (household_id);
create index loans_household_idx on public.loans (household_id);

alter table public.income_sources enable row level security;
alter table public.loans enable row level security;

create policy income_sources_all on public.income_sources
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy loans_all on public.loans
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));

create trigger income_sources_keep_newer before update on public.income_sources
  for each row execute function public.keep_newer();
create trigger loans_keep_newer before update on public.loans
  for each row execute function public.keep_newer();
