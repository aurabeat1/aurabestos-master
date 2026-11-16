import Foundation

// Ports the enums and small value types declared in data/settings/AppSettings.kt.
// Raw values are the Android enum names: they are what is persisted and what a backup carries.

/// Audio quality tiers for AuraBeat iOS, from low-bitrate streaming to ultra-high-resolution.
///
/// Maps to the ``QualityTier`` enum for detailed format information.
/// One per kind of connection (see ``AppSettings/audioQualityWifi`` and
/// ``AppSettings/audioQualityCellular``).
///
/// On the YouTube path, each tier indicates the target format; what tells them apart is which
/// other sources may answer *before* YouTube is asked (``permits(_:)``):
/// - UltraHiRes: bit-perfect 24/192 FLAC/ALAC
/// - HiRes: bit-perfect 24/96 FLAC/ALAC
/// - Lossless: bit-perfect 16/44.1 FLAC/ALAC
/// - VeryHigh: 320 kbps MP3
/// - High: 256 kbps AAC
/// - Normal: 128 kbps AAC
/// - Low: 64 kbps AAC (speech/low-data)
/// - SpatialAtmos: Dolby Atmos spatial audio
/// - SpatialSony: Sony 360° Reality Audio
/// - Custom: user-defined tier
public enum AudioQuality: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    /// Low-quality streaming at 64 kbps AAC (speech, low-data mode)
    case low = "LOW"
    /// Normal quality at 128 kbps AAC (default streaming)
    case normal = "MEDIUM"
    /// High quality at 256 kbps AAC (critical listening)
    case high = "HIGH"
    /// Very high quality at 320 kbps MP3 (maximum lossy)
    case veryHigh = "VERY_HIGH"
    /// Lossless at 16-bit/44.1 kHz FLAC/ALAC (CD fidelity)
    case lossless = "LOSSLESS"
    /// Hi-Res Lossless at 24-bit/48 kHz FLAC/ALAC (high-resolution lossless)
    case hiResLossless = "HI_RES_LOSSLESS"
    /// Hi-Res Audio at 24-bit/96 kHz FLAC/ALAC (premium high-resolution)
    case hiResAudio = "HI_RES_AUDIO"
    /// Ultra Hi-Res at 24-bit/192 kHz FLAC/ALAC (ultimate resolution)
    case ultraHiRes = "ULTRA_HI_RES"
    /// Dolby Atmos spatial audio at 48 kHz/16-bit AAC-based
    case dolbyAtmos = "DOLBY_ATMOS"
    /// Sony 360° Reality Audio at 44.1/96 kHz/16-24-bit ATRAC-based
    case spatialSony = "SPATIAL_SONY"
    /// Custom user-defined quality tier
    case custom = "CUSTOM"

    public var id: String { rawValue }

    // MARK: - Bitrate & Format Properties

    /// The target bitrate in kbps (``Double.greatestFiniteMagnitude`` for bit-perfect tiers).
    public var bitrate: Double {
        switch self {
        case .low: return 64
        case .normal: return 128
        case .high: return 256
        case .veryHigh: return 320
        case .lossless: return Double.greatestFiniteMagnitude
        case .hiResLossless: return Double.greatestFiniteMagnitude
        case .hiResAudio: return Double.greatestFiniteMagnitude
        case .ultraHiRes: return Double.greatestFiniteMagnitude
        case .dolbyAtmos: return 384
        case .spatialSony: return 384
        case .custom: return 256
        }
    }

    /// The target sample rate in Hz.
    public var sampleRate: Double {
        switch self {
        case .low, .normal, .lossless: return 44100
        case .high, .veryHigh, .hiResLossless, .dolbyAtmos: return 48000
        case .hiResAudio: return 96000
        case .ultraHiRes: return 192000
        case .spatialSony: return 44100
        case .custom: return 44100
        }
    }

    /// The target bit depth in bits.
    public var bitDepth: Int {
        switch self {
        case .low, .normal, .high, .veryHigh, .dolbyAtmos: return 16
        case .lossless: return 16
        case .hiResLossless, .spatialSony: return 24
        case .hiResAudio, .ultraHiRes: return 24
        case .custom: return 16
        }
    }

    /// The preferred codec for this quality tier on iOS.
    public var preferredCodec: String {
        switch self {
        case .low, .normal, .high, .veryHigh: return "AAC"
        case .lossless, .hiResLossless, .hiResAudio, .ultraHiRes: return "ALAC"
        case .dolbyAtmos: return "AAC_atmos"
        case .spatialSony: return "ATRAC"
        case .custom: return "AAC"
        }
    }

    /// Whether this tier is a "bit-perfect" (lossless) tier.
    public var isLosslessTier: Bool {
        switch self {
        case .lossless, .hiResLossless, .hiResAudio, .ultraHiRes: return true
        case .low, .normal, .high, .veryHigh, .dolbyAtmos, .spatialSony, .custom: return false
        }
    }

    /// Whether this tier is higher than the other tier.
    /// - Returns: `true` if this tier provides higher quality than `other`.
    public func isHigherThan(_ other: AudioQuality) -> Bool {
        let order: [AudioQuality] = [
            .low, .normal, .high, .veryHigh, .lossless,
            .hiResLossless, .hiResAudio, .ultraHiRes, .dolbyAtmos, .spatialSony
        ]
        guard let selfIndex = order.firstIndex(of: self),
              let otherIndex = order.firstIndex(of: other) else { return false }
        return selfIndex > otherIndex
    }

    /// Returns the tier one step lower (for adaptive streaming downgrade).
    public var lowerTier: AudioQuality {
        let order: [AudioQuality] = [
            .low, .normal, .high, .veryHigh, .lossless,
            .hiResLossless, .hiResAudio, .ultraHiRes, .dolbyAtmos, .spatialSony
        ]
        guard let index = order.firstIndex(of: self), index > 0 else { return .low }
        return order[index - 1]
    }

    /// Returns the tier one step higher (for quality upgrades).
    public var higherTier: AudioQuality? {
        let order: [AudioQuality] = [
            .low, .normal, .high, .veryHigh, .lossless,
            .hiResLossless, .hiResAudio, .ultraHiRes, .dolbyAtmos, .spatialSony
        ]
        guard let index = order.firstIndex(of: self), index < order.count - 1 else { return nil }
        return order[index + 1]
    }

    // MARK: - Label & Detail

    /// The display label for UI.
    public var label: String {
        switch self {
        case .low: return "Low"
        case .normal: return "Normal"
        case .high: return "High"
        case .veryHigh: return "Very High"
        case .lossless: return "Lossless"
        case .hiResLossless: return "Hi-Res Lossless"
        case .hiResAudio: return "Hi-Res Audio"
        case .ultraHiRes: return "Ultra Hi-Res"
        case .dolbyAtmos: return "Dolby Atmos"
        case .spatialSony: return "Sony 360° RA"
        case .custom: return "Custom"
        }
    }

    /// Human-readable detail string.
    public var detail: String {
        switch self {
        case .low: return "~64 kbps AAC · smallest download, speech-friendly"
        case .normal: return "128 kbps AAC · default streaming quality"
        case .high: return "256 kbps AAC · high-fidelity lossy"
        case .veryHigh: return "320 kbps MP3 · maximum lossy quality"
        case .lossless: return "16-bit/44.1 kHz FLAC/ALAC · CD fidelity, bit-perfect"
        case .hiResLossless: return "24-bit/48 kHz FLAC/ALAC · high-resolution lossless"
        case .hiResAudio: return "24-bit/96 kHz FLAC/ALAC · premium high-resolution"
        case .ultraHiRes: return "24-bit/192 kHz FLAC/ALAC · ultimate resolution"
        case .dolbyAtmos: return "Dolby Atmos spatial audio · 48 kHz/16-bit AAC-based"
        case .spatialSony: return "Sony 360° Reality Audio · 44.1/96 kHz/16-24-bit ATRAC-based"
        case .custom: return "User-defined quality tier"
        }
    }

    /// What the ceiling costs over an hour of listening: the only part a metered user cares about.
    public var hourly: String {
        switch self {
        case .low: return "~28 MB/hr"
        case .normal: return "~56 MB/hr"
        case .high: return "~113 MB/hr"
        case .veryHigh: return "~140 MB/hr"
        case .lossless: return "~300 MB/hr (16/44.1)"
        case .hiResLossless: return "~576 MB/hr (24/48)"
        case .hiResAudio: return "~1.4 GB/hr (24/96)"
        case .ultraHiRes: return "~2.8 GB/hr (24/192)"
        case .dolbyAtmos: return "~165 MB/hr (384 kbps equiv)"
        case .spatialSony: return "~165 MB/hr (384 kbps equiv)"
        case .custom: return "~113 MB/hr"
        }
    }

    /// Whether a stream started under this ceiling may be served by `kind`.
    ///
    /// Asked per stream rather than written into the Sources screen's switches: a ceiling is a
    /// property of the connection in force, the switches are the user's standing choice, and storing
    /// the first in the second loses the second (picking a mobile-data rung used to turn sources off
    /// while sitting on Wi-Fi). YouTube is permitted on every rung.
    public func permits(_ kind: SourceKind) -> Bool {
        switch self {
        case .lossless, .hiResLossless, .hiResAudio, .ultraHiRes:
            return true // Bit-perfect lossless always allowed
        case .dolbyAtmos:
            return kind == .youtube || kind == .addon // Atmos via addon or YouTube
        case .spatialSony:
            return kind == .youtube // Sony spatial via YouTube path
        case .low, .normal, .high, .veryHigh:
            return kind == .youtube // Lossy tiers only YouTube
        case .custom:
            return true // Custom: depends on user selection
        }
    }

    /// The bitrate ceiling on the YouTube path; nil means effectively uncapped for lossless tiers.
    public var maxKbps: Int? {
        switch self {
        case .low: return 64
        case .normal: return 128
        case .high: return 256
        case .veryHigh: return 320
        case .lossless, .hiResLossless, .hiResAudio, .ultraHiRes: return nil // Bit-perfect, no ceiling
        case .dolbyAtmos: return 384
        case .spatialSony: return 384
        case .custom: return 256
        }
    }

    /// Roughly what one four-minute track costs at this rung.
    public var perTrack: String {
        switch self {
        case .low: return "~3 MB"
        case .normal: return "~5 MB"
        case .high: return "~11 MB"
        case .veryHigh: return "~14 MB"
        case .lossless: return "~30 MB"
        case .hiResLossless: return "~58 MB"
        case .hiResAudio: return "~140 MB"
        case .ultraHiRes: return "~280 MB"
        case .dolbyAtmos: return "~33 MB"
        case .spatialSony: return "~33 MB"
        case .custom: return "~11 MB"
        }
    }
}

