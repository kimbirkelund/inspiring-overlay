import AppKit

let keyNames: [UInt16: String] = [
  0: "a", 49: "space", 56: "shift", 60: "shift", 59: "control", 62: "control",
]
let modifierFlags: [String: NSEvent.ModifierFlags] = ["shift": .shift, "control": .control]

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

func log(_ event: String, _ fields: [String: Any]) {
  let line = fields.merging(["event": event]) { $1 }
  guard let json = try? JSONSerialization.data(withJSONObject: line, options: .sortedKeys) else {
    fail("cannot write the event \(event)")
  }
  FileHandle.standardOutput.write(json + Data("\n".utf8))
}

func primaryHeight() -> CGFloat { CGDisplayBounds(CGMainDisplayID()).height }

func keyName(_ event: NSEvent) -> String {
  keyNames[event.keyCode] ?? "code \(event.keyCode)"
}

final class TargetWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

final class TargetView: NSView {
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func keyDown(with event: NSEvent) {
    if !event.isARepeat { log("key", ["key": keyName(event)]) }
  }

  override func flagsChanged(with event: NSEvent) {
    let name = keyName(event)
    if let flag = modifierFlags[name], event.modifierFlags.contains(flag) {
      log("key", ["key": name])
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard let point = window?.convertPoint(toScreen: event.locationInWindow) else { return }
    log("click", ["x": point.x, "y": primaryHeight() - point.y])
  }
}

let numbers = CommandLine.arguments.dropFirst().compactMap(Double.init)
guard CommandLine.arguments.count == 5, numbers.count == 4 else {
  fail("usage: target <x> <y> <width> <height>")
}
let (x, y, width, height) = (numbers[0], numbers[1], numbers[2], numbers[3])

let app = NSApplication.shared
app.setActivationPolicy(.regular)

let window = TargetWindow(
  contentRect: NSRect(x: x, y: primaryHeight() - y - height, width: width, height: height),
  styleMask: .borderless, backing: .buffered, defer: false)
let view = TargetView()
window.contentView = view
window.backgroundColor = .systemTeal

let deadline = Date(timeIntervalSinceNow: 5)
Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
  let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
  if front == getpid(), app.isActive, window.isKeyWindow {
    timer.invalidate()
    let frame = window.frame
    log(
      "ready",
      [
        "pid": Int(getpid()),
        "frame": [
          "x": frame.minX, "y": primaryHeight() - frame.maxY,
          "width": frame.width, "height": frame.height,
        ],
      ])
  } else if Date() > deadline {
    fail("the target did not become the frontmost window")
  } else {
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view)
    app.activate(ignoringOtherApps: true)
  }
}

// The pipe closes when the process that started this one is gone.
Thread.detachNewThread {
  var buffer = [UInt8](repeating: 0, count: 256)
  while read(STDIN_FILENO, &buffer, buffer.count) > 0 {}
  DispatchQueue.main.async { exit(0) }
}
app.run()
