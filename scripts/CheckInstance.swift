import AppKit

// A read-only status check, except when the installer explicitly requests
// a graceful termination of the exact installed build immediately before replacement.
guard CommandLine.arguments.count == 3 else {
  print("Usage: instance <app path> <before|stop|check>")
  exit(1)
}
let expected = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
let executable = expected.deletingPathExtension().lastPathComponent
guard ["Cliptern.app", "Maccy Extended.app"].contains(expected.lastPathComponent) else {
  print("Unexpected application name.")
  exit(1)
}
let mode = CommandLine.arguments[2]
let bundleID = "io.iwitaly.MaccyExtended"

func instances() -> [NSRunningApplication] {
  NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).filter { !$0.isTerminated }
}

func installed(_ app: NSRunningApplication) -> Bool {
  app.bundleURL?.resolvingSymlinksInPath().path == expected.path &&
    app.executableURL?.resolvingSymlinksInPath().path == expected.path + "/Contents/MacOS/\(executable)"
}

func fail(_ message: String) -> Never {
  print(message)
  for app in instances() { print("PID \(app.processIdentifier)  \(app.executableURL?.path ?? "Unknown path")") }
  exit(1)
}

let apps = instances()
if apps.count > 1 || apps.contains(where: { !installed($0) }) {
  fail("Unexpected Cliptern or Maccy Extended instance. Close additional copies and try again.")
}
switch mode {
case "before":
  print("Installed copies running before update: \(apps.count)")
case "stop":
  if let app = apps.first {
    guard app.terminate() else { fail("The installed application declined to quit.") }
    for _ in 0..<80 where !app.isTerminated { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1)) }
    guard app.isTerminated else { fail("The installed application did not quit.") }
  }
  guard instances().isEmpty else { fail("Another process started during the update.") }
case "check":
  guard apps.count == 1, let app = apps.first, app.isFinishedLaunching else {
    fail("Expected exactly one running copy from the installation folder.")
  }
  print("One active copy: PID \(app.processIdentifier)  \(expected.path)")
default:
  fail("Unknown instance check.")
}
