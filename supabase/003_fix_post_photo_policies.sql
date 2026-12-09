-- Run once in Supabase SQL Editor after 002_post_images.sql, as postgres.
-- Repairs the circular posts -> storage.objects -> posts policy dependency.
-- No posts or photos are deleted, and the bucket stays private.
begin;

create schema if not exists smartbite_private;
revoke all on schema smartbite_private from public, anon;
grant usage on schema smartbite_private to authenticated;

-- Only answer whether the current user's exact post image exists.
-- SECURITY DEFINER avoids expanding storage RLS back into posts RLS.
create or replace function smartbite_private.owns_uploaded_post_image(image_path text, post_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
 select auth.uid() is not null
  and image_path = auth.uid()::text || '/' || post_id::text || '.jpg'
  and exists (
   select 1 from storage.objects as object
   where object.bucket_id = 'post-images' and object.name = image_path
  );
$$;
alter function smartbite_private.owns_uploaded_post_image(text, uuid) owner to postgres;
revoke all on function smartbite_private.owns_uploaded_post_image(text, uuid) from public, anon, authenticated;
grant execute on function smartbite_private.owns_uploaded_post_image(text, uuid) to authenticated;

drop policy if exists post_create on public.posts;
create policy post_create on public.posts for insert to authenticated with check (
 user_id = auth.uid()
 and smartbite_private.owns_uploaded_post_image(image_path, id)
);

-- Check policy expansion under the client role without reading any user data.
set local role authenticated;
select id from public.posts limit 0;
select id from storage.objects where bucket_id = 'post-images' limit 0;
reset role;
commit;
