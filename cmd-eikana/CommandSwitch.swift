import Carbon
import Cocoa

enum CommandSide: String, CaseIterable {
  case left, right

  var code: CGKeyCode { CGKeyCode(self == .left ? kVK_Command : kVK_RightCommand) }
  var mask: UInt64 { UInt64(self == .left ? NX_DEVICELCMDKEYMASK : NX_DEVICERCMDKEYMASK) }
}

enum JapaneseKey: String {
  case eisu, kana

  var code: CGKeyCode { CGKeyCode(self == .eisu ? kVK_JIS_Eisu : kVK_JIS_Kana) }

  func postPair(allowed: () -> Bool, post: (CGEvent) -> Void) -> Bool {
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true),
      let up = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
    else { return false }
    down.flags = []
    up.flags = []
    guard allowed() else { return false }
    post(down)
    post(up)
    return true
  }
}

enum CommandAction: Equatable {
  case source(String)
  case send(JapaneseKey)

  init?(_ value: String?) {
    guard let value else { return nil }
    if let key = JapaneseKey(rawValue: value) {
      self = .send(key)
    } else if value.hasPrefix("source:"), value.count > 7 {
      self = .source(String(value.dropFirst(7)))
    } else {
      return nil
    }
  }

  var value: String {
    switch self {
    case .source(let id): return "source:" + id
    case .send(let key): return key.rawValue
    }
  }
}

struct InputChoice {
  let id: String
  let name: String
  let enabled: Bool
  let selectable: Bool
  let select: () -> Bool
  var category: String = kTISCategoryKeyboardInputSource as String

  var isUsable: Bool {
    enabled && selectable && !id.isEmpty && category == kTISCategoryKeyboardInputSource as String
  }

  static func list() -> [InputChoice] {
    let filter =
      [
        kTISPropertyInputSourceIsEnabled as String: true,
        kTISPropertyInputSourceIsSelectCapable as String: true,
      ] as CFDictionary
    guard
      let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue()
        as? [TISInputSource]
    else { return [] }
    return sources.compactMap { source in
      func property(_ key: CFString) -> AnyObject? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(pointer).takeUnretainedValue()
      }
      guard let id = property(kTISPropertyInputSourceID) as? String else { return nil }
      return InputChoice(
        id: id, name: property(kTISPropertyLocalizedName) as? String ?? id,
        enabled: property(kTISPropertyInputSourceIsEnabled) as? Bool == true,
        selectable: property(kTISPropertyInputSourceIsSelectCapable) as? Bool == true,
        select: { TISSelectInputSource(source) == noErr },
        category: property(kTISPropertyInputSourceCategory) as? String ?? "")
    }
  }
}

struct CommandTap {
  static let modifiers: CGEventFlags = [
    .maskShift, .maskControl, .maskAlternate, .maskAlphaShift, .maskSecondaryFn,
    .maskHelp, .maskNumericPad,
  ]
  private var candidate: (CommandSide, UInt64)?
  private var held = false
  var pending: Bool { candidate != nil }

  mutating func cancel() { candidate = nil }

  mutating func flags(_ code: CGKeyCode, _ flags: CGEventFlags, _ time: UInt64) -> CommandSide? {
    let previous = candidate
    candidate = nil
    let devices = flags.rawValue & (CommandSide.left.mask | CommandSide.right.mask)
    let wasHeld = held
    held = devices != 0 || flags.contains(.maskCommand)
    guard flags.intersection(Self.modifiers).isEmpty,
      let side = CommandSide.allCases.first(where: { $0.code == code })
    else { return nil }
    if held {
      if !wasHeld && (devices == 0 || devices == side.mask) && flags.contains(.maskCommand) {
        candidate = (side, time)
      }
      return nil
    }
    guard let (pressed, start) = previous, pressed == side,
      time > start, time - start <= 500_000_000
    else { return nil }
    return side
  }
}

struct CommandServices {
  var listen: () -> Bool
  var canPost: () -> Bool
  var request: () -> Bool
  var safe: () -> Bool
  var released: () -> Bool
  var sources: () -> [InputChoice]
  var post: (CGEvent) -> Void

  static func system(isExcluded: @escaping () -> Bool = { false }) -> Self {
    Self(
      listen: CGPreflightListenEventAccess, canPost: CGPreflightPostEventAccess,
      request: CGRequestPostEventAccess,
      safe: {
        !IsSecureEventInputEnabled() && NSEvent.pressedMouseButtons == 0 && !isExcluded()
      },
      released: {
        CGEventSource.flagsState(.combinedSessionState)
          .intersection(CommandTap.modifiers.union(.maskCommand)).isEmpty
      },
      sources: InputChoice.list, post: { $0.post(tap: .cghidEventTap) })
  }
}

final class CommandSwitch {
  private let defaults: UserDefaults
  let services: CommandServices
  private var tap = CommandTap()
  private var requested: Bool
  private(set) var reduced: Bool

  init(defaults: UserDefaults, services: CommandServices, commandOnly: Bool = false) {
    self.defaults = defaults
    self.services = services
    reduced = commandOnly || defaults.string(forKey: "commandMode") == "reduced"
    requested = defaults.bool(forKey: "commandPostRequested")
  }

  /// Validate both destinations before changing either. Key sending is UI-only.
  func configureDirect(left: String, right: String) -> Bool {
    let ids = Set(choices.map(\.id))
    guard reduced, ids.contains(left), ids.contains(right) else { return false }
    choose(.source(left), for: .left) { false }
    choose(.source(right), for: .right) { false }
    return true
  }

  func setReduced(_ value: Bool) {
    tap = CommandTap()
    reduced = value
    defaults.set(value ? "reduced" : "compatibility", forKey: "commandMode")
  }

  func action(_ side: CommandSide) -> CommandAction? {
    CommandAction(defaults.string(forKey: side.rawValue + "CommandAction"))
  }

  var choices: [InputChoice] {
    var seen = Set<String>()
    return services.sources().filter { $0.isUsable && seen.insert($0.id).inserted }
  }

  func choose(_ action: CommandAction, for side: CommandSide, confirm: () -> Bool) {
    guard reduced else { return }
    tap.cancel()
    if case .send = action, !services.canPost() {
      guard confirm() else { return }
      if !requested {
        requested = true
        defaults.set(true, forKey: "commandPostRequested")
        _ = services.request()
      }
    }
    defaults.set(action.value, forKey: side.rawValue + "CommandAction")
  }

  var pending: Bool { tap.pending }
  func cancel(interrupted: Bool = false) {
    // A disabled tap can miss the release. Ordinary chords still need held state.
    if interrupted { tap = CommandTap() } else { tap.cancel() }
  }

  func observe(code: CGKeyCode, flags: CGEventFlags, time: UInt64) -> CommandSide? {
    guard reduced else { return nil }
    let completed = tap.flags(code, flags, time)
    guard services.safe() else {
      cancel()
      return nil
    }
    return completed
  }

  @discardableResult
  func perform(_ side: CommandSide) -> Bool {
    guard reduced, let action = action(side) else { return false }
    func ready() -> Bool { reduced && services.listen() && services.released() && services.safe() }
    switch action {
    case .source(let id):
      guard let choice = choices.first(where: { $0.id == id }), ready() else { return false }
      return choice.select()
    case .send(let key):
      // A permission check may block while a new modifier or secure field becomes active.
      guard ready(), services.canPost() else { return false }
      return key.postPair(allowed: ready, post: services.post)
    }
  }
}
