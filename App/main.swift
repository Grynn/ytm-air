// YTM Air: a one-window WebKit wrapper for music.youtube.com that AirPlays its own audio.
// Only this app's playback moves to the speaker; the rest of the Mac's sound stays put.
// WebKit supports AirPlay for web media; Chromium (so Chrome and Electron) does not.
import AppKit
import WebKit

let home = URL(string: "https://music.youtube.com/")!
// Google rejects sign-in from unknown embedded browsers; present as Safari.
let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

// An AirPlay button in YouTube Music's top bar, left of the account avatar. WebKit only
// opens its AirPlay picker for a real click inside the page (not for evaluateJavaScript,
// a native button or a synthesized event), so the button has to live in the DOM.
let airplayButtonJS = """
(() => {
  const ICON = 'M6 22h12l-6-6-6 6zM21 3H3c-1.1 0-2 .9-2 2v12c0 1.1.9 2 2 2h4v-2H3V5h18v12h-4v2h4c1.1 0 2-.9 2-2V5c0-1.1-.9-2-2-2z';
  function add() {
    if (document.getElementById('ytm-air-airplay')) return;
    const bar = document.querySelector('ytmusic-nav-bar #right-content');
    if (!bar) return;
    const b = document.createElement('button');
    b.id = 'ytm-air-airplay';
    b.title = 'AirPlay';
    b.setAttribute('aria-label', 'AirPlay');
    // YouTube enforces Trusted Types, so no innerHTML: build the icon with DOM calls.
    const NS = 'http://www.w3.org/2000/svg';
    const s = document.createElementNS(NS, 'svg');
    s.setAttribute('viewBox', '0 0 24 24'); s.setAttribute('width', '24'); s.setAttribute('height', '24');
    s.setAttribute('fill', 'currentColor');
    const p = document.createElementNS(NS, 'path');
    p.setAttribute('d', ICON);
    s.appendChild(p);
    b.appendChild(s);
    b.style.cssText = 'background:none;border:0;color:var(--ytmusic-text-primary,#fff);cursor:pointer;padding:8px;margin-right:8px;display:flex;align-items:center;border-radius:50%';
    b.onmouseenter = () => { b.style.background = 'rgba(255,255,255,.1)'; };
    b.onmouseleave = () => { b.style.background = 'none'; };
    b.onclick = (e) => {
      e.stopPropagation();
      const m = document.querySelector('video, audio');
      if (!m) { b.title = 'AirPlay: play something first'; return; }
      if (m.webkitShowPlaybackTargetPicker) m.webkitShowPlaybackTargetPicker();
    };
    const avatar = bar.querySelector('ytmusic-settings-button');
    if (avatar) bar.insertBefore(b, avatar); else bar.appendChild(b);
  }
  new MutationObserver(add).observe(document.documentElement, { childList: true, subtree: true });
  add();
})();
"""


// Pause goes silent at once over AirPlay. The HomePod holds a second or two of audio, so a
// plain pause is heard late; the route's volume, though, applies immediately. So: set the
// route's volume to 0, then pause; restore it when playback resumes. The page's own volume does nothing
// over AirPlay, so YouTube Music's volume slider is forwarded to the route as well.
let routeVolumeJS = """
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
"""

// MARK: - AirPlay route volume (private AVFoundation)
//
// WebKit routes the page's audio through an AVOutputContext in this process. Each one is
// recorded as it is made; the one whose device is not this Mac is the AirPlay route, and
// its volume is the speaker's. Local playback is never touched.
enum Route {
  static let contexts = NSHashTable<NSObject>.weakObjects()
  static let thisMac = Host.current().localizedName ?? ""

  static func install() {
    guard let cls = NSClassFromString("AVOutputContext") else { return }
    let sel = NSSelectorFromString("initWithOutputContextImpl:")
    guard let m = class_getInstanceMethod(cls, sel) else { return }
    typealias Init = @convention(c) (AnyObject, Selector, AnyObject?) -> AnyObject?
    let orig = unsafeBitCast(method_getImplementation(m), to: Init.self)
    let block: @convention(block) (AnyObject, AnyObject?) -> AnyObject? = { me, impl in
      let r = orig(me, sel, impl)
      if let o = r as? NSObject { contexts.add(o) }
      return r
    }
    method_setImplementation(m, imp_implementationWithBlock(block))
  }

