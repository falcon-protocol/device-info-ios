// Signature stubs of the AVFoundation API the library uses; for typechecking on Linux only.
open class AVAudioSession {
    public struct Port: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let headphones = Port(rawValue: "Headphones")
        public static let lineOut = Port(rawValue: "LineOut")
        public static let usbAudio = Port(rawValue: "USBAudio")
        public static let bluetoothA2DP = Port(rawValue: "BluetoothA2DPOutput")
        public static let bluetoothHFP = Port(rawValue: "BluetoothHFP")
        public static let bluetoothLE = Port(rawValue: "BluetoothLE")
        public static let HDMI = Port(rawValue: "HDMI")
        public static let displayPort = Port(rawValue: "DisplayPort")
        public static let builtInSpeaker = Port(rawValue: "Speaker")
        public static let builtInReceiver = Port(rawValue: "Receiver")
        public static let airPlay = Port(rawValue: "AirPlay")
        public static let carAudio = Port(rawValue: "CarAudio")
    }
    open class func sharedInstance() -> AVAudioSession { AVAudioSession() }
    open var currentRoute: AVAudioSessionRouteDescription { AVAudioSessionRouteDescription() }
}

open class AVAudioSessionRouteDescription {
    open var outputs: [AVAudioSessionPortDescription] { [] }
}

open class AVAudioSessionPortDescription {
    open var portType: AVAudioSession.Port { .builtInSpeaker }
}
