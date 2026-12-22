import AppKit

func fail(_ message: String) -> Never {
  FileHandle.standardError.write(Data("\(message)\n".utf8))
  exit(1)
}

guard CommandLine.arguments.count == 1 else { fail("usage: desktop") }
// The first screen is the one with the menu bar.
guard let screen = NSScreen.screens.first else { fail("there is no screen") }
guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else {
  fail("there is no desktop session")
}

func topLeft(_ rect: NSRect) -> [String: Any] {
  [
    "x": rect.minX, "y": screen.frame.maxY - rect.maxY,
    "width": rect.width, "height": rect.height,
  ]
}

let result: [String: Any] = [
  "screen": topLeft(screen.frame),
  "usableArea": topLeft(screen.visibleFrame),
  // The key is missing while the session is unlocked.
  "locked": session["CGSSessionScreenIsLocked"] as? Bool ?? false,
]
let json = try JSONSerialization.data(withJSONObject: result, options: .sortedKeys)
FileHandle.standardOutput.write(json + Data("\n".utf8))
