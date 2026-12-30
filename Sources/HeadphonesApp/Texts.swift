import Foundation
import HeadphonesCore

/// A message shown instead of something that is not available.
struct Message: Equatable {
    var title: String
    var details: String?
}

extension BluetoothState {
    /// Why no headphones can be shown. Nothing if Bluetooth can be used.
    var message: Message? {
        switch self {
        case .on: nil
        case .unknown: Message(title: "Waiting for Bluetooth…")
        case .off: Message(title: "Bluetooth is turned off")
        case .notPermitted:
            Message(title: "Bluetooth is not allowed", details: "Allow Headphones to use Bluetooth in System Settings.")
        case .unavailable: Message(title: "Bluetooth is not available")
        }
    }
}

extension ConnectionState {
    var isConnected: Bool { self != .disconnected }

    /// Why connecting has failed the last time, also while trying again.
    var error: ErrorInfo? {
        switch self {
        case .connecting(let error): error
        case .failed(let error): error
        case .disconnected, .ready: nil
        }
    }
}

extension ErrorInfo {
    var message: Message {
        switch kind {
        case .notAccepted:
            // The system does not tell the reason, so this is not certain.
            Message(title: "May be in use by another app", details: "Close the other app to use the headphones here.")
        case .noResponse: Message(title: "Not responding")
        case .rejected, .cancelled, .other: Message(title: "Could not connect")
        }
    }

    /// Why a test has not been completed.
    var testMessage: Message {
        let details = switch kind {
        case .rejected: "The headphones refused this. Make sure that you wear both sides."
        case .noResponse: "The headphones are not responding."
        case .notAccepted, .cancelled, .other: "The connection may have been lost."
        }
        return Message(title: "The test was not completed", details: details)
    }

    /// Why a setting could not be changed.
    func message(changing property: Property) -> Message {
        let details: String? = switch kind {
        case .rejected: "The headphones refused this. Some settings can only be changed while wearing them."
        case .noResponse: "The headphones are not responding."
        case .notAccepted, .cancelled, .other: nil
        }
        return Message(title: "Could not change “\(property.label)”", details: details)
    }
}

extension DeviceStatus {
    var title: String { name ?? "Headphones" }

    var symbol: String { battery.contains { $0.part == .left || $0.part == .right } ? "earbuds" : "headphones" }

    /// What to show below the name.
    var details: String? {
        switch state {
        case .connecting: "Connecting…"
        case .ready: remaining
        case .disconnected, .failed: nil
        }
    }

    /// Same if nothing else is shown.
    var summary: String? {
        if let error = state.error { return error.message.title }
        guard state == .ready else { return details }

        // The first battery that will be empty.
        let percent = battery.filter { $0.part != .case }.compactMap(\.percent).min()
        return [percent.map { "\($0)%" }, remaining].compactMap { $0 }.joined(separator: " · ")
    }

    /// For how long the headphones can still be used, i.e. until the first
    /// battery is empty.
    var remaining: String? {
        guard let remaining = battery.filter({ $0.part != .case }).compactMap(\.remaining).min() else { return nil }

        let minutes = Int(remaining / 60)
        return minutes < 60 ? "\(minutes) min left"
            : minutes % 60 == 0 ? "\(minutes / 60) h left"
            : "\(minutes / 60) h \(minutes % 60) min left"
    }
}

extension BatteryLevel {
    var isCharging: Bool { charging == .charging || charging == .chargingWirelessly }

    /// Same limit as macOS has for its own battery.
    var isLow: Bool { !isCharging && percent.map { $0 <= 20 } ?? false }

    var label: String {
        switch part {
        case .device: "Battery"
        case .left: "Left"
        case .right: "Right"
        case .case: "Case"
        }
    }
}
