import Foundation
import Testing

@testable import HeadphonesApp

@MainActor
struct ProfileStoreTests {
    private let bands = ["Bass", "Treble"]

    private func withFile(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder.appending(path: "Headphones/equalizer.json"))
    }

    @Test func stored() throws {
        try withFile { url in
            let store = ProfileStore(url: url)
            #expect(store.profiles.isEmpty && store.failure == nil)

            let warm = store.add("Warm", for: "1", bands: bands, gains: [2.5, -0.1])
            let other = store.add("Other", for: "1", bands: ["1 kHz"], gains: [1])
            store.update(warm.id) { $0.gains = [3, -0.1] }

            let read = ProfileStore(url: url)
            #expect(read.profiles == store.profiles && read.failure == nil)
            #expect(read.profiles(of: "1", bands: bands).map(\.gains) == [[3, -0.1]])

            #expect(read.remove(other.id) == 1 && read.remove(other.id) == nil)
            #expect(ProfileStore(url: url).profiles.map(\.name) == ["Warm"])
        }
    }

    /// The file is not replaced if it cannot be read.
    @Test(arguments: ["{", #"{"version": 2, "profiles": []}"#])
    func unreadable(contents: String) throws {
        try withFile { url in
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)

            let store = ProfileStore(url: url)
            #expect(store.profiles.isEmpty && store.failure != nil)
            _ = store.add("Warm", for: "1", bands: bands, gains: [1, 1])

            let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(files.count == 2 && files.first?.hasPrefix("equalizer-unreadable-") == true)
            #expect(try String(contentsOf: folder.appending(path: files[0]), encoding: .utf8) == contents)
        }
    }

    @Test func notWritable() throws {
        let store = ProfileStore(url: URL(filePath: "/dev/null/equalizer.json"))
        _ = store.add("Warm", for: "1", bands: bands, gains: [1, 1])
        #expect(store.failure?.title == "Could not save your EQ profiles")
        #expect(store.profiles.count == 1)
    }

    @Test func uniqueName() {
        let store = ProfileStore(url: nil)
        let first = store.add("Warm", for: "1", bands: bands, gains: [1, 1])
        #expect(store.add("warm", for: "1", bands: bands, gains: [1, 1]).name == "warm 2")
        #expect(store.uniqueName("Warm", for: "1") == "Warm 3")
        #expect(store.uniqueName("Warm", for: "2") == "Warm")
        #expect(store.uniqueName("WARM", for: "1", except: first.id) == "WARM")
    }
}
