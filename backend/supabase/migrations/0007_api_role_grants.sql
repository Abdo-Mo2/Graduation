-- SQL privileges complement RLS: policies cannot grant table access by themselves.
grant usage on schema public to anon, authenticated;
grant select on public.categories, public.subcategories, public.governorates to anon, authenticated;
grant insert, update, delete on public.categories, public.subcategories to authenticated;
grant select on public.talent_public, public.organisation_public to anon, authenticated;
grant select, update on public.profiles to authenticated;
grant select, insert, update on public.talent_profiles to authenticated;
grant select, insert, update, delete on public.guardians, public.portfolio_items to authenticated;
grant select on public.portfolio_items to anon;
grant select, insert, update on public.organisation_profiles to authenticated;
grant select, insert on public.contact_requests to authenticated;
grant select, insert, delete on public.favourites to authenticated;
grant select, insert on public.reports to authenticated;
grant select on public.audit_log to authenticated;
grant insert on public.contact_messages to anon, authenticated;
grant select on public.contact_messages to authenticated;
grant usage, select on all sequences in schema public to authenticated;
