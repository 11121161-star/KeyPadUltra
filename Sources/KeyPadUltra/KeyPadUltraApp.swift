import SwiftUI
import AppKit
import KeyPadCore

@main
struct KeyPadUltraApp: App {
    @StateObject private var store: ProfileStore
    @StateObject private var btManager: BluetoothHIDManager
    @StateObject private var hud: FloatingHUDController
    @StateObject private var inputManager: InputCaptureManager

    init() {
        let store = ProfileStore()
        let bt = BluetoothHIDManager()
        let hud = FloatingHUDController()
        let input = InputCaptureManager()

        bt.profileStore = store
        bt.onToast = { symbol, message in
            hud.showToast(symbol: symbol, message: message)
        }
        bt.startHIDService()
        input.configure(btManager: bt, profileStore: store, hud: hud)

        _store = StateObject(wrappedValue: store)
        _btManager = StateObject(wrappedValue: bt)
        _hud = StateObject(wrappedValue: hud)
        _inputManager = StateObject(wrappedValue: input)
    }

    var body: some Scene {
        // Improvement #7: Pure modern SwiftUI Menu Bar Popover
        MenuBarExtra {
            MenuBarPopoverView(
                store: store,
                btManager: btManager,
                inputManager: inputManager,
                hud: hud
            )
        } label: {
            Image(systemName: menuBarSymbol)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(store: store, btManager: btManager)
        }
    }

    private var menuBarSymbol: String {
        if inputManager.isCapturing {
            return "keyboard.fill"
        }
        switch btManager.state {
        case .connected:
            return "keyboard.badge.ellipsis"
        case .connecting, .reconnecting:
            return "antenna.radiowaves.left.and.right"
        case .disconnected:
            return "keyboard"
        }
    }
}

// MARK: - Menu Bar Popover UI (Improvement #7)

struct MenuBarPopoverView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var btManager: BluetoothHIDManager
    @ObservedObject var inputManager: InputCaptureManager
    @ObservedObject var hud: FloatingHUDController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header & Status
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("KeyPad Ultra")
                        .font(.headline)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(statusColor)
                            .frame(width: 8, height: 8)
                        Text(btManager.state.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    btManager.openDevicePicker()
                } label: {
                    Label("配對", systemImage: "plus.circle")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
            }

            if let err = btManager.lastError {
                Text(err)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // Device Picker List
            if store.profiles.isEmpty {
                Text("未有裝置。按右上角「配對」連接 iPad / iPhone / 電腦。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.profiles) { profile in
                        let isSelected = store.activeDeviceID == profile.id
                        HStack {
                            Image(systemName: profile.osType.sfSymbol)
                                .frame(width: 20)
                                .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(profile.name)
                                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                Text("\(profile.osType.rawValue) · 邊緣：\(profile.edge.rawValue)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected && btManager.state.isConnected {
                                Button("斷線") { btManager.disconnect() }
                                    .font(.caption)
                                    .buttonStyle(.bordered)
                            } else {
                                Button("連線") {
                                    store.activeDeviceID = profile.id
                                    btManager.connect(toAddress: profile.id)
                                }
                                .font(.caption)
                                .buttonStyle(.borderedProminent)
                            }
                        }
                        .padding(6)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                        )
                    }
                }
            }

            Divider()

            // Primary Controls
            HStack(spacing: 8) {
                Button {
                    inputManager.toggleCapture(lockMouse: true)
                } label: {
                    Label(
                        inputManager.isCapturing ? "返回 Mac (Esc×2)" : "接管鍵鼠 (⌘⌥K)",
                        systemImage: inputManager.isCapturing ? "laptopcomputer" : "cursorarrow.click.2"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!btManager.state.isConnected)

                Button {
                    inputManager.triggerSmartPaste()
                } label: {
                    Label("智能貼上", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .disabled(!btManager.state.isConnected || inputManager.isPasting)
            }

            if inputManager.isPasting {
                HStack {
                    ProgressView(value: inputManager.pasteProgress)
                    Button("停止") { inputManager.cancelPaste() }
                        .font(.caption)
                }
            }

            // Quick Consumer Control Bar (Home / Back / Search / Keyboard / Media)
            VStack(alignment: .leading, spacing: 6) {
                Text("快捷功能鍵")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach([
                        ConsumerKey.home, .back, .menu, .search, .toggleKeyboard,
                        .prevTrack, .playPause, .nextTrack, .volumeDown, .volumeUp
                    ]) { key in
                        Button {
                            btManager.sendConsumerTap(key)
                        } label: {
                            Image(systemName: key.sfSymbol)
                                .frame(maxWidth: .infinity, minHeight: 24)
                        }
                        .buttonStyle(.bordered)
                        .help(key.label)
                        .disabled(!btManager.state.isConnected)
                    }
                }
            }

            Divider()

            // Quick Toggles & Footer
            Toggle("螢幕邊緣自動切換（Edge Switch）", isOn: $store.edgeSwitchEnabled)
                .font(.caption)
            Toggle("休眠喚醒自動重連", isOn: $store.autoReconnectEnabled)
                .font(.caption)

            HStack {
                Button("快速切換列 (⌘⌥Space)") {
                    hud.toggleQuickSwitcher(store: store, btManager: btManager) { profile in
                        store.activeDeviceID = profile.id
                        btManager.connect(toAddress: profile.id)
                    }
                }
                .font(.caption)
                .buttonStyle(.link)

                Spacer()

                SettingsLink {
                    Text("設定…")
                        .font(.caption)
                }

                Button("結束") {
                    NSApp.terminate(nil)
                }
                .font(.caption)
                .buttonStyle(.link)
            }
        }
        .padding(14)
        .frame(width: 340)
    }

    private var statusColor: Color {
        switch btManager.state {
        case .connected: return .green
        case .connecting, .reconnecting: return .orange
        case .disconnected: return .gray
        }
    }
}

