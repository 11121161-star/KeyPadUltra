import AppKit
import SwiftUI
import KeyPadCore

/// Floating HUD & Quick Device Switcher (Improvement #5).
/// Renders a sleek, non-activating dark-glass overlay for instant feedback and Cmd+Tab style device switching.
@MainActor
final class FloatingHUDController: ObservableObject {
    private var toastPanel: NSPanel?
    private var toastDismissTask: Task<Void, Never>?

    private var switcherPanel: NSPanel?
    @Published var isSwitcherVisible: Bool = false

    func showToast(symbol: String, message: String, duration: TimeInterval = 1.8) {
        toastDismissTask?.cancel()

        let content = ToastHUDView(symbol: symbol, message: message)
        if toastPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 320, height: 54),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            toastPanel = panel
        }

        guard let panel = toastPanel else { return }
        let hosting = NSHostingView(rootView: content)
        hosting.frame = panel.contentView?.bounds ?? NSRect(x: 0, y: 0, width: 320, height: 54)
        panel.contentView = hosting

        if let screen = NSScreen.main {
            let x = screen.visibleFrame.midX - 160
            let y = screen.visibleFrame.minY + 90
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }

        panel.alphaValue = 1.0
        panel.orderFrontRegardless()

        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.toastPanel?.orderOut(nil)
        }
    }

    func toggleQuickSwitcher(
        store: ProfileStore,
        btManager: BluetoothHIDManager,
        onSelect: @escaping (DeviceProfile) -> Void
    ) {
        if isSwitcherVisible {
            hideQuickSwitcher()
        } else {
            showQuickSwitcher(store: store, btManager: btManager, onSelect: onSelect)
        }
    }

    func showQuickSwitcher(
        store: ProfileStore,
        btManager: BluetoothHIDManager,
        onSelect: @escaping (DeviceProfile) -> Void
    ) {
        let view = QuickSwitcherHUDView(
            store: store,
            btManager: btManager,
            onSelect: { [weak self] profile in
                self?.hideQuickSwitcher()
                onSelect(profile)
            },
            onClose: { [weak self] in
                self?.hideQuickSwitcher()
            }
        )

        if switcherPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 240),
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .floating
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            switcherPanel = panel
        }

        guard let panel = switcherPanel else { return }
        panel.contentView = NSHostingView(rootView: view)
        if let screen = NSScreen.main {
            let x = screen.visibleFrame.midX - 210
            let y = screen.visibleFrame.midY - 120
            panel.setFrameOrigin(NSPoint(x: x, y: y))
        }
        panel.orderFrontRegardless()
        isSwitcherVisible = true
    }

    func hideQuickSwitcher() {
        switcherPanel?.orderOut(nil)
        isSwitcherVisible = false
    }
}

private struct ToastHUDView: View {
    let symbol: String
    let message: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.cyan)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.ultraThinMaterial.opacity(0.95), in: Capsule())
        .background(Color.black.opacity(0.65), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1))
    }
}

private struct QuickSwitcherHUDView: View {
    @ObservedObject var store: ProfileStore
    @ObservedObject var btManager: BluetoothHIDManager
    let onSelect: (DeviceProfile) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("快速切換裝置", systemImage: "keyboard.badge.ellipsis")
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Text("⌘⌥Space")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if store.profiles.isEmpty {
                Text("仲未有已配對裝置，請喺選單列按「配對新裝置」。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 110)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(store.profiles) { profile in
                            let isActive = store.activeDeviceID == profile.id && btManager.state.isConnected
                            Button {
                                onSelect(profile)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: profile.osType.sfSymbol)
                                        .font(.title2)
                                        .frame(width: 30)
                                        .foregroundStyle(isActive ? .cyan : .white)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.name)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(.white)
                                        Text("\(profile.osType.rawValue) · 邊緣：\(profile.edge.rawValue)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Circle()
                                        .fill(isActive ? Color.green : Color.gray.opacity(0.4))
                                        .frame(width: 9, height: 9)
                                }
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 10)
                                        .fill(isActive ? Color.cyan.opacity(0.22) : Color.white.opacity(0.08))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 420, height: 240)
        .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
        )
    }
}
