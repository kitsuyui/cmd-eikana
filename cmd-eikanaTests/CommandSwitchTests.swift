import Cocoa
import Testing

@testable import _英かな

private final class CommandDefaults: UserDefaults {
  var values: [String: Any] = [:]
  override func set(_ value: Any?, forKey key: String) { values[key] = value }
  override func string(forKey key: String) -> String? { values[key] as? String }
  override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
}

private final class CommandFixture {
  let defaults = CommandDefaults()
  var listen = true
  var allowed = false
  var safe = true
  var released = true
  var checks = 0
  var onCheck: () -> Void = {}
  var requests = 0
  var selections = 0
  var events: [CGEvent] = []
  var enabled = true
  var selectable = true
  var category = "TISCategoryKeyboardInputSource"
  var success = true

  func make(commandOnly: Bool = false) -> CommandSwitch {
    let services = CommandServices(
      listen: { self.listen },
      canPost: {
        self.checks += 1
        self.onCheck()
        return self.allowed
      },
      request: {
        self.requests += 1
        return false
      },
      safe: { self.safe }, released: { self.released },
      sources: {
        [
          InputChoice(
            id: "test.id", name: "Test", enabled: self.enabled,
            selectable: self.selectable,
            select: {
              self.selections += 1
              return self.success
            }, category: self.category)
        ]
      }, post: { self.events.append($0) })
    return CommandSwitch(defaults: defaults, services: services, commandOnly: commandOnly)
  }
}

extension CommandSwitch {
  @discardableResult
  fileprivate func handle(
    _ type: CGEventType, code: CGKeyCode = 0, flags: CGEventFlags = [],
    time: UInt64 = 0
  ) -> Bool {
    guard type == .flagsChanged else {
      cancel()
      return false
    }
    guard let side = observe(code: code, flags: flags, time: time) else { return false }
    return perform(side)
  }
}

private func press(
  _ commands: CommandSwitch, _ side: CommandSide = .left,
  _ extra: CGEventFlags = []
) {
  let flags = CGEventFlags(rawValue: side.mask).union(.maskCommand).union(extra)
  commands.handle(.flagsChanged, code: side.code, flags: flags, time: 10)
}

@discardableResult
private func releaseCommand(
  _ commands: CommandSwitch, _ side: CommandSide = .left,
  time: UInt64 = 20
) -> Bool {
  commands.handle(.flagsChanged, code: side.code, time: time)
}

struct CommandSwitchTests {
  @Test func directSetupIsValidatedAsAPair() {
    let f = CommandFixture()
    let commands = f.make(commandOnly: true)
    #expect(commands.reduced)
    #expect(!commands.configureDirect(left: "test.id", right: "missing"))
    #expect(commands.action(.left) == nil)
    #expect(commands.action(.right) == nil)
    #expect(!commands.configureDirect(left: "kana", right: "test.id"))
    #expect(commands.configureDirect(left: "test.id", right: "test.id"))
    let restored = f.make(commandOnly: true)
    #expect(restored.action(.left) == .source("test.id"))
    #expect(restored.action(.right) == .source("test.id"))
    #expect(f.checks == 0 && f.requests == 0 && f.events.isEmpty && f.selections == 0)
  }

  @Test func paletteCannotBecomeAnInputSource() {
    let f = CommandFixture()
    let commands = f.make(commandOnly: true)
    f.category = "TISCategoryPaletteInputSource"
    #expect(commands.choices.isEmpty)
    #expect(!commands.configureDirect(left: "test.id", right: "test.id"))
    commands.choose(.source("test.id"), for: .left) { false }
    press(commands)
    #expect(!releaseCommand(commands))
    #expect(f.selections == 0 && f.checks == 0 && f.events.isEmpty)
  }

