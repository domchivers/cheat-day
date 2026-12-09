-- Archived posts (9 Dec): a post its owner has put away. Kept, with its likes and comments, and seen only by its owner
-- (in their post archive) and reviewers, until they put it back. Run once in the SQL editor.
alter table public.posts add column if not exists archived_at timestamptz;
create index if not exists posts_archived on public.posts (owner) where archived_at is not null;

-- restrictive: narrows whatever the table's own policies allow, as "posts not hidden" does
drop policy if exists "posts not archived" on public.posts;
create policy "posts not archived" on public.posts as restrictive for select to authenticated
  using (archived_at is null or owner = auth.uid() or public.is_moderator());

-- its comments and likes go with it: they're read through this (it ran with the definer's rights, past the policy above)
create or replace function public.can_see_post(p uuid) returns boolean
language sql security definer stable as $$
  select exists (select 1 from public.posts x where x.id = p and (
    x.owner = auth.uid()
    or (x.archived_at is null and (public.is_friend(x.owner)
      or (not public.blocked_either(x.owner) and (public.is_follower(x.owner) or public.is_public(x.owner)))))));
$$;
