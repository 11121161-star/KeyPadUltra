import Foundation

/// USB HID Modifier bitmask (Usage Page 0x07, Usages 0xE0..0xE7)
public struct HIDModifiers: OptionSet, Sendable, Equatable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let leftControl  = HIDModifiers(rawValue: 1 << 0)
    public static let leftShift    = HIDModifiers(rawValue: 1 << 1)
    public static let leftOption   = HIDModifiers(rawValue: 1 << 2)
    public static let leftCommand  = HIDModifiers(rawValue: 1 << 3)
    public static let rightControl = HIDModifiers(rawValue: 1 << 4)
    public static let rightShift   = HIDModifiers(rawValue: 1 << 5)
    public static let rightOption  = HIDModifiers(rawValue: 1 << 6)
    public static let rightCommand = HIDModifiers(rawValue: 1 << 7)
}

/// Consumer Control keys matching Report ID 0x02 bit layout
public enum ConsumerKey: UInt16, CaseIterable, Sendable, Identifiable {
    case back           = 0x0001 // Bit 0: AC Back
    case menu           = 0x0002 // Bit 1: Menu / App Switcher
    case home           = 0x0004 // Bit 2: AC Home
    case toggleKeyboard = 0x0008 // Bit 3: On-screen keyboard toggle
    case search         = 0x0010 // Bit 4: Spotlight / Search
    case prevTrack      = 0x0020 // Bit 5: Previous Track
    case playPause      = 0x0040 // Bit 6: Play / Pause
    case nextTrack      = 0x0080 // Bit 7: Next Track
    case mute           = 0x0100 // Bit 8: Mute
    case volumeDown     = 0x0200 // Bit 9: Volume Down
    case volumeUp       = 0x0400 // Bit 10: Volume Up
    case lockScreen     = 0x0800 // Bit 11: Power / Lock
    case brightnessDown = 0x1000 // Bit 12: Brightness Down
    case brightnessUp   = 0x2000 // Bit 13: Brightness Up

    public var id: UInt16 { rawValue }

    public var label: String {
        switch self {
        case .back: return "返回"
        case .menu: return "多工"
        case .home: return "主畫面"
        case .toggleKeyboard: return "螢幕鍵盤"
        case .search: return "搜尋"
        case .prevTrack: return "上一首"
        case .playPause: return "播放/暫停"
        case .nextTrack: return "下一首"
        case .mute: return "靜音"
        case .volumeDown: return "音量-"
        case .volumeUp: return "音量+"
        case .lockScreen: return "鎖屏"
        case .brightnessDown: return "亮度-"
        case .brightnessUp: return "亮度+"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .back: return "chevron.backward"
        case .menu: return "square.stack.3d.up"
        case .home: return "house"
        case .toggleKeyboard: return "keyboard"
        case .search: return "magnifyingglass"
        case .prevTrack: return "backward.fill"
        case .playPause: return "playpause.fill"
        case .nextTrack: return "forward.fill"
        case .mute: return "speaker.slash.fill"
        case .volumeDown: return "speaker.wave.1.fill"
        case .volumeUp: return "speaker.wave.3.fill"
        case .lockScreen: return "lock.fill"
        case .brightnessDown: return "sun.min"
        case .brightnessUp: return "sun.max.fill"
        }
    }
}

/// Mouse button bitmask for Report ID 0x0A
public struct MouseButtons: OptionSet, Sendable, Equatable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }

    public static let left   = MouseButtons(rawValue: 1 << 0)
    public static let right  = MouseButtons(rawValue: 1 << 1)
    public static let middle = MouseButtons(rawValue: 1 << 2)
}

public enum HIDReportEncoder {
    /// Encodes a Bluetooth HID Keyboard report (11 bytes):
    /// [0xA1, 0x01, modifiers, 0x00, k0, k1, k2, k3, k4, k5, fnByte]
    public static func keyboardReport(
        modifiers: HIDModifiers = [],
        keyCodes: [UInt8] = [],
        fnPressed: Bool = false
    ) -> [UInt8] {
        var report = [UInt8](repeating: 0, count: 11)
        report[0] = HIDDescriptor.btHIDInputHeader
        report[1] = HIDDescriptor.keyboardReportID
        report[2] = modifiers.rawValue
        report[3] = 0x00
        for (idx, code) in keyCodes.prefix(6).enumerated() {
            report[4 + idx] = code
        }
        report[10] = fnPressed ? 0x03 : 0x00
        return report
    }

    /// Encodes an all-keys-released keyboard report
    public static func keyboardReleaseReport() -> [UInt8] {
        keyboardReport()
    }

    /// Encodes a Bluetooth HID Consumer Control report (4 bytes):
    /// [0xA1, 0x02, lowByte, highByte]
    public static func consumerReport(mask: UInt16) -> [UInt8] {
        [
            HIDDescriptor.btHIDInputHeader,
            HIDDescriptor.consumerReportID,
            UInt8(mask & 0xFF),
            UInt8((mask >> 8) & 0xFF)
        ]
    }

