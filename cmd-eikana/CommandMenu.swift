import Cocoa

func commandText(_ english: String, _ japanese: String) -> String {
  Bundle.main.preferredLocalizations.first == "ja" ? japanese : english
}

final class CommandMenu: NSObject, NSMenuDelegate {
  let commands: CommandSwitch
  let changeMode: ((Bool) -> Void)?
  let check: () -> Void
  let menu = NSMenu(title: commandText("Command Key Settings", "⌘キー設定"))

  init(
    _ commands: CommandSwitch, changeMode: ((Bool) -> Void)?,
    check: @escaping () -> Void
  ) {
    self.commands = commands
    self.changeMode = changeMode
    self.check = check
    super.init()
    menu.delegate = self
  }

  private func item(_ menu: NSMenu, _ title: String, _ selector: Selector?, on: Bool = false)
    -> NSMenuItem
  {
    let item = menu.addItem(withTitle: title, action: selector, keyEquivalent: "")
    item.target = self
    item.state = on ? .on : .off
    return item
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    if changeMode != nil {
      item(
        menu, commandText("Compatibility (Key Remapping)", "互換モード（キーリマップ）"),
        #selector(mode(_:)), on: !commands.reduced
      ).tag = 0
      item(
        menu, commandText("Reduced Permissions", "省権限モード"),
        #selector(mode(_:)), on: commands.reduced
      ).tag = 1
      guard commands.reduced else { return }
      menu.addItem(.separator())
    }
    let sources = commands.choices
    let names = Dictionary(grouping: sources, by: \.name)
    var usesPosting = false
    for side in CommandSide.allCases {
      let title =
        side == .left ? commandText("Left Command", "左⌘") : commandText("Right Command", "右⌘")
      let submenu = NSMenu(title: title)
      let parent = item(menu, title, nil)
      parent.submenu = submenu
      let current = commands.action(side)
      if case .send = current { usesPosting = true }
      func add(_ title: String, _ action: CommandAction) {
        let entry = item(submenu, title, #selector(selectAction(_:)), on: current == action)
        entry.representedObject = [side.rawValue, action.value]
        if current == action { parent.title += "   " + title }
      }
      if case .source(let id) = current, !sources.contains(where: { $0.id == id }) {
        item(submenu, commandText("Unavailable", "利用不可") + " — " + id, nil, on: true).isEnabled =
          false
      }
      for source in sources {
        let label = names[source.name]?.count == 1 ? source.name : source.name + " — " + source.id
        add(label, .source(source.id))
      }
      submenu.addItem(.separator())
      add(commandText("Send Eisu Key", "英数キーを送信"), .send(.eisu))
      add(commandText("Send Kana Key", "かなキーを送信"), .send(.kana))
    }
    menu.addItem(.separator())
    if usesPosting && !commands.services.canPost() {
      item(
        menu, commandText("Key sending needs permission…", "キー送信の許可が必要です…"),
        #selector(openPostingSettings)
      ).target = self
    }
    item(menu, commandText("Check Input Monitoring", "入力監視を再確認"), #selector(recheck)).target = self
    if changeMode == nil {
      menu.addItem(.separator())
      menu.addItem(
        withTitle: commandText("Quit", "終了"), action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q")
    }
  }

  @objc private func mode(_ sender: NSMenuItem) {
    guard let changeMode else { return }
    let reduced = sender.tag == 1
    guard reduced != commands.reduced else { return }
    if !reduced {
      let alert = NSAlert()
      alert.messageText = commandText("Enable key remapping?", "キーリマップを有効にしますか？")
      alert.informativeText = commandText(
        "This mode requests Accessibility and Input Monitoring.",
        "アクセシビリティと入力監視の許可を求めます。")
      alert.addButton(withTitle: commandText("Continue", "続ける"))
      alert.addButton(withTitle: commandText("Cancel", "キャンセル"))
      guard alert.runModal() == .alertFirstButtonReturn else { return }
    }
    changeMode(reduced)
  }

  @objc private func openPostingSettings() {
    let alert = NSAlert()
    alert.messageText = commandText("Key sending is disabled", "キー送信は無効です")
    alert.informativeText = commandText(
      "In Privacy & Security, check System & App Protection Override on macOS 27.3 or later, or Accessibility on earlier versions. Reopen the menu to check again. You can switch directly without granting this access.",
      "「プライバシーとセキュリティ」で、macOS 27.3 以降では「システムとアプリの保護の上書き」、それ以前では「アクセシビリティ」を確認してください。メニューを開き直すと再確認できます。追加の許可なしで入力ソースを直接指定することもできます。"
    )
    alert.addButton(withTitle: commandText("Open System Settings", "システム設定を開く"))
    alert.addButton(withTitle: commandText("Cancel", "キャンセル"))
    if alert.runModal() == .alertFirstButtonReturn,
      let url = URL(string: "x-apple.systempreferences:com.apple.preference.security")
    {
      NSWorkspace.shared.open(url)
    }
  }

  @objc private func recheck() { check() }

  @objc private func selectAction(_ sender: NSMenuItem) {
    guard let data = sender.representedObject as? [String], data.count == 2,
      let side = CommandSide(rawValue: data[0]), let action = CommandAction(data[1])
    else { return }
    commands.choose(action, for: side) {
      let alert = NSAlert()
      alert.messageText = commandText("Allow key posting?", "キー送信を許可しますか？")
      alert.informativeText = commandText(
        "Eisu and Kana need additional permission. On macOS 27.3 or later, this may be part of System & App Protection Override. After the first request, enable it in System Settings. Direct selection still works without it.",
        "英数・かなキーの送信には追加の許可が必要です。macOS 27.3以降では「システムとアプリの保護の上書き」に含まれる場合があります。初回のリクエスト後はシステム設定で許可してください。直接指定は許可なしで使えます。"
      )
      alert.addButton(withTitle: commandText("Continue", "続ける"))
      alert.addButton(withTitle: commandText("Cancel", "キャンセル"))
      return alert.runModal() == .alertFirstButtonReturn
    }
  }

  static func guide(retry: () -> Bool) {
    if #available(macOS 14, *) { NSApp.activate() }
    let alert = NSAlert()
    alert.messageText = commandText("Input Monitoring unavailable", "入力監視を開始できません")
    alert.informativeText = commandText(
      "Allow this app in Privacy & Security → Input Monitoring. If missing, add it with +. Choose Quit & Reopen if prompted, or check again from the ⌘ menu.",
      "「プライバシーとセキュリティ」→「入力監視」でこのアプリを許可してください。一覧になければ「＋」で追加します。「終了して再度開く」が表示されたら選ぶか、⌘ メニューから再確認してください。"
    )
    alert.addButton(withTitle: commandText("Open System Settings", "システム設定を開く"))
    alert.informativeText += "\n\n" + Bundle.main.bundlePath
    alert.addButton(withTitle: commandText("Check Again", "再確認"))
    alert.addButton(withTitle: commandText("Later", "あとで"))
    while true {
      switch alert.runModal() {
      case .alertFirstButtonReturn:
        if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
        if let url = URL(
          string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        {
          NSWorkspace.shared.open(url)
        }
        return
      case .alertSecondButtonReturn:
        if retry() { return }
      default: return
      }
    }
  }
}
