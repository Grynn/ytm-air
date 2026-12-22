// Automatic updates with Sparkle, from the appcast.xml attached to the latest GitHub release.
// An update downloads in the background and installs when the app quits. YTM Air never restarts
// on its own: that would stop the music and drop the AirPlay speaker, which only a click can pick.
import AppKit
import Sparkle

final class Updater: NSObject, SPUUpdaterDelegate, NSMenuItemValidation {
  private var controller: SPUStandardUpdaterController?
  private var installNow: (() -> Void)?
  let menuItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkOrInstall), keyEquivalent: "")

  func start() {
    menuItem.target = self
    let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
    do { try c.updater.start() } catch {
      NSLog("YTM Air: updates are off: \(error.localizedDescription)")
      return
    }
    controller = c
    // Sparkle checks on its own schedule (Info.plist); also look at every launch.
    if c.updater.automaticallyChecksForUpdates { c.updater.checkForUpdatesInBackground() }
  }

  @objc func checkOrInstall() {
    if let installNow { installNow() } else { controller?.checkForUpdates(nil) }
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    installNow != nil || controller?.updater.canCheckForUpdates == true
  }

  // Downloaded and waiting for quit. Keep Sparkle's block so the menu can offer it sooner.
  func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
               immediateInstallationBlock handler: @escaping () -> Void) -> Bool {
    installNow = handler
    menuItem.title = "Restart to Update to \(item.displayVersionString)"
    return true
  }
}