/// What to keep when a track is saved to the device.
///
/// Deliberately not ``AudioQuality``: that budgets a *stream*, priced per hour because the bytes are
/// spent on every replay. A download is paid for once and kept, so the figure that decides it is
/// per track, and the rung worth defaulting to is the top one.
public enum DownloadQuality: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case standard = "STANDARD"
    case high = "HIGH"
    case lossless = "LOSSLESS"

    public var id: String { rawValue }

    /// Ceiling for the YouTube ladder; nil means whichever rung is best.
    public var maxKbps: Int? { self == .standard ? 128 : nil }

    /// Whether a source's bit-exact file is worth keeping, or a transcode will do.
    public var keepsLossless: Bool { self == .lossless }

    public var label: String {
        switch self {
        case .standard: return "Standard"
        case .high: return "High"
        case .lossless: return "Lossless"
        }
    }

    public var detail: String {
        switch self {
        case .standard: return "~128 kbps AAC · fits more on the device"
        case .high: return "Best audio on offer; source quality first"
        case .lossless: return "Bit-exact if a source has it, best AAC if not"
        }
    }

    /// Roughly what one four-minute track costs at this rung.
    public var perTrack: String {
        switch self {
        case .standard: return "~4 MB"
        case .high: return "~8 MB"
        case .lossless: return "~35 MB"
        }
    }
}

