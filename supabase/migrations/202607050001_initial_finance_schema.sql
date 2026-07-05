create extension if not exists pgcrypto;

create type public.member_role as enum ('owner', 'member');
create type public.account_type as enum ('cash', 'kpay', 'banking');
create type public.transaction_type as enum ('income', 'expense', 'transfer');
create type public.category_type as enum ('income', 'expense');
create type public.sync_operation as enum ('insert', 'update', 'delete');

create table public.households (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  owner_id uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.household_members (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role public.member_role not null default 'member',
  invited_by uuid references auth.users(id),
  joined_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (household_id, user_id)
);

create table public.accounts (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null,
  type public.account_type not null,
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  name text not null,
  type public.category_type not null,
  is_active boolean not null default true,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  unique (household_id, name, type)
);

create table public.monthly_closures (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  is_closed boolean not null default false,
  closed_by uuid references auth.users(id),
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, month)
);

create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  type public.transaction_type not null,
  occurred_on date not null,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  amount_minor bigint not null check (amount_minor > 0),
  account_id uuid references public.accounts(id),
  from_account_id uuid references public.accounts(id),
  to_account_id uuid references public.accounts(id),
  category_id uuid references public.categories(id),
  note text,
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  constraint transactions_income_expense_shape check (
    (
      type in ('income', 'expense')
      and account_id is not null
      and category_id is not null
      and from_account_id is null
      and to_account_id is null
    )
    or
    (
      type = 'transfer'
      and account_id is null
      and category_id is null
      and from_account_id is not null
      and to_account_id is not null
      and from_account_id <> to_account_id
    )
  )
);

create table public.monthly_account_balances (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null references public.households(id) on delete cascade,
  account_id uuid not null references public.accounts(id) on delete cascade,
  month text not null check (month ~ '^[0-9]{4}-[0-9]{2}$'),
  opening_balance_minor bigint not null default 0,
  total_income_minor bigint not null default 0,
  total_expense_minor bigint not null default 0,
  transfer_in_minor bigint not null default 0,
  transfer_out_minor bigint not null default 0,
  closing_balance_minor bigint not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (household_id, account_id, month)
);

create index household_members_user_id_idx on public.household_members(user_id) where deleted_at is null;
create index accounts_household_id_idx on public.accounts(household_id) where deleted_at is null;
create index categories_household_id_idx on public.categories(household_id) where deleted_at is null;
create index transactions_household_month_idx on public.transactions(household_id, month) where deleted_at is null;
create index monthly_balances_household_month_idx on public.monthly_account_balances(household_id, month);

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.is_household_member(target_household_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household_id
      and hm.user_id = auth.uid()
      and hm.deleted_at is null
  );
$$;

create or replace function public.is_household_owner(target_household_id uuid)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select exists (
    select 1
    from public.household_members hm
    where hm.household_id = target_household_id
      and hm.user_id = auth.uid()
      and hm.role = 'owner'
      and hm.deleted_at is null
  );
$$;

create or replace function public.is_month_open(target_household_id uuid, target_month text)
returns boolean
language sql
security definer
set search_path = public
stable
as $$
  select not exists (
    select 1
    from public.monthly_closures mc
    where mc.household_id = target_household_id
      and mc.month = target_month
      and mc.is_closed = true
  );
$$;

create trigger households_touch_updated_at
before update on public.households
for each row execute function public.touch_updated_at();

create trigger household_members_touch_updated_at
before update on public.household_members
for each row execute function public.touch_updated_at();

create trigger accounts_touch_updated_at
before update on public.accounts
for each row execute function public.touch_updated_at();

create trigger categories_touch_updated_at
before update on public.categories
for each row execute function public.touch_updated_at();

create trigger transactions_touch_updated_at
before update on public.transactions
for each row execute function public.touch_updated_at();

create trigger monthly_closures_touch_updated_at
before update on public.monthly_closures
for each row execute function public.touch_updated_at();

create trigger monthly_balances_touch_updated_at
before update on public.monthly_account_balances
for each row execute function public.touch_updated_at();

alter table public.households enable row level security;
alter table public.household_members enable row level security;
alter table public.accounts enable row level security;
alter table public.categories enable row level security;
alter table public.transactions enable row level security;
alter table public.monthly_closures enable row level security;
alter table public.monthly_account_balances enable row level security;

create policy "Members can view households" on public.households
for select to authenticated using (public.is_household_member(id));

create policy "Authenticated users can create households" on public.households
for insert to authenticated with check (owner_id = auth.uid());

create policy "Owners can update households" on public.households
for update to authenticated using (public.is_household_owner(id));

create policy "Members can view household members" on public.household_members
for select to authenticated using (public.is_household_member(household_id));

create policy "Owners can manage household members" on public.household_members
for all to authenticated using (public.is_household_owner(household_id))
with check (public.is_household_owner(household_id));

create policy "Users can add themselves to owned household" on public.household_members
for insert to authenticated with check (
  user_id = auth.uid()
  and exists (
    select 1
    from public.households h
    where h.id = household_id
      and h.owner_id = auth.uid()
      and h.deleted_at is null
  )
);

create policy "Members can read accounts" on public.accounts
for select to authenticated using (public.is_household_member(household_id));

create policy "Members can write accounts" on public.accounts
for all to authenticated using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));

create policy "Members can read categories" on public.categories
for select to authenticated using (public.is_household_member(household_id));

create policy "Members can write categories" on public.categories
for all to authenticated using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));

create policy "Members can read transactions" on public.transactions
for select to authenticated using (public.is_household_member(household_id));

create policy "Members can insert transactions in open months" on public.transactions
for insert to authenticated with check (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
);

create policy "Members can update transactions in open months" on public.transactions
for update to authenticated using (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
)
with check (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
);

create policy "Members can read monthly closures" on public.monthly_closures
for select to authenticated using (public.is_household_member(household_id));

create policy "Members can close months" on public.monthly_closures
for all to authenticated using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));

create policy "Members can read monthly balances" on public.monthly_account_balances
for select to authenticated using (public.is_household_member(household_id));

create policy "Members can write monthly balances" on public.monthly_account_balances
for all to authenticated using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));

alter publication supabase_realtime add table public.households;
alter publication supabase_realtime add table public.household_members;
alter publication supabase_realtime add table public.accounts;
alter publication supabase_realtime add table public.categories;
alter publication supabase_realtime add table public.transactions;
alter publication supabase_realtime add table public.monthly_closures;
alter publication supabase_realtime add table public.monthly_account_balances;

-- RLS helpers are not public RPC endpoints; authenticated users still need EXECUTE for policies.
revoke execute on function public.is_household_member(uuid) from anon;
revoke execute on function public.is_household_owner(uuid) from anon;
revoke execute on function public.is_month_open(uuid, text) from anon;
