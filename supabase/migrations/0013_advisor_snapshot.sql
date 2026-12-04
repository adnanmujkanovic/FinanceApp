-- 0013: one JSON snapshot of the household's money for the AI advisor.
-- SECURITY INVOKER: it runs with the caller's row-level security, so it only ever sees the caller's own household.

create function public.advisor_snapshot(p_household uuid) returns jsonb
language sql stable security invoker set search_path = public as $$
  select jsonb_build_object(
    'today', current_date,
    'accounts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'name', a.name, 'type', a.type, 'limit_km', a.overdraft_limit_fening / 100.0,
        'balance_km', (a.opening_balance_fening
           + coalesce((select sum(i.amount_fening) from incomes i where i.account_id = a.id and not i.deleted), 0)
           - coalesce((select sum(e.amount_fening) from expenses e where e.account_id = a.id and not e.deleted), 0)) / 100.0))
      from accounts a where a.household_id = p_household), '[]'::jsonb),
    'monthly_by_category', coalesce((
      select jsonb_agg(jsonb_build_object('month', m, 'category', cat, 'spent_km', s / 100.0, 'budget_km', b / 100.0)
                       order by m desc, s desc)
      from (
        select to_char(e.occurred_at, 'YYYY-MM') m, coalesce(c.name, 'Uncategorised') cat,
               sum(e.amount_fening) s, max(coalesce(c.monthly_budget_fening, 0)) b
        from expenses e left join categories c on c.id = e.category_id
        where e.household_id = p_household and not e.deleted and e.occurred_at >= date_trunc('month', now()) - interval '3 months'
        group by 1, 2) t), '[]'::jsonb),
    'monthly_income', coalesce((
      select jsonb_agg(jsonb_build_object('month', m, 'income_km', s / 100.0) order by m desc)
      from (select to_char(received_at, 'YYYY-MM') m, sum(amount_fening) s from incomes
            where household_id = p_household and not deleted and received_at >= date_trunc('month', now()) - interval '3 months'
            group by 1) t), '[]'::jsonb),
    'top_merchants_90d', coalesce((
      select jsonb_agg(jsonb_build_object('item', item, 'times', n, 'total_km', s / 100.0) order by s desc)
      from (select item, count(*) n, sum(amount_fening) s from expenses
            where household_id = p_household and not deleted and occurred_at >= now() - interval '90 days'
            group by item order by sum(amount_fening) desc limit 15) t), '[]'::jsonb),
    'loans', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'lender', lender,
        'balance_km', balance_fening / 100.0, 'apr_percent', apr_percent, 'monthly_payment_km', monthly_payment_fening / 100.0))
      from loans where household_id = p_household and active), '[]'::jsonb),
    'recurring_payments', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'amount_km', amount_fening / 100.0, 'day', day_of_month))
      from planned_payments where household_id = p_household and active), '[]'::jsonb),
    'expected_income', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'amount_km', amount_fening / 100.0, 'day', day_of_month))
      from income_sources where household_id = p_household and active), '[]'::jsonb),
    'goals', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'target_km', target_fening / 100.0,
        'saved_km', balance_fening / 100.0, 'monthly_km', monthly_contribution_fening / 100.0, 'deadline', deadline))
      from pots where household_id = p_household and not archived), '[]'::jsonb),
    'unpaid_bills', coalesce((select jsonb_agg(jsonb_build_object('vendor', vendor, 'amount_km', amount_fening / 100.0, 'due', due_at))
      from bill_inbox where household_id = p_household and status = 'pending'), '[]'::jsonb),
    'upcoming_events', coalesce((select jsonb_agg(jsonb_build_object('title', title, 'kind', kind, 'starts', starts_at) order by starts_at)
      from family_events where household_id = p_household and not deleted and starts_at >= now() and starts_at < now() + interval '120 days'), '[]'::jsonb)
  );
$$;
revoke all on function public.advisor_snapshot(uuid) from public, anon;
grant execute on function public.advisor_snapshot(uuid) to authenticated;
