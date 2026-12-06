-- 0008: card-payment receipts emailed by payment gateways (Monri, CorvusPay).
--
-- public.register_card_payment() records an approved BAM payment as an expense, unless the family already logged the
-- same amount around the same time (by hand, from a bank SMS or a payment-order notice), in which case it links to that
-- entry instead. The card's last four digits pick the account via public.account_cards (see public.map_card).
-- Declined payments are recorded but create nothing. The same order is never recorded twice.
-- Admin-only: run it from the Claude project (Supabase connector) or the SQL editor, never from the app.

create table public.account_cards (
  household_id uuid not null references public.households(id) on delete cascade,
  last4        text not null check (last4 ~ '^[0-9]{4}$'),
  account_id   uuid not null references public.accounts(id) on delete cascade,
  primary key (household_id, last4)
);
alter table public.account_cards enable row level security;
create policy account_cards_read on public.account_cards
  for select to authenticated using (household_id in (select public.my_household_ids()));

create table public.card_payments (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  gateway       text not null,
  order_no      text not null,
  merchant      text not null,
  amount_fening bigint not null,
  paid_at       timestamptz not null,
  last4         text not null default '',
  outcome       text not null check (outcome in ('approved', 'declined')),
  expense_id    uuid references public.expenses(id) on delete set null,
  linked        boolean not null default false,
  unique (household_id, gateway, order_no)
);
alter table public.card_payments enable row level security;
create policy card_payments_read on public.card_payments
  for select to authenticated using (household_id in (select public.my_household_ids()));

-- Tell the system which account a card belongs to, by the account's name (for example 'Intesa').
create function public.map_card(p_household uuid, p_last4 text, p_account_name text) returns text
language plpgsql set search_path = public as $$
declare v_account uuid;
begin
  select id into v_account from accounts
   where household_id = p_household and name ilike '%' || p_account_name || '%'
   order by sort_order limit 1;
  if v_account is null then raise exception 'no account whose name contains "%"', p_account_name; end if;
  insert into account_cards (household_id, last4, account_id) values (p_household, p_last4, v_account)
  on conflict (household_id, last4) do update set account_id = excluded.account_id;
  return 'mapped ' || p_last4;
end;
$$;

create function public.register_card_payment(
  p_household uuid,
  p_gateway text,
  p_order_no text,
  p_merchant text,
  p_amount_fening bigint,
  p_at_local timestamp,               -- wall-clock time in Sarajevo, as printed in the email
  p_last4 text,
  p_outcome text                      -- 'approved' | 'declined'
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
    return jsonb_build_object('status', 'duplicate');
  end if;
  if p_outcome = 'declined' then
    return jsonb_build_object('status', 'declined', 'merchant', p_merchant, 'amount_fening', p_amount_fening);
  end if;

  select account_id into v_account from account_cards where household_id = p_household and last4 = p_last4;

  -- Already logged by hand, SMS or payment-order notice? Same amount within 12 hours, not linked to another receipt.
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

revoke all on function public.map_card(uuid, text, text) from public, anon, authenticated;
revoke all on function public.register_card_payment(uuid, text, text, text, bigint, timestamp, text, text) from public, anon, authenticated;
