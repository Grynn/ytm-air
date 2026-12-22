<p align="center"><img src="Assets/icon-256.png" width="128" alt="YTM Air icon"></p>

<h1 align="center">YTM Air</h1>

<p align="center"><b>YouTube Music in its own Mac window, with AirPlay just for that window.</b></p>

<p align="center"><img src="Assets/banner.jpg" alt="Illustration: sound travelling from a laptop to a smart speaker across a desk"></p>

Send YouTube Music to a HomePod, an AirPlay speaker or an Apple TV, and leave the rest of your Mac's sound where it is: calls, videos and notifications stay on your Mac.

Chrome can't do this. Chromium (and so every Electron app) has Google Cast but no AirPlay, so the usual fix is to send *all* of the Mac's audio to the speaker, or to run an audio-capture tool. YTM Air is a small native wrapper around `music.youtube.com` built on WebKit, which supports AirPlay for web media, so only this app's audio moves.

<table>
  <tr>
    <td width="50%"><img src="Assets/window.png" alt="YTM Air's regular view: YouTube Music with the AirPlay and Player Mode buttons at the top right"></td>
    <td width="50%"><img src="Assets/player-mode.png" alt="Player Mode: large artwork, title, seek bar and big Previous, Pause and Next buttons"></td>
  </tr>
  <tr>
    <td align="center">Regular view</td>
    <td align="center">Player Mode</td>
  </tr>
</table>

## Features

