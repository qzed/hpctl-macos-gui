import Foundation
import HeadphonesCore
import Testing

@testable import HeadphonesApp

struct TextTests {
    @Test(arguments: [(30, "30 min left"), (60, "1 h left"), (390, "6 h 30 min left"), (2160, "36 h left")])
    func remaining(minutes: Int, text: String) {
        let level = { BatteryLevel(part: $0, percent: 50, charging: nil, remaining: $1) }
        let seconds = TimeInterval(minutes * 60)

        // The first battery that is empty counts, but not the case.
        let battery = [level(.left, seconds), level(.right, seconds + 600), level(.case, 60)]
        #expect(DeviceStatus(name: nil, state: .ready, battery: battery).remaining == text)
    }

    @Test func remainingNotKnown() {
        let level = BatteryLevel(part: .device, percent: 50, charging: nil, remaining: nil)
        #expect(DeviceStatus(name: nil, state: .ready, battery: [level]).remaining == nil)
    }

    @Test func summary() {
        #expect(buds(.ready).summary == "75% · 6 h 30 min left")
        #expect(buds(.connecting(error: nil)).summary == "Connecting…")
        #expect(DeviceStatus(name: nil, state: .ready, battery: []).summary == "")

        let error = ErrorInfo(kind: .notAccepted, message: "")
        #expect(buds(.failed(error: error)).summary == "May be in use by another app")
        #expect(buds(.connecting(error: error)).summary == "May be in use by another app")
    }

    @Test func symbol() {
        let status = { DeviceStatus(name: nil, state: .ready, battery: $0) }
        let level = { BatteryLevel(part: $0, percent: 50, charging: nil, remaining: nil) }
        #expect(status([level(.left), level(.right)]).symbol == "earbuds")
        #expect(status([level(.device)]).symbol == "headphones")
        #expect(status([]).symbol == "headphones")
    }

    @Test func lowBattery() {
        let isLow = { BatteryLevel(part: .device, percent: $0, charging: $1, remaining: nil).isLow }
        #expect(isLow(20, .notCharging))
        #expect(!isLow(21, .notCharging))
        #expect(!isLow(20, .charging))
        #expect(!isLow(nil, nil))
    }

    /// The reason for a failed attempt is also shown while trying again.
    @Test func error() {
        let error = ErrorInfo(kind: .notAccepted, message: "")
        #expect(ConnectionState.failed(error: error).error == error)
        #expect(ConnectionState.connecting(error: error).error == error)
        #expect(ConnectionState.connecting(error: nil).error == nil)
        #expect(error.message.title == "May be in use by another app")
    }
}
