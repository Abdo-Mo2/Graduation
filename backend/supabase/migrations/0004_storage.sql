-- Storage buckets (blueprint Section 10)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('avatars', 'avatars', false, 2097152, array['image/jpeg', 'image/png', 'image/webp']),
  ('portfolio', 'portfolio', false, 5242880, array['image/jpeg', 'image/png', 'image/webp']),
  ('org-logos', 'org-logos', true, 2097152, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set
  public = excluded.public,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Avatar files stay private until the owning profile is approved.
create policy "avatars_private_read" on storage.objects
  for select using (
    bucket_id = 'avatars'
    and (
      public.is_admin()
      or exists (
        select 1 from public.talent_profiles tp
        where tp.photo_url = storage.objects.name
          and tp.user_id = auth.uid()
          and public.is_active_user()
      )
      or exists (
        select 1 from public.talent_public tp
        where tp.photo_url = storage.objects.name
      )
    )
  );

create policy "avatars_owner_write" on storage.objects
  for insert with check (
    bucket_id = 'avatars'
    and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );

create policy "avatars_owner_update" on storage.objects
  for update using (
    bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  ) with check (
    bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );

create policy "avatars_owner_delete" on storage.objects
  for delete using (
    bucket_id = 'avatars' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );

-- Portfolio objects stay private until their item and profile are approved.
-- Storage paths are {talent_profile_id}/{unique_filename}.
create policy "portfolio_public_read" on storage.objects
  for select using (
    bucket_id = 'portfolio'
    and (
      public.is_admin()
      or exists (
        select 1
        from public.portfolio_items pi
        join public.talent_profiles tp on tp.id = pi.talent_profile_id
        where pi.storage_path = storage.objects.name
          and tp.user_id = auth.uid()
          and public.is_active_user()
      )
      or exists (
        select 1
        from public.portfolio_items pi
        join public.talent_public tp on tp.id = pi.talent_profile_id
        where pi.storage_path = storage.objects.name
          and pi.status = 'approved'
      )
    )
  );

create policy "portfolio_owner_write" on storage.objects
  for insert with check (
    bucket_id = 'portfolio'
    and auth.role() = 'authenticated'
    and exists (
      select 1 from public.talent_profiles tp
      where tp.id::text = (storage.foldername(name))[1]
        and tp.user_id = auth.uid()
        and public.is_active_user()
    )
  );

create policy "portfolio_owner_update" on storage.objects
  for update using (
    bucket_id = 'portfolio'
    and exists (
      select 1 from public.talent_profiles tp
      where tp.id::text = (storage.foldername(name))[1]
        and tp.user_id = auth.uid()
        and public.is_active_user()
    )
  ) with check (
    bucket_id = 'portfolio'
    and exists (
      select 1 from public.talent_profiles tp
      where tp.id::text = (storage.foldername(name))[1]
        and tp.user_id = auth.uid()
        and public.is_active_user()
    )
  );

create policy "portfolio_owner_delete" on storage.objects
  for delete using (
    bucket_id = 'portfolio'
    and exists (
      select 1 from public.talent_profiles tp
      where tp.id::text = (storage.foldername(name))[1]
        and tp.user_id = auth.uid()
        and public.is_active_user()
    )
  );

-- Organisation logos are public; only their account owner can write under {user_id}/.
create policy "org_logos_public_read" on storage.objects
  for select using (bucket_id = 'org-logos');

create policy "org_logos_owner_write" on storage.objects
  for insert with check (
    bucket_id = 'org-logos'
    and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );

create policy "org_logos_owner_update" on storage.objects
  for update using (
    bucket_id = 'org-logos' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  ) with check (
    bucket_id = 'org-logos' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );

create policy "org_logos_owner_delete" on storage.objects
  for delete using (
    bucket_id = 'org-logos' and auth.uid()::text = (storage.foldername(name))[1]
    and public.is_active_user()
  );
