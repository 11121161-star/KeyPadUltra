import Foundation

/// Bluetooth Classic HID SDP Service Record & Upgraded HID Report Descriptor.
/// Clean-room reconstruction informed by Bluetooth HID 1.1 specification and KeyPad.app protocol analysis.
public enum HIDDescriptor {
    public static let keyboardReportID: UInt8 = 0x01
    public static let consumerReportID: UInt8 = 0x02
    public static let mouseReportID: UInt8 = 0x0A

    /// Bluetooth HID Data | Input report header byte (0xA1)
    public static let btHIDInputHeader: UInt8 = 0xA1

    /// Upgraded HID Report Descriptor:
    /// - Report ID 0x01: Standard 6-KRO Keyboard + Apple Fn vendor byte (0xFF/0x03)
    /// - Report ID 0x02: 14-bit Consumer Control (Home, Back, Menu, Spotlight, Keyboard Toggle, Media, Volume, Brightness, Lock)
    /// - Report ID 0x0A: 3-Button Mouse + Relative X/Y + Vertical Wheel (0x38) + Horizontal AC Pan (0x0C/0x0238)
    public static let reportDescriptorBytes: [UInt8] = [
        // --- Report ID 0x01: Keyboard ---
        0x05, 0x01,       // Usage Page (Generic Desktop)
        0x09, 0x06,       // Usage (Keyboard)
        0xA1, 0x01,       // Collection (Application)
        0x85, 0x01,       //   Report ID (1)
        0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
        0x19, 0xE0,       //   Usage Minimum (224 - Left Control)
        0x29, 0xE7,       //   Usage Maximum (231 - Right GUI)
        0x15, 0x00,       //   Logical Minimum (0)
        0x25, 0x01,       //   Logical Maximum (1)
        0x75, 0x01,       //   Report Size (1)
        0x95, 0x08,       //   Report Count (8)
        0x81, 0x02,       //   Input (Data, Variable, Absolute) - Modifier byte
        0x95, 0x01,       //   Report Count (1)
        0x75, 0x08,       //   Report Size (8)
        0x81, 0x01,       //   Input (Constant) - Reserved byte
        0x05, 0x08,       //   Usage Page (LEDs)
        0x19, 0x01,       //   Usage Minimum (Num Lock)
        0x29, 0x05,       //   Usage Maximum (Kana)
        0x95, 0x05,       //   Report Count (5)
        0x75, 0x01,       //   Report Size (1)
        0x91, 0x02,       //   Output (Data, Variable, Absolute) - LED report
        0x95, 0x01,       //   Report Count (1)
        0x75, 0x03,       //   Report Size (3)
        0x91, 0x01,       //   Output (Constant) - LED padding
        0x05, 0x07,       //   Usage Page (Keyboard/Keypad)
        0x19, 0x00,       //   Usage Minimum (0)
        0x2A, 0xFF, 0x00, //   Usage Maximum (255)
        0x95, 0x06,       //   Report Count (6)
        0x75, 0x08,       //   Report Size (8)
        0x15, 0x00,       //   Logical Minimum (0)
        0x26, 0xFF, 0x00, //   Logical Maximum (255)
        0x81, 0x00,       //   Input (Data, Array) - 6 keycodes
        0x05, 0xFF,       //   Usage Page (Vendor Defined - Apple)
        0x09, 0x03,       //   Usage (0x03 - Fn / Globe key)
        0x75, 0x08,       //   Report Size (8)
        0x95, 0x01,       //   Report Count (1)
        0x81, 0x02,       //   Input (Data, Variable, Absolute)
        0xC0,             // End Collection

        // --- Report ID 0x02: Consumer Control (14 keys + 2 padding bits) ---
        0x05, 0x0C,       // Usage Page (Consumer)
        0x09, 0x01,       // Usage (Consumer Control)
        0xA1, 0x01,       // Collection (Application)
        0x85, 0x02,       //   Report ID (2)
        0x15, 0x00,       //   Logical Minimum (0)
        0x25, 0x01,       //   Logical Maximum (1)
        0x75, 0x01,       //   Report Size (1)
        0x95, 0x0E,       //   Report Count (14)
        0x0A, 0x24, 0x02, //   Bit 0:  AC Back (0x0224)
        0x09, 0x40,       //   Bit 1:  Menu / App Switcher (0x0040)
        0x0A, 0x23, 0x02, //   Bit 2:  AC Home (0x0223)
        0x0A, 0xAE, 0x01, //   Bit 3:  AL Keyboard Layout (0x01AE)
        0x0A, 0x21, 0x02, //   Bit 4:  AC Search / Spotlight (0x0221)
        0x09, 0xB6,       //   Bit 5:  Scan Previous Track (0x00B6)
        0x09, 0xCD,       //   Bit 6:  Play/Pause (0x00CD)
        0x09, 0xB5,       //   Bit 7:  Scan Next Track (0x00B5)
        0x09, 0xE2,       //   Bit 8:  Mute (0x00E2)
        0x09, 0xEA,       //   Bit 9:  Volume Decrement (0x00EA)
        0x09, 0xE9,       //   Bit 10: Volume Increment (0x00E9)
        0x09, 0x30,       //   Bit 11: Power / Lock (0x0030)
        0x09, 0x70,       //   Bit 12: Brightness Decrement (0x0070)
        0x09, 0x6F,       //   Bit 13: Brightness Increment (0x006F)
        0x81, 0x02,       //   Input (Data, Variable, Absolute)
        0x95, 0x01,       //   Report Count (1)
        0x75, 0x02,       //   Report Size (2) - Padding
        0x81, 0x03,       //   Input (Constant, Variable, Absolute)
        0xC0,             // End Collection

        // --- Report ID 0x0A: Upgraded 3-Button Mouse + 2D Trackpad Scroll ---
        0x05, 0x01,       // Usage Page (Generic Desktop)
        0x09, 0x02,       // Usage (Mouse)
        0xA1, 0x01,       // Collection (Application)
        0x85, 0x0A,       //   Report ID (10)
        0x09, 0x01,       //   Usage (Pointer)
        0xA1, 0x00,       //   Collection (Physical)
        0x05, 0x09,       //     Usage Page (Buttons)
        0x19, 0x01,       //     Usage Minimum (Button 1 - Left)
        0x29, 0x03,       //     Usage Maximum (Button 3 - Middle)
        0x15, 0x00,       //     Logical Minimum (0)
        0x25, 0x01,       //     Logical Maximum (1)
        0x95, 0x03,       //     Report Count (3)
        0x75, 0x01,       //     Report Size (1)
        0x81, 0x02,       //     Input (Data, Variable, Absolute)
        0x95, 0x01,       //     Report Count (1)
        0x75, 0x05,       //     Report Size (5) - Button padding
        0x81, 0x03,       //     Input (Constant, Variable, Absolute)
        0x05, 0x01,       //     Usage Page (Generic Desktop)
        0x09, 0x30,       //     Usage (X)
        0x09, 0x31,       //     Usage (Y)
        0x09, 0x38,       //     Usage (Wheel - Vertical Scroll)
        0x15, 0x81,       //     Logical Minimum (-127)
        0x25, 0x7F,       //     Logical Maximum (127)
        0x75, 0x08,       //     Report Size (8)
        0x95, 0x03,       //     Report Count (3)
        0x81, 0x06,       //     Input (Data, Variable, Relative)
        0x05, 0x0C,       //     Usage Page (Consumer)
        0x0A, 0x38, 0x02, //     Usage (AC Pan - Horizontal Scroll)
        0x15, 0x81,       //     Logical Minimum (-127)
        0x25, 0x7F,       //     Logical Maximum (127)
        0x75, 0x08,       //     Report Size (8)
        0x95, 0x01,       //     Report Count (1)
        0x81, 0x06,       //     Input (Data, Variable, Relative)
        0xC0,             //   End Collection
        0xC0              // End Collection
    ]

