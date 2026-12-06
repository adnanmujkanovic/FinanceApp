-- 0009: "catch up on the past months" requests, and recurring-payment detection.
--
-- After sign-in the app offers to collect the last N months of history (bank statements, card receipts, bills and payment
-- notices from email). The app files a request here; the Claude project, which has the Gmail connector, does the work with
-- the scripts in scripts/statements and marks the request running/done with a summary. Members can file and read requests;
-- only admin access (the Claude project / SQL editor) can change their status.

create table public.backfill_requests (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  requested_by  uuid references public.members(id) on delete set null,
  months        int not null default 3 check (months between 1 and 12),
  status        text not null default 'requested' check (status in ('requested', 'running', 'done', 'failed')),
  summary       jsonb,
  requested_at  timestamptz not null default now(),
  finished_at   timestamptz
);
create index backfill_requests_household_idx on public.backfill_requests (household_id, requested_at desc);

alter table public.backfill_requests enable row level security;
create policy backfill_requests_read on public.backfill_requests
  for select to authenticated using (household_id in (select public.my_household_ids()));
-- A member may only file a fresh request, never a finished one.
create policy backfill_requests_insert on public.backfill_requests
  for insert to authenticated
  with check (household_id in (select public.my_household_ids()) and status = 'requested' and summary is null and finished_at is null);

-- Payments that repeat month after month at about the same amount: candidates for Planned payments (expenses) or
-- Expected income. Looks at the last p_months months, needs the pattern in at least p_min_months of them,
-- and an amount that stays within 15% between the smallest and the largest occurrence.
create function public.suggest_recurring(p_household uuid, p_months int default 3, p_min_months int default 3)
returns table (kind text, name text, months_seen int, typical_fening bigint, typical_day int)
language sql stable set search_path = public as $$
  with spend as (
    select 'expense'::text as kind, lower(trim(item)) as key, min(item) as name,
           date_trunc('month', occurred_at at time zone 'Europe/Sarajevo') as month,
           sum(amount_fening) as amount,
           min(extract(day from occurred_at at time zone 'Europe/Sarajevo'))::int as day
      from expenses
     where household_id = p_household and not deleted and item <> ''
       and occurred_at >= now() - make_interval(months => p_months)
     group by 2, 4
  ), money_in as (
    select 'income'::text, lower(trim(source)), min(source),
           date_trunc('month', received_at at time zone 'Europe/Sarajevo'),
           sum(amount_fening),
           min(extract(day from received_at at time zone 'Europe/Sarajevo'))::int
      from incomes
     where household_id = p_household and not deleted
       and received_at >= now() - make_interval(months => p_months)
     group by 2, 4
  ), all_rows as (
    select * from spend union all select * from money_in
  )
  select kind, min(name), count(*)::int, (percentile_cont(0.5) within group (order by amount))::bigint,
         (percentile_cont(0.5) within group (order by day))::int
    from all_rows
   group by kind, key
  having count(*) >= p_min_months and max(amount) <= min(amount) * 1.15
   order by kind, 4 desc;
$$;
revoke all on function public.suggest_recurring(uuid, int, int) from public, anon, authenticated;
