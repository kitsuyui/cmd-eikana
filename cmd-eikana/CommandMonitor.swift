import Cocoa

final class CommandMonitor {
  let commands: CommandSwitch
  private var port: CFMachPort?
  private var work: DispatchWorkItem?
  private var heldKeys = 0
  var enqueue: (DispatchWorkItem) -> Void = { DispatchQueue.main.async(execute: $0) }
  private(set) var safetyTimer: Timer?
  private var observers: [NSObjectProtocol] = []

  init(_ commands: CommandSwitch) { self.commands = commands }

  func check(install: (CGEventTapOptions) -> Bool) -> Bool {
    guard commands.reduced, commands.services.listen() else {
      stop()
      return false
    }
    return install(.listenOnly)
  }

  func start() -> Bool {
    check { options in
      if let port, CFMachPortIsValid(port), CGEvent.tapIsEnabled(tap: port) { return true }
      stop()
      let events: [CGEventType] = [
        .flagsChanged, .keyDown, .keyUp, .scrollWheel,
        .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
      ]
      let mask = events.reduce(CGEventMask(1) << NX_SYSDEFINED) { $0 | (1 << $1.rawValue) }
      guard
        let tap = CGEvent.tapCreate(
          tap: .cgSessionEventTap, place: .tailAppendEventTap, options: options,
          eventsOfInterest: mask,
          callback: { _, type, event, context in
            if let context {
              let monitor = Unmanaged<CommandMonitor>.fromOpaque(context).takeUnretainedValue()
              if let port = monitor.port {
                monitor.receive(type, event) { CGEvent.tapEnable(tap: port, enable: true) }
              }
            }
            return Unmanaged.passUnretained(event)
          }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
      else { return false }
      // A key may already be held when monitoring begins. Never query individual keys.
      let down = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
      let up = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyUp)
      heldKeys = down < up ? 1 : 0
      port = tap
      CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
      CGEvent.tapEnable(tap: tap, enable: true)
      guard CGEvent.tapIsEnabled(tap: tap) else {
        stop()
        return false
      }
      let center = NSWorkspace.shared.notificationCenter
      for name in [
        NSWorkspace.didActivateApplicationNotification, NSWorkspace.willSleepNotification,
        NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.didWakeNotification,
        NSWorkspace.sessionDidBecomeActiveNotification,
      ] {
        observers.append(
          center.addObserver(forName: name, object: nil, queue: .main) {
            [weak self] note in
            self?.cancel(interrupted: note.name != NSWorkspace.didActivateApplicationNotification)
          })
      }
      return true
    }
  }

  private func cancel(interrupted: Bool = false) {
    safetyTimer?.invalidate()
    safetyTimer = nil
    work?.cancel()
    work = nil
    if interrupted { heldKeys = 0 }
    commands.cancel(interrupted: interrupted)
  }

  func stop() {
    cancel(interrupted: true)
    if let port { CFMachPortInvalidate(port) }
    port = nil
    for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    observers.removeAll()
  }

  func receive(_ type: CGEventType, _ event: CGEvent, reenable: () -> Void) {
    // Cancel any pending switch before handling the next input.
    work?.cancel()
    work = nil
    guard type == .flagsChanged else {
      if type == .keyDown {
        if heldKeys == 0 || event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
          heldKeys += 1
        }
      } else if type == .keyUp {
        heldKeys = max(0, heldKeys - 1)
      }
      let disabled = type == .tapDisabledByTimeout || type == .tapDisabledByUserInput
      cancel(interrupted: disabled)
      if disabled {
        if commands.reduced && commands.services.listen() { reenable() } else { stop() }
      }
      return
    }
    let code = CGKeyCode(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
    let side = commands.observe(code: code, flags: event.flags, time: event.timestamp)
    if heldKeys != 0 { return cancel() }
    if let side {
      // TIS and permission queries may block. Keep them out of the tap callback.
      let item = DispatchWorkItem { [weak self] in self?.commands.perform(side) }
      work = item
      enqueue(item)
    }
    safetyTimer?.invalidate()
    safetyTimer = nil
    // Secure input may suppress events between the two modifier transitions.
    if commands.pending {
      let deadline = ProcessInfo.processInfo.systemUptime + 0.5
      let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] timer in
        guard let self else {
          timer.invalidate()
          return
        }
        if ProcessInfo.processInfo.systemUptime >= deadline || !self.commands.services.safe() {
          self.cancel()
        }
      }
      safetyTimer = timer
      RunLoop.main.add(timer, forMode: .common)
    }
  }
}
