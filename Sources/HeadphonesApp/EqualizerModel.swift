import Foundation
import HeadphonesCore
import Observation

/// The profiles of the user for the EQ of headphones.
///
/// Headphones only know a single custom curve, and nothing about profiles. So
/// this remembers which one has been selected, and compares it with the curve to
/// tell whether that has been changed. Changes are applied to the headphones right
/// away, but only change the profile once saved.
@MainActor
@Observable
final class EqualizerModel {
    enum Current: Equatable {
        /// One of the headphones.
        case preset

        case profile(EqualizerProfile)

        /// Curve that is not saved as profile.
        case unsaved
    }

    enum Target: Equatable {
        case preset(PropertyValue)
        case profile(UUID)
        case new
    }

    enum Mode: Equatable {
        case normal

        /// The user enters a name for the current profile.
        case naming

        /// Whether to save the changed curve before switching.
        case asking(Target)
    }

    private struct Deleted {
        let name: String
        let gains: [Float]
        let profile: (EqualizerProfile, index: Int)?
    }

    private(set) var mode = Mode.normal

    /// The name being entered.
    var draft = ""

    /// What has been deleted last, until something else is selected.
    private var deleted: Deleted?

    /// The profile selected last, even while a preset is selected.
    private var selection: UUID? {
        didSet { store(selection?.uuidString, key: Self.selectionKey) }
    }

    /// The last curve of the headphones, to notice if it is changed while the app
    /// is not connected.
    private var known: [Float]? {
        didSet { if known != oldValue { store(known, key: Self.knownKey) } }
    }

    /// Curves this app has set lately, which may not have been applied yet.
    @ObservationIgnored private var applied: [[Float]] = [] {
        didSet { if applied.count > 20 { applied.removeFirst() } }
    }

    /// The preset that was selected before changing the curve.
    private var origin: PropertyValue?

    @ObservationIgnored private unowned let device: DeviceModel
    private let profiles: ProfileStore
    private let defaults: UserDefaults

    private static let selectionKey = "equalizerProfiles"
    private static let knownKey = "equalizerCurves"
    private static let newName = "My EQ"

    init(_ device: DeviceModel, profiles: ProfileStore, defaults: UserDefaults) {
        self.device = device
        self.profiles = profiles
        self.defaults = defaults
        selection = (defaults.dictionary(forKey: Self.selectionKey)?[device.id] as? String).flatMap(UUID.init)
        known = defaults.dictionary(forKey: Self.knownKey)?[device.id] as? [Float]
    }

    private func store(_ value: Any?, key: String) {
        var values = defaults.dictionary(forKey: key) ?? [:]
        values[device.id] = value
        defaults.set(values, forKey: key)
    }

    // MARK: Current state

    /// Presets and curve of the headphones, if these have an EQ.
    var equalizer: Equalizer? { Equalizer(device.status) }

    private var curve: EqualizerCurve? { equalizer?.curve }

    var current: Current {
        guard let equalizer, let curve = equalizer.curve, equalizer.isCurveUsed else { return .preset }

        let profiles = profiles.profiles(of: device.id, bands: curve.bands)
        if let profile = profiles.first(where: { $0.id == selection }) {
            return .profile(profile)
        }
        if equalizer.isPresetSelected {
            return .preset
        }
        return profiles.first { $0.matches(curve.gains) }.map(Current.profile) ?? .unsaved
    }

    /// The gains to show. Flat for presets whose gains are not known.
    var gains: [Float] {
        guard let equalizer, let curve = equalizer.curve else { return [] }
        return current == .preset ? equalizer.presetGains ?? curve.gains.map { _ in 0 } : curve.gains
    }

    /// Whether the headphones use these gains.
    var areGainsKnown: Bool { current != .preset || equalizer?.presetGains != nil }

    /// Whether there is something to save.
    var isChanged: Bool {
        switch current {
        case .preset: false
        case .profile(let profile): !profile.matches(gains)
        case .unsaved: true
        }
    }

    /// The profiles of these headphones.
    var available: [EqualizerProfile] { curve.map { profiles.profiles(of: device.id, bands: $0.bands) } ?? [] }

    /// Name of what is selected.
    var name: String {
        switch current {
        case .preset: equalizer?.presetLabel ?? "Unknown"
        case .profile(let profile): profile.name
        case .unsaved: profiles.uniqueName(Self.newName, for: device.id)
        }
    }

    var deletedName: String? { deleted?.name }

    /// Whether there is a state to go back to.
    var canRestore: Bool {
        if deleted != nil { return true }
        guard isChanged else { return false }
        return current != .unsaved || origin != nil
    }

    var failure: Message? { profiles.failure }

    // MARK: Actions

    /// Select a preset or profile. Asks first if the current one has been changed.
    func choose(_ target: Target) {
        if isSelected(target) {
            mode = .normal
        } else if isChanged {
            mode = .asking(target)
        } else {
            select(target)
        }
    }

    func isSelected(_ target: Target) -> Bool {
        switch (target, current) {
        case (.preset(let value), .preset): value == equalizer?.selected
        case (.profile(let id), .profile(let profile)): id == profile.id
        default: false
        }
    }

    /// Answer whether to save the curve before switching.
    func answer(save: Bool) {
        guard case .asking(let target) = mode else { return }
        if save {
            storeCurrent()
        }
        select(target)
    }

    /// Change the curve while the user drags it.
    func adjust(_ gains: [Float]) {
        guard let curve else { return }
        prepareChange()
        applied.append(gains)
        device.adjust(curve.property, to: .gains(gains: gains))
    }

