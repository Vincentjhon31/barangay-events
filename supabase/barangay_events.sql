create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  email text not null unique,
  display_name text,
  department text,
  phone_number text,
  street_address text,
  barangay text,
  city text,
  bio text,
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles enable row level security;

create policy "Users can view their own profile"
  on public.profiles
  for select
  using (auth.uid() = id);

create policy "Users can update their own profile"
  on public.profiles
  for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

create policy "Users can insert their own profile"
  on public.profiles
  for insert
  with check (auth.uid() = id);

create table if not exists public.barangay_events (
  id text primary key,
  title text not null,
  location text not null,
  start_time timestamptz not null,
  end_time timestamptz not null,
  day_key timestamptz not null,
  description text not null default '',
  has_attachment boolean not null default false,
  attachment_type text,
  attendance_status text,
  created_at timestamptz not null default now(),
  created_by_name text,
  created_by_department text
);

-- Migration for databases created before the department feature:
alter table public.profiles add column if not exists department text;
alter table public.barangay_events add column if not exists created_by_name text;
alter table public.barangay_events add column if not exists created_by_department text;

alter table public.barangay_events enable row level security;

alter publication supabase_realtime add table public.barangay_events;

-- ============================================================
-- Sharing feature: event types, ownership, share codes,
-- follow-the-author memberships, and visibility-aware policies.
-- Safe to re-run on an existing database.
-- ============================================================

-- Event ownership + type
alter table public.barangay_events add column if not exists event_type text not null default 'public';
alter table public.barangay_events add column if not exists created_by_id uuid;

-- One share code per user
alter table public.profiles add column if not exists share_code text unique
  default upper(substr(md5(random()::text), 1, 6));

-- Follow-the-author memberships
create table if not exists public.calendar_memberships (
  owner_id uuid not null references auth.users on delete cascade,
  member_id uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now(),
  primary key (owner_id, member_id)
);
alter table public.calendar_memberships enable row level security;

drop policy if exists "Members can view their memberships" on public.calendar_memberships;
create policy "Members can view their memberships"
  on public.calendar_memberships
  for select
  using (auth.uid() = member_id or auth.uid() = owner_id);

-- Join via code (security definer so the code lookup bypasses profiles RLS)
create or replace function public.join_shared_calendar(code text)
returns table(owner_name text, owner_department text)
language plpgsql security definer set search_path = public as $$
declare target record;
begin
  select id, display_name, department into target
    from profiles where share_code = upper(trim(code));
  if not found then raise exception 'Invalid share code'; end if;
  if target.id = auth.uid() then raise exception 'You cannot join your own calendar'; end if;
  insert into calendar_memberships (owner_id, member_id)
    values (target.id, auth.uid())
    on conflict (owner_id, member_id) do nothing;
  return query select target.display_name, target.department;
end $$;

-- Replace the wide-open event policies with visibility-aware ones
drop policy if exists "Public read access to barangay events" on public.barangay_events;
drop policy if exists "Read visible events" on public.barangay_events;
create policy "Read visible events"
  on public.barangay_events
  for select
  using (
    event_type = 'public'
    or created_by_id = auth.uid()
    or (event_type = 'shared' and exists (
          select 1 from calendar_memberships m
          where m.owner_id = barangay_events.created_by_id
            and m.member_id = auth.uid()))
  );

drop policy if exists "Public insert access to barangay events" on public.barangay_events;
drop policy if exists "Authenticated insert own events" on public.barangay_events;
create policy "Authenticated insert own events"
  on public.barangay_events
  for insert
  with check (auth.uid() is not null and created_by_id = auth.uid());

drop policy if exists "Public update access to barangay events" on public.barangay_events;
drop policy if exists "Authenticated update events" on public.barangay_events;
create policy "Authenticated update events"
  on public.barangay_events
  for update
  using (auth.uid() is not null)
  with check (auth.uid() is not null);

drop policy if exists "Creators delete own events" on public.barangay_events;
create policy "Creators delete own events"
  on public.barangay_events
  for delete
  using (created_by_id = auth.uid());

-- ============================================================
-- Friends/follow, directory search, and per-event join codes.
-- Safe to re-run on an existing database.
-- ============================================================

-- Follow directly from the app (search results), and unfollow
drop policy if exists "Members can follow" on public.calendar_memberships;
create policy "Members can follow"
  on public.calendar_memberships
  for insert
  with check (auth.uid() = member_id and auth.uid() <> owner_id);

drop policy if exists "Members can unfollow" on public.calendar_memberships;
create policy "Members can unfollow"
  on public.calendar_memberships
  for delete
  using (auth.uid() = member_id);

-- Directory search (safe columns only; excludes self)
create or replace function public.search_profiles(query text)
returns table(id uuid, display_name text, department text)
language sql security definer set search_path = public as $$
  select p.id, p.display_name, p.department from profiles p
  where p.id <> auth.uid()
    and (p.display_name ilike '%' || query || '%' or p.department ilike '%' || query || '%')
  order by p.display_name limit 20;
$$;

-- Who am I following (with names)
create or replace function public.list_following()
returns table(owner_id uuid, display_name text, department text)
language sql security definer set search_path = public as $$
  select m.owner_id, p.display_name, p.department
  from calendar_memberships m join profiles p on p.id = m.owner_id
  where m.member_id = auth.uid() order by p.display_name;
$$;

-- Whether an event requires a code (safe to expose); the code itself lives
-- in event_join_codes which only the author can read.
alter table public.barangay_events add column if not exists requires_join_code boolean not null default false;

create table if not exists public.event_join_codes (
  event_id text primary key references public.barangay_events(id) on delete cascade,
  code text not null,
  created_by uuid not null references auth.users on delete cascade
);
alter table public.event_join_codes enable row level security;

drop policy if exists "Authors manage their join codes" on public.event_join_codes;
create policy "Authors manage their join codes"
  on public.event_join_codes
  for all
  using (auth.uid() = created_by)
  with check (auth.uid() = created_by);

-- Participants ("joined" users). Visible to anyone who can see the event.
create table if not exists public.event_participants (
  event_id text not null references public.barangay_events(id) on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  participant_name text,
  joined_at timestamptz not null default now(),
  primary key (event_id, user_id)
);
alter table public.event_participants enable row level security;

drop policy if exists "Participants visible with event" on public.event_participants;
create policy "Participants visible with event"
  on public.event_participants
  for select
  using (exists (select 1 from barangay_events e where e.id = event_id)); -- inherits event RLS

drop policy if exists "Participants can leave" on public.event_participants;
create policy "Participants can leave"
  on public.event_participants
  for delete
  using (auth.uid() = user_id);

-- Inserts happen only through this RPC so the join code can be verified
-- server-side without ever sending it to non-authors.
create or replace function public.join_event(target_event_id text, code text default null)
returns void language plpgsql security definer set search_path = public as $$
declare ev record; expected text; my_name text;
begin
  select * into ev from barangay_events where id = target_event_id;
  if not found then raise exception 'Event not found'; end if;
  -- re-check visibility manually (security definer bypasses RLS)
  if not (ev.event_type = 'public' or ev.created_by_id = auth.uid()
          or (ev.event_type = 'shared' and exists (select 1 from calendar_memberships m
              where m.owner_id = ev.created_by_id and m.member_id = auth.uid()))) then
    raise exception 'You cannot join this event';
  end if;
  if ev.requires_join_code then
    select c.code into expected from event_join_codes c where c.event_id = target_event_id;
    if expected is null or expected <> upper(trim(coalesce(code, ''))) then
      raise exception 'Invalid join code';
    end if;
  end if;
  select display_name into my_name from profiles where id = auth.uid();
  insert into event_participants (event_id, user_id, participant_name)
  values (target_event_id, auth.uid(), my_name)
  on conflict (event_id, user_id) do nothing;
end $$;

-- ============================================================
-- GROUPS PIVOT (group-chat model). Groups replace the
-- follow-people system and per-event join codes entirely.
-- Safe to re-run on an existing database.
-- ============================================================

create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  code text unique not null default upper(substr(md5(random()::text), 1, 6)),
  created_by uuid not null references auth.users on delete cascade,
  created_at timestamptz not null default now()
);
alter table public.groups enable row level security;

drop policy if exists "Authenticated can view groups" on public.groups;
create policy "Authenticated can view groups"
  on public.groups
  for select
  using (auth.uid() is not null); -- searchable directory

drop policy if exists "Users create their groups" on public.groups;
create policy "Users create their groups"
  on public.groups
  for insert
  with check (auth.uid() = created_by);

drop policy if exists "Creators delete their groups" on public.groups;
create policy "Creators delete their groups"
  on public.groups
  for delete
  using (auth.uid() = created_by);

create table if not exists public.group_members (
  group_id uuid not null references public.groups(id) on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
alter table public.group_members enable row level security;

drop policy if exists "Authenticated can view memberships" on public.group_members;
create policy "Authenticated can view memberships"
  on public.group_members
  for select
  using (auth.uid() is not null); -- needed for member counts

drop policy if exists "Users join groups themselves" on public.group_members;
create policy "Users join groups themselves"
  on public.group_members
  for insert
  with check (auth.uid() = user_id);

drop policy if exists "Members can leave groups" on public.group_members;
create policy "Members can leave groups"
  on public.group_members
  for delete
  using (auth.uid() = user_id);

-- Events belong to a group when shared
alter table public.barangay_events add column if not exists group_id uuid references public.groups(id) on delete set null;
alter table public.barangay_events add column if not exists group_name text;

drop policy if exists "Read visible events" on public.barangay_events;
create policy "Read visible events"
  on public.barangay_events
  for select
  using (
    event_type = 'public'
    or created_by_id = auth.uid()
    or (event_type = 'shared' and group_id is not null and exists (
          select 1 from group_members gm
          where gm.group_id = barangay_events.group_id
            and gm.user_id = auth.uid()))
  );

-- Remove the replaced follow-people / per-event-code machinery
drop function if exists public.join_event(text, text);
drop function if exists public.join_shared_calendar(text);
drop function if exists public.search_profiles(text);
drop function if exists public.list_following();
drop table if exists public.event_participants;
drop table if exists public.event_join_codes;
drop table if exists public.calendar_memberships;
alter table public.barangay_events drop column if exists requires_join_code;

-- ============================================================
-- Push notifications (Firebase Cloud Messaging).
-- No new tables/columns needed — barangay_events already has everything
-- the notification text and audience targeting require (event_type,
-- group_id, group_name, created_by_name, created_by_department).
--
-- Wiring (all done outside SQL, via the Supabase dashboard/CLI):
--   1. Deploy the Edge Function in supabase/functions/send-event-notification
--      (`supabase functions deploy send-event-notification --use-api`).
--   2. Set its secret, base64-encoded (from Firebase Console > Project
--      Settings > Service accounts > Generate new private key):
--        $b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes((Get-Content -Raw "key.json")))
--        supabase secrets set "FCM_SERVICE_ACCOUNT_JSON_B64=$b64"
--      Base64 is required, not optional — plain JSON is all double quotes,
--      and PowerShell mangles that when passing it to a native exe as a
--      command-line argument (learned this the hard way: the secret got
--      silently corrupted and the function crashed on every call).
--   3. Project > Integrations > Webhooks (Supabase dashboard) > create a new
--      webhook: table barangay_events, event INSERT, type "Supabase Edge
--      Functions" (not "HTTP Request" — this type auto-attaches valid
--      auth), function: send-event-notification.
--
-- The function maps each new row to an FCM topic and skips personal
-- events entirely: event_type='public' -> topic "public-events" (every
-- device); event_type='shared' -> topic "group-<group_id>" (only that
-- group's members, who subscribe/unsubscribe automatically as they join
-- or leave groups in the app). See README.md's "Push Notifications"
-- section for the full walkthrough.
-- ============================================================

-- ============================================================
-- Private groups (join-request/approval workflow).
-- A private group is hidden from search; the only way in is entering its
-- code, which files a join request the creator must accept.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.groups add column if not exists is_private boolean not null default false;

-- Tighten visibility: private groups only show to their creator and members
-- (this is what actually makes them "unsearchable" — searchGroups/listMyGroups
-- both just do a plain `select` under this policy, no client-side filtering
-- needed).
drop policy if exists "Authenticated can view groups" on public.groups;
drop policy if exists "View public groups, or your own/joined private ones" on public.groups;
create policy "View public groups, or your own/joined private ones"
  on public.groups
  for select
  using (
    is_private = false
    or created_by = auth.uid()
    or exists (select 1 from group_members gm where gm.group_id = groups.id and gm.user_id = auth.uid())
  );

-- Tighten self-serve joins: direct inserts into group_members only work for
-- public groups, or for a group's own creator (covers createGroup's second
-- insert for a private group). Anyone else joining a private group must go
-- through the request_or_join_group() RPC below, which is security definer
-- and so bypasses this policy entirely for the accept step.
drop policy if exists "Users join groups themselves" on public.group_members;
drop policy if exists "Users join public groups or their own" on public.group_members;
create policy "Users join public groups or their own"
  on public.group_members
  for insert
  with check (
    auth.uid() = user_id
    and (
      exists (select 1 from groups g where g.id = group_id and g.is_private = false)
      or exists (select 1 from groups g where g.id = group_id and g.created_by = auth.uid())
    )
  );

create table if not exists public.group_join_requests (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups(id) on delete cascade,
  requester_id uuid not null references auth.users on delete cascade,
  status text not null default 'pending', -- pending | accepted | declined
  created_at timestamptz not null default now(),
  unique (group_id, requester_id)
);
alter table public.group_join_requests enable row level security;

drop policy if exists "Requester or group creator can view a request" on public.group_join_requests;
create policy "Requester or group creator can view a request"
  on public.group_join_requests
  for select
  using (
    requester_id = auth.uid()
    or exists (select 1 from groups g where g.id = group_id and g.created_by = auth.uid())
  );
-- No direct insert/update policies: both go through the RPCs below, which
-- run security definer specifically so the "is this group private" and
-- "am I the creator" checks can't be bypassed by a hand-crafted request.

-- Looks up a group by code and either joins instantly (public) or files a
-- pending request (private). Security definer so it can find a private
-- group by code even though the caller's own SELECT is blocked from seeing it.
--
-- Two separate PL/pgSQL name-collision bugs have lived in this function:
-- (1) the input parameter was named "code" — same as groups.code — making
--     `where code = ...` ambiguous. Fixed by naming it p_code.
-- (2) the RETURNS TABLE columns were named group_id/status — same as real
--     columns on group_members/group_join_requests used later in the body
--     (e.g. `insert ... on conflict (group_id, ...)`) — same ambiguity,
--     just masked until (1) was fixed since the function errored out
--     earlier every time. Fixed by prefixing the return columns with
--     out_ so they can never collide with any table's column names, no
--     matter what the function body later touches. The Dart caller
--     (SupabaseEventRepository.requestOrJoinGroupByCode in
--     lib/event_store.dart) reads out_group_id/out_group_name/out_status.
drop function if exists public.request_or_join_group(text);
create or replace function public.request_or_join_group(p_code text)
returns table(out_group_id uuid, out_group_name text, out_status text)
language plpgsql security definer set search_path = public as $$
declare target record;
begin
  select id, name, is_private into target from groups where code = upper(trim(p_code));
  if not found then raise exception 'Invalid group code'; end if;

  if exists (select 1 from group_members gm where gm.group_id = target.id and gm.user_id = auth.uid()) then
    return query select target.id, target.name, 'already_member'::text;
    return;
  end if;

  if not target.is_private then
    insert into group_members (group_id, user_id) values (target.id, auth.uid())
      on conflict (group_id, user_id) do nothing;
    return query select target.id, target.name, 'joined'::text;
    return;
  end if;

  insert into group_join_requests (group_id, requester_id, status)
    values (target.id, auth.uid(), 'pending')
    on conflict (group_id, requester_id) do update set status = 'pending', created_at = now();
  return query select target.id, target.name, 'pending'::text;
end $$;

-- Lists pending requests for groups the CALLER created (their approval inbox).
create or replace function public.list_pending_join_requests()
returns table(
  request_id uuid, group_id uuid, group_name text,
  requester_id uuid, requester_name text, requester_department text, created_at timestamptz
)
language sql security definer set search_path = public as $$
  select gjr.id, gjr.group_id, g.name, gjr.requester_id, p.display_name, p.department, gjr.created_at
  from group_join_requests gjr
  join groups g on g.id = gjr.group_id
  join profiles p on p.id = gjr.requester_id
  where g.created_by = auth.uid() and gjr.status = 'pending'
  order by gjr.created_at asc;
$$;

