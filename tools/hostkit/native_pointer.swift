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

func monotonicNanoseconds() -> UInt64 {
    clock_gettime_nsec_np(CLOCK_MONOTONIC)
}

var marks: [[String: Any]] = []
func post(_ event: CGEvent?, named name: String, input: Int, releaseOnFocusLoss: Bool = false) {
    guard let event else { fail("macOS could not create the input event.") }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        if releaseOnFocusLoss {
            // Use the PID only to complete the posted press. Normal gestures use the HID tap.
            event.postToPid(pid)
        }
        fail("SketchUp lost focus during the input sequence.")
    }
    let now = monotonicNanoseconds()
    event.post(tap: .cghidEventTap)
    marks.append(["event": name, "input": input, "at_ms": Double(now) / 1_000_000])
}

func point(_ xText: String, _ yText: String) -> CGPoint {
    guard let x = Double(xText), let y = Double(yText), x.isFinite, y.isFinite
    else { fail("Use finite global screen coordinates.") }
    return CGPoint(x: x, y: y)
}

func click(_ target: CGPoint, input: Int, count: Int) {
    guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: target,
                             mouseButton: .left),
          let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: target,
                           mouseButton: .left)
    else { fail("macOS could not create the mouse event pair.") }
    for event in [down, up] { event.setIntegerValueField(.mouseEventClickState, value: Int64(count)) }
    post(down, named: "down", input: input)
    usleep(12_000)
    post(up, named: "up", input: input, releaseOnFocusLoss: true)
}

func move(_ target: CGPoint, input: Int) {
    post(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: target, mouseButton: .left),
         named: "move", input: input)
}

func waitUntil(_ deadline: UInt64) {
    let now = monotonicNanoseconds()
    if now < deadline { usleep(useconds_t((deadline - now + 999) / 1_000)) }
}

let inputs = Array(arguments.dropFirst())
switch inputs.first {
case "click", "double":
    guard inputs.count == 3 else { fail("Use click|double X Y.") }
    let target = point(inputs[1], inputs[2])
    let count = inputs[0] == "double" ? 2 : 1
    for index in 1...count {
        if index == 2 { usleep(95_000) }
        click(target, input: index, count: index)
    }
case "sequence":
    guard inputs.count >= 4, inputs.count <= 26, inputs.count.isMultiple(of: 2),
          let interval = UInt64(inputs[1]), (60...1000).contains(interval)
    else { fail("Use sequence INTERVAL_MS X1 Y1 [X2 Y2 ...] with 1–12 points and 60–1000 ms spacing.") }
    let points = stride(from: 2, to: inputs.count, by: 2).map { point(inputs[$0], inputs[$0 + 1]) }
    let lead: UInt64 = 40_000_000
    let start = monotonicNanoseconds()
    for (index, target) in points.enumerated() {
        let moveAt = start + UInt64(index) * interval * 1_000_000
        waitUntil(moveAt)
        move(target, input: index + 1)
        waitUntil(moveAt + lead)
        click(target, input: index + 1, count: 1)
    }
case "move":
    guard inputs.count == 3 else { fail("Use move X Y.") }
    move(point(inputs[1], inputs[2]), input: 1)
case "escape":
    guard inputs.count == 1 else { fail("Use escape without coordinates.") }
    guard let down = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: true),
          let up = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: false)
    else { fail("macOS could not create the key event pair.") }
    post(down, named: "key_down", input: 1)
    post(up, named: "key_up", input: 1, releaseOnFocusLoss: true)
default:
    fail("Use click, double, sequence, move, or escape.")
}
let encoded = try JSONSerialization.data(withJSONObject: marks)
FileHandle.standardOutput.write(encoded)
FileHandle.standardOutput.write(Data("\n".utf8))
