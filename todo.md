# YTM Air: todo

## Open
- [ ] **Pause/Play freezes over AirPlay, mostly after switching full screen** (branch `airplay-freeze`, not released).
  Two WebKit bugs, neither caused by our volume drop:
  - Play after a pause can leave the audio stuck if the stream was loaded shortly before. Seeking to the
    current position before `play()` avoids it (old build froze 4 of 5 trials; with the seek, 0 of 11).
  - After the page is hidden and shown (full-screen switch), a pause can rewind to the last seek point and the
    next Play freezes ~20 s. Fix: put the position back after the pause, and turn off occlusion detection.
    Built, but NOT yet tested over AirPlay; the rewind is intermittent, so repeat the test many times.
  Left: stress test on Study (full screen in/out, hide/show, rapid presses), check the speaker volume comes
  back, then release 0.2.2 and bump the cask.
- [ ] The video's full-screen button and F put the app in full screen; Esc leaves (same branch). The page side
  is tested on the real site; still to see on screen: the window switching when the button is pressed.
- [ ] Tweet it (Vishal)

## Known limits (fine for now)
- The speaker is not picked automatically: WebKit opens its AirPlay menu only on a real click.
- The window returns to its docked position at every launch, whatever size it had.
- If the app crashes while paused, the AirPlay speaker stays at volume 0 (quitting and `kill` restore it).
- Not notarised (explained in the README).

## Done
- [x] AirPlay menu opens under its button (0.2.1)
- [x] README: banner, screenshots of both views, not-notarised section
- [x] Alfred `ap` opens YTM Air
- [x] Pause over AirPlay is silent at once (confirmed by ear)
- [x] umark's ⌃H links to the current song and time (confirmed)
- [x] Right-click: copy, Open on YouTube, search YouTube (confirmed)
- [x] Player Mode, bigger transport buttons
- [x] Homebrew cask `grynn/tap/ytm-air`
