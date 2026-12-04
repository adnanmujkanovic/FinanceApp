-- Expense tracker: initial schema.
-- Amounts are integer fening (1 KM = 100 fening). Every row has a UUID and updated_at.
-- Multi-member households from day one: every data row carries household_id, and RLS
-- limits access to households the signed-in user belongs to.

-- ---------------------------------------------------------------------------
-- Core tables
-- ---------------------------------------------------------------------------

create table public.households (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  invite_code text not null unique default substr(md5(random()::text || clock_timestamp()::text), 1, 8),
  created_at  timestamptz not null default now()
);

create table public.members (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  user_id      uuid unique references auth.users(id) on delete set null,
  name         text not null,
  updated_at   timestamptz not null default now()
);
create index members_household_idx on public.members (household_id);

create table public.accounts (
  id                     uuid primary key default gen_random_uuid(),
  household_id           uuid not null references public.households(id) on delete cascade,
  name                   text not null,
  type                   text not null check (type in ('cash', 'current', 'overdraft')),
  overdraft_limit_fening bigint not null default 0,
  sort_order             int not null default 0,
  updated_at             timestamptz not null default now()
);

create table public.categories (
  id                    uuid primary key default gen_random_uuid(),
  household_id          uuid not null references public.households(id) on delete cascade,
  name                  text not null,
  grp                   text not null check (grp in ('Needs', 'Wants', 'Savings')),
  icon                  text not null default 'tag',
  monthly_budget_fening bigint not null default 0,
  archived              boolean not null default false,
  sort_order            int not null default 0,
  default_account_id    uuid references public.accounts(id) on delete set null,
  updated_at            timestamptz not null default now(),
  unique (household_id, name)
);

create table public.expenses (
  id              uuid primary key default gen_random_uuid(),
  household_id    uuid not null references public.households(id) on delete cascade,
  occurred_at     timestamptz not null,
  item            text not null default '',
  amount_fening   bigint not null,
  currency        text not null default 'BAM',
  category_id     uuid references public.categories(id) on delete set null,
  account_id      uuid references public.accounts(id) on delete set null,
  member_id       uuid references public.members(id) on delete set null,
  labels          text[] not null default '{}',
  note            text not null default '',
  category_source text not null default 'none'
                  check (category_source in ('memory', 'rule', 'claude', 'manual', 'none')),
  confidence      real,
  deleted         boolean not null default false,
  updated_at      timestamptz not null default now()
);
create index expenses_household_date_idx on public.expenses (household_id, occurred_at desc);
create index expenses_updated_idx on public.expenses (household_id, updated_at);

create table public.pots (
  id                         uuid primary key default gen_random_uuid(),
  household_id               uuid not null references public.households(id) on delete cascade,
  name                       text not null,
  target_fening              bigint not null default 0,
  monthly_contribution_fening bigint not null default 0,
  balance_fening             bigint not null default 0,
  updated_at                 timestamptz not null default now()
);

create table public.category_memory (
  household_id    uuid not null references public.households(id) on delete cascade,
  normalized_item text not null,
  category_id     uuid not null references public.categories(id) on delete cascade,
  hits            int not null default 1,
  updated_at      timestamptz not null default now(),
  primary key (household_id, normalized_item)
);

-- ---------------------------------------------------------------------------
-- Conflict rule: latest updated_at wins. An upsert carrying an older timestamp
-- than the stored row is silently skipped.
-- ---------------------------------------------------------------------------

create function public.keep_newer() returns trigger
language plpgsql set search_path = '' as $$
begin
  if new.updated_at < old.updated_at then
    return null;
  end if;
  return new;
end;
$$;

create trigger expenses_keep_newer        before update on public.expenses        for each row execute function public.keep_newer();
create trigger categories_keep_newer      before update on public.categories      for each row execute function public.keep_newer();
create trigger accounts_keep_newer        before update on public.accounts        for each row execute function public.keep_newer();
create trigger pots_keep_newer            before update on public.pots            for each row execute function public.keep_newer();
create trigger category_memory_keep_newer before update on public.category_memory for each row execute function public.keep_newer();
create trigger members_keep_newer         before update on public.members         for each row execute function public.keep_newer();

-- ---------------------------------------------------------------------------
-- Row-level security
-- ---------------------------------------------------------------------------

create function public.my_household_ids() returns setof uuid
language sql stable security definer set search_path = public as $$
  select household_id from public.members where user_id = (select auth.uid())
$$;
revoke all on function public.my_household_ids() from public, anon;
grant execute on function public.my_household_ids() to authenticated;

alter table public.households      enable row level security;
alter table public.members         enable row level security;
alter table public.accounts        enable row level security;
alter table public.categories      enable row level security;
alter table public.expenses        enable row level security;
alter table public.pots            enable row level security;
alter table public.category_memory enable row level security;