// MARK: - Native macOS Settings Window

struct SettingsView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var btManager: BluetoothHIDManager

    var body: some View {
        TabView {
            DevicesSettingsTab(store: store, btManager: btManager)
                .tabItem { Label("裝置與鍵位", systemImage: "keyboard") }

            BehaviorSettingsTab(store: store)
                .tabItem { Label("手勢與連線", systemImage: "hand.draw") }
        }
        .frame(width: 520, height: 380)
        .padding()
    }
}

private struct DevicesSettingsTab: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var btManager: BluetoothHIDManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("已配對裝置設定檔（按系統自動映射鍵位＋螢幕邊緣切換）")
                    .font(.headline)
                Spacer()
                Button("重新掃描") { btManager.refreshPairedDevices() }
            }

            if store.profiles.isEmpty {
                ContentUnavailableView(
                    "未有已配對裝置",
                    systemImage: "antenna.radiowaves.left.and.right",
                    description: Text("請喺選單列按「配對」連接你嘅 iPad、iPhone 或 Windows 電腦。")
                )
            } else {
                List {
                    ForEach($store.profiles) { $profile in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: profile.osType.sfSymbol)
                                Text(profile.name).font(.headline)
                                Spacer()
                                Button(role: .destructive) {
                                    store.remove(id: profile.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                            }

                            HStack(spacing: 16) {
                                Picker("系統鍵位", selection: $profile.osType) {
                                    ForEach(TargetOSType.allCases) { os in
                                        Text(os.rawValue).tag(os)
                                    }
                                }
                                .frame(width: 190)

                                Picker("邊緣觸發", selection: $profile.edge) {
                                    ForEach(ScreenEdge.allCases) { edge in
                                        Text(edge.rawValue).tag(edge)
                                    }
                                }
                                .frame(width: 170)
                            }

                            Text(profile.osType.shortHint)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            HStack {
                                Toggle("自然捲動", isOn: $profile.naturalScrolling)
                                Spacer()
                                Text("捲動速度").font(.caption)
                                Slider(value: $profile.scrollSensitivity, in: 0.4...2.5)
                                    .frame(width: 120)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
    }
}

private struct BehaviorSettingsTab: View {
    @ObservedObject var store: ProfileStore

    var body: some View {
        Form {
            Section("無縫切換與快捷鍵") {
                Toggle("啟用螢幕邊緣自動切換（Edge Switch）", isOn: $store.edgeSwitchEnabled)
                LabeledContent("接管 / 釋放鍵鼠", value: "⌘ + ⌥ + K（或連按兩次 Esc）")
                LabeledContent("快速切換裝置面板（HUD）", value: "⌘ + ⌥ + Space")
                LabeledContent("智能貼上剪貼簿", value: "⌘ + ⇧ + V")
            }

            Section("觸控板手勢") {
                LabeledContent("雙指捲動", value: "平滑 2D 垂直＋水平（AC Pan）捲動")
                LabeledContent("兩指捏合", value: "自動放大 / 縮小（Cmd/Ctrl ±）")
                LabeledContent("三指上掃 / 下掃 / 左掃", value: "主畫面 / 多工切換 / 返回")
            }

            Section("藍牙連線穩定度") {
                Toggle("休眠喚醒或斷線後自動重連", isOn: $store.autoReconnectEnabled)
                Toggle("連線時保持裝置喚醒", isOn: $store.keepAwakeWhenConnected)
            }
        }
        .formStyle(.grouped)
    }
}