  @Test func damagedActionsNeverSendOrPrompt() {
    let f = CommandFixture()
    let commands = f.make(commandOnly: true)
    f.allowed = true
    for bad in ["", "source:", "send:104", "KANA", "unknown"] {
      f.defaults.set(bad, forKey: "leftCommandAction")
      press(commands)
      #expect(!releaseCommand(commands))
    }
    #expect(f.events.isEmpty && f.checks == 0 && f.requests == 0 && f.selections == 0)
  }

  @MainActor @Test func commandOnlyMenuNeverOffersRemapping() throws {
    let f = CommandFixture()
    let c = f.make(commandOnly: true)
    let controller = CommandMenu(c, changeMode: nil, check: {})
    let menu = controller.menu
    controller.menuNeedsUpdate(menu)
    let left = try #require(menu.items.first?.submenu)
    let right = try #require(menu.items.dropFirst().first?.submenu)
    #expect(menu.items.filter { $0.submenu != nil }.count == 2)
    #expect(menu.items.last?.action == #selector(NSApplication.terminate(_:)))
    #expect(f.checks == 0 && f.requests == 0)
    f.allowed = true
    for sub in [left, right] {
      #expect(sub.items.contains { $0.title == commandText("Send Kana Key", "かなキーを送信") })
      #expect(sub.items.contains { $0.title == commandText("Send Eisu Key", "英数キーを送信") })
    }
    left.performActionForItem(
      at: left.indexOfItem(withTitle: commandText("Send Eisu Key", "英数キーを送信")))
    right.performActionForItem(
      at: right.indexOfItem(withTitle: commandText("Send Kana Key", "かなキーを送信")))
    #expect(c.action(.left) == .send(.eisu))
    #expect(c.action(.right) == .send(.kana))
    #expect(f.events.isEmpty && f.requests == 0)
    #expect(c.configureDirect(left: "test.id", right: "test.id"))
    let checks = f.checks
    controller.menuNeedsUpdate(menu)
    press(c)
    #expect(releaseCommand(c))
    #expect(f.checks == checks && f.requests == 0 && f.events.isEmpty)
  }

