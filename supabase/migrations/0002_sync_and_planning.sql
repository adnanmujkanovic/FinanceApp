-- 0002: planned payments, account opening balance, pot archiving, and client-seeded households.
--
-- The app is the source of the starter categories/accounts (it seeds them locally and syncs them up),
-- so create_household no longer seeds anything: two seeds with different UUIDs would duplicate.
-- Members are created with a client-chosen id so expenses logged offline can reference them.

alter table public.accounts add column opening_balance_fening bigint not null default 0;
alter table public.pots     add column archived boolean not null default false;

create table public.planned_payments (
  id                uuid primary key default gen_random_uuid(),
  household_id      uuid not null references public.households(id) on delete cascade,
  name              text not null,
  amount_fening     bigint not null,
  category_id       uuid references public.categories(id) on delete set null,
  account_id        uuid references public.accounts(id) on delete set null,
  day_of_month      int not null check (day_of_month between 1 and 31),
  remind_days_before int not null default 1 check (remind_days_before between 0 and 14),
  active            boolean not null default true,
  updated_at        timestamptz not null default now()
);
create index planned_payments_household_idx on public.planned_payments (household_id);

alter table public.planned_payments enable row level security;
create policy planned_payments_all on public.planned_payments
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));
create trigger planned_payments_keep_newer before update on public.planned_payments
  for each row execute function public.keep_newer();

-- Replace the bootstrap RPCs (new signatures).
drop function public.create_household(text, text);
drop function public.join_household(text, text);

create function public.create_household(p_household_name text, p_member_id uuid, p_member_name text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := (select auth.uid());
  v_household uuid;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if exists (select 1 from members where user_id = v_uid) then
    raise exception 'user already belongs to a household';
  end if;
  insert into households (name) values (p_household_name) returning id into v_household;
  insert into members (id, household_id, user_id, name) values (p_member_id, v_household, v_uid, p_member_name);
  return v_household;
end;
$$;

create function public.join_household(p_invite_code text, p_member_id uuid, p_member_name text)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := (select auth.uid());
  v_household uuid;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if exists (select 1 from members where user_id = v_uid) then
    raise exception 'user already belongs to a household';
  end if;
  select id into v_household from households where invite_code = lower(trim(p_invite_code));
  if v_household is null then raise exception 'invalid invite code'; end if;
  insert into members (id, household_id, user_id, name) values (p_member_id, v_household, v_uid, p_member_name);
  return v_household;
end;
$$;

revoke all on function public.create_household(text, uuid, text) from public, anon;
revoke all on function public.join_household(text, uuid, text)   from public, anon;
grant execute on function public.create_household(text, uuid, text) to authenticated;
grant execute on function public.join_household(text, uuid, text)   to authenticated;

-- A signed-in member of the household may rotate its invite code.
create function public.rotate_invite_code() returns text
language plpgsql security definer set search_path = public as $$
declare
  v_code text := substr(md5(random()::text || clock_timestamp()::text), 1, 8);
begin
  update households set invite_code = v_code
  where id in (select public.my_household_ids());
  return v_code;
end;
$$;
revoke all on function public.rotate_invite_code() from public, anon;
grant execute on function public.rotate_invite_code() to authenticated;
