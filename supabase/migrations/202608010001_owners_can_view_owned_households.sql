-- Allow household creators to read their own household row before membership
-- exists. Needed for PostgREST upsert RETURNING / follow-up member inserts.
create policy "Owners can view owned households"
on public.households
for select
to authenticated
using (owner_id = auth.uid());