- **AirPlay button at the top right**, next to your avatar. Pick a speaker and only YTM Air plays there.
- **Pause is silent at once.** An AirPlay speaker holds a second or two of audio, so a plain pause is heard late. YTM Air drops the speaker's volume to zero the moment you pause and restores it when you play.
- **The volume slider works while AirPlaying.** YouTube Music's volume control sets the speaker's volume. (In a plain WebKit view it does nothing once the audio is on AirPlay.)
- **Player Mode** (⇧⌘P, or the button next to AirPlay): artwork, title and artist, a seek bar and big Previous / Play / Next buttons, nothing else. Made for background listening, when all you do is change track. Space plays and pauses; Esc leaves.
- **One full screen.** The green window button (or F) puts the whole app in full screen, with all the controls still there. F again, or Esc, leaves. The mini-player and full-screen buttons over the video are hidden.
- **Bigger transport buttons** in the regular player bar too.
- **Right-click anything to copy it.** The menu offers, depending on what you clicked:
  - Copy the text, or the title and artist
  - Copy Link, and for the song that's playing, Copy Link at the current time (`music.youtube.com/watch?v=…&t=95`)
  - Open on YouTube (at the current time for the song that's playing)
  - Search YouTube for the title and artist, to find the video
- **Link to the current moment.** ⇧⌘C copies a link to the song that's playing at the current second. The window also reports that link and "Title — Artist" as its document, so tools that copy a link to the front window, such as [umark](https://github.com/Grynn/umark), pick it up.
- **Music only.** One window, `music.youtube.com`, no tabs. Links to anywhere else open in your default browser.
- **Stays out of the way.** The window docks to the right of the built-in display (⌥⌘D re-docks it). Closing the window hides the app and the music keeps playing; ⌘Q quits.
- **Stays signed in** between launches, like Safari.
- **Updates itself.** New versions download in the background and install when you quit, so an update never interrupts the music. To get one sooner, use **YTM Air › Check for Updates…**; once it's downloaded, that item becomes **Restart to Update**.
- **Small.** Two Swift files, two page scripts and [Sparkle](https://sparkle-project.org) for updates. No telemetry.

## Install

```sh
brew install --cask grynn/tap/ytm-air
```

Or download `YTM-Air-<version>.zip` from [Releases](https://github.com/Grynn/ytm-air/releases), unzip it and move **YTM Air.app** to Applications.

Requires macOS 14 (Sonoma) or later, on Apple silicon or Intel.

### Not notarised

YTM Air is ad-hoc signed and **not notarised by Apple**, so Apple hasn't checked it for malware and macOS can't confirm who made it.

- **Homebrew:** nothing to do. The cask clears the quarantine flag, so the app opens normally.
- **Zip download:** macOS blocks the first launch. Try to open the app once, then go to **System Settings › Privacy & Security** and click **Open Anyway**. Or run `xattr -dr com.apple.quarantine "/Applications/YTM Air.app"`.

If you'd rather not trust the download, [build it from source](#build-from-source).

## Use

1. Open YTM Air and sign in to YouTube Music.
2. Play something, then click the AirPlay button at the top right and tick your speaker.
3. To come back to the Mac, open the AirPlay menu again and tick your Mac.

The speaker volume slider in the AirPlay menu and YouTube Music's own volume slider both set the speaker's volume.

| Shortcut | Does |
|---|---|
| ⇧⌘P | Player Mode on / off |
| ⇧⌘C | Copy a link to the current song at the current time |
| ⌥⌘D | Dock the window to the right of the built-in display |
| ⇧⌘H | YouTube Music home |
| Space | Play / pause |

### Settings

| Setting | Default | Change with |
|---|---|---|
| Window width, as a share of the built-in display | 2/3 | `defaults write com.grynn.ytm-air WidthFraction -float 0.75` |
| Automatic updates | on | `defaults write com.grynn.ytm-air SUEnableAutomaticChecks -bool false` |

## Build from source

Needs the Xcode command-line tools (`xcode-select --install`).

```sh
git clone https://github.com/Grynn/ytm-air && cd ytm-air
make run        # builds build/YTMAir.app and opens it
```

- `make install` copies the app to `~/Applications`. Skip it if you installed with Homebrew, or you'll have two copies.
- `make build` builds a universal (Apple silicon and Intel) app, ad-hoc signed. To sign with your own identity, put `SIGN_ID = <your identity>` in a `local.mk` file.
- The first build downloads Sparkle (pinned by version and checksum) into `.sparkle/`.
- `make release` builds the zip that goes on GitHub Releases and prints its SHA-256. `make publish` also signs the update feed, `appcast.xml`, and uploads both. It needs the private signing key, which is in the maintainer's login Keychain (account `com.grynn.ytm-air`).
- The icon is drawn in `Assets/icon.svg`; `make App/AppIcon.icns` rebuilds it (needs `brew install librsvg`).

## How it works

`App/main.swift` is the app: an `NSWindow` holding a `WKWebView` with `allowsAirPlayForMediaPlayback` on, and a Safari user agent so Google sign-in works. Two scripts are injected into the page: `App/js/early.js` (pause and volume, before YouTube Music's own code runs) and `App/js/page.js` (buttons, Player Mode, the right-click menu's targets, now-playing reports). The page tells the app what was right-clicked and the app draws a native menu.

- **The AirPlay button** is injected into the page. WebKit opens its AirPlay picker only for a real click inside the page, not for a native button, a script call or a synthesized event, so the button has to live in the page.
- **Speaker volume.** WebKit plays the page's audio through an `AVOutputContext` in the app's process. YTM Air records each one as it's created. The context whose device isn't this Mac is the AirPlay route, and its `volume` is the speaker's volume. Pause sets it to 0 first, and the page's volume changes are forwarded to it. These are private AVFoundation calls: they work on macOS 27 but could break in a future release, and then YTM Air falls back to plain WebKit behaviour.

- **Updates.** `App/Updater.swift` runs Sparkle, which reads `appcast.xml` from the latest GitHub release at launch and every six hours. The feed and the download are both signed, and the app refuses either if the signature doesn't match.

## Privacy

The page talks only to YouTube and Google, exactly as Safari would. The app itself only contacts GitHub, to check for updates. Your sign-in lives in the app's WebKit data store under `~/Library/WebKit/com.grynn.ytm-air`. Nothing else is collected or sent anywhere.

## Not affiliated

YTM Air is an independent, unofficial project. It is not affiliated with, endorsed by or sponsored by Google or YouTube. YouTube and YouTube Music are trademarks of Google LLC; AirPlay and HomePod are trademarks of Apple Inc. YTM Air shows the regular YouTube Music website and does not modify or redistribute its content.

## License

[MIT](LICENSE)
