-- TalentHub Egypt — Row Level Security (blueprint Sections 11 & 13)
-- Angular guards are UX only; these policies are the real enforcement.

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.subcategories enable row level security;
alter table public.governorates enable row level security;
alter table public.talent_profiles enable row level security;
alter table public.guardians enable row level security;
alter table public.portfolio_items enable row level security;
alter table public.organisation_profiles enable row level security;
alter table public.contact_requests enable row level security;
alter table public.favourites enable row level security;
alter table public.reports enable row level security;
alter table public.audit_log enable row level security;
alter table public.contact_messages enable row level security;

-- Public discovery view excludes DOB, guardian, account email, and private
-- moderation fields. It is defined before policies that use it.
create or replace view public.talent_public
with (security_invoker = false, security_barrier = true)
as
select
  t.id,
  t.slug,
  t.display_name,
  t.photo_url,
  t.category_id,
  t.subcategory_id,
  t.governorate_id,
  t.city,
  t.bio_ar,
  t.bio_en,
  t.age_group,
  t.details,
  t.is_featured,
  t.reviewed_at,
  t.created_at,
  c.slug as category_slug,
  c.name_ar as category_name_ar,
  c.name_en as category_name_en,
  c.accent_color,
  s.slug as subcategory_slug,
  s.name_ar as subcategory_name_ar,
  s.name_en as subcategory_name_en,
  g.name_ar as governorate_name_ar,
  g.name_en as governorate_name_en
from public.talent_profiles t
join public.categories c on c.id = t.category_id
join public.subcategories s on s.id = t.subcategory_id
left join public.governorates g on g.id = t.governorate_id
where t.status = 'approved';

grant select on public.talent_public to anon, authenticated;

-- Lookups: public read, admin write
create policy "categories_read" on public.categories for select using (true);
create policy "subcategories_read" on public.subcategories for select using (true);
create policy "governorates_read" on public.governorates for select using (true);

create policy "categories_admin" on public.categories for all
  using (public.is_admin()) with check (public.is_admin());
create policy "subcategories_admin" on public.subcategories for all
  using (public.is_admin()) with check (public.is_admin());

-- Profiles: owner read/update (not role), admin full
create policy "profiles_own_select" on public.profiles
  for select using (id = auth.uid() or public.is_admin());

create policy "profiles_own_update" on public.profiles
  for update using (id = auth.uid() and public.is_active_user())
  with check (id = auth.uid() and public.is_active_user());

create policy "profiles_admin_select" on public.profiles
  for select using (public.is_admin());

-- The base table is private to its owner and admins. Public discovery uses
-- talent_public below, which deliberately excludes DOB and contact fields.
create policy "talent_owner_admin_select" on public.talent_profiles
  for select using (
    (user_id = auth.uid() and public.is_active_user())
    or public.is_admin()
  );

create policy "talent_owner_insert" on public.talent_profiles
  for insert with check (user_id = auth.uid() and public.is_active_user());

create policy "talent_owner_update" on public.talent_profiles
  for update using (user_id = auth.uid() and public.is_active_user())
  with check (user_id = auth.uid() and public.is_active_user());

-- Guardians: owner + admin only. Never public.
create policy "guardians_private" on public.guardians
  for select using (
    public.is_admin()
    or exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  );

create policy "guardians_owner_write" on public.guardians
  for all using (
    public.is_admin()
    or exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  ) with check (
    public.is_admin()
    or exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  );

-- Portfolio: public sees approved items on approved profiles only
create policy "portfolio_public" on public.portfolio_items
  for select using (
    (
      status = 'approved'
      and exists (
        select 1 from public.talent_public t
        where t.id = talent_profile_id
      )
    )
    or exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
    or public.is_admin()
  );

create policy "portfolio_owner_write" on public.portfolio_items
  for all using (
    exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  ) with check (
    exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  );

-- Organisation account rows and contact emails remain private. The separate
-- organisation_public view below exposes only approved directory fields.
create policy "org_owner_or_verified" on public.organisation_profiles
  for select using (
    (user_id = auth.uid() and public.is_active_user())
    or public.is_admin()
  );

create policy "org_owner_write" on public.organisation_profiles
  for insert with check (user_id = auth.uid() and public.is_active_user());

create policy "org_owner_update" on public.organisation_profiles
  for update using (user_id = auth.uid() and public.is_active_user())
  with check (user_id = auth.uid() and public.is_active_user());

-- Contact requests: org sender, talent owner (or guardian via owner account), admin
create policy "contact_select" on public.contact_requests
  for select using (
    public.is_admin()
    or exists (
      select 1 from public.organisation_profiles o
      where o.id = organisation_id and o.user_id = auth.uid()
        and public.is_active_user()
    )
    or exists (
      select 1 from public.talent_profiles t
      where t.id = talent_profile_id and t.user_id = auth.uid()
        and public.is_active_user()
    )
  );

create policy "contact_org_insert" on public.contact_requests
  for insert with check (
    exists (
      select 1 from public.organisation_profiles o
      where o.id = organisation_id
        and o.user_id = auth.uid()
        and o.is_verified = true
        and public.is_active_user()
    )
    and exists (
      select 1 from public.talent_public t
      where t.id = talent_profile_id
    )
  );

-- Favourites
create policy "fav_own" on public.favourites
  for all using (user_id = auth.uid() and public.is_active_user())
  with check (
    user_id = auth.uid()
    and public.is_active_user()
    and exists (select 1 from public.talent_public t where t.id = talent_profile_id)
  );

-- Reports: reporter insert, admin manage
create policy "reports_insert" on public.reports
  for insert with check (reporter_id = auth.uid() and public.is_active_user());

create policy "reports_own_or_admin" on public.reports
  for select using ((reporter_id = auth.uid() and public.is_active_user()) or public.is_admin());

-- Audit log: admin insert + select, nobody else
create policy "audit_admin_select" on public.audit_log
  for select using (public.is_admin());

create policy "audit_admin_insert" on public.audit_log
  for insert with check (public.is_admin() and admin_id = auth.uid());

-- Contact form (site-wide)
create policy "contact_msg_insert" on public.contact_messages
  for insert with check (true);

create policy "contact_msg_admin" on public.contact_messages
  for select using (public.is_admin());

-- Public organisation details exclude contact email and account identifiers.
create or replace view public.organisation_public
with (security_invoker = false, security_barrier = true)
as
select id, org_name, org_type, governorate_id, description, logo_url, is_verified
from public.organisation_profiles
where is_verified = true;

grant select on public.organisation_public to anon, authenticated;
