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
  const pause = HTMLMediaElement.prototype.pause;
  HTMLMediaElement.prototype.pause = function () {
    if (!this.paused) post({ cmd: 'mute' });
    return pause.apply(this, arguments);
  };
  document.addEventListener('playing', () => post({ cmd: 'unmute' }), true);
  document.addEventListener('volumechange', (e) => {
    const m = e.target;
    post({ cmd: 'volume', volume: m.muted ? 0 : m.volume });
  }, true);
})();
