-- Reveal contact emails only after a request is accepted (never phones for minors).
create or replace function public.contact_reveal(p_request_id uuid)
returns table (organisation_email text, talent_or_guardian_email text, is_minor boolean)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  req public.contact_requests%rowtype;
  org public.organisation_profiles%rowtype;
  tal public.talent_profiles%rowtype;
  guard public.guardians%rowtype;
  allowed boolean := false;
begin
  select * into req from public.contact_requests where id = p_request_id;
  if not found then
    raise exception 'Not found';
  end if;
  if req.status <> 'accepted' then
    raise exception 'Contact details are available only after acceptance';
  end if;

  select * into org from public.organisation_profiles where id = req.organisation_id;
  select * into tal from public.talent_profiles where id = req.talent_profile_id;
  select * into guard from public.guardians where talent_profile_id = tal.id;

  if tal.date_of_birth is null then
    raise exception 'Date of birth is required before contact details can be revealed';
  end if;

  allowed := public.is_active_user()
    and (org.user_id = auth.uid() or tal.user_id = auth.uid());

  if not allowed then
    raise exception 'Not allowed';
  end if;

  organisation_email := coalesce(org.contact_email, (select email from public.profiles where id = org.user_id));
  is_minor := tal.date_of_birth > (current_date - interval '18 years')::date;
  if is_minor then
    if guard.id is null then
      raise exception 'Guardian contact is required for a minor';
    end if;
    talent_or_guardian_email := guard.email;
  else
    talent_or_guardian_email := coalesce(tal.contact_email, (select email from public.profiles where id = tal.user_id));
  end if;
  return next;
end;
$$;

grant execute on function public.contact_reveal(uuid) to authenticated;
revoke all on function public.contact_reveal(uuid) from public, anon;