    /// Called once the user is done.
    func finishAdjusting(_ gains: [Float]) {
        guard let equalizer, let curve = equalizer.curve else { return }
        prepareChange()

        if !equalizer.isCurveUsed, curve.gains.isClose(to: gains) {
            selectCurve(of: equalizer)
        } else {
            applied.append(gains)
            device.finishAdjusting(curve.property, to: .gains(gains: gains))
        }
    }

    func resetToFlat() {
        finishAdjusting(gains.map { _ in 0 })
    }

    /// Save the current curve. Asks for a name if it is new.
    func save() {
        let isNew = current == .unsaved
        storeCurrent()
        if isNew {
            rename()
        }
    }

    /// Go back to the saved curve, or to what has been deleted.
    func restore() {
        if let deleted {
            if let (profile, index) = deleted.profile {
                profiles.insert(profile, at: index)
            }
            self.deleted = nil
            apply(deleted.gains, selecting: deleted.profile?.0.id)
        } else if case .profile(let profile) = current {
            apply(profile.gains, selecting: profile.id)
        } else if let origin {
            select(.preset(origin))
        }
    }

    /// Copy the current curve to a new profile. The current one stays as saved.
    func duplicate() {
        guard let curve, case .profile(let profile) = current else { return }
        selection = profiles.add(profile.name, for: device.id, bands: curve.bands, gains: gains).id
        rename()
    }

    func delete() {
        guard let equalizer, let first = equalizer.presets.first else { return }
        let deleted: Deleted

        switch current {
        case .preset: return
        case .profile(let profile):
            guard let index = profiles.remove(profile.id) else { return }
            deleted = Deleted(name: profile.name, gains: gains, profile: (profile, index))
        case .unsaved:
            deleted = Deleted(name: name, gains: gains, profile: nil)
        }

        select(.preset(first.value))
        self.deleted = deleted
    }

    func rename() {
        guard case .profile(let profile) = current else { return }
        draft = profile.name
        mode = .naming
    }

    /// Use the name that has been entered, if there is any.
    func finishNaming() {
        guard mode == .naming else { return }
        mode = .normal

        let name = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, case .profile(let profile) = current, name != profile.name else { return }
        profiles.update(profile.id) { [name = profiles.uniqueName(name, for: device.id, except: profile.id)] in $0.name = name }
    }

    func cancelNaming() {
        mode = .normal
    }

    /// The curve and whether it has been changed stay as they are.
    func menuClosed() {
        finishNaming()
        mode = .normal
        deleted = nil
    }

    /// Has to be called for each new status of the headphones.
    func statusChanged() {
        guard device.status.state == .ready, let equalizer, let curve = equalizer.curve, !curve.property.isPending
        else { return }

        // Changing the curve would replace one that has been set by other means,
        // e.g. the app of the vendor. It can be seen while it is selected.
        let isKnown = (applied + [known ?? []]).contains { $0.isClose(to: curve.gains) }
        if !equalizer.isCurveUsed, !curve.isFlat, !isKnown, !available.contains(where: { $0.matches(curve.gains) }) {
            _ = profiles.add(Self.newName, for: device.id, bands: curve.bands, gains: curve.gains)
        }
        known = curve.gains
    }

    // MARK: Helpers

    private func select(_ target: Target) {
        mode = .normal
        deleted = nil
        origin = nil

        switch target {
        case .preset(let value):
            guard let preset = equalizer?.preset else { return }
            let previous = selection
            selection = nil
            device.set(preset, to: value) { [weak self] in self?.selectionFailed(nil, previous: previous) }
        case .profile(let id):
            guard let profile = profiles.profile(id) else { return }
            apply(profile.gains, selecting: id)
        case .new:
            guard let curve else { return }
            let profile = profiles.add(Self.newName, for: device.id, bands: curve.bands, gains: curve.gains.map { _ in 0 })
            apply(profile.gains, selecting: profile.id)
            draft = profile.name
            mode = .naming
        }
    }

    private func apply(_ gains: [Float], selecting id: UUID?) {
        guard let equalizer, let curve = equalizer.curve else { return }
        let previous = selection
        selection = id

        let failed: @MainActor () -> Void = { [weak self] in self?.selectionFailed(id, previous: previous) }

        if !curve.gains.isClose(to: gains) {
            applied.append(gains)
            device.set(curve.property, to: .gains(gains: gains), failed: failed)
        } else if !equalizer.isCurveUsed {
            selectCurve(of: equalizer, failed: failed)
        }
    }

    /// Use the curve the headphones have, without storing it again.
    private func selectCurve(of equalizer: Equalizer, failed: @escaping @MainActor () -> Void = {}) {
        guard let preset = equalizer.preset, let custom = equalizer.custom else { return }
        device.set(preset, to: custom, failed: failed)
    }

    /// The headphones still use what was selected before.
    private func selectionFailed(_ id: UUID?, previous: UUID?) {
        if selection == id {
            selection = previous
        }
    }

    /// Remember what the curve belongs to before it is changed.
    private func prepareChange() {
        deleted = nil
        mode = .normal

        switch current {
        case .preset:
            selection = nil
            origin = equalizer?.selected
        case .profile(let profile):
            // Otherwise, this would only be known as long as the gains match.
            if selection != profile.id { selection = profile.id }
        case .unsaved: break
        }
    }

    private func storeCurrent() {
        guard let curve else { return }

        switch current {
        case .preset: break
        case .profile(let profile): profiles.update(profile.id) { $0.gains = curve.gains }
        case .unsaved: selection = profiles.add(Self.newName, for: device.id, bands: curve.bands, gains: curve.gains).id
        }
        origin = nil
    }
}
