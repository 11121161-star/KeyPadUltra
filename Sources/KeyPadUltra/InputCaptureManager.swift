import Foundation
import AppKit
import Carbon
import KeyPadCore

/// Captures keyboard, mouse, trackpad gestures, smooth 2D inertial scrolling, edge-of-screen switching,
/// global hotkeys, and smart clipboard pasting.
@MainActor
final class InputCaptureManager: ObservableObject {
    @Published private(set) var isCapturing: Bool = false
    @Published private(set) var isMouseLocked: Bool = false
    @Published private(set) var isPasting: Bool = false
    @Published var pasteProgress: Double = 0.0

    private weak var btManager: BluetoothHIDManager?
    private weak var profileStore: ProfileStore?
    private weak var hud: FloatingHUDController?

    // Capture overlay window (transparent full-screen or small keystroke receiver when active)
    private var captureWindow: CaptureOverlayWindow?
    private var symbolicHotKeyMode: UnsafeMutableRawPointer?

    // Global Carbon HotKeys
    private var hotKeyHandlerRef: EventHandlerRef?
    private var toggleHotKeyRef: EventHotKeyRef?
    private var switcherHotKeyRef: EventHotKeyRef?
    private var pasteHotKeyRef: EventHotKeyRef?

    // Edge Switcher monitor (Improvement #1)
    private var edgeMonitor: Any?
    private var edgeHitStart: Date?
    private var lastHitEdge: ScreenEdge = .none

    // Sub-pixel smooth scroll accumulator (Improvement #2)
    private var scrollAccumY: Double = 0
    private var scrollAccumX: Double = 0
    private var currentMouseButtons: MouseButtons = []
    private var lastEscTap: Date?

    // Paste cancellation
    private var pasteTask: Task<Void, Never>?

    func configure(btManager: BluetoothHIDManager, profileStore: ProfileStore, hud: FloatingHUDController) {
        self.btManager = btManager
        self.profileStore = profileStore
        self.hud = hud
        registerGlobalHotKeys()
        startEdgeMonitor()
    }

    deinit {
        if let monitor = edgeMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - Capture Lifecycle

    func toggleCapture(lockMouse: Bool = true) {
        if isCapturing {
            stopCapture()
        } else {
            startCapture(lockMouse: lockMouse)
        }
    }

    func startCapture(lockMouse: Bool = true) {
        guard let bt = btManager, bt.state.isConnected else {
            hud?.showToast(symbol: "exclamationmark.triangle.fill", message: "請先連線一部藍牙裝置")
            return
        }

        isCapturing = true
        isMouseLocked = lockMouse

        // Suppress macOS system hotkeys (Cmd+Tab, Cmd+Space) so they forward to the remote device
        if symbolicHotKeyMode == nil {
            symbolicHotKeyMode = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled))
        }

        if captureWindow == nil {
            let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
            let win = CaptureOverlayWindow(contentRect: screenFrame)
            win.onKeyEvent = { [weak self] event in self?.handleKeyEvent(event) }
            win.onFlagsChanged = { [weak self] event in self?.handleFlagsChanged(event) }
            win.onMouseEvent = { [weak self] event in self?.handleMouseEvent(event) }
            win.onScrollEvent = { [weak self] event in self?.handleScrollEvent(event) }
            win.onMagnifyEvent = { [weak self] event in self?.handleMagnifyEvent(event) }
            win.onSwipeEvent = { [weak self] event in self?.handleSwipeEvent(event) }
            captureWindow = win
        }

        captureWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if lockMouse {
            CGAssociateMouseAndMouseCursorPosition(0)
            NSCursor.hide()
        }