    public static var reportDescriptorData: Data {
        Data(reportDescriptorBytes)
    }

    /// Generates the IOBluetoothSDPServiceRecord dictionary for registering Mac as a Combo Bluetooth HID Keyboard + Mouse.
    public static func makeSDPServiceDictionary(serviceName: String = "KeyPad Ultra") -> [String: Any] {
        func uintElement(_ bytes: [UInt8]) -> [String: Any] {
            [
                "DataElementSize": 0,
                "DataElementType": 1,
                "DataElementValue": Data(bytes)
            ]
        }

        return [
            "0000 - ServiceRecordHandle": 65536,
            "0001 - ServiceClassIDList": [Data([0x11, 0x24])], // HID Service UUID 0x1124
            "0004 - ProtocolDescriptorList": [
                [Data([0x01, 0x00]), uintElement([0x00, 0x11])], // L2CAP PSM 0x0011 (HID Control)
                [Data([0x00, 0x11])]                             // HIDP
            ],
            "0005 - BrowseGroupList": [Data([0x10, 0x02])],      // Public Browse Root
            "0006 - LanguageBaseAttributeIDList": [
                uintElement([0x65, 0x6E]), // "en"
                uintElement([0x00, 0x6A]), // UTF-8
                uintElement([0x01, 0x00])
            ],
            "0009 - BluetoothProfileDescriptorList": [
                [Data([0x11, 0x24]), uintElement([0x01, 0x01])] // HID Profile 1.1
            ],
            "000D - AdditionalProtocolDList": [
                [
                    [Data([0x01, 0x00]), uintElement([0x00, 0x13])], // L2CAP PSM 0x0013 (HID Interrupt)
                    [Data([0x00, 0x11])]                             // HIDP
                ]
            ],
            "0100 - ServiceName": serviceName,
            "0101 - ServiceDescription": "Bluetooth Keyboard & Trackpad",
            "0102 - ProviderName": "KeyPad Ultra",
            "0201 - HIDParserVersion": uintElement([0x01, 0x11]),
            "0202 - HIDDeviceSubclass": uintElement([0xC0]),         // Combo Keyboard + Pointing Device
            "0203 - HIDCountryCode": uintElement([0x21]),            // US
            "0204 - HIDVirtualCable": true,
            "0205 - HIDReconnectInitiate": true,
            "0206 - HIDDescriptorList": [
                [
                    uintElement([0x22]), // Report Descriptor Type
                    [
                        "DataElementType": 4,
                        "DataElementValue": reportDescriptorData
                    ] as [String: Any]
                ]
            ],
            "0207 - HIDLANGIDBaseList": [
                uintElement([0x04, 0x09]),
                uintElement([0x01, 0x00])
            ],
            "0209 - HIDBatteryPower": true,
            "020A - HIDRemoteWake": true,
            "020B - HIDProfileVersion": uintElement([0x01, 0x00]),
            "020C - HIDSupervisionTimeout": uintElement([0x1F, 0x40]),
            "020D - HIDNormallyConnectable": true,
            "020E - HIDBootDevice": true
        ]
    }
}