public enum ThemeMode: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case system = "SYSTEM"
    case light = "LIGHT"
    case dark = "DARK"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// Which of the equaliser's two tabs drives the sound. One at a time: they are two descriptions of
/// the same curve, and summing them would let a centred tone pad still alter what the sliders said.
public enum EqualizerMode: String, Codable, Hashable, Sendable, CaseIterable {
    /// The tone pad: tilt, contour, and how wide each is.
    case dynamic = "DYNAMIC"
    /// Seven sliders and a preset list.
    case manual = "MANUAL"
}

/// When a track starts on a ranked source (an add-on) rather than on YouTube with the quality
/// upgrade following (the "Direct source stream" setting).
public enum DirectSourceStream: String, Codable, Hashable, Sendable, CaseIterable {
    /// YouTube starts every track at once; the upgrade swaps a better copy in.
    case off = "OFF"
    /// Read-ahead asks the ranked sources for the tracks ahead, and a track it found a copy for
    /// starts on that copy. Any other track (a search result, an album, a link) starts on YouTube.
    case queueOnly = "QUEUE_ONLY"
    /// Every track waits for the ranked sources, up to ``StreamRequest/waitsForSources``'s cap.
    case always = "ALWAYS"
}

/// CPU budget for Automix's background analysis (not its audible mix algorithm).
public enum AutomixPerformanceMode: String, Codable, Hashable, Sendable, CaseIterable {
    case efficient = "EFFICIENT"
    case balanced = "BALANCED"
    case performance = "PERFORMANCE"

