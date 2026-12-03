// Compile with swiftc on macOS, then run only while the SketchUp document is frontmost.
import AppKit
import CoreGraphics
import Darwin

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count >= 2, let pid = Int32(arguments.first!),
      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?.hasPrefix("com.sketchup.SketchUp") == true
else { fail("Expected the PID of the frontmost SketchUp application.") }

guard CGPreflightPostEventAccess() else { fail("The caller lacks macOS permission to post input events.") }

func post(_ event: CGEvent?) -> UInt64 {
    guard let event, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
    else { fail("SketchUp lost focus or macOS could not create the input event.") }
    let now = clock_gettime_nsec_np(CLOCK_MONOTONIC)
    event.post(tap: .cghidEventTap)
    return now
}

let inputs = Array(arguments.dropFirst())
var marks: [UInt64] = []
switch inputs.first {
case "click", "double":
    guard inputs.count == 3, let x = Double(inputs[1]), let y = Double(inputs[2]),
          x.isFinite, y.isFinite else { fail("Use click|double X Y with global screen coordinates.") }
    let point = CGPoint(x: x, y: y)
    let count = inputs[0] == "double" ? 2 : 1
    for index in 1...count {
        if index == 2 { usleep(95_000) }
        for kind in [CGEventType.leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: kind, mouseCursorPosition: point, mouseButton: .left)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(index))
            marks.append(post(event))
            if kind == .leftMouseDown { usleep(12_000) }
        }
    }
case "escape":
    guard inputs.count == 1 else { fail("Use escape without coordinates.") }
    marks.append(post(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true)))
    marks.append(post(CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)))
default:
    fail("Use click, double, or escape.")
}
print("[" + marks.map { String(Double($0) / 1_000_000) }.joined(separator: ",") + "]")
