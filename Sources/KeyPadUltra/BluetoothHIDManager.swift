import Foundation
import AppKit
import IOBluetooth
import IOBluetoothUI
import KeyPadCore

enum ConnectionState: Equatable {
    case disconnected
    case connecting(String)
    case connected(address: String, name: String)
    case reconnecting(String)

    var statusText: String {
        switch self {
        case .disconnected: return "未連線"
        case .connecting(let name): return "連線中：\(name)"
        case .connected(_, let name): return "已連線：\(name)"
        case .reconnecting(let name): return "自動重連中：\(name)"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

/// Manages Bluetooth Classic HID SDP registration, L2CAP Control (0x11) & Interrupt (0x13) channels,
/// async write queueing, and wake/disconnect auto-reconnect watchdog (Improvement #6).
@MainActor
final class BluetoothHIDManager: NSObject, ObservableObject {
    @Published private(set) var state: ConnectionState = .disconnected
    @Published private(set) var sdpPublished: Bool = false
    @Published private(set) var lastError: String?
    @Published private(set) var pairedDevices: [IOBluetoothDevice] = []

    private var sdpRecord: IOBluetoothSDPServiceRecord?
    private var controlChannel: IOBluetoothL2CAPChannel?
    private var interruptChannel: IOBluetoothL2CAPChannel?
    private var activeDevice: IOBluetoothDevice?

    private var writeQueue: [Data] = []
    private var isWriting: Bool = false
    private var reconnectTimer: Timer?
    private var reconnectAttempts: Int = 0
    private var lastTargetAddress: String?
    private var wakeObserver: NSObjectProtocol?

    var onToast: ((String, String) -> Void)?
    weak var profileStore: ProfileStore?

    private let hidControlPSM: BluetoothL2CAPPSM = 0x0011
    private let hidInterruptPSM: BluetoothL2CAPPSM = 0x0013

    override init() {
        super.init()
        setupWakeObserver()
    }

    deinit {
        if let obs = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
    }

    /// Publishes the upgraded Combo HID Keyboard+Mouse SDP service record so iOS/iPadOS/Windows/Android recognize this Mac as a Bluetooth HID peripheral.
    func startHIDService() {
        let dict = HIDDescriptor.makeSDPServiceDictionary(serviceName: "KeyPad Ultra")
        if let record = IOBluetoothSDPServiceRecord.publishedServiceRecord(with: dict) {
            sdpRecord = record
            sdpPublished = true
            lastError = nil
        } else {
            sdpPublished = false
            lastError = "無法註冊藍牙 HID 服務，請喺「系統設定 → 隱私權與安全性 → 藍牙」允許 KeyPad Ultra。"
        }

        // Register for incoming L2CAP connections on HID Control (0x11) and Interrupt (0x13)
        IOBluetoothL2CAPChannel.register(
            forChannelOpenNotifications: self,
            selector: #selector(incomingL2CAPChannel(_:channel:)),
            withPSM: hidControlPSM,
            direction: kIOBluetoothUserNotificationChannelDirectionIncoming
        )
        IOBluetoothL2CAPChannel.register(
            forChannelOpenNotifications: self,
            selector: #selector(incomingL2CAPChannel(_:channel:)),
            withPSM: hidInterruptPSM,
            direction: kIOBluetoothUserNotificationChannelDirectionIncoming
        )

        refreshPairedDevices()
    }

    func refreshPairedDevices() {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        pairedDevices = devices
        for dev in devices {
            if let addr = dev.addressString {
                profileStore?.upsert(address: addr, name: dev.name ?? addr)
            }
        }
    }

    /// Opens the macOS native Bluetooth Device Selector to pair & connect a new device.
    func openDevicePicker() {
        guard let selector = IOBluetoothDeviceSelectorController.deviceSelector() else { return }
        selector.setTitle("選擇要控制嘅藍牙裝置")
        selector.setDescriptionText("請先喺配對列表連接裝置，再按「選取」。")
        let result = selector.runModal()
        if result == Int32(kIOBluetoothUISuccess),
           let results = selector.getResults() as? [IOBluetoothDevice],
           let device = results.first {
            if let addr = device.addressString {
                profileStore?.upsert(address: addr, name: device.name ?? addr)
                profileStore?.activeDeviceID = addr
            }
            connect(to: device)
        }
    }

    func connect(toAddress address: String) {
        if let existing = pairedDevices.first(where: { $0.addressString == address }) {
            connect(to: existing)
            return
        }
        if let dev = IOBluetoothDevice(addressString: address) {
            connect(to: dev)
        }
    }

    func connect(to device: IOBluetoothDevice) {
        stopReconnectTimer()
        disconnectCurrentChannels()

        let name = device.name ?? device.addressString ?? "藍牙裝置"
        let addr = device.addressString ?? ""
        activeDevice = device
        lastTargetAddress = addr
        state = .connecting(name)
        lastError = nil

        var ctrl: IOBluetoothL2CAPChannel?
        let ctrlStatus = device.openL2CAPChannelAsync(&ctrl, withPSM: hidControlPSM, delegate: self)
        if ctrlStatus == kIOReturnSuccess, let ch = ctrl {
            controlChannel = ch
        }

        var intr: IOBluetoothL2CAPChannel?
        let intrStatus = device.openL2CAPChannelAsync(&intr, withPSM: hidInterruptPSM, delegate: self)
        if intrStatus == kIOReturnSuccess, let ch = intr {
            interruptChannel = ch
        }

        if ctrlStatus != kIOReturnSuccess && intrStatus != kIOReturnSuccess {
            state = .disconnected
            lastError = "連線失敗（錯誤碼 \(intrStatus)）。請確認目標裝置已開啟藍牙並配對。"
            scheduleReconnectIfNeeded()
        }
    }

    func disconnect() {
        stopReconnectTimer()
        lastTargetAddress = nil
        disconnectCurrentChannels()
        activeDevice?.closeConnection()
        activeDevice = nil
        state = .disconnected
        onToast?("wifi.slash", "已中斷藍牙連線")
    }

    private func disconnectCurrentChannels() {
        controlChannel?.setDelegate(nil)
        controlChannel?.close()
        controlChannel = nil
        interruptChannel?.setDelegate(nil)
        interruptChannel?.close()
        interruptChannel = nil
        writeQueue.removeAll()
        isWriting = false
    }

    // MARK: - HID Report Transmission with Async Write Queue

    func sendReport(_ bytes: [UInt8]) {
        guard interruptChannel != nil else { return }
        writeQueue.append(Data(bytes))
        flushWriteQueue()
    }

    func sendKeyboard(modifiers: HIDModifiers, keyCodes: [UInt8], fnPressed: Bool = false) {
        sendReport(HIDReportEncoder.keyboardReport(modifiers: modifiers, keyCodes: keyCodes, fnPressed: fnPressed))
    }

    func sendKeyboardRelease() {
        sendReport(HIDReportEncoder.keyboardReleaseReport())
    }

    func sendConsumerTap(_ key: ConsumerKey) {
        sendReport(HIDReportEncoder.consumerReport(key: key))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
            self?.sendReport(HIDReportEncoder.consumerReport(key: nil))
        }
    }

    func sendMouse(buttons: MouseButtons, dx: Int, dy: Int, wheelY: Int = 0, wheelX: Int = 0) {
        sendReport(HIDReportEncoder.mouseReport(buttons: buttons, dx: dx, dy: dy, wheelY: wheelY, wheelX: wheelX))
    }

    private func flushWriteQueue() {
        guard !isWriting, !writeQueue.isEmpty, let channel = interruptChannel else { return }
        isWriting = true
        let packet = writeQueue.removeFirst()
        var mutable = [UInt8](packet)
        let status = channel.writeAsync(&mutable, length: UInt16(mutable.count), refcon: nil)
        if status != kIOReturnSuccess {
            isWriting = false
            // Drop stale mouse moves if congested, keep queue healthy
            if writeQueue.count > 64 {
                writeQueue.removeFirst(writeQueue.count - 16)
            }
        }
    }

    // MARK: - Auto-Reconnect Watchdog (Improvement #6)

    private func setupWakeObserver() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleSystemWake()
            }
        }
    }

    private func handleSystemWake() {
        guard profileStore?.autoReconnectEnabled == true,
              let addr = lastTargetAddress ?? profileStore?.activeDeviceID else { return }
        reconnectAttempts = 0
        onToast?("arrow.triangle.2.circlepath", "喚醒後自動重連藍牙裝置…")
        connect(toAddress: addr)
    }

    private func scheduleReconnectIfNeeded() {
        guard profileStore?.autoReconnectEnabled == true,
              let addr = lastTargetAddress,
              reconnectAttempts < 6 else { return }

        reconnectAttempts += 1
        let delay = min(15.0, pow(1.8, Double(reconnectAttempts)))
        let name = activeDevice?.name ?? addr
        state = .reconnecting(name)

        reconnectTimer?.invalidate()
        reconnectTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.connect(toAddress: addr)
            }
        }
    }

    private func stopReconnectTimer() {
        reconnectTimer?.invalidate()
        reconnectTimer = nil
    }

    // MARK: - Incoming L2CAP Notification

    @objc private func incomingL2CAPChannel(_ notification: IOBluetoothUserNotification, channel: IOBluetoothL2CAPChannel) {
        channel.setDelegate(self)
        if channel.psm == hidControlPSM {
            controlChannel = channel
        } else if channel.psm == hidInterruptPSM {
            interruptChannel = channel
        }
        if let dev = channel.device {
            activeDevice = dev
            let addr = dev.addressString ?? ""
            let name = dev.name ?? addr
            lastTargetAddress = addr
            profileStore?.upsert(address: addr, name: name)
            profileStore?.activeDeviceID = addr
            state = .connected(address: addr, name: name)
            reconnectAttempts = 0
            onToast?("checkmark.circle.fill", "已連線至 \(name)")
        }
    }
}

