-- Run in Supabase SQL Editor after 001_social.sql.
-- Existing text-only posts are retained, but the new app hides them.
begin;
alter table public.posts add column if not exists image_path text;
-- NOT VALID preserves old rows while enforcing the rule for all new writes.
alter table public.posts drop constraint if exists posts_image_required;
alter table public.posts add constraint posts_image_required check (
 image_path is not null and image_path = user_id::text || '/' || id::text || '.jpg'
) not valid;
create unique index if not exists posts_image_path_unique on public.posts(image_path);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('post-images', 'post-images', false, 5242880, array['image/jpeg'])
on conflict (id) do update set public = false, file_size_limit = 5242880, allowed_mime_types = array['image/jpeg'];

drop policy if exists post_photo_read on storage.objects;
create policy post_photo_read on storage.objects for select to authenticated using (
 bucket_id = 'post-images' and (
  (storage.foldername(name))[1] = auth.uid()::text
  or exists (select 1 from public.posts where image_path = storage.objects.name)
 )
);
drop policy if exists post_photo_upload on storage.objects;
create policy post_photo_upload on storage.objects for insert to authenticated with check (
 bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text
 and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$'
);
-- Published photos cannot be replaced or removed while their post exists.
drop policy if exists post_photo_delete on storage.objects;
create policy post_photo_delete on storage.objects for delete to authenticated using (
 bucket_id = 'post-images' and (storage.foldername(name))[1] = auth.uid()::text
 and not exists (select 1 from public.posts where image_path = storage.objects.name)
);
drop policy if exists post_create on public.posts;
create policy post_create on public.posts for insert to authenticated with check (
 user_id = auth.uid() and exists (
  select 1 from storage.objects where bucket_id = 'post-images' and name = posts.image_path
 )
);
commit;
