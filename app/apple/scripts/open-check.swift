// A helper for check-open-folder.sh, built with swiftc in CI.
//
//   open-check apps PATH     the apps the system offers to open PATH, one per line
//   open-check windows PID   how many normal windows the process PID shows
//   open-check list PID      all its windows, with their layer and size, for a log
import AppKit
import CoreGraphics

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: open-check apps PATH | windows PID\n".utf8))
    exit(2)
}

switch arguments[1] {
case "apps":
    let url = URL(fileURLWithPath: arguments[2])
    for app in NSWorkspace.shared.urlsForApplications(toOpen: url) {
        print(app.standardizedFileURL.path)
    }
case "windows", "list":
    guard let pid = Int(arguments[2]) else { exit(2) }
    // Owner and layer need no screen recording permission; window titles
    // would.
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
        as? [[String: Any]] ?? []
    let windows = list.filter { window in
        (window[kCGWindowOwnerPID as String] as? Int) == pid
            && (window[kCGWindowLayer as String] as? Int) == 0
            && ((window[kCGWindowAlpha as String] as? Double) ?? 1) > 0
    }
    if arguments[1] == "windows" {
        print(windows.count)
    } else {
        let all = list.filter { ($0[kCGWindowOwnerPID as String] as? Int) == pid }
        for window in all {
            let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
            let size = "\(bounds["Width"] ?? "?")x\(bounds["Height"] ?? "?")"
            print("window \(window[kCGWindowNumber as String] ?? "?"): layer \(window[kCGWindowLayer as String] ?? "?"), \(size)")
        }
    }
default:
    exit(2)
}
