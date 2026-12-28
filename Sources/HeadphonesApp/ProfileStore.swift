import Foundation
import Observation

/// Curve of the EQ saved by the user, for a single pair of headphones: the same
/// curve sounds different on others.
struct EqualizerProfile: Codable, Identifiable, Equatable {
    let id: UUID

    /// Bluetooth address of the headphones.
    let device: String

    var name: String
    let bands: [String]
    var gains: [Float]

    /// Whether the gains are the same, apart from rounding by the headphones.
    func matches(_ gains: [Float]) -> Bool { self.gains.isClose(to: gains) }
}

extension [Float] {
    func isClose(to other: [Float]) -> Bool {
        count == other.count && zip(self, other).allSatisfy { abs($0 - $1) < 0.01 }
    }
}

/// The saved profiles of all headphones, kept in a file.
@MainActor
@Observable
final class ProfileStore {
    private(set) var profiles: [EqualizerProfile] = []

    /// Why the file could not be read or written, if so.
    private(set) var failure: Message?

    private let url: URL?

    private struct Contents: Codable {
        /// Increased if older versions of the app cannot read it any more.
        var version = 1
        var profiles: [EqualizerProfile]
    }

    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Headphones/equalizer.json")
    }

    /// Read the profiles from a file, which may not exist yet. Does not store
    /// them if there is none.
    init(url: URL?) {
        self.url = url
        load()
    }

    func profile(_ id: UUID) -> EqualizerProfile? { profiles.first { $0.id == id } }

    /// The profiles of the given headphones that fit their current bands.
    func profiles(of device: String, bands: [String]) -> [EqualizerProfile] {
        profiles.filter { $0.device == device && $0.bands == bands }
    }

    /// A name that is not in use yet for these headphones, e.g. `Warm 2`.
    func uniqueName(_ name: String, for device: String, except id: UUID? = nil) -> String {
        let used = Set(profiles.filter { $0.device == device && $0.id != id }.map { $0.name.lowercased() })
        let names = [name] + (2...profiles.count + 2).map { "\(name) \($0)" }
        return names.first { !used.contains($0.lowercased()) }!
    }

    func add(_ name: String, for device: String, bands: [String], gains: [Float]) -> EqualizerProfile {
        let name = uniqueName(name, for: device)
        let profile = EqualizerProfile(id: UUID(), device: device, name: name, bands: bands, gains: gains)
        insert(profile, at: profiles.count)
        return profile
    }

    func insert(_ profile: EqualizerProfile, at index: Int) {
        profiles.insert(profile, at: min(index, profiles.count))
        save()
    }

    /// Returns the position it had.
    func remove(_ id: UUID) -> Int? {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return nil }
        profiles.remove(at: index)
        save()
        return index
    }

    func update(_ id: UUID, _ change: (inout EqualizerProfile) -> Void) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        change(&profiles[index])
        save()
    }

    private func load() {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return }

        do {
            let contents = try JSONDecoder().decode(Contents.self, from: Data(contentsOf: url))
            guard contents.version == 1 else { throw CocoaError(.fileReadUnsupportedScheme) }
            profiles = contents.profiles
        } catch {
            // Keep it, as it is replaced otherwise when saving a profile.
            let name = "equalizer-unreadable-\(Int(Date.now.timeIntervalSince1970)).json"
            try? FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
            failure = Message(title: "Could not read your EQ profiles", details: "The file has been kept as “\(name)”.")
        }
    }

    private func save() {
        guard let url else { return }

        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Contents(profiles: profiles)).write(to: url, options: .atomic)
            failure = nil
        } catch {
            failure = Message(title: "Could not save your EQ profiles", details: error.localizedDescription)
        }
    }
}
