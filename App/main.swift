// YTM Air: a one-window WebKit wrapper for music.youtube.com that AirPlays its own audio.
// Only this app's playback moves to the speaker; the rest of the Mac's sound stays put.
// WebKit supports AirPlay for web media; Chromium (so Chrome and Electron) does not.
import AppKit
import WebKit

let appID = Bundle.main.bundleIdentifier ?? "com.grynn.ytm-air"
let home = URL(string: "https://music.youtube.com/")!
// Google rejects sign-in from unknown embedded browsers; present as Safari.
let safariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"

/// A script from the app bundle's Resources (App/js in the source tree).
func bundledScript(_ name: String) -> String {
  guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
        let js = try? String(contentsOf: url, encoding: .utf8) else { fatalError("missing \(name).js in the app bundle") }
  return js
}

/// The window reports the current song's link, at the current second, as its accessibility
/// document. Apps that link to "what's in front" (umark, for one) read that attribute.
final class PlayerWindow: NSWindow {
  var documentLink: (() -> String?)?
  override func accessibilityDocument() -> String? { documentLink?() ?? super.accessibilityDocument() }
}

/// What's playing, as the page last reported it.
struct NowPlaying {
  var videoId = "", title = "", artist = ""
  var time: Double = 0, paused = true, at = Date()

  /// Playback position now, allowing for the time since the last report.
  var position: Int { Int(paused ? time : time + Date().timeIntervalSince(at)) }
  var display: String { artist.isEmpty ? title : "\(title) — \(artist)" }
}

func musicLink(_ id: String, at t: Int? = nil) -> String {
  "https://music.youtube.com/watch?v=\(id)" + ((t ?? 0) > 0 ? "&t=\(t!)" : "")
}
func youTubeLink(_ id: String, at t: Int? = nil) -> String {
  "https://www.youtube.com/watch?v=\(id)" + ((t ?? 0) > 0 ? "&t=\(t!)s" : "")
}
func clock(_ s: Int) -> String {
  s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
}

/// A menu item that runs a closure.
final class ActionItem: NSMenuItem {
  let run: () -> Void
  init(_ title: String, _ run: @escaping () -> Void) {
    self.run = run
    super.init(title: title, action: #selector(fire), keyEquivalent: "")
    target = self
  }
  required init(coder: NSCoder) { fatalError() }
  @objc func fire() { run() }
}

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
  var window: PlayerWindow!
  var web: WKWebView!
  var now = NowPlaying()
  var playerModeItem: NSMenuItem!
  var sigterm: DispatchSourceSignal?
  let updater = Updater()

  var mutedForPause: NSObject?
  var savedVolume: Float = 0.5

  func restoreVolume() {
    if let c = mutedForPause { Route.setVolume(c, savedVolume) }
    mutedForPause = nil
  }

