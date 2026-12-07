// Tests for supabase/functions/_shared/notification_sounds.ts, and that its
// sound list and defaults match the app (lib/notification_sounds.dart) and
// the portal (docs/lgu-admin/index.html), since all three must agree on
// channel ids and names. Needs Node 23.6+ (runs the .ts file directly):
//   node supabase/tests/notification_sounds.test.mjs
import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, join } from 'node:path';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const sounds = await import(new URL('../functions/_shared/notification_sounds.ts', import.meta.url).href);

let failures = 0, passes = 0;
function check(name, cond, detail) {
  if (cond) { passes++; console.log('PASS ' + name); }
  else { failures++; console.log('FAIL ' + name + (detail !== undefined ? '  -> ' + JSON.stringify(detail) : '')); }
}
const eq = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// --- setting -> channel/sound
check('no setting uses the defaults', eq(sounds.androidSound(null, 'new_event'), { channelId: 'ns_new_event_in_app_notify', sound: 'in_app_notify' }));
check('default reminder sound is the double chime', eq(sounds.androidSound(undefined, 'event'), { channelId: 'ns_event_snd_event_double_chime', sound: 'snd_event_double_chime' }));
check('default chat sound is the bubble pop', eq(sounds.androidSound({}, 'chat'), { channelId: 'ns_chat_snd_chat_bubble', sound: 'snd_chat_bubble' }));
check('a chosen built-in sound is used', eq(sounds.androidSound({ chat: 'snd_chat_wood_tap' }, 'chat'), { channelId: 'ns_chat_snd_chat_wood_tap', sound: 'snd_chat_wood_tap' }));
check('an upload gets its own channel, and the app sound for old Androids',
  eq(sounds.androidSound({ event: 'custom:event-lx2k3m-a9f3.wav' }, 'event'), { channelId: 'ns_event_c_eventlx2k3ma9f3', sound: 'in_app_notify' }));
check('an unknown sound falls back to the default', sounds.soundFor({ chat: 'snd_does_not_exist' }, 'chat') === 'snd_chat_bubble');
check('a path-like custom value is refused', sounds.soundFor({ chat: 'custom:../../secret.wav' }, 'chat') === 'snd_chat_bubble');
check('a non-string value is refused', sounds.soundFor({ chat: 42 }, 'chat') === 'snd_chat_bubble');

// --- the three lists agree
const dart = readFileSync(join(root, 'lib/notification_sounds.dart'), 'utf8');
const portal = readFileSync(join(root, 'docs/lgu-admin/index.html'), 'utf8');
const dartList = [...dart.slice(dart.indexOf('builtinNotificationSounds = ['), dart.indexOf('];', dart.indexOf('builtinNotificationSounds = ['))).matchAll(/'([a-z0-9_]+)'/g)].map((m) => m[1]);
const portalBlock = portal.slice(portal.indexOf('var SOUND_LIBRARY = ['), portal.indexOf('];', portal.indexOf('var SOUND_LIBRARY = [')));
const portalList = [...portalBlock.matchAll(/\['([a-z0-9_]+)',/g)].map((m) => m[1]);
check('app and server list the same built-in sounds', eq(dartList, [...sounds.BUILTIN_SOUNDS]), { dartList });
check('portal lists the same built-in sounds', eq(portalList, [...sounds.BUILTIN_SOUNDS]), { portalList });
for (const [kind, sound] of Object.entries(sounds.DEFAULT_SOUNDS)) {
  check(`portal default for ${kind} matches`, portal.includes(`${kind}: '${sound}'`));
}
check('app defaults match', /newEvent: 'in_app_notify'/.test(dart) && /event: 'snd_event_double_chime'/.test(dart) && /chat: 'snd_chat_bubble'/.test(dart));

// --- every built-in sound ships in both places, identical
for (const id of sounds.BUILTIN_SOUNDS) {
  const ext = id === 'in_app_notify' ? 'mp3' : 'wav';
  const raw = join(root, 'android/app/src/main/res/raw', `${id}.${ext}`);
  const asset = join(root, 'assets/sounds', `${id}.${ext}`);
  const both = existsSync(raw) && existsSync(asset);
  check(`${id} is in res/raw and assets/sounds, same file`, both && readFileSync(raw).equals(readFileSync(asset)));
}

console.log(`\n${passes} passed, ${failures} failed`);
process.exit(failures ? 1 : 0);
