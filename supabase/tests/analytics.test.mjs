// Tests for the "Analytics page" block at the end of
// supabase/barangay_events.sql. Runs the block (twice) in PGlite on top of a
// minimal stand-in for the project's schema. Setup and run: same as
// calendar_api.test.mjs, e.g.
//   node supabase/tests/analytics.test.mjs <folder>/node_modules/@electric-sql/pglite/dist/index.js supabase/barangay_events.sql
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const [pglitePath, sqlPath] = process.argv.slice(2);
const { PGlite } = await import(pathToFileURL(pglitePath).href);

const sql = readFileSync(sqlPath, 'utf8');
const start = sql.indexOf('-- Analytics page (December 2026)');
if (start < 0) throw new Error('Analytics block not found');
const blockStart = sql.lastIndexOf('-- ====', start);
const next = sql.indexOf('\n-- ====', sql.indexOf('\n-- ====', start) + 1);
const block = sql.slice(blockStart, next < 0 ? undefined : next);

let failures = 0, passes = 0;
function check(name, cond, detail) {
  if (cond) { passes++; console.log('PASS ' + name); }
  else { failures++; console.log('FAIL ' + name + (detail !== undefined ? '  -> ' + JSON.stringify(detail) : '')); }
}

const SUPER = '00000000-0000-4000-8000-000000000001';
const CITIZEN = '00000000-0000-4000-8000-000000000002';
const OTHER = '00000000-0000-4000-8000-000000000003';
const GROUP = '00000000-0000-4000-8000-0000000000a1';

const db = new PGlite();
await db.exec(`
  create role anon nologin;
  create role authenticated nologin;
  create schema auth;
  create table auth.users (id uuid primary key);
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  grant usage on schema auth to anon, authenticated;
  grant execute on function auth.uid() to anon, authenticated;
  alter default privileges in schema public grant all on functions to anon, authenticated;
  create table public.profiles (id uuid primary key, role text not null default 'citizen');
  create table public.barangay_events (
    id text primary key, title text not null, start_time timestamptz not null,
    event_type text not null default 'public', group_id uuid, created_at timestamptz not null default now()
  );
  create table public.event_comments (
    id uuid primary key default gen_random_uuid(), event_id text, user_id uuid, body text not null default 'hi',
    author_name text, author_avatar_url text, author_role text not null default 'citizen',
    created_at timestamptz not null, edited_at timestamptz, deleted_at timestamptz
  );
  -- No event_participants: production dropped it with the old join-an-event
  -- feature, so the block must not need it.
  create table public.event_attachments (id serial primary key, event_id text, size_bytes bigint, created_at timestamptz not null);
  create table public.event_reminders_sent (event_id text, user_id uuid, reminder_window text, sent_at timestamptz not null);
  create table public.groups (id uuid primary key, name text not null);
  create table public.group_members (group_id uuid, user_id uuid, joined_at timestamptz not null);

  insert into public.profiles values ('${SUPER}', 'superadmin'), ('${CITIZEN}', 'citizen'), ('${OTHER}', 'citizen');
  insert into public.groups values ('${GROUP}', 'Health Office');
  -- Event times are Philippine wall-clock labeled UTC.
  insert into public.barangay_events (id, title, start_time, event_type, group_id, created_at) values
    ('fiesta', 'Fiesta', '2026-11-20 09:00+00', 'public', null, '2026-11-01 00:00+00'),
    ('meeting', 'Health meeting', '2026-11-25 09:00+00', 'shared', '${GROUP}', '2026-11-01 00:00+00'),
    ('old', 'Old event', '2026-09-01 09:00+00', 'shared', '${GROUP}', '2026-08-01 00:00+00'),
    ('secret', 'My dentist', '2026-11-21 09:00+00', 'personal', null, '2026-11-10 02:00+00');
  insert into public.event_comments (event_id, user_id, created_at) values
    ('fiesta', '${CITIZEN}', '2026-11-10 03:00+00'),
    ('fiesta', '${OTHER}', '2026-11-10 04:00+00'),
    ('meeting', '${CITIZEN}', '2026-11-11 03:00+00'),
    ('secret', '${CITIZEN}', '2026-11-11 03:00+00'),
    -- 17:00 UTC on Nov 14 is already Nov 15 in Manila.
    ('fiesta', '${CITIZEN}', '2026-11-14 17:00+00'),
    -- Before the period: only in the daily counts, not the top list.
    ('meeting', '${OTHER}', '2026-10-15 03:00+00'),
    ('meeting', '${OTHER}', '2026-10-16 03:00+00'),
    ('meeting', '${OTHER}', '2026-10-17 03:00+00');
  -- A removed message: counted per day, but not in "most discussed".
  insert into public.event_comments (event_id, user_id, body, created_at, deleted_at) values
    ('fiesta', '${OTHER}', '', '2026-11-12 03:00+00', '2026-11-12 04:00+00');
  insert into public.event_attachments (event_id, size_bytes, created_at) values ('fiesta', 1000, '2026-11-02 03:00+00');
  insert into public.event_reminders_sent values ('fiesta', '${CITIZEN}', '1d', '2026-11-19 01:00+00');
  insert into public.group_members values ('${GROUP}', '${CITIZEN}', '2026-11-05 03:00+00'), ('${GROUP}', '${OTHER}', '2026-10-05 03:00+00');
`);
await db.exec(block);
await db.exec(block); // Safe to re-run.

