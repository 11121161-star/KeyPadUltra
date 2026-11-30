import Foundation
import KeyPadCore

func assertEq<T: Equatable>(_ actual: T, _ expected: T, _ label: String) {
    guard actual == expected else {
        fputs("❌ FAIL: \(label)\n  actual:   \(actual)\n  expected: \(expected)\n", stderr)
        exit(1)
    }
    print("✅ PASS: \(label)")
}

func assertTrue(_ cond: Bool, _ label: String) {
    guard cond else {
        fputs("❌ FAIL: \(label)\n", stderr)
        exit(1)
    }
    print("✅ PASS: \(label)")
}

func containsSequence(_ haystack: [UInt8], _ needle: [UInt8]) -> Bool {
    guard needle.count <= haystack.count else { return false }
    for i in 0...(haystack.count - needle.count) {
        if Array(haystack[i..<(i + needle.count)]) == needle { return true }
    }
    return false
}

// 1. HID Descriptor & SDP validation
let bytes = HIDDescriptor.reportDescriptorBytes
assertTrue(bytes.count > 180, "HID descriptor length > 180 bytes (\(bytes.count))")
assertTrue(containsSequence(bytes, [0x85, 0x01]), "Contains Report ID 0x01 (Keyboard)")
assertTrue(containsSequence(bytes, [0x85, 0x02]), "Contains Report ID 0x02 (Consumer Control)")
assertTrue(containsSequence(bytes, [0x85, 0x0A]), "Contains Report ID 0x0A (Mouse + 2D Scroll)")
assertTrue(containsSequence(bytes, [0x19, 0x01, 0x29, 0x03]), "Upgraded 3-button mouse descriptor")
assertTrue(containsSequence(bytes, [0x05, 0x0C, 0x0A, 0x38, 0x02]), "Upgraded Horizontal AC Pan (0x0C/0x0238)")

let sdp = HIDDescriptor.makeSDPServiceDictionary(serviceName: "KeyPad Ultra")
assertEq(sdp["0100 - ServiceName"] as? String, "KeyPad Ultra", "SDP ServiceName")

// 2. Report Encoding
let kb = HIDReportEncoder.keyboardReport(modifiers: [.leftCommand, .leftShift], keyCodes: [0x06], fnPressed: true)
assertEq(kb, [0xA1, 0x01, 0x0A, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00, 0x00, 0x03], "Keyboard HID report bytes")

let consumer = HIDReportEncoder.consumerReport(key: .home)
assertEq(consumer, [0xA1, 0x02, 0x04, 0x00], "Consumer Home HID report bytes")

let mouse = HIDReportEncoder.mouseReport(buttons: [.left, .middle], dx: 10, dy: -5, wheelY: 3, wheelX: -2)
assertEq(mouse, [0xA1, 0x0A, 0x05, 10, UInt8(bitPattern: -5), 3, UInt8(bitPattern: -2)], "Mouse + 2D Scroll HID report bytes")

// 3. Per-device OS Key Remapping
assertEq(
    OSKeyRemapper.remap(modifiers: [.leftCommand], hidKeyCode: 0x06, fnPressed: false, for: .windows),
    .keyboard(modifiers: [.leftControl], keyCode: 0x06, fnPressed: false),
    "Windows Cmd+C -> Ctrl+C"
)
assertEq(
    OSKeyRemapper.remap(modifiers: [.leftCommand], hidKeyCode: 0x2F, fnPressed: false, for: .android),
    .consumer(.back),
    "Android Cmd+[ -> Consumer AC Back"
)
assertEq(
    OSKeyRemapper.remap(modifiers: [.leftCommand], hidKeyCode: 0x06, fnPressed: false, for: .iPadOS),
    .keyboard(modifiers: [.leftCommand], keyCode: 0x06, fnPressed: false),
    "iPadOS Cmd+C stays native"
)

// 4. Smart Paste Engine
let plan = SmartPasteEngine.buildPlan(from: "Hello 你好! 1234567890", chunkSize: 5)
assertTrue(plan.hasUnsupportedCharacters, "Detects Chinese/Unicode characters")
assertEq(plan.unsupportedCharacters, ["你", "好"], "Lists exact non-ASCII characters")
assertEq(plan.chunks.count, 4, "Splits 18 ASCII chars into 4 chunks of 5")
assertEq(plan.chunks[0].first, HIDKeystroke(modifiers: .leftShift, keyCode: 0x0B), "First char 'H' uses LeftShift + 0x0B")

print("\n🎉 All 15 KeyPadCore verification checks passed!")
