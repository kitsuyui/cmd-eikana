//
//  AppDelegate.swift
//  ⌘英かな
//
//  MIT License
//  Copyright (c) 2016 iMasanari
//

import Cocoa

var statusItem = NSStatusBar.system.statusItem(withLength: CGFloat(NSStatusItem.variableLength))
var loginItem = NSMenuItem()

@main
class AppDelegate: NSObject, NSApplicationDelegate {

  var windowController: NSWindowController?
  var preferenceWindowController: PreferenceWindowController!
  private lazy var keyEvent = KeyEvent()
  private lazy var commands = CommandSwitch(defaults: .standard, services: .system {
    guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return true }
    return exclusionAppsDict[id] != nil
  })
  private lazy var monitor = CommandMonitor(commands)
  private lazy var commandMenu = CommandMenu(commands, changeMode: { [weak self] reduced in
    guard let self else { return }
    if self.commands.reduced {
      self.monitor.stop()
      NSWorkspace.shared.notificationCenter.removeObserver(
        self, name: NSWorkspace.didActivateApplicationNotification, object: nil)
    } else {
      self.keyEvent.stop()
    }
    activeKeyTextField?.blur()
    self.preferenceWindowController.close()
    self.commands.setReduced(reduced)
    self.startMode()
  }, check: { [weak self] in self?.checkMonitoring() })

  private func checkMonitoring() {
    if !monitor.start() { CommandMenu.guide(retry: monitor.start) }
  }

  // Keep the exclusion editor populated independently of the remapping engine.
  @objc private func frontmostChanged(_ notification: Notification) {
    rememberFrontmostApp()
  }

  private func rememberFrontmostApp() {
    guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
          let id = app.bundleIdentifier, let ownID = Bundle.main.bundleIdentifier else { return }
    activeAppsList = ActiveAppTracker.update(
      recentApps: activeAppsList, activatedName: name, activatedId: id,
      selfBundleId: ownID, exclusionAppsDict: exclusionAppsDict).recentApps
  }

  private func startMode() {
    if !commands.reduced { loadMappings(.standard) }
    preferenceWindowController = PreferenceWindowController.getInstance()
    if commands.reduced {
      if let tabs = preferenceWindowController.contentViewController as? NSTabViewController,
         let remap = tabs.tabViewItems.first(where: { $0.viewController is ShortcutsController }) {
        tabs.removeTabViewItem(remap)
      }
      rememberFrontmostApp()
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(frontmostChanged(_:)),
        name: NSWorkspace.didActivateApplicationNotification, object: nil)
      checkMonitoring()
    } else {
      keyEvent.start()
    }
  }

  func applicationDidFinishLaunching(_ aNotification: Notification) {
    // Insert code here to initialize your application

    ////////////////////////////
    // 保存データの読み込み
    ////////////////////////////

    let userDefaults = UserDefaults.standard

    let testing = StartupSettings.isRunningAsTestHost(environment: ProcessInfo.processInfo.environment)
    if !testing {
      prepareLaunchAtStartupOnLaunch(
        defaults: userDefaults,
        currentVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
    }

    // 除外アプリ設定
    exclusionAppsList = StartupSettings.exclusionApps(
      from: userDefaults.object(forKey: "exclusionApps"))
    exclusionAppsDict = StartupSettings.exclusionAppsDict(exclusionAppsList)

    ////////////////////////////
    // UIの初期化
    ////////////////////////////

    let menu = NSMenu()
    statusItem.button?.title = "⌘"
    statusItem.menu = menu
    // 「メニューバーにアイコンを表示」の保存値を起動時に反映する（設定画面と同じく、未設定なら表示）
    if !testing {
      statusItem.isVisible = (userDefaults.object(forKey: "showIcon") as? Int ?? 1) == 1
    }

    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"

    menu.addItem(
      withTitle: "About ⌘英かな \(version)", action: #selector(AppDelegate.open(_:)), keyEquivalent: ""
    )
    menu.addItem(
      withTitle: "Preferences...", action: #selector(AppDelegate.openPreferencesSerector(_:)),
      keyEquivalent: "")
    let settings = menu.addItem(withTitle: commandMenu.menu.title, action: nil, keyEquivalent: "")
    if !testing { settings.submenu = commandMenu.menu }
    menu.addItem(NSMenuItem.separator())
    menu.addItem(
      withTitle: "Restart", action: #selector(AppDelegate.restart(_:)), keyEquivalent: "")
    menu.addItem(withTitle: "Quit", action: #selector(AppDelegate.quit(_:)), keyEquivalent: "")

    if testing {
      // Screen tests need the storyboard, but no live menu actions or startup writes.
      preferenceWindowController = PreferenceWindowController.getInstance()
      return
    }
    startMode()
  }

  private func loadMappings(_ userDefaults: UserDefaults) {
    // Migrate legacy mappings only when entering the remapping mode.
    let mappings = StartupSettings.mappings(
      saved: userDefaults.object(forKey: "mappings"),
      oneShotModifiers: userDefaults.object(forKey: "oneShotModifiers"))
    keyMappingList = mappings.list

    switch mappings.source {
    case .saved:
      break
    case .migratedFromOneShotModifiers:
      userDefaults.removeObject(forKey: "oneShotModifiers")
      saveKeyMappings()
    case .defaults:
      saveKeyMappings()
    }

    keyMappingListToShortcutList()
  }

  func applicationDidResignActive(_ notification: Notification) {
    activeKeyTextField?.blur()
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    preferenceWindowController?.showAndActivate(self)
    return false
  }

  // 保存されたUserDefaultを全削除する。
  func resetUserDefault() {
    guard let appDomain = Bundle.main.bundleIdentifier else { return }
    UserDefaults.standard.removePersistentDomain(forName: appDomain)
  }

  @IBAction func open(_ sender: NSButton) {
    if let checkURL = URL(string: "https://github.com/kitsuyui/cmd-eikana") {
      if NSWorkspace.shared.open(checkURL) {
        print("url successfully opened")
      }
    } else {
      print("invalid url")
    }
  }
  @IBAction func openPreferencesSerector(_ sender: NSButton) {
    preferenceWindowController?.showAndActivate(self)
  }

  @IBAction func restart(_ sender: NSButton) {
    let url = URL(fileURLWithPath: Bundle.main.resourcePath!)
    let path = url.deletingLastPathComponent().deletingLastPathComponent().absoluteString
    let task = Process()
    task.launchPath = "/usr/bin/open"
    task.arguments = [path]
    task.launch()
    NSApplication.shared.terminate(self)
  }

  @IBAction func quit(_ sender: NSButton) {
    NSApplication.shared.terminate(self)
  }
}
