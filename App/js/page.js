// Injected into music.youtube.com once the document has loaded. Adds:
// - an AirPlay button and a Player Mode button in the top bar, left of the avatar;
// - bigger Previous / Play / Next buttons in the player bar;
// - Player Mode: artwork, title, artist and large controls, for background listening;
// - a right-click menu (the app draws it) with copy / open / search actions;
// - now-playing reports, so the app can title its window and hand umark a link.
// YouTube enforces Trusted Types, so everything is built with DOM calls, never innerHTML.
(() => {
  if (window.ytmAir) return;
  const post = (m) => { try { webkit.messageHandlers.ytmAir.postMessage(m); } catch (e) {} };
  const $ = (s, r = document) => r.querySelector(s);
  const media = () => $('video, audio');
  const player = () => $('#movie_player');

  const ICONS = {
    airplay: 'M6 22h12l-6-6-6 6zM21 3H3c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h4v-2H3V5h18v12h-4v2h4c1.1 0 2-.9 2-2V5c0-1.1-.9-2-2-2z',
    play: 'M8 5.14v13.72a1 1 0 0 0 1.52.85l10.8-6.86a1 1 0 0 0 0-1.7L9.52 4.29A1 1 0 0 0 8 5.14z',
    pause: 'M7 4h3a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1H7a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1zm7 0h3a1 1 0 0 1 1 1v14a1 1 0 0 1-1 1h-3a1 1 0 0 1-1-1V5a1 1 0 0 1 1-1z',
    next: 'M5 6.07v11.86a1 1 0 0 0 1.55.83l8.4-5.93a1 1 0 0 0 0-1.66l-8.4-5.93A1 1 0 0 0 5 6.07zM17 5h2v14h-2z',
    prev: 'M19 6.07v11.86a1 1 0 0 1-1.55.83l-8.4-5.93a1 1 0 0 1 0-1.66l8.4-5.93A1 1 0 0 1 19 6.07zM5 5h2v14H5z',
    player: 'M4 4h16a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2zm0 2v12h16V6H4zm4 3.5v5l5-2.5-5-2.5z',
    close: 'M19 6.41 17.59 5 12 10.59 6.41 5 5 6.41 10.59 12 5 17.59 6.41 19 12 13.41 17.59 19 19 17.59 13.41 12z',
  };
  const NS = 'http://www.w3.org/2000/svg';
  function icon(name, size) {
    const s = document.createElementNS(NS, 'svg');
    s.setAttribute('viewBox', '0 0 24 24');
    s.setAttribute('width', size); s.setAttribute('height', size);
    s.setAttribute('fill', 'currentColor');
    const p = document.createElementNS(NS, 'path');
    p.setAttribute('d', ICONS[name]);
    s.appendChild(p);
    return s;
  }
  function el(tag, cls, kids = []) {
    const e = document.createElement(tag);
    if (cls) e.className = cls;
    kids.forEach((k) => e.appendChild(k));
    return e;
  }
  function button(cls, iconName, size, label, onClick) {
    const b = el('button', cls, [icon(iconName, size)]);
    b.title = label;
    b.setAttribute('aria-label', label);
    b.addEventListener('click', (e) => { e.stopPropagation(); onClick(e); });
    return b;
  }
  const setIcon = (b, name, size) => { b.replaceChildren(icon(name, size)); };

  // WebKit opens its AirPlay picker only for a real click inside the page, so this must be
  // called straight from a click handler.
  function showAirPlay() {
    const m = media();
    if (m && m.webkitShowPlaybackTargetPicker) m.webkitShowPlaybackTargetPicker();
  }

  // Press YouTube Music's own transport buttons, so its queue and state stay in charge.
  // Signed-out visitors (and older layouts) get ytmusic-player-bar instead of the miniplayer.
  const OLD_BAR = { Previous: '.previous-button', PlayPause: '#play-pause-button', Next: '.next-button' };
  function press(which) {
    const b = $(`.ytmusicPlayerControls${which}Button button`) || $(`ytmusic-player-bar ${OLD_BAR[which]}`);
    if (b) { b.click(); return; }
    const m = media();
    if (which === 'PlayPause' && m) m.paused ? m.play() : m.pause();
  }

  function nowPlaying() {
    const md = navigator.mediaSession && navigator.mediaSession.metadata;
    const p = player();
    const vd = (p && p.getVideoData && p.getVideoData()) || {};
    const m = media();
    const art = md && md.artwork && md.artwork.length ? md.artwork[md.artwork.length - 1].src : '';
    let duration = m && isFinite(m.duration) ? m.duration : 0;
    if (!duration && p && p.getDuration) duration = p.getDuration() || 0;
    return {
      videoId: vd.video_id || '',
      title: (md && md.title) || vd.title || '',
      artist: (md && md.artist) || vd.author || '',
      album: (md && md.album) || '',
      art,
      time: m ? m.currentTime : 0,
      duration,
      paused: m ? m.paused : true,
    };
  }

  function seek(seconds) {
    const p = player();
    if (p && p.seekTo) p.seekTo(seconds, true);
    else if (media()) media().currentTime = seconds;
  }

  const fmt = (s) => {
    s = Math.max(0, Math.floor(s || 0));
    const h = Math.floor(s / 3600), m = Math.floor((s % 3600) / 60), x = String(s % 60).padStart(2, '0');
    return h ? `${h}:${String(m).padStart(2, '0')}:${x}` : `${m}:${x}`;
  };

  // MARK: Styles

  const style = el('style');
  style.textContent = `
    #ytm-air-buttons { display: flex; align-items: center; gap: 4px; margin-right: 8px; }
    #ytm-air-buttons button {
      background: none; border: 0; color: var(--ytmusic-text-primary, #fff); cursor: pointer;
      padding: 8px; display: flex; align-items: center; border-radius: 50%;
    }
    #ytm-air-buttons button:hover { background: rgba(255,255,255,.1); }

    /* Bigger transport buttons in the player bar. */
    .ytmusicPlayerControlsPlayPauseButton { transform: scale(1.3); margin: 0 14px !important; }
    .ytmusicPlayerControlsPreviousButton,
    .ytmusicPlayerControlsNextButton { transform: scale(1.2); margin: 0 6px !important; }

    /* No mini-player or full-screen buttons over the video: full screen is the window's job
       (green button, F). The mini player's own open and close buttons stay. */
    ytmusic-player .player-minimize-button,
    ytmusic-player .fullscreen-button { display: none !important; }

    /* Player Mode */
    #ytm-air-player { display: none; }
    html.ytm-air-player-mode #ytm-air-player {
      display: flex; position: fixed; inset: 0; z-index: 2147483000;
      flex-direction: column; align-items: center; justify-content: center; gap: 2.2vh;
      background: #0b0b0d; color: #fff; overflow: hidden;
      font-family: -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif;
    }
    html.ytm-air-player-mode { overflow: hidden; }
    #ytm-air-player .bg {
      position: absolute; inset: -10%; background-size: cover; background-position: center;
      filter: blur(70px) saturate(1.4) brightness(.45); transform: scale(1.1); z-index: -1;
    }
    #ytm-air-player .top { position: absolute; top: 16px; right: 16px; display: flex; gap: 8px; }
    #ytm-air-player .top button {
      background: rgba(255,255,255,.08); border: 0; color: #fff; cursor: pointer;
      width: 44px; height: 44px; border-radius: 50%; display: flex; align-items: center; justify-content: center;
    }
    #ytm-air-player .top button:hover { background: rgba(255,255,255,.18); }
    #ytm-air-player .art {
      width: min(46vmin, 520px); height: min(46vmin, 520px); object-fit: cover;
      border-radius: 14px; box-shadow: 0 24px 80px rgba(0,0,0,.55); background: #1c1c20;
    }
    #ytm-air-player .meta { text-align: center; max-width: min(86vw, 900px); }
    #ytm-air-player .title {
      font-size: clamp(20px, 3.6vmin, 40px); font-weight: 700; line-height: 1.2;
      user-select: text; -webkit-user-select: text; cursor: text;
    }
    #ytm-air-player .artist {
      font-size: clamp(15px, 2.4vmin, 24px); opacity: .7; margin-top: .4em;
      user-select: text; -webkit-user-select: text; cursor: text;
    }
    #ytm-air-player .progress { width: min(70vw, 640px); }
    #ytm-air-player .bar {
      height: 6px; border-radius: 3px; background: rgba(255,255,255,.18); cursor: pointer; position: relative;
    }
    #ytm-air-player .bar:hover { height: 8px; }
    #ytm-air-player .fill { position: absolute; inset: 0 auto 0 0; border-radius: 3px; background: #fff; width: 0; }
    #ytm-air-player .times {
      display: flex; justify-content: space-between; font-size: 13px; opacity: .6; margin-top: 8px;
      font-variant-numeric: tabular-nums;
    }
    #ytm-air-player .controls { display: flex; align-items: center; gap: min(6vw, 56px); }
    #ytm-air-player .controls button {
      background: none; border: 0; color: #fff; cursor: pointer; border-radius: 50%;
      display: flex; align-items: center; justify-content: center; transition: transform .08s;
    }
    #ytm-air-player .controls button:active { transform: scale(.92); }
    #ytm-air-player .controls .skip { width: 96px; height: 96px; opacity: .9; }
    #ytm-air-player .controls .skip:hover { opacity: 1; background: rgba(255,255,255,.08); }
    #ytm-air-player .controls .play { width: 132px; height: 132px; background: #fff; color: #0b0b0d; }
    #ytm-air-player .hint { position: absolute; bottom: 14px; font-size: 12px; opacity: .35; }
  `;

  // MARK: Player Mode

  const ui = {};
  function buildPlayer() {
    ui.bg = el('div', 'bg');
    ui.art = el('img', 'art');
    ui.art.alt = '';
    ui.title = el('div', 'title');
    ui.artist = el('div', 'artist');
    ui.fill = el('div', 'fill');
    ui.bar = el('div', 'bar', [ui.fill]);
    ui.bar.addEventListener('click', (e) => {
      const r = ui.bar.getBoundingClientRect(), np = nowPlaying();
      if (np.duration) seek(((e.clientX - r.left) / r.width) * np.duration);
    });
    ui.elapsed = el('span');
    ui.total = el('span');
    ui.play = button('play', 'play', 64, 'Play / Pause (Space)', () => press('PlayPause'));
    const root = el('div', '', [
      ui.bg,
      el('div', 'top', [
        button('', 'airplay', 22, 'AirPlay', showAirPlay),
        button('', 'close', 22, 'Leave Player Mode (Esc)', () => setPlayerMode(false)),
      ]),
      ui.art,
      el('div', 'meta', [ui.title, ui.artist]),
      el('div', 'progress', [ui.bar, el('div', 'times', [ui.elapsed, ui.total])]),
      el('div', 'controls', [
        button('skip', 'prev', 60, 'Previous', () => press('Previous')),
        ui.play,
        button('skip', 'next', 60, 'Next', () => press('Next')),
      ]),
      el('div', 'hint', []),
    ]);
    root.id = 'ytm-air-player';
    root.querySelector('.hint').textContent = 'Space play / pause  ·  ⇧⌘P or Esc leaves Player Mode  ·  right-click to copy';
    return root;
  }

  let shownPaused = null;
  function updatePlayer() {
    if (!ui.title || !document.documentElement.classList.contains('ytm-air-player-mode')) return;
    const np = nowPlaying();
    if (ui.title.textContent !== np.title) ui.title.textContent = np.title || 'Nothing playing';
    if (ui.artist.textContent !== np.artist) ui.artist.textContent = np.artist;
    if (np.art && ui.art.getAttribute('src') !== np.art) {
      ui.art.src = np.art;
      ui.bg.style.backgroundImage = `url("${np.art.replace(/"/g, '%22')}")`;
    }
    ui.fill.style.width = np.duration ? `${Math.min(100, (np.time / np.duration) * 100)}%` : '0';
    ui.elapsed.textContent = fmt(np.time);
    ui.total.textContent = np.duration ? fmt(np.duration) : '';
    if (shownPaused !== np.paused) {
      shownPaused = np.paused;
      setIcon(ui.play, np.paused ? 'play' : 'pause', 64);
    }
  }

  function setPlayerMode(on) {
    document.documentElement.classList.toggle('ytm-air-player-mode', on);
    try { localStorage.setItem('ytmAirPlayerMode', on ? '1' : ''); } catch (e) {}
    shownPaused = null;
    updatePlayer();
    post({ cmd: 'playerMode', on });
  }
  const inPlayerMode = () => document.documentElement.classList.contains('ytm-air-player-mode');

  document.addEventListener('keydown', (e) => {
    if (!inPlayerMode()) {
      // Esc leaves full screen, as it does for a video; in a text field it keeps its usual job.
      if (e.key === 'Escape' && !e.target.closest('input, textarea, [contenteditable]')) post({ cmd: 'leaveFullScreen' });
      return;
    }
    if (e.key === 'Escape') { setPlayerMode(false); e.preventDefault(); }
    else if (e.key === ' ' && !e.target.closest('input, textarea')) { press('PlayPause'); e.preventDefault(); e.stopPropagation(); }
  }, true);

  // MARK: Top-bar buttons

  function addTopButtons() {
    if (document.getElementById('ytm-air-buttons')) return;
    const bar = $('ytmusic-nav-bar #right-content');
    if (!bar) return;
    const box = el('div', '', [
      button('', 'player', 24, 'Player Mode (⇧⌘P)', () => setPlayerMode(true)),
      button('', 'airplay', 24, 'AirPlay', showAirPlay),
    ]);
    box.id = 'ytm-air-buttons';
    const avatar = bar.querySelector('ytmusic-settings-button');
    if (avatar) bar.insertBefore(box, avatar); else bar.appendChild(box);
  }

  // MARK: Right-click menu
  //
  // The page's own menu is replaced by the app's native one, built from what was clicked.

  const clean = (s) => (s || '').replace(/\s+/g, ' ').trim();
  const KINDS = /^(song|video|album|single|ep|playlist|artist|episode|podcast|profile)$/i;

  // A right-click makes WebKit select the word under the pointer before the menu event, so
  // only text that was already selected when the button went down counts as a selection.
  let selectedBefore = '';
  document.addEventListener('mousedown', () => { selectedBefore = String(getSelection()); }, true);

  function describe(target) {
    const out = { selection: clean(selectedBefore) };
    const textEl = target.closest('yt-formatted-string, a, h1, h2, h3, .title, .artist, .subtitle, .byline, span, p');
    out.text = textEl ? clean(textEl.innerText).slice(0, 300) : '';
    const a = target.closest('a[href]');
    if (a && /youtube\.com/.test(a.href)) { out.linkURL = a.href; out.linkText = clean(a.innerText); }

    const row = target.closest('ytmusic-responsive-list-item-renderer, ytmusic-two-row-item-renderer, ytmusic-player-queue-item');
    if (row) {
      const t = row.querySelector('.title, .song-title');
      const sub = row.querySelector('.secondary-flex-columns, .subtitle, .byline');
      out.title = t ? clean(t.innerText) : '';
      if (sub) {
        const parts = clean(sub.innerText).split(/\s*[•·]\s*/).filter((p) => p && !KINDS.test(p) && !/^\d[\d:.,]*\s*\w*$/.test(p));
        out.artist = parts[0] || '';
      }
      const anchors = [...row.querySelectorAll('a[href]')].filter((x) => /youtube\.com/.test(x.href));
      const link = anchors.find((x) => /watch\?v=/.test(x.href)) || anchors[0];
      if (link) {
        out.itemURL = link.href;
        try { out.videoId = new URL(link.href).searchParams.get('v') || ''; } catch (e) {}
      }
      // Queue rows have no link; their video id is in the element's data.
      if (!out.videoId && row.data && row.data.videoId) out.videoId = row.data.videoId;
      return out;
    }
    // Rows come first: the queue sits inside the player page.
    if (target.closest('ytmusic-miniplayer, ytmusic-player-bar, #ytm-air-player, ytmusic-player-page, ytmusic-player')) {
      const np = nowPlaying();
      return Object.assign(out, { now: true, title: np.title, artist: np.artist, videoId: np.videoId, time: np.time });
    }
    return out;
  }

  document.addEventListener('contextmenu', (e) => {
    // Text fields keep the standard menu (Paste, spelling, …).
    if (e.target.closest('input, textarea, [contenteditable="true"], [contenteditable=""]')) return;
    e.preventDefault();
    e.stopPropagation();
    if (!selectedBefore) getSelection().removeAllRanges();
    post(Object.assign({ cmd: 'menu', playerMode: inPlayerMode() }, describe(e.target)));
  }, true);

  // MARK: Now playing, for the window title and umark

  let lastSent = 0, lastKey = '';
  function report(force) {
    const np = nowPlaying();
    const key = `${np.videoId}|${np.title}|${np.paused}`;
    const now = Date.now();
    if (!force && key === lastKey && now - lastSent < 1000) return;
    lastKey = key; lastSent = now;
    post({ cmd: 'now', videoId: np.videoId, title: np.title, artist: np.artist, time: np.time, paused: np.paused });
  }
  for (const ev of ['timeupdate', 'play', 'pause', 'seeked', 'loadedmetadata', 'playing']) {
    document.addEventListener(ev, () => { report(ev !== 'timeupdate'); updatePlayer(); }, true);
  }

  // MARK: Start

  const playerEl = buildPlayer();
  function ensure() {
    if (!style.isConnected) document.head.appendChild(style);
    if (!playerEl.isConnected && document.body) document.body.appendChild(playerEl);
    addTopButtons();
  }
  new MutationObserver(ensure).observe(document.documentElement, { childList: true, subtree: true });
  ensure();
  setInterval(() => { updatePlayer(); report(false); }, 1000);
  try { if (localStorage.getItem('ytmAirPlayerMode') === '1') setPlayerMode(true); } catch (e) {}

  window.ytmAir = {
    togglePlayerMode: () => setPlayerMode(!inPlayerMode()),
    setPlayerMode,
    nowPlaying,
    describe,
  };
})();