  @Test func directAndRetry() {
    let f = CommandFixture()
    let c = f.make()
    #expect(!c.reduced)
    c.setReduced(true)
    for side in CommandSide.allCases {
      c.choose(.source("test.id"), for: side) { false }
    }
    let restored = f.make()
    let monitor = CommandMonitor(restored)
    var options: [CGEventTapOptions] = []
    f.listen = false
    #expect(
      !monitor.check {
        options.append($0)
        return true
      })
    #expect(options.isEmpty)
    f.listen = true
    #expect(
      monitor.check {
        options.append($0)
        return true
      })
    #expect(options == [.listenOnly])
    for side in CommandSide.allCases {
      press(restored, side)
      #expect(releaseCommand(restored, side))
    }
    f.enabled = false
    #expect(restored.choices.isEmpty)
    press(restored)
    #expect(!releaseCommand(restored))
    f.enabled = true
    f.selectable = false
    press(restored)
    #expect(!releaseCommand(restored))
    #expect(f.selections == 2)
    f.selectable = true
    f.success = false
    press(restored)
    #expect(!releaseCommand(restored))
    #expect(f.selections == 3)
    #expect(f.checks == 0 && f.requests == 0 && f.events.isEmpty)
    restored.setReduced(false)
    press(restored)
    #expect(!releaseCommand(restored))
    #expect(!f.make().reduced)
  }

  @Test func changesDuringPermissionCheckCancelPosting() {
    let f = CommandFixture()
    let commands = f.make(commandOnly: true)
    f.allowed = true
    commands.choose(.send(.kana), for: .right) { false }
    f.onCheck = { [weak f] in f?.safe = false }
    press(commands, .right)
    #expect(!releaseCommand(commands, .right))
    #expect(f.events.isEmpty && f.requests == 0)
  }

  @Test func missingDeviceBitsAndMismatchedSides() {
    let f = CommandFixture()
    let commands = f.make(commandOnly: true)
    commands.choose(.source("test.id"), for: .left) { false }
    commands.handle(.flagsChanged, code: CommandSide.left.code, flags: .maskCommand, time: 1)
    #expect(releaseCommand(commands))
    press(commands, .left)
    #expect(!releaseCommand(commands, .right))
    press(commands, .left)
    #expect(!releaseCommand(commands, time: 10))
    #expect(f.selections == 1 && f.checks == 0)
  }

  @Test func permissionAndPairs() {
    let f = CommandFixture()
    let c = f.make()
    c.setReduced(true)
    c.choose(.source("test.id"), for: .right) { false }
    c.choose(.send(.kana), for: .left) { false }
    #expect(c.action(.left) == nil && f.requests == 0)
    c.choose(.send(.kana), for: .left) { true }
    let restored = f.make()
    #expect(restored.action(.left) == .send(.kana))
    restored.choose(.send(.eisu), for: .left) { true }
    for _ in 0..<3 {
      press(restored)
      #expect(!releaseCommand(restored))
    }
    press(restored, .right)
    #expect(releaseCommand(restored, .right))
    #expect(f.requests == 1 && f.events.isEmpty && f.selections == 1)
    f.allowed = true
    for key in [JapaneseKey.eisu, .kana] {
      restored.choose(.send(key), for: .left) { false }
      press(restored)
      #expect(releaseCommand(restored))
      #expect(f.events.map { $0.type } == [.keyDown, .keyUp])
      for event in f.events {
        #expect(event.flags.isEmpty)
        #expect(event.getIntegerValueField(.keyboardEventKeycode) == (key == .eisu ? 102 : 104))
      }
      f.events.removeAll()
    }
    press(restored)
    f.allowed = false
    #expect(!releaseCommand(restored))
    #expect(f.requests == 1 && f.events.isEmpty)
  }

  @MainActor @Test func monitorRecovery() throws {
    for type in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput, .keyDown, .scrollWheel]
    {
      let disabled = type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
      let f = CommandFixture()
      let c = f.make()
      c.setReduced(true)
      c.choose(.source("test.id"), for: .left) { false }
      let monitor = CommandMonitor(c)
      monitor.enqueue = { $0.perform() }
      defer { monitor.stop() }
      let side = CommandSide.left
      let event = try #require(
        CGEvent(keyboardEventSource: nil, virtualKey: side.code, keyDown: true))
      event.type = .flagsChanged
      var reenables = 0
      func transition(_ down: Bool) {
        event.flags = down ? CGEventFlags(rawValue: side.mask).union(.maskCommand) : []
        event.timestamp += 1
        monitor.receive(.flagsChanged, event) { reenables += 1 }
      }

      transition(true)
      let timer = try #require(monitor.safetyTimer)
      #expect(c.pending && timer.isValid)
      monitor.receive(type, event) {
        #expect(!c.pending && !timer.isValid)
        reenables += 1
      }
      #expect(!c.pending && !timer.isValid && monitor.safetyTimer == nil)
      #expect(reenables == (disabled ? 1 : 0))
      transition(false)
      #expect(f.selections == 0)
      if type == .keyDown { monitor.receive(.keyUp, event) {} }
      transition(true)
      transition(false)
      #expect(f.selections == 1)
      #expect(reenables == (disabled ? 1 : 0))

      // If the release was lost during an outage, the next tap must still work.
      // An ordinary chord must instead ignore a duplicate down until release.
      transition(true)
      monitor.receive(type, event) { reenables += 1 }
      transition(true)
      transition(false)
      #expect(f.selections == (disabled ? 2 : 1))
      #expect(reenables == (disabled ? 2 : 0))
      #expect(f.checks == 0 && f.requests == 0 && f.events.isEmpty)
    }
  }

  @MainActor @Test func nextInputAndHeldKeysCancelQueuedSwitches() throws {
    let f = CommandFixture()
    let c = f.make(commandOnly: true)
    c.choose(.source("test.id"), for: .left) { false }
    let monitor = CommandMonitor(c)
    defer { monitor.stop() }
    var queued: [DispatchWorkItem] = []
    monitor.enqueue = { queued.append($0) }
    let event = try #require(
      CGEvent(keyboardEventSource: nil, virtualKey: CommandSide.left.code, keyDown: true))
    event.type = .flagsChanged
    func tap() {
      event.timestamp += 1_000_000
      event.flags = CGEventFlags(rawValue: CommandSide.left.mask).union(.maskCommand)
      monitor.receive(.flagsChanged, event) {}
      event.timestamp += 1_000_000
      event.flags = []
      monitor.receive(.flagsChanged, event) {}
    }
    tap()
    let late = try #require(queued.first)
    monitor.receive(.keyDown, event) {}
    #expect(late.isCancelled)
    late.perform()
    tap()
    #expect(queued.count == 1 && f.selections == 0)
    monitor.receive(.keyUp, event) {}
    tap()
    #expect(queued.count == 2)
    queued.last?.perform()
    #expect(f.selections == 1)
    f.listen = false
    var retries = 0
    monitor.receive(.tapDisabledByTimeout, event) { retries += 1 }
    #expect(retries == 0)
  }

  @Test func interruptions() {
    let f = CommandFixture()
    let c = f.make()
    c.setReduced(true)
    f.allowed = true
    for side in CommandSide.allCases { c.choose(.send(.kana), for: side) { false } }
    for type in [
      CGEventType.keyDown, .keyUp, .leftMouseDown, .mouseMoved, .scrollWheel,
      .otherMouseDragged, .tapDisabledByTimeout, .tapDisabledByUserInput,
      CGEventType(rawValue: 14)!,
    ] {
      press(c)
      c.handle(type)
      releaseCommand(c)
    }
    for flag in [
      CGEventFlags.maskShift, .maskControl, .maskAlternate, .maskSecondaryFn,
      .maskAlphaShift, .maskHelp, .maskNumericPad,
    ] {
      press(c, .left, flag)
      releaseCommand(c)
      press(c)
      c.handle(.flagsChanged, code: 63, flags: flag.union(.maskCommand))
      releaseCommand(c)
    }
    for remaining in CommandSide.allCases {
      press(c)
      press(c, .right, CGEventFlags(rawValue: CommandSide.left.mask))
      c.handle(
        .flagsChanged, code: remaining == .left ? 54 : 55,
        flags: CGEventFlags(rawValue: remaining.mask).union(.maskCommand))
      releaseCommand(c, remaining)
    }
    press(c)
    releaseCommand(c, time: 1_000_000_011)
    press(c)
    f.safe = false
    releaseCommand(c)
    f.safe = true
    press(c)
    f.released = false
    releaseCommand(c)
    f.released = true
    press(c)
    f.listen = false
    releaseCommand(c)
    #expect(f.events.isEmpty)
    f.listen = true
    press(c)
    #expect(releaseCommand(c))
  }

  @MainActor @Test func menuPreservesOtherSide() {
    let f = CommandFixture()
    let c = f.make()
    let controller = CommandMenu(c, changeMode: c.setReduced, check: {})
    let menu = controller.menu
    controller.menuNeedsUpdate(menu)
    func invoke(_ item: NSMenuItem?) {
      guard let item, let selector = item.action else { return }
      _ = (item.target as? NSObject)?.perform(selector, with: item)
    }
    invoke(menu.items.last)
    guard c.reduced else {
      Issue.record("Mode action did not run")
      return
    }
    c.choose(.source("missing"), for: .right) { false }
    controller.menuNeedsUpdate(menu)
    invoke(menu.items[3].submenu?.items.first)
    #expect(c.action(.left) == .source("test.id"))
    #expect(c.action(.right) == .source("missing"))
    #expect(menu.items[4].submenu?.items.first?.isEnabled == false)
    #expect(f.checks == 0 && f.requests == 0)
  }
}
