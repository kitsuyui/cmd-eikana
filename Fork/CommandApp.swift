import AppKit

/// The distribution builds only the shared Command menu and passive monitor.
@main
@MainActor
final class CommandApp: NSObject, NSApplicationDelegate {
  private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let commands = CommandSwitch(defaults: .standard, services: .system(), commandOnly: true)
  private lazy var monitor = CommandMonitor(commands)
  private lazy var settings = CommandMenu(commands, changeMode: nil) { [weak self] in
    self?.check()
  }

  static func main() {
    // Do not allow launch arguments to override the saved actions.
    UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.first == "--configure-direct" || arguments.first == "--check-sources" {
      // Never start the monitor or post events from the command line.
      let commands = CommandSwitch(defaults: .standard, services: .system(), commandOnly: true)
      if arguments.first == "--configure-direct" {
        guard arguments.count == 3,
          commands.configureDirect(left: arguments[1], right: arguments[2])
        else { exit(1) }
      }
      let choices = commands.choices
      for side in CommandSide.allCases {
        print(side.rawValue, commands.action(side)?.value ?? "unset")
      }
      for source in choices { print("available", source.id, source.name) }
      return
    }

    let app = NSApplication.shared
    let delegate = CommandApp()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    status.button?.toolTip = "⌘英かな (kitsuyui)"
    status.menu = settings.menu
    DispatchQueue.main.async { self.check() }
  }

  private func start() -> Bool {
    let running = monitor.start()
    status.button?.title = running ? "⌘⇄" : "⌘!"
    return running
  }

  private func check() {
    if !start() { CommandMenu.guide(retry: start) }
  }

  func applicationWillTerminate(_ notification: Notification) {
    monitor.stop()
  }
}
