import Observation
import ServiceManagement

/// Whether the app is started when logging in. This is up to the system, where
/// the user can change it as well.
@MainActor
@Observable
final class LoginItem {
    private(set) var status: SMAppService.Status

    /// Why it could not be changed, if so.
    private(set) var failure: Message?

    private let service: any LoginItemService

    init(service: any LoginItemService = SMAppService.mainApp) {
        self.service = service
        status = service.status
    }

    /// Also if the user still has to allow it.
    var isOn: Bool { status == .enabled || status == .requiresApproval }

    var message: Message? {
        if let failure { return failure }
        guard status == .requiresApproval else { return nil }
        return Message(title: "Not allowed yet", details: "Turn on Headphones under Login Items in System Settings.")
    }

    func set(_ isOn: Bool) {
        failure = nil
        do {
            if isOn { try service.register() } else { try service.unregister() }
        } catch {
            // Registering fails like this if it only has to be allowed.
            if service.status != .requiresApproval {
                failure = Message(title: "Could not change this", details: error.localizedDescription)
            }
        }
        status = service.status
    }

    /// Has to be called when showing it, as there are no notifications.
    func refresh() {
        if status != service.status {
            status = service.status
            failure = nil
        }
    }
}

protocol LoginItemService {
    var status: SMAppService.Status { get }

    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}