create policy households_select on public.households
  for select to authenticated using (id in (select public.my_household_ids()));
create policy households_update on public.households
  for update to authenticated using (id in (select public.my_household_ids()))
  with check (id in (select public.my_household_ids()));

-- One policy per data table: full access to rows of your own household.
create policy members_all on public.members
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy accounts_all on public.accounts
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy categories_all on public.categories
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy expenses_all on public.expenses
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy pots_all on public.pots
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create policy category_memory_all on public.category_memory
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));

-- ---------------------------------------------------------------------------
-- Household bootstrap: first user creates the household, partner joins by code.
-- ---------------------------------------------------------------------------

create function public.create_household(p_household_name text, p_member_name text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := (select auth.uid());
  v_household uuid;
begin
  if v_uid is null then
    raise exception 'not authenticated';
  end if;
  if exists (select 1 from members where user_id = v_uid) then
    raise exception 'user already belongs to a household';
  end if;

  insert into households (name) values (p_household_name) returning id into v_household;
  insert into members (household_id, user_id, name) values (v_household, v_uid, p_member_name);

  insert into accounts (household_id, name, type, sort_order) values
    (v_household, 'Cash',   'cash',      0),
    (v_household, 'BBI',    'overdraft', 1),
    (v_household, 'Intesa', 'current',   2);

  insert into categories (household_id, name, grp, icon, sort_order) values
    (v_household, 'Groceries',          'Needs',   'cart',                    0),
    (v_household, 'Eating out/coffee',  'Wants',   'cup.and.saucer',          1),
    (v_household, 'Fuel and transport', 'Needs',   'fuelpump',                2),
    (v_household, 'Utilities',          'Needs',   'bolt',                    3),
    (v_household, 'Housing',            'Needs',   'house',                   4),
    (v_household, 'Phone and internet', 'Needs',   'wifi',                    5),
    (v_household, 'Kids and school',    'Needs',   'backpack',                6),
    (v_household, 'Health',             'Needs',   'cross.case',              7),
    (v_household, 'Household',          'Needs',   'washer',                  8),
    (v_household, 'Clothing',           'Wants',   'tshirt',                  9),
    (v_household, 'Personal care',      'Wants',   'comb',                   10),
    (v_household, 'Gifts',              'Wants',   'gift',                   11),
    (v_household, 'Entertainment',      'Wants',   'popcorn',                12),
    (v_household, 'Car',                'Needs',   'car',                    13),
    (v_household, 'Fees and interest',  'Needs',   'percent',                14),
    (v_household, 'Savings transfer',   'Savings', 'banknote',               15),
    (v_household, 'Other',              'Wants',   'ellipsis.circle',        16);

  return v_household;
end;
$$;

create function public.join_household(p_invite_code text, p_member_name text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := (select auth.uid());
  v_household uuid;
begin
  if v_uid is null then
    raise exception 'not authenticated';
  end if;
  if exists (select 1 from members where user_id = v_uid) then
    raise exception 'user already belongs to a household';
  end if;

  select id into v_household from households where invite_code = p_invite_code;
  if v_household is null then
    raise exception 'invalid invite code';
  end if;

  insert into members (household_id, user_id, name) values (v_household, v_uid, p_member_name);
  return v_household;
end;
$$;

revoke all on function public.create_household(text, text) from public, anon;
revoke all on function public.join_household(text, text)   from public, anon;
grant execute on function public.create_household(text, text) to authenticated;
grant execute on function public.join_household(text, text)   to authenticated;

-- ---------------------------------------------------------------------------
-- CSV mirror view: the existing four columns first, then the new ones.
-- security_invoker so RLS applies to whoever queries it. Soft-deleted rows are
-- hidden here but stay in public.expenses.
-- ---------------------------------------------------------------------------

create view public.expenses_csv with (security_invoker = true) as
select
  to_char(e.occurred_at at time zone 'Europe/Sarajevo', 'YYYY-MM-DD')           as date,
  e.item                                                                         as item,
  coalesce(c.name, 'Uncategorized')                                              as category,
  to_char(e.amount_fening / 100.0, 'FM999999990.00')                             as amount_bam,
  coalesce(a.name, '')                                                           as account,
  coalesce(m.name, '')                                                           as member,
  array_to_string(e.labels, '|')                                                 as labels,
  e.id                                                                           as id,
  to_char(e.updated_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')        as updated_at
from public.expenses e
left join public.categories c on c.id = e.category_id
left join public.accounts   a on a.id = e.account_id
left join public.members    m on m.id = e.member_id
where not e.deleted
order by e.occurred_at, e.id;
