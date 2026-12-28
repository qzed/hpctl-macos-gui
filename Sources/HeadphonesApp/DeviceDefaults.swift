import Foundation

/// Values stored for each pair of headphones, by their ID.
extension UserDefaults {
    func value(_ key: String, for device: String) -> Any? {
        dictionary(forKey: key)?[device]
    }

    func set(_ value: Any?, _ key: String, for device: String) {
        var values = dictionary(forKey: key) ?? [:]
        values[device] = value
        set(values, forKey: key)
    }
}
