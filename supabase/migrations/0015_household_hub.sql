-- 0015: shopping list, tasks and chores, meal plan, documents (with photos), pocket money owner on goals.

alter table public.pots add column owner text not null default '';   -- child's name for pocket money goals

create table public.shopping_items (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name         text not null,
  quantity     text not null default '',
  bought       boolean not null default false,
  added_by     text not null default '',
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);

create table public.family_tasks (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  title        text not null,
  assignee     text not null default '',           -- a parent's or a child's name
  due_at       timestamptz,
  repeat_unit  text not null default '',           -- '' | day | week | month | year
  repeat_every int  not null default 1,
  done         boolean not null default false,
  done_at      timestamptz,
  note         text not null default '',
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);

create table public.meal_entries (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  day_at       timestamptz not null,               -- start of the day, Europe/Sarajevo
  slot         text not null default 'dinner',     -- lunch | dinner
  meal         text not null,
  ingredients  text not null default '',           -- comma separated
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);

create table public.family_documents (
  id           uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  title        text not null,
  kind         text not null default 'other',      -- passport | insurance | warranty | school | health | car | other
  owner        text not null default '',
  expires_at   timestamptz,
  note         text not null default '',
  has_photo    boolean not null default false,
  deleted      boolean not null default false,
  updated_at   timestamptz not null default now()
);

create index shopping_items_h on public.shopping_items (household_id, updated_at);
create index family_tasks_h   on public.family_tasks   (household_id, updated_at);
create index meal_entries_h   on public.meal_entries   (household_id, updated_at);
create index family_documents_h on public.family_documents (household_id, updated_at);

create trigger shopping_items_keep_newer  before update on public.shopping_items  for each row execute function public.keep_newer();
create trigger family_tasks_keep_newer    before update on public.family_tasks    for each row execute function public.keep_newer();
create trigger meal_entries_keep_newer    before update on public.meal_entries    for each row execute function public.keep_newer();
create trigger family_documents_keep_newer before update on public.family_documents for each row execute function public.keep_newer();

alter table public.shopping_items   enable row level security;
alter table public.family_tasks     enable row level security;
alter table public.meal_entries     enable row level security;
alter table public.family_documents enable row level security;

create policy shopping_items_all on public.shopping_items for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
create policy family_tasks_all on public.family_tasks for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
create policy meal_entries_all on public.meal_entries for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));
create policy family_documents_all on public.family_documents for all to authenticated
  using (household_id in (select public.my_household_ids())) with check (household_id in (select public.my_household_ids()));

-- Private bucket for document photos. Files live under <household id>/<document id>.jpg.
insert into storage.buckets (id, name, public) values ('documents', 'documents', false) on conflict (id) do nothing;
create policy documents_read on storage.objects for select to authenticated
  using (bucket_id = 'documents' and ((storage.foldername(name))[1])::uuid in (select public.my_household_ids()));
create policy documents_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'documents' and ((storage.foldername(name))[1])::uuid in (select public.my_household_ids()));
create policy documents_update on storage.objects for update to authenticated
  using (bucket_id = 'documents' and ((storage.foldername(name))[1])::uuid in (select public.my_household_ids()));
create policy documents_delete on storage.objects for delete to authenticated
  using (bucket_id = 'documents' and ((storage.foldername(name))[1])::uuid in (select public.my_household_ids()));