        let name = profileStore?.activeProfile?.name ?? "遠端裝置"
        let modeText = lockMouse ? "鍵盤＋滑鼠已接管" : "鍵盤已接管"
        hud?.showToast(symbol: "keyboard.fill", message: "\(name) · \(modeText)（連按兩次 Esc 返回 Mac）")
    }

    func stopCapture() {
        guard isCapturing else { return }
        isCapturing = false

        if isMouseLocked {
            isMouseLocked = false
            CGAssociateMouseAndMouseCursorPosition(1)
            NSCursor.unhide()
        }

        if let mode = symbolicHotKeyMode {
            PopSymbolicHotKeyMode(mode)
            symbolicHotKeyMode = nil
        }

        btManager?.sendKeyboardRelease()
        currentMouseButtons = []
        btManager?.sendMouse(buttons: [], dx: 0, dy: 0)
        captureWindow?.orderOut(nil)

        hud?.showToast(symbol: "laptopcomputer", message: "已返回 Mac 控制")
    }

    // MARK: - Improvement #1: Seamless Edge-of-Screen Switching

    private func startEdgeMonitor() {
        edgeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            Task { @MainActor in
                self?.checkScreenEdge()
            }
        }
    }

    private func checkScreenEdge() {
        guard !isCapturing,
              profileStore?.edgeSwitchEnabled == true,
              let screen = NSScreen.main else { return }

        let loc = NSEvent.mouseLocation
        let frame = screen.frame
        let threshold: CGFloat = 2.0

        var detected: ScreenEdge = .none
        if loc.x <= frame.minX + threshold { detected = .left }
        else if loc.x >= frame.maxX - threshold { detected = .right }
        else if loc.y >= frame.maxY - threshold { detected = .top }
        else if loc.y <= frame.minY + threshold { detected = .bottom }

        guard detected != .none,
              let targetProfile = profileStore?.profile(forEdge: detected) else {
            edgeHitStart = nil
            lastHitEdge = .none
            return
        }

        if lastHitEdge != detected {
            lastHitEdge = detected
            edgeHitStart = Date()
            return
        }

        // Require 0.18s dwell at edge to prevent accidental triggers
        if let start = edgeHitStart, Date().timeIntervalSince(start) >= 0.18 {
            edgeHitStart = nil
            lastHitEdge = .none
            profileStore?.activeDeviceID = targetProfile.id
            if btManager?.state.isConnected == true {
                startCapture(lockMouse: true)
            } else {
                btManager?.connect(toAddress: targetProfile.id)
                hud?.showToast(symbol: "arrow.right.to.line", message: "邊緣觸發：連線至 \(targetProfile.name)…")
            }
        }
    }

    // MARK: - Keyboard & OS Key Remapping (Improvement #3)

    private func handleKeyEvent(_ event: NSEvent) {
        // Double-tap Esc exits capture immediately
        if event.type == .keyDown && event.keyCode == 0x35 && event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty {
            let now = Date()
            if let last = lastEscTap, now.timeIntervalSince(last) < 0.35 {
                lastEscTap = nil
                stopCapture()
                return
            }
            lastEscTap = now
        }

        // Cmd+Shift+V inside capture triggers Smart Paste
        if event.type == .keyDown && event.keyCode == 0x09 &&
            event.modifierFlags.contains([.command, .shift]) {
            triggerSmartPaste()
            return
        }

        guard let hidCode = HIDReportEncoder.macKeyCodeToHID(event.keyCode) else { return }
        let mods = nsFlagsToHIDModifiers(event.modifierFlags)
        let fnPressed = event.modifierFlags.contains(.function)
        let osType = profileStore?.activeProfile?.osType ?? .iPadOS

        if event.type == .keyDown {
            let remapped = OSKeyRemapper.remap(
                modifiers: mods,
                hidKeyCode: hidCode,
                fnPressed: fnPressed,
                for: osType
            )
            switch remapped {
            case .keyboard(let rMods, let rCode, let rFn):
                btManager?.sendKeyboard(modifiers: rMods, keyCodes: [rCode], fnPressed: rFn)
            case .consumer(let key):
                btManager?.sendConsumerTap(key)
            }
        } else if event.type == .keyUp {
            btManager?.sendKeyboard(modifiers: mods, keyCodes: [], fnPressed: fnPressed)
        }
    }

    private func handleFlagsChanged(_ event: NSEvent) {
        let mods = nsFlagsToHIDModifiers(event.modifierFlags)
        let fnPressed = event.modifierFlags.contains(.function)
        let osType = profileStore?.activeProfile?.osType ?? .iPadOS
        let finalMods = (osType == .windows || osType == .android)
            ? OSKeyRemapper.swapCommandAndControl(mods)
            : mods
        btManager?.sendKeyboard(modifiers: finalMods, keyCodes: [], fnPressed: fnPressed)
    }

    private func nsFlagsToHIDModifiers(_ flags: NSEvent.ModifierFlags) -> HIDModifiers {
        var mods: HIDModifiers = []
        if flags.contains(.control) { mods.insert(.leftControl) }
        if flags.contains(.shift)   { mods.insert(.leftShift) }
        if flags.contains(.option)  { mods.insert(.leftOption) }
        if flags.contains(.command) { mods.insert(.leftCommand) }
        return mods
    }

    // MARK: - Improvement #2: Mouse + Smooth 2D Inertial Scroll + Trackpad Gestures

    private func handleMouseEvent(_ event: NSEvent) {
        guard isMouseLocked else { return }
        let sens = profileStore?.activeProfile?.mouseSensitivity ?? 1.0

        switch event.type {
        case .leftMouseDown:  currentMouseButtons.insert(.left)
        case .leftMouseUp:    currentMouseButtons.remove(.left)
        case .rightMouseDown: currentMouseButtons.insert(.right)
        case .rightMouseUp:   currentMouseButtons.remove(.right)
        case .otherMouseDown: currentMouseButtons.insert(.middle)
        case .otherMouseUp:   currentMouseButtons.remove(.middle)
        default: break
        }

        let dx = Int((Double(event.deltaX) * sens).rounded())
        let dy = Int((Double(event.deltaY) * sens).rounded())
        btManager?.sendMouse(buttons: currentMouseButtons, dx: dx, dy: dy)
    }

    private func handleScrollEvent(_ event: NSEvent) {
        guard isMouseLocked else { return }
        let profile = profileStore?.activeProfile
        let sens = (profile?.scrollSensitivity ?? 1.0) * (event.hasPreciseScrollingDeltas ? 0.22 : 1.0)
        let dir: Double = (profile?.naturalScrolling ?? true) ? 1.0 : -1.0

        scrollAccumY += Double(event.scrollingDeltaY) * sens * dir
        scrollAccumX += Double(event.scrollingDeltaX) * sens * (-dir)

        let stepY = Int(scrollAccumY.rounded(.towardZero))
        let stepX = Int(scrollAccumX.rounded(.towardZero))

        if stepY != 0 || stepX != 0 {
            scrollAccumY -= Double(stepY)
            scrollAccumX -= Double(stepX)
            btManager?.sendMouse(buttons: currentMouseButtons, dx: 0, dy: 0, wheelY: stepY, wheelX: stepX)
        }
    }

    private func handleMagnifyEvent(_ event: NSEvent) {
        guard isMouseLocked else { return }
        let osType = profileStore?.activeProfile?.osType ?? .iPadOS
        let zoomMod: HIDModifiers = (osType == .windows || osType == .android) ? .leftControl : .leftCommand
        if event.magnification > 0.04 {
            // Zoom In (Cmd/Ctrl + '=')
            btManager?.sendKeyboard(modifiers: zoomMod, keyCodes: [0x2E])
            btManager?.sendKeyboardRelease()
        } else if event.magnification < -0.04 {
            // Zoom Out (Cmd/Ctrl + '-')
            btManager?.sendKeyboard(modifiers: zoomMod, keyCodes: [0x2D])
            btManager?.sendKeyboardRelease()
        }
    }

    private func handleSwipeEvent(_ event: NSEvent) {
        guard isMouseLocked else { return }
        // 3-finger swipe gestures -> Consumer Control Home / App Switcher / Back
        if event.deltaY > 0 {
            btManager?.sendConsumerTap(.home)
            hud?.showToast(symbol: "house.fill", message: "手勢：主畫面")
        } else if event.deltaY < 0 {
            btManager?.sendConsumerTap(.menu)
            hud?.showToast(symbol: "square.stack.3d.up.fill", message: "手勢：多工切換")
        } else if event.deltaX > 0 {
            btManager?.sendConsumerTap(.back)
            hud?.showToast(symbol: "chevron.backward", message: "手勢：返回")
        }
    }

    // MARK: - Improvement #4: Smart Clipboard Paste

    func triggerSmartPaste() {
        guard let bt = btManager, bt.state.isConnected else {
            hud?.showToast(symbol: "doc.on.clipboard", message: "未連線藍牙裝置，無法貼上")
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            hud?.showToast(symbol: "doc.on.clipboard", message: "剪貼簿冇文字")
            return
        }

        pasteTask?.cancel()
        let plan = SmartPasteEngine.buildPlan(from: text, chunkSize: 20)

        if plan.hasUnsupportedCharacters {
            hud?.showToast(
                symbol: "character.textbox",
                message: "含 \(plan.unsupportedCharacters.count) 個中文/Emoji（藍牙鍵盤無法直輸），只傳送英文及符號",
                duration: 2.6
            )
        } else {
            hud?.showToast(symbol: "doc.on.clipboard.fill", message: "智能貼上中（\(plan.totalCharacters) 字）…")
        }

        guard !plan.chunks.isEmpty else { return }

        isPasting = true
        pasteProgress = 0.0

        pasteTask = Task { @MainActor [weak self] in
            defer {
                self?.isPasting = false
                self?.pasteProgress = 0.0
            }
            let totalChunks = Double(plan.chunks.count)
            for (chunkIndex, chunk) in plan.chunks.enumerated() {
                for stroke in chunk {
                    if Task.isCancelled { return }
                    self?.btManager?.sendKeyboard(modifiers: stroke.modifiers, keyCodes: [stroke.keyCode])
                    try? await Task.sleep(nanoseconds: 14_000_000) // 14ms key hold
                    self?.btManager?.sendKeyboardRelease()
                    try? await Task.sleep(nanoseconds: 14_000_000) // 14ms gap
                }
                self?.pasteProgress = Double(chunkIndex + 1) / totalChunks
                // Brief inter-chunk pause prevents remote BT buffer drops on long text
                try? await Task.sleep(nanoseconds: 45_000_000)
            }
            self?.hud?.showToast(symbol: "checkmark.circle.fill", message: "智能貼上完成")
        }
    }

    func cancelPaste() {
        pasteTask?.cancel()
        isPasting = false
    }

    // MARK: - Global Carbon HotKeys

    private func registerGlobalHotKeys() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                let mgr = Unmanaged<InputCaptureManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    mgr.handleGlobalHotKey(id: hotKeyID.id)
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &hotKeyHandlerRef
        )

        let signature: OSType = 0x4B50554C // 'KPUL'
        // 1: Cmd+Option+K -> Toggle capture
        RegisterEventHotKey(UInt32(kVK_ANSI_K), UInt32(cmdKey | optionKey), EventHotKeyID(signature: signature, id: 1), GetApplicationEventTarget(), 0, &toggleHotKeyRef)
        // 2: Cmd+Option+Space -> Quick Device Switcher HUD
        RegisterEventHotKey(UInt32(kVK_Space), UInt32(cmdKey | optionKey), EventHotKeyID(signature: signature, id: 2), GetApplicationEventTarget(), 0, &switcherHotKeyRef)
        // 3: Cmd+Shift+V -> Smart Paste (when connected)
        RegisterEventHotKey(UInt32(kVK_ANSI_V), UInt32(cmdKey | shiftKey), EventHotKeyID(signature: signature, id: 3), GetApplicationEventTarget(), 0, &pasteHotKeyRef)
    }

    private func handleGlobalHotKey(id: UInt32) {
        switch id {
        case 1:
            toggleCapture(lockMouse: true)
        case 2:
            guard let store = profileStore, let bt = btManager else { return }
            hud?.toggleQuickSwitcher(store: store, btManager: bt) { [weak self] profile in
                store.activeDeviceID = profile.id
                bt.connect(toAddress: profile.id)
                self?.hud?.showToast(symbol: profile.osType.sfSymbol, message: "切換至 \(profile.name)")
            }
        case 3:
            if isCapturing {
                triggerSmartPaste()
            }
        default:
            break
        }
    }
}

