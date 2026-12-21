# YTM Air: todo

## Open
- [ ] AirPlay menu opens at the bottom right though its button is at the top right
- [ ] README: screenshots (Player Mode and the normal view) and a banner image
- [ ] README: say clearly that the app is not notarised and what that means for zip downloads
- [ ] Tweet it (Vishal)

## Known limits (fine for now)
- The speaker is not picked automatically: WebKit opens its AirPlay menu only on a real click.
- The window returns to its docked position at every launch, whatever size it had.
- If the app crashes while paused, the AirPlay speaker stays at volume 0 (quitting and `kill` restore it).
- Not notarised.

## Done
- [x] Pause over AirPlay is silent at once (confirmed by ear)
- [x] umark's ⌃H links to the current song and time (confirmed)
- [x] Right-click: copy, Open on YouTube, search YouTube (confirmed)
- [x] Player Mode, bigger transport buttons
- [x] Homebrew cask `grynn/tap/ytm-air`
