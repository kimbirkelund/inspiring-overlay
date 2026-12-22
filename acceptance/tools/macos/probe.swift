import AppKit

struct Window {
  let number: Int
  let pid: Int
  let layer: Int
  let alpha: Double
  let frame: CGRect

  init?(_ info: [CFString: Any]) {
    guard let number = info[kCGWindowNumber] as? Int,
      let pid = info[kCGWindowOwnerPID] as? Int,
      let layer = info[kCGWindowLayer] as? Int,
      let alpha = info[kCGWindowAlpha] as? Double,
      let bounds = info[kCGWindowBounds] as? NSDictionary,
      let frame = CGRect(dictionaryRepresentation: bounds)
    else { return nil }
    (self.number, self.pid, self.layer, self.alpha, self.frame) = (number, pid, layer, alpha, frame)
  }
}

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

/// Front to back.
func windowsOnScreen() -> [Window] {
  let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
  return (list as? [[CFString: Any]] ?? []).compactMap(Window.init)
}

/// Nil when no window could be hit, or when the window left the screen during the check.
func isClickThrough(_ window: Window) -> Bool? {
  let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
  let center = NSPoint(x: window.frame.midX, y: primaryHeight - window.frame.midY)
  let inFront = Set(windowsOnScreen().prefix { $0.number != window.number }.map(\.number))

  var hit = 0
  repeat {
    hit = NSWindow.windowNumber(at: center, belowWindowWithWindowNumber: hit)
  } while inFront.contains(hit)

  if hit == window.number { return false }
  let stillThere = windowsOnScreen().contains { $0.number == window.number }
  return hit != 0 && stillThere ? true : nil
}

/// AppKit finds no application for a moment after any process registers, this one included.
func frontmostPid() -> Int? {
  let deadline = Date(timeIntervalSinceNow: 1)
  repeat {
    if let app = NSWorkspace.shared.frontmostApplication { return Int(app.processIdentifier) }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
  } while Date() < deadline
  return nil
}

let arguments = CommandLine.arguments.dropFirst().map { Int($0) }
guard (1...2).contains(arguments.count), !arguments.contains(nil), let pid = arguments[0] else {
  fail("usage: probe <pid> [window]")
}
let wanted = arguments.count == 2 ? arguments[1] : nil

// Without it, every hit test answers zero.
_ = NSApplication.shared

let window = windowsOnScreen()
  .filter { $0.pid == pid && (wanted == nil || $0.number == wanted) }
  .max { $0.layer < $1.layer }

let topmostLayer = Int(CGWindowLevelForKey(.screenSaverWindow))
let result: [String: Any?] = [
  "visible": window != nil,
  "frame": window.map {
    [
      "x": $0.frame.minX, "y": $0.frame.minY,
      "width": $0.frame.width, "height": $0.frame.height,
    ]
  },
  "alpha": window?.alpha,
  "topmost": window.map { $0.layer >= topmostLayer },
  // Other processes cannot read this style.
  "noActivate": nil,
  "clickThrough": window.flatMap(isClickThrough),
  "frontmostPid": frontmostPid(),
]
let json = try JSONSerialization.data(
  withJSONObject: result.mapValues { $0 ?? NSNull() }, options: .sortedKeys)
FileHandle.standardOutput.write(json + Data("\n".utf8))
