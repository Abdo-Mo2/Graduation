-- TalentHub Egypt — PostgreSQL schema (blueprint Section 10)
-- Apply in the Supabase SQL editor or via supabase db push.

create extension if not exists "pgcrypto";
create extension if not exists "pg_trgm";

-- ---------------------------------------------------------------------------
-- Enums
-- ---------------------------------------------------------------------------
do $$ begin
  create type public.user_role as enum ('talent', 'organisation', 'admin');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.submission_status as enum (
    'draft', 'pending', 'approved', 'changes_requested', 'rejected', 'suspended'
  );
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.item_type as enum ('image', 'video_link', 'audio_link', 'text');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.item_status as enum ('pending', 'approved', 'rejected');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.request_status as enum ('pending', 'accepted', 'declined', 'expired');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.report_status as enum ('open', 'dismissed', 'actioned');
exception when duplicate_object then null; end $$;

do $$ begin
  create type public.age_group as enum ('u13', '13-17', '18-24', '25+');
exception when duplicate_object then null; end $$;

-- ---------------------------------------------------------------------------
-- Helper: current user's role (used by RLS)
-- ---------------------------------------------------------------------------
create or replace function public.current_role()
returns public.user_role
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid();
$$;

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and is_suspended = false
  );
$$;

create or replace function public.is_active_user()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and is_suspended = false
  );
$$;

create or replace function public.derive_age_group(dob date)
returns public.age_group
language sql
stable
as $$
  select case
    when dob is null then null
    when extract(year from age(dob)) < 13 then 'u13'::public.age_group
    when extract(year from age(dob)) < 18 then '13-17'::public.age_group
    when extract(year from age(dob)) < 25 then '18-24'::public.age_group
    else '25+'::public.age_group
  end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role public.user_role not null,
  full_name text not null,
  email text not null,
  avatar_url text,
  language_pref text not null default 'ar',
  is_suspended boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.categories (
  id smallint generated always as identity primary key,
  slug text not null unique,
  name_ar text not null,
  name_en text not null,
  accent_color text not null,
  is_active boolean not null default true
);

create table if not exists public.subcategories (
  id smallint generated always as identity primary key,
  category_id smallint not null references public.categories (id),
  slug text not null,
  name_ar text not null,
  name_en text not null,
  is_active boolean not null default true,
  unique (category_id, slug)
);

create table if not exists public.governorates (
  id smallint generated always as identity primary key,
  name_ar text not null,
  name_en text not null
);

create table if not exists public.talent_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles (id) on delete cascade,
  slug text not null unique,
  display_name text not null,
  photo_url text,
  category_id smallint references public.categories (id),
  subcategory_id smallint references public.subcategories (id),
  governorate_id smallint references public.governorates (id),
  city text,
  bio_ar text,
  bio_en text,
  date_of_birth date,
  age_group public.age_group,
  details jsonb not null default '{}'::jsonb,
  status public.submission_status not null default 'draft',
  is_featured boolean not null default false,
  submitted_at timestamptz,
  reviewed_at timestamptz,
  reviewed_by uuid references public.profiles (id),
  review_note text,
  contact_email text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint talent_slug_format check (slug ~ '^[a-z0-9]+(?:-[a-z0-9]+)*$'),
  constraint talent_bio_ar_len check (
    bio_ar is null or (char_length(bio_ar) between 50 and 1000)
  )
);

create table if not exists public.guardians (
  id uuid primary key default gen_random_uuid(),
  talent_profile_id uuid not null unique references public.talent_profiles (id) on delete cascade,
  full_name text not null,
  relationship text not null,
  email text not null,
  phone text,
  consent_at timestamptz not null default now()
);

