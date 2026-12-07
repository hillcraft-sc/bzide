// Prints the window id of the biggest on-screen window of a process, for
// `screencapture -l`. Used by scripts/mac-screenshots.sh.
//
//   swift scripts/window-id.swift <pid>
import CoreGraphics
import Foundation

guard CommandLine.arguments.count > 1, let pid = Int32(CommandLine.arguments[1]),
      let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
else { exit(1) }
let ours = windows.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
let biggest = ours.max { area($0) < area($1) }
func area(_ window: [String: Any]) -> Double {
    guard let bounds = window[kCGWindowBounds as String] as? [String: Double] else { return 0 }
    return (bounds["Width"] ?? 0) * (bounds["Height"] ?? 0)
}
if let number = biggest?[kCGWindowNumber as String] as? Int { print(number) } else { exit(1) }
