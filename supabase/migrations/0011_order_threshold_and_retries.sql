-- 0011: two corrections found while running the first real catch-up.
--
-- 1. Payment orders are often large round transfers (moving money between your own accounts, to family), and the
--    notice does not say where the money went. register_payment_order() now records an order of 500 KM or more but
--    creates NO expense for it ("held"); the statement import, which sees the recipient, decides. Smaller orders and
--    orders that match a waiting bill still become expenses straight away.
-- 2. A card payment that was declined and then retried and approved under the same order number is now recorded as
--    approved. Before, the first (declined) email blocked the approved one.

alter table public.payment_orders add column held boolean not null default false;

drop function public.register_payment_order(uuid, text, text, bigint, timestamp, text);
create function public.register_payment_order(
  p_household uuid,
  p_bank text,
  p_order_no text,
  p_amount_fening bigint,
  p_created_local timestamp,
  p_outcome text,
  p_hold_threshold_fening bigint default 50000      -- 500 KM: bigger orders are not turned into expenses
) returns jsonb
language plpgsql set search_path = public as $$
declare
  v_bank text := lower(p_bank);
  v_account uuid;
  v_at timestamptz := p_created_local at time zone 'Europe/Sarajevo';
  v_order uuid;
  v_bill record;
  v_expense uuid;
begin
  if p_outcome not in ('approved', 'rejected') then raise exception 'outcome must be approved or rejected'; end if;

  select id into v_account from accounts
   where household_id = p_household and name ilike '%' || v_bank || '%'
   order by sort_order limit 1;
  if v_account is null then
    raise exception 'no account whose name contains "%": rename one in the app or add it', v_bank;
  end if;

  insert into payment_orders (household_id, bank, order_no, amount_fening, created_at, outcome)
  values (p_household, v_bank, p_order_no, p_amount_fening, v_at, p_outcome)
  on conflict (household_id, bank, order_no) do nothing
  returning id into v_order;
  if v_order is null then
    return jsonb_build_object('status', 'duplicate');
  end if;

  if p_outcome = 'rejected' then
    return jsonb_build_object('status', 'rejected', 'amount_fening', p_amount_fening, 'order_no', p_order_no);
  end if;

  select id, vendor into v_bill from bill_inbox
   where household_id = p_household and status = 'pending' and amount_fening = p_amount_fening
   order by due_at nulls last limit 1;
  if v_bill.id is not null then
    update bill_inbox set status = 'paid', updated_at = now() where id = v_bill.id;
  end if;

  if v_bill.id is null and p_amount_fening >= p_hold_threshold_fening then
    update payment_orders set held = true where id = v_order;
    return jsonb_build_object('status', 'held', 'amount_fening', p_amount_fening, 'order_no', p_order_no, 'bank', v_bank,
                              'created', p_created_local);
  end if;

  insert into expenses (household_id, occurred_at, item, amount_fening, account_id, labels, category_source, updated_at)
  values (p_household, v_at, coalesce(v_bill.vendor, 'Payment order ' || p_order_no), p_amount_fening, v_account,
          case when v_bill.id is not null then array['order', 'bill'] else array['order'] end, 'none', now())
  returning id into v_expense;

  update payment_orders set expense_id = v_expense, matched_bill = v_bill.vendor where id = v_order;

  return jsonb_build_object('status', 'recorded', 'expense_id', v_expense, 'amount_fening', p_amount_fening,
                            'matched_bill', v_bill.vendor, 'order_no', p_order_no);
end;
$$;
revoke all on function public.register_payment_order(uuid, text, text, bigint, timestamp, text, bigint) from public, anon, authenticated;

create or replace function public.register_card_payment(
  p_household uuid,
  p_gateway text,
  p_order_no text,
  p_merchant text,
  p_amount_fening bigint,
  p_at_local timestamp,
  p_last4 text,
  p_outcome text
) returns jsonb
language plpgsql set search_path = public as $$
declare
  v_at timestamptz := p_at_local at time zone 'Europe/Sarajevo';
  v_account uuid;
  v_row uuid;
  v_expense uuid;
  v_linked boolean := false;
begin
  if p_outcome not in ('approved', 'declined') then raise exception 'outcome must be approved or declined'; end if;

  insert into card_payments (household_id, gateway, order_no, merchant, amount_fening, paid_at, last4, outcome)
  values (p_household, lower(p_gateway), p_order_no, p_merchant, p_amount_fening, v_at, coalesce(p_last4, ''), p_outcome)
  on conflict (household_id, gateway, order_no) do nothing
  returning id into v_row;

  if v_row is null then
    -- The same order was seen before. Only an approval that follows a decline (a retry) changes anything.
    select id into v_row from card_payments
     where household_id = p_household and gateway = lower(p_gateway) and order_no = p_order_no and outcome = 'declined';
    if v_row is null or p_outcome <> 'approved' then
      return jsonb_build_object('status', 'duplicate');
    end if;
    update card_payments set outcome = 'approved', amount_fening = p_amount_fening, paid_at = v_at,
           last4 = coalesce(nullif(p_last4, ''), last4) where id = v_row;
  end if;

  if p_outcome = 'declined' then
    return jsonb_build_object('status', 'declined', 'merchant', p_merchant, 'amount_fening', p_amount_fening);
  end if;

  select account_id into v_account from account_cards where household_id = p_household and last4 = p_last4;

  select e.id into v_expense from expenses e
   where e.household_id = p_household and not e.deleted
     and e.amount_fening = p_amount_fening
     and e.occurred_at between v_at - interval '12 hours' and v_at + interval '12 hours'
     and (v_account is null or e.account_id is null or e.account_id = v_account)
     and not exists (select 1 from card_payments c where c.expense_id = e.id)
   order by abs(extract(epoch from (e.occurred_at - v_at)))
   limit 1;

  if v_expense is not null then
    v_linked := true;
    update expenses set account_id = coalesce(account_id, v_account), updated_at = now() where id = v_expense;
  else
    insert into expenses (household_id, occurred_at, item, amount_fening, account_id, labels, category_source, updated_at)
    values (p_household, v_at, left(p_merchant, 40), p_amount_fening, v_account, array['online'], 'none', now())
    returning id into v_expense;
  end if;

  update card_payments set expense_id = v_expense, linked = v_linked where id = v_row;

  return jsonb_build_object('status', case when v_linked then 'linked' else 'recorded' end,
                            'expense_id', v_expense, 'merchant', p_merchant, 'amount_fening', p_amount_fening,
                            'account_known', v_account is not null);
end;
$$;