    public var inferenceThreads: Int {
        switch self {
        case .efficient: return 1
        case .balanced: return 2
        case .performance: return 4
        }
    }
}

/// Ordering for the Downloads and imported-music libraries.
public enum LocalMusicSort: String, Codable, Hashable, Sendable, CaseIterable {
    case titleAsc = "TITLE_ASC"
    case titleDesc = "TITLE_DESC"
    case dateAdded = "DATE_ADDED"
    case dateModified = "DATE_MODIFIED"
}

/// Ordering for a Library "Show all" grid (playlists or albums). A card only carries a title, so
/// there is nothing date-based to offer.
public enum LibrarySort: String, Codable, Hashable, Sendable, CaseIterable {
    /// The order the shelf arrived in: YouTube Music's own.
    case `default` = "DEFAULT"
    case titleAsc = "TITLE_ASC"
    case titleDesc = "TITLE_DESC"
}

/// Ordering for the track list on an album or playlist page. A playlist's running order is the
/// order songs were added in (YouTube appends each addition), so read backwards it *is* a date
/// order, newest first.
public enum SongSort: String, Codable, Hashable, Sendable, CaseIterable {
    case `default` = "DEFAULT"
    case titleAsc = "TITLE_ASC"
    case titleDesc = "TITLE_DESC"
    case dateAddedAsc = "DATE_ADDED_ASC"
    case dateAddedDesc = "DATE_ADDED_DESC"
}

/// Display mode for music lists: compact rows or grid cards.
public enum LibraryViewType: String, Codable, Hashable, Sendable, CaseIterable {
    case list = "LIST"
    case grid = "GRID"
}

/// The surface that was last open inside the expanded player.
public enum LastPlayerScreen: String, Codable, Hashable, Sendable, CaseIterable {
    case main = "MAIN"
    case lyrics = "LYRICS"
    case queue = "QUEUE"
}

/// Off, all or one. Raw values are Media3's `REPEAT_MODE_*` ints, which is what Android persists
/// under `repeat_mode`.
public enum RepeatMode: Int, Codable, Hashable, Sendable, CaseIterable {
    case off = 0
    case one = 1
    case all = 2
}

/// Where one track stands in Automix's analysis.
///
/// The no-result states are kept apart because they call for different reactions: `waiting`
/// resolves once bytes arrive, `analysing` in a few seconds, `failed` never.
public enum TrackAnalysisState: String, Codable, Hashable, Sendable, CaseIterable {
    /// Nothing in flight and no result, usually waiting on bytes.
    case waiting = "WAITING"
    /// Decode and inference running now.
    case analysing = "ANALYSING"
    /// Measured, with a tempo the planner can use.
    case analysed = "ANALYSED"
    /// Measured off the track's opening, with the whole-track pass running to replace the numbers.
    case refining = "REFINING"
    /// Tried and came back with nothing usable; nothing further will happen on its own.
    case failed = "FAILED"
}

/// Both sides of the next transition, for stats for nerds. A transition needs *both* tracks
/// measured before it can beat-match, so reporting them separately explains a plain crossfade.
public struct SmartAnalysis: Codable, Hashable, Sendable {
    public var current: TrackAnalysisState
    public var next: TrackAnalysisState

    public init(current: TrackAnalysisState = .waiting, next: TrackAnalysisState = .waiting) {
        self.current = current
        self.next = next
    }
}

/// A span of the playing track, in fractions of its duration, that the next transition is planned
/// to occupy.
public struct TransitionWindow: Codable, Hashable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }
}