    public static func consumerReport(key: ConsumerKey?) -> [UInt8] {
        consumerReport(mask: key?.rawValue ?? 0)
    }

    /// Encodes a Bluetooth HID 3-Button Mouse + 2D Scroll report (7 bytes):
    /// [0xA1, 0x0A, buttons, dx, dy, wheelY, wheelX]
    public static func mouseReport(
        buttons: MouseButtons = [],
        dx: Int = 0,
        dy: Int = 0,
        wheelY: Int = 0,
        wheelX: Int = 0
    ) -> [UInt8] {
        func clampInt8(_ v: Int) -> UInt8 {
            let clamped = max(-127, min(127, v))
            return UInt8(bitPattern: Int8(clamped))
        }
        return [
            HIDDescriptor.btHIDInputHeader,
            HIDDescriptor.mouseReportID,
            buttons.rawValue,
            clampInt8(dx),
            clampInt8(dy),
            clampInt8(wheelY),
            clampInt8(wheelX)
        ]
    }

    /// Maps macOS virtual keyCode (`NSEvent.keyCode`) to USB HID Usage ID (Page 0x07).
    public static func macKeyCodeToHID(_ keyCode: UInt16) -> UInt8? {
        macToHIDTable[keyCode]
    }

    private static let macToHIDTable: [UInt16: UInt8] = [
        // Letters
        0x00: 0x04, // A
        0x0B: 0x05, // B
        0x08: 0x06, // C
        0x02: 0x07, // D
        0x0E: 0x08, // E
        0x03: 0x09, // F
        0x05: 0x0A, // G
        0x04: 0x0B, // H
        0x22: 0x0C, // I
        0x26: 0x0D, // J
        0x28: 0x0E, // K
        0x25: 0x0F, // L
        0x2E: 0x10, // M
        0x2D: 0x11, // N
        0x1F: 0x12, // O
        0x23: 0x13, // P
        0x0C: 0x14, // Q
        0x0F: 0x15, // R
        0x01: 0x16, // S
        0x11: 0x17, // T
        0x20: 0x18, // U
        0x09: 0x19, // V
        0x0D: 0x1A, // W
        0x07: 0x1B, // X
        0x10: 0x1C, // Y
        0x06: 0x1D, // Z

        // Numbers
        0x12: 0x1E, // 1
        0x13: 0x1F, // 2
        0x14: 0x20, // 3
        0x15: 0x21, // 4
        0x17: 0x22, // 5
        0x16: 0x23, // 6
        0x1A: 0x24, // 7
        0x1C: 0x25, // 8
        0x19: 0x26, // 9
        0x1D: 0x27, // 0

        // Control & Editing
        0x24: 0x28, // Return
        0x35: 0x29, // Escape
        0x33: 0x2A, // Delete (Backspace)
        0x30: 0x2B, // Tab
        0x31: 0x2C, // Space
        0x1B: 0x2D, // -
        0x18: 0x2E, // =
        0x21: 0x2F, // [
        0x1E: 0x30, // ]
        0x2A: 0x31, // \
        0x29: 0x33, // ;
        0x27: 0x34, // '
        0x32: 0x35, // `
        0x2B: 0x36, // ,
        0x2F: 0x37, // .
        0x2C: 0x38, // /
        0x39: 0x39, // Caps Lock

        // Function keys
        0x7A: 0x3A, // F1
        0x78: 0x3B, // F2
        0x63: 0x3C, // F3
        0x76: 0x3D, // F4
        0x60: 0x3E, // F5
        0x61: 0x3F, // F6
        0x62: 0x40, // F7
        0x64: 0x41, // F8
        0x65: 0x42, // F9
        0x6D: 0x43, // F10
        0x67: 0x44, // F11
        0x6F: 0x45, // F12

        // Navigation
        0x73: 0x4A, // Home
        0x74: 0x4B, // Page Up
        0x75: 0x4C, // Forward Delete
        0x77: 0x4D, // End
        0x79: 0x4E, // Page Down
        0x7C: 0x4F, // Right Arrow
        0x7B: 0x50, // Left Arrow
        0x7D: 0x51, // Down Arrow
        0x7E: 0x52, // Up Arrow

        // Keypad
        0x47: 0x53, // Num Lock / Clear
        0x4B: 0x54, // KP /
        0x43: 0x55, // KP *
        0x4E: 0x56, // KP -
        0x45: 0x57, // KP +
        0x4C: 0x58, // KP Enter
        0x53: 0x59, // KP 1
        0x54: 0x5A, // KP 2
        0x55: 0x5B, // KP 3
        0x56: 0x5C, // KP 4
        0x57: 0x5D, // KP 5
        0x58: 0x5E, // KP 6
        0x59: 0x5F, // KP 7
        0x5B: 0x60, // KP 8
        0x5C: 0x61, // KP 9
        0x52: 0x62, // KP 0
        0x41: 0x63  // KP .
    ]
}
