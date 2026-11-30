import Foundation
import SwiftUI
import KeyPadCore

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profiles: [DeviceProfile] = [] {
        didSet { save() }
    }
    @Published var activeDeviceID: String? {
        didSet { UserDefaults.standard.set(activeDeviceID, forKey: Keys.activeDeviceID) }
    }
    @Published var edgeSwitchEnabled: Bool = true {
        didSet { UserDefaults.standard.set(edgeSwitchEnabled, forKey: Keys.edgeSwitchEnabled) }
    }
    @Published var keepAwakeWhenConnected: Bool = true {
        didSet { UserDefaults.standard.set(keepAwakeWhenConnected, forKey: Keys.keepAwake) }
    }
    @Published var autoReconnectEnabled: Bool = true {
        didSet { UserDefaults.standard.set(autoReconnectEnabled, forKey: Keys.autoReconnect) }
    }

    private enum Keys {
        static let profiles = "KeyPadUltra.profiles"
        static let activeDeviceID = "KeyPadUltra.activeDeviceID"
        static let edgeSwitchEnabled = "KeyPadUltra.edgeSwitchEnabled"
        static let keepAwake = "KeyPadUltra.keepAwake"
        static let autoReconnect = "KeyPadUltra.autoReconnect"
    }

    init() {
        load()
    }

    var activeProfile: DeviceProfile? {
        guard let id = activeDeviceID else { return profiles.first }
        return profiles.first(where: { $0.id == id }) ?? profiles.first
    }

    func upsert(address: String, name: String, inferredOS: TargetOSType? = nil) {
        if let idx = profiles.firstIndex(where: { $0.id == address }) {
            if !name.isEmpty {
                profiles[idx].name = name
            }
        } else {
            let os = inferredOS ?? inferOS(from: name)
            let profile = DeviceProfile(id: address, name: name.isEmpty ? address : name, osType: os)
            profiles.append(profile)
        }
        if activeDeviceID == nil {
            activeDeviceID = address
        }
    }

    func remove(id: String) {
        profiles.removeAll { $0.id == id }
        if activeDeviceID == id {
            activeDeviceID = profiles.first?.id
        }
    }

    func profile(forEdge edge: ScreenEdge) -> DeviceProfile? {
        guard edge != .none else { return nil }
        return profiles.first(where: { $0.edge == edge })
    }

    private func inferOS(from name: String) -> TargetOSType {
        let lower = name.lowercased()
        if lower.contains("ipad") { return .iPadOS }
        if lower.contains("iphone") { return .iOS }
        if lower.contains("mac") { return .macOS }
        if lower.contains("win") || lower.contains("pc") || lower.contains("desktop") { return .windows }
        if lower.contains("pixel") || lower.contains("galaxy") || lower.contains("android") || lower.contains("xiaomi") {
            return .android
        }
        return .iPadOS
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: Keys.profiles),
           let decoded = try? JSONDecoder().decode([DeviceProfile].self, from: data) {
            profiles = decoded
        }
        activeDeviceID = UserDefaults.standard.string(forKey: Keys.activeDeviceID)
        if UserDefaults.standard.object(forKey: Keys.edgeSwitchEnabled) != nil {
            edgeSwitchEnabled = UserDefaults.standard.bool(forKey: Keys.edgeSwitchEnabled)
        }
        if UserDefaults.standard.object(forKey: Keys.keepAwake) != nil {
            keepAwakeWhenConnected = UserDefaults.standard.bool(forKey: Keys.keepAwake)
        }
        if UserDefaults.standard.object(forKey: Keys.autoReconnect) != nil {
            autoReconnectEnabled = UserDefaults.standard.bool(forKey: Keys.autoReconnect)
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            UserDefaults.standard.set(data, forKey: Keys.profiles)
        }
    }
}
