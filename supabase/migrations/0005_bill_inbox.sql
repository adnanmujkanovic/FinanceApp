-- 0005: bills inbox. Claude (or any script with admin access) drops scanned bills here; the app shows
-- them as "bills to pay" and the family marks them paid or dismisses them.
-- source_ref is the email message id (or any stable id) so a bill is never inserted twice.

create table public.bill_inbox (
  id            uuid primary key default gen_random_uuid(),
  household_id  uuid not null references public.households(id) on delete cascade,
  vendor        text not null,
  amount_fening bigint not null,
  due_at        timestamptz,
  status        text not null default 'pending' check (status in ('pending', 'paid', 'dismissed')),
  source        text not null default 'manual',
  source_ref    text not null default '',
  note          text not null default '',
  updated_at    timestamptz not null default now()
);
create unique index bill_inbox_source_ref_idx on public.bill_inbox (household_id, source_ref) where source_ref <> '';
create index bill_inbox_household_idx on public.bill_inbox (household_id, status);

alter table public.bill_inbox enable row level security;
create policy bill_inbox_all on public.bill_inbox
  for all to authenticated
  using (household_id in (select public.my_household_ids()))
  with check (household_id in (select public.my_household_ids()));

create trigger bill_inbox_keep_newer before update on public.bill_inbox
  for each row execute function public.keep_newer();
