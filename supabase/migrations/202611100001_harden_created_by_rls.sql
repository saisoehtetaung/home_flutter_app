-- Harden write policies so clients cannot spoof attribution on insert.
-- Updates keep membership + open-month checks; created_by stays as original author.

drop policy if exists "Members can write accounts" on public.accounts;
create policy "Members can insert accounts" on public.accounts
for insert to authenticated with check (
  public.is_household_member(household_id)
  and created_by = auth.uid()
);
create policy "Members can update accounts" on public.accounts
for update to authenticated
using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));
create policy "Members can delete accounts" on public.accounts
for delete to authenticated
using (public.is_household_member(household_id));

drop policy if exists "Members can write categories" on public.categories;
create policy "Members can insert categories" on public.categories
for insert to authenticated with check (
  public.is_household_member(household_id)
  and created_by = auth.uid()
);
create policy "Members can update categories" on public.categories
for update to authenticated
using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));
create policy "Members can delete categories" on public.categories
for delete to authenticated
using (public.is_household_member(household_id));

drop policy if exists "Members can insert transactions in open months" on public.transactions;
create policy "Members can insert transactions in open months" on public.transactions
for insert to authenticated with check (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
  and created_by = auth.uid()
);

drop policy if exists "Members can update transactions in open months" on public.transactions;
create policy "Members can update transactions in open months" on public.transactions
for update to authenticated
using (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
)
with check (
  public.is_household_member(household_id)
  and public.is_month_open(household_id, month)
);

drop policy if exists "Members can close months" on public.monthly_closures;
create policy "Members can insert monthly closures" on public.monthly_closures
for insert to authenticated with check (
  public.is_household_member(household_id)
  and (closed_by is null or closed_by = auth.uid())
);
create policy "Members can update monthly closures" on public.monthly_closures
for update to authenticated
using (public.is_household_member(household_id))
with check (public.is_household_member(household_id));
create policy "Members can delete monthly closures" on public.monthly_closures
for delete to authenticated
using (public.is_household_member(household_id));