/// Transparent borderless overlay window that receives keyboard, mouse, scroll, and trackpad gesture events while capturing.
private final class CaptureOverlayWindow: NSWindow {
    var onKeyEvent: ((NSEvent) -> Void)?
    var onFlagsChanged: ((NSEvent) -> Void)?
    var onMouseEvent: ((NSEvent) -> Void)?
    var onScrollEvent: ((NSEvent) -> Void)?
    var onMagnifyEvent: ((NSEvent) -> Void)?
    var onSwipeEvent: ((NSEvent) -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.backgroundColor = NSColor.black.withAlphaComponent(0.001)
        self.isOpaque = false
        self.level = .screenSaver
        self.acceptsMouseMovedEvents = true
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func keyDown(with event: NSEvent) { onKeyEvent?(event) }
    override func keyUp(with event: NSEvent) { onKeyEvent?(event) }
    override func flagsChanged(with event: NSEvent) { onFlagsChanged?(event) }
    override func mouseMoved(with event: NSEvent) { onMouseEvent?(event) }
    override func mouseDragged(with event: NSEvent) { onMouseEvent?(event) }
    override func rightMouseDragged(with event: NSEvent) { onMouseEvent?(event) }
    override func mouseDown(with event: NSEvent) { onMouseEvent?(event) }
    override func mouseUp(with event: NSEvent) { onMouseEvent?(event) }
    override func rightMouseDown(with event: NSEvent) { onMouseEvent?(event) }
    override func rightMouseUp(with event: NSEvent) { onMouseEvent?(event) }
    override func otherMouseDown(with event: NSEvent) { onMouseEvent?(event) }
    override func otherMouseUp(with event: NSEvent) { onMouseEvent?(event) }
    override func scrollWheel(with event: NSEvent) { onScrollEvent?(event) }
    override func magnify(with event: NSEvent) { onMagnifyEvent?(event) }
    override func swipe(with event: NSEvent) { onSwipeEvent?(event) }
}
