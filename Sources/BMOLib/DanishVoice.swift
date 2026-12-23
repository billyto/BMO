import AVFoundation

/// An installed speech voice, as plain values, so the choice of voice is tested without the system's.
public struct VoiceInfo: Equatable, Hashable, Sendable, Identifiable {
    public enum Quality: Int, Comparable, Sendable {
        case standard = 1, enhanced, premium

        public static func < (lhs: Quality, rhs: Quality) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var identifier: String
    public var name: String
    /// BCP 47, such as `da-DK`.
    public var language: String
    public var quality: Quality

    public var id: String { identifier }

    public init(identifier: String, name: String, language: String, quality: Quality) {
        self.identifier = identifier
        self.name = name
        self.language = language
        self.quality = quality
    }

    /// The name with its quality, e.g. "Sara (Enhanced)". macOS already names its
    /// enhanced and premium voices that way, so the quality isn't added twice.
    public var label: String {
        let suffix: String
        switch quality {
        case .premium: suffix = "Premium"
        case .enhanced: suffix = "Enhanced"
        case .standard: return name
        }
        return name.localizedCaseInsensitiveContains(suffix) ? name : "\(name) (\(suffix))"
    }
}

/// Which voice reads Danish. Same rule as Danki's `DanishVoice`: the best installed Danish
/// voice, unless the user picked one in Settings (`AppSettings.danishVoiceIdentifier`).
public enum DanishVoice {
    /// The best Danish voice in `voices`: premium, then enhanced, then standard; on a tie, the
    /// first identifier, so the choice doesn't depend on the order the system lists them in. Nil
    /// when none is Danish: another language's voice would read Danish with its own sounds.
    public static func best(from voices: [VoiceInfo]) -> VoiceInfo? {
        voices
            .filter(isDanish)
            .max { lhs, rhs in
                lhs.quality == rhs.quality ? lhs.identifier > rhs.identifier : lhs.quality < rhs.quality
            }
    }

    /// The voice to use: `preferred` while it's still an installed Danish voice, else the best.
    public static func resolve(preferred: String?, from voices: [VoiceInfo]) -> VoiceInfo? {
        if let preferred, let voice = voices.first(where: { $0.identifier == preferred }), isDanish(voice) {
            return voice
        }
        return best(from: voices)
    }

    /// The Danish voices to offer in Settings, best first. Voices with the same label (macOS
    /// installs a "compact" and a "super-compact" Sara) are listed once, keeping the first
    /// identifier.
    public static func choices(from voices: [VoiceInfo]) -> [VoiceInfo] {
        let sorted = voices.filter(isDanish).sorted { lhs, rhs in
            if lhs.quality != rhs.quality { return lhs.quality > rhs.quality }
            if lhs.name != rhs.name { return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
            return lhs.identifier < rhs.identifier
        }
        var seen = Set<String>()
        return sorted.filter { seen.insert($0.label).inserted }
    }

    /// `da` or `da-…`, in any case.
    public static func isDanish(_ voice: VoiceInfo) -> Bool {
        let language = voice.language.lowercased()
        return language == "da" || language.hasPrefix("da-") || language.hasPrefix("da_")
    }

    /// The voices installed on this Mac.
    public static func installed() -> [VoiceInfo] {
        AVSpeechSynthesisVoice.speechVoices().map { voice in
            let quality: VoiceInfo.Quality = switch voice.quality {
            case .premium: .premium
            case .enhanced: .enhanced
            default: .standard
            }
            return VoiceInfo(identifier: voice.identifier, name: voice.name, language: voice.language, quality: quality)
        }
    }

    /// The system voice for reading Danish, honouring the user's pick. Falls back to the
    /// default `da-DK` voice if no Danish voice is listed at all.
    public static func speechVoice(preferred: String?) -> AVSpeechSynthesisVoice? {
        if let info = resolve(preferred: preferred, from: installed()),
           let voice = AVSpeechSynthesisVoice(identifier: info.identifier) {
            return voice
        }
        return AVSpeechSynthesisVoice(language: "da-DK")
    }
}
