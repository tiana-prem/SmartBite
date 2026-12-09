-- Run after migrations 001–004 in Supabase SQL Editor.
-- One like per member per comment; only visible comments can be liked.
begin;
create table if not exists public.comment_likes (
 comment_id uuid not null references public.comments(id) on delete cascade,
 user_id uuid not null references public.profiles(id) on delete cascade,
 primary key (comment_id, user_id)
);
create index if not exists comment_likes_user on public.comment_likes(user_id);
alter table public.comment_likes enable row level security;
revoke all on public.comment_likes from anon;
grant select, insert, delete on public.comment_likes to authenticated;
drop policy if exists comment_like_read on public.comment_likes;
create policy comment_like_read on public.comment_likes for select to authenticated using (
 exists (select 1 from public.comments where id = comment_likes.comment_id)
);
drop policy if exists comment_like_create on public.comment_likes;
create policy comment_like_create on public.comment_likes for insert to authenticated with check (
 user_id = auth.uid() and exists (select 1 from public.comments where id = comment_likes.comment_id)
);
drop policy if exists comment_like_delete on public.comment_likes;
create policy comment_like_delete on public.comment_likes for delete to authenticated using (user_id = auth.uid());
set local role authenticated;
select comment_id from public.comment_likes limit 0;
reset role;
notify pgrst, 'reload schema';
commit;
