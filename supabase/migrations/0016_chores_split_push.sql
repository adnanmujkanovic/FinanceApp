-- 0016: chore rotation + reward, shared costs ("who owes whom"), and push alerts.

-- Chores: names to rotate between (comma separated) and a reward paid into the child's pocket-money goal.
alter table public.family_tasks add column rotation text not null default '';
alter table public.family_tasks add column reward_fening bigint not null default 0;

-- Shared costs between the adults: one row per payment, "settled" once squared up.
create table public.shared_costs (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  title        text not null,
  amount_fening bigint not null,
  paid_by      uuid,                                  -- members.id
  occurred_at  timestamptz not null default now(),
  settled      boolean not null default false,
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);
create index shared_costs_h on public.shared_costs (household_id, updated_at);
create trigger shared_costs_keep_newer before update on public.shared_costs for each row execute function public.keep_newer();
alter table public.shared_costs enable row level security;
create policy shared_costs_all on public.shared_costs for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));

-- Push: each phone registers its APNs token; a trigger calls the `notify` Edge Function.
create table public.device_tokens (
  token        text primary key,
  user_id      uuid not null default auth.uid(),
  household_id uuid not null references public.households(id) on delete cascade,
  env          text not null default 'production',   -- sandbox (Xcode builds) | production (TestFlight, App Store)
  updated_at   timestamptz not null default now()
);
alter table public.device_tokens enable row level security;
create policy device_tokens_own on public.device_tokens for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid() and household_id in (select public.my_household_ids()));

create extension if not exists pg_net with schema extensions;

create schema if not exists private;
revoke all on schema private from anon, authenticated;
create table private.push_config (key text primary key, value text not null);
revoke all on private.push_config from anon, authenticated;
insert into private.push_config (key, value) values ('notify_secret', encode(gen_random_bytes(24), 'hex'));

create function public.notify_push() returns trigger
language plpgsql security definer set search_path = public, extensions, private as $$
declare v_secret text;
begin
  if TG_TABLE_NAME = 'family_tasks' then
    if new.deleted or new.done or new.assignee = '' then return new; end if;
    if TG_OP = 'UPDATE' and old.assignee is not distinct from new.assignee then return new; end if;
  elsif new.deleted then
    return new;
  end if;
  select value into v_secret from private.push_config where key = 'notify_secret';
  perform net.http_post(
    url := 'https://avyrslhwefiehmuykkjc.supabase.co/functions/v1/notify',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-notify-secret', v_secret),
    body := jsonb_build_object('table', TG_TABLE_NAME, 'id', new.id, 'household_id', new.household_id, 'actor', auth.uid())
  );
  return new;
exception when others then
  return new;   -- a push problem must never block saving the data
end;
$$;
revoke all on function public.notify_push() from public, anon, authenticated;

create trigger family_tasks_push after insert or update of assignee on public.family_tasks for each row execute function public.notify_push();
create trigger shopping_items_push after insert on public.shopping_items for each row execute function public.notify_push();
create trigger family_events_push after insert on public.family_events for each row execute function public.notify_push();

-- The Edge Function checks the trigger's secret through this (service role only), so no copy lives in function secrets.
create function public.check_notify_secret(p_secret text) returns boolean
language sql security definer set search_path = private, public as $$
  select exists (select 1 from private.push_config where key = 'notify_secret' and value = p_secret);
$$;
revoke all on function public.check_notify_secret(text) from public, anon, authenticated;
grant execute on function public.check_notify_secret(text) to service_role;
