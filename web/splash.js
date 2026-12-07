/*
  The splash of calendar.bongabong.gov.ph: the app icon rises in, rings
  ripple out, a glint crosses its glass and its sun glows; then the name,
  tagline and municipality appear (styles in web/splash.css). It's the web
  twin of the app's splash, lib/splash_screen.dart; keep the two in step.

  It takes the person's own look from the settings the web app keeps in
  this site's localStorage (Flutter's shared_preferences: "flutter." + the
  key, JSON-encoded): Light/Dark/System (the app's default is Dark), Liquid
  Glass or Solid, and English or Filipino for the tagline. On the landing
  page it follows that page's theme and season instead (window.EBC), so it
  fades into the page in the same colours.

  Load it as the first thing in <body>, after splash.css in <head>, so it's
  on screen with the page's first paint:

    <script src="/splash.js" data-mode="app"></script>

  data-mode="app" (web/app/index.html): stays until the Flutter app has
  drawn its first frame, with a loading bar if that takes longer than the
  intro. data-mode="landing" (web/index.html): plays once per browser tab,
  and not at all for people who asked for reduced motion; the page adds
  "ebs-on" to <html> while it's up (to hold its own entrance animations).

  A click or a key skips to the end. window.EBSplash.hide() removes it at
  once (for an error message that must be seen).
*/
(function () {
  var script = document.currentScript;
  var mode = (script && script.getAttribute('data-mode')) || 'app';
  var calm = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var noop = { ready: function () {}, hide: function () {} };

  if (mode === 'landing') {
    var seen = false;
    try { seen = sessionStorage.getItem('ebs-seen') === '1'; sessionStorage.setItem('ebs-seen', '1'); } catch (e) {}
    if (seen || calm) { window.EBSplash = noop; return; }
  }

  var root = document.documentElement;
  function pref(key) {
    try { var raw = localStorage.getItem('flutter.' + key); return raw == null ? null : JSON.parse(raw); } catch (e) { return null; }
  }
  var dark;
  var pageTheme = root.getAttribute('data-theme'); // set by the landing page
  if (pageTheme) {
    dark = pageTheme === 'dark';
  } else {
    var themeMode = pref('app_theme_mode');
    dark = themeMode === 'light' ? false
      : themeMode === 'system' ? !!(window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches)
      : true;
  }
  var solid = pref('app_ui_style') === 'solid';
  var tagline = pref('app_language') === 'fil'
    ? 'Mga kaganapan sa komunidad, makikita agad.'
    : 'Community events, at a glance.';

  var el = document.createElement('div');
  el.className = 'ebs' + (dark ? ' ebs-dark' : '') + (solid ? ' ebs-solid' : '') + (calm ? ' ebs-done' : '');
  el.setAttribute('aria-hidden', 'true');
  el.innerHTML =
    '<div class="ebs-orb a"></div><div class="ebs-orb b"></div><div class="ebs-orb c"></div>' +
    '<div class="ebs-stage">' +
      '<div class="ebs-icon">' +
        '<div class="ebs-ring"></div><div class="ebs-ring"></div>' +
        '<div class="ebs-tile"><img src="/landing/app-icon.webp" alt="" width="124" height="124"><div class="ebs-sun"></div></div>' +
      '</div>' +
      '<p class="ebs-name">eBongabong Calendar</p>' +
      '<p class="ebs-tag"></p>' +
      '<div class="ebs-bar"></div>' +
    '</div>' +
    '<div class="ebs-foot"><img src="/landing/seal.webp" alt="" width="26" height="26">' +
      '<span>Municipality of Bongabong, Oriental Mindoro</span></div>';
  el.querySelector('.ebs-tag').textContent = tagline;

  // A season's three glow colours, as in the app (only the landing page
  // works out the season before the app has loaded).
  var season = window.EBC && window.EBC.season && window.EBC.season();
  if (season && season.orbs) {
    el.style.setProperty('--orb-a', season.orbs[0] + (dark ? '47' : '33'));
    el.style.setProperty('--orb-b', season.orbs[1] + (dark ? '38' : '2E'));
    el.style.setProperty('--orb-c', season.orbs[2] + '24');
  }

  document.body.appendChild(el);
  root.classList.add('ebs-on');

  var started = false, introDone = false, ready = mode === 'landing', gone = false;
  function leave() {
    if (gone) return;
    gone = true;
    el.classList.add('ebs-out');
    root.classList.remove('ebs-on');
    setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 400);
    document.removeEventListener('keydown', skip);
  }
  function maybeLeave() {
    if (gone || !introDone) return;
    if (ready) leave(); else el.classList.add('ebs-wait');
  }
  function skip() {
    if (!started) return;
    el.classList.add('ebs-done');
    introDone = true;
    maybeLeave();
  }
  // The clock starts once the icon has loaded (at most 0.7 s), so it never
  // pops in halfway through.
  function go() {
    if (started) return;
    started = true;
    el.classList.add('ebs-go');
    setTimeout(function () { introDone = true; maybeLeave(); }, calm ? 600 : 1700);
  }
  var icon = el.querySelector('.ebs-tile img');
  if (icon.complete) go(); else { icon.addEventListener('load', go); icon.addEventListener('error', go); }
  setTimeout(go, 700);
  el.addEventListener('click', skip);
  document.addEventListener('keydown', skip);

  window.EBSplash = {
    ready: function () { ready = true; maybeLeave(); },
    hide: function () { gone = true; root.classList.remove('ebs-on'); if (el.parentNode) el.parentNode.removeChild(el); }
  };
  // Flutter dispatches this once the app has drawn.
  if (mode === 'app') window.addEventListener('flutter-first-frame', window.EBSplash.ready);
})();
