import Foundation
import HeadphonesCore
import Observation

/// State of the app, kept up to date by the manager.
@MainActor
@Observable
final class AppModel {
    private(set) var bluetooth = BluetoothState.unknown

    /// All headphones that have been found, including those not connected.
    private(set) var devices: [DeviceModel] = []

    /// IDs of the headphones that only show a summary while there are others.
    private(set) var collapsed: Set<String> {
        didSet { defaults.set(collapsed.sorted(), forKey: Self.collapsedKey) }
    }

    private static let collapsedKey = "collapsedDevices"

    private let manager: HeadphonesManager
    private let profiles: ProfileStore
    private let defaults: UserDefaults
    private var tasks: [Task<Void, Never>] = []

    init(manager: HeadphonesManager, profiles: ProfileStore, defaults: UserDefaults = .standard) {
        self.manager = manager
        self.profiles = profiles
        self.defaults = defaults
        collapsed = Set(defaults.stringArray(forKey: Self.collapsedKey) ?? [])
    }

    /// Headphones connected to this Mac, even if their settings are not available.
    var connected: [DeviceModel] { devices.filter(\.status.state.isConnected) }

    var notConnected: [DeviceModel] { devices.filter { !$0.status.state.isConnected } }

    /// Headphones to show in the settings window. They stay there while they are not
    /// connected, as they disconnect for a moment when changing some settings.
    var configurable: [DeviceModel] {
        devices.filter { $0.status.state.isConnected || !$0.status.properties.isEmpty }
    }

    /// Whether headphones can be collapsed, which is of no use for single ones.
    var isCollapsible: Bool { connected.count > 1 }

    func isCollapsed(_ device: DeviceModel) -> Bool {
        isCollapsible && collapsed.contains(device.id)
    }

    /// Collapse or expand headphones, also for the next time they are connected.
    func toggleCollapsed(_ device: DeviceModel) {
        collapsed.formSymmetricDifference([device.id])
    }

    /// Start looking for headphones. Asks for permission the first time.
    func start() {
        manager.start()
        guard tasks.isEmpty else { return }

        let (bluetooth, devices) = (manager.bluetoothUpdates(), manager.deviceUpdates())
        tasks = [
            Task { [weak self] in await bluetooth.forEach { self?.bluetooth = $0 } },
            Task { [weak self] in await devices.forEach { self?.update($0) } },
        ]
    }

    /// Disconnect from all headphones.
    func stop() async {
        await manager.stop()
        tasks.forEach { $0.cancel() }
        tasks = []
        update([])
    }

    /// Bring everything up to date that is not reported by itself.
    func refresh() {
        if bluetooth == .notPermitted {
            manager.start()
        }
        for device in devices where device.status.state == .ready {
            device.refresh()
        }
    }

    func menuClosed() {
        devices.forEach { $0.equalizer.menuClosed() }
    }

    private func update(_ found: [HeadphonesDevice]) {
        let known = Dictionary(uniqueKeysWithValues: devices.map { ($0.id, $0) })
        let current = found.map { known[$0.address()] ?? DeviceModel($0, profiles: profiles, defaults: defaults) }

        let ids = Set(current.map(\.id))
        for device in devices where !ids.contains(device.id) {
            device.close()
        }
        devices = current
    }
}

/// State of headphones, kept up to date by the manager.
@MainActor
@Observable
final class DeviceModel: Identifiable {
    /// Bluetooth address.
    nonisolated let id: String

    private(set) var status: DeviceStatus {
        didSet {
            rememberModel()
            if status.state == .ready, oldValue.state != .ready { findColor() }
            equalizer.statusChanged()
        }
    }

    /// Name of the model. The headphones only tell this once connected, so this is
    /// also stored for the next time the app is started.
    private(set) var model: String?

    /// Name of the color, stored as well. Not known for all headphones.
    private(set) var color: String?

    /// Set right after everything else.
    private(set) var equalizer: EqualizerModel!

    let tests: TestModel

    /// Why the last change of a setting has failed, if so.
    private(set) var failure: Message?

    /// Information that does not change, once it has been read.
    private(set) var details: [Detail] = []

    /// Change that the user has to confirm, as the headphones restart for it.
    private(set) var unconfirmed: (property: Property, value: PropertyValue)?

    private let device: HeadphonesDevice
    private let defaults: UserDefaults
    private var task: Task<Void, Never>?

    private static let modelKey = "models"
    private static let colorKey = "colors"

    init(_ device: HeadphonesDevice, profiles: ProfileStore, defaults: UserDefaults) {
        self.device = device
        self.defaults = defaults
        let id = device.address()
        self.id = id
        tests = TestModel(device) { AudioOutput.isSelected(address: id) }
        status = device.status()
        model = defaults.value(Self.modelKey, for: id) as? String
        color = defaults.value(Self.colorKey, for: id) as? String
        rememberModel()
        equalizer = EqualizerModel(self, profiles: profiles, defaults: defaults)
        equalizer.statusChanged()

        let updates = device.statusUpdates()
        task = Task { [weak self] in
            await updates.forEach { status in
                // There are also updates for values that are not shown.
                if let self, self.status != status { self.status = status }
            }
        }
        if status.state == .ready { findColor() }
    }

    private func rememberModel() {
        guard let current = status.model, current != model else { return }
        model = current
        defaults.set(current, Self.modelKey, for: id)
    }

    /// The color is one of the details. It never changes, so only read these once.
    private func findColor() {
        if color == nil { Task { await loadDetails() } }
    }

    /// Stop keeping this up to date.
    func close() {
        task?.cancel()
        tests.stop()
    }

    func refresh() {
        failure = nil
        Task { await device.refresh() }
    }

    /// Change a setting. The new value is shown right away, and the previous one
    /// again if this fails, which also calls the given function.
    func set(_ property: Property, to value: PropertyValue, failed: @escaping @MainActor () -> Void = {}) {
        failure = nil

        let change = device.set(id: property.id, value: value)
        status = device.status()

        Task {
            guard let error = await change.error(), error.kind != .cancelled else { return }
            failure = error.message(changing: property)
            failed()
        }
    }

    /// Same as `set`, but asks first if the headphones have to restart.
    func change(_ property: Property, to value: PropertyValue) {
        if property.interruption == .restart {
            unconfirmed = (property, value)
        } else {
            set(property, to: value)
        }
    }

    func confirm(_ isConfirmed: Bool) {
        if isConfirmed, let unconfirmed {
            set(unconfirmed.property, to: unconfirmed.value)
        }
        unconfirmed = nil
    }

    /// Does nothing if these have been read already.
    func loadDetails() async {
        guard details.isEmpty else { return }
        details = await device.details()

        if let current = details.first(where: { $0.id == KnownDetail.color })?.value, current != color {
            color = current
            defaults.set(current, Self.colorKey, for: id)
        }
    }

    /// Apply a value while the user moves a control. Does not show it, as the
    /// control does so itself.
    func adjust(_ property: Property, to value: PropertyValue) {
        // There may be no preview right now, even if there is one in general.
        if property.hasPreview {
            if property.isPreviewable { device.preview(id: property.id, value: value) }
        } else {
            set(property, to: value)
        }
    }

    /// Store the value once the user has stopped moving the control.
    func finishAdjusting(_ property: Property, to value: PropertyValue) {
        let current = status.properties.first { $0.id == property.id }

        // Previews have to be stored, even if the value is the same as before.
        if property.hasPreview || current?.value != value {
            set(property, to: value)
        }
    }

    func retry() {
        device.retry()
    }
}
