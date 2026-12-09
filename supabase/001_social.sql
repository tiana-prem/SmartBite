-- Run once in Supabase SQL Editor. Stop if these table names already exist.
begin;
create table public.profiles (
 id uuid primary key references auth.users on delete cascade,
 username text not null unique check (username ~ '^[a-z0-9_]{3,24}$'),
 bio text not null default '' check (length(bio) <= 280)
);
create table public.follows (
 follower_id uuid references public.profiles on delete cascade,
 following_id uuid references public.profiles on delete cascade,
 primary key (follower_id, following_id), check (follower_id <> following_id)
);
create table public.posts (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.profiles on delete cascade,
 body text not null check (length(btrim(body)) between 1 and 2000),
 created_at timestamptz not null default now()
);
create table public.likes (
 post_id uuid references public.posts on delete cascade,
 user_id uuid references public.profiles on delete cascade,
 primary key (post_id, user_id)
);
create table public.comments (
 id uuid primary key default gen_random_uuid(),
 post_id uuid not null references public.posts on delete cascade,
 user_id uuid not null references public.profiles on delete cascade,
 body text not null check (length(btrim(body)) between 1 and 1000),
 created_at timestamptz not null default now()
);
create index posts_author_date on public.posts(user_id, created_at desc);
create index comments_post on public.comments(post_id, created_at);
create index follows_target on public.follows(following_id);
alter table public.profiles enable row level security;
alter table public.follows enable row level security;
alter table public.posts enable row level security;
alter table public.likes enable row level security;
alter table public.comments enable row level security;
grant select, insert, update on public.profiles to authenticated;
grant select, insert, delete on public.follows, public.posts, public.likes, public.comments to authenticated;
revoke all on public.profiles, public.follows, public.posts, public.likes, public.comments from anon;
create policy profile_read on public.profiles for select to authenticated using (true);
create policy profile_create on public.profiles for insert to authenticated with check (id = auth.uid());
create policy profile_edit on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
create policy follow_read on public.follows for select to authenticated using (follower_id = auth.uid());
create policy follow_create on public.follows for insert to authenticated with check (follower_id = auth.uid());
create policy follow_delete on public.follows for delete to authenticated using (follower_id = auth.uid());
create policy post_read on public.posts for select to authenticated using (
 user_id = auth.uid() or exists (select 1 from public.follows where follower_id = auth.uid() and following_id = posts.user_id)
);
create policy post_create on public.posts for insert to authenticated with check (user_id = auth.uid());
create policy post_delete on public.posts for delete to authenticated using (user_id = auth.uid());
create policy like_read on public.likes for select to authenticated using (exists (select 1 from public.posts where id = likes.post_id));
create policy like_create on public.likes for insert to authenticated with check (user_id = auth.uid() and exists (select 1 from public.posts where id = likes.post_id));
create policy like_delete on public.likes for delete to authenticated using (user_id = auth.uid());
create policy comment_read on public.comments for select to authenticated using (exists (select 1 from public.posts where id = comments.post_id));
create policy comment_create on public.comments for insert to authenticated with check (user_id = auth.uid() and exists (select 1 from public.posts where id = comments.post_id));
create policy comment_delete on public.comments for delete to authenticated using (user_id = auth.uid());
commit;