-- Admin helper: write audit + mutate talent status
create or replace function public.admin_review_talent(
  p_talent_id uuid,
  p_action text,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  new_status public.submission_status;
  current_status public.submission_status;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  if p_action is null or p_action not in ('approve', 'reject', 'request_changes') then
    raise exception 'Invalid action';
  end if;
  select status into current_status
  from public.talent_profiles where id = p_talent_id for update;
  if not found then
    raise exception 'Talent profile not found';
  end if;
  if current_status <> 'pending' then
    raise exception 'Only pending profiles can be reviewed';
  end if;
  if p_action in ('reject', 'request_changes') and (p_note is null or length(trim(p_note)) < 8) then
    raise exception 'A written reason is required';
  end if;

  if p_action = 'approve' and exists (
    select 1 from public.talent_profiles t
    where t.id = p_talent_id
      and (
        t.date_of_birth is null
        or (
          t.date_of_birth > (current_date - interval '18 years')::date
          and not exists (
            select 1 from public.guardians g where g.talent_profile_id = t.id
          )
        )
      )
  ) then
    raise exception 'A date of birth and, for minors, a linked guardian are required';
  end if;

  new_status := case p_action
    when 'approve' then 'approved'::public.submission_status
    when 'reject' then 'rejected'::public.submission_status
    else 'changes_requested'::public.submission_status
  end;

  update public.talent_profiles
  set status = new_status,
      reviewed_at = now(),
      reviewed_by = auth.uid(),
      review_note = p_note
  where id = p_talent_id;

  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (auth.uid(), p_action, 'talent_profile', p_talent_id, p_note);
end;
$$;

grant execute on function public.admin_review_talent(uuid, text, text) to authenticated;
revoke all on function public.admin_review_talent(uuid, text, text) from public, anon;

-- Portfolio work is reviewed separately; approving a profile never publishes
-- all of its pending media automatically.
create or replace function public.admin_review_portfolio_item(
  p_item_id uuid,
  p_action text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  item_status public.item_status;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  if p_action is null or p_action not in ('approve', 'reject') then
    raise exception 'Invalid portfolio action';
  end if;

  select status into item_status
  from public.portfolio_items where id = p_item_id;
  if not found then
    raise exception 'Portfolio item not found';
  end if;
  if item_status <> 'pending' then
    raise exception 'Only pending portfolio items can be reviewed';
  end if;

  update public.portfolio_items
  set status = case p_action
    when 'approve' then 'approved'::public.item_status
    else 'rejected'::public.item_status
  end
  where id = p_item_id;

  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (auth.uid(), 'portfolio_' || p_action, 'portfolio_item', p_item_id, null);
end;
$$;

revoke all on function public.admin_review_portfolio_item(uuid, text) from public, anon;
grant execute on function public.admin_review_portfolio_item(uuid, text) to authenticated;

-- Keep moderation changes and their audit records in the same transaction.
create or replace function public.admin_set_suspended(
  p_user_id uuid,
  p_suspended boolean,
  p_note text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  account_role public.user_role;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  if p_suspended is null then
    raise exception 'Suspension status is required';
  end if;

  select role into account_role from public.profiles where id = p_user_id for update;
  if not found then
    raise exception 'User not found';
  end if;
  if p_user_id = auth.uid() and p_suspended then
    raise exception 'Admins cannot suspend their own account';
  end if;
  if account_role = 'admin' and p_suspended and not exists (
    select 1 from public.profiles
    where role = 'admin' and is_suspended = false and id <> p_user_id
  ) then
    raise exception 'The last active admin cannot be suspended';
  end if;

  update public.profiles set is_suspended = p_suspended where id = p_user_id;

  if account_role = 'talent' then
    if p_suspended then
      update public.talent_profiles set status = 'suspended' where user_id = p_user_id;
    else
      update public.talent_profiles
      set status = case when submitted_at is null then 'draft'::public.submission_status
                        else 'pending'::public.submission_status end
      where user_id = p_user_id and status = 'suspended';
    end if;
  elsif account_role = 'organisation' and p_suspended then
    update public.organisation_profiles set is_verified = false where user_id = p_user_id;
  end if;

  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (
    auth.uid(),
    case when p_suspended then 'suspend' else 'reactivate' end,
    'profile',
    p_user_id,
    p_note
  );
end;
$$;

revoke all on function public.admin_set_suspended(uuid, boolean, text) from public, anon;
grant execute on function public.admin_set_suspended(uuid, boolean, text) to authenticated;

create or replace function public.admin_verify_organisation(p_org_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  org_user uuid;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  select user_id into org_user from public.organisation_profiles where id = p_org_id for update;
  if not found then
    raise exception 'Organisation not found';
  end if;
  if not exists (
    select 1 from public.profiles where id = org_user and is_suspended = false
  ) then
    raise exception 'Suspended organisations cannot be verified';
  end if;

  update public.organisation_profiles set is_verified = true where id = p_org_id;
  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (auth.uid(), 'verify_org', 'organisation_profile', p_org_id, null);
end;
$$;

revoke all on function public.admin_verify_organisation(uuid) from public, anon;
grant execute on function public.admin_verify_organisation(uuid) to authenticated;

create or replace function public.admin_set_featured(p_talent_id uuid, p_featured boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  profile_status public.submission_status;
  featured_count integer;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  if p_featured is null then
    raise exception 'Featured status is required';
  end if;
  select status into profile_status from public.talent_profiles where id = p_talent_id for update;
  if not found then
    raise exception 'Talent profile not found';
  end if;
  if p_featured then
    perform pg_advisory_xact_lock(1196577481);
    if profile_status <> 'approved' then
      raise exception 'Only approved profiles can be featured';
    end if;
    select count(*) into featured_count from public.talent_profiles
    where is_featured = true and status = 'approved' and id <> p_talent_id;
    if featured_count >= 8 then
      raise exception 'At most eight profiles can be featured';
    end if;
  end if;

  update public.talent_profiles set is_featured = p_featured where id = p_talent_id;
  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (auth.uid(), case when p_featured then 'feature' else 'unfeature' end,
          'talent_profile', p_talent_id, null);
end;
$$;

revoke all on function public.admin_set_featured(uuid, boolean) from public, anon;
grant execute on function public.admin_set_featured(uuid, boolean) to authenticated;

create or replace function public.admin_update_report(p_report_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  report_state public.report_status;
begin
  if not public.is_admin() then
    raise exception 'Admin only';
  end if;
  if p_status is null or p_status not in ('dismissed', 'actioned') then
    raise exception 'Invalid report status';
  end if;
  select status into report_state from public.reports where id = p_report_id for update;
  if not found then
    raise exception 'Report not found';
  end if;
  if report_state <> 'open' then
    raise exception 'Only open reports can be updated';
  end if;

  update public.reports set status = p_status::public.report_status where id = p_report_id;
  insert into public.audit_log (admin_id, action, entity, entity_id, note)
  values (auth.uid(), 'report_' || p_status, 'report', p_report_id, null);
end;
$$;

revoke all on function public.admin_update_report(uuid, text) from public, anon;
grant execute on function public.admin_update_report(uuid, text) to authenticated;