// MARK: - IOBluetoothL2CAPChannelDelegate

extension BluetoothHIDManager: IOBluetoothL2CAPChannelDelegate {
    nonisolated func l2capChannelOpenComplete(_ l2capChannel: IOBluetoothL2CAPChannel!, status error: IOReturn) {
        Task { @MainActor in
            if error == kIOReturnSuccess {
                let addr = l2capChannel.device?.addressString ?? ""
                let name = l2capChannel.device?.name ?? addr
                self.state = .connected(address: addr, name: name)
                self.reconnectAttempts = 0
                self.onToast?("antenna.radiowaves.left.and.right", "已連線：\(name)")
            } else {
                self.state = .disconnected
                self.lastError = "L2CAP 連線失敗（\(error)）"
                self.scheduleReconnectIfNeeded()
            }
        }
    }

    nonisolated func l2capChannelWriteComplete(_ l2capChannel: IOBluetoothL2CAPChannel!, refcon: UnsafeMutableRawPointer!, status error: IOReturn) {
        Task { @MainActor in
            self.isWriting = false
            self.flushWriteQueue()
        }
    }

    nonisolated func l2capChannelData(_ l2capChannel: IOBluetoothL2CAPChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        // Respond to HID Control Channel handshake (GET_PROTOCOL / SET_PROTOCOL / HID_CONTROL) with 0x00 SUCCESSFUL
        guard l2capChannel.psm == 0x0011, dataLength >= 1 else { return }
        let header = dataPointer.load(as: UInt8.self)
        let messageType = header & 0xF0
        if messageType == 0x60 || messageType == 0x70 || messageType == 0x10 {
            var ack: [UInt8] = [0x00] // HANDSHAKE: Successful
            _ = l2capChannel.writeAsync(&ack, length: 1, refcon: nil)
        }
    }

    nonisolated func l2capChannelClosed(_ l2capChannel: IOBluetoothL2CAPChannel!) {
        Task { @MainActor in
            if l2capChannel == self.interruptChannel {
                self.interruptChannel = nil
            } else if l2capChannel == self.controlChannel {
                self.controlChannel = nil
            }
            if self.interruptChannel == nil && self.controlChannel == nil {
                self.state = .disconnected
                self.scheduleReconnectIfNeeded()
            }
        }
    }
}
