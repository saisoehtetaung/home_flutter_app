-- Household owner/member access:
-- one owner per household, member profile fields, role-aware transaction RLS,
-- owner-only month close, and household month aggregates for dashboards.

alter table public.household_members
  add column if not exists display_name text,
  add column if not exists email text;

update public.household_members hm
set
  display_name = coalesce(hm.display_name, case when hm.role = 'owner' then 'Owner' else 'Member' end),
  email = coalesce(hm.email, u.email)
from auth.users u
where u.id = hm.user_id
  and (hm.display_name is null or hm.email is null);

create unique index if not exists household_members_one_owner_idx
  on public.household_members (household_id)
  where role = 'owner' and deleted_at is null;

create table if not exists public.household_month_account_totals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  account_id uuid not null references public.accounts(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  total_income_minor bigint not null default 0,
  total_expense_minor bigint not null default 0,
  transfer_in_minor bigint not null default 0,
  transfer_out_minor bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, account_id, month)
);

create table if not exists public.household_month_category_totals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  category_id uuid not null references public.categories(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  amount_minor bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, category_id, month)
);

create table if not exists public.household_month_member_totals (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  total_income_minor bigint not null default 0,
  total_expense_minor bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, user_id, month)
);

create index if not exists household_month_account_totals_household_month_idx
  on public.household_month_account_totals (household_id, month);
create index if not exists household_month_category_totals_household_month_idx
  on public.household_month_category_totals (household_id, month);
create index if not exists household_month_member_totals_household_month_idx
  on public.household_month_member_totals (household_id, month);

create or replace function public.can_read_household_transaction(
  target_household_id uuid,
  target_created_by uuid
)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select public.is_household_owner(target_household_id)
    or (
      public.is_household_member(target_household_id)
      and target_created_by = auth.uid()
    );
$$;

create or replace function public.can_write_household_transaction(
  target_household_id uuid,
  target_created_by uuid
)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select public.can_read_household_transaction(target_household_id, target_created_by);
$$;

