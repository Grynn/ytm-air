# YTM Air: todo

## Open
- [ ] Tweet it (Vishal)

## Known limits (fine for now)
- The speaker is not picked automatically: WebKit opens its AirPlay menu only on a real click.
- The window returns to its docked position at every launch, whatever size it had.
- If the app crashes while paused, the AirPlay speaker stays at volume 0 (quitting and `kill` restore it).
- Not notarised (explained in the README).

## Done
- [x] Automatic updates with Sparkle, as in umark: installs on quit or from the menu, never restarts by itself (0.3.0)
- [x] Pause/Play no longer freezes over AirPlay, including after full-screen switches (0.2.2; two WebKit bugs, explained
  in `App/js/early.js`; confirmed on Study)
- [x] F puts the app in full screen, Esc leaves; the mini-player and full-screen buttons over the video are hidden (0.2.2)
- [x] AirPlay menu opens under its button (0.2.1)
- [x] README: banner, screenshots of both views, not-notarised section
- [x] Alfred `ap` opens YTM Air
- [x] Pause over AirPlay is silent at once (confirmed by ear)
- [x] umark's ⌃H links to the current song and time (confirmed)
- [x] Right-click: copy, Open on YouTube, search YouTube (confirmed)
- [x] Player Mode, bigger transport buttons
- [x] Homebrew cask `grynn/tap/ytm-air`