  func applicationDidFinishLaunching(_ note: Notification) {
    Route.install()
    // `kill` (and app updaters) send SIGTERM: quit properly so a paused speaker gets its volume back.
    signal(SIGTERM, SIG_IGN)
    sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigterm?.setEventHandler { NSApp.terminate(nil) }
    sigterm?.resume()
    let cfg = WKWebViewConfiguration()
    cfg.allowsAirPlayForMediaPlayback = true
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.websiteDataStore = .default() // keeps the Google sign-in between launches
    cfg.preferences.isElementFullscreenEnabled = true

    let uc = cfg.userContentController
    uc.addUserScript(WKUserScript(source: bundledScript("early"), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    uc.addUserScript(WKUserScript(source: bundledScript("page"), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    uc.add(self, name: "ytmAir")
    web = WKWebView(frame: .zero, configuration: cfg)
    web.customUserAgent = safariUA
    web.uiDelegate = self
    web.navigationDelegate = self
    web.allowsBackForwardNavigationGestures = true
    // Don't treat the page as hidden while another window or a full-screen switch covers it:
    // that upsets AirPlay playback (see early.js), and music is meant to play in the background.
    let occlusion = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
    if web.responds(to: occlusion) {
      typealias F = @convention(c) (AnyObject, Selector, Bool) -> Void
      unsafeBitCast(web.method(for: occlusion), to: F.self)(web, occlusion, false)
    }

    window = PlayerWindow(contentRect: dockedFrame(), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                      backing: .buffered, defer: false)
    window.title = "YouTube Music"
    window.titleVisibility = .hidden // kept for umark and the Window menu; the page shows the song
    // Not `contentView = web`: WebKit gives its AirPlay picker a position in window
    // coordinates, which a flipped content view (WKWebView is one) turns upside down, so the
    // picker for a button at the top opened at the bottom.
    let content = NSView(frame: NSRect(origin: .zero, size: window.contentLayoutRect.size))
    web.frame = content.bounds
    web.autoresizingMask = [.width, .height]
    content.addSubview(web)
    window.contentView = content
    window.initialFirstResponder = web
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.tabbingMode = .disallowed
    window.documentLink = { [unowned self] in
      now.videoId.isEmpty ? web.url?.absoluteString : musicLink(now.videoId, at: now.position)
    }
    updater.start()
    buildMenu()

    // Developer hook, off by default: `defaults write com.grynn.ytm-air Scripting -bool true`,
    // then `bin/ytm-air-eval 'js'` runs JavaScript in the page and prints the result.
    if UserDefaults.standard.bool(forKey: "Scripting") {
      DistributedNotificationCenter.default().addObserver(self, selector: #selector(evalRequest(_:)),
                                                          name: Notification.Name(appID + ".eval"), object: nil)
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
      let speaker = Route.airPlay
      web.evaluateJavaScript("window.ytmAirOnSpeaker = \(speaker != nil)") // see early.js
      guard mutedForPause == nil, let c = speaker else { return }
      savedVolume = Route.volume(c)
      Route.setVolume(c, 0)
      mutedForPause = c
    case "unmute":
      restoreVolume()
    case "volume":
      guard let c = Route.airPlay, let v = body["volume"] as? Double else { return }
      if mutedForPause != nil { savedVolume = Float(v) } else { Route.setVolume(c, Float(v)) }
    case "now":
      now = NowPlaying(videoId: body["videoId"] as? String ?? "", title: body["title"] as? String ?? "",
                       artist: body["artist"] as? String ?? "", time: body["time"] as? Double ?? 0,
                       paused: body["paused"] as? Bool ?? true, at: Date())
      let title = now.title.isEmpty ? "YouTube Music" : now.display
      if window.title != title { window.title = title }
    case "playerMode":
      playerModeItem.state = (body["on"] as? Bool ?? false) ? .on : .off
    case "fullScreen":
      window.toggleFullScreen(nil)
    case "leaveFullScreen":
      if window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
    case "menu":
      showContextMenu(body)
    default: break
    }
  }

  // Never leave the speaker muted behind us.
  func applicationWillTerminate(_ note: Notification) { restoreVolume() }

  // MARK: Right-click menu, built from what the page says was clicked

  func showContextMenu(_ b: [String: Any]) {
    func str(_ k: String) -> String { ((b[k] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
    func short(_ s: String) -> String { s.count > 40 ? String(s.prefix(38)) + "…" : s }
    let selection = str("selection"), text = str("text"), title = str("title"), artist = str("artist")
    let videoId = str("videoId"), isNow = b["now"] as? Bool ?? false
    let link = str("itemURL").isEmpty ? str("linkURL") : str("itemURL")
    let t = isNow ? now.position : 0

    let menu = NSMenu()
    var groups: [[NSMenuItem]] = []

    var copies: [NSMenuItem] = []
    var copied = Set<String>()
    func copyItem(_ label: String, _ value: String) {
      guard !value.isEmpty, copied.insert(value).inserted else { return }
      copies.append(ActionItem(label) { copy(value) })
    }
    copyItem("Copy", selection)
    copyItem("Copy “\(short(text))”", text)
    if !title.isEmpty { let full = artist.isEmpty ? title : "\(title) — \(artist)"; copyItem(artist.isEmpty ? "Copy Title" : "Copy Title and Artist", full) }
    groups.append(copies)

    var links: [NSMenuItem] = []
    if !videoId.isEmpty {
      links.append(ActionItem("Copy Link") { copy(musicLink(videoId)) })
      if t > 0 { links.append(ActionItem("Copy Link at \(clock(t))") { copy(musicLink(videoId, at: t)) }) }
    } else if !link.isEmpty {
      links.append(ActionItem("Copy Link") { copy(link) })
    }
    groups.append(links)

    var youtube: [NSMenuItem] = []
    if !videoId.isEmpty {
      youtube.append(ActionItem(t > 0 ? "Open on YouTube at \(clock(t))" : "Open on YouTube") {
        NSWorkspace.shared.open(URL(string: youTubeLink(videoId, at: t))!)
      })
    }
    let query = title.isEmpty ? (selection.isEmpty ? text : selection) : [title, artist].filter { !$0.isEmpty }.joined(separator: " ")
    if !query.isEmpty, var u = URLComponents(string: "https://www.youtube.com/results") {
      u.queryItems = [URLQueryItem(name: "search_query", value: query)]
      youtube.append(ActionItem("Search YouTube for “\(short(query))”") { NSWorkspace.shared.open(u.url!) })
    }
    groups.append(youtube)

    let inPlayer = b["playerMode"] as? Bool ?? false
    groups.append([
      ActionItem(inPlayer ? "Leave Player Mode" : "Player Mode") { [unowned self] in togglePlayerMode() },
      ActionItem("Back") { [unowned self] in web.goBack() },
      ActionItem("Reload") { [unowned self] in web.reload() },
    ])

    for g in groups where !g.isEmpty {
      if !menu.items.isEmpty { menu.addItem(.separator()) }
      g.forEach(menu.addItem)
    }
    let p = web.convert(window.mouseLocationOutsideOfEventStream, from: nil)
    menu.popUp(positioning: nil, at: p, in: web)

    func copy(_ s: String) {
      NSPasteboard.general.clearContents()
      NSPasteboard.general.setString(s, forType: .string)
    }
  }

  @objc func togglePlayerMode() {
    web.evaluateJavaScript("window.ytmAir && ytmAir.togglePlayerMode()")
  }

  /// Copies a link to the current song at the current second (⇧⌘C).
  @objc func copySongLink() {
    guard !now.videoId.isEmpty else { NSSound.beep(); return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(musicLink(now.videoId, at: now.position), forType: .string)
  }

  @objc func goHome() { web.load(URLRequest(url: home)) }

  @objc func evalRequest(_ note: Notification) {
    guard let js = note.object as? String else { return }
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent(appID)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let out = dir.appendingPathComponent("eval.out")
    let write: (String) -> Void = { try? $0.write(to: out, atomically: true, encoding: .utf8) }
    switch js {
    case "@dock": dock(); write("docked")
    case "@route": write(Route.describe())
    case "@now": write("title: \(window.title)\nnow: \(now)\ndocument: \(window.accessibilityDocument() ?? "nil")")
    case "@snap":
      web.takeSnapshot(with: nil) { img, err in
        guard let img, let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
        else { write("ERROR: \(String(describing: err))"); return }
        let f = dir.appendingPathComponent("snap.png")
        try? png.write(to: f)
        write(f.path)
      }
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
      updater.menuItem,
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
      .separator(),
      item("Copy Song Link at Current Time", #selector(copySongLink), "C", [.command, .shift], target: self),
    ])
    playerModeItem = item("Player Mode", #selector(togglePlayerMode), "P", [.command, .shift], target: self)
    sub("View", [
      playerModeItem,
      .separator(),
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