create table if not exists public.portfolio_items (
  id uuid primary key default gen_random_uuid(),
  talent_profile_id uuid not null references public.talent_profiles (id) on delete cascade,
  type public.item_type not null,
  title text not null,
  description text,
  media_url text,
  storage_path text,
  body_text text,
  cover_url text,
  sort_order int not null default 0,
  status public.item_status not null default 'pending',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.organisation_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles (id) on delete cascade,
  org_name text not null,
  org_type text not null,
  governorate_id smallint references public.governorates (id),
  description text,
  logo_url text,
  contact_name text,
  contact_email text,
  is_verified boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.contact_requests (
  id uuid primary key default gen_random_uuid(),
  organisation_id uuid not null references public.organisation_profiles (id) on delete cascade,
  talent_profile_id uuid not null references public.talent_profiles (id) on delete cascade,
  opportunity_type text not null,
  message text not null,
  status public.request_status not null default 'pending',
  responded_at timestamptz,
  created_at timestamptz not null default now(),
  constraint contact_message_len check (char_length(message) between 1 and 1000)
);

create unique index if not exists contact_one_pending
  on public.contact_requests (talent_profile_id)
  where status = 'pending';

create table if not exists public.favourites (
  user_id uuid not null references public.profiles (id) on delete cascade,
  talent_profile_id uuid not null references public.talent_profiles (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, talent_profile_id)
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  talent_profile_id uuid references public.talent_profiles (id) on delete set null,
  portfolio_item_id uuid references public.portfolio_items (id) on delete set null,
  reason text not null,
  status public.report_status not null default 'open',
  created_at timestamptz not null default now()
);

create table if not exists public.audit_log (
  id bigint generated always as identity primary key,
  admin_id uuid not null references public.profiles (id),
  action text not null,
  entity text not null,
  entity_id uuid,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text not null,
  topic text not null,
  message text not null,
  created_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Indexes (Section 10)
-- ---------------------------------------------------------------------------
create index if not exists talent_profiles_status_cat
  on public.talent_profiles (status, category_id, subcategory_id);
create index if not exists talent_profiles_status_gov
  on public.talent_profiles (status, governorate_id);
create index if not exists talent_profiles_name_trgm
  on public.talent_profiles using gin (display_name gin_trgm_ops);
create index if not exists talent_profiles_bio_ar_trgm
  on public.talent_profiles using gin (bio_ar gin_trgm_ops);
create index if not exists portfolio_items_profile_sort
  on public.portfolio_items (talent_profile_id, sort_order);
create index if not exists contact_requests_talent_status
  on public.contact_requests (talent_profile_id, status);
create index if not exists contact_requests_org_status
  on public.contact_requests (organisation_id, status);

-- ---------------------------------------------------------------------------
-- Triggers
-- ---------------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists trg_profiles_updated on public.profiles;
create trigger trg_profiles_updated before update on public.profiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_talent_updated on public.talent_profiles;
create trigger trg_talent_updated before update on public.talent_profiles
  for each row execute function public.set_updated_at();

drop trigger if exists trg_org_updated on public.organisation_profiles;
create trigger trg_org_updated before update on public.organisation_profiles
  for each row execute function public.set_updated_at();

create or replace function public.talent_before_write()
returns trigger language plpgsql as $$
begin
  if new.date_of_birth is not null and new.date_of_birth > current_date then
    raise exception 'Date of birth cannot be in the future';
  end if;
  new.age_group := public.derive_age_group(new.date_of_birth);
  if new.slug is null or new.slug = '' then
    new.slug := lower(regexp_replace(coalesce(new.display_name, 'talent'), '[^a-zA-Z0-9]+', '-', 'g'))
      || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_talent_before on public.talent_profiles;
create trigger trg_talent_before before insert or update on public.talent_profiles
  for each row execute function public.talent_before_write();

create or replace function public.limit_portfolio_items()
returns trigger language plpgsql as $$
declare cnt int;
begin
  select count(*) into cnt from public.portfolio_items
  where talent_profile_id = new.talent_profile_id;
  if cnt >= 12 then
    raise exception 'Maximum 12 portfolio items per profile';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_portfolio_limit on public.portfolio_items;
create trigger trg_portfolio_limit before insert on public.portfolio_items
  for each row execute function public.limit_portfolio_items();

-- New items on an approved profile stay pending (moderation loophole closed)
create or replace function public.portfolio_item_default_status()
returns trigger language plpgsql as $$
begin
  new.status := 'pending';
  return new;
end;
$$;

drop trigger if exists trg_portfolio_status on public.portfolio_items;
create trigger trg_portfolio_status before insert on public.portfolio_items
  for each row execute function public.portfolio_item_default_status();

-- Auth → profiles row
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, role, full_name, email, language_pref)
  values (
    new.id,
    case
      when new.raw_user_meta_data->>'role' = 'organisation' then 'organisation'::public.user_role
      else 'talent'::public.user_role
    end,
    coalesce(new.raw_user_meta_data->>'full_name', split_part(new.email, '@', 1)),
    new.email,
    coalesce(new.raw_user_meta_data->>'language_pref', 'ar')
  );
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

create or replace function public.handle_new_profile()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  dob date;
  talent_id uuid;
  guardian_name text;
  guardian_relationship text;
  guardian_email text;
  guardian_phone text;
  guardian_consent boolean;
begin
  if new.role = 'talent' then
    select nullif(u.raw_user_meta_data->>'dob', '')::date into dob
    from auth.users u where u.id = new.id;
    insert into public.talent_profiles (user_id, display_name, slug, status, date_of_birth)
    values (
      new.id,
      new.full_name,
      'talent-' || substr(replace(new.id::text, '-', ''), 1, 10),
      'draft',
      dob
    ) returning id into talent_id;

    if dob > (current_date - interval '18 years')::date then
      select
        nullif(u.raw_user_meta_data->>'guardian_name', ''),
        nullif(u.raw_user_meta_data->>'guardian_relationship', ''),
        nullif(u.raw_user_meta_data->>'guardian_email', ''),
        nullif(u.raw_user_meta_data->>'guardian_phone', ''),
        coalesce(u.raw_user_meta_data->>'guardian_consent' = 'true', false)
      into guardian_name, guardian_relationship, guardian_email, guardian_phone, guardian_consent
      from auth.users u where u.id = new.id;

      if guardian_consent and guardian_name is not null
         and guardian_relationship is not null and guardian_email is not null then
        insert into public.guardians (talent_profile_id, full_name, relationship, email, phone, consent_at)
        values (talent_id, guardian_name, guardian_relationship, guardian_email, guardian_phone, now());
      end if;
    end if;
  elsif new.role = 'organisation' then
    insert into public.organisation_profiles (user_id, org_name, org_type, contact_email)
    values (new.id, new.full_name, 'other', new.email);
  end if;
  return new;
end;
$$;

drop trigger if exists on_profile_created on public.profiles;
create trigger on_profile_created
  after insert on public.profiles
  for each row execute function public.handle_new_profile();

-- Prevent users from changing their own role
create or replace function public.protect_role()
returns trigger language plpgsql as $$
begin
  if new.role is distinct from old.role and not public.is_admin() then
    raise exception 'Role cannot be changed by the account owner';
  end if;
  if new.is_suspended is distinct from old.is_suspended and not public.is_admin() then
    raise exception 'Only an admin can change suspension status';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_role on public.profiles;
create trigger trg_protect_role before update on public.profiles
  for each row execute function public.protect_role();

create or replace function public.lock_dob_after_submit()
returns trigger language plpgsql as $$
begin
  if old.submitted_at is not null and new.date_of_birth is distinct from old.date_of_birth then
    raise exception 'Date of birth is locked after first submission';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_lock_dob on public.talent_profiles;
create trigger trg_lock_dob before update on public.talent_profiles
  for each row execute function public.lock_dob_after_submit();

-- Audit log is insert-only
create or replace function public.forbid_audit_mutate()
returns trigger language plpgsql as $$
begin
  raise exception 'audit_log is insert-only';
end;
$$;

drop trigger if exists trg_audit_no_update on public.audit_log;
create trigger trg_audit_no_update before update or delete on public.audit_log
  for each row execute function public.forbid_audit_mutate();

-- Expire stale contact requests (also run from Edge Function)
create or replace function public.expire_stale_requests()
returns integer language plpgsql security definer as $$
declare n int;
begin
  update public.contact_requests
  set status = 'expired', responded_at = now()
  where status = 'pending' and created_at < now() - interval '14 days';
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function public.expire_stale_requests() from public, anon, authenticated;
grant execute on function public.expire_stale_requests() to service_role;

-- Preserve moderation boundaries even when a client bypasses the Angular UI.
create or replace function public.protect_talent_moderation()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.status <> 'draft' or new.is_featured
       or new.reviewed_at is not null or new.reviewed_by is not null
       or new.review_note is not null or new.submitted_at is not null then
      raise exception 'New talent profiles must start as an unreviewed draft';
    end if;
    return new;
  end if;

  if new.is_featured is distinct from old.is_featured
     or new.reviewed_at is distinct from old.reviewed_at
     or new.reviewed_by is distinct from old.reviewed_by
     or new.review_note is distinct from old.review_note then
    raise exception 'Only an admin can change moderation fields';
  end if;

  if old.status in ('approved', 'rejected') and (
       new.slug is distinct from old.slug
       or new.display_name is distinct from old.display_name
       or new.photo_url is distinct from old.photo_url
       or new.category_id is distinct from old.category_id
       or new.subcategory_id is distinct from old.subcategory_id
       or new.governorate_id is distinct from old.governorate_id
       or new.city is distinct from old.city
       or new.bio_ar is distinct from old.bio_ar
       or new.bio_en is distinct from old.bio_en
       or new.details is distinct from old.details
       or new.contact_email is distinct from old.contact_email
     ) then
    new.status := 'pending';
    new.submitted_at := now();
  elsif new.status is distinct from old.status and new.status <> 'pending' then
    raise exception 'Only an admin can approve, reject, or suspend a profile';
  elsif new.status = 'pending' and (
       new.status is distinct from old.status
       or new.submitted_at is distinct from old.submitted_at
     ) then
    if new.date_of_birth is null then
      raise exception 'Date of birth is required before submission';
    end if;
    new.submitted_at := now();
  elsif new.submitted_at is distinct from old.submitted_at then
    raise exception 'Only an admin can change submission timestamps';
  end if;

  return new;
end;
$$;

drop trigger if exists trg_talent_moderation on public.talent_profiles;
create trigger trg_talent_moderation before insert or update on public.talent_profiles
  for each row execute function public.protect_talent_moderation();

create or replace function public.protect_portfolio_moderation()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then
    return new;
  end if;

  if new.status is distinct from old.status and new.status <> 'pending' then
    raise exception 'Only an admin can approve a portfolio item';
  end if;

  if old.status = 'approved' and (
       new.type is distinct from old.type
       or new.title is distinct from old.title
       or new.description is distinct from old.description
       or new.media_url is distinct from old.media_url
       or new.storage_path is distinct from old.storage_path
       or new.body_text is distinct from old.body_text
       or new.cover_url is distinct from old.cover_url
     ) then
    new.status := 'pending';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_portfolio_moderation on public.portfolio_items;
create trigger trg_portfolio_moderation before update on public.portfolio_items
  for each row execute function public.protect_portfolio_moderation();

create or replace function public.protect_organisation_verification()
returns trigger language plpgsql as $$
begin
  if public.is_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' and new.is_verified then
    raise exception 'Only an admin can verify an organisation';
  end if;
  if tg_op = 'UPDATE' and new.is_verified is distinct from old.is_verified then
    raise exception 'Only an admin can change organisation verification';
  end if;
  return new;
end;
$$;

drop trigger if exists trg_protect_org_verification on public.organisation_profiles;
create trigger trg_protect_org_verification before insert or update on public.organisation_profiles
  for each row execute function public.protect_organisation_verification();

create or replace function public.initialize_contact_request()
returns trigger language plpgsql as $$
begin
  new.status := 'pending';
  new.responded_at := null;
  new.created_at := now();
  return new;
end;
$$;

drop trigger if exists trg_initialize_contact_request on public.contact_requests;
create trigger trg_initialize_contact_request before insert on public.contact_requests
  for each row execute function public.initialize_contact_request();
