// Runs before YouTube Music's own scripts (injected at document start).
//
// Pause goes silent at once over AirPlay. The speaker holds a second or two of audio, so a
// plain pause is heard late; the AirPlay route's volume, though, applies immediately. So
// the app sets the route's volume to 0, then the page pauses; the volume comes back when
// playback resumes. The page's own volume does nothing over AirPlay, so YouTube Music's
// volume slider is forwarded to the route as well. (The app ignores all of this when the
// audio is playing on the Mac itself.)
(() => {
  const post = (m) => { try { webkit.messageHandlers.ytmAir.postMessage(m); } catch (e) {} };

  // YouTube Music's F key switches the app's own window instead of opening WebKit's separate
  // video window, so every control stays where it is. The page never becomes "full screen"
  // itself, so F also leaves. (The video's own full-screen button is hidden in page.js.)
  const fullScreen = function () { post({ cmd: 'fullScreen' }); return Promise.resolve(); };
  for (const name of ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen']) {
    if (name in Element.prototype) Element.prototype[name] = fullScreen;
  }
  for (const name of ['webkitEnterFullscreen', 'webkitEnterFullScreen']) {
    if (name in HTMLVideoElement.prototype) HTMLVideoElement.prototype[name] = fullScreen;
  }

  const pause = HTMLMediaElement.prototype.pause;
  HTMLMediaElement.prototype.pause = function () {
    if (this.paused) return pause.apply(this, arguments);
    post({ cmd: 'mute' });
    pausedAt.set(this, this.currentTime);
    const r = pause.apply(this, arguments);
    for (const ms of [40, 120, 400]) setTimeout(() => putBack(this), ms);
    return r;
  };

  // WebKit bug: over AirPlay, once the page has been hidden and shown again (switching full
  // screen does that), a pause can rewind the position to wherever the last seek landed.
  // Remember where the pause was and go back there, unless something seeks in the meantime.
  const pausedAt = new WeakMap();
  const putBack = (m) => {
    const at = pausedAt.get(m);
    if (at !== undefined && m.paused && !m.seeking && m.currentTime < at - 0.3) m.currentTime = at;
  };
  for (const ev of ['seeking', 'emptied']) {
    document.addEventListener(ev, (e) => pausedAt.delete(e.target), true);
  }

  // WebKit bug: over AirPlay, playing again after a pause can leave the audio renderer stuck.
  // The element says it's playing but its position never moves, and YouTube Music ignores
  // further presses. It happens when the stream was loaded or replaced shortly before the
  // pause: a new song, or the quality change that comes with full screen. Seeking to the
  // current position first makes WebKit rebuild the renderer. The app sets
  // `ytmAirOnSpeaker` at each pause, so playback on the Mac itself is left alone.
  const nudge = (m) => { m.currentTime = m.currentTime; };
  const play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () {
    putBack(this);
    if (window.ytmAirOnSpeaker && this.paused && this.readyState >= 3 && !this.seeking && !this.ended) nudge(this);
    return play.apply(this, arguments);
  };
  // Safety net for freezes that don't start with a play() call: data is ready, nothing is
  // paused, and the position hasn't moved for a second. Waits longer before each retry.
  let last = null, since = 0, tries = 0;
  setInterval(() => {
    const m = document.querySelector('video'), now = Date.now();
    const busy = m && !m.paused && !m.ended && !m.seeking && m.readyState >= 3;
    if (!busy || m.currentTime !== last) {
      if (busy) tries = 0;
      last = m ? m.currentTime : null; since = now;
      return;
    }
    if (now - since >= 1000 * 2 ** tries && tries < 5) { tries++; since = now; nudge(m); }
  }, 250);

  document.addEventListener('playing', () => post({ cmd: 'unmute' }), true);
  document.addEventListener('volumechange', (e) => {
    const m = e.target;
    post({ cmd: 'volume', volume: m.muted ? 0 : m.volume });
  }, true);
})();