  static func devices(_ c: NSObject) -> [String] {
    ((c.value(forKey: "outputDevices") as? [NSObject]) ?? []).compactMap { $0.value(forKey: "name") as? String }
  }

  /// The context playing to a speaker other than this Mac, if any.
  static var airPlay: NSObject? {
    contexts.allObjects.first { c in devices(c).contains { $0 != thisMac } }
  }

  static func volume(_ c: NSObject) -> Float {
    (c.value(forKey: "volume") as? NSNumber)?.floatValue ?? 0.5
  }

  static func setVolume(_ c: NSObject, _ v: Float) {
    let sel = NSSelectorFromString("setVolume:")
    guard c.responds(to: sel) else { return }
    typealias F = @convention(c) (AnyObject, Selector, Float) -> Void
    unsafeBitCast(c.method(for: sel), to: F.self)(c, sel, max(0, min(1, v)))
  }

  static func describe() -> String {
    let all = contexts.allObjects.map { c in
      "\(devices(c)) volume=\(c.value(forKey: "volume") ?? "?") muted=\(c.value(forKey: "isMuted") ?? "?") canMute=\(c.value(forKey: "canMute") ?? "?")"
    }
    return "this Mac: \(thisMac)\ncontexts: \(all.count)\n" + all.joined(separator: "\n")
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, NSWindowDelegate, WKScriptMessageHandler {
  var window: NSWindow!
  var web: WKWebView!

  var mutedForPause: NSObject?
  var savedVolume: Float = 0.5

  func restoreVolume() {
    if let c = mutedForPause { Route.setVolume(c, savedVolume) }
    mutedForPause = nil
  }

  func applicationDidFinishLaunching(_ note: Notification) {
    Route.install()
    let cfg = WKWebViewConfiguration()
    cfg.allowsAirPlayForMediaPlayback = true
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.websiteDataStore = .default() // keeps the Google sign-in between launches
    cfg.preferences.isElementFullscreenEnabled = true

    cfg.userContentController.addUserScript(WKUserScript(source: routeVolumeJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    cfg.userContentController.add(self, name: "ytmAir")
    cfg.userContentController.addUserScript(WKUserScript(source: airplayButtonJS, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    web = WKWebView(frame: .zero, configuration: cfg)
    web.customUserAgent = safariUA
    web.uiDelegate = self
    web.navigationDelegate = self
    web.allowsBackForwardNavigationGestures = true

    window = NSWindow(contentRect: dockedFrame(), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                      backing: .buffered, defer: false)
    window.title = "YouTube Music"
    window.contentView = web
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    buildMenu()

    // Developer hook, off by default: `defaults write com.grynn.ytm-air Scripting -bool true`,
    // then `bin/ytm-air-eval 'js'` runs JavaScript in the page and prints the result.
    if UserDefaults.standard.bool(forKey: "Scripting") {
      DistributedNotificationCenter.default().addObserver(self, selector: #selector(evalRequest(_:)),
                                                          name: Notification.Name("com.grynn.ytm-air.eval"), object: nil)
    }

    window.makeKeyAndOrderFront(nil)
    dock() // after ordering front: AppKit clamps an initial contentRect to the main screen
    web.load(URLRequest(url: home))
    NSApp.activate(ignoringOtherApps: true)
  }

  // Right edge of the built-in display, full visible height, 2/3 of its width
  // (override: defaults write com.grynn.ytm-air WidthFraction -float 0.75).
  func dockedFrame() -> NSRect {
    let screen = NSScreen.screens.first { $0.localizedName.localizedCaseInsensitiveContains("built-in") } ?? NSScreen.main!
    let v = screen.visibleFrame
    var f = UserDefaults.standard.double(forKey: "WidthFraction")
    if f <= 0 || f > 1 { f = 2.0 / 3.0 }
    let w = (v.width * f).rounded()
    return NSRect(x: v.maxX - w, y: v.minY, width: w, height: v.height)
  }

  @objc func dock() { window.setFrame(dockedFrame(), display: true, animate: false) }

  func userContentController(_ uc: WKUserContentController, didReceive message: WKScriptMessage) {
    guard let body = message.body as? [String: Any], let cmd = body["cmd"] as? String else { return }
    switch cmd {
    case "mute":
      // The route can't mute, so drop its volume to 0 and put it back on resume.
      guard mutedForPause == nil, let c = Route.airPlay else { return }
      savedVolume = Route.volume(c)
      Route.setVolume(c, 0)
      mutedForPause = c
    case "unmute":
      restoreVolume()
    case "volume":
      guard let c = Route.airPlay, let v = body["volume"] as? Double else { return }
      if mutedForPause != nil { savedVolume = Float(v) } else { Route.setVolume(c, Float(v)) }
    default: break
    }
  }

  // Never leave the speaker muted behind us.
  func applicationWillTerminate(_ note: Notification) { restoreVolume() }

  @objc func goHome() { web.load(URLRequest(url: home)) }

  @objc func evalRequest(_ note: Notification) {
    guard let js = note.object as? String else { return }
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("com.grynn.ytm-air")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let out = dir.appendingPathComponent("eval.out")
    let write: (String) -> Void = { try? $0.write(to: out, atomically: true, encoding: .utf8) }
    switch js {
    case "@dock": dock(); write("docked")
    case "@route": write(Route.describe())
    case "@front": NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil); write("front")
    default:
      web.callAsyncJavaScript(js, arguments: [:], in: nil, in: .page) { result in
        switch result {
        case .success(let v): write(String(describing: v))
        case .failure(let e): write("ERROR: \(e)")
        }
      }
    }
  }

  func buildMenu() {
    let main = NSMenu()
    func sub(_ title: String, _ items: [NSMenuItem]) {
      let m = NSMenu(title: title)
      items.forEach(m.addItem)
      let host = NSMenuItem()
      host.submenu = m
      main.addItem(host)
    }
    func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k)
      i.keyEquivalentModifierMask = mods
      i.target = target
      return i
    }
    sub("YTM Air", [
      item("About YTM Air", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
      .separator(),
      item("Hide YTM Air", #selector(NSApplication.hide(_:)), "h"),
      .separator(),
      item("Quit YTM Air", #selector(NSApplication.terminate(_:)), "q"),
    ])
    sub("Edit", [
      item("Undo", Selector(("undo:")), "z"),
      item("Redo", Selector(("redo:")), "z", [.command, .shift]),
      .separator(),
      item("Cut", #selector(NSText.cut(_:)), "x"),
      item("Copy", #selector(NSText.copy(_:)), "c"),
      item("Paste", #selector(NSText.paste(_:)), "v"),
      item("Select All", #selector(NSText.selectAll(_:)), "a"),
    ])
    sub("View", [
      item("Reload", #selector(WKWebView.reload(_:)), "r", target: web),
      item("Home", #selector(goHome), "H", [.command, .shift], target: self),
      item("Back", #selector(WKWebView.goBack(_:)), "[", target: web),
      item("Forward", #selector(WKWebView.goForward(_:)), "]", target: web),
      .separator(),
      item("Dock Window Right", #selector(dock), "d", [.command, .option], target: self),
    ])
    sub("Window", [
      item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
      item("Close", #selector(NSWindow.performClose(_:)), "w"),
    ])
    NSApp.mainMenu = main
  }

  // Google sign-in and some links open new windows; keep Google/YouTube in this view,
  // send everything else to the default browser.
  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if let url = navigationAction.request.url {
      if isOurs(url) { webView.load(URLRequest(url: url)) } else { NSWorkspace.shared.open(url) }
    }
    return nil
  }

  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if let url = navigationAction.request.url, navigationAction.targetFrame?.isMainFrame == true,
       !isOurs(url), url.scheme?.hasPrefix("http") == true {
      NSWorkspace.shared.open(url)
      decisionHandler(.cancel)
      return
    }
    decisionHandler(.allow)
  }

  func isOurs(_ url: URL) -> Bool {
    guard let h = url.host?.lowercased() else { return true }
    return ["youtube.com", "google.com", "gstatic.com", "googleusercontent.com", "youtube-nocookie.com", "ytimg.com", "googlevideo.com"]
      .contains { h == $0 || h.hasSuffix("." + $0) } || h.hasPrefix("accounts.google.")
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    window.title = "YouTube Music"
  }

  // Closing the window hides the app so music keeps playing; ⌘Q quits.
  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.hide(nil)
    return false
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    window.makeKeyAndOrderFront(nil)
    return true
  }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
