// Tests for the "Which app and version each person uses" block at the end of
// supabase/barangay_events.sql. Runs the block (twice) in PGlite on top of a
// minimal stand-in for the project's schema. Setup and run: same as
// calendar_api.test.mjs, e.g.
//   node supabase/tests/app_usage.test.mjs <folder>/node_modules/@electric-sql/pglite/dist/index.js supabase/barangay_events.sql
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

const [pglitePath, sqlPath] = process.argv.slice(2);
const { PGlite } = await import(pathToFileURL(pglitePath).href);

const sql = readFileSync(sqlPath, 'utf8');
const start = sql.indexOf('-- Which app and version each person uses');
if (start < 0) throw new Error('App usage block not found');
const blockStart = sql.lastIndexOf('-- ====', start);
// The block runs to the next block's "-- ====" line, or the end of the file.
const next = sql.indexOf('\n-- ====', sql.indexOf('\n-- ====', start) + 1);
const block = sql.slice(blockStart, next < 0 ? undefined : next);

let failures = 0, passes = 0;
function check(name, cond, detail) {
  if (cond) { passes++; console.log('PASS ' + name); }
  else { failures++; console.log('FAIL ' + name + (detail !== undefined ? '  -> ' + JSON.stringify(detail) : '')); }
}

const SUPER = '00000000-0000-4000-8000-000000000001';
const OLD_APP = '00000000-0000-4000-8000-000000000002';
const CITIZEN = '00000000-0000-4000-8000-000000000003';
const NO_PROFILE = '00000000-0000-4000-8000-000000000009';

async function setup(withSessions) {
  const db = new PGlite();
  await db.exec(`
    create role anon nologin;
    create role authenticated nologin;
    create schema auth;
    create function auth.uid() returns uuid language sql stable as $$
      select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    grant usage on schema auth to anon, authenticated;
    grant execute on function auth.uid() to anon, authenticated;
    alter default privileges in schema public grant all on tables to anon, authenticated;
    alter default privileges in schema public grant all on functions to anon, authenticated;
    create table public.profiles (id uuid primary key, email text, role text not null default 'citizen');
    insert into public.profiles values
      ('${SUPER}', 's@x', 'superadmin'), ('${OLD_APP}', 'o@x', 'citizen'), ('${CITIZEN}', 'c@x', 'citizen');
  `);
  if (withSessions) {
    // Like Supabase's auth.sessions: refreshed_at has no time zone.
    await db.exec(`
      create table auth.sessions (
        id uuid primary key default gen_random_uuid(), user_id uuid,
        created_at timestamptz, updated_at timestamptz, refreshed_at timestamp, user_agent text
      );
      insert into auth.sessions (user_id, created_at, updated_at, refreshed_at, user_agent) values
        ('${OLD_APP}', '2026-11-01 00:00+00', '2026-11-02 00:00+00', '2026-11-20 08:00', 'Dart/3.9 (dart:io)'),
        ('${OLD_APP}', '2026-11-01 00:00+00', '2026-11-03 00:00+00', null, 'Dart/3.9 (dart:io)'),
        ('${CITIZEN}', '2026-11-01 00:00+00', '2026-11-01 00:00+00', null, 'Dart/3.9 (dart:io)'),
        ('${CITIZEN}', '2026-11-05 00:00+00', '2026-11-05 00:00+00', null, 'Mozilla/5.0 (Windows NT 10.0)'),
        ('${SUPER}', '2026-11-05 00:00+00', '2026-11-05 00:00+00', null, 'curl/8.0');
    `);
  }
  await db.exec(block);
  await db.exec(block); // Safe to re-run.
  return db;
}
async function as(db, uid) {
  await db.query("select set_config('request.jwt.claim.sub', $1, false)", [uid || '']);
  await db.exec('set role authenticated');
}
async function err(db, text, params) {
  try { await db.query(text, params || []); return null; } catch (e) { return e.message; }
}
async function usage(db) {
  await as(db, SUPER);
  const r = await db.query('select * from public.admin_list_app_usage() order by user_id, platform');
  await db.exec('reset role');
  return r.rows;
}

// ---- With auth.sessions ----
let db = await setup(true);

await as(db, CITIZEN);
await db.query("select public.record_app_session('android', '1.21.0', 33)");
await db.query("select public.record_app_session('android', '1.21.1', 34)"); // upsert, not a second row
check('bad platform is refused', /Unknown platform/.test(await err(db, "select public.record_app_session('symbian', '1.0.0', 1)") || ''));
check('bad version is refused', /Unknown platform/.test(await err(db, "select public.record_app_session('web', '1.0', 1)") || ''));
check('bad build is refused', /Unknown platform/.test(await err(db, "select public.record_app_session('web', '1.0.0', -1)") || ''));
check('people cannot read the table directly', /permission denied/.test(await err(db, 'select * from public.app_sessions') || ''));
check('only a superadmin can list', /Only a superadmin/.test(await err(db, 'select * from public.admin_list_app_usage()') || ''));
await db.exec('reset role');

await as(db, NO_PROFILE);
await db.query("select public.record_app_session('web', '1.21.0', 33)");
await as(db, '');
await db.query("select public.record_app_session('web', '1.21.0', 33)");
await db.exec('reset role');
check('no row for a signed-out caller or one without a profile',
  (await db.query('select count(*)::int as n from public.app_sessions where platform = $1', ['web'])).rows[0].n === 0);

let rows = await usage(db);
const citizenRows = rows.filter((r) => r.user_id === CITIZEN);
check('reported version is listed once, updated', citizenRows.filter((r) => r.platform === 'android').length === 1 &&
  citizenRows.find((r) => r.platform === 'android').app_version === '1.21.1' &&
  citizenRows.find((r) => r.platform === 'android').build_number === 34, citizenRows);
check("a reporting app hides that person's old Dart session", !citizenRows.some((r) => r.platform === 'app'), citizenRows);
check('browser session still shows as web with no version', citizenRows.some((r) => r.platform === 'web' && r.app_version === null), citizenRows);
const old = rows.filter((r) => r.user_id === OLD_APP);
check('older app shows from its sign-in, once, with the latest activity', old.length === 1 && old[0].platform === 'app' &&
  old[0].app_version === null && new Date(old[0].last_seen_at).toISOString() === '2026-11-20T08:00:00.000Z', old);
check('unknown user agents are ignored', !rows.some((r) => r.user_id === SUPER), rows);

// Reporting web hides the web session row too.
await as(db, CITIZEN);
await db.query("select public.record_app_session('web', '1.21.1', 34)");
await db.exec('reset role');
rows = await usage(db);
check('reported web replaces the browser session row',
  rows.filter((r) => r.user_id === CITIZEN && r.platform === 'web').length === 1 &&
  rows.find((r) => r.user_id === CITIZEN && r.platform === 'web').app_version === '1.21.1', rows);

await db.exec(`delete from public.profiles where id = '${CITIZEN}'`);
check('rows go with the account', (await db.query('select count(*)::int as n from public.app_sessions')).rows[0].n === 0);

// ---- Without auth.sessions (older auth schema) ----
db = await setup(false);
await as(db, CITIZEN);
await db.query("select public.record_app_session('windows', '1.21.0', 33)");
await db.exec('reset role');
rows = await usage(db);
check('works without auth.sessions', rows.length === 1 && rows[0].platform === 'windows', rows);

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures ? 1 : 0);
