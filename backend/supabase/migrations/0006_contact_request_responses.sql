-- Only the talent account (or linked guardian using that account) may answer
-- an incoming request. Organisations may read their sent requests, but cannot
-- change their status themselves.
drop policy if exists "contact_update" on public.contact_requests;
revoke update on public.contact_requests from authenticated;

create or replace function public.respond_contact_request(
  p_request_id uuid,
  p_response text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  request_talent_user uuid;
  request_status public.request_status;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_active_user() then
    raise exception 'Active account required';
  end if;
  if p_response is null or p_response not in ('accepted', 'declined') then
    raise exception 'Response must be accepted or declined';
  end if;

  select t.user_id, r.status
    into request_talent_user, request_status
  from public.contact_requests r
  join public.talent_profiles t on t.id = r.talent_profile_id
  where r.id = p_request_id;

  if not found then
    raise exception 'Contact request not found';
  end if;
  if request_talent_user <> auth.uid() then
    raise exception 'Only the talent account can respond';
  end if;
  if request_status <> 'pending' then
    raise exception 'This contact request is no longer pending';
  end if;

  update public.contact_requests
  set status = p_response::public.request_status,
      responded_at = now()
  where id = p_request_id;
end;
$$;

revoke all on function public.respond_contact_request(uuid, text) from public, anon;
grant execute on function public.respond_contact_request(uuid, text) to authenticated;
