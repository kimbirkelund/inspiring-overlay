import AppKit

let keys: [String: CGKeyCode] = ["a": 0, "space": 49]
// The second flag of each is the device-dependent one of the left-hand key.
let modifiers: [String: (code: CGKeyCode, flags: CGEventFlags)] = [
  "shift": (56, [.maskShift, CGEventFlags(rawValue: 0x02)]),
  "control": (59, [.maskControl, CGEventFlags(rawValue: 0x01)]),
]

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

func usage() -> Never {
  let names = (Array(keys.keys) + Array(modifiers.keys)).sorted().joined(separator: "|")
  fail("usage: input access | key <\(names)> <pid> | click <x> <y> <pid> | move <x> <y> <pid>")
}

func report(_ result: [String: Any]) throws {
  let json = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
  FileHandle.standardOutput.write(json + Data("\n".utf8))
}

func post(_ event: CGEvent?) {
  guard let event else { fail("cannot create the event") }
  event.post(tap: .cghidEventTap)
  // Events posted right before the process exits can get lost.
  usleep(30_000)
}

func requireAccess() {
  // The system drops events from a process without access silently.
  guard CGPreflightPostEventAccess() else {
    fail("cannot send input: Accessibility is not granted")
  }
}

/// AppKit finds no application for a moment after any process registers.
func frontmostPid() -> pid_t? {
  let deadline = Date(timeIntervalSinceNow: 1)
  repeat {
    if let app = NSWorkspace.shared.frontmostApplication { return app.processIdentifier }
    RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
  } while Date() < deadline
  return nil
}

func requireFrontmost(_ expected: pid_t) {
  let actual = frontmostPid()
  guard actual == expected else {
    let found = actual.map { "process \($0)" } ?? "nothing"
    fail("sent no input: expected process \(expected) to be frontmost, found \(found)")
  }
}

let source = CGEventSource(stateID: .hidSystemState)

func postKey(_ code: CGKeyCode, flags: CGEventFlags) {
  for down in [true, false] {
    let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
    event?.flags = down ? flags : []
    post(event)
  }
}

func postMouse(_ types: [CGEventType], at point: CGPoint) {
  for type in types {
    let event = CGEvent(
      mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
    event?.flags = []
    if type != .mouseMoved { event?.setIntegerValueField(.mouseEventClickState, value: 1) }
    post(event)
  }
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch (arguments.first, arguments.count) {
case ("access", 1):
  try report(["accessibility": CGPreflightPostEventAccess()])

case ("key", 3):
  let name = arguments[1]
  guard let (code, flags) = modifiers[name] ?? keys[name].map({ ($0, []) }),
    let pid = pid_t(arguments[2])
  else { usage() }
  requireAccess()
  requireFrontmost(pid)
  postKey(code, flags: flags)
  try report(["key": name])

case ("click", 4), ("move", 4):
  guard let x = Double(arguments[1]), let y = Double(arguments[2]), let pid = pid_t(arguments[3])
  else { usage() }
  let isClick = arguments[0] == "click"
  requireAccess()
  requireFrontmost(pid)
  postMouse(
    isClick ? [.mouseMoved, .leftMouseDown, .leftMouseUp] : [.mouseMoved], at: CGPoint(x: x, y: y))
  try report([arguments[0]: ["x": x, "y": y]])

default:
  usage()
}
