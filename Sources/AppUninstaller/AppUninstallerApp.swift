import AppKit

@MainActor
@main
enum AppUninstallerMain {
  private static let appDelegate = AppDelegate()

  static func main() {
    let application = NSApplication.shared
    application.delegate = appDelegate
    application.setActivationPolicy(.regular)
    application.run()
  }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  private var mainWindowController: MainWindowController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    installMainMenu()

    let controller = MainWindowController()
    mainWindowController = controller
    controller.showWindow(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  private func installMainMenu() {
    let mainMenu = NSMenu()
    let appMenuItem = NSMenuItem()
    let appMenu = NSMenu(title: "AppSweep")

    appMenu.addItem(AppUpdater.shared.makeMenuItem())
    appMenu.addItem(.separator())

    appMenu.addItem(
      NSMenuItem(
        title: "退出 AppSweep",
        action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"
      )
    )

    appMenuItem.submenu = appMenu
    mainMenu.addItem(appMenuItem)
    NSApp.mainMenu = mainMenu
  }
}
