import Foundation
import ServiceManagement
import Testing

@testable import HeadphonesApp

private final class FakeService: LoginItemService {
    var status = SMAppService.Status.notRegistered

    /// The status after registering, and whether that throws.
    var result = (status: SMAppService.Status.enabled, throws: false)

    func register() throws {
        status = result.status
        if result.throws { throw CocoaError(.fileNoSuchFile) }
    }

    func unregister() { status = .notRegistered }
}

@MainActor
struct LoginItemTests {
    private let service = FakeService()

    @Test func change() {
        let item = LoginItem(service: service)
        #expect(!item.isOn && item.message == nil)
        item.set(true)
        #expect(item.isOn && item.message == nil)

        // In System Settings.
        service.status = .requiresApproval
        #expect(item.message == nil)
        item.refresh()
        #expect(item.isOn && item.message?.title == "Not allowed yet")

        item.set(false)
        #expect(!item.isOn && item.message == nil)
    }

    @Test func failure() {
        let item = LoginItem(service: service)
        service.result = (.notFound, true)
        item.set(true)
        #expect(!item.isOn && item.message?.title == "Could not change this")

        // The user only has to allow it.
        service.result = (.requiresApproval, true)
        item.set(true)
        #expect(item.isOn && item.message?.title == "Not allowed yet")
    }
}
