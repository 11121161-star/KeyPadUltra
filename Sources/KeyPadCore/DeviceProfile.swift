import Foundation

public enum TargetOSType: String, Codable, CaseIterable, Identifiable, Sendable {
    case iPadOS = "iPadOS"
    case iOS = "iOS"
    case windows = "Windows"
    case android = "Android"
    case macOS = "macOS"

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .iPadOS: return "ipad"
        case .iOS: return "iphone"
        case .windows: return "pc"
        case .android: return "smartphone"
        case .macOS: return "laptopcomputer"
        }
    }

    public var shortHint: String {
        switch self {
        case .iPadOS, .iOS: return "原廠 Apple 鍵位＋Home/Spotlight 手勢"
        case .windows: return "自動將 Cmd 換成 Ctrl，貼合 Windows 習慣"
        case .android: return "Cmd 換成 Ctrl，Esc/Cmd+[ 自動變返回鍵"
        case .macOS: return "原生 Mac 鍵位直通"
        }
    }
}

public enum ScreenEdge: String, Codable, CaseIterable, Identifiable, Sendable {
    case none = "停用"
    case left = "左邊緣"
    case right = "右邊緣"
    case top = "上邊緣"
    case bottom = "下邊緣"

    public var id: String { rawValue }
}

public struct DeviceProfile: Codable, Identifiable, Equatable, Sendable {
    public var id: String // Bluetooth address string e.g. "AA-BB-CC-DD-EE-FF"
    public var name: String
    public var osType: TargetOSType
    public var edge: ScreenEdge
    public var autoReconnect: Bool
    public var naturalScrolling: Bool
    public var scrollSensitivity: Double
    public var mouseSensitivity: Double

    public init(
        id: String,
        name: String,
        osType: TargetOSType = .iPadOS,
        edge: ScreenEdge = .none,
        autoReconnect: Bool = true,
        naturalScrolling: Bool = true,
        scrollSensitivity: Double = 1.0,
        mouseSensitivity: Double = 1.0
    ) {
        self.id = id
        self.name = name
        self.osType = osType
        self.edge = edge
        self.autoReconnect = autoReconnect
        self.naturalScrolling = naturalScrolling
        self.scrollSensitivity = scrollSensitivity
        self.mouseSensitivity = mouseSensitivity
    }
}

/// Output of OS-aware key remapping
public enum RemappedAction: Equatable, Sendable {
    case keyboard(modifiers: HIDModifiers, keyCode: UInt8, fnPressed: Bool)
    case consumer(ConsumerKey)
}

/// Per-device OS Key Remapper (Improvement #3)
public enum OSKeyRemapper {
    /// Transforms Mac modifiers + HID keyCode into the optimal key/consumer action for the target OS.
    public static func remap(
        modifiers: HIDModifiers,
        hidKeyCode: UInt8,
        fnPressed: Bool,
        for osType: TargetOSType
    ) -> RemappedAction {
        switch osType {
        case .macOS:
            return .keyboard(modifiers: modifiers, keyCode: hidKeyCode, fnPressed: fnPressed)

        case .iOS, .iPadOS:
            // Cmd + Shift + H -> Consumer Home (universal fallback)
            if modifiers == [.leftCommand, .leftShift] && hidKeyCode == 0x0B {
                return .consumer(.home)
            }
            return .keyboard(modifiers: modifiers, keyCode: hidKeyCode, fnPressed: fnPressed)

        case .windows:
            // Swap Left/Right Command <-> Left/Right Control so Cmd+C/V/Z/A feel native on Windows
            let swapped = swapCommandAndControl(modifiers)
            return .keyboard(modifiers: swapped, keyCode: hidKeyCode, fnPressed: false)

        case .android:
            // Cmd + [ -> Android Back
            if modifiers == [.leftCommand] && hidKeyCode == 0x2F {
                return .consumer(.back)
            }
            // Cmd + H -> Android Home
            if modifiers == [.leftCommand] && hidKeyCode == 0x0B {
                return .consumer(.home)
            }
            let swapped = swapCommandAndControl(modifiers)
            return .keyboard(modifiers: swapped, keyCode: hidKeyCode, fnPressed: false)
        }
    }

    public static func swapCommandAndControl(_ mods: HIDModifiers) -> HIDModifiers {
        var result: HIDModifiers = []
        if mods.contains(.leftCommand)  { result.insert(.leftControl) }
        if mods.contains(.leftControl)  { result.insert(.leftCommand) }
        if mods.contains(.rightCommand) { result.insert(.rightControl) }
        if mods.contains(.rightControl) { result.insert(.rightCommand) }
        if mods.contains(.leftShift)    { result.insert(.leftShift) }
        if mods.contains(.rightShift)   { result.insert(.rightShift) }
        if mods.contains(.leftOption)   { result.insert(.leftOption) }
        if mods.contains(.rightOption)  { result.insert(.rightOption) }
        return result
    }
}