create or replace function public.refresh_household_month_aggregates(
  target_household_id uuid,
  target_month text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.household_month_account_totals
  where household_id = target_household_id
    and month = target_month;

  insert into public.household_month_account_totals (
    household_id,
    account_id,
    month,
    total_income_minor,
    total_expense_minor,
    transfer_in_minor,
    transfer_out_minor
  )
  select
    target_household_id,
    a.id,
    target_month,
    coalesce(sum(case when t.type = 'income' and t.account_id = a.id then t.amount_minor else 0 end), 0),
    coalesce(sum(case when t.type = 'expense' and t.account_id = a.id then t.amount_minor else 0 end), 0),
    coalesce(sum(case when t.type = 'transfer' and t.to_account_id = a.id then t.amount_minor else 0 end), 0),
    coalesce(sum(case when t.type = 'transfer' and t.from_account_id = a.id then t.amount_minor else 0 end), 0)
  from public.accounts a
  left join public.transactions t
    on t.household_id = a.household_id
   and t.month = target_month
   and t.deleted_at is null
  where a.household_id = target_household_id
    and a.deleted_at is null
  group by a.id;

  delete from public.household_month_category_totals
  where household_id = target_household_id
    and month = target_month;

  insert into public.household_month_category_totals (
    household_id,
    category_id,
    month,
    amount_minor
  )
  select
    t.household_id,
    t.category_id,
    t.month,
    coalesce(sum(t.amount_minor), 0)
  from public.transactions t
  where t.household_id = target_household_id
    and t.month = target_month
    and t.deleted_at is null
    and t.category_id is not null
    and t.type in ('income', 'expense')
  group by t.household_id, t.category_id, t.month;

  delete from public.household_month_member_totals
  where household_id = target_household_id
    and month = target_month;

  insert into public.household_month_member_totals (
    household_id,
    user_id,
    month,
    total_income_minor,
    total_expense_minor
  )
  select
    t.household_id,
    t.created_by,
    t.month,
    coalesce(sum(case when t.type = 'income' then t.amount_minor else 0 end), 0),
    coalesce(sum(case when t.type = 'expense' then t.amount_minor else 0 end), 0)
  from public.transactions t
  where t.household_id = target_household_id
    and t.month = target_month
    and t.deleted_at is null
  group by t.household_id, t.created_by, t.month;
end;
$$;

create or replace function public.transactions_refresh_month_aggregates()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'DELETE' then
    perform public.refresh_household_month_aggregates(old.household_id, old.month);
    return old;
  end if;

  perform public.refresh_household_month_aggregates(new.household_id, new.month);
  if tg_op = 'UPDATE' and (old.month is distinct from new.month or old.household_id is distinct from new.household_id) then
    perform public.refresh_household_month_aggregates(old.household_id, old.month);
  end if;
  return new;
end;
$$;

drop trigger if exists transactions_refresh_month_aggregates on public.transactions;
create trigger transactions_refresh_month_aggregates
after insert or update or delete on public.transactions
for each row execute function public.transactions_refresh_month_aggregates();

-- Backfill aggregates for existing transaction months.
do $$
declare
  rec record;
begin
  for rec in
    select distinct household_id, month
    from public.transactions
  loop
    perform public.refresh_household_month_aggregates(rec.household_id, rec.month);
  end loop;
end;
$$;

alter table public.household_month_account_totals enable row level security;
alter table public.household_month_category_totals enable row level security;
alter table public.household_month_member_totals enable row level security;

grant select, insert, update, delete on public.household_month_account_totals to authenticated;
grant select, insert, update, delete on public.household_month_category_totals to authenticated;
grant select, insert, update, delete on public.household_month_member_totals to authenticated;
grant select, insert, update, delete on public.household_month_account_totals to service_role;
grant select, insert, update, delete on public.household_month_category_totals to service_role;
grant select, insert, update, delete on public.household_month_member_totals to service_role;

drop policy if exists "Members can view household members" on public.household_members;
create policy "Owners can view household members" on public.household_members
for select to authenticated
using (public.is_household_owner(household_id));

create policy "Members can view own membership" on public.household_members
for select to authenticated
using (user_id = auth.uid() and deleted_at is null);

drop policy if exists "Members can read transactions" on public.transactions;
create policy "Users can read permitted transactions" on public.transactions
for select to authenticated
using (public.can_read_household_transaction(household_id, created_by));

drop policy if exists "Members can insert transactions in open months" on public.transactions;
create policy "Members can insert transactions in open months" on public.transactions
for insert to authenticated
with check (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
  and created_by = auth.uid()
);

drop policy if exists "Members can update transactions in open months" on public.transactions;
create policy "Users can update permitted transactions in open months" on public.transactions
for update to authenticated
using (
  public.can_write_household_transaction(household_id, created_by)
  and public.is_month_open(household_id, month)
)
with check (
  public.can_write_household_transaction(household_id, created_by)
  and public.is_month_open(household_id, month)
);

create policy "Users can delete permitted transactions in open months" on public.transactions
for delete to authenticated
using (
  public.can_write_household_transaction(household_id, created_by)
  and public.is_month_open(household_id, month)
);

drop policy if exists "Members can insert monthly closures" on public.monthly_closures;
drop policy if exists "Members can update monthly closures" on public.monthly_closures;
drop policy if exists "Members can delete monthly closures" on public.monthly_closures;
drop policy if exists "Members can close months" on public.monthly_closures;

create policy "Owners can insert monthly closures" on public.monthly_closures
for insert to authenticated
with check (
  public.is_household_owner(household_id)
  and (closed_by is null or closed_by = auth.uid())
);

create policy "Owners can update monthly closures" on public.monthly_closures
for update to authenticated
using (public.is_household_owner(household_id))
with check (public.is_household_owner(household_id));

create policy "Owners can delete monthly closures" on public.monthly_closures
for delete to authenticated
using (public.is_household_owner(household_id));

drop policy if exists "Members can write monthly balances" on public.monthly_account_balances;
create policy "Owners can insert monthly balances" on public.monthly_account_balances
for insert to authenticated
with check (public.is_household_owner(household_id));
create policy "Owners can update monthly balances" on public.monthly_account_balances
for update to authenticated
using (public.is_household_owner(household_id))
with check (public.is_household_owner(household_id));
create policy "Owners can delete monthly balances" on public.monthly_account_balances
for delete to authenticated
using (public.is_household_owner(household_id));

-- Members still need to read closures and balances for dashboard/open-month checks.

create policy "Members can read household month account totals"
on public.household_month_account_totals
for select to authenticated
using (public.is_household_member(household_id));

create policy "Members can read household month category totals"
on public.household_month_category_totals
for select to authenticated
using (public.is_household_member(household_id));

create policy "Owners can read household month member totals"
on public.household_month_member_totals
for select to authenticated
using (public.is_household_owner(household_id));

alter publication supabase_realtime add table public.household_month_account_totals;
alter publication supabase_realtime add table public.household_month_category_totals;
alter publication supabase_realtime add table public.household_month_member_totals;

revoke execute on function public.can_read_household_transaction(uuid, uuid) from anon, public;
revoke execute on function public.can_write_household_transaction(uuid, uuid) from anon, public;
revoke execute on function public.refresh_household_month_aggregates(uuid, text) from anon, public, authenticated;
revoke execute on function public.transactions_refresh_month_aggregates() from anon, public, authenticated;
grant execute on function public.can_read_household_transaction(uuid, uuid) to authenticated;
grant execute on function public.can_write_household_transaction(uuid, uuid) to authenticated;