-- Accept or decline; only the group's creator may call this for their group.
create or replace function public.respond_to_join_request(request_id uuid, accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare req record;
begin
  select gjr.group_id, gjr.requester_id, g.created_by into req
    from group_join_requests gjr join groups g on g.id = gjr.group_id
    where gjr.id = request_id;
  if not found then raise exception 'Request not found'; end if;
  if req.created_by <> auth.uid() then raise exception 'Only the group creator can respond to requests'; end if;

  if accept then
    insert into group_members (group_id, user_id) values (req.group_id, req.requester_id)
      on conflict (group_id, user_id) do nothing;
    update group_join_requests set status = 'accepted' where id = request_id;
  else
    update group_join_requests set status = 'declined' where id = request_id;
  end if;
end $$;

-- ============================================================
-- User preferences (appearance), synced across devices.
-- theme_mode: 'system' | 'light' | 'dark'. ui_style: 'liquid' | 'solid'.
-- Both mirror the ThemeMode/UiStyle enum .name values used client-side.
-- Safe to re-run on an existing database.
-- ============================================================
alter table public.profiles add column if not exists theme_mode text not null default 'dark';
alter table public.profiles add column if not exists ui_style text not null default 'liquid';

-- ============================================================
-- Hotfix: stale wide-open policies from the original (pre-private-groups)
-- setup can still be active even after the Private groups block above has
-- been run, if it was ever applied out of order or only partially in the
-- SQL editor. Postgres RLS policies for the same command are OR'd
-- together, so an old permissive policy left in place defeats a newer,
-- more restrictive one sitting right next to it — this is exactly why
-- private groups could still show up in search (old "Authenticated can
-- view groups" on public.groups) and could still be self-joined directly,
-- bypassing the approval flow (old "Users join groups themselves" on
-- public.group_members). Unconditionally drop both old policy names here,
-- last, so this always wins regardless of what ran before it.
-- Safe/idempotent to re-run.
-- ============================================================
drop policy if exists "Authenticated can view groups" on public.groups;
drop policy if exists "Users join groups themselves" on public.group_members;

-- ============================================================
-- Group member roles (admin/member) + member list display info.
-- display_name/avatar_url are denormalized onto group_members at join
-- time (same convention as barangay_events.created_by_name) so the member
-- list never needs to read OTHER users' rows in `profiles`, which stays
-- locked to "select your own row only" — no new profiles policy needed.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.group_members add column if not exists role text not null default 'member';
alter table public.group_members add column if not exists display_name text;
alter table public.group_members add column if not exists avatar_url text;

do $$ begin
  if not exists (
    select 1 from pg_constraint where conname = 'group_members_role_check'
  ) then
    alter table public.group_members
      add constraint group_members_role_check check (role in ('admin', 'member'));
  end if;
end $$;

-- Backfill: every group's creator becomes an admin; everyone else's
-- display_name/avatar_url is filled in from their current profile (a
-- one-time snapshot — later profile edits don't retroactively update it,
-- same tradeoff barangay_events.created_by_name already made).
update public.group_members gm
set role = 'admin'
from public.groups g
where g.id = gm.group_id and g.created_by = gm.user_id and gm.role <> 'admin';

update public.group_members gm
set display_name = coalesce(p.display_name, p.email), avatar_url = p.avatar_url
from public.profiles p
where p.id = gm.user_id and gm.display_name is null;

-- Any admin can promote a fellow member to admin (or edit their own denorm
-- fields via the app's own update calls, which only ever touch `role`).
drop policy if exists "Admins promote members" on public.group_members;
create policy "Admins promote members"
  on public.group_members
  for update
  using (
    exists (
      select 1 from group_members admin_row
      where admin_row.group_id = group_members.group_id
        and admin_row.user_id = auth.uid()
        and admin_row.role = 'admin'
    )
  )
  with check (role in ('admin', 'member'));

-- Any admin can remove a regular member; only the group's creator can
-- remove a fellow admin. OR'd together with the existing "Members can
-- leave groups" self-delete policy above — both are intentionally
-- permissive and meant to coexist (self-leave vs. admin-removes-someone).
drop policy if exists "Admins remove members" on public.group_members;
create policy "Admins remove members"
  on public.group_members
  for delete
  using (
    exists (
      select 1 from group_members admin_row
      where admin_row.group_id = group_members.group_id
        and admin_row.user_id = auth.uid()
        and admin_row.role = 'admin'
    )
    and (
      group_members.role = 'member'
      or exists (
        select 1 from groups g
        where g.id = group_members.group_id and g.created_by = auth.uid()
      )
    )
  );

-- Row visibility for group_members stays as broad as it already was
-- ("Authenticated can view memberships", further up this file) — group
-- membership rows (and therefore member COUNTS) need to stay visible for
-- groups a user hasn't joined yet, since searchGroups shows "N members"
-- on results the caller isn't a member of. Tightening that to
-- members-only would silently zero out those counts. Instead, the new
-- display_name/avatar_url columns are only ever read through
-- list_group_members() below, which checks membership itself before
-- returning them — the raw columns exist for storage/denormalization,
-- not for direct client selects.

-- Full member roster (with names/avatars) for a group, callable only by
-- one of that group's own members. Security definer so it can read
-- display_name/avatar_url regardless of table-level grants.
-- Reads display_name/avatar_url LIVE from profiles (via a left join),
-- falling back to the group_members snapshot columns only if a profile
-- row is somehow missing. Originally this read the snapshot columns
-- directly, which meant a member's own profile edits (name, and
-- especially avatar — see avatar_picker_page.dart) never showed up in
-- any group's roster after the fact; being security definer, this
-- function can read every member's profiles row regardless of the
-- "select your own row only" RLS policy, so there was never a need for
-- the snapshot in the first place. The group_members.display_name/
-- avatar_url columns are left in place (still written at join time) but
-- are now dead weight for this read path — harmless, not worth a
-- migration to drop them.
-- member_account_role is the person's app-wide role (citizen/lgu_member/
-- superadmin, from profiles.role) — NOT the same thing as member_role
-- (their admin/member standing within THIS group). Added so the member
-- list can show each person's account-role badge (RoleAvatarFrame in the
-- Flutter app), alongside their existing group-admin star.
create or replace function public.list_group_members(p_group_id uuid)
returns table(
  member_user_id uuid, member_display_name text, member_avatar_url text,
  member_role text, member_joined_at timestamptz, member_account_role text
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (
    select 1 from group_members gm where gm.group_id = p_group_id and gm.user_id = auth.uid()
  ) then
    raise exception 'Not a member of this group';
  end if;

  return query
    select
      gm.user_id,
      coalesce(p.display_name, p.email, gm.display_name),
      coalesce(p.avatar_url, gm.avatar_url),
      gm.role,
      gm.joined_at,
      coalesce(p.role, 'citizen')
    from group_members gm
    left join profiles p on p.id = gm.user_id
    where gm.group_id = p_group_id
    order by (gm.role = 'admin') desc, coalesce(p.display_name, gm.display_name) asc nulls last;
end $$;

-- request_or_join_group's instant-join path and respond_to_join_request's
-- accept path both insert group_members rows on the joiner's behalf; both
-- are security definer, so they can read the joiner's profile directly to
-- fill in display_name/avatar_url without needing a profiles policy change.
create or replace function public.request_or_join_group(p_code text)
returns table(out_group_id uuid, out_group_name text, out_status text)
language plpgsql security definer set search_path = public as $$
declare target record; joiner record;
begin
  select id, name, is_private into target from groups where code = upper(trim(p_code));
  if not found then raise exception 'Invalid group code'; end if;

  if exists (select 1 from group_members gm where gm.group_id = target.id and gm.user_id = auth.uid()) then
    return query select target.id, target.name, 'already_member'::text;
    return;
  end if;

  if not target.is_private then
    select coalesce(display_name, email) as name, avatar_url into joiner from profiles where id = auth.uid();
    insert into group_members (group_id, user_id, role, display_name, avatar_url)
      values (target.id, auth.uid(), 'member', joiner.name, joiner.avatar_url)
      on conflict (group_id, user_id) do nothing;
    return query select target.id, target.name, 'joined'::text;
    return;
  end if;

  insert into group_join_requests (group_id, requester_id, status)
    values (target.id, auth.uid(), 'pending')
    on conflict (group_id, requester_id) do update set status = 'pending', created_at = now();
  return query select target.id, target.name, 'pending'::text;
end $$;

create or replace function public.respond_to_join_request(request_id uuid, accept boolean)
returns void language plpgsql security definer set search_path = public as $$
declare req record; joiner record;
begin
  select gjr.group_id, gjr.requester_id, g.created_by into req
    from group_join_requests gjr join groups g on g.id = gjr.group_id
    where gjr.id = request_id;
  if not found then raise exception 'Request not found'; end if;
  if req.created_by <> auth.uid() then raise exception 'Only the group creator can respond to requests'; end if;

  if accept then
    select coalesce(display_name, email) as name, avatar_url into joiner from profiles where id = req.requester_id;
    insert into group_members (group_id, user_id, role, display_name, avatar_url)
      values (req.group_id, req.requester_id, 'member', joiner.name, joiner.avatar_url)
      on conflict (group_id, user_id) do nothing;
    update group_join_requests set status = 'accepted' where id = request_id;
  else
    update group_join_requests set status = 'declined' where id = request_id;
  end if;
end $$;

-- ============================================================
-- User roles + permissions (July 2026).
-- citizen (default, self-registers in the app) | lgu_member (registers via
-- the separate GitHub Pages admin portal, docs/lgu-admin/, and needs
-- superadmin approval — or is created directly by a superadmin, see below)
-- | superadmin (approves LGU applications and is the only role that can
-- post Public events; originally a single account, but a superadmin can
-- now create additional superadmin/lgu_member accounts directly from the
-- dashboard's "Add account" card — see
-- supabase/functions/admin-create-account).
-- Citizens can only ever create Personal events and cannot create groups.
-- LGU members can create groups and post Group events, but not Public.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.profiles add column if not exists role text not null default 'citizen';
alter table public.profiles add column if not exists lgu_request_status text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_role_check') then
    alter table public.profiles add constraint profiles_role_check
      check (role in ('citizen', 'lgu_member', 'superadmin'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'profiles_lgu_status_check') then
    alter table public.profiles add constraint profiles_lgu_status_check
      check (lgu_request_status is null or lgu_request_status in ('pending', 'approved', 'rejected'));
  end if;
end $$;

-- Stops a user granting themselves a role/LGU status through the normal
-- "update your own profile" path — that RLS policy (further up this file)
-- is, and should stay, wide open on auth.uid() = id for every OTHER
-- column. Only the two security-definer functions below may change role/
-- lgu_request_status, via a session-local flag they set immediately
-- before their own UPDATE — any UPDATE that doesn't set that flag
-- (i.e. every ordinary client write) has these two columns silently
-- forced back to their previous value instead of erroring, since the
-- app's normal profile-save call also touches this row and shouldn't
-- fail just because it isn't role-aware.
create or replace function public.guard_profile_role_columns()
returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('app.bypass_role_guard', true), 'off') <> 'on' then
    new.role := old.role;
    new.lgu_request_status := old.lgu_request_status;
  end if;
  return new;
end $$;

drop trigger if exists guard_profile_role_columns on public.profiles;
create trigger guard_profile_role_columns
  before update on public.profiles
  for each row execute function public.guard_profile_role_columns();

-- Self-service: a signed-in user (from the main app OR the LGU admin
-- portal) applies for LGU verification. Callable again after a rejection
-- to re-apply.
create or replace function public.request_lgu_status(p_department text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Not signed in'; end if;
  perform set_config('app.bypass_role_guard', 'on', true);
  update profiles
    set lgu_request_status = 'pending',
        department = coalesce(nullif(trim(p_department), ''), department)
    where id = auth.uid();
end $$;

-- Superadmin-only: everyone currently awaiting approval.
create or replace function public.list_pending_lgu_applications()
returns table(
  user_id uuid, email text, display_name text, department text, requested_at timestamptz
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can view LGU applications';
  end if;
  return query
    select p.id, p.email, p.display_name, p.department, p.updated_at
    from profiles p
    where p.lgu_request_status = 'pending'
    order by p.updated_at asc;
end $$;

-- Superadmin-only: approve (-> role = lgu_member) or reject an application.
create or replace function public.respond_to_lgu_application(p_user_id uuid, p_approve boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can respond to LGU applications';
  end if;
  perform set_config('app.bypass_role_guard', 'on', true);
  if p_approve then
    update profiles set role = 'lgu_member', lgu_request_status = 'approved' where id = p_user_id;
  else
    update profiles set lgu_request_status = 'rejected' where id = p_user_id;
  end if;
end $$;

-- Event creation, gated by role: Public is superadmin-only; Group
-- (shared) needs lgu_member or superadmin; Personal is open to everyone
-- signed in. Replaces the older, role-blind "Authenticated insert own
-- events" policy.
drop policy if exists "Authenticated insert own events" on public.barangay_events;
drop policy if exists "Role-gated event creation" on public.barangay_events;
create policy "Role-gated event creation"
  on public.barangay_events
  for insert
  with check (
    auth.uid() is not null
    and created_by_id = auth.uid()
    and (
      event_type = 'personal'
      or (event_type = 'shared' and exists (
            select 1 from profiles p where p.id = auth.uid() and p.role in ('lgu_member', 'superadmin')))
      or (event_type = 'public' and exists (
            select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin'))
    )
  );

-- Group creation: LGU members and the superadmin only — "create a gc" is
-- an LGU-level permission; citizens can still join existing groups by
-- search/code, just not create new ones.
drop policy if exists "Users create their groups" on public.groups;
drop policy if exists "LGU members create groups" on public.groups;
create policy "LGU members create groups"
  on public.groups
  for insert
  with check (
    auth.uid() = created_by
    and exists (select 1 from profiles p where p.id = auth.uid() and p.role in ('lgu_member', 'superadmin'))
  );

-- One-time seed: mark the app's single superadmin account by email. Only
-- takes effect once that email has actually signed up (via the app or the
-- LGU admin portal) and has a profiles row — re-run this block after that
-- if it doesn't seem to have taken effect yet. Needs the bypass flag like
-- the RPCs above, since guard_profile_role_columns otherwise resets any
-- UPDATE's role/lgu_request_status back to their old value — including a
-- plain SQL-editor UPDATE, not just app-side writes.
-- (Retired October 2026 — the superadmin is now set once by the "Admin role +
-- one real superadmin" block at the end of this file, and every former
-- superadmin became an admin. Re-promoting the old account here would undo
-- that on a full re-run of this file.)

-- ============================================================
-- Event editing (July 2026).
-- The event's creator, or an admin of the group it's posted to (for
-- Group events), can now fully edit it — title/location/description/
-- date(s)/time(s)/type/group, not just RSVP status. Also adds per-day
-- time-of-day overrides for multi-day events (see DailyOverride in
-- lib/event_store.dart) — e.g. day 1 all day, day 2 just 1-5 PM.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.barangay_events add column if not exists daily_overrides jsonb not null default '[]'::jsonb;

-- Replaces the old "Authenticated update events" policy, which let ANY
-- signed-in user update ANY event row — harmless back when the only
-- update path was updateAttendanceStatus, but not once full content
-- editing existed. Creator can always edit their own; for a Group event,
-- any admin of that specific group can too (see [[project-event-sharing-model]]
-- for why "promote to admin" already existing was reused here rather than
-- inventing a separate edit-permission concept).
drop policy if exists "Authenticated update events" on public.barangay_events;
drop policy if exists "Creator or group admin can edit events" on public.barangay_events;
create policy "Creator or group admin can edit events"
  on public.barangay_events
  for update
  using (
    created_by_id = auth.uid()
    or (
      event_type = 'shared'
      and group_id is not null
      and exists (
        select 1 from group_members gm
        where gm.group_id = barangay_events.group_id
          and gm.user_id = auth.uid()
          and gm.role = 'admin'
      )
    )
  )
  with check (
    created_by_id = auth.uid()
    or (
      event_type = 'shared'
      and group_id is not null
      and exists (
        select 1 from group_members gm
        where gm.group_id = barangay_events.group_id
          and gm.user_id = auth.uid()
          and gm.role = 'admin'
      )
    )
  );

-- ============================================================
-- Language preference (July 2026).
-- Synced like theme_mode/ui_style (targeted UPDATE from the app, not a
-- security-definer RPC — this isn't security-sensitive like role/
-- lgu_request_status, so it doesn't need guard_profile_role_columns'
-- protection). 'en' (English) or 'fil' (Filipino) — see ThemeController's
-- locale handling in lib/theme_controller.dart.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.profiles add column if not exists language text not null default 'en';

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_language_check') then
    alter table public.profiles add constraint profiles_language_check
      check (language in ('en', 'fil'));
  end if;
end $$;

-- ============================================================
-- LGU-admin dashboard: full user list + role management (July 2026).
-- Broader than list_pending_lgu_applications/respond_to_lgu_application
-- (which only cover the apply -> approve/reject flow) — this lets the
-- superadmin browse every account and change ANY user's role directly.
-- Safe to re-run on an existing database.
-- ============================================================

-- Superadmin-only: every user, for the dashboard's "All Users" table.
create or replace function public.list_all_users()
returns table(
  user_id uuid, email text, display_name text, department text,
  phone_number text, role text, lgu_request_status text, created_at timestamptz
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can list all users';
  end if;
  return query
    select p.id, p.email, p.display_name, p.department, p.phone_number,
           p.role, p.lgu_request_status, p.created_at
    from profiles p
    order by p.created_at desc;
end $$;

-- Superadmin-only: the groups a given user belongs to — fetched on demand
-- when the dashboard's "View" details row is expanded for that user, not
-- upfront for everyone in list_all_users().
create or replace function public.list_user_groups(p_user_id uuid)
returns table(group_id uuid, group_name text, member_role text, joined_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can view another user''s groups';
  end if;
  return query
    select g.id, g.name, gm.role, gm.joined_at
    from group_members gm
    join groups g on g.id = gm.group_id
    where gm.user_id = p_user_id
    order by gm.joined_at asc;
end $$;

-- Superadmin-only: set any user's role directly (citizen/lgu_member/
-- superadmin), independent of the apply/approve LGU flow. Two safeguards:
-- can't change your own role (locks you out of the dashboard with no way
-- back short of direct DB access) and can't demote the last remaining
-- superadmin (would leave zero accounts able to approve/manage anything).
create or replace function public.admin_set_user_role(p_user_id uuid, p_role text)
returns void language plpgsql security definer set search_path = public as $$
declare
  target_current_role text;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can change roles';
  end if;
  if p_role not in ('citizen', 'lgu_member', 'superadmin') then
    raise exception 'Invalid role: %', p_role;
  end if;
  if p_user_id = auth.uid() then
    raise exception 'You cannot change your own role';
  end if;

  select role into target_current_role from profiles where id = p_user_id;
  if target_current_role is null then
    raise exception 'User not found';
  end if;

  if target_current_role = 'superadmin' and p_role <> 'superadmin'
     and (select count(*) from profiles where role = 'superadmin') <= 1 then
    raise exception 'Cannot remove the last remaining superadmin';
  end if;

  perform set_config('app.bypass_role_guard', 'on', true);
  update profiles
    set role = p_role,
        lgu_request_status = case
          when p_role = 'lgu_member' then 'approved'
          when p_role = 'citizen' then null
          else lgu_request_status
        end
    where id = p_user_id;
end $$;

-- ============================================================
-- Group join policy: "requires approval" independent of "private"
-- (July 2026). Previously is_private did double duty — hidden from
-- search AND "needs approval to join" were the same flag. Now a group
-- can be any combination: public+open (old public default), public+
-- approval-gated (discoverable, but an admin must accept requests),
-- private+open (hidden, but anyone with the code joins instantly), or
-- private+approval-gated (old private default).
-- Safe to re-run on an existing database.
-- ============================================================

-- One-time backfill, guarded so re-running this file later (after an
-- admin has since used admin_set_group_requires_approval to pick their
-- own value) never clobbers that choice — it only runs the moment the
-- column is first added.
do $$ begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'groups' and column_name = 'requires_approval'
  ) then
    alter table public.groups add column requires_approval boolean not null default false;
    update public.groups set requires_approval = true where is_private = true;
  end if;
end $$;

-- Join-by-code now branches on requires_approval instead of is_private.
create or replace function public.request_or_join_group(p_code text)
returns table(out_group_id uuid, out_group_name text, out_status text)
language plpgsql security definer set search_path = public as $$
declare target record; joiner record;
begin
  select id, name, requires_approval into target from groups where code = upper(trim(p_code));
  if not found then raise exception 'Invalid group code'; end if;

  if exists (select 1 from group_members gm where gm.group_id = target.id and gm.user_id = auth.uid()) then
    return query select target.id, target.name, 'already_member'::text;
    return;
  end if;

  if not target.requires_approval then
    select coalesce(display_name, email) as name, avatar_url into joiner from profiles where id = auth.uid();
    insert into group_members (group_id, user_id, role, display_name, avatar_url)
      values (target.id, auth.uid(), 'member', joiner.name, joiner.avatar_url)
      on conflict (group_id, user_id) do nothing;
    return query select target.id, target.name, 'joined'::text;
    return;
  end if;

  insert into group_join_requests (group_id, requester_id, status)
    values (target.id, auth.uid(), 'pending')
    on conflict (group_id, requester_id) do update set status = 'pending', created_at = now();
  return query select target.id, target.name, 'pending'::text;
end $$;

-- Search-result join (no code — the group's own id, since it's already
-- discoverable). Only meaningful for public groups; a private group must
-- still be joined via its code, which is the whole point of hiding it.
create or replace function public.request_or_join_group_by_id(p_group_id uuid)
returns table(out_group_id uuid, out_group_name text, out_status text)
language plpgsql security definer set search_path = public as $$
declare target record; joiner record;
begin
  select id, name, is_private, requires_approval into target from groups where id = p_group_id;
  if not found then raise exception 'Group not found'; end if;
  if target.is_private then
    raise exception 'This group is private — join it with its code instead';
  end if;

  if exists (select 1 from group_members gm where gm.group_id = target.id and gm.user_id = auth.uid()) then
    return query select target.id, target.name, 'already_member'::text;
    return;
  end if;

  if not target.requires_approval then
    select coalesce(display_name, email) as name, avatar_url into joiner from profiles where id = auth.uid();
    insert into group_members (group_id, user_id, role, display_name, avatar_url)
      values (target.id, auth.uid(), 'member', joiner.name, joiner.avatar_url)
      on conflict (group_id, user_id) do nothing;
    return query select target.id, target.name, 'joined'::text;
    return;
  end if;

  insert into group_join_requests (group_id, requester_id, status)
    values (target.id, auth.uid(), 'pending')
    on conflict (group_id, requester_id) do update set status = 'pending', created_at = now();
  return query select target.id, target.name, 'pending'::text;
end $$;

-- Any admin of the group (not just its creator/a superadmin) can change
-- this — it's an ordinary group setting, not a trust/verification signal.
create or replace function public.admin_set_group_requires_approval(p_group_id uuid, p_requires_approval boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (
    select 1 from group_members where group_id = p_group_id and user_id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Only an admin of this group can change its join settings';
  end if;
  update groups set requires_approval = p_requires_approval where id = p_group_id;
end $$;

-- Tightens the group_members INSERT policy now that every join path
-- (open or approval-gated, public or private) goes through one of the
-- two RPCs above, or respond_to_join_request's accept step — all three
-- are security definer and so bypass this policy entirely. The only
-- direct client-side insert left is createGroup's own bootstrap row
-- (the new creator, inserting themselves as admin of the group they
-- just created). This closes a real gap the old, broader policy left
-- open: it only checked "is this group public, or mine" and never
-- pinned the `role` column, so any signed-in user could previously
-- insert themselves directly as 'admin' of any public group and use the
-- existing "Admins promote/remove members" policies to take it over.
drop policy if exists "Users join public groups or their own" on public.group_members;
drop policy if exists "Creator bootstraps their own admin row" on public.group_members;
create policy "Creator bootstraps their own admin row"
  on public.group_members
  for insert
  with check (
    auth.uid() = user_id
    and role = 'admin'
    and exists (select 1 from groups g where g.id = group_id and g.created_by = auth.uid())
  );

-- ============================================================
-- Display-size preference synced across devices (July 2026).
-- Previously local-only (SharedPreferences), by design, so a phone and a
-- kiosk signed into the same account could each keep their own size —
-- now synced like theme_mode/ui_style/language instead, so a kiosk device
-- (or a reinstall) doesn't need the size re-picked from scratch every
-- time. 'auto' | 'mobile' | 'tablet' | 'windows' — mirrors DisplayMode's
-- .name values client-side (lib/responsive_scale.dart).
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.profiles add column if not exists display_mode text not null default 'auto';

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_display_mode_check') then
    alter table public.profiles add constraint profiles_display_mode_check
      check (display_mode in ('auto', 'mobile', 'tablet', 'windows'));
  end if;
end $$;

-- ============================================================
-- Kiosk mode (July 2026). A superadmin-designated account gets a
-- one-tap "Enable Kiosk Mode" affordance in the app — a stripped-down,
-- full-screen calendar + upcoming-events view meant for an unattended
-- public display (e.g. at the barangay hall), with no Add Event button
-- and no navigation menu. Purely an app-side UI mode: is_kiosk_account
-- doesn't grant or remove any permission, it only controls whether that
-- entry point shows up. See supabase/functions and docs/lgu-admin's All
-- Users table for how a superadmin flips it.
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.profiles add column if not exists is_kiosk_account boolean not null default false;

create or replace function public.admin_set_kiosk_account(p_user_id uuid, p_is_kiosk boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can designate a kiosk account';
  end if;
  update profiles set is_kiosk_account = p_is_kiosk where id = p_user_id;
end $$;

-- Widened to also return is_kiosk_account for the dashboard's All Users
-- table — return-shape change needs a drop first (create or replace
-- can't alter an existing function's output columns).
drop function if exists public.list_all_users();
create or replace function public.list_all_users()
returns table(
  user_id uuid, email text, display_name text, department text,
  phone_number text, role text, lgu_request_status text, created_at timestamptz,
  is_kiosk_account boolean
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can list all users';
  end if;
  return query
    select p.id, p.email, p.display_name, p.department, p.phone_number,
           p.role, p.lgu_request_status, p.created_at, p.is_kiosk_account
    from profiles p
    order by p.created_at desc;
end $$;

-- ============================================================
-- Group verification badge + ownership transfer (July 2026).
-- Any lgu_member can name a public group anything, including something
-- official-sounding ("Barangay Health Office") — is_verified is a purely
-- informational badge (no permission changes) so citizens can tell a real
-- department's group apart from a same-named impostor. Ownership transfer
-- exists so a group isn't permanently stuck with an absentee owner after
-- staff turnover (only created_by can currently delete the group or
-- remove a fellow admin).
-- Safe to re-run on an existing database.
-- ============================================================

alter table public.groups add column if not exists is_verified boolean not null default false;

-- Superadmin-only: mark/unmark a group as verified/official.
create or replace function public.admin_set_group_verified(p_group_id uuid, p_verified boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can verify a group';
  end if;
  update groups set is_verified = p_verified where id = p_group_id;
end $$;

-- Hands a group's creator-only privileges to another of its members.
-- Callable by the group's CURRENT creator, or a superadmin as a fallback
-- for a group whose creator already left/was demoted and can't do this
-- themselves. The new owner must already be a member — they're promoted
-- to admin as part of the handoff, since owning a group without being
-- able to manage it wouldn't make sense.
create or replace function public.transfer_group_ownership(p_group_id uuid, p_new_owner_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  current_owner uuid;
  caller_is_superadmin boolean;
begin
  select created_by into current_owner from groups where id = p_group_id;
  if current_owner is null then
    raise exception 'Group not found';
  end if;

  select exists(select 1 from profiles where id = auth.uid() and role = 'superadmin')
    into caller_is_superadmin;

  if auth.uid() <> current_owner and not caller_is_superadmin then
    raise exception 'Only the group''s current owner (or a superadmin) can transfer ownership';
  end if;

  if p_new_owner_id = current_owner then
    raise exception 'That member is already the owner';
  end if;

  if not exists (
    select 1 from group_members where group_id = p_group_id and user_id = p_new_owner_id
  ) then
    raise exception 'The new owner must already be a member of this group';
  end if;

  update groups set created_by = p_new_owner_id where id = p_group_id;
  update group_members set role = 'admin' where group_id = p_group_id and user_id = p_new_owner_id;
end $$;

-- ============================================================
-- Event reminders (July 2026). A user picks 'off' | '1h' | '1d' in
-- Settings — synced across devices like theme_mode/ui_style/language/
-- display_mode. Delivery is push-based (Firebase), driven by a scheduled
-- Edge Function (supabase/functions/send-event-reminders) rather than a
-- database webhook, since "remind me before this starts" is a
-- time-based condition, not a row-change event.
--
-- Reminders can't ride the existing public-events/group-<id> FCM topics
-- (see push_notifications.dart) — those broadcast to every subscriber
-- regardless of that person's own reminder_preference, and a Personal
-- event has no group/topic to broadcast to at all. Instead each device
-- also subscribes to its own account's topic ('user-<uid>', see
-- push_notifications.dart's userTopic()), and the Edge Function sends
-- each qualifying (user, event) reminder individually to that topic.
--
-- One-time setup this SQL block genuinely can't do for you (Postgres has
-- no way to set its own secrets from inside a migration):
--   1. supabase functions deploy send-event-reminders --use-api --no-verify-jwt
--      The --no-verify-jwt is REQUIRED, not optional. This function is called
--      by pg_cron with 'Bearer <reminder_cron_secret>' — a random string, not
--      a JWT. Left verify_jwt on, Supabase's gateway rejects that with 401
--      before the function's own auth check (index.ts) ever runs, and every
--      reminder silently fails. Confirmed August 2026: the live deployment had
--      verify_jwt=true because this line was missing the flag, which is why no
--      reminder had ever been delivered. Verify after deploying with
--      `supabase functions list` — this slug must show "verify_jwt":false.
--   2. supabase secrets set "REMINDER_CRON_SECRET=<a random string>"
--      (reuses the same FCM_SERVICE_ACCOUNT_JSON_B64 secret already set
--      up for send-event-notification — no separate Firebase credential
--      needed)
--   3. Run this once in the SQL Editor, using the *same* random string as
--      step 2 (confirmed on hosted Supabase: `alter database ... set
--      app.foo = ...` is blocked with "permission denied to set
--      parameter", even for the postgres role — Vault is the actual
--      supported way to hand a cron job a secret):
--        select vault.create_secret('<the same random string from step 2>', 'reminder_cron_secret');
--      Only run this once — `name` is unique, so calling it again raises
--      a duplicate-key error. To rotate the value later, use
--      `select vault.update_secret(id, new_secret)` (look up id via
--      `select id from vault.decrypted_secrets where name = 'reminder_cron_secret'`)
--      instead of calling create_secret again.
--
-- IMPORTANT: found via code review (July 2026) that this cron job was
-- documented here as a manual step but NEVER ACTUALLY CREATED — nothing
-- in this repo or the live project was invoking send-event-reminders on
-- any schedule, so reminders have never been sent. The cron.schedule call
-- below fixes that; it's idempotent (cron.schedule with an existing job
-- name updates it in place) and safe to re-run.
-- ============================================================

create extension if not exists pg_cron;
create extension if not exists pg_net;

select cron.schedule(
  'send-event-reminders',
  '*/15 * * * *',
  $cron$
  select net.http_post(
    url := 'https://xuxnoydakqembrytdbyz.supabase.co/functions/v1/send-event-reminders',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || (
        select decrypted_secret from vault.decrypted_secrets where name = 'reminder_cron_secret'
      )
    )
  );
  $cron$
);

alter table public.profiles add column if not exists reminder_preference text not null default 'off';

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_reminder_preference_check') then
    alter table public.profiles add constraint profiles_reminder_preference_check
      check (reminder_preference in ('off', '1h', '1d'));
  end if;
end $$;

-- Makes delivery idempotent: the cron job's lookahead window is
-- deliberately wider than its own run interval (so a slow/delayed run
-- never skips an event), which means consecutive runs' windows overlap
-- and would otherwise re-notify the same person twice for the same
-- event. Recording what's already been sent — and having
-- list_due_event_reminders below exclude it — closes that gap. Not
-- exposed to the app/PostgREST at all: no select/insert policy means no
-- access under RLS for ordinary users; only the Edge Function's
-- service-role client ever touches this table.
create table if not exists public.event_reminders_sent (
  event_id text not null references public.barangay_events(id) on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  reminder_window text not null,
  sent_at timestamptz not null default now(),
  primary key (event_id, user_id, reminder_window)
);
alter table public.event_reminders_sent enable row level security;

-- Service-role only (see the table comment above) — revoked from every
-- ordinary Postgres role so it can't be called via the public REST API,
-- where it would otherwise leak every user's reminder_preference and
-- upcoming-event visibility to any authenticated caller.
-- (Superseded by the "Reminder timing fix" block at the end of this file,
-- which adds a result column — the drop keeps a full re-run of this file
-- from failing on "cannot change return type" before reaching that block.)
drop function if exists public.list_due_event_reminders(text);
create or replace function public.list_due_event_reminders(p_window text)
returns table(
  user_id uuid, event_id text, event_title text, event_start timestamptz,
  event_location text, event_type text, group_name text
)
language plpgsql security definer set search_path = public as $$
declare
  window_start timestamptz;
  window_end timestamptz;
begin
  -- `barangay_events.start_time` is stored the same "naive local wall-clock
  -- value, mislabeled as UTC" way the whole app already treats it (see
  -- BarangayEvent.startTime / event_store.dart — never .toUtc()'d before
  -- being written). Comparing it against plain now() would silently be off
  -- by the Philippines' UTC+8 offset — `now() at time zone 'Asia/Manila'`
  -- re-labels the current real moment using that exact same convention
  -- (a naive PHT wall-clock value, then reinterpreted as if it were UTC),
  -- so both sides of the comparison agree on what "the same convention"
  -- means, rather than introducing real timezone-awareness for the first
  -- time just in this one function.
  if p_window = '1h' then
    window_start := (now() at time zone 'Asia/Manila') + interval '50 minutes';
    window_end := (now() at time zone 'Asia/Manila') + interval '70 minutes';
  elsif p_window = '1d' then
    window_start := (now() at time zone 'Asia/Manila') + interval '23 hours';
    window_end := (now() at time zone 'Asia/Manila') + interval '25 hours';
  else
    raise exception 'Invalid window: %', p_window;
  end if;

  return query
    select p.id, e.id, e.title, e.start_time, e.location, e.event_type, e.group_name
    from barangay_events e
    join profiles p on p.reminder_preference = p_window
    where e.start_time between window_start and window_end
      and (
        e.event_type = 'public'
        or (e.event_type = 'personal' and e.created_by_id = p.id)
        or (e.event_type = 'shared' and e.group_id is not null and exists (
              select 1 from group_members gm where gm.group_id = e.group_id and gm.user_id = p.id))
      )
      and not exists (
        select 1 from event_reminders_sent ers
        where ers.event_id = e.id and ers.user_id = p.id and ers.reminder_window = p_window
      );
end $$;

revoke all on function public.list_due_event_reminders(text) from public, anon, authenticated;

-- ============================================================
-- App store reviews (July 2026) — backs docs/store/index.html, the
-- Play-Store-style hub listing eCalendar (and, as "Coming Soon" cards
-- with no data behind them yet, the rest of the eBongabong app family).
-- The store page is a plain static site with no sign-in, so this table
-- is intentionally readable AND insertable by anyone (`anon` role) —
-- same trust model already used by docs/lgu-admin/index.html talking to
-- Supabase directly with the public anon key. There is no update/delete
-- policy for anon at all, so a review, once posted, can't be edited or
-- removed by the person who left it (or anyone else) short of an admin
-- acting directly in the Supabase dashboard — deliberately simple for a
-- v1 with no accounts to tie edit-rights to.
--
-- Not linked to `profiles`/`auth.users` at all — reviewers are always
-- anonymous site visitors, not signed-in app users, so `reviewer_name`
-- is free-text the visitor optionally types in, not a real identity.
create table if not exists public.app_reviews (
  id uuid primary key default gen_random_uuid(),
  app_id text not null,
  rating smallint not null check (rating between 1 and 5),
  reviewer_name text,
  comment text,
  created_at timestamptz not null default now()
);
alter table public.app_reviews enable row level security;

do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'app_reviews' and policyname = 'Anyone can read reviews') then
    create policy "Anyone can read reviews" on public.app_reviews for select using (true);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'app_reviews' and policyname = 'Anyone can post a review') then
    create policy "Anyone can post a review" on public.app_reviews for insert with check (true);
  end if;
end $$;

-- ============================================================
-- Auto-delete empty groups (July 2026). A group that loses its last
-- member (via leaveGroup/removeMember, both plain client-side deletes
-- against group_members — no single RPC choke point to hang a
-- client-side "check count then delete" off) is orphaned: nobody left who
-- could ever open it, rename it, or clean it up. Delete it automatically
-- instead, the same way guard_profile_role_columns (above) uses a plain
-- trigger rather than relying on every call site to remember a follow-up
-- step. The pending-join-request guard matters: group_join_requests rows
-- are never deleted on their own (status just becomes accepted/declined),
-- and cascade from groups — without the guard, the last member leaving
-- while someone's request is still pending would silently destroy that
-- request instead of leaving it to be declined normally.
-- ============================================================

create or replace function public.delete_group_if_empty()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from group_members where group_id = old.group_id)
     and not exists (
       select 1 from group_join_requests
       where group_id = old.group_id and status = 'pending'
     )
  then
    delete from groups where id = old.group_id;
  end if;
  return old;
end $$;

drop trigger if exists delete_group_if_empty on public.group_members;
create trigger delete_group_if_empty
  after delete on public.group_members
  for each row execute function public.delete_group_if_empty();

-- ============================================================
-- Group filter (calendar) preference (July 2026). Which of a signed-in
-- member's groups show as "Shared" events on the Calendar tab, persisted
-- per-account like theme/language already are (see profiles.theme_mode
-- etc. above) — synced across devices instead of a device-local setting.
-- Kept as its own column (not folded into the existing theme/appearance
-- preferences) since filter taps happen far more often than appearance
-- changes and are conceptually unrelated to them.
-- ============================================================

alter table public.profiles
  add column if not exists calendar_group_filter_ids jsonb not null default '[]'::jsonb;

-- The Flutter client now also watches its own group_members rows in
-- realtime (to notice "I was just added to a group" and reopen the event
-- stream — see main.dart's _listenToGroupMemberships) — barangay_events
-- was the only table already in this publication (line ~57).
alter publication supabase_realtime add table public.group_members;

-- ============================================================
-- Kiosk exit passcode (July 2026). Exiting kiosk mode now needs a 4-digit
-- passcode (see _buildKioskScaffold's exit button in main.dart), not just
-- a tap — a bit of friction so a passerby at an unattended public kiosk
-- can't casually back out of it. The passcode itself is never sent to the
-- client outside these RPCs: verify_kiosk_passcode returns only a
-- boolean, never the stored value. A lightweight lockout (5 wrong
-- attempts -> 60s cooldown) guards the obvious "mash all 10,000
-- combinations" attack without building a full audit/rate-limit system —
-- proportional to what this actually protects (a shared-device exit
-- gate), not a financial system.
-- ============================================================

alter table public.profiles
  add column if not exists kiosk_passcode text not null default '0000',
  add column if not exists kiosk_passcode_fail_count int not null default 0,
  add column if not exists kiosk_passcode_locked_until timestamptz;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_kiosk_passcode_check') then
    alter table public.profiles add constraint profiles_kiosk_passcode_check
      check (kiosk_passcode ~ '^[0-9]{4}$');
  end if;
end $$;

-- Callable by the signed-in kiosk account itself to confirm the passcode
-- typed on the exit dialog. Returns false (not an exception) on a simple
-- mismatch so the caller can show an inline "wrong passcode" error rather
-- than catching a thrown error for an expected, ordinary case; still
-- raises for the locked-out case since that's more of an exceptional
-- state worth distinguishing in the UI.
create or replace function public.verify_kiosk_passcode(p_passcode text)
returns boolean language plpgsql security definer set search_path = public as $$
declare
  row_locked_until timestamptz;
  row_passcode text;
begin
  select kiosk_passcode, kiosk_passcode_locked_until
    into row_passcode, row_locked_until
    from profiles where id = auth.uid();

  if row_locked_until is not null and row_locked_until > now() then
    raise exception 'Too many wrong attempts. Try again in a moment.';
  end if;

  if row_passcode = p_passcode then
    update profiles
      set kiosk_passcode_fail_count = 0, kiosk_passcode_locked_until = null
      where id = auth.uid();
    return true;
  end if;

  update profiles set kiosk_passcode_fail_count = kiosk_passcode_fail_count + 1,
    kiosk_passcode_locked_until = case
      when kiosk_passcode_fail_count + 1 >= 5 then now() + interval '60 seconds'
      else kiosk_passcode_locked_until
    end
    where id = auth.uid();
  return false;
end $$;

-- Self-service passcode change from the Security page — verifies the
-- current passcode server-side first (unlike a real password change,
-- which trusts the already-active Supabase session; a 4-digit passcode
-- has no such session-based guarantee of its own).
create or replace function public.set_own_kiosk_passcode(p_current text, p_new text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_new !~ '^[0-9]{4}$' then
    raise exception 'Passcode must be exactly 4 digits';
  end if;
  if not exists (select 1 from profiles where id = auth.uid() and kiosk_passcode = p_current) then
    raise exception 'Current passcode is incorrect';
  end if;
  update profiles
    set kiosk_passcode = p_new, kiosk_passcode_fail_count = 0, kiosk_passcode_locked_until = null
    where id = auth.uid();
end $$;

-- Superadmin-only reset (LGU-admin portal), mirroring admin_set_kiosk_account's
-- exact structure above — e.g. a kiosk device's staff forgot the passcode.
create or replace function public.admin_reset_kiosk_passcode(p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can reset a kiosk passcode';
  end if;
  update profiles
    set kiosk_passcode = '0000', kiosk_passcode_fail_count = 0, kiosk_passcode_locked_until = null
    where id = p_user_id;
end $$;

-- ============================================================
-- Event color labels (July 2026). An optional, user-chosen color for an
-- event card (like Google Calendar) — distinct from the existing
-- keyword-guessed tint (_getEventTint in main.dart) and the event-type
-- badge color (_eventTypeTint/_buildEventTypePill, Public/Group/Personal —
-- unrelated to this and left untouched). Stored as a short lookup key
-- (not a raw hex string) so the actual color values live in one place in
-- the Dart client (lib/event_colors.dart) and can be retuned later
-- without a data migration. Null means "no color chosen" — falls back to
-- the existing keyword-based tint for full backward compatibility with
-- every event created before this shipped.
-- ============================================================

alter table public.barangay_events add column if not exists color_key text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'barangay_events_color_key_check') then
    alter table public.barangay_events add constraint barangay_events_color_key_check
      check (color_key is null or color_key in
        ('tomato', 'tangerine', 'banana', 'basil', 'peacock', 'blueberry', 'grape', 'graphite'));
  end if;
end $$;

-- ============================================================
-- LGU locations (July 2026). A superadmin-curated list of common venues
-- ("Barangay Hall", "Covered Court", ...) offered as quick picks in Add
-- Event's Location field, so most events don't need free-text typing —
-- picking "Other" (or there being no locations yet at all) still falls
-- back to the existing plain text field. Anyone signed in can read the
-- list (they need it to see the dropdown); only a superadmin can add or
-- remove entries — managed from either the LGU admin web portal or the
-- in-app "Manage Locations" screen (Profile tab, superadmin-only), both
-- thin CRUD UIs over this same table.
-- ============================================================

create table if not exists public.lgu_locations (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id)
);
alter table public.lgu_locations enable row level security;

do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'lgu_locations' and policyname = 'Anyone signed in can read lgu_locations') then
    create policy "Anyone signed in can read lgu_locations" on public.lgu_locations
      for select using (auth.uid() is not null);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'lgu_locations' and policyname = 'Superadmin can manage lgu_locations') then
    create policy "Superadmin can manage lgu_locations" on public.lgu_locations
      for all using (
        exists (select 1 from profiles where id = auth.uid() and role = 'superadmin')
      ) with check (
        exists (select 1 from profiles where id = auth.uid() and role = 'superadmin')
      );
  end if;
end $$;

-- ============================================================
-- Event contact number (July 2026). An optional phone number shown
-- alongside "Posted By" on an event's detail page, with a Call button
-- (see lib/main.dart's _DetailInfoRow trailing slot). Pre-filled from the
-- poster's own profile.phone_number in Add Event, but stored per-event
-- (not read live off the profile) so it can be edited/cleared for a
-- specific event without touching the poster's actual profile.
-- ============================================================

alter table public.barangay_events add column if not exists contact_number text;

-- ============================================================
-- Event attachments (July 2026). Multiple files per event (pubmats,
-- photos, PDFs, etc.), replacing the old hasAttachment/attachmentType
-- columns on barangay_events, which the Flutter client never actually had
-- a real upload path for (every event ever created hard-coded
-- has_attachment = false) — see lib/event_store.dart's removal of those
-- two fields. has_attachment/attachment_type are left in place here
-- (dropping columns is a data-loss-risk step outside what this migration
-- should do unprompted) but are no longer read or written by the app;
-- drop them yourself later if you want.
--
-- Visibility piggybacks on barangay_events' own RLS: the exists()
-- subquery below runs under the calling role, so it only matches if that
-- role could already see the event itself (public/own-group/own-personal)
-- — no separate visibility rules to keep in sync as barangay_events'
-- own policies evolve.
-- ============================================================

insert into storage.buckets (id, name, public)
  values ('event-attachments', 'event-attachments', false)
  on conflict (id) do nothing;

create table if not exists public.event_attachments (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.barangay_events(id) on delete cascade,
  storage_path text not null,
  file_name text not null,
  mime_type text,
  size_bytes bigint,
  uploaded_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);
alter table public.event_attachments enable row level security;

do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'event_attachments' and policyname = 'read attachments for visible events') then
    create policy "read attachments for visible events" on public.event_attachments for select
      using (exists (select 1 from barangay_events be where be.id = event_attachments.event_id));
  end if;
  if not exists (select 1 from pg_policies where tablename = 'event_attachments' and policyname = 'creator can add attachments') then
    create policy "creator can add attachments" on public.event_attachments for insert
      with check (exists (select 1 from barangay_events be where be.id = event_attachments.event_id and be.created_by_id = auth.uid()));
  end if;
  if not exists (select 1 from pg_policies where tablename = 'event_attachments' and policyname = 'creator can delete their attachments') then
    create policy "creator can delete their attachments" on public.event_attachments for delete
      using (exists (select 1 from barangay_events be where be.id = event_attachments.event_id and be.created_by_id = auth.uid()));
  end if;
end $$;

-- storage.objects policies for the bucket itself — path convention is
-- '<event_id>/<uuid>-<filename>'.
do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'objects' and schemaname = 'storage' and policyname = 'read event attachment files') then
    create policy "read event attachment files" on storage.objects for select
      using (bucket_id = 'event-attachments' and exists (
        select 1 from public.event_attachments ea where ea.storage_path = storage.objects.name
      ));
  end if;
  if not exists (select 1 from pg_policies where tablename = 'objects' and schemaname = 'storage' and policyname = 'upload event attachment files') then
    create policy "upload event attachment files" on storage.objects for insert
      with check (bucket_id = 'event-attachments' and auth.uid() is not null);
  end if;
  if not exists (select 1 from pg_policies where tablename = 'objects' and schemaname = 'storage' and policyname = 'delete own event attachment files') then
    create policy "delete own event attachment files" on storage.objects for delete
      using (bucket_id = 'event-attachments' and owner = auth.uid());
  end if;
end $$;

-- ============================================================
-- Group renaming (September 2026).
-- Any admin of the group can rename it — same bar as the join-policy
-- toggle (admin_set_group_requires_approval), since a name is an ordinary
-- group setting. Security definer because `groups` has no UPDATE policy
-- for clients at all, and because the rename also has to rewrite the
-- denormalized barangay_events.group_name on every event already posted
-- to the group (event rows are otherwise only editable by their creator
-- or a group admin, and one admin renaming shouldn't fail halfway just
-- because they can't touch someone else's event row).
--
-- Note: those event-row updates DO reach the send-event-notification
-- webhook as UPDATEs. That function ignores UPDATEs whose only change is
-- group_name, so a rename doesn't push "X was updated" once per event —
-- redeploy it (supabase functions deploy send-event-notification) along
-- with running this block.
-- ============================================================
create or replace function public.rename_group(p_group_id uuid, p_name text)
returns void language plpgsql security definer set search_path = public as $$
declare
  new_name text := trim(coalesce(p_name, ''));
begin
  if not exists (
    select 1 from group_members where group_id = p_group_id and user_id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Only an admin of this group can rename it';
  end if;
  if new_name = '' then
    raise exception 'Group name cannot be empty';
  end if;
  if char_length(new_name) > 80 then
    raise exception 'Group name is too long (80 characters max)';
  end if;

  update groups set name = new_name where id = p_group_id;
  update barangay_events set group_name = new_name
    where group_id = p_group_id and group_name is distinct from new_name;
end $$;

-- ============================================================
-- Reminder timing fix + reminders on by default (September 2026).
--
-- WHY REMINDERS WERE LATE: event times are stored as Philippine
-- wall-clock time labeled as UTC (the app sends "10:00" with no offset,
-- and this database's TimeZone is UTC — see list_due_event_reminders'
-- older comment above). The live copy of list_due_event_reminders was an
-- even older version that compared those values against plain now(), so
-- every reminder went out 8 hours late: a 10:00 AM event's "1 hour
-- before" reminder arrived at 5:00 PM, and a "1 day before" reminder
-- arrived 17 hours before the event instead of 24. Confirmed from the
-- live event_reminders_sent log (September 2026).
--
-- This block replaces the reminder logic with one that is accurate to
-- the minute:
--   * "now" is expressed in the same stored convention before comparing;
--   * a reminder is due once (start - lead) has passed and the event
--     hasn't started yet, instead of a +/-10 minute window around the
--     target that a 15-minute cron could only approximate;
--   * the cron job runs every minute, but only calls the Edge Function
--     when something is actually due (has_due_event_reminders), so the
--     function isn't invoked 1,440 times a day for nothing;
--   * all-day events (stored 00:00-23:59) are reminded relative to
--     8:00 AM on their day, not midnight — otherwise "1 hour before" would
--     fire at 11 PM the night before and "1 day before" at midnight;
--   * rescheduling an event clears its sent-reminder records, so people
--     get reminded about the NEW time instead of never again.
--
-- It also makes reminders ON ("1 hour before") by default, for new
-- accounts and — once — for existing accounts still on "off".
--
-- After running this, redeploy the function (same flags as before):
--   supabase functions deploy send-event-reminders --use-api --no-verify-jwt
-- The SQL works with the previous deployment too (same column names);
-- the redeploy adds the clearer message text ("starts at 10:00 AM"),
-- high-priority delivery, and duplicate-safe sending.
-- ============================================================

-- Result columns keep their old names, plus event_all_day. Changing a
-- function's result columns requires dropping it first.
drop function if exists public.list_due_event_reminders(text);

create function public.list_due_event_reminders(p_window text)
returns table(
  user_id uuid, event_id text, event_title text, event_start timestamptz,
  event_location text, event_type text, group_name text, event_all_day boolean
)
language plpgsql security definer set search_path = public as $$
declare
  -- The current moment in the stored convention: Philippine wall-clock
  -- time labeled as UTC.
  v_now timestamptz := (now() at time zone 'Asia/Manila') at time zone 'UTC';
  v_lead interval;
begin
  if p_window = '1h' then
    v_lead := interval '1 hour';
  elsif p_window = '1d' then
    v_lead := interval '1 day';
  else
    raise exception 'Invalid window: %', p_window;
  end if;

  -- Every column reference is table-qualified: the output columns above
  -- are PL/pgSQL variables, and an unqualified user_id/event_id/etc.
  -- would be ambiguous (see the request_or_join_group lesson above).
  return query
    with upcoming as (
      select
        e.id, e.title, e.start_time, e.location, e.event_type,
        e.group_id, e.group_name, e.created_by_id,
        ((e.start_time at time zone 'UTC')::time = time '00:00'
          and (e.end_time at time zone 'UTC')::time = time '23:59') as all_day
      from barangay_events e
      -- Cheap pre-filter only; the exact "is it due" check is below.
      where e.start_time > v_now - interval '1 day'
        and e.start_time <= v_now + v_lead + interval '1 day'
    ),
    anchored as (
      select u.*,
        case when u.all_day then u.start_time + interval '8 hours' else u.start_time end as remind_at
      from upcoming u
    )
    select p.id, a.id, a.title, a.start_time, a.location, a.event_type, a.group_name, a.all_day
    from anchored a
    join profiles p on p.reminder_preference = p_window
    where a.remind_at - v_lead <= v_now
      and a.remind_at > v_now
      and (
        a.event_type = 'public'
        or (a.event_type = 'personal' and a.created_by_id = p.id)
        or (a.event_type = 'shared' and a.group_id is not null and exists (
              select 1 from group_members gm where gm.group_id = a.group_id and gm.user_id = p.id))
      )
      and not exists (
        select 1 from event_reminders_sent ers
        where ers.event_id = a.id and ers.user_id = p.id and ers.reminder_window = p_window
      );
end $$;

-- Cheap gate for the cron job below.
create or replace function public.has_due_event_reminders()
returns boolean language sql security definer set search_path = public as $$
  select exists (select 1 from list_due_event_reminders('1h'))
      or exists (select 1 from list_due_event_reminders('1d'));
$$;

-- Recreating a function resets its grants, so re-revoke (service-role /
-- cron only — see the original list_due_event_reminders comment).
revoke all on function public.list_due_event_reminders(text) from public, anon, authenticated;
revoke all on function public.has_due_event_reminders() from public, anon, authenticated;

-- Every minute instead of every 15, but only calls the Edge Function when
-- a reminder is actually due. cron.schedule with an existing job name
-- updates that job in place.
select cron.schedule(
  'send-event-reminders',
  '* * * * *',
  $cron$
  do $job$
  begin
    if public.has_due_event_reminders() then
      perform net.http_post(
        url := 'https://xuxnoydakqembrytdbyz.supabase.co/functions/v1/send-event-reminders',
        headers := jsonb_build_object(
          'Authorization', 'Bearer ' || (
            select decrypted_secret from vault.decrypted_secrets where name = 'reminder_cron_secret'
          )
        ),
        -- pg_net's default is 5s; a cold start plus a batch of sends can
        -- take longer, and a timed-out request may be cut off mid-batch.
        timeout_milliseconds := 30000
      );
    end if;
  end
  $job$;
  $cron$
);

-- pg_cron logs every run of every job to cron.job_run_details and never
-- prunes it; the every-minute job above adds 1,440 rows a day (it had
-- grown to 38 MB by Oct 2026). Keep a week of history for troubleshooting.
-- 16:00 UTC = midnight Manila. Only touches pg_cron's own log.
select cron.schedule(
  'cleanup-cron-history',
  '0 16 * * *',
  $cron$ delete from cron.job_run_details where end_time < now() - interval '7 days' $cron$
);

-- A rescheduled event should remind people about its new time. Security
-- definer because event_reminders_sent has no client policies at all, so
-- under the editing user's own RLS this delete would silently match
-- nothing.
create or replace function public.reset_event_reminders_on_reschedule()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.start_time is distinct from old.start_time or new.end_time is distinct from old.end_time then
    delete from event_reminders_sent where event_reminders_sent.event_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists reset_event_reminders_on_reschedule on public.barangay_events;
create trigger reset_event_reminders_on_reschedule
  after update of start_time, end_time on public.barangay_events
  for each row execute function public.reset_event_reminders_on_reschedule();

-- Reminders on by default. Guarded on the column default still being
-- 'off', so this runs exactly once: re-running this file later never
-- turns reminders back on for someone who has since chosen "Off".
do $$ begin
  if (select column_default from information_schema.columns
      where table_schema = 'public' and table_name = 'profiles' and column_name = 'reminder_preference')
     = '''off''::text' then
    alter table public.profiles alter column reminder_preference set default '1h';
    update public.profiles set reminder_preference = '1h' where reminder_preference = 'off';
  end if;
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Poster avatars on events + LGU admin portal back end (September 2026).
-- Safe to re-run on an existing database.
-- ============================================================

-- The poster's avatar (an assets/avatars/... path — a preset picture,
-- never a personal photo) is denormalized onto each event like
-- created_by_name, so every event card can show who posted it without a
-- profile lookup (profiles are only readable by their owner). A trigger
-- fills it on insert from the poster's profile — so events posted from an
-- older app version or the admin portal get it too — and another keeps it
-- current when someone changes their avatar.
alter table public.barangay_events add column if not exists created_by_avatar_url text;

create or replace function public.fill_event_creator_avatar()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.created_by_avatar_url := (select p.avatar_url from profiles p where p.id = new.created_by_id);
  return new;
end $$;

drop trigger if exists fill_event_creator_avatar on public.barangay_events;
create trigger fill_event_creator_avatar
  before insert on public.barangay_events
  for each row execute function public.fill_event_creator_avatar();

-- Security definer: a profile edit must update every one of that person's
-- events, which the editing user's own RLS wouldn't necessarily allow.
create or replace function public.sync_event_creator_avatar()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.avatar_url is distinct from old.avatar_url then
    update barangay_events set created_by_avatar_url = new.avatar_url
      where barangay_events.created_by_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists sync_event_creator_avatar on public.profiles;
create trigger sync_event_creator_avatar
  after update of avatar_url on public.profiles
  for each row execute function public.sync_event_creator_avatar();

-- Backfill events posted before this existed (idempotent).
update public.barangay_events e set created_by_avatar_url = p.avatar_url
  from public.profiles p
  where p.id = e.created_by_id and e.created_by_avatar_url is distinct from p.avatar_url;

-- ---- LGU admin portal (docs/lgu-admin/index.html) ----
-- All superadmin-only, checked inside each function. Personal events are
-- private to their creator: they're counted in the dashboard totals but
-- never listed, edited, or deleted from the portal.

create or replace function public.admin_dashboard_stats()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  -- Event times are Philippine wall-clock labeled UTC (see the "Reminder
  -- timing fix" block), so "now" is expressed the same way.
  v_now timestamptz := (now() at time zone 'Asia/Manila') at time zone 'UTC';
  v_month_start timestamptz := date_trunc('month', v_now at time zone 'UTC') at time zone 'UTC';
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can view dashboard stats';
  end if;
  return jsonb_build_object(
    'users_total', (select count(*) from profiles),
    'users_citizen', (select count(*) from profiles where role = 'citizen'),
    'users_lgu', (select count(*) from profiles where role = 'lgu_member'),
    'users_superadmin', (select count(*) from profiles where role = 'superadmin'),
    'users_new_7d', (select count(*) from profiles where created_at > now() - interval '7 days'),
    'pending_applications', (select count(*) from profiles where lgu_request_status = 'pending'),
    'events_public', (select count(*) from barangay_events where event_type = 'public'),
    'events_group', (select count(*) from barangay_events where event_type = 'shared'),
    'events_personal', (select count(*) from barangay_events where event_type = 'personal'),
    'events_upcoming_7d', (select count(*) from barangay_events
      where event_type <> 'personal' and end_time >= v_now and start_time < v_now + interval '7 days'),
    'events_this_month', (select count(*) from barangay_events
      where event_type <> 'personal' and start_time >= v_month_start
        and start_time < v_month_start + interval '1 month'),
    'groups_total', (select count(*) from groups),
    'reminders_sent_24h', (select count(*) from event_reminders_sent where sent_at > now() - interval '24 hours')
  );
end $$;

create or replace function public.admin_list_events()
returns table(
  out_id text, out_title text, out_location text, out_description text,
  out_start_time timestamptz, out_end_time timestamptz, out_event_type text,
  out_group_name text, out_created_by_name text, out_created_by_department text,
  out_created_by_avatar_url text, out_color_key text, out_contact_number text,
  out_created_at timestamptz
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can list events';
  end if;
  return query
    select e.id, e.title, e.location, e.description, e.start_time, e.end_time, e.event_type,
           e.group_name, e.created_by_name, e.created_by_department, e.created_by_avatar_url,
           e.color_key, e.contact_number, e.created_at
    from barangay_events e
    where e.event_type <> 'personal'
    order by e.start_time desc
    limit 2000;
end $$;

-- Times arrive as wall-clock values with no offset (e.g. '2026-09-24T10:00'),
-- which this UTC database stores in the same convention the app uses.
create or replace function public.admin_update_event(
  p_event_id text, p_title text, p_location text, p_description text,
  p_start timestamptz, p_end timestamptz, p_color_key text, p_contact_number text
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_type text;
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can edit events from the admin portal';
  end if;
  select e.event_type into v_type from barangay_events e where e.id = p_event_id;
  if v_type is null then
    raise exception 'Event not found';
  end if;
  if v_type = 'personal' then
    raise exception 'Personal events can only be changed by their creator';
  end if;
  if coalesce(trim(p_title), '') = '' then
    raise exception 'Title is required';
  end if;
  if p_end <= p_start then
    raise exception 'The end must be after the start';
  end if;

  update barangay_events e set
    title = trim(p_title),
    location = coalesce(nullif(trim(p_location), ''), 'Other'),
    description = coalesce(p_description, ''),
    start_time = p_start,
    end_time = p_end,
    day_key = date_trunc('day', p_start at time zone 'UTC') at time zone 'UTC',
    color_key = nullif(p_color_key, ''),
    contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
    -- Drop per-day overrides for days no longer in the (possibly moved) range.
    daily_overrides = coalesce((
      select jsonb_agg(o)
      from jsonb_array_elements(coalesce(e.daily_overrides, '[]'::jsonb)) o
      where ((o->>'day')::timestamptz at time zone 'UTC')::date
            between (p_start at time zone 'UTC')::date and (p_end at time zone 'UTC')::date
    ), '[]'::jsonb)
  where e.id = p_event_id;
end $$;

create or replace function public.admin_delete_event(p_event_id text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can delete events from the admin portal';
  end if;
  if exists (select 1 from barangay_events e where e.id = p_event_id and e.event_type = 'personal') then
    raise exception 'Personal events can only be deleted by their creator';
  end if;
  delete from barangay_events e where e.id = p_event_id;
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Event chat (October 2026). Safe to re-run on an existing database.
--
-- Every public/group event gets a chat (event_comments) shown from the
-- chat button on its details sheet. Who can do what:
--   * read  — anyone who can see the event itself (the barangay_events
--             RLS policies apply inside the exists() subquery, same as
--             event_attachments);
--   * post  — the same people, only as themselves;
--   * edit  — the message's author only (edit_event_comment RPC), which
--             stamps edited_at so the chat can show "Edited";
--   * delete — the message's author, the event's creator (moderating
--             their own event), or a superadmin (delete_event_comment
--             RPC). Messenger-style: the row stays with its text wiped and
--             deleted_at/deleted_by set, so the chat shows "X deleted a
--             message" in its place. Clients have no UPDATE or DELETE
--             policy at all — both changes only happen through the RPCs,
--             so nobody can erase a message without leaving that trace.
--
-- author_name/author_avatar_url/author_role are denormalized like
-- barangay_events.created_by_name, but filled by a trigger from the
-- poster's own profile (a client can't post under someone else's name)
-- and kept current when they edit their profile — profiles are only
-- readable by their owner, so other readers couldn't look them up.
--
-- created_at is a real instant (plain now()), NOT the Philippine
-- wall-clock-labeled-UTC convention event start/end times use; the app
-- converts it to Asia/Manila time for display.
-- ============================================================

create table if not exists public.event_comments (
  id uuid primary key default gen_random_uuid(),
  event_id text not null references public.barangay_events(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  author_name text,
  author_avatar_url text,
  author_role text not null default 'citizen',
  created_at timestamptz not null default now()
);
create index if not exists event_comments_event_created_idx
  on public.event_comments (event_id, created_at desc);
alter table public.event_comments enable row level security;

alter table public.event_comments add column if not exists edited_at timestamptz;
alter table public.event_comments add column if not exists deleted_at timestamptz;
alter table public.event_comments add column if not exists deleted_by uuid references public.profiles(id) on delete set null;

-- A deleted message's text is wiped, so the original 1-1000 character rule
-- only applies while it's live. (event_comments_body_check is the name
-- Postgres gave the column's inline check above.)
alter table public.event_comments drop constraint if exists event_comments_body_check;
alter table public.event_comments add constraint event_comments_body_check check (
  (deleted_at is null and char_length(body) between 1 and 1000)
  or (deleted_at is not null and body = '')
);

do $$ begin
  if not exists (select 1 from pg_policies where tablename = 'event_comments' and policyname = 'read chat of visible events') then
    create policy "read chat of visible events" on public.event_comments for select
      using (exists (select 1 from barangay_events be where be.id = event_comments.event_id));
  end if;
  if not exists (select 1 from pg_policies where tablename = 'event_comments' and policyname = 'post to chat of visible events') then
    create policy "post to chat of visible events" on public.event_comments for insert
      with check (
        user_id = auth.uid()
        and exists (select 1 from barangay_events be where be.id = event_comments.event_id)
      );
  end if;
end $$;

-- An earlier draft of this block let clients hard-delete rows, which would
-- skip the "deleted a message" trace. Deleting now only goes through
-- delete_event_comment below.
drop policy if exists "author, event creator or superadmin can delete chat messages" on public.event_comments;

-- Runs before RLS's WITH CHECK and the body length check, so both see the
-- trimmed body and the caller's own user id.
create or replace function public.fill_event_comment_author()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_name text;
  v_email text;
  v_avatar text;
  v_role text;
begin
  new.user_id := auth.uid();
  new.body := trim(coalesce(new.body, ''));
  new.created_at := now();
  -- A new message is never born edited or deleted.
  new.edited_at := null;
  new.deleted_at := null;
  new.deleted_by := null;
  select p.display_name, p.email, p.avatar_url, p.role
    into v_name, v_email, v_avatar, v_role
    from profiles p where p.id = new.user_id;
  new.author_name := coalesce(nullif(trim(v_name), ''), nullif(split_part(coalesce(v_email, ''), '@', 1), ''), 'Someone');
  new.author_avatar_url := v_avatar;
  new.author_role := coalesce(v_role, 'citizen');
  return new;
end $$;

drop trigger if exists fill_event_comment_author on public.event_comments;
create trigger fill_event_comment_author
  before insert on public.event_comments
  for each row execute function public.fill_event_comment_author();

-- Security definer: one person's profile edit must reach all of their
-- messages, including ones on events they didn't create.
create or replace function public.sync_event_comment_author()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.display_name is distinct from old.display_name
     or new.avatar_url is distinct from old.avatar_url
     or new.role is distinct from old.role then
    update event_comments c set
      author_name = coalesce(nullif(trim(new.display_name), ''), nullif(split_part(coalesce(new.email, ''), '@', 1), ''), 'Someone'),
      author_avatar_url = new.avatar_url,
      author_role = coalesce(new.role, 'citizen')
    where c.user_id = new.id;
  end if;
  return new;
end $$;

drop trigger if exists sync_event_comment_author on public.profiles;
create trigger sync_event_comment_author
  after update of display_name, avatar_url, role on public.profiles
  for each row execute function public.sync_event_comment_author();

-- Author-only edit. Security definer because clients have no UPDATE
-- policy on event_comments.
create or replace function public.edit_event_comment(p_comment_id uuid, p_body text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_body text := trim(coalesce(p_body, ''));
  v_author uuid;
  v_deleted_at timestamptz;
begin
  select c.user_id, c.deleted_at into v_author, v_deleted_at
    from event_comments c where c.id = p_comment_id;
  if not found then
    raise exception 'Message not found';
  end if;
  if auth.uid() is null or v_author is distinct from auth.uid() then
    raise exception 'Only the author can edit this message';
  end if;
  if v_deleted_at is not null then
    raise exception 'A deleted message cannot be edited';
  end if;
  if v_body = '' then
    raise exception 'Message cannot be empty';
  end if;
  if char_length(v_body) > 1000 then
    raise exception 'Message is too long (1000 characters max)';
  end if;

  update event_comments c set body = v_body, edited_at = now()
    where c.id = p_comment_id and c.body is distinct from v_body;
end $$;

-- Delete with a trace: wipes the text, keeps the row. Allowed for the
-- author, the event's creator, or a superadmin. Deleting an already
-- deleted message is a no-op.
create or replace function public.delete_event_comment(p_comment_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_author uuid;
  v_deleted_at timestamptz;
  v_event_creator uuid;
begin
  select c.user_id, c.deleted_at, e.created_by_id
    into v_author, v_deleted_at, v_event_creator
    from event_comments c
    join barangay_events e on e.id = c.event_id
    where c.id = p_comment_id;
  if not found then
    raise exception 'Message not found';
  end if;
  if v_deleted_at is not null then
    return;
  end if;
  if auth.uid() is null or not (
    v_author = auth.uid()
    or v_event_creator is not distinct from auth.uid()
    or exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin')
  ) then
    raise exception 'Only the author, the event creator, or a superadmin can delete this message';
  end if;

  update event_comments c
    set body = '', deleted_at = now(), deleted_by = auth.uid()
    where c.id = p_comment_id;
end $$;

revoke all on function public.edit_event_comment(uuid, text) from public, anon;
revoke all on function public.delete_event_comment(uuid) from public, anon;
grant execute on function public.edit_event_comment(uuid, text) to authenticated;
grant execute on function public.delete_event_comment(uuid) to authenticated;

-- The chat page streams new messages live. Guarded, because adding a
-- table that's already in the publication is an error.
do $$ begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'event_comments'
  ) then
    alter publication supabase_realtime add table public.event_comments;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Event chat push notifications + chat indicators (October 2026).
-- Safe to re-run. Needs the "Event chat (October 2026)" block above.
--
-- PUSH: every new chat message calls the send-chat-notification Edge
-- Function straight from the database (pg_net, like the reminder cron
-- job) — no dashboard webhook to set up. Who gets notified:
--   * a GROUP event's chat  -> every member of that group (it's their
--                              group's conversation);
--   * a PUBLIC event's chat -> the event's creator plus everyone who has
--                              written in that chat (not the whole town);
--   * never the sender, and never for a personal event.
-- Pushes go to each recipient's own user-<uid> FCM topic (which every
-- signed-in phone already subscribes to), never to a broadcast topic.
-- Edits and deletes don't notify anyone.
--
-- The function authenticates with the SAME shared secret the reminder
-- cron job uses: vault secret 'reminder_cron_secret' here, and the
-- REMINDER_CRON_SECRET Edge Function secret on the other end — both are
-- already set up, so nothing new to configure. Deploy once:
--   supabase functions deploy send-chat-notification --use-api --no-verify-jwt
-- (--no-verify-jwt is REQUIRED: the bearer token is that random secret,
-- not a JWT, so Supabase's gateway would reject it with a 401.)
--
-- If anything here fails (vault secret missing, pg_net down), the message
-- is still posted — a notification is never worth losing a message over.
-- ============================================================

create or replace function public.notify_event_comment()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_event record;
  v_recipients jsonb;
  v_secret text;
begin
  select e.id, e.title, e.event_type, e.group_id, e.group_name, e.created_by_id
    into v_event
    from barangay_events e where e.id = new.event_id;
  if not found or v_event.event_type = 'personal' then
    return new;
  end if;

  select coalesce(jsonb_agg(distinct r.uid), '[]'::jsonb)
    into v_recipients
    from (
      select gm.user_id as uid
        from group_members gm
        where v_event.event_type = 'shared' and gm.group_id = v_event.group_id
      union
      select v_event.created_by_id
        where v_event.event_type = 'public'
      union
      select c.user_id
        from event_comments c
        where v_event.event_type = 'public' and c.event_id = new.event_id
    ) r
    where r.uid is not null and r.uid <> new.user_id;

  if jsonb_array_length(v_recipients) = 0 then
    return new;
  end if;

  select ds.decrypted_secret into v_secret
    from vault.decrypted_secrets ds where ds.name = 'reminder_cron_secret';
  if v_secret is null then
    raise warning 'notify_event_comment: vault secret reminder_cron_secret is missing; no push sent';
    return new;
  end if;

  perform net.http_post(
    url := 'https://xuxnoydakqembrytdbyz.supabase.co/functions/v1/send-chat-notification',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || v_secret,
      'Content-Type', 'application/json'
    ),
    body := jsonb_build_object(
      'comment_id', new.id,
      'event_id', new.event_id,
      'event_title', v_event.title,
      'event_type', v_event.event_type,
      'group_name', v_event.group_name,
      'author_id', new.user_id,
      'author_name', new.author_name,
      'body', new.body,
      'recipients', v_recipients
    ),
    timeout_milliseconds := 30000
  );
  return new;
exception when others then
  raise warning 'notify_event_comment failed: %', sqlerrm;
  return new;
end $$;

drop trigger if exists notify_event_comment on public.event_comments;
create trigger notify_event_comment
  after insert on public.event_comments
  for each row execute function public.notify_event_comment();

-- CHAT INDICATORS: one row per event chat the caller can see (message
-- count, when the latest message was posted and by whom), for the chat
-- pill on event cards. Security INVOKER on purpose: the event_comments
-- RLS policies apply, so it only ever covers chats this user can read.
-- Deleted messages don't count.
create or replace function public.event_chat_summaries()
returns table(
  out_event_id text,
  out_message_count integer,
  out_last_message_at timestamptz,
  out_last_author_id uuid
)
language sql stable security invoker set search_path = public as $$
  select c.event_id,
         count(*)::integer,
         max(c.created_at),
         (array_agg(c.user_id order by c.created_at desc))[1]
  from event_comments c
  where c.deleted_at is null
  group by c.event_id;
$$;

revoke all on function public.event_chat_summaries() from public, anon;
grant execute on function public.event_chat_summaries() to authenticated;

notify pgrst, 'reload schema';

-- ============================================================
-- Admin role + one real superadmin (October 2026).
-- Safe to re-run on an existing database.
--
-- Roles are now: citizen < lgu_member < admin < superadmin.
--   * admin — what "superadmin" used to mean inside the app: Public
--     events, managing groups (verified badge, ownership takeover),
--     event locations, chat moderation. Each of the first three can be
--     switched off per admin by the superadmin (profiles.admin_permissions;
--     a missing key counts as ON). Admins CANNOT use the LGU-admin portal.
--   * superadmin — the system owner (vincentjhon1031@gmail.com): the only
--     role every portal RPC accepts (accounts, admins, backups,
--     monitoring, categories). Has every admin power in the app too.
--
-- Not to be confused with group_members.role 'admin' — that's a person's
-- standing inside ONE group and is unrelated to their account role.
-- ============================================================

-- App-wide settings (key/value), superadmin-only. Also used below as the
-- one-time marker for the role migration.
create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles(id) on delete set null
);
alter table public.app_settings enable row level security;
drop policy if exists "Superadmin manages app_settings" on public.app_settings;
create policy "Superadmin manages app_settings" on public.app_settings
  for all
  using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'))
  with check (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

alter table public.profiles add column if not exists admin_permissions jsonb not null default '{}'::jsonb;

-- Was ('citizen','lgu_member','superadmin').
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role in ('citizen', 'lgu_member', 'admin', 'superadmin'));

-- Same guard as before, now also covering admin_permissions: a normal
-- "save my profile" write can never change any of these three.
create or replace function public.guard_profile_role_columns()
returns trigger language plpgsql as $$
begin
  if coalesce(current_setting('app.bypass_role_guard', true), 'off') <> 'on' then
    new.role := old.role;
    new.lgu_request_status := old.lgu_request_status;
    new.admin_permissions := old.admin_permissions;
  end if;
  return new;
end $$;

-- ---- Permission helpers (one place instead of inline role checks) ----

-- Whether the caller holds an admin permission ('public_events',
-- 'manage_groups', 'locations'): always for the superadmin, per-toggle
-- for an admin (missing = on), never for anyone else.
create or replace function public.has_admin_permission(p_perm text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((
    select case
      when p.role = 'superadmin' then true
      when p.role = 'admin' then coalesce((p.admin_permissions ->> p_perm)::boolean, true)
      else false
    end
    from profiles p where p.id = auth.uid()
  ), false);
$$;

-- Admin or superadmin — powers that aren't a per-admin toggle.
create or replace function public.is_staff_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles p where p.id = auth.uid() and p.role in ('admin', 'superadmin'));
$$;

-- ---- In-app powers: superadmin-only -> admin permissions ----

drop policy if exists "Role-gated event creation" on public.barangay_events;
create policy "Role-gated event creation"
  on public.barangay_events
  for insert
  with check (
    auth.uid() is not null
    and created_by_id = auth.uid()
    and (
      event_type = 'personal'
      or (event_type = 'shared' and (
            public.is_staff_admin()
            or exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'lgu_member')))
      or (event_type = 'public' and public.has_admin_permission('public_events'))
    )
  );

drop policy if exists "LGU members create groups" on public.groups;
create policy "LGU members create groups"
  on public.groups
  for insert
  with check (
    auth.uid() = created_by
    and (
      public.has_admin_permission('manage_groups')
      or exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'lgu_member')
    )
  );

create or replace function public.admin_set_group_verified(p_group_id uuid, p_verified boolean)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.has_admin_permission('manage_groups') then
    raise exception 'Only an admin with the Manage groups permission can verify a group';
  end if;
  update groups set is_verified = p_verified where id = p_group_id;
end $$;

create or replace function public.transfer_group_ownership(p_group_id uuid, p_new_owner_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  current_owner uuid;
begin
  select created_by into current_owner from groups where id = p_group_id;
  if current_owner is null then
    raise exception 'Group not found';
  end if;

  if auth.uid() is distinct from current_owner and not public.has_admin_permission('manage_groups') then
    raise exception 'Only the group''s current owner (or an admin who manages groups) can transfer ownership';
  end if;

  if p_new_owner_id = current_owner then
    raise exception 'That member is already the owner';
  end if;

  if not exists (
    select 1 from group_members where group_id = p_group_id and user_id = p_new_owner_id
  ) then
    raise exception 'The new owner must already be a member of this group';
  end if;

  update groups set created_by = p_new_owner_id where id = p_group_id;
  update group_members set role = 'admin' where group_id = p_group_id and user_id = p_new_owner_id;
end $$;

-- The older block creates this policy inside "if not exists", so it has
-- to be dropped explicitly here rather than redefined.
drop policy if exists "Superadmin can manage lgu_locations" on public.lgu_locations;
drop policy if exists "Admins manage lgu_locations" on public.lgu_locations;
create policy "Admins manage lgu_locations" on public.lgu_locations
  for all
  using (public.has_admin_permission('locations'))
  with check (public.has_admin_permission('locations'));

-- Chat moderation: any admin (not a toggle), plus author and event creator.
create or replace function public.delete_event_comment(p_comment_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_author uuid;
  v_deleted_at timestamptz;
  v_event_creator uuid;
begin
  select c.user_id, c.deleted_at, e.created_by_id
    into v_author, v_deleted_at, v_event_creator
    from event_comments c
    join barangay_events e on e.id = c.event_id
    where c.id = p_comment_id;
  if not found then
    raise exception 'Message not found';
  end if;
  if v_deleted_at is not null then
    return;
  end if;
  if auth.uid() is null or not (
    v_author = auth.uid()
    or v_event_creator is not distinct from auth.uid()
    or public.is_staff_admin()
  ) then
    raise exception 'Only the author, the event creator, or an admin can delete this message';
  end if;

  update event_comments c
    set body = '', deleted_at = now(), deleted_by = auth.uid()
    where c.id = p_comment_id;
end $$;

-- ---- Portal (superadmin-only) RPCs ----

create or replace function public.admin_set_user_role(p_user_id uuid, p_role text)
returns void language plpgsql security definer set search_path = public as $$
declare
  target_current_role text;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can change roles';
  end if;
  if p_role not in ('citizen', 'lgu_member', 'admin', 'superadmin') then
    raise exception 'Invalid role: %', p_role;
  end if;
  if p_user_id = auth.uid() then
    raise exception 'You cannot change your own role';
  end if;

  select role into target_current_role from profiles where id = p_user_id;
  if target_current_role is null then
    raise exception 'User not found';
  end if;

  if target_current_role = 'superadmin' and p_role <> 'superadmin'
     and (select count(*) from profiles where role = 'superadmin') <= 1 then
    raise exception 'Cannot remove the last remaining superadmin';
  end if;

  perform set_config('app.bypass_role_guard', 'on', true);
  update profiles
    set role = p_role,
        lgu_request_status = case
          when p_role = 'lgu_member' then 'approved'
          when p_role = 'citizen' then null
          else lgu_request_status
        end,
        -- Leaving the admin role clears the toggles, so being made an
        -- admin again later starts from "everything on".
        admin_permissions = case when p_role = 'admin' then admin_permissions else '{}'::jsonb end
    where id = p_user_id;
end $$;

-- Sets an admin's permission toggles, e.g.
-- {"public_events": true, "manage_groups": false, "locations": true}.
create or replace function public.admin_set_admin_permissions(p_user_id uuid, p_permissions jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_key text;
  v_value jsonb;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can change admin permissions';
  end if;
  if p_permissions is null or jsonb_typeof(p_permissions) <> 'object' then
    raise exception 'Permissions must be an object';
  end if;
  for v_key, v_value in select * from jsonb_each(p_permissions) loop
    if v_key not in ('public_events', 'manage_groups', 'locations') then
      raise exception 'Unknown permission: %', v_key;
    end if;
    if jsonb_typeof(v_value) <> 'boolean' then
      raise exception 'Permission % must be true or false', v_key;
    end if;
  end loop;
  if not exists (select 1 from profiles where id = p_user_id and role = 'admin') then
    raise exception 'Permissions only apply to admin accounts';
  end if;

  perform set_config('app.bypass_role_guard', 'on', true);
  update profiles set admin_permissions = p_permissions where id = p_user_id;
end $$;

revoke all on function public.admin_set_admin_permissions(uuid, jsonb) from public, anon;
grant execute on function public.admin_set_admin_permissions(uuid, jsonb) to authenticated;

-- Now also returns avatar_url (portal shows real pictures, not initials)
-- and admin_permissions. Output shape changes need a drop first.
drop function if exists public.list_all_users();
create function public.list_all_users()
returns table(
  user_id uuid, email text, display_name text, department text,
  phone_number text, role text, lgu_request_status text, created_at timestamptz,
  is_kiosk_account boolean, avatar_url text, admin_permissions jsonb
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can list all users';
  end if;
  return query
    select p.id, p.email, p.display_name, p.department, p.phone_number,
           p.role, p.lgu_request_status, p.created_at, p.is_kiosk_account,
           p.avatar_url, p.admin_permissions
    from profiles p
    order by p.created_at desc;
end $$;

drop function if exists public.list_pending_lgu_applications();
create function public.list_pending_lgu_applications()
returns table(
  user_id uuid, email text, display_name text, department text, requested_at timestamptz,
  avatar_url text
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can view LGU applications';
  end if;
  return query
    select p.id, p.email, p.display_name, p.department, p.updated_at, p.avatar_url
    from profiles p
    where p.lgu_request_status = 'pending'
    order by p.updated_at asc;
end $$;

create or replace function public.admin_dashboard_stats()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  -- Event times are Philippine wall-clock labeled UTC (see the "Reminder
  -- timing fix" block), so "now" is expressed the same way.
  v_now timestamptz := (now() at time zone 'Asia/Manila') at time zone 'UTC';
  v_month_start timestamptz := date_trunc('month', v_now at time zone 'UTC') at time zone 'UTC';
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can view dashboard stats';
  end if;
  return jsonb_build_object(
    'users_total', (select count(*) from profiles),
    'users_citizen', (select count(*) from profiles where role = 'citizen'),
    'users_lgu', (select count(*) from profiles where role = 'lgu_member'),
    'users_admin', (select count(*) from profiles where role = 'admin'),
    'users_superadmin', (select count(*) from profiles where role = 'superadmin'),
    'users_new_7d', (select count(*) from profiles where created_at > now() - interval '7 days'),
    'pending_applications', (select count(*) from profiles where lgu_request_status = 'pending'),
    'events_public', (select count(*) from barangay_events where event_type = 'public'),
    'events_group', (select count(*) from barangay_events where event_type = 'shared'),
    'events_personal', (select count(*) from barangay_events where event_type = 'personal'),
    'events_upcoming_7d', (select count(*) from barangay_events
      where event_type <> 'personal' and end_time >= v_now and start_time < v_now + interval '7 days'),
    'events_this_month', (select count(*) from barangay_events
      where event_type <> 'personal' and start_time >= v_month_start
        and start_time < v_month_start + interval '1 month'),
    'groups_total', (select count(*) from groups),
    'reminders_sent_24h', (select count(*) from event_reminders_sent where sent_at > now() - interval '24 hours')
  );
end $$;

-- ---- One-time migration ----
-- Makes vincentjhon1031@gmail.com the superadmin and turns every OTHER
-- existing superadmin into an admin (keeping all their in-app powers).
-- Runs once, recorded in app_settings — so a superadmin added later from
-- the portal is never demoted by re-running this file. If that account
-- hasn't signed up yet, nothing changes (the portal is never left without
-- a superadmin) and the next run tries again.
do $$
begin
  if exists (select 1 from public.app_settings where key = 'migration_admin_role_split') then
    return;
  end if;
  if not exists (select 1 from public.profiles where lower(email) = 'vincentjhon1031@gmail.com') then
    raise notice 'Role split skipped: vincentjhon1031@gmail.com has no profile yet. Sign up with it, then re-run this block.';
    return;
  end if;
  perform set_config('app.bypass_role_guard', 'on', true);
  update public.profiles set role = 'superadmin', admin_permissions = '{}'::jsonb
    where lower(email) = 'vincentjhon1031@gmail.com';
  update public.profiles set role = 'admin'
    where role = 'superadmin' and lower(email) <> 'vincentjhon1031@gmail.com';
  insert into public.app_settings (key, value) values ('migration_admin_role_split', to_jsonb(now()));
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Custom calendars — e.g. a "Sports" calendar (October 2026).
-- Safe to re-run. Replaces the short-lived "Event categories" version of
-- this block: its table and column are renamed below, keeping any rows.
--
-- The superadmin creates a calendar on the portal's Calendars page and
-- assigns the people who handle it (any account). In the app:
--   * everyone sees a filter tab for it after All / Public / Group /
--     Personal, showing that calendar's events — not under Public;
--   * its handlers get it as a choice in Add Event next to Public / Group /
--     Personal; only they (and the superadmin) can post to it, and any of
--     them can edit its events (deleting stays with each event's poster);
--   * a new event in it notifies everyone, like a Public event, and it
--     gets reminders and chat like a Public event too.
-- Such an event has event_type = 'calendar' plus calendar_id; its
-- calendar_name is denormalized (like group_name) and kept current.
--
-- Removing a calendar asks first:
--   * Archive — the tab is hidden and nobody can post to it; its events
--     stay (under All) and restoring brings the tab back;
--   * Delete permanently — the calendar goes, and its events become
--     ordinary Public events, so nothing is lost.
-- ============================================================

-- From the categories version (if it was run): rename, keep the rows.
do $$ begin
  if to_regclass('public.event_calendars') is null and to_regclass('public.event_categories') is not null then
    alter table public.event_categories rename to event_calendars;
  end if;
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'barangay_events' and column_name = 'category_id')
     and not exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'barangay_events' and column_name = 'calendar_id') then
    alter table public.barangay_events rename column category_id to calendar_id;
  end if;
  if exists (select 1 from pg_constraint where conname = 'barangay_events_category_id_fkey') then
    alter table public.barangay_events rename constraint barangay_events_category_id_fkey to barangay_events_calendar_id_fkey;
  end if;
  if exists (select 1 from pg_constraint where conname = 'event_categories_name_check') then
    alter table public.event_calendars rename constraint event_categories_name_check to event_calendars_name_check;
  end if;
end $$;
alter index if exists public.event_categories_pkey rename to event_calendars_pkey;
alter index if exists public.event_categories_name_key rename to event_calendars_name_key;
alter index if exists public.barangay_events_category_idx rename to barangay_events_calendar_idx;
drop function if exists public.admin_update_event(text, text, text, text, timestamptz, timestamptz, text, text, uuid);

create table if not exists public.event_calendars (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 40),
  icon text not null default 'tag',
  color_key text,
  sort_order integer not null default 0,
  archived_at timestamptz,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null
);
create unique index if not exists event_calendars_name_key on public.event_calendars (lower(trim(name)));
alter table public.event_calendars enable row level security;

drop policy if exists "Signed-in users read event_categories" on public.event_calendars;
drop policy if exists "Superadmin manages event_categories" on public.event_calendars;
drop policy if exists "Signed-in users read event_calendars" on public.event_calendars;
create policy "Signed-in users read event_calendars" on public.event_calendars
  for select using (auth.uid() is not null);
drop policy if exists "Superadmin manages event_calendars" on public.event_calendars;
create policy "Superadmin manages event_calendars" on public.event_calendars
  for all
  using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'))
  with check (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

-- Who handles which calendar. Readable by the handler themselves (so the
-- app knows what they can post to) and the superadmin.
create table if not exists public.event_calendar_handlers (
  calendar_id uuid not null references public.event_calendars(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  added_at timestamptz not null default now(),
  added_by uuid references public.profiles(id) on delete set null,
  primary key (calendar_id, user_id)
);
alter table public.event_calendar_handlers enable row level security;
drop policy if exists "Handlers see their own assignments" on public.event_calendar_handlers;
create policy "Handlers see their own assignments" on public.event_calendar_handlers
  for select using (
    user_id = auth.uid()
    or exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin')
  );
drop policy if exists "Superadmin manages calendar handlers" on public.event_calendar_handlers;
create policy "Superadmin manages calendar handlers" on public.event_calendar_handlers
  for all
  using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'))
  with check (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

alter table public.barangay_events
  add column if not exists calendar_id uuid references public.event_calendars(id) on delete set null;
alter table public.barangay_events add column if not exists calendar_name text;
create index if not exists barangay_events_calendar_idx on public.barangay_events (calendar_id);

-- Whether the caller may post to / edit events in a calendar: one of its
-- handlers, or the superadmin. Archived calendars take no new posts.
create or replace function public.is_calendar_handler(p_calendar_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select p_calendar_id is not null and (
    exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin')
    or exists (select 1 from event_calendar_handlers h where h.calendar_id = p_calendar_id and h.user_id = auth.uid())
  );
$$;

-- The calendars the caller may post to (for the app's Add Event).
create or replace function public.my_calendar_ids()
returns table(calendar_id uuid) language sql stable security definer set search_path = public as $$
  select c.id from event_calendars c
  where c.archived_at is null
    and (
      exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin')
      or exists (select 1 from event_calendar_handlers h where h.calendar_id = c.id and h.user_id = auth.uid())
    );
$$;
revoke all on function public.my_calendar_ids() from public, anon;
grant execute on function public.my_calendar_ids() to authenticated;

-- Keeps calendar_name in step with calendar_id, and calendar_id only on
-- calendar events.
create or replace function public.fill_event_calendar_name()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.event_type <> 'calendar' then
    new.calendar_id := null;
  end if;
  new.calendar_name := (select c.name from event_calendars c where c.id = new.calendar_id);
  return new;
end $$;
drop trigger if exists fill_event_calendar_name on public.barangay_events;
create trigger fill_event_calendar_name
  before insert or update of calendar_id, event_type on public.barangay_events
  for each row execute function public.fill_event_calendar_name();

create or replace function public.sync_event_calendar_name()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.name is distinct from old.name then
    update barangay_events e set calendar_name = new.name where e.calendar_id = new.id;
  end if;
  return new;
end $$;
drop trigger if exists sync_event_calendar_name on public.event_calendars;
create trigger sync_event_calendar_name
  after update of name on public.event_calendars
  for each row execute function public.sync_event_calendar_name();

-- Delete permanently: the calendar's events become ordinary Public events.
create or replace function public.release_calendar_events()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update barangay_events e
    set event_type = 'public', calendar_id = null, calendar_name = null
    where e.calendar_id = old.id;
  return old;
end $$;
drop trigger if exists release_calendar_events on public.event_calendars;
create trigger release_calendar_events
  before delete on public.event_calendars
  for each row execute function public.release_calendar_events();

-- ---- Event rules: calendar events behave like Public ones ----

drop policy if exists "Read visible events" on public.barangay_events;
create policy "Read visible events"
  on public.barangay_events
  for select
  using (
    event_type in ('public', 'calendar')
    or created_by_id = auth.uid()
    or (event_type = 'shared' and group_id is not null and exists (
          select 1 from group_members gm
          where gm.group_id = barangay_events.group_id
            and gm.user_id = auth.uid()))
  );

drop policy if exists "Role-gated event creation" on public.barangay_events;
create policy "Role-gated event creation"
  on public.barangay_events
  for insert
  with check (
    auth.uid() is not null
    and created_by_id = auth.uid()
    and (
      event_type = 'personal'
      or (event_type = 'shared' and (
            public.is_staff_admin()
            or exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'lgu_member')))
      or (event_type = 'public' and public.has_admin_permission('public_events'))
      or (event_type = 'calendar' and public.is_calendar_handler(calendar_id)
          and exists (select 1 from event_calendars c where c.id = calendar_id and c.archived_at is null))
    )
  );

drop policy if exists "Creator or group admin can edit events" on public.barangay_events;
create policy "Creator or group admin can edit events"
  on public.barangay_events
  for update
  using (
    created_by_id = auth.uid()
    or (event_type = 'shared' and group_id is not null and exists (
          select 1 from group_members gm
          where gm.group_id = barangay_events.group_id and gm.user_id = auth.uid() and gm.role = 'admin'))
    or (event_type = 'calendar' and public.is_calendar_handler(calendar_id))
  )
  with check (
    created_by_id = auth.uid()
    or (event_type = 'shared' and group_id is not null and exists (
          select 1 from group_members gm
          where gm.group_id = barangay_events.group_id and gm.user_id = auth.uid() and gm.role = 'admin'))
    or (event_type = 'calendar' and public.is_calendar_handler(calendar_id))
  );

-- Reminders: calendar events remind everyone who has reminders on, like
-- Public events. (Same function as the "Reminder timing fix" block, with
-- that one condition widened.)
create or replace function public.list_due_event_reminders(p_window text)
returns table(
  user_id uuid, event_id text, event_title text, event_start timestamptz,
  event_location text, event_type text, group_name text, event_all_day boolean
)
language plpgsql security definer set search_path = public as $$
declare
  -- The current moment in the stored convention: Philippine wall-clock
  -- time labeled as UTC.
  v_now timestamptz := (now() at time zone 'Asia/Manila') at time zone 'UTC';
  v_lead interval;
begin
  if p_window = '1h' then
    v_lead := interval '1 hour';
  elsif p_window = '1d' then
    v_lead := interval '1 day';
  else
    raise exception 'Invalid window: %', p_window;
  end if;

  -- Every column reference is table-qualified: the output columns above
  -- are PL/pgSQL variables, and an unqualified user_id/event_id/etc.
  -- would be ambiguous (see the request_or_join_group lesson above).
  return query
    with upcoming as (
      select
        e.id, e.title, e.start_time, e.location, e.event_type,
        e.group_id, e.group_name, e.created_by_id,
        ((e.start_time at time zone 'UTC')::time = time '00:00'
          and (e.end_time at time zone 'UTC')::time = time '23:59') as all_day
      from barangay_events e
      -- Cheap pre-filter only; the exact "is it due" check is below.
      where e.start_time > v_now - interval '1 day'
        and e.start_time <= v_now + v_lead + interval '1 day'
    ),
    anchored as (
      select u.*,
        case when u.all_day then u.start_time + interval '8 hours' else u.start_time end as remind_at
      from upcoming u
    )
    select p.id, a.id, a.title, a.start_time, a.location, a.event_type, a.group_name, a.all_day
    from anchored a
    join profiles p on p.reminder_preference = p_window
    where a.remind_at - v_lead <= v_now
      and a.remind_at > v_now
      and (
        a.event_type in ('public', 'calendar')
        or (a.event_type = 'personal' and a.created_by_id = p.id)
        or (a.event_type = 'shared' and a.group_id is not null and exists (
              select 1 from group_members gm where gm.group_id = a.group_id and gm.user_id = p.id))
      )
      and not exists (
        select 1 from event_reminders_sent ers
        where ers.event_id = a.id and ers.user_id = p.id and ers.reminder_window = p_window
      );
end $$;

-- Chat notifications: a calendar event's chat notifies like a Public
-- event's (creator + everyone who has written in it).
create or replace function public.notify_event_comment()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_event record;
  v_recipients jsonb;
  v_secret text;
begin
  select e.id, e.title, e.event_type, e.group_id, e.group_name, e.created_by_id
    into v_event
    from barangay_events e where e.id = new.event_id;
  if not found or v_event.event_type = 'personal' then
    return new;
  end if;

  select coalesce(jsonb_agg(distinct r.uid), '[]'::jsonb)
    into v_recipients
    from (
      select gm.user_id as uid
        from group_members gm
        where v_event.event_type = 'shared' and gm.group_id = v_event.group_id
      union
      select v_event.created_by_id
        where v_event.event_type in ('public', 'calendar')
      union
      select c.user_id
        from event_comments c
        where v_event.event_type in ('public', 'calendar') and c.event_id = new.event_id
    ) r
    where r.uid is not null and r.uid <> new.user_id;

  if jsonb_array_length(v_recipients) = 0 then
    return new;
  end if;

  select ds.decrypted_secret into v_secret
    from vault.decrypted_secrets ds where ds.name = 'reminder_cron_secret';
  if v_secret is null then
    raise warning 'notify_event_comment: vault secret reminder_cron_secret is missing; no push sent';
    return new;
  end if;

  perform net.http_post(
    url := 'https://xuxnoydakqembrytdbyz.supabase.co/functions/v1/send-chat-notification',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || v_secret,
      'Content-Type', 'application/json'
    ),
    body := jsonb_build_object(
      'comment_id', new.id,
      'event_id', new.event_id,
      'event_title', v_event.title,
      'event_type', v_event.event_type,
      'group_name', v_event.group_name,
      'author_id', new.user_id,
      'author_name', new.author_name,
      'body', new.body,
      'recipients', v_recipients
    ),
    timeout_milliseconds := 30000
  );
  return new;
exception when others then
  raise warning 'notify_event_comment failed: %', sqlerrm;
  return new;
end $$;

-- ---- Portal ----

drop function if exists public.admin_list_events();
create function public.admin_list_events()
returns table(
  out_id text, out_title text, out_location text, out_description text,
  out_start_time timestamptz, out_end_time timestamptz, out_event_type text,
  out_group_name text, out_created_by_name text, out_created_by_department text,
  out_created_by_avatar_url text, out_color_key text, out_contact_number text,
  out_created_at timestamptz, out_calendar_id uuid, out_calendar_name text
)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can list events';
  end if;
  return query
    select e.id, e.title, e.location, e.description, e.start_time, e.end_time, e.event_type,
           e.group_name, e.created_by_name, e.created_by_department, e.created_by_avatar_url,
           e.color_key, e.contact_number, e.created_at, e.calendar_id, e.calendar_name
    from barangay_events e
    where e.event_type <> 'personal'
    order by e.start_time desc
    limit 2000;
end $$;

-- Back to the original 8 parameters (the categories version added a 9th).
create or replace function public.admin_update_event(
  p_event_id text, p_title text, p_location text, p_description text,
  p_start timestamptz, p_end timestamptz, p_color_key text, p_contact_number text
)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_type text;
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can edit events from the admin portal';
  end if;
  select e.event_type into v_type from barangay_events e where e.id = p_event_id;
  if v_type is null then
    raise exception 'Event not found';
  end if;
  if v_type = 'personal' then
    raise exception 'Personal events can only be changed by their creator';
  end if;
  if coalesce(trim(p_title), '') = '' then
    raise exception 'Title is required';
  end if;
  if p_end <= p_start then
    raise exception 'The end must be after the start';
  end if;

  update barangay_events e set
    title = trim(p_title),
    location = coalesce(nullif(trim(p_location), ''), 'Other'),
    description = coalesce(p_description, ''),
    start_time = p_start,
    end_time = p_end,
    day_key = date_trunc('day', p_start at time zone 'UTC') at time zone 'UTC',
    color_key = nullif(p_color_key, ''),
    contact_number = nullif(trim(coalesce(p_contact_number, '')), ''),
    -- Drop per-day overrides for days no longer in the (possibly moved) range.
    daily_overrides = coalesce((
      select jsonb_agg(o)
      from jsonb_array_elements(coalesce(e.daily_overrides, '[]'::jsonb)) o
      where ((o->>'day')::timestamptz at time zone 'UTC')::date
            between (p_start at time zone 'UTC')::date and (p_end at time zone 'UTC')::date
    ), '[]'::jsonb)
  where e.id = p_event_id;
end $$;

-- The app refreshes its calendar tabs live when the superadmin edits them.
do $$ begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'event_calendars'
  ) then
    alter publication supabase_realtime add table public.event_calendars;
  end if;
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Database monitoring + backup & restore (October 2026).
-- Safe to re-run. Needs the "Admin role + one real superadmin" block
-- above (app_settings). Everything here is superadmin-only.
--
-- BACKUP: the portal's Backups page asks the admin-backup Edge Function
-- (service role) for every table's rows plus signed links to the event
-- attachment files, and builds a ZIP in the browser (JSON + CSV per
-- table, the files, this schema file, and a README). Login passwords are
-- NOT included — restored accounts sign in again via "Forgot password".
--
-- RESTORE: the portal recreates any missing login accounts (admin-backup
-- 'restore-users'), then feeds each table back through
-- admin_restore_table below in dependency order:
--   * Merge   — upserts: puts back missing rows and overwrites rows that
--               exist in the backup; anything newer is kept.
--   * Replace — admin_restore_wipe first empties the content tables
--               (never profiles, accounts, or app settings), then merges.
-- While a table is being restored its user triggers are switched off, so
-- restoring doesn't fire push notifications (event webhook, chat
-- notifications) or other side effects. Foreign keys are still enforced.
-- ============================================================

insert into public.app_settings (key, value) values
  ('backup_reminder_days', '7'::jsonb),
  ('db_limit_mb', '500'::jsonb),
  ('storage_limit_mb', '1024'::jsonb)
on conflict (key) do nothing;

create table if not exists public.backup_log (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('export', 'restore')),
  mode text,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null,
  row_counts jsonb not null default '{}'::jsonb,
  file_count integer not null default 0,
  note text
);
alter table public.backup_log enable row level security;
drop policy if exists "Superadmin reads backup_log" on public.backup_log;
create policy "Superadmin reads backup_log" on public.backup_log
  for select using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

create or replace function public.admin_record_backup(
  p_kind text, p_mode text, p_row_counts jsonb, p_file_count integer, p_note text default null
)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can record backups';
  end if;
  insert into backup_log (kind, mode, created_by, row_counts, file_count, note)
    values (p_kind, p_mode, auth.uid(), coalesce(p_row_counts, '{}'::jsonb), coalesce(p_file_count, 0), p_note);
end $$;

-- Database size, per-table size and row counts, file storage per bucket,
-- login accounts, the limits set in app_settings, and the last backup.
create or replace function public.admin_database_usage()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_tables jsonb := '[]'::jsonb;
  v_rec record;
  v_rows bigint;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can view database usage';
  end if;

  for v_rec in
    select c.oid, c.relname
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind = 'r'
    order by pg_total_relation_size(c.oid) desc
  loop
    execute format('select count(*) from public.%I', v_rec.relname) into v_rows;
    v_tables := v_tables || jsonb_build_object(
      'table', v_rec.relname,
      'bytes', pg_total_relation_size(v_rec.oid),
      'rows', v_rows
    );
  end loop;

  return jsonb_build_object(
    'database_bytes', pg_database_size(current_database()),
    'tables', v_tables,
    'storage', coalesce((
      select jsonb_agg(jsonb_build_object('bucket', b.bucket_id, 'files', b.files, 'bytes', b.bytes))
      from (
        select o.bucket_id, count(*) as files, coalesce(sum((o.metadata->>'size')::bigint), 0) as bytes
        from storage.objects o group by o.bucket_id
      ) b
    ), '[]'::jsonb),
    'auth_users', (select count(*) from auth.users),
    'db_limit_mb', coalesce((select (value #>> '{}')::numeric from app_settings where key = 'db_limit_mb'), 500),
    'storage_limit_mb', coalesce((select (value #>> '{}')::numeric from app_settings where key = 'storage_limit_mb'), 1024),
    'last_backup_at', (select max(created_at) from backup_log where kind = 'export')
  );
end $$;

-- Restores one batch of rows into one table (see the block comment).
-- Only the columns present in the backup rows are written, so a backup
-- from an older version of the app (missing newer columns) restores
-- cleanly and leaves those newer columns at their current/default values.
create or replace function public.admin_restore_table(p_table text, p_rows jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare
  v_pk text[];
  v_cols text[];
  v_col_list text;
  v_update text;
  v_count integer;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can restore backups';
  end if;

  v_pk := case p_table
    when 'profiles' then array['id']
    when 'groups' then array['id']
    when 'group_members' then array['group_id', 'user_id']
    when 'group_join_requests' then array['id']
    when 'event_calendars' then array['id']
    when 'event_calendar_handlers' then array['calendar_id', 'user_id']
    when 'avatar_presets' then array['id']
    when 'lgu_locations' then array['id']
    when 'barangay_events' then array['id']
    when 'event_attachments' then array['id']
    when 'event_comments' then array['id']
    when 'event_reminders_sent' then array['event_id', 'user_id', 'reminder_window']
    when 'app_reviews' then array['id']
    when 'app_settings' then array['key']
    else null
  end;
  if v_pk is null then
    raise exception 'Table % can''t be restored', p_table;
  end if;
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    return 0;
  end if;

  -- Columns that exist in the table AND appear in the backup rows.
  select array_agg(c.column_name::text order by c.ordinal_position)
    into v_cols
    from information_schema.columns c
    where c.table_schema = 'public' and c.table_name = p_table
      and c.is_generated = 'NEVER'
      and exists (select 1 from jsonb_array_elements(p_rows) r where r ? c.column_name);
  if v_cols is null or not (v_pk <@ v_cols) then
    raise exception 'Backup rows for % are missing their key columns', p_table;
  end if;

  select string_agg(format('%I', col), ', ') into v_col_list from unnest(v_cols) col;
  select string_agg(format('%I = excluded.%I', col, col), ', ') into v_update
    from unnest(v_cols) col where not (col = any (v_pk));

  execute format('alter table public.%I disable trigger user', p_table);
  execute format(
    'insert into public.%I (%s) select %s from jsonb_populate_recordset(null::public.%I, $1) on conflict (%s) do %s',
    p_table, v_col_list, v_col_list, p_table,
    (select string_agg(format('%I', k), ', ') from unnest(v_pk) k),
    case when v_update is null then 'nothing' else 'update set ' || v_update end
  ) using p_rows;
  get diagnostics v_count = row_count;
  -- Restoring an old copy of profiles must never take the superadmin role
  -- away from the person doing the restore (they'd be locked out of the
  -- portal halfway through).
  if p_table = 'profiles' then
    update profiles set role = 'superadmin', admin_permissions = '{}'::jsonb where id = auth.uid();
  end if;
  execute format('alter table public.%I enable trigger user', p_table);
  return v_count;
end $$;

-- Replace mode: empties the content tables (children first) with their
-- triggers off, so nothing pushes "event cancelled" or similar. Never
-- touches profiles, login accounts, app settings, or the backup log.
create or replace function public.admin_restore_wipe()
returns void language plpgsql security definer set search_path = public as $$
declare
  v_table text;
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can restore backups';
  end if;
  foreach v_table in array array[
    'event_comments', 'event_attachments', 'event_reminders_sent', 'group_join_requests',
    'group_members', 'barangay_events', 'groups', 'lgu_locations', 'event_calendar_handlers', 'event_calendars', 'app_reviews'
  ] loop
    if to_regclass('public.' || v_table) is not null then
      execute format('alter table public.%I disable trigger user', v_table);
      execute format('delete from public.%I', v_table);
      execute format('alter table public.%I enable trigger user', v_table);
    end if;
  end loop;
end $$;

revoke all on function public.admin_record_backup(text, text, jsonb, integer, text) from public, anon;
revoke all on function public.admin_database_usage() from public, anon;
revoke all on function public.admin_restore_table(text, jsonb) from public, anon;
revoke all on function public.admin_restore_wipe() from public, anon;
grant execute on function public.admin_record_backup(text, text, jsonb, integer, text) to authenticated;
grant execute on function public.admin_database_usage() to authenticated;
grant execute on function public.admin_restore_table(text, jsonb) to authenticated;
grant execute on function public.admin_restore_wipe() to authenticated;

notify pgrst, 'reload schema';

-- ============================================================
-- Event attachment uploads turned off (October 2026). Safe to re-run.
--
-- (Superseded for NEW files by the "Files on Hostinger" block below:
-- attachments came back, stored on the Hostinger site instead. What this
-- block still does: Supabase Storage itself takes no new uploads.)
--
-- To keep the Supabase free tier's file storage from filling up, the
-- app no longer lets anyone attach files to events. This also stops
-- older app versions still in people's hands: their upload just fails
-- quietly (the event itself still saves — uploads were always
-- non-fatal there). Files attached before stay viewable, and their
-- posters can still delete them, which frees the space. Backups still
-- include them, and a restore can still put them back (it uses the
-- service role, not these policies).
--
-- Kept at the end of the file on purpose: the original attachments block
-- recreates these policies if missing, so this has to have the final say.
-- To allow uploads again, re-run that original block and delete this one.
-- ============================================================
drop policy if exists "creator can add attachments" on public.event_attachments;
drop policy if exists "upload event attachment files" on storage.objects;

-- ============================================================
-- Files on Hostinger: event attachments + profile pictures (October 2026).
-- Safe to re-run. Must come after the "uploads turned off" block above.
--
-- The file bytes now live on the Hostinger site (hostinger/ folder in this
-- repo: a small PHP API at calendar.bongabong.gov.ph/api). Supabase keeps
-- the records and decides who may do what — the PHP API checks every
-- request by calling Supabase AS the signed-in user, so these RLS rules
-- still apply. Supabase Storage uploads stay off (block above); files
-- already there keep working.
--
--   * event_attachments.storage_provider says where a file lives
--     ('supabase' for older files, 'hostinger' for new ones). Only the
--     event's poster can add one, and only as a Hostinger file.
--   * avatar_presets: profile pictures the superadmin adds to the
--     Anime / Animal / Person choices (on top of the ones built into the
--     app). Everyone signed in can read them.
--   * Users can also upload their own photo: profiles.avatar_url then holds
--     its Hostinger link instead of a built-in picture's name.
--   * admin_reset_avatar: the superadmin removes someone's photo
--     (moderation) — they go back to no picture.
-- ============================================================

alter table public.event_attachments
  add column if not exists storage_provider text not null default 'supabase';
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'event_attachments_storage_provider_check') then
    alter table public.event_attachments add constraint event_attachments_storage_provider_check
      check (storage_provider in ('supabase', 'hostinger'));
  end if;
end $$;

drop policy if exists "creator can add hostinger attachments" on public.event_attachments;
create policy "creator can add hostinger attachments" on public.event_attachments
  for insert
  with check (
    storage_provider = 'hostinger'
    and uploaded_by = auth.uid()
    and exists (select 1 from barangay_events be where be.id = event_attachments.event_id and be.created_by_id = auth.uid())
  );

create table if not exists public.avatar_presets (
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('anime', 'animal', 'person')),
  url text not null,
  storage_path text,
  sort_order integer not null default 0,
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null
);
alter table public.avatar_presets enable row level security;
drop policy if exists "Signed-in users read avatar_presets" on public.avatar_presets;
create policy "Signed-in users read avatar_presets" on public.avatar_presets
  for select using (auth.uid() is not null);
drop policy if exists "Superadmin manages avatar_presets" on public.avatar_presets;
create policy "Superadmin manages avatar_presets" on public.avatar_presets
  for all
  using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'))
  with check (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

-- Moderation: clears someone's profile picture. The existing avatar sync
-- triggers update their events and chat messages to match.
create or replace function public.admin_reset_avatar(p_user_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles where id = auth.uid() and role = 'superadmin') then
    raise exception 'Only a superadmin can remove profile pictures';
  end if;
  update profiles set avatar_url = null where id = p_user_id;
end $$;
revoke all on function public.admin_reset_avatar(uuid) from public, anon;
grant execute on function public.admin_reset_avatar(uuid) to authenticated;

-- System page: Hostinger plan storage (Cloud Startup includes about 100 GB;
-- check hPanel and adjust on the System page).
insert into public.app_settings (key, value) values ('hostinger_limit_mb', '102400'::jsonb)
on conflict (key) do nothing;

notify pgrst, 'reload schema';

-- ============================================================
-- New sign-ups (Oct 2026). Safe to re-run.
--   * notify_new_signup: when someone creates an account in the app, every
--     superadmin gets a push (send-signup-notification) so authorized staff
--     can be promoted to LGU member from the portal's Users -> New sign-ups.
--     Only self sign-ups: those start as 'citizen'; accounts the portal
--     creates (admin-create-account) are inserted with their role already
--     set, and kiosk accounts are skipped.
--   * The portal remembers what was already reviewed in app_settings
--     ('signups_reviewed_at'), so nothing else is needed here.
--   Deploy: supabase functions deploy send-signup-notification --use-api --no-verify-jwt
-- ============================================================

create or replace function public.notify_new_signup()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_recipients jsonb;
  v_secret text;
begin
  if new.role <> 'citizen' or coalesce(new.is_kiosk_account, false) then
    return new;
  end if;

  select coalesce(jsonb_agg(p.id), '[]'::jsonb) into v_recipients
    from profiles p where p.role = 'superadmin' and p.id <> new.id;
  if jsonb_array_length(v_recipients) = 0 then
    return new;
  end if;

  select ds.decrypted_secret into v_secret
    from vault.decrypted_secrets ds where ds.name = 'reminder_cron_secret';
  if v_secret is null then
    raise warning 'notify_new_signup: vault secret reminder_cron_secret is missing; no push sent';
    return new;
  end if;

  perform net.http_post(
    url := 'https://xuxnoydakqembrytdbyz.supabase.co/functions/v1/send-signup-notification',
    headers := jsonb_build_object(
      'Authorization', 'Bearer ' || v_secret,
      'Content-Type', 'application/json'
    ),
    body := jsonb_build_object(
      'user_id', new.id,
      'display_name', new.display_name,
      'email', new.email,
      'recipients', v_recipients
    ),
    timeout_milliseconds := 30000
  );
  return new;
exception when others then
  -- Never block someone's sign-up over a notification.
  raise warning 'notify_new_signup failed: %', sqlerrm;
  return new;
end $$;
revoke all on function public.notify_new_signup() from public, anon, authenticated;

-- AFTER INSERT only: the app's profile save is an upsert, and an upsert
-- that updates an existing row fires UPDATE triggers, not this one.
drop trigger if exists notify_new_signup on public.profiles;
create trigger notify_new_signup
  after insert on public.profiles
  for each row execute function public.notify_new_signup();

notify pgrst, 'reload schema';

-- ============================================================
-- Calendar cell style synced to the profile (October 2026).
-- The Month/Week grid's Dots / Event titles choice was device-only
-- (SharedPreferences); it now follows the user across sessions and
-- devices like theme_mode/ui_style/display_mode. 'dots' | 'titles' —
-- mirrors CalendarCellStyle's .name values client-side
-- (lib/theme_controller.dart). Covered by the existing "update your own
-- profile" policy. Safe to re-run on an existing database.
-- ============================================================

alter table public.profiles add column if not exists calendar_cell_style text not null default 'dots';

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'profiles_calendar_cell_style_check') then
    alter table public.profiles add constraint profiles_calendar_cell_style_check
      check (calendar_cell_style in ('dots', 'titles'));
  end if;
end $$;

notify pgrst, 'reload schema';

-- ============================================================
-- Accomplishment report + Mayor's schedule (October 2026). Safe to re-run.
--   The portal's Report page counts the superadmin's duties for a period
--   (the semi-monthly Performance Report). Most numbers come from data the
--   app already keeps; this block adds the one thing it didn't: who added,
--   changed, or removed what.
--   * admin_activity_log: one row per change. Triggers fill it for
--     non-personal events (anyone's), for a superadmin's changes to OTHER
--     accounts (role, LGU application, admin permissions, kiosk), and for
--     calendars, their handlers, and event locations. Account actions that
--     run in Edge Functions with the service role (create, edit, delete,
--     reset password) can't be traced to a person here, so the portal logs
--     those itself ('account.*' kinds only).
--   * admin_report_data(from, to): everything the Report page needs.
--   Entries typed by hand, ratings, weights, and the Dashboard schedule's
--   filter (e.g. a "Mayor's Office" calendar) live in app_settings
--   ('ar_YYYY-MM', 'ar_weights', 'schedule_filter'), so backups already
--   include them.
--   Changes made before this block runs aren't in the log; events the
--   superadmin posted before then still count, through created_by_id.
--   Restores and wipes disable user triggers, so they never fill the log.
-- ============================================================

create table if not exists public.admin_activity_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id) on delete set null,
  kind text not null,
  ref_id text,
  title text,
  created_at timestamptz not null default now()
);
create index if not exists admin_activity_log_actor_created_idx
  on public.admin_activity_log (actor_id, created_at);
alter table public.admin_activity_log enable row level security;

drop policy if exists "Superadmin reads admin_activity_log" on public.admin_activity_log;
create policy "Superadmin reads admin_activity_log" on public.admin_activity_log
  for select using (exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));
drop policy if exists "Superadmin logs own account actions" on public.admin_activity_log;
create policy "Superadmin logs own account actions" on public.admin_activity_log
  for insert with check (
    actor_id = auth.uid()
    and kind in ('account.create', 'account.edit', 'account.delete', 'account.password')
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin'));

-- Events: 'event.add' / 'event.update' / 'event.delete'. Only what a
-- signed-in person did (not the service role), only events others can see,
-- and an update only when something on the schedule changed (not a color,
-- or a calendar name the rename trigger copies over). Changes made by
-- another trigger or a cascade (pg_trigger_depth() > 1), like a deleted
-- group taking its events with it, aren't separate actions.
create or replace function public.log_event_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := auth.uid();
begin
  if v_actor is null or pg_trigger_depth() > 1 then
    return null;
  end if;
  if tg_op = 'INSERT' then
    if new.event_type <> 'personal' then
      insert into admin_activity_log (actor_id, kind, ref_id, title) values (v_actor, 'event.add', new.id, new.title);
    end if;
  elsif tg_op = 'UPDATE' then
    if new.event_type <> 'personal'
       and (old.title, old.location, old.start_time, old.end_time, old.description, old.daily_overrides)
           is distinct from (new.title, new.location, new.start_time, new.end_time, new.description, new.daily_overrides) then
      insert into admin_activity_log (actor_id, kind, ref_id, title) values (v_actor, 'event.update', new.id, new.title);
    end if;
  elsif old.event_type <> 'personal' then
    insert into admin_activity_log (actor_id, kind, ref_id, title) values (v_actor, 'event.delete', old.id, old.title);
  end if;
  return null;
exception when others then
  -- Never block an event change over the log.
  raise warning 'log_event_activity failed: %', sqlerrm;
  return null;
end $$;
revoke all on function public.log_event_activity() from public, anon, authenticated;

drop trigger if exists log_event_activity on public.barangay_events;
create trigger log_event_activity
  after insert or update or delete on public.barangay_events
  for each row execute function public.log_event_activity();

-- Accounts: a superadmin changing someone else's account. ref_id is the
-- account; title is the new role or application status. Names aren't
-- copied here — the portal looks them up, so the log holds no personal data.
create or replace function public.log_account_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := auth.uid();
  v_kind text;
  v_title text;
begin
  if v_actor is null or v_actor = new.id
     or not exists (select 1 from profiles p where p.id = v_actor and p.role = 'superadmin') then
    return null;
  end if;
  if old.lgu_request_status = 'pending' and new.lgu_request_status is distinct from 'pending' then
    v_kind := 'account.application';
    v_title := new.lgu_request_status;
  elsif old.role is distinct from new.role then
    v_kind := 'account.role';
    v_title := new.role;
  elsif old.admin_permissions is distinct from new.admin_permissions then
    v_kind := 'account.permissions';
  elsif old.is_kiosk_account is distinct from new.is_kiosk_account then
    v_kind := 'account.kiosk';
    v_title := case when new.is_kiosk_account then 'on' else 'off' end;
  elsif (old.kiosk_passcode, old.kiosk_passcode_fail_count, old.kiosk_passcode_locked_until)
        is distinct from (new.kiosk_passcode, new.kiosk_passcode_fail_count, new.kiosk_passcode_locked_until) then
    v_kind := 'account.passcode';
  else
    return null;
  end if;
  insert into admin_activity_log (actor_id, kind, ref_id, title) values (v_actor, v_kind, new.id::text, v_title);
  return null;
exception when others then
  raise warning 'log_account_activity failed: %', sqlerrm;
  return null;
end $$;
revoke all on function public.log_account_activity() from public, anon, authenticated;

drop trigger if exists log_account_activity on public.profiles;
create trigger log_account_activity
  after update on public.profiles
  for each row execute function public.log_account_activity();

-- Setup: calendars ('calendar.*'), their handlers ('handler.*'), and event
-- locations ('location.*'). Reordering calendar tabs isn't logged.
create or replace function public.log_setup_activity()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := auth.uid();
  v_row jsonb;
  v_area text;
begin
  if v_actor is null or pg_trigger_depth() > 1 then
    return null;
  end if;
  if tg_op = 'DELETE' then
    v_row := to_jsonb(old);
  else
    v_row := to_jsonb(new);
  end if;
  if tg_op = 'UPDATE' and (to_jsonb(new) - 'sort_order') = (to_jsonb(old) - 'sort_order') then
    return null;
  end if;
  v_area := case tg_table_name
    when 'event_calendars' then 'calendar'
    when 'event_calendar_handlers' then 'handler'
    else 'location'
  end;
  insert into admin_activity_log (actor_id, kind, ref_id, title) values (
    v_actor,
    v_area || '.' || case tg_op when 'INSERT' then 'add' when 'UPDATE' then 'update' else 'delete' end,
    coalesce(v_row->>'id', v_row->>'calendar_id'),
    coalesce(v_row->>'name', (select c.name from event_calendars c where c.id::text = v_row->>'calendar_id'))
  );
  return null;
exception when others then
  raise warning 'log_setup_activity failed: %', sqlerrm;
  return null;
end $$;
revoke all on function public.log_setup_activity() from public, anon, authenticated;

drop trigger if exists log_setup_activity on public.event_calendars;
create trigger log_setup_activity
  after insert or update or delete on public.event_calendars
  for each row execute function public.log_setup_activity();
drop trigger if exists log_setup_activity on public.event_calendar_handlers;
create trigger log_setup_activity
  after insert or update or delete on public.event_calendar_handlers
  for each row execute function public.log_setup_activity();
drop trigger if exists log_setup_activity on public.lgu_locations;
create trigger log_setup_activity
  after insert or update or delete on public.lgu_locations
  for each row execute function public.log_setup_activity();

-- The Report page's numbers for the days p_from .. p_to - 1 (Manila dates;
-- p_to is the day after the last day). Logged times are real instants;
-- event times and created_at are Philippine wall-clock labeled UTC (see the
-- "Reminder timing fix" block), so each is compared in its own convention.
create or replace function public.admin_report_data(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := auth.uid();
  v_from timestamptz := p_from::timestamp at time zone 'Asia/Manila';
  v_to timestamptz := p_to::timestamp at time zone 'Asia/Manila';
  v_wall_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_wall_to timestamptz := p_to::timestamp at time zone 'UTC';
begin
  if not exists (select 1 from profiles p where p.id = v_me and p.role = 'superadmin') then
    raise exception 'Only a superadmin can view the report';
  end if;
  return jsonb_build_object(
    'activity', (
      select coalesce(jsonb_agg(jsonb_build_object('kind', l.kind, 'ref', l.ref_id, 'title', l.title, 'at', l.created_at)
                                order by l.created_at), '[]'::jsonb)
      from admin_activity_log l
      where l.actor_id = v_me and l.created_at >= v_from and l.created_at < v_to),
    -- Covers events posted before the log existed (and is deduplicated
    -- against 'event.add' by the portal).
    'events_added', (
      select coalesce(jsonb_agg(jsonb_build_object('ref', e.id, 'title', e.title, 'at', e.created_at)
                                order by e.created_at), '[]'::jsonb)
      from barangay_events e
      where e.created_by_id = v_me and e.event_type <> 'personal'
        and e.created_at >= v_wall_from and e.created_at < v_wall_to),
    'reminders_sent', (
      select count(*) from event_reminders_sent r where r.sent_at >= v_from and r.sent_at < v_to),
    'reminded_events', (
      select count(distinct r.event_id) from event_reminders_sent r where r.sent_at >= v_from and r.sent_at < v_to),
    'backups', (
      select coalesce(jsonb_agg(jsonb_build_object('kind', b.kind, 'mode', b.mode, 'at', b.created_at)
                                order by b.created_at), '[]'::jsonb)
      from backup_log b
      where b.created_by = v_me and b.created_at >= v_from and b.created_at < v_to),
    'log_since', (select min(l.created_at) from admin_activity_log l)
  );
end $$;
revoke all on function public.admin_report_data(date, date) from public, anon;
grant execute on function public.admin_report_data(date, date) to authenticated;

notify pgrst, 'reload schema';

-- ============================================================
-- Events on several dates (November 2026). Safe to re-run.
--   An event that happens on separate dates (e.g. every Saturday-Sunday of
--   a month) is saved as one row per date, linked by series_id = the id of
--   the series' "home" row (whose own series_id is its own id). Each date
--   keeps everything a normal event has — its own reminders, calendar
--   entry, conflict checks — and older apps simply see separate events.
--   The app shows one post in the Feed, one notification, and ONE shared
--   chat and set of files, which live on the home row.
--   * check_event_series: a row may only join a series whose home row has
--     the same creator, so nobody can attach their event to someone else's.
--   * rehome_event_series: deleting the home date moves the chat messages
--     and attached files to the next date (same creator), which becomes the
--     new home, instead of the delete cascade removing them. A series left
--     with one date becomes an ordinary event again.
--   Deleting every date: delete the other dates first, then the home date
--   (the app does this) — one DELETE statement covering several dates of the
--   same series would trip over the rows this trigger updates.
--   Also redeploy send-event-notification (only the home date notifies).
-- ============================================================

alter table public.barangay_events add column if not exists series_id text;
create index if not exists barangay_events_series_idx
  on public.barangay_events (series_id) where series_id is not null;

create or replace function public.check_event_series()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.series_id is null or new.series_id = new.id then
    return new;
  end if;
  if tg_op = 'UPDATE' and new.series_id is not distinct from old.series_id then
    return new;
  end if;
  if not exists (
    select 1 from barangay_events h
    where h.id = new.series_id and h.series_id = h.id
      and h.created_by_id is not distinct from new.created_by_id
  ) then
    raise exception 'An event can only be added to a series of dates by its own creator';
  end if;
  return new;
end $$;
revoke all on function public.check_event_series() from public, anon, authenticated;

drop trigger if exists check_event_series on public.barangay_events;
create trigger check_event_series
  before insert or update of series_id on public.barangay_events
  for each row execute function public.check_event_series();

-- Security definer: event_comments and event_attachments have no client
-- update policies, so under the deleting user's own RLS these moves would
-- silently match nothing.
create or replace function public.rehome_event_series()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_next text;
  v_left integer;
begin
  if old.series_id is distinct from old.id then
    return old;
  end if;
  select e.id into v_next
    from barangay_events e
    where e.series_id = old.id and e.id <> old.id
      and e.created_by_id is not distinct from old.created_by_id
    order by e.start_time, e.id
    limit 1;
  if v_next is null then
    return old;
  end if;

  update event_comments set event_id = v_next where event_id = old.id;
  update event_attachments set event_id = v_next where event_id = old.id;

  select count(*) into v_left
    from barangay_events e
    where e.series_id = old.id and e.id <> old.id;
  -- The next date becomes the home (or, if it's the only one left, an
  -- ordinary event); the rest point at it.
  update barangay_events set series_id = case when v_left > 1 then v_next end
    where id = v_next;
  update barangay_events set series_id = v_next
    where series_id = old.id and id not in (old.id, v_next);
  return old;
end $$;
revoke all on function public.rehome_event_series() from public, anon, authenticated;

drop trigger if exists rehome_event_series on public.barangay_events;
create trigger rehome_event_series
  before delete on public.barangay_events
  for each row execute function public.rehome_event_series();

notify pgrst, 'reload schema';

-- ============================================================
-- Calendar API for other LGU systems (November 2026). Safe to re-run.
--   Lets another LGU system (e.g. the new intranet website) read the
--   calendar as JSON, so the LGU keeps ONE calendar instead of building a
--   second one. Read-only.
--   * api_keys: one row per system that may read. The superadmin makes
--     keys on the portal's API page. Requests are checked against the key's
--     SHA-256 hash; the key itself is kept encrypted in Supabase Vault so
--     the superadmin can copy it again (admin_reveal_api_key), and it's
--     deleted from Vault when the key is revoked. Each key reads Public
--     events and/or the custom calendars (all of them, including ones added
--     later, or only chosen ones) and/or the events of groups the
--     superadmin ticks for it — never Personal events, and no group that
--     isn't ticked. Revoking stops it on the next request.
--   * api_list_events / api_list_calendars: called for every request by
--     the Hostinger endpoint api/events.php, as anon with the publishable
--     key (so Hostinger still holds no secret key). The API key is checked
--     in here, and each key may make up to 300 requests a minute, which
--     stops a runaway script from loading the database. Errors use
--     PostgREST's PTxxx codes, so they arrive as that HTTP status.
--   * Times come out as ISO 8601 with +08:00 (they're stored as Philippine
--     wall clock labeled UTC — see "Reminder timing fix"). Each event also
--     lists its days: in the app, a multi-day event's start and end times
--     apply on EACH day (unless that day has its own hours), not as one
--     continuous block, and "days" spells that out for other systems.
--   * api_keys' own times (created_at, last_used_at, revoked_at) are real
--     moments (now()), not the event convention.
--   * API keys aren't part of backups: after restoring onto a new back
--     end, make new keys.
--   Also upload hostinger/public_html/api/events.php (hostinger/README.md);
--   hostinger/CALENDAR_API.md is the guide for the system's developer.
-- ============================================================

create table if not exists public.api_keys (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(trim(name)) between 1 and 80),
  -- The start of the key ("ecal_1a2b3c4d"), so the portal can show which
  -- key is which without keeping the key itself.
  key_prefix text not null,
  key_hash text not null unique,
  include_public boolean not null default true,
  -- null = every calendar, including ones added later; '{}' = none.
  calendar_ids uuid[],
  created_at timestamptz not null default now(),
  created_by uuid references public.profiles(id) on delete set null,
  last_used_at timestamptz,
  request_count bigint not null default 0,
  revoked_at timestamptz,
  rate_window_start timestamptz,
  rate_window_count integer not null default 0,
  -- Groups whose events this key may read ('{}' = none).
  group_ids uuid[] not null default '{}',
  -- The key itself, encrypted in vault.secrets (null for keys made before
  -- keys could be copied again, and after revoking).
  vault_secret_id uuid
);
alter table public.api_keys add column if not exists group_ids uuid[] not null default '{}';
alter table public.api_keys add column if not exists vault_secret_id uuid;
alter table public.api_keys enable row level security;
-- No policies on purpose: nothing reads or writes this table directly,
-- only the functions below.
revoke all on table public.api_keys from anon, authenticated;

-- A stored event time (Philippine wall clock labeled UTC) as real ISO 8601.
create or replace function public.api_iso(p_ts timestamptz)
returns text language sql stable set search_path = public as $$
  select to_char(p_ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS') || '+08:00';
$$;

-- A Philippine date plus minutes after midnight as ISO 8601.
create or replace function public.api_day_iso(p_day date, p_minutes integer)
returns text language sql stable set search_path = public as $$
  select to_char(p_day::timestamp, 'YYYY-MM-DD') || 'T'
    || lpad((least(greatest(p_minutes, 0), 1439) / 60)::text, 2, '0') || ':'
    || lpad((least(greatest(p_minutes, 0), 1439) % 60)::text, 2, '0') || ':00+08:00';
$$;

-- The app's color labels (lib/event_colors.dart) as hex.
create or replace function public.api_color(p_key text)
returns text language sql immutable set search_path = public as $$
  select case p_key
    when 'tomato' then '#E85D50'
    when 'tangerine' then '#F0932B'
    when 'banana' then '#F2C94C'
    when 'basil' then '#2FA36B'
    when 'peacock' then '#2B8FD6'
    when 'blueberry' then '#5B6ACF'
    when 'grape' then '#9B59B6'
    when 'graphite' then '#7A8288'
  end;
$$;

-- One event as the API shows it. Takes the row as jsonb (to_jsonb(e)), so
-- a column from a block that hasn't been run yet just comes out empty.
-- Builds json, not jsonb, so the fields keep this order in the output
-- (jsonb would sort them).
create or replace function public.api_event_json(p jsonb, p_calendar_color text)
returns json language plpgsql stable set search_path = public as $$
declare
  v_start timestamp := (p->>'start_time')::timestamptz at time zone 'UTC';
  v_end timestamp := (p->>'end_time')::timestamptz at time zone 'UTC';
  v_start_min integer := extract(hour from v_start)::integer * 60 + extract(minute from v_start)::integer;
  v_end_min integer := extract(hour from v_end)::integer * 60 + extract(minute from v_end)::integer;
  v_multi boolean := v_end::date > v_start::date;
  v_overrides jsonb := case when jsonb_typeof(p->'daily_overrides') = 'array'
                         then p->'daily_overrides' else '[]'::jsonb end;
  v_location text := btrim(coalesce(p->>'location', ''));
  v_days json[] := '{}';
  v_day date;
  v_o jsonb;
  v_from integer;
  v_to integer;
begin
  -- One entry per day. A day with its own hours (daily_overrides) uses
  -- them; otherwise a multi-day event's start and end times are that
  -- day's window, as in the app. If the end time is earlier than the start
  -- (e.g. 10 PM to 2 AM the next day), the event is one continuous stretch.
  for v_day in
    select d::date
      from generate_series(v_start::date::timestamp, least(v_end::date, v_start::date + 366)::timestamp, interval '1 day') d
  loop
    v_o := null;
    select o into v_o
      from jsonb_array_elements(v_overrides) o
      where left(o->>'day', 10) = to_char(v_day::timestamp, 'YYYY-MM-DD')
        and (o->>'start_minutes') ~ '^[0-9]{1,4}$'
        and (o->>'end_minutes') ~ '^[0-9]{1,4}$'
      limit 1;
    if v_o is not null then
      v_from := (v_o->>'start_minutes')::integer;
      v_to := (v_o->>'end_minutes')::integer;
    elsif v_multi and v_end_min <= v_start_min then
      v_from := case when v_day = v_start::date then v_start_min else 0 end;
      v_to := case when v_day = v_end::date then v_end_min else 1439 end;
    else
      v_from := v_start_min;
      v_to := v_end_min;
    end if;
    v_days := v_days || json_build_object(
      'date', to_char(v_day::timestamp, 'YYYY-MM-DD'),
      'start', public.api_day_iso(v_day, v_from),
      'end', public.api_day_iso(v_day, v_to),
      'all_day', v_from = 0 and v_to >= 1439);
  end loop;

  return json_build_object(
    'id', p->>'id',
    'title', p->>'title',
    'description', coalesce(p->>'description', ''),
    -- 'Other' is what the app saves when no venue was given.
    'location', case when lower(v_location) in ('', 'other') then null else v_location end,
    'start', public.api_iso((p->>'start_time')::timestamptz),
    'end', public.api_iso((p->>'end_time')::timestamptz),
    'all_day', v_start_min = 0 and v_end_min >= 1439,
    'days', to_json(v_days),
    -- The app calls 'shared' events Group events.
    'type', case when p->>'event_type' = 'shared' then 'group' else p->>'event_type' end,
    'calendar', case when p->>'event_type' = 'calendar' and p->>'calendar_id' is not null
                  then json_build_object('id', p->>'calendar_id', 'name', p->>'calendar_name') end,
    'group', case when p->>'event_type' = 'shared' and p->>'group_id' is not null
               then json_build_object('id', p->>'group_id', 'name', p->>'group_name') end,
    'color', public.api_color(coalesce(p->>'color_key', p_calendar_color)),
    'contact_number', nullif(btrim(coalesce(p->>'contact_number', '')), ''),
    'posted_by', json_build_object(
      'name', nullif(btrim(coalesce(p->>'created_by_name', '')), ''),
      'office', nullif(btrim(coalesce(p->>'created_by_department', '')), '')),
    'posted_at', public.api_iso((p->>'created_at')::timestamptz),
    -- The same value on every date of an event held on several dates.
    'series_id', p->>'series_id'
  );
end $$;

-- Checks an API key and counts the request. Returns the key's row; a bad
-- or revoked key is HTTP 401, too many requests this minute HTTP 429 (hint
-- = seconds to wait). Rejected requests aren't counted (the error rolls
-- the count back).
create or replace function public.api_key_use(p_key text)
returns public.api_keys
language plpgsql security definer set search_path = public as $$
declare
  v_key api_keys;
  v_hash text;
begin
  if p_key is null or p_key !~ '^ecal_[0-9a-f]{64}$' then
    raise exception 'invalid_api_key' using errcode = 'PT401';
  end if;
  v_hash := encode(sha256(convert_to(p_key, 'UTF8')), 'hex');
  update api_keys k set
    rate_window_count = case when k.rate_window_start > now() - interval '1 minute'
                          then k.rate_window_count + 1 else 1 end,
    rate_window_start = case when k.rate_window_start > now() - interval '1 minute'
                          then k.rate_window_start else now() end,
    request_count = k.request_count + 1,
    last_used_at = now()
  where k.key_hash = v_hash and k.revoked_at is null
  returning k.* into v_key;
  if not found then
    raise exception 'invalid_api_key' using errcode = 'PT401';
  end if;
  if v_key.rate_window_count > 300 then
    raise exception 'rate_limited' using errcode = 'PT429',
      hint = greatest(1, ceil(extract(epoch from v_key.rate_window_start + interval '1 minute' - now())))::text;
  end if;
  return v_key;
end $$;

-- The one rule for what a key may read: Public events if allowed, events
-- in its calendars, and events of the groups ticked for it. Never Personal
-- events, and never a group that isn't ticked.
drop function if exists public.api_key_can_read(public.api_keys, text, uuid);
create or replace function public.api_key_can_read(p_key public.api_keys, p_event_type text, p_calendar_id uuid, p_group_id uuid)
returns boolean language sql immutable set search_path = public as $$
  select coalesce(
    (p_event_type = 'public' and p_key.include_public)
    or (p_event_type = 'calendar'
        and (p_key.calendar_ids is null or p_calendar_id = any(p_key.calendar_ids)))
    or (p_event_type = 'shared' and p_group_id = any(p_key.group_ids)),
    false);
$$;

-- Events the key may read that overlap [from, to] (Philippine dates;
-- default today to 30 days ahead, at most 366 days), oldest first, or one
-- event by id.
create or replace function public.api_list_events(
  p_key text,
  p_from date default null,
  p_to date default null,
  p_type text default null,
  p_calendar_id uuid default null,
  p_event_id text default null,
  p_limit integer default 500,
  p_offset integer default 0
)
returns json
language plpgsql security definer set search_path = public as $$
declare
  v_key api_keys;
  v_from date;
  v_to date;
  v_limit integer := coalesce(p_limit, 500);
  v_offset integer := coalesce(p_offset, 0);
  v_event json;
  v_events json;
  v_more boolean;
begin
  v_key := public.api_key_use(p_key);

  if p_event_id is not null then
    select public.api_event_json(to_jsonb(e), c.color_key) into v_event
      from barangay_events e
      left join event_calendars c on c.id = e.calendar_id
      where e.id = p_event_id
        and public.api_key_can_read(v_key, e.event_type, e.calendar_id, e.group_id);
    if v_event is null then
      raise exception 'not_found' using errcode = 'PT404';
    end if;
    return json_build_object('event', v_event);
  end if;

  v_from := coalesce(p_from, (now() at time zone 'Asia/Manila')::date);
  v_to := coalesce(p_to, v_from + 30);
  if v_to < v_from then
    raise exception 'invalid_parameter' using errcode = 'PT400', detail = '"to" is before "from".';
  end if;
  if v_to - v_from > 366 then
    raise exception 'invalid_parameter' using errcode = 'PT400', detail = 'Ask for at most 366 days at a time.';
  end if;
  if p_type is not null and p_type not in ('public', 'calendar', 'group') then
    raise exception 'invalid_parameter' using errcode = 'PT400', detail = '"type" must be public, calendar, or group.';
  end if;
  if v_limit not between 1 and 1000 or v_offset < 0 then
    raise exception 'invalid_parameter' using errcode = 'PT400', detail = '"limit" must be 1 to 1000, and "offset" 0 or more.';
  end if;

  with picked as (
    select to_jsonb(e) as row_json, c.color_key as calendar_color, e.start_time, e.id
      from barangay_events e
      left join event_calendars c on c.id = e.calendar_id
      where public.api_key_can_read(v_key, e.event_type, e.calendar_id, e.group_id)
        and (p_type is null or e.event_type = case p_type when 'group' then 'shared' else p_type end)
        and (p_calendar_id is null or e.calendar_id = p_calendar_id)
        -- Overlaps the dates, comparing in the stored convention.
        and e.start_time < ((v_to + 1)::timestamp at time zone 'UTC')
        and e.end_time >= (v_from::timestamp at time zone 'UTC')
      order by e.start_time, e.id
      limit v_limit + 1 offset v_offset
  ), numbered as (
    select p.*, row_number() over (order by p.start_time, p.id) as n from picked p
  )
  select coalesce(json_agg(public.api_event_json(n.row_json, n.calendar_color) order by n.n)
                    filter (where n.n <= v_limit), '[]'::json),
         count(*) > v_limit
    into v_events, v_more
    from numbered n;

  return json_build_object(
    'from', to_char(v_from::timestamp, 'YYYY-MM-DD'),
    'to', to_char(v_to::timestamp, 'YYYY-MM-DD'),
    'count', json_array_length(v_events),
    'offset', v_offset,
    'limit', v_limit,
    'has_more', v_more,
    'events', v_events
  );
end $$;

-- What the key may read: whether Public events, which calendars (archived
-- ones too — their events still show in the app, under All), and which groups.
create or replace function public.api_list_calendars(p_key text)
returns json
language plpgsql security definer set search_path = public as $$
declare
  v_key api_keys;
begin
  v_key := public.api_key_use(p_key);
  return json_build_object(
    'public_events', v_key.include_public,
    'calendars', coalesce((
      select json_agg(json_build_object(
          'id', c.id,
          'name', c.name,
          'color', public.api_color(c.color_key),
          'icon', c.icon,
          'archived', c.archived_at is not null)
        order by c.archived_at is not null, c.sort_order, c.name)
      from event_calendars c
      where v_key.calendar_ids is null or c.id = any(v_key.calendar_ids)
    ), '[]'::json),
    'groups', coalesce((
      select json_agg(json_build_object('id', g.id, 'name', g.name) order by lower(g.name))
      from groups g
      where g.id = any(v_key.group_ids)
    ), '[]'::json));
end $$;

-- ---- Portal (superadmin only) ----

create or replace function public.admin_list_api_keys()
returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'id', k.id,
        'name', k.name,
        'key_prefix', k.key_prefix,
        'include_public', k.include_public,
        'calendar_ids', k.calendar_ids,
        'group_ids', k.group_ids,
        'can_copy', k.vault_secret_id is not null,
        'created_at', k.created_at,
        'created_by_name', coalesce(nullif(btrim(p.display_name), ''), p.email),
        'last_used_at', k.last_used_at,
        'request_count', k.request_count,
        'revoked_at', k.revoked_at)
      order by k.revoked_at is not null, k.created_at desc)
    from api_keys k
    left join profiles p on p.id = k.created_by
  ), '[]'::jsonb);
end $$;

-- A key's calendars and groups, cleaned up (duplicates dropped); null
-- calendars = all of them. Stops if one doesn't exist or the key would
-- read nothing.
drop function if exists public.admin_api_key_calendars(boolean, uuid[]);
create or replace function public.admin_api_key_scope(
  p_include_public boolean, p_calendar_ids uuid[], p_group_ids uuid[],
  out o_calendar_ids uuid[], out o_group_ids uuid[]
)
language plpgsql stable security definer set search_path = public as $$
begin
  o_calendar_ids := case when p_calendar_ids is null then null
                    else array(select distinct x from unnest(p_calendar_ids) x where x is not null) end;
  o_group_ids := array(select distinct x from unnest(coalesce(p_group_ids, '{}')) x where x is not null);
  if exists (select 1 from unnest(coalesce(o_calendar_ids, '{}')) x where not exists (select 1 from event_calendars c where c.id = x)) then
    raise exception 'One of the chosen calendars no longer exists. Refresh the page and try again.';
  end if;
  if exists (select 1 from unnest(o_group_ids) x where not exists (select 1 from groups g where g.id = x)) then
    raise exception 'One of the chosen groups no longer exists. Refresh the page and try again.';
  end if;
  if not coalesce(p_include_public, false) and o_calendar_ids is not null and cardinality(o_calendar_ids) = 0
     and cardinality(o_group_ids) = 0 then
    raise exception 'Choose at least one thing this key can read.';
  end if;
end $$;

-- Makes a key, and keeps it encrypted in Vault so it can be copied again.
drop function if exists public.admin_create_api_key(text, boolean, uuid[]);
create or replace function public.admin_create_api_key(p_name text, p_include_public boolean, p_calendar_ids uuid[], p_group_ids uuid[] default '{}')
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_scope record;
  v_key text;
  v_id uuid := gen_random_uuid();
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  if char_length(btrim(coalesce(p_name, ''))) not between 1 and 80 then
    raise exception 'Give the key a name of up to 80 characters, like the system that will use it.';
  end if;
  select * into v_scope from public.admin_api_key_scope(p_include_public, p_calendar_ids, p_group_ids);
  -- 32 random bytes from two random UUIDs (gen_random_uuid uses the
  -- server's secure random source): 64 hex characters.
  v_key := 'ecal_' || encode(uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid()), 'hex');
  insert into api_keys (id, name, key_prefix, key_hash, include_public, calendar_ids, group_ids, created_by, vault_secret_id)
    values (v_id, btrim(p_name), left(v_key, 13), encode(sha256(convert_to(v_key, 'UTF8')), 'hex'),
            coalesce(p_include_public, false), v_scope.o_calendar_ids, v_scope.o_group_ids, auth.uid(),
            vault.create_secret(v_key, 'ecalendar_api_key_' || v_id, 'eCalendar API key'));
  return jsonb_build_object('id', v_id, 'key', v_key, 'key_prefix', left(v_key, 13));
end $$;

drop function if exists public.admin_update_api_key(uuid, text, boolean, uuid[]);
create or replace function public.admin_update_api_key(p_id uuid, p_name text, p_include_public boolean, p_calendar_ids uuid[], p_group_ids uuid[] default '{}')
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_scope record;
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  if char_length(btrim(coalesce(p_name, ''))) not between 1 and 80 then
    raise exception 'Give the key a name of up to 80 characters, like the system that will use it.';
  end if;
  select * into v_scope from public.admin_api_key_scope(p_include_public, p_calendar_ids, p_group_ids);
  update api_keys set name = btrim(p_name), include_public = coalesce(p_include_public, false),
      calendar_ids = v_scope.o_calendar_ids, group_ids = v_scope.o_group_ids
    where id = p_id;
  if not found then
    raise exception 'That API key no longer exists.';
  end if;
end $$;

-- The key itself, for the superadmin to copy again; null for keys made
-- before keys were kept, and for revoked keys.
create or replace function public.admin_reveal_api_key(p_id uuid)
returns text
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  return (select ds.decrypted_secret from api_keys k
          join vault.decrypted_secrets ds on ds.id = k.vault_secret_id
          where k.id = p_id and k.revoked_at is null);
end $$;

-- Revoking is permanent (to reconnect, make a new key); the row stays so
-- the portal still shows it was used, but the kept copy of the key goes.
create or replace function public.admin_revoke_api_key(p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare
  v_secret uuid;
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  select k.vault_secret_id into v_secret from api_keys k where k.id = p_id;
  update api_keys set revoked_at = coalesce(revoked_at, now()), vault_secret_id = null where id = p_id;
  if not found then
    raise exception 'That API key no longer exists.';
  end if;
  delete from vault.secrets where id = v_secret;
end $$;

create or replace function public.admin_delete_api_key(p_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can manage API keys';
  end if;
  delete from vault.secrets where id = (select k.vault_secret_id from api_keys k where k.id = p_id);
  delete from api_keys where id = p_id;
end $$;

-- Every group, for choosing which ones a key may read (private ones too:
-- only the superadmin sees this list).
create or replace function public.admin_list_groups()
returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can list all groups';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
        'id', g.id, 'name', g.name, 'is_private', g.is_private,
        'members', (select count(*) from group_members m where m.group_id = g.id))
      order by lower(g.name))
    from groups g
  ), '[]'::jsonb);
end $$;

-- Who may call what. The helpers only run inside the functions above.
revoke all on function public.api_iso(timestamptz) from public, anon, authenticated;
revoke all on function public.api_day_iso(date, integer) from public, anon, authenticated;
revoke all on function public.api_color(text) from public, anon, authenticated;
revoke all on function public.api_event_json(jsonb, text) from public, anon, authenticated;
revoke all on function public.api_key_use(text) from public, anon, authenticated;
revoke all on function public.api_key_can_read(public.api_keys, text, uuid, uuid) from public, anon, authenticated;
revoke all on function public.admin_api_key_scope(boolean, uuid[], uuid[]) from public, anon, authenticated;
-- Called by api/events.php without a login: the API key is the check.
revoke all on function public.api_list_events(text, date, date, text, uuid, text, integer, integer) from public;
grant execute on function public.api_list_events(text, date, date, text, uuid, text, integer, integer) to anon, authenticated;
revoke all on function public.api_list_calendars(text) from public;
grant execute on function public.api_list_calendars(text) to anon, authenticated;
-- The portal: superadmin checked inside each one.
revoke all on function public.admin_list_api_keys() from public, anon;
grant execute on function public.admin_list_api_keys() to authenticated;
revoke all on function public.admin_create_api_key(text, boolean, uuid[], uuid[]) from public, anon;
grant execute on function public.admin_create_api_key(text, boolean, uuid[], uuid[]) to authenticated;
revoke all on function public.admin_update_api_key(uuid, text, boolean, uuid[], uuid[]) from public, anon;
grant execute on function public.admin_update_api_key(uuid, text, boolean, uuid[], uuid[]) to authenticated;
revoke all on function public.admin_reveal_api_key(uuid) from public, anon;
grant execute on function public.admin_reveal_api_key(uuid) to authenticated;
revoke all on function public.admin_list_groups() from public, anon;
grant execute on function public.admin_list_groups() to authenticated;
revoke all on function public.admin_revoke_api_key(uuid) from public, anon;
grant execute on function public.admin_revoke_api_key(uuid) to authenticated;
revoke all on function public.admin_delete_api_key(uuid) from public, anon;
grant execute on function public.admin_delete_api_key(uuid) to authenticated;

notify pgrst, 'reload schema';

-- ============================================================
-- Filter tab order, Event titles by default, group colors (November 2026).
-- Safe to re-run.
-- ============================================================

-- Each user's own order for the Calendar/Feed filter tabs (long-press and
-- drag a tab in the app). '[]' = default order.
alter table public.profiles add column if not exists filter_tab_order jsonb not null default '[]'::jsonb;

-- Calendar shows event titles by default instead of dots. Existing users
-- are switched once (they all had 'dots' only because it was the column
-- default); anyone who picks Dots again afterwards keeps it.
alter table public.profiles alter column calendar_cell_style set default 'titles';
do $$
begin
  if exists (select 1 from public.app_settings where key = 'migration_calendar_titles_default') then
    return;
  end if;
  update public.profiles set calendar_cell_style = 'titles' where calendar_cell_style = 'dots';
  insert into public.app_settings (key, value) values ('migration_calendar_titles_default', to_jsonb(now()));
end $$;

-- Group color label (a key of the app's event color palette). null = the
-- app derives a steady color from the group id.
alter table public.groups add column if not exists color_key text;

create or replace function public.set_group_color(p_group_id uuid, p_color_key text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not exists (
    select 1 from group_members where group_id = p_group_id and user_id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Only an admin of this group can change its color';
  end if;
  if p_color_key not in ('tomato', 'tangerine', 'banana', 'basil', 'peacock', 'blueberry', 'grape', 'graphite') then
    raise exception 'Unknown color';
  end if;
  update groups set color_key = p_color_key where id = p_group_id;
end $$;
revoke all on function public.set_group_color(uuid, text) from public, anon;
grant execute on function public.set_group_color(uuid, text) to authenticated;

notify pgrst, 'reload schema';


-- ============================================================================
-- Seasonal themes (November 2026)
-- ============================================================================
-- The app's seasonal looks (Christmas, summer, ...) are built into the app;
-- *which* one shows and on what dates is this one app_settings row, edited
-- by the superadmin in the portal (System -> Seasonal theme). app_settings
-- is superadmin-only, so everyone else (guests included) reads just this
-- row through the function below. No row = the app's built-in dates.
create or replace function public.get_seasonal_theme()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select value from public.app_settings where key = 'seasonal_theme';
$$;

revoke all on function public.get_seasonal_theme() from public;
grant execute on function public.get_seasonal_theme() to anon, authenticated;

notify pgrst, 'reload schema';


-- ============================================================================
-- Which app and version each person uses (November 2026)
-- ============================================================================
-- Safe to re-run. Each time the app opens signed in, it reports its
-- platform (android / windows / web) and version through
-- record_app_session(). The portal's Users page lists it with
-- admin_list_app_usage() and compares it with the newest version on the
-- download page, so the superadmin can see who needs to update and send
-- them a reminder (Edge Function admin-send-update-reminder).
-- Timestamps here are real UTC, not the events' wall-clock convention.
-- Not in backups: the next app launch fills it again.
create table if not exists public.app_sessions (
  user_id uuid not null references public.profiles(id) on delete cascade,
  platform text not null check (platform in ('android', 'windows', 'web', 'ios', 'macos', 'linux')),
  app_version text not null,
  build_number integer,
  last_seen_at timestamptz not null default now(),
  primary key (user_id, platform)
);
alter table public.app_sessions enable row level security;
-- No policies on purpose: only the two functions below touch it.
revoke all on public.app_sessions from anon, authenticated;

create or replace function public.record_app_session(p_platform text, p_version text, p_build integer default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    return;
  end if;
  if p_platform is null or p_platform not in ('android', 'windows', 'web', 'ios', 'macos', 'linux')
     or p_version is null or p_version !~ '^[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}$'
     or (p_build is not null and (p_build < 0 or p_build > 1000000)) then
    raise exception 'Unknown platform or version';
  end if;
  insert into app_sessions (user_id, platform, app_version, build_number, last_seen_at)
  select auth.uid(), p_platform, p_version, p_build, now()
  where exists (select 1 from profiles where id = auth.uid())
  on conflict (user_id, platform) do update
    set app_version = excluded.app_version, build_number = excluded.build_number, last_seen_at = now();
end $$;
revoke all on function public.record_app_session(text, text, integer) from public, anon;
grant execute on function public.record_app_session(text, text, integer) to authenticated;

-- One row per person per platform. People whose app hasn't reported yet
-- (versions from before this block) still show up from their sign-in
-- sessions: the phone and Windows apps sign in as "Dart/...", browsers as
-- "Mozilla/...". Those rows have no version, and platform 'app' means one
-- of the installed apps (Android or Windows can't be told apart there).
create or replace function public.admin_list_app_usage()
returns table(user_id uuid, platform text, app_version text, build_number integer, last_seen_at timestamptz)
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can see which app people use';
  end if;
  return query
    select s.user_id, s.platform, s.app_version, s.build_number, s.last_seen_at from app_sessions s;
  begin
    return query
      select x.uid, x.kind, null::text, null::integer, max(x.seen)
      from (
        select se.user_id as uid,
               case when se.user_agent like 'Dart/%' then 'app'
                    when se.user_agent like 'Mozilla/%' then 'web' end as kind,
               greatest(se.created_at::timestamptz, se.updated_at::timestamptz, se.refreshed_at::timestamptz) as seen
        from auth.sessions se
      ) x
      where x.kind is not null
        and not exists (
          select 1 from app_sessions a
          where a.user_id = x.uid and (a.platform = x.kind or (x.kind = 'app' and a.platform <> 'web'))
        )
      group by x.uid, x.kind;
  exception when undefined_column or undefined_table or insufficient_privilege then
    -- An auth schema without these columns: show only what the app reported.
    null;
  end;
end $$;
revoke all on function public.admin_list_app_usage() from public, anon;
grant execute on function public.admin_list_app_usage() to authenticated;

notify pgrst, 'reload schema';


-- ============================================================================
-- Notification sounds (December 2026). Safe to re-run.
-- ============================================================================
-- Each kind of push has its own sound: a newly posted event ('new_event'),
-- event reminders/updates/cancellations ('event'), and event chat messages
-- ('chat'). The superadmin picks them in the portal (System -> Notification
-- sounds), from the sounds built into the app or from an upload. The choice
-- is one app_settings row:
--   { "new_event": "in_app_notify", "event": "snd_event_double_chime",
--     "chat": "snd_chat_bubble" }
-- A value is a built-in sound's name (lib/notification_sounds.dart) or
-- "custom:<file>.wav", a file in the public notification-sounds bucket. The
-- portal trims and levels every upload into a short WAV before saving it.
-- No row = the defaults above. Everyone (the app, guests included, and the
-- push functions) reads it through get_notification_sounds.
create or replace function public.get_notification_sounds()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select value from public.app_settings where key = 'notification_sounds';
$$;

revoke all on function public.get_notification_sounds() from public;
grant execute on function public.get_notification_sounds() to anon, authenticated, service_role;

-- Uploaded sounds. Public, so the app can download one without signing in
-- and Android can play it; only the superadmin can add or remove files.
-- 512 KB is far more than a 2-second mono WAV needs.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('notification-sounds', 'notification-sounds', true, 524288, array['audio/wav', 'audio/x-wav', 'audio/wave'])
  on conflict (id) do update
    set public = true,
        file_size_limit = excluded.file_size_limit,
        allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "superadmin uploads notification sounds" on storage.objects;
create policy "superadmin uploads notification sounds" on storage.objects for insert
  with check (
    bucket_id = 'notification-sounds'
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin')
  );
drop policy if exists "superadmin deletes notification sounds" on storage.objects;
create policy "superadmin deletes notification sounds" on storage.objects for delete
  using (
    bucket_id = 'notification-sounds'
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin')
  );
-- The portal lists the bucket to offer earlier uploads again.
drop policy if exists "superadmin lists notification sounds" on storage.objects;
create policy "superadmin lists notification sounds" on storage.objects for select
  using (
    bucket_id = 'notification-sounds'
    and exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'superadmin')
  );

-- ---------------------------------------------------------------------------
-- Web push (the web app, and the app added to an iPhone's Home Screen).
-- A browser can't join FCM topics by itself the way the Android app does,
-- so the web-push-register function joins them for it (public-events,
-- user-<uid>, group-<id> per membership) and keeps here which topics each
-- browser token is in, to drop the ones it no longer belongs to (a group
-- left, another account signed in on the same browser). Only that function
-- (service role) reads or writes it: no policies, so nobody else can.
create table if not exists public.web_push_tokens (
  token text primary key,
  user_id uuid not null references auth.users on delete cascade,
  topics text[] not null default '{}',
  user_agent text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.web_push_tokens enable row level security;
create index if not exists web_push_tokens_user_id_idx on public.web_push_tokens (user_id);
revoke all on public.web_push_tokens from anon, authenticated;

notify pgrst, 'reload schema';


-- ============================================================================
-- Analytics page (December 2026). Safe to re-run.
-- ============================================================================
-- Counts for the portal's Analytics page that it can't work out from the
-- lists it already loads: chat messages, attached files, new personal
-- events (only how many: never which, or whose), reminders sent and group
-- joins, per Philippine date. Also the most discussed events, the groups
-- that gained the most members, and the largest groups. (No event joins:
-- event_participants was dropped with the old join-an-event feature.)
-- p_from .. p_to (p_to not included) is the period shown; the daily counts
-- start earlier, at p_lo, so the page can compare with the period before.
create or replace function public.admin_analytics(p_lo date, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  -- Real timestamps (created_at, joined_at, sent_at) are compared in
  -- Philippine time...
  v_lo timestamptz := p_lo::timestamp at time zone 'Asia/Manila';
  v_from timestamptz := p_from::timestamp at time zone 'Asia/Manila';
  v_to timestamptz := p_to::timestamp at time zone 'Asia/Manila';
  -- ...while event times are Philippine wall-clock labeled UTC.
  v_ev_from timestamptz := p_from::timestamp at time zone 'UTC';
  v_ev_to timestamptz := p_to::timestamp at time zone 'UTC';
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can view analytics';
  end if;
  if p_lo is null or p_from is null or p_to is null
     or p_lo > p_from or p_from >= p_to or p_to - p_lo > 800 then
    raise exception 'Choose a period of up to two years';
  end if;
  return jsonb_build_object(
    'daily', (
      select coalesce(jsonb_agg(jsonb_build_object('d', x.day, 'k', x.k, 'n', x.n) order by x.day, x.k), '[]'::jsonb)
      from (
        select s.day, s.k, count(*)::int as n
        from (
          select (c.created_at at time zone 'Asia/Manila')::date as day, 'chat' as k
            from event_comments c where c.created_at >= v_lo and c.created_at < v_to
          union all
          select (a.created_at at time zone 'Asia/Manila')::date, 'files'
            from event_attachments a where a.created_at >= v_lo and a.created_at < v_to
          union all
          select (e.created_at at time zone 'Asia/Manila')::date, 'personal'
            from barangay_events e where e.event_type = 'personal' and e.created_at >= v_lo and e.created_at < v_to
          union all
          select (r.sent_at at time zone 'Asia/Manila')::date, 'reminders'
            from event_reminders_sent r where r.sent_at >= v_lo and r.sent_at < v_to
          union all
          select (m.joined_at at time zone 'Asia/Manila')::date, 'group_joins'
            from group_members m where m.joined_at >= v_lo and m.joined_at < v_to
        ) s
        group by s.day, s.k
      ) x
    ),
    'top_discussed', (
      select coalesce(jsonb_agg(to_jsonb(t) order by t.n desc, t.start_time desc), '[]'::jsonb)
      from (
        select e.id, e.title, e.start_time, e.event_type, count(*)::int as n,
               count(distinct c.user_id)::int as people
        from event_comments c join barangay_events e on e.id = c.event_id
        where c.created_at >= v_from and c.created_at < v_to and e.event_type <> 'personal'
          and c.deleted_at is null
        group by e.id, e.title, e.start_time, e.event_type
        order by n desc, e.start_time desc
        limit 20
      ) t
    ),
    'top_group_joins', (
      select coalesce(jsonb_agg(to_jsonb(t) order by t.n desc, t.name), '[]'::jsonb)
      from (
        select g.id, g.name, count(*)::int as n
        from group_members m join groups g on g.id = m.group_id
        where m.joined_at >= v_from and m.joined_at < v_to
        group by g.id, g.name
        order by n desc, g.name
        limit 20
      ) t
    ),
    'top_groups', (
      select coalesce(jsonb_agg(to_jsonb(t) order by t.members desc, t.name), '[]'::jsonb)
      from (
        select g.id, g.name,
               (select count(*) from group_members m where m.group_id = g.id)::int as members,
               (select count(*) from barangay_events e
                 where e.group_id = g.id and e.start_time >= v_ev_from and e.start_time < v_ev_to)::int as events
        from groups g
        order by members desc, g.name
        limit 20
      ) t
    ),
    'totals', jsonb_build_object(
      'groups', (select count(*) from groups),
      'people_in_groups', (select count(distinct m.user_id) from group_members m),
      'files', (select count(*) from event_attachments),
      'file_bytes', (select coalesce(sum(a.size_bytes), 0) from event_attachments a),
      'chat', (select count(*) from event_comments),
      'personal_events', (select count(*) from barangay_events where event_type = 'personal')
    )
  );
end $$;
revoke all on function public.admin_analytics(date, date, date) from public, anon;
grant execute on function public.admin_analytics(date, date, date) to authenticated;

-- One event's whole chat, oldest first, for the Analytics page's "Most
-- discussed events". Superadmin only, and never a personal event's chat.
-- Removed messages come back with an empty body, as the app shows them.
create or replace function public.admin_event_chat(p_event_id text)
returns table(
  id uuid, user_id uuid, body text, author_name text, author_avatar_url text,
  author_role text, created_at timestamptz, edited_at timestamptz, deleted_at timestamptz
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not exists (select 1 from profiles p where p.id = auth.uid() and p.role = 'superadmin') then
    raise exception 'Only a superadmin can read chats from the portal';
  end if;
  if not exists (select 1 from barangay_events e where e.id = p_event_id and e.event_type <> 'personal') then
    raise exception 'Event not found';
  end if;
  return query
    select c.id, c.user_id, c.body, c.author_name, c.author_avatar_url, c.author_role,
           c.created_at, c.edited_at, c.deleted_at
    from event_comments c
    where c.event_id = p_event_id
    order by c.created_at, c.id
    limit 2000;
end $$;
revoke all on function public.admin_event_chat(text) from public, anon;
grant execute on function public.admin_event_chat(text) to authenticated;

notify pgrst, 'reload schema';
