import CoreAudio

/// The sound output selected in macOS.
enum AudioOutput {
    /// Whether sound is played on the headphones with the given Bluetooth address.
    static func isSelected(address: String) -> Bool {
        selectedID.map { matches($0, address: address) } ?? false
    }

    /// The IDs of Bluetooth devices look like `01-23-45-67-89-AB:output`.
    static func matches(_ id: String, address: String) -> Bool {
        id.uppercased().hasPrefix(address.uppercased().replacing(":", with: "-"))
    }

    private static var selectedID: String? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let device = read(kAudioHardwarePropertyDefaultOutputDevice, of: system, AudioObjectID(kAudioObjectUnknown)),
            let id = read(kAudioDevicePropertyDeviceUID, of: device, nil as Unmanaged<CFString>?)
        else { return nil }
        return id?.takeRetainedValue() as String?
    }

    private static func read<Value>(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID, _ initial: Value
    ) -> Value? {
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var value = initial
        var size = UInt32(MemoryLayout<Value>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }
}