async function as(uid) {
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [uid || '']);
  await db.exec('set role authenticated');
}
async function err(text, params) {
  try { await db.query(text, params || []); return null; } catch (e) { return e.message; }
}

await as(CITIZEN);
check('only a superadmin can see analytics',
  /Only a superadmin/.test(await err("select public.admin_analytics('2026-10-01', '2026-11-01', '2026-12-01')") || ''));
await db.exec('reset role');
await as('');
check('anon cannot call it', /permission denied|Only a superadmin/.test(await err("select public.admin_analytics('2026-10-01', '2026-11-01', '2026-12-01')") || ''));
await db.exec('reset role');

await as(SUPER);
check('a backwards period is refused', /two years/.test(await err("select public.admin_analytics('2026-10-01', '2026-12-01', '2026-11-01')") || ''));
check('more than two years is refused', /two years/.test(await err("select public.admin_analytics('2023-01-01', '2026-11-01', '2026-12-01')") || ''));

const r = (await db.query("select public.admin_analytics('2026-10-01', '2026-11-01', '2026-12-01') as a")).rows[0].a;
await db.exec('reset role');

const daily = (k, d) => (r.daily.find((x) => x.k === k && x.d === d) || {}).n || 0;
const sum = (k, from, to) => r.daily.filter((x) => x.k === k && x.d >= from && x.d < to).reduce((a, x) => a + x.n, 0);
check('chat counted per Manila day', daily('chat', '2026-11-10') === 2 && daily('chat', '2026-11-15') === 1 && daily('chat', '2026-11-14') === 0, r.daily);
check('daily counts include the earlier comparison period', sum('chat', '2026-10-01', '2026-11-01') === 3, r.daily);
check('files, reminders, group joins counted', sum('files', '2026-11-01', '2026-12-01') === 1 && sum('reminders', '2026-11-01', '2026-12-01') === 1 &&
  sum('group_joins', '2026-11-01', '2026-12-01') === 1 && sum('group_joins', '2026-10-01', '2026-11-01') === 1, r.daily);
check('personal events only as a count', sum('personal', '2026-11-01', '2026-12-01') === 1 &&
  !JSON.stringify(r).includes('dentist'), r);
check('most discussed: this period only, no personal events',
  r.top_discussed.length === 2 && r.top_discussed[0].id === 'fiesta' && r.top_discussed[0].n === 3 &&
  r.top_discussed[1].id === 'meeting' && r.top_discussed[1].n === 1, r.top_discussed);
check('most discussed: how many people, without removed messages', r.top_discussed[0].people === 2, r.top_discussed);
check('groups gaining members: this period only', r.top_group_joins.length === 1 &&
  r.top_group_joins[0].name === 'Health Office' && r.top_group_joins[0].n === 1, r.top_group_joins);
check('no event joins', !('top_joined' in r) && !r.daily.some((x) => x.k === 'joins'), r);
check('largest groups with events in the period', r.top_groups.length === 1 && r.top_groups[0].members === 2 &&
  r.top_groups[0].events === 1 && r.top_groups[0].name === 'Health Office', r.top_groups);
check('totals', r.totals.groups === 1 && r.totals.people_in_groups === 2 && r.totals.files === 1 &&
  Number(r.totals.file_bytes) === 1000 && r.totals.chat === 9 && r.totals.personal_events === 1, r.totals);

// ---- admin_event_chat ----
await as(CITIZEN);
check('only a superadmin can read a chat', /Only a superadmin/.test(await err("select * from public.admin_event_chat('fiesta')") || ''));
await db.exec('reset role');
await as(SUPER);
check("a personal event's chat is refused", /not found/.test(await err("select * from public.admin_event_chat('secret')") || ''));
const chat = (await db.query("select * from public.admin_event_chat('fiesta')")).rows;
await db.exec('reset role');
check('the whole chat, oldest first, removed messages kept empty', chat.length === 4 &&
  chat.every((m, i) => i === 0 || m.created_at >= chat[i - 1].created_at) &&
  chat.filter((m) => m.deleted_at).length === 1 && chat.find((m) => m.deleted_at).body === '', chat);

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures ? 1 : 0);
