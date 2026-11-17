//
//  AuraBeatAudioManager.swift
//  Runner
//
//  AuraBeat iOS — High-Performance Modular Audio Engine Architecture
//  Adapted from BitChord Desktop Audio Engine for iOS AVFoundation & AVAudioEngine.
//
//  Components:
//  1. AudioQuality & ConnectionType (10 distinct tiers & adaptive selector)
//  2. AudioProcessor & DSP Chain Protocol
//  3. EqualizerEngine (Parametric + Cytomic SVF with anti-clipping headroom & sub-bass)
//  4. AudioPipelineTelemetry (Full signal chain telemetry snapshot)
//  5. AudioBufferManager (Lookahead decode queue with starvation detection)
//  6. SampleRateConverter & AudioFormatConverter (High-fidelity sinc / polyphase resampling)
//  7. AudioDeviceManager (Route change observation, headphone disconnect handling, DAC tracking)
//  8. AudioSessionManager (Bit-perfect sample rate negotiation up to 192 kHz, 5ms IO buffer)
//  9. AudioDecoder (Hardware & software decoding for FLAC, ALAC, WAV, AAC, MP3)
//  10. PlaybackController & Master AuraBeatAudioManager
//

import Foundation
import AVFoundation
import Network
import MediaPlayer
import MediaToolbox

// MARK: - 1. Audio Quality Tiers (10 Distinct Tiers)

public enum AudioQuality: Int, CaseIterable, Comparable {
    case low = 1          // 64 kbps, 44.1 kHz, 16-bit AAC/MP3
    case normal = 2       // 128 kbps, 44.1 kHz, 16-bit AAC/MP3
    case high = 3         // 256 kbps, 48 kHz, 16-bit AAC
    case veryHigh = 4     // 320 kbps, 48 kHz, 16-bit MP3
    case lossless = 5     // ~1411 kbps, 44.1 kHz, 16-bit FLAC/ALAC/WAV/AIFF
    case hiResLossless = 6 // ~2304 kbps, 48 kHz, 24-bit FLAC/ALAC/WAV/AIFF
    case hiResAudio = 7   // ~4608 kbps, 96 kHz, 24-bit FLAC/ALAC/WAV/AIFF
    case ultraHiRes = 8   // ~9216 kbps, 192 kHz, 24-bit FLAC/ALAC/WAV/AIFF
    case dolbyAtmos = 9   // Spatial Audio (E-AC-3 JOC / AAC-Spatial), 48 kHz, 16-bit
    case sony360 = 10     // 360° Spatial Audio (ATRAC-Spatial), 44.1/96 kHz, 16/24-bit

    public static func < (lhs: AudioQuality, rhs: AudioQuality) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }

    public var displayName: String {
        switch self {
        case .low: return "Low (64 kbps)"
        case .normal: return "Normal (128 kbps)"
        case .high: return "High (256 kbps)"
        case .veryHigh: return "Very High (320 kbps)"
        case .lossless: return "Lossless (16-bit / 44.1 kHz)"
        case .hiResLossless: return "Hi-Res Lossless (24-bit / 48 kHz)"
        case .hiResAudio: return "Hi-Res Audio (24-bit / 96 kHz)"
        case .ultraHiRes: return "Ultra Hi-Res (24-bit / 192 kHz)"
        case .dolbyAtmos: return "Dolby Atmos Spatial Audio"
        case .sony360: return "Sony 360° Reality Audio"
        }
    }

    public var sampleRate: Double {
        switch self {
        case .low, .normal, .lossless: return 44100.0
        case .high, .veryHigh, .hiResLossless, .dolbyAtmos: return 48000.0
        case .hiResAudio, .sony360: return 96000.0
        case .ultraHiRes: return 192000.0
        }
    }

    public var bitDepth: Int {
        switch self {
        case .low, .normal, .high, .veryHigh, .lossless, .dolbyAtmos: return 16
        case .hiResLossless, .hiResAudio, .ultraHiRes, .sony360: return 24
        }
    }

    public var bitrateKbps: Int {
        switch self {
        case .low: return 64
        case .normal: return 128
        case .high: return 256
        case .veryHigh: return 320
        case .lossless: return 1411
        case .hiResLossless: return 2304
        case .hiResAudio: return 4608
        case .ultraHiRes: return 9216
        case .dolbyAtmos: return 768
        case .sony360: return 1536
        }
    }

    public var isLossless: Bool {
        switch self {
        case .low, .normal, .high, .veryHigh, .dolbyAtmos: return false
        case .lossless, .hiResLossless, .hiResAudio, .ultraHiRes, .sony360: return true
        }
    }

    public var isHiRes: Bool {
        switch self {
        case .hiResLossless, .hiResAudio, .ultraHiRes, .sony360: return true
        default: return false
        }
    }

    public var isSpatial: Bool {
        return self == .dolbyAtmos || self == .sony360
    }
}

public enum ConnectionType: String {
    case wifi
    case cellular5G
    case cellular4G
    case offline
}

public struct QualitySelector {
    public static func optimalQuality(for connection: ConnectionType, userPreference: AudioQuality) -> AudioQuality {
        switch connection {
        case .wifi:
            return userPreference
        case .cellular5G:
            return min(userPreference, .lossless)
        case .cellular4G:
            return .high
        case .offline:
            return userPreference
        }
    }
}

// MARK: - 2. Audio Processor Protocol

public protocol AudioProcessor: AnyObject {
    var name: String { get }
    var isEnabled: Bool { get set }
    func process(buffer: AVAudioPCMBuffer)
    func reset()
}

// MARK: - 3. Legacy Equalizer Removed (Replaced by BitChord Desktop 1.8 AuraBeatEqualizer)
// The obsolete 8-band AVAudioUnitEQ wrapper and ad-hoc sub-bass shelf have been completely removed.
// All equalization and tone processing is now powered by AuraBeatEqualizer (10-slot Cytomic SVF).

// MARK: - 4. Audio Pipeline Telemetry Snapshot

public struct AudioPipelineTelemetry {
    public let sourceFormat: String?
    public let decoderName: String?
    public let decodedSampleRateHz: Int?
    public let decodedChannels: Int?
    public let outputSampleRateHz: Int?
    public let outputChannels: Int?
    public let outputIsFloat: Bool?
    public let outputBytesPerSample: Int?
    public let deviceName: String?
    public let bufferBytes: Int
    public let equalizerEnabled: Bool
    public let skipSilence: Bool
    public let playbackSpeed: Float
    public let spatialEnabled: Bool
    public let realtimeTapActive: Bool
    public let preampAttenuationDb: Float
    public let tapCallbackCount: Int64
    public let processedFrames: Int64
    public let isHlsStream: Bool
    public let isFairPlayStream: Bool
    public let modernHlsTapEnabled: Bool
    public let iosSpatialProcessorAttached: Bool
    public let iosSpatialProcessorEnabled: Bool
    public let iosSpatialProcessorActive: Bool
    public let iosSpatialCallbackCount: Int64
    public let iosSpatialProcessedFrames: Int64
    public let iosSpatialBypassReason: String
    public let iosSpatialInputSampleRate: Int
    public let iosSpatialInputChannels: Int
    public let iosSpatialLastProcessingError: String
    public let dolbyCodecDetected: Bool
    public let dolbyJocManifestDetected: Bool
    public let dolbyJocMetadataVerified: Bool
    public let dolbyBitstreamVerified: Bool
    public let dolbyNativePlaybackActive: Bool
    public let dolbySpatialPlaybackAvailable: Bool
    public let dolbyAppDspBypassed: Bool
    public let dolbyFallbackReason: String
    public let dolbyOutputRoute: String
    public let dolbyInputCodec: String
    public let dolbyInputSampleRate: Double
    public let dolbyInputChannelLayout: String
    public let dolbyRenderingVerificationStatus: String

    public var resampling: Bool {
        guard let dec = decodedSampleRateHz, let out = outputSampleRateHz else { return false }
        return dec != out
    }

    public func toDictionary() -> [String: Any] {
        return [
            "sourceFormat": sourceFormat ?? "Unknown",
            "decoderName": decoderName ?? "AVAudioFile / CoreAudio",
            "decodedSampleRateHz": decodedSampleRateHz ?? 44100,
            "decodedChannels": decodedChannels ?? 2,
            "outputSampleRateHz": outputSampleRateHz ?? 44100,
            "outputChannels": outputChannels ?? 2,
            "outputIsFloat": outputIsFloat ?? true,
            "outputBytesPerSample": outputBytesPerSample ?? 4,
            "deviceName": deviceName ?? "iOS Audio Output",
            "bufferBytes": bufferBytes,
            "resampling": resampling,
            "equalizerEnabled": equalizerEnabled,
            "skipSilence": skipSilence,
            "playbackSpeed": playbackSpeed,
            "spatialEnabled": spatialEnabled,
            "realtimeTapActive": realtimeTapActive,
            "preampAttenuationDb": preampAttenuationDb,
            "tapCallbackCount": tapCallbackCount,
            "processedFrames": processedFrames,
            "isHlsStream": isHlsStream,
            "isFairPlayStream": isFairPlayStream,
            "modernHlsTapEnabled": modernHlsTapEnabled,
            "iosSpatialProcessorAttached": iosSpatialProcessorAttached,
            "iosSpatialProcessorEnabled": iosSpatialProcessorEnabled,
            "iosSpatialProcessorActive": iosSpatialProcessorActive,
            "iosSpatialCallbackCount": iosSpatialCallbackCount,
            "iosSpatialProcessedFrames": iosSpatialProcessedFrames,
            "iosSpatialBypassReason": iosSpatialBypassReason,
            "iosSpatialInputSampleRate": iosSpatialInputSampleRate,
            "iosSpatialInputChannels": iosSpatialInputChannels,
            "iosSpatialLastProcessingError": iosSpatialLastProcessingError,
            "dolbyCodecDetected": dolbyCodecDetected,
            "dolbyJocManifestDetected": dolbyJocManifestDetected,
            "dolbyJocMetadataVerified": dolbyJocMetadataVerified,
            "dolbyBitstreamVerified": dolbyBitstreamVerified,
            "dolbyNativePlaybackActive": dolbyNativePlaybackActive,
            "dolbySpatialPlaybackAvailable": dolbySpatialPlaybackAvailable,
            "dolbyAppDspBypassed": dolbyAppDspBypassed,
            "dolbyFallbackReason": dolbyFallbackReason,
            "dolbyOutputRoute": dolbyOutputRoute,
            "dolbyInputCodec": dolbyInputCodec,
            "dolbyInputSampleRate": dolbyInputSampleRate,
            "dolbyInputChannelLayout": dolbyInputChannelLayout,
            "dolbyRenderingVerificationStatus": dolbyRenderingVerificationStatus
        ]
    }
}

// MARK: - 5. Audio Buffer Manager (Lookahead Queue)

public final class AudioBufferManager {
    private var queue: [AVAudioPCMBuffer] = []
    private let lock = NSLock()
    private var generation: Int = 0
    private var totalQueuedFrames: AVAudioFrameCount = 0
    public private(set) var starvationEvents: Int = 0

    public let capacityFrames: AVAudioFrameCount

    public init(capacitySeconds: Double = 8.0, sampleRate: Double = 44100.0) {
        self.capacityFrames = AVAudioFrameCount(capacitySeconds * sampleRate)
    }

    public func enqueue(_ buffer: AVAudioPCMBuffer, bufferGeneration: Int? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let gen = bufferGeneration, gen != generation { return }
        queue.append(buffer)
        totalQueuedFrames += buffer.frameLength
    }

    public func dequeue() -> AVAudioPCMBuffer? {
        lock.lock()
        defer { lock.unlock() }
        if queue.isEmpty {
            starvationEvents += 1
            return nil
        }
        let buf = queue.removeFirst()
        totalQueuedFrames = totalQueuedFrames >= buf.frameLength ? (totalQueuedFrames - buf.frameLength) : 0
        return buf
    }

    public func flush() -> Int {
        lock.lock()
        defer { lock.unlock() }
        generation += 1
        queue.removeAll()
        totalQueuedFrames = 0
        return generation
    }
}

// MARK: - 6. Sample Rate Converter & Format Converter

public final class SampleRateConverter {
    public static func makeConverter(
        from sourceFormat: AVAudioFormat,
        to destinationFormat: AVAudioFormat
    ) -> AVAudioConverter? {
        guard let converter = AVAudioConverter(from: sourceFormat, to: destinationFormat) else {
            return nil
        }
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        return converter
    }
}

// MARK: - 7. Audio Device Manager

public final class AudioDeviceManager {
    public static let shared = AudioDeviceManager()

    public var onRouteChanged: ((AVAudioSessionRouteDescription) -> Void)?
    public var onHeadphonesDisconnected: (() -> Void)?

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleRouteChange(notification:)),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleRouteChange(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        let session = AVAudioSession.sharedInstance()
        onRouteChanged?(session.currentRoute)

        switch reason {
        case .oldDeviceUnavailable:
            if let previousRoute = userInfo[AVAudioSessionRouteChangePreviousRouteKey] as? AVAudioSessionRouteDescription {
                for output in previousRoute.outputs {
                    if output.portType == .headphones || output.portType == .bluetoothA2DP || output.portType == .bluetoothLE {
                        print("[AudioDeviceManager] Output disconnected: \(output.portName). Pausing playback.")
                        onHeadphonesDisconnected?()
                        break
                    }
                }
            }
        default:
            break
        }
    }

    public var currentDeviceName: String {
        let route = AVAudioSession.sharedInstance().currentRoute
        return route.outputs.first?.portName ?? "iOS Built-in Speaker"
    }

    public var isExternalDacConnected: Bool {
        let route = AVAudioSession.sharedInstance().currentRoute
        return route.outputs.contains { $0.portType == .usbAudio }
    }
}

// MARK: - 8. Audio Session Manager (Bit-Perfect Rate & Category Setup)

public final class AudioSessionManager {
    public static let shared = AudioSessionManager()

    public var onInterruptionBegan: (() -> Void)?
    public var onInterruptionEnded: ((Bool) -> Void)?

    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleInterruption(notification:)),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )
    }

    public func configureSession(sampleRate: Double, isSpatial: Bool = false) {
        let session = AVAudioSession.sharedInstance()
        do {
            if #available(iOS 13.0, *) {
                try session.setCategory(.playback, mode: .default, options: [.allowBluetooth, .allowAirPlay, .allowBluetoothA2DP])
            } else {
                try session.setCategory(.playback, mode: .default, options: [.allowBluetooth, .allowAirPlay])
            }
            try session.setPreferredSampleRate(sampleRate)
            try session.setPreferredIOBufferDuration(0.005) // 5ms low latency
            try session.setActive(true)
            print("[AudioSessionManager] Active: actual sampleRate=\(session.sampleRate)Hz, preferred=\(sampleRate)Hz")
        } catch {
            print("[AudioSessionManager] Failed configuring AVAudioSession: \(error.localizedDescription)")
        }
    }

    @objc private func handleInterruption(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            onInterruptionBegan?()
        case .ended:
            if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
                let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
                let shouldResume = options.contains(.shouldResume)
                onInterruptionEnded?(shouldResume)
            } else {
                onInterruptionEnded?(false)
            }
        @unknown default:
            break
        }
    }
}

// MARK: - 9. Persistent User Preferences Manager

public final class QualityPreferenceManager {
    public static let shared = QualityPreferenceManager()

    private let defaults = UserDefaults.standard
    private let globalQualityKey = "AuraBeatGlobalQualityPreference"
    private let wifiQualityKey = "AuraBeatWifiQualityPreference"
    private let cellularQualityKey = "AuraBeatCellularQualityPreference"
    private let bassBoostKey = "AuraBeatBassBoostEnabled"
    private let bassGainKey = "AuraBeatBassBoostGain"

    private init() {}

    public var globalQuality: AudioQuality {
        get {
            let raw = defaults.integer(forKey: globalQualityKey)
            return AudioQuality(rawValue: raw) ?? .ultraHiRes
        }
        set {
            defaults.set(newValue.rawValue, forKey: globalQualityKey)
        }
    }

    public var wifiQuality: AudioQuality {
        get {
            let raw = defaults.integer(forKey: wifiQualityKey)
            return AudioQuality(rawValue: raw) ?? .ultraHiRes
        }
        set {
            defaults.set(newValue.rawValue, forKey: wifiQualityKey)
        }
    }

    public var cellularQuality: AudioQuality {
        get {
            let raw = defaults.integer(forKey: cellularQualityKey)
            return AudioQuality(rawValue: raw) ?? .high
        }
        set {
            defaults.set(newValue.rawValue, forKey: cellularQualityKey)
        }
    }

    public var bassBoostEnabled: Bool {
        get {
            if defaults.object(forKey: bassBoostKey) == nil { return true }
            return defaults.bool(forKey: bassBoostKey)
        }
        set {
            defaults.set(newValue, forKey: bassBoostKey)
        }
    }

    public var bassBoostGain: Float {
        get {
            let val = defaults.float(forKey: bassGainKey)
            return val > 0 ? val : 12.0
        }
        set {
            defaults.set(newValue, forKey: bassGainKey)
        }
    }

    public func saveOverride(quality: AudioQuality, forArtistId artistId: String) {
        defaults.set(quality.rawValue, forKey: "artist_quality_\(artistId)")
    }

    public func quality(forArtistId artistId: String) -> AudioQuality? {
        guard let raw = defaults.object(forKey: "artist_quality_\(artistId)") as? Int else { return nil }
        return AudioQuality(rawValue: raw)
    }
}

// Apple June 2026 "What's New in HLS" Special Track ID constant.
// AVAudioMixInputParametersTrackMixID / kAudioMixInputParametersTrackID_Mix = 0.
// Directs AVFoundation to apply the audioTapProcessor to the unified mix of all audio tracks across renditions.
public let kAuraBeatAudioMixTrackID_Mix: CMPersistentTrackID = 0

// MARK: - 10. Master AuraBeat Audio Manager & Playback Controller

public final class AuraBeatAudioManager: NSObject {
    public static let shared = AuraBeatAudioManager()

    private let engine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let timePitchUnit = AVAudioUnitTimePitch() // Pitch-preserving playback speed control
    private var avPlayer: AVPlayer?

    public let dspEngine = AuraBeatDSPEngine.shared
    private var bufferManager = AudioBufferManager()

    public private(set) var isTapActive: Bool = false
    private var currentTap: MTAudioProcessingTap?
    private var itemStatusObservation: NSKeyValueObservation?
    private var currentUrlString: String? = nil

    /// Feature toggle for modern Apple June 2026 HLS audio tap using AVAudioMixInputParametersTrackMixID.
    /// Documented in Apple's "What's New in HLS" (June 2026): https://developer-rno.apple.com/streaming/Whats-new-HLS.pdf
    /// NOTE: Kept disabled by default until verified on physical iOS hardware to prevent regressions.
    public var enableModernHlsAudioTap: Bool = false

    public private(set) var isPlaying: Bool = false
    public private(set) var currentVolume: Float = 1.0
    public private(set) var playbackSpeed: Float = 1.0
    public private(set) var silenceSkippingEnabled: Bool = false
    public private(set) var spatialEnabled: Bool = false

    private var activeSampleRate: Double = 192000.0
    private var activeCodec: String = "Linear PCM"

    // Network Monitor (NWPathMonitor)
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.aurabeat.networkMonitor")
    public private(set) var currentConnectionType: ConnectionType = .wifi

    override private init() {
        super.init()
        setupAudioEngine()
        setupNetworkMonitoring()
        setupDeviceAndSessionCallbacks()
        setupRemoteCommandCenter()
    }

    // MARK: - Engine Pipeline Assembly
    private func setupAudioEngine() {
        engine.attach(playerNode)
        engine.attach(timePitchUnit)

        // Connect playerNode -> timePitchUnit -> mainMixerNode (Old AVAudioUnitEQ removed)
        engine.connect(playerNode, to: timePitchUnit, format: nil)
        engine.connect(timePitchUnit, to: engine.mainMixerNode, format: nil)

        // Apply saved bass boost configuration to BitChord Desktop 1.8 AuraBeatDSPEngine
        dspEngine.setBassBoost(
            enabled: QualityPreferenceManager.shared.bassBoostEnabled,
            gainDb: QualityPreferenceManager.shared.bassBoostGain
        )

        do {
            try engine.start()
        } catch {
            print("[AuraBeatAudio] Error starting AVAudioEngine: \(error.localizedDescription)")
        }
    }

    private func setupDeviceAndSessionCallbacks() {
        AudioDeviceManager.shared.onHeadphonesDisconnected = { [weak self] in
            DispatchQueue.main.async {
                self?.pause()
            }
        }

        AudioSessionManager.shared.onInterruptionBegan = { [weak self] in
            DispatchQueue.main.async {
                self?.pause()
            }
        }

        AudioSessionManager.shared.onInterruptionEnded = { [weak self] shouldResume in
            DispatchQueue.main.async {
                if shouldResume {
                    self?.resume()
                }
            }
        }
    }

    private func setupNetworkMonitoring() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            guard let self = self else { return }
            if path.status == .satisfied {
                if path.usesInterfaceType(.wifi) {
                    self.currentConnectionType = .wifi
                } else if path.usesInterfaceType(.cellular) {
                    self.currentConnectionType = .cellular5G
                } else {
                    self.currentConnectionType = .wifi
                }
            } else {
                self.currentConnectionType = .offline
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    // MARK: - Audio Session Configuration
    public func configureAudioSession(forSampleRate sampleRate: Double, isSpatial: Bool = true) {
        activeSampleRate = sampleRate
        spatialEnabled = isSpatial
        AudioSessionManager.shared.configureSession(sampleRate: sampleRate, isSpatial: isSpatial)
    }

    // MARK: - Playback Controls
    public func play(title: String, urlString: String?, sampleRate: Double = 192000.0) {
        activeSampleRate = sampleRate
        configureAudioSession(forSampleRate: sampleRate, isSpatial: spatialEnabled)
        isPlaying = true

        if let urlStr = urlString, let url = URL(string: urlStr) {
            currentUrlString = urlStr
            itemStatusObservation?.invalidate()
            itemStatusObservation = nil
            dspEngine.reset()
            dspEngine.resetTapCounters()

            activeCodec = url.pathExtension.isEmpty ? "Linear PCM / HLS" : url.pathExtension.uppercased()
            if avPlayer == nil {
                avPlayer = AVPlayer()
            }
            let item = AVPlayerItem(url: url)
            attachRealtimeAudioTap(to: item, urlString: urlStr, title: title)
            avPlayer?.replaceCurrentItem(with: item)
            avPlayer?.volume = currentVolume
            avPlayer?.play()
            print("[AuraBeatAudio] Playing streaming track: \(title) (Codec: \(activeCodec))")
        } else {
            currentUrlString = nil
            activeCodec = "Studio PCM"
            if !engine.isRunning {
                try? engine.start()
            }
            playerNode.play()
            print("[AuraBeatAudio] Playing studio acoustic track: \(title)")
        }

        updateNowPlayingInfo(title: title, artist: "AuraBeat Master", album: "Studio Master Quality")
    }

    public func resume() {
        isPlaying = true
        avPlayer?.play()
        if !playerNode.isPlaying && engine.isRunning {
            playerNode.play()
        }
    }

    public func pause() {
        isPlaying = false
        avPlayer?.pause()
        if playerNode.isPlaying {
            playerNode.pause()
        }
    }

    public func setVolume(_ volume: Float) {
        currentVolume = max(0.0, min(volume, 1.0))
        avPlayer?.volume = currentVolume
        engine.mainMixerNode.outputVolume = currentVolume
    }

    public func setPlaybackSpeed(_ speed: Float) {
        playbackSpeed = max(0.25, min(speed, 3.0))
        timePitchUnit.rate = playbackSpeed
        if let player = avPlayer, player.rate > 0 {
            player.rate = playbackSpeed
        }
        dspEngine.setPlaybackSpeed(playbackSpeed)
        print("[AuraBeatAudio] Playback speed set to: \(playbackSpeed)x")
    }

    public func setSilenceSkipping(_ enabled: Bool) {
        silenceSkippingEnabled = enabled
        dspEngine.setSilenceSkipping(enabled: enabled)
        print("[AuraBeatAudio] Silence skipping: \(enabled)")
    }

    public func setBassBoost(enabled: Bool, gainDb: Float = 12.0) {
        QualityPreferenceManager.shared.bassBoostEnabled = enabled
        QualityPreferenceManager.shared.bassBoostGain = gainDb
        dspEngine.setBassBoost(enabled: enabled, gainDb: gainDb)
        print("[AuraBeatAudio] Sub-bass boost set: enabled=\(enabled), gain=\(gainDb)dB")
    }

    public func setEqualizer(bands: [Float]) {
        dspEngine.setManualBands(bands)
    }

    public func setEqualizerMode(mode: String) {
        dspEngine.setEqualizerMode(mode: mode)
    }

    public func setTonePad(x: Int, y: Int, focused: Bool) {
        dspEngine.setTonePad(x: x, y: y, focused: focused)
    }

    public func setBalance(_ balance: Float) {
        dspEngine.setBalance(balance)
    }

    public func setPreset(_ preset: String) {
        dspEngine.setPreset(preset)
    }

    public func setSpatialAudio(enabled: Bool) {
        spatialEnabled = enabled
        dspEngine.setSpatialAudio(enabled: enabled)
        print("[AuraBeatAudio] Desktop spatial audio set to: \(enabled)")
    }

    public func setSpatial(enabled: Bool, width: Float = 2.5, depth: Float = 0.0, intensity: Float = 0.0) {
        setSpatialAudio(enabled: enabled)
    }

    public func getDSPConfiguration() -> [String: Any] {
        return AuraBeatDSPConfiguration.shared.toDictionary()
    }

    // MARK: - Real-Time Audio Tap, HLS Compatibility & Dolby Atmos Isolation
    public func isAtmosTrack(item: AVPlayerItem?, urlString: String?, title: String) -> Bool {
        // True Atmos E-AC-3 JOC isolation: only discrete E-AC-3 JOC HLS streams or pure JOC codecs
        // require isolation from MTAudioProcessingTap to prevent stripping spatial object metadata.
        // Progressive audio files (MP4, FLAC, MP3, M4A, WAV) decode to standard PCM and MUST be
        // processed by AuraBeatDSPEngine (with multichannel bypass active if channel count > 2).
        if isHlsStream(urlString: urlString) {
            let t = title.lowercased()
            let u = urlString?.lowercased() ?? ""
            if t.contains("atmos") || t.contains("dolby") || t.contains("e-ac-3") || t.contains("eac3") || t.contains("ec-3") || t.contains("joc") ||
               u.contains("atmos") || u.contains("eac3") || u.contains("ec-3") || u.contains("joc") {
                return true
            }
        }
        let c = activeCodec.uppercased()
        if (c.contains("E-AC-3") || c.contains("EAC3") || c.contains("EC-3") || c.contains("JOC")) && isHlsStream(urlString: urlString) {
            return true
        }
        return false
    }

    public func isHlsStream(urlString: String?) -> Bool {
        guard let url = urlString?.lowercased() else { return false }
        return url.contains(".m3u8") || url.contains("/hls/") || url.contains("format=hls")
    }

    public func isFairPlayStream(urlString: String?) -> Bool {
        guard let url = urlString?.lowercased() else { return false }
        return url.contains("fairplay") || url.contains("fps") || url.contains("skd://") || url.contains("keyformat=fairplay")
    }

    private func createRealtimeProcessingTap() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: UnsafeMutableRawPointer(Unmanaged.passUnretained(AuraBeatDSPEngine.shared).toOpaque()),
            init: realtimeTapInit,
            finalize: realtimeTapFinalize,
            prepare: realtimeTapPrepare,
            unprepare: realtimeTapUnprepare,
            process: realtimeTapProcess
        )

        var tap: MTAudioProcessingTap?
        let createStatus = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            1, // kMTAudioProcessingTapCreationFlag_PreEffects
            &tap
        )

        guard createStatus == noErr, let createdTap = tap else {
            print("[AuraBeatAudio] Failed to create MTAudioProcessingTap: \(createStatus)")
            return nil
        }
        return createdTap
    }

    private func attachProgressiveAudioTap(to item: AVPlayerItem, title: String, tap: MTAudioProcessingTap) {
        // Synchronously attach tap using kAuraBeatAudioMixTrackID_Mix on item.audioMix BEFORE playback
        let initialParams = AVMutableAudioMixInputParameters()
        initialParams.trackID = kAuraBeatAudioMixTrackID_Mix
        initialParams.audioTapProcessor = tap
        let initialMix = AVMutableAudioMix()
        initialMix.inputParameters = [initialParams]
        item.audioMix = initialMix
        self.isTapActive = true
        print("[AuraBeatAudio] MTAudioProcessingTap synchronously attached to progressive AVPlayerItem for \"\(title)\"")

        let asset = item.asset
        asset.loadValuesAsynchronously(forKeys: ["tracks"]) { [weak self, weak item] in
            guard let self = self, let item = item else { return }
            DispatchQueue.main.async {
                let audioTracks = item.asset.tracks(withMediaType: .audio)
                if let audioTrack = audioTracks.first {
                    let inputParams = AVMutableAudioMixInputParameters(track: audioTrack)
                    inputParams.audioTapProcessor = tap
                    let audioMix = AVMutableAudioMix()
                    audioMix.inputParameters = [inputParams]
                    item.audioMix = audioMix
                    self.isTapActive = true
                    print("[AuraBeatAudio] MTAudioProcessingTap successfully attached to progressive AVPlayerItem for \"\(title)\"")
                }
            }
        }

        itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self, weak item] observedItem, _ in
            guard let self = self, let item = item, item.status == .readyToPlay else { return }
            if item.audioMix == nil, let track = item.asset.tracks(withMediaType: .audio).first {
                let inputParams = AVMutableAudioMixInputParameters(track: track)
                inputParams.audioTapProcessor = tap
                let audioMix = AVMutableAudioMix()
                audioMix.inputParameters = [inputParams]
                item.audioMix = audioMix
                self.isTapActive = true
                print("[AuraBeatAudio] MTAudioProcessingTap bound on readyToPlay for \"\(title)\"")
            }
        }
    }

    /// Attaches MTAudioProcessingTap to an HLS AVPlayerItem using Apple's June 2026 TrackMixID architecture.
    /// Official reference: https://developer-rno.apple.com/streaming/Whats-new-HLS.pdf
    /// Documented requirement: AVAudioMixInputParametersTrackMixID / kAudioMixInputParametersTrackID_Mix = 0.
    /// In modern AVFoundation (June 2026 / iOS 18+), setting trackID to kAudioMixInputParametersTrackID_Mix
    /// binds the tap to the unified audio mix across all tracks and rendition switches.
    private func attachModernHlsAudioTap(to item: AVPlayerItem, title: String, tap: MTAudioProcessingTap) {
        let inputParams = AVMutableAudioMixInputParameters()
        inputParams.trackID = kAuraBeatAudioMixTrackID_Mix
        inputParams.audioTapProcessor = tap
        let audioMix = AVMutableAudioMix()
        audioMix.inputParameters = [inputParams]
        item.audioMix = audioMix
        isTapActive = true
        print("[AuraBeatAudio] Modern June 2026 HLS MTAudioProcessingTap attached via AVAudioMixInputParametersTrackMixID (0) for \"\(title)\". Awaiting physical hardware callback verification.")
    }

    private func attachRealtimeAudioTap(to item: AVPlayerItem, urlString: String?, title: String) {
        // 1. Dolby Atmos E-AC-3 JOC isolation:
        // Must NEVER attach an audio tap to Dolby Atmos streams, as doing so downmixes the bitstream
        // into plain stereo/multichannel PCM and destroys the spatial object metadata (JOC).
        if isAtmosTrack(item: item, urlString: urlString, title: title) {
            print("[AuraBeatAudio] Dolby Atmos track identified: \"\(title)\". Bypassing MTAudioProcessingTap to preserve discrete spatial bitstream.")
            isTapActive = false
            return
        }

        // 2. FairPlay DRM isolation:
        // Hardware security enclave directly receives and decrypts FairPlay DRM buffers.
        // Client MTAudioProcessingTap cannot intercept FairPlay decrypted audio.
        if isFairPlayStream(urlString: urlString) {
            print("[AuraBeatAudio] FairPlay DRM-protected stream identified: \"\(title)\". Hardware security enclave forbids client MTAudioProcessingTap. Bypassing tap.")
            isTapActive = false
            return
        }

        // 3. HLS Stream handling:
        if isHlsStream(urlString: urlString) {
            if !enableModernHlsAudioTap {
                // By default, preserve the verified safety bypass:
                // Do NOT claim HLS tap support until verified on real physical hardware.
                print("[AuraBeatAudio] HLS stream identified: \"\(title)\". Apple June 2026 HLS tap (AVAudioMixInputParametersTrackMixID) capability documented, but gated off pending real physical device verification. Maintaining native AVPlayer bypass.")
                isTapActive = false
                return
            }

            guard let tap = createRealtimeProcessingTap() else { return }
            self.currentTap = tap
            attachModernHlsAudioTap(to: item, title: title, tap: tap)
            return
        }

        // 4. Standard Progressive HTTP & Local File Assets:
        guard let tap = createRealtimeProcessingTap() else { return }
        self.currentTap = tap
        attachProgressiveAudioTap(to: item, title: title, tap: tap)
    }

    // MARK: - Signal Chain Telemetry
    public func getPipelineTelemetry() -> AudioPipelineTelemetry {
        let session = AVAudioSession.sharedInstance()
        let dsp = AuraBeatDSPEngine.shared
        let spatialProc = dsp.spatialAudio
        let isAtmos = isAtmosTrack(item: nil, urlString: currentUrlString, title: "")
        let isFairPlay = isFairPlayStream(urlString: currentUrlString)
        let isHls = isHlsStream(urlString: currentUrlString)

        let decoderLabel: String
        if isTapActive {
            if isHls {
                decoderLabel = "MTAudioProcessingTap / AVPlayerItem (HLS TrackMixID Mix)"
            } else {
                decoderLabel = "MTAudioProcessingTap / AVPlayerItem"
            }
        } else if isAtmos {
            decoderLabel = "Apple E-AC-3 JOC Decoder (Spatial Passthrough)"
        } else if isFairPlay {
            decoderLabel = "AVPlayer / CoreAudio (FairPlay DRM Hardware Enclave Bypass)"
        } else if isHls {
            decoderLabel = "AVPlayer / CoreAudio (HLS Native Bypass)"
        } else {
            decoderLabel = "AuraBeat AVFoundation / AudioToolbox"
        }

        let tapAttached = isTapActive
        let spatialEnabledState = spatialEnabled
        let spatialActive = tapAttached && spatialEnabledState && spatialProc.applies && dsp.isFormatValid && !isAtmos && !isFairPlay

        let bypassReason: String
        if isAtmos {
            bypassReason = "Dolby Atmos E-AC-3 JOC Passthrough"
        } else if isFairPlay {
            bypassReason = "FairPlay DRM Enclave Bypass"
        } else if !tapAttached {
            bypassReason = "No Audio Tap Attached"
        } else if !dsp.isFormatValid {
            bypassReason = "Unsupported Audio Format (Non-Float / Non-LPCM)"
        } else if !spatialEnabledState {
            bypassReason = "Disabled by User"
        } else if !spatialProc.applies {
            if dsp.channels == 1 {
                bypassReason = "Mono Input (Bit-Identical Bypass)"
            } else {
                bypassReason = "Multichannel Input (Bit-Identical Bypass)"
            }
        } else {
            bypassReason = "None (Active)"
        }

        var isSpatialRoute = false
        if #available(iOS 15.0, *) {
            isSpatialRoute = session.isSpatialAudioEnabled
        }

        let dolbyCodecDetected = activeCodec.uppercased().contains("E-AC-3") || activeCodec.uppercased().contains("EC-3") || activeCodec.uppercased().contains("EAC3")
        let dolbyJocManifestDetected = false
        let dolbyJocMetadataVerified = false
        let dolbyBitstreamVerified = false
        let dolbyNativePlaybackActive = isPlaying && isAtmos
        let dolbySpatialPlaybackAvailable = isSpatialRoute
        let dolbyAppDspBypassed = isAtmos
        let dolbyFallbackReason = isAtmos
            ? (isSpatialRoute ? "" : "Route does not support Spatial Audio (Stereo Downmix)")
            : "Non-Atmos standard stereo stream"
        let dolbyOutputRoute = session.currentRoute.outputs.first?.portName ?? "UNKNOWN"
        let dolbyInputCodec = isAtmos ? (dolbyCodecDetected ? activeCodec : "E-AC-3 (Inferred)") : (activeCodec.isEmpty ? "UNKNOWN" : activeCodec)
        let dolbyInputSampleRate = activeSampleRate > 0 ? activeSampleRate : 0.0
        let dolbyInputChannelLayout = isAtmos ? "UNKNOWN (AVPlayer Encapsulated)" : (dsp.channels == 1 ? "Mono (1.0)" : (dsp.channels == 2 ? "Stereo (2.0)" : "\(dsp.channels) Channels"))
        let dolbyRenderingVerificationStatus = isAtmos
            ? "NOT_VERIFIABLE_BY_APP"
            : "UNKNOWN"

        return AudioPipelineTelemetry(
            sourceFormat: activeCodec,
            decoderName: decoderLabel,
            decodedSampleRateHz: Int(activeSampleRate),
            decodedChannels: dsp.channels,
            outputSampleRateHz: Int(session.sampleRate),
            outputChannels: session.outputNumberOfChannels,
            outputIsFloat: true,
            outputBytesPerSample: 4,
            deviceName: AudioDeviceManager.shared.currentDeviceName,
            bufferBytes: Int(bufferManager.capacityFrames * 4),
            equalizerEnabled: !dsp.isEffectivelyFlat,
            skipSilence: silenceSkippingEnabled,
            playbackSpeed: playbackSpeed,
            spatialEnabled: spatialEnabledState,
            realtimeTapActive: isTapActive,
            preampAttenuationDb: dsp.preampAttenuationDb,
            tapCallbackCount: dsp.callbackCount,
            processedFrames: dsp.processedFrames,
            isHlsStream: isHls,
            isFairPlayStream: isFairPlay,
            modernHlsTapEnabled: enableModernHlsAudioTap,
            iosSpatialProcessorAttached: tapAttached,
            iosSpatialProcessorEnabled: spatialEnabledState,
            iosSpatialProcessorActive: spatialActive,
            iosSpatialCallbackCount: spatialProc.callbackCount,
            iosSpatialProcessedFrames: spatialProc.processedFrames,
            iosSpatialBypassReason: bypassReason,
            iosSpatialInputSampleRate: Int(dsp.sampleRate),
            iosSpatialInputChannels: dsp.channels,
            iosSpatialLastProcessingError: spatialProc.lastProcessingError,
            dolbyCodecDetected: dolbyCodecDetected,
            dolbyJocManifestDetected: dolbyJocManifestDetected,
            dolbyJocMetadataVerified: dolbyJocMetadataVerified,
            dolbyBitstreamVerified: dolbyBitstreamVerified,
            dolbyNativePlaybackActive: dolbyNativePlaybackActive,
            dolbySpatialPlaybackAvailable: dolbySpatialPlaybackAvailable,
            dolbyAppDspBypassed: dolbyAppDspBypassed,
            dolbyFallbackReason: dolbyFallbackReason,
            dolbyOutputRoute: dolbyOutputRoute,
            dolbyInputCodec: dolbyInputCodec,
            dolbyInputSampleRate: dolbyInputSampleRate,
            dolbyInputChannelLayout: dolbyInputChannelLayout,
            dolbyRenderingVerificationStatus: dolbyRenderingVerificationStatus
        )
    }

    // MARK: - Now Playing Info & Remote Command Center
    private func updateNowPlayingInfo(title: String, artist: String, album: String) {
        var nowPlayingInfo = [String: Any]()
        nowPlayingInfo[MPMediaItemPropertyTitle] = title
        nowPlayingInfo[MPMediaItemPropertyArtist] = artist
        nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = album
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? Double(playbackSpeed) : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }

    private func setupRemoteCommandCenter() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.resume()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
    }
}

// MARK: - 11. MediaToolbox MTAudioProcessingTap C-Convention Callbacks

private func realtimeTapInit(
    tap: MTAudioProcessingTap,
    clientInfo: UnsafeMutableRawPointer?,
    tapStorageOut: UnsafeMutablePointer<UnsafeMutableRawPointer?>
) {
    tapStorageOut.pointee = clientInfo
}

private func realtimeTapFinalize(tap: MTAudioProcessingTap) {
}

private func realtimeTapPrepare(
    tap: MTAudioProcessingTap,
    maxFrames: CMItemCount,
    processingFormat: UnsafePointer<AudioStreamBasicDescription>
) {
    let clientInfo = MTAudioProcessingTapGetStorage(tap)
    let dsp = Unmanaged<AuraBeatDSPEngine>.fromOpaque(clientInfo).takeUnretainedValue()
    dsp.prepare(format: processingFormat.pointee)
}

private func realtimeTapUnprepare(tap: MTAudioProcessingTap) {
    let clientInfo = MTAudioProcessingTapGetStorage(tap)
    let dsp = Unmanaged<AuraBeatDSPEngine>.fromOpaque(clientInfo).takeUnretainedValue()
    dsp.reset()
}

private func realtimeTapProcess(
    tap: MTAudioProcessingTap,
    numberFrames: CMItemCount,
    flags: MTAudioProcessingTapFlags,
    bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
    numberFramesOut: UnsafeMutablePointer<CMItemCount>,
    flagsOut: UnsafeMutablePointer<MTAudioProcessingTapFlags>
) {
    let status = MTAudioProcessingTapGetSourceAudio(
        tap,
        numberFrames,
        bufferListInOut,
        flagsOut,
        nil,
        numberFramesOut
    )
    guard status == noErr else { return }

    let clientInfo = MTAudioProcessingTapGetStorage(tap)
    let dsp = Unmanaged<AuraBeatDSPEngine>.fromOpaque(clientInfo).takeUnretainedValue()
    dsp.processAudioBufferList(bufferListInOut, frames: Int(numberFramesOut.pointee))
}

// MARK: - 12. Component 1: AuraBeatDSPConfiguration

public enum AuraBeatEqualizerMode: String {
    case off = "off"
    case manual = "manual"
    case dynamicMode = "dynamic"
}

public final class AuraBeatDSPConfiguration {
    public static let shared = AuraBeatDSPConfiguration()

    private let defaults = UserDefaults.standard
    private var isRestoring: Bool = false

    public var eqMode: AuraBeatEqualizerMode = .manual {
        didSet { saveToUserDefaults() }
    }
    public var manualBands: [Float] = Array(repeating: 0.0, count: 7) { // ±12 dB
        didSet { saveToUserDefaults() }
    }
    public var toneX: Int = 0 { // -5...5
        didSet { saveToUserDefaults() }
    }
    public var toneY: Int = 0 { // -5...5
        didSet { saveToUserDefaults() }
    }
    public var toneFocused: Bool = false {
        didSet { saveToUserDefaults() }
    }
    public var balance: Float = 0.0 { // -1.0...1.0
        didSet { saveToUserDefaults() }
    }
    public var presetName: String = "FLAT" {
        didSet { saveToUserDefaults() }
    }
    public var spatialAudioEnabled: Bool = false {
        didSet { saveToUserDefaults() }
    }
    public var spatialWidth: Float = 2.5 {
        didSet { saveToUserDefaults() }
    }
    public var eqEnabled: Bool {
        get { return eqMode != .off }
        set { eqMode = newValue ? .manual : .off }
    }
    public var silenceSkippingEnabled: Bool = false {
        didSet { saveToUserDefaults() }
    }
    public var playbackSpeed: Float = 1.0 {
        didSet { saveToUserDefaults() }
    }
    public var bassBoostEnabled: Bool = false {
        didSet { saveToUserDefaults() }
    }
    public var bassBoostGain: Float = 0.0 {
        didSet { saveToUserDefaults() }
    }

    private init() {
        loadFromUserDefaults()
    }

    public func saveToUserDefaults() {
        guard !isRestoring else { return }
        defaults.set(spatialAudioEnabled, forKey: "aurabeat.spatialEnabled")
        defaults.set(spatialWidth, forKey: "aurabeat.spatialWidth")
        defaults.set(eqEnabled, forKey: "aurabeat.eqEnabled")
        defaults.set(eqMode.rawValue, forKey: "aurabeat.eqMode")
        defaults.set(presetName, forKey: "aurabeat.presetName")
        defaults.set(toneX, forKey: "aurabeat.toneX")
        defaults.set(toneY, forKey: "aurabeat.toneY")
        defaults.set(toneFocused, forKey: "aurabeat.toneFocused")
        defaults.set(balance, forKey: "aurabeat.balance")
        defaults.set(silenceSkippingEnabled, forKey: "aurabeat.silenceSkippingEnabled")
        defaults.set(playbackSpeed, forKey: "aurabeat.playbackSpeed")
        defaults.set(bassBoostEnabled, forKey: "aurabeat.bassBoostEnabled")
        defaults.set(bassBoostGain, forKey: "aurabeat.bassBoostGain")
        if let data = try? JSONEncoder().encode(manualBands) {
            if let jsonString = String(data: data, encoding: .utf8) {
                defaults.set(jsonString, forKey: "aurabeat.eqBands")
            } else {
                defaults.set(data, forKey: "aurabeat.eqBands")
            }
        }
    }

    @discardableResult
    public static func loadFromUserDefaults() -> AuraBeatDSPConfiguration {
        shared.loadFromUserDefaults()
        return shared
    }

    public static func restore() {
        shared.loadFromUserDefaults()
    }

    public func loadFromUserDefaults() {
        isRestoring = true
        defer { isRestoring = false }

        if defaults.object(forKey: "aurabeat.spatialEnabled") != nil {
            spatialAudioEnabled = defaults.bool(forKey: "aurabeat.spatialEnabled")
        }
        if defaults.object(forKey: "aurabeat.spatialWidth") != nil {
            let width = defaults.float(forKey: "aurabeat.spatialWidth")
            if width > 0.0 && width <= 5.0 {
                spatialWidth = width
            }
        }
        if let modeStr = defaults.string(forKey: "aurabeat.eqMode"),
           let mode = AuraBeatEqualizerMode(rawValue: modeStr) {
            eqMode = mode
        } else if defaults.object(forKey: "aurabeat.eqEnabled") != nil {
            eqMode = defaults.bool(forKey: "aurabeat.eqEnabled") ? .manual : .off
        }
        if let preset = defaults.string(forKey: "aurabeat.presetName"), !preset.isEmpty {
            presetName = preset
        }
        if defaults.object(forKey: "aurabeat.toneX") != nil {
            toneX = max(-5, min(5, defaults.integer(forKey: "aurabeat.toneX")))
        }
        if defaults.object(forKey: "aurabeat.toneY") != nil {
            toneY = max(-5, min(5, defaults.integer(forKey: "aurabeat.toneY")))
        }
        if defaults.object(forKey: "aurabeat.toneFocused") != nil {
            toneFocused = defaults.bool(forKey: "aurabeat.toneFocused")
        }
        if defaults.object(forKey: "aurabeat.balance") != nil {
            balance = max(-1.0, min(1.0, defaults.float(forKey: "aurabeat.balance")))
        }
        if defaults.object(forKey: "aurabeat.silenceSkippingEnabled") != nil {
            silenceSkippingEnabled = defaults.bool(forKey: "aurabeat.silenceSkippingEnabled")
        }
        if defaults.object(forKey: "aurabeat.playbackSpeed") != nil {
            let speed = defaults.float(forKey: "aurabeat.playbackSpeed")
            if speed >= 0.25 && speed <= 3.0 {
                playbackSpeed = speed
            }
        }
        if defaults.object(forKey: "aurabeat.bassBoostEnabled") != nil {
            bassBoostEnabled = defaults.bool(forKey: "aurabeat.bassBoostEnabled")
        }
        if defaults.object(forKey: "aurabeat.bassBoostGain") != nil {
            let gain = defaults.float(forKey: "aurabeat.bassBoostGain")
            if gain >= 0.0 && gain <= 24.0 {
                bassBoostGain = gain
            }
        }
        if let jsonString = defaults.string(forKey: "aurabeat.eqBands"),
           let data = jsonString.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([Float].self, from: data),
           decoded.count >= 7 {
            manualBands = Array(decoded.prefix(7))
        } else if let data = defaults.data(forKey: "aurabeat.eqBands"),
                  let decoded = try? JSONDecoder().decode([Float].self, from: data),
                  decoded.count >= 7 {
            manualBands = Array(decoded.prefix(7))
        } else if let arr = defaults.array(forKey: "aurabeat.eqBands") as? [Float],
                  arr.count >= 7 {
            manualBands = Array(arr.prefix(7))
        } else if let dblArr = defaults.array(forKey: "aurabeat.eqBands") as? [Double],
                  dblArr.count >= 7 {
            manualBands = dblArr.prefix(7).map { Float($0) }
        }
    }

    public func toDictionary() -> [String: Any] {
        return [
            "spatialAudioEnabled": spatialAudioEnabled,
            "spatialWidth": Double(spatialWidth),
            "eqEnabled": eqEnabled,
            "eqMode": eqMode.rawValue,
            "manualBands": manualBands.map { Double($0) },
            "presetName": presetName,
            "toneX": toneX,
            "toneY": toneY,
            "toneFocused": toneFocused,
            "balance": Double(balance),
            "silenceSkippingEnabled": silenceSkippingEnabled,
            "playbackSpeed": Double(playbackSpeed),
            "bassBoostEnabled": bassBoostEnabled,
            "bassBoostGain": Double(bassBoostGain)
        ]
    }
}

// MARK: - 13. Component 2: AuraBeatAudioFormatValidator

public enum AuraBeatBufferLayout {
    case interleavedStereo(ptr: UnsafeMutablePointer<Float>)
    case planarStereo(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>)
    case monoBypass(ptr: UnsafeMutablePointer<Float>)
    case multichannelBypass(channelCount: Int)
    case invalid(reason: String)
}

public final class AuraBeatAudioFormatValidator {
    public static func validateASBD(_ format: AudioStreamBasicDescription) -> (isValid: Bool, isNonInterleaved: Bool, reason: String) {
        guard format.mFormatID == kAudioFormatLinearPCM else {
            return (false, false, "Not Linear PCM (formatID=\(format.mFormatID))")
        }
        guard (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0 else {
            return (false, false, "PCM format is not 32-bit Float")
        }
        guard format.mBitsPerChannel == 32 else {
            return (false, false, "Bits per channel is not 32 (got \(format.mBitsPerChannel))")
        }
        guard format.mSampleRate > 0 else {
            return (false, false, "Sample rate is <= 0")
        }
        guard format.mChannelsPerFrame > 0 else {
            return (false, false, "Channels per frame is <= 0")
        }
        let isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        return (true, isNonInterleaved, "OK")
    }

    public static func classifyBufferList(
        _ bufferListInOut: UnsafeMutablePointer<AudioBufferList>,
        isNonInterleaved: Bool,
        frames: Int
    ) -> AuraBeatBufferLayout {
        guard frames > 0 else {
            return .invalid(reason: "Frame count is 0")
        }
        let bufferListPtr = UnsafeMutableAudioBufferListPointer(bufferListInOut)
        let bufferCount = bufferListPtr.count
        guard bufferCount > 0 else {
            return .invalid(reason: "Buffer count is 0")
        }
        let floatSize = MemoryLayout<Float>.size

        // Interleaved Stereo: 1 buffer, 2 channels, !isNonInterleaved
        if bufferCount == 1 && bufferListPtr[0].mNumberChannels == 2 && !isNonInterleaved {
            guard let raw = bufferListPtr[0].mData else {
                return .invalid(reason: "Null mData pointer in interleaved stereo")
            }
            let requiredBytes = frames * 2 * floatSize
            guard bufferListPtr[0].mDataByteSize >= UInt32(requiredBytes) else {
                return .invalid(reason: "Truncated buffer capacity in interleaved stereo")
            }
            return .interleavedStereo(ptr: raw.assumingMemoryBound(to: Float.self))
        }

        // Planar Stereo: 2 buffers, 1 channel each
        if bufferCount == 2 && bufferListPtr[0].mNumberChannels == 1 && bufferListPtr[1].mNumberChannels == 1 {
            guard let leftRaw = bufferListPtr[0].mData, let rightRaw = bufferListPtr[1].mData else {
                return .invalid(reason: "Null mData pointer in planar stereo")
            }
            let requiredBytes = frames * floatSize
            guard bufferListPtr[0].mDataByteSize >= UInt32(requiredBytes),
                  bufferListPtr[1].mDataByteSize >= UInt32(requiredBytes) else {
                return .invalid(reason: "Truncated buffer capacity in planar stereo")
            }
            return .planarStereo(
                left: leftRaw.assumingMemoryBound(to: Float.self),
                right: rightRaw.assumingMemoryBound(to: Float.self)
            )
        }

        // Mono: 1 buffer, 1 channel -> Bypass
        if bufferCount == 1 && bufferListPtr[0].mNumberChannels == 1 {
            guard let raw = bufferListPtr[0].mData else {
                return .invalid(reason: "Null mData pointer in mono")
            }
            return .monoBypass(ptr: raw.assumingMemoryBound(to: Float.self))
        }

        // Multichannel: >2 buffers or >2 channels -> Bypass
        if bufferCount > 2 || bufferListPtr[0].mNumberChannels > 2 {
            let totalCh = bufferCount > 1 ? bufferCount : Int(bufferListPtr[0].mNumberChannels)
            return .multichannelBypass(channelCount: totalCh)
        }

        return .invalid(reason: "Unrecognized buffer layout (count=\(bufferCount), ch0=\(bufferListPtr[0].mNumberChannels))")
    }
}

// MARK: - 14. Component 3: AuraBeatSpatialAudioProcessor (Desktop 1.8 Parity)

/// Direct Swift port of BitChord Desktop 1.8 DesktopSpatialAudio (DesktopAudioProcessors.kt).
///
/// Widens stereo tracks using Mid/Side expansion, 15ms opposite-ear head-shadow delay,
/// single-pole lowpass filter, crossfeed, and -1.72 dB (0.82) makeup attenuation.
/// Applies strictly to 2-channel stereo. Mono and multichannel streams are bit-identical bypassed.
public final class AuraBeatSpatialAudioProcessor {
    public static let delayMs: Float = 15.0
    public static let widthGain: Float = 2.5
    public static let outputGain: Float = 0.82
    public static let crossfeedGain: Float = 0.2
    public static let lowpassCoeff: Float = 0.3

    public var enabled: Bool = false
    public let channels: Int
    public let sampleRate: Double

    public var applies: Bool {
        return channels == 2
    }

    public let delayFrames: Int
    private var delayLeft: [Float]
    private var delayRight: [Float]
    private var delayIndex: Int = 0
    private var lowpassLeft: Float = 0.0
    private var lowpassRight: Float = 0.0

    public private(set) var callbackCount: Int64 = 0
    public private(set) var processedFrames: Int64 = 0
    public private(set) var lastProcessingError: String = "None"

    public init(channels: Int, sampleRate: Double) {
        self.channels = channels > 0 ? channels : 2
        let rate = sampleRate > 0 ? sampleRate : 44100.0
        self.sampleRate = rate
        let frames = max(1, Int((rate * Double(AuraBeatSpatialAudioProcessor.delayMs) / 1000.0).rounded()))
        self.delayFrames = frames
        self.delayLeft = Array(repeating: 0.0, count: frames)
        self.delayRight = Array(repeating: 0.0, count: frames)
    }

    public func reset() {
        for i in 0..<delayLeft.count { delayLeft[i] = 0.0 }
        for i in 0..<delayRight.count { delayRight[i] = 0.0 }
        delayIndex = 0
        lowpassLeft = 0.0
        lowpassRight = 0.0
    }

    public func resetCounters() {
        callbackCount = 0
        processedFrames = 0
        lastProcessingError = "None"
    }

    public func recordError(_ error: String) {
        lastProcessingError = error
    }

    public func processInterleaved(samples: UnsafeMutablePointer<Float>, count: Int) {
        guard enabled && applies && count >= 2 else { return }
        callbackCount += 1
        let frames = count / 2
        processedFrames += Int64(frames)

        var index = 0
        while index + 1 < count {
            let left = samples[index]
            let right = samples[index + 1]

            let mid = (left + right) * 0.5
            let side = (left - right) * 0.5 * AuraBeatSpatialAudioProcessor.widthGain
            var widenedLeft = mid + side
            var widenedRight = mid - side

            lowpassLeft += AuraBeatSpatialAudioProcessor.lowpassCoeff * (delayRight[delayIndex] - lowpassLeft)
            lowpassRight += AuraBeatSpatialAudioProcessor.lowpassCoeff * (delayLeft[delayIndex] - lowpassRight)
            widenedLeft += lowpassLeft * AuraBeatSpatialAudioProcessor.crossfeedGain
            widenedRight += lowpassRight * AuraBeatSpatialAudioProcessor.crossfeedGain

            delayLeft[delayIndex] = left
            delayRight[delayIndex] = right
            delayIndex = (delayIndex + 1) % delayFrames

            samples[index] = widenedLeft * AuraBeatSpatialAudioProcessor.outputGain
            samples[index + 1] = widenedRight * AuraBeatSpatialAudioProcessor.outputGain
            index += 2
        }
    }

    public func processPlanar(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        guard enabled && applies && frames > 0 else { return }
        callbackCount += 1
        processedFrames += Int64(frames)

        for i in 0..<frames {
            let l = left[i]
            let r = right[i]

            let mid = (l + r) * 0.5
            let side = (l - r) * 0.5 * AuraBeatSpatialAudioProcessor.widthGain
            var widenedLeft = mid + side
            var widenedRight = mid - side

            lowpassLeft += AuraBeatSpatialAudioProcessor.lowpassCoeff * (delayRight[delayIndex] - lowpassLeft)
            lowpassRight += AuraBeatSpatialAudioProcessor.lowpassCoeff * (delayLeft[delayIndex] - lowpassRight)
            widenedLeft += lowpassLeft * AuraBeatSpatialAudioProcessor.crossfeedGain
            widenedRight += lowpassRight * AuraBeatSpatialAudioProcessor.crossfeedGain

            delayLeft[delayIndex] = l
            delayRight[delayIndex] = r
            delayIndex = (delayIndex + 1) % delayFrames

            left[i] = widenedLeft * AuraBeatSpatialAudioProcessor.outputGain
            right[i] = widenedRight * AuraBeatSpatialAudioProcessor.outputGain
        }
    }
}

// MARK: - 15. Component 4: AuraBeatEqualizer (Desktop 1.8 Cytomic SVF Parity)

public enum AuraBeatFilterKind {
    case bell
    case lowShelf
    case highShelf
}

public struct AuraBeatFilterSlot {
    public let kind: AuraBeatFilterKind
    public let frequencyHz: Float
    public init(kind: AuraBeatFilterKind, frequencyHz: Float) {
        self.kind = kind
        self.frequencyHz = frequencyHz
    }
}

public struct AuraBeatEqLayout {
    public static let manualBandsHz: [Float] = [60.0, 150.0, 400.0, 1000.0, 2500.0, 6000.0, 14000.0]
    public static let manualQ: Float = 1.0
    public static let manualFirst: Int = 0
    public static let manualCount: Int = 7
    public static let toneLow: Int = 7
    public static let toneMid: Int = 8
    public static let toneHigh: Int = 9
    public static let totalSlots: Int = 10
    public static let manualRangeDb: Float = 12.0
    public static let toneSteps: Int = 5
    public static let toneDbPerStep: Float = 1.2
    public static let toneTiltHz: [Float] = [250.0, 4000.0]

    public static let slots: [AuraBeatFilterSlot] = [
        AuraBeatFilterSlot(kind: .lowShelf, frequencyHz: 60.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 150.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 400.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 1000.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 2500.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 6000.0),
        AuraBeatFilterSlot(kind: .highShelf, frequencyHz: 14000.0),
        AuraBeatFilterSlot(kind: .lowShelf, frequencyHz: 250.0),
        AuraBeatFilterSlot(kind: .bell, frequencyHz: 1000.0),
        AuraBeatFilterSlot(kind: .highShelf, frequencyHz: 4000.0)
    ]
}

public struct AuraBeatEqCurve {
    public let gainsDb: [Float]
    public let qs: [Float]
    public let preampDb: Float

    public static let flat: AuraBeatEqCurve = AuraBeatEqCurve.of(
        gainsDb: Array(repeating: 0.0, count: AuraBeatEqLayout.totalSlots),
        qs: Array(repeating: 0.707, count: AuraBeatEqLayout.totalSlots)
    )

    public static func of(gainsDb: [Float], qs: [Float]) -> AuraBeatEqCurve {
        return AuraBeatEqCurve(gainsDb: gainsDb, qs: qs, preampDb: preampFor(gainsDb: gainsDb, qs: qs))
    }

    public static func manualCurve(bandsDb: [Float]) -> AuraBeatEqCurve {
        var gains = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
        var qs = Array(repeating: Float(0.707), count: AuraBeatEqLayout.totalSlots)
        for band in 0..<AuraBeatEqLayout.manualCount {
            let val = band < bandsDb.count ? bandsDb[band] : 0.0
            gains[band] = max(-AuraBeatEqLayout.manualRangeDb, min(val, AuraBeatEqLayout.manualRangeDb))
            qs[band] = AuraBeatEqLayout.manualQ
        }
        return AuraBeatEqCurve.of(gainsDb: gains, qs: qs)
    }

    public static func toneCurve(x: Int, y: Int, focused: Bool) -> AuraBeatEqCurve {
        var gains = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
        var qs = Array(repeating: Float(0.707), count: AuraBeatEqLayout.totalSlots)
        let steps = AuraBeatEqLayout.toneSteps
        let clampedX = max(-steps, min(x, steps))
        let clampedY = max(-steps, min(y, steps))
        let tilt = Float(clampedX) * AuraBeatEqLayout.toneDbPerStep
        let contour = Float(clampedY) * AuraBeatEqLayout.toneDbPerStep

        gains[AuraBeatEqLayout.toneLow] = -tilt
        gains[AuraBeatEqLayout.toneHigh] = tilt
        gains[AuraBeatEqLayout.toneMid] = contour

        let shelfQ: Float = focused ? 0.9 : 0.5
        let bellQ: Float = focused ? 2.2 : 0.7
        qs[AuraBeatEqLayout.toneLow] = shelfQ
        qs[AuraBeatEqLayout.toneHigh] = shelfQ
        qs[AuraBeatEqLayout.toneMid] = bellQ
        return AuraBeatEqCurve.of(gainsDb: gains, qs: qs)
    }

    private static let responsePoints: Int = 96

    public static func preampFor(gainsDb: [Float], qs: [Float]) -> Float {
        var peak: Float = 0.0
        for point in 0..<responsePoints {
            let hz = responseFrequency(point: point)
            var sum: Float = 0.0
            for slot in 0..<AuraBeatEqLayout.totalSlots {
                sum += sectionGainDb(slot: AuraBeatEqLayout.slots[slot], gainDb: gainsDb[slot], q: qs[slot], hz: hz)
            }
            if sum > peak {
                peak = sum
            }
        }
        return -peak
    }

    private static func responseFrequency(point: Int) -> Float {
        let fraction = Double(point) / Double(responsePoints - 1)
        return Float(20.0 * pow(1000.0, fraction))
    }

    public static func sectionGainDb(slot: AuraBeatFilterSlot, gainDb: Float, q: Float, hz: Float) -> Float {
        if abs(gainDb) < 0.01 { return 0.0 }
        let a = pow(10.0, Double(gainDb) / 40.0)
        let a2 = a * a
        let x = Double(hz) / Double(slot.frequencyHz)
        let x2 = x * x
        let qq = Double(q * q)
        let magnitude: Double
        switch slot.kind {
        case .bell:
            let flat = (1.0 - x2) * (1.0 - x2)
            magnitude = sqrt((flat + x2 * a2 / qq) / (flat + x2 / (a2 * qq)))
        case .lowShelf:
            let common = x2 * a / qq
            magnitude = a * sqrt(((a - x2) * (a - x2) + common) / ((1.0 - a * x2) * (1.0 - a * x2) + common))
        case .highShelf:
            let common = x2 * a / qq
            magnitude = a * sqrt(((1.0 - a * x2) * (1.0 - a * x2) + common) / ((a - x2) * (a - x2) + common))
        }
        return Float(20.0 * log10(magnitude))
    }
}

public enum AuraBeatEqualizerPreset: String, CaseIterable {
    case flat = "FLAT"
    case acoustic = "ACOUSTIC"
    case bassBoost = "BASS_BOOST"
    case bassCut = "BASS_CUT"
    case vocal = "VOCAL"
    case trebleBoost = "TREBLE_BOOST"
    case trebleCut = "TREBLE_CUT"
    case loudness = "LOUDNESS"
    case spokenWord = "SPOKEN_WORD"
    case electronic = "ELECTRONIC"
    case rock = "ROCK"
    case hipHop = "HIP_HOP"
    case jazz = "JAZZ"
    case classical = "CLASSICAL"
    case smallSpeakers = "SMALL_SPEAKERS"
    case lateNight = "LATE_NIGHT"
    case custom = "CUSTOM"

    public var bandsDb: [Float] {
        switch self {
        case .flat: return [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
        case .acoustic: return [3.0, 1.5, 0.0, 1.5, 2.5, 2.0, 1.0]
        case .bassBoost: return [6.0, 4.0, 1.5, 0.0, 0.0, 0.0, 0.0]
        case .bassCut: return [-6.0, -4.0, -1.5, 0.0, 0.0, 0.0, 0.0]
        case .vocal: return [-3.0, -1.5, 1.0, 3.5, 3.0, 1.0, -1.0]
        case .trebleBoost: return [0.0, 0.0, 0.0, 0.0, 1.5, 3.5, 5.0]
        case .trebleCut: return [0.0, 0.0, 0.0, 0.0, -1.5, -3.5, -5.0]
        case .loudness: return [6.0, 3.5, 0.0, -1.5, -1.0, 2.0, 5.0]
        case .spokenWord: return [-5.0, -2.5, 1.5, 4.0, 3.5, 1.5, -2.0]
        case .electronic: return [5.0, 3.0, -1.0, 0.0, 1.0, 3.0, 4.0]
        case .rock: return [4.0, 2.5, -1.0, -1.5, 1.0, 3.0, 3.5]
        case .hipHop: return [6.0, 4.0, 0.5, -1.0, 0.5, 2.0, 2.5]
        case .jazz: return [3.0, 1.5, 0.0, 1.0, 1.5, 2.0, 2.5]
        case .classical: return [3.0, 2.0, 0.0, 0.0, 1.0, 2.5, 3.0]
        case .smallSpeakers: return [5.0, 4.0, 2.0, 0.5, 0.0, -1.0, -2.0]
        case .lateNight: return [3.0, 1.0, 0.0, 1.5, 1.0, -1.0, -3.0]
        case .custom: return []
        }
    }

    public static func matching(bandsDb: [Float]) -> AuraBeatEqualizerPreset {
        for preset in AuraBeatEqualizerPreset.allCases {
            if preset == .custom { continue }
            let pBands = preset.bandsDb
            if pBands.count == bandsDb.count {
                var match = true
                for i in 0..<pBands.count {
                    if abs(pBands[i] - bandsDb[i]) >= 0.05 {
                        match = false
                        break
                    }
                }
                if match { return preset }
            }
        }
        return .custom
    }
}

public final class AuraBeatEqualizer {
    public static let glideFrames: Int = 64
    public static let glideRate: Float = 0.08
    public static let settledDb: Float = 0.01
    public static let settledBalance: Float = 0.0005
    public static let minQ: Float = 0.05
    public static let minHz: Float = 10.0
    public static let maxFrequencyFraction: Float = 0.45
    public static let denormalFloor: Float = 1e-12

    private struct Tuning {
        let curve: AuraBeatEqCurve
        let balance: Float
        static let off = Tuning(curve: .flat, balance: 0.0)
    }

    private var target: Tuning = .off
    public private(set) var channels: Int = 0
    public private(set) var sampleRate: Double = 0.0

    private var currentGainDb = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var currentQ = Array(repeating: Float(0.707), count: AuraBeatEqLayout.totalSlots)
    public private(set) var currentPreampDb: Float = 0.0
    public private(set) var currentBalance: Float = 0.0

    private var coeffA1 = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var coeffA2 = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var coeffA3 = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var mixInput = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var mixBand = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)
    private var mixLow = Array(repeating: Float(0.0), count: AuraBeatEqLayout.totalSlots)

    private var activeSlots = Array(repeating: 0, count: AuraBeatEqLayout.totalSlots)
    private var running = Array(repeating: false, count: AuraBeatEqLayout.totalSlots)

    private var state: [Float] = []
    private var channelGain: [Float] = []

    public var isEffectivelyFlat: Bool {
        return abs(target.balance) < AuraBeatEqualizer.settledBalance &&
               abs(target.curve.preampDb) < AuraBeatEqualizer.settledDb &&
               target.curve.gainsDb.allSatisfy { abs($0) < AuraBeatEqualizer.settledDb }
    }

    public init(channels: Int = 2, sampleRate: Double = 44100.0) {
        configure(channels: channels, sampleRate: sampleRate)
    }

    public func setTuning(enabled: Bool, curve: AuraBeatEqCurve, balance: Float) {
        let clampedBalance = max(-1.0, min(balance, 1.0))
        target = enabled ? Tuning(curve: curve, balance: clampedBalance) : Tuning.off
    }

    public func configure(channels: Int, sampleRate: Double) {
        let ch = max(1, channels)
        let sr = sampleRate > 0 ? sampleRate : 44100.0
        if ch == self.channels && sr == self.sampleRate { return }
        self.channels = ch
        self.sampleRate = sr
        self.state = Array(repeating: 0.0, count: ch * AuraBeatEqLayout.totalSlots * 2)
        self.channelGain = Array(repeating: 1.0, count: ch)
        self.running = Array(repeating: false, count: AuraBeatEqLayout.totalSlots)
        snapToTarget()
    }

    public func reset() {
        for i in 0..<state.count { state[i] = 0.0 }
        for i in 0..<running.count { running[i] = false }
        snapToTarget()
    }

    public func resetStateOnly() {
        for i in 0..<state.count { state[i] = 0.0 }
        for i in 0..<running.count { running[i] = false }
    }

    private func snapToTarget() {
        let tuning = target
        for i in 0..<AuraBeatEqLayout.totalSlots {
            currentGainDb[i] = tuning.curve.gainsDb[i]
            currentQ[i] = tuning.curve.qs[i]
        }
        currentPreampDb = tuning.curve.preampDb
        currentBalance = tuning.balance
    }

    private func glideTowards(tuning: Tuning) {
        for slot in 0..<AuraBeatEqLayout.totalSlots {
            currentGainDb[slot] = linearGlide(current: currentGainDb[slot], target: tuning.curve.gainsDb[slot])
            currentQ[slot] = geometricGlide(current: currentQ[slot], target: tuning.curve.qs[slot])
        }
        currentPreampDb = linearGlide(current: currentPreampDb, target: tuning.curve.preampDb)
        currentBalance = linearGlide(current: currentBalance, target: tuning.balance)
    }

    private func linearGlide(current: Float, target: Float) -> Float {
        return current + (target - current) * AuraBeatEqualizer.glideRate
    }

    private func geometricGlide(current: Float, target: Float) -> Float {
        let from = log(max(AuraBeatEqualizer.minQ, current))
        let to = log(max(AuraBeatEqualizer.minQ, target))
        return exp(from + (to - from) * AuraBeatEqualizer.glideRate)
    }

    private func isFlat(tuning: Tuning) -> Bool {
        return abs(tuning.balance) < AuraBeatEqualizer.settledBalance &&
               abs(tuning.curve.preampDb) < AuraBeatEqualizer.settledDb &&
               tuning.curve.gainsDb.allSatisfy { abs($0) < AuraBeatEqualizer.settledDb }
    }

    private func isSettled(tuning: Tuning) -> Bool {
        if abs(currentBalance - tuning.balance) >= AuraBeatEqualizer.settledBalance { return false }
        if abs(currentPreampDb - tuning.curve.preampDb) >= AuraBeatEqualizer.settledDb { return false }
        for slot in 0..<AuraBeatEqLayout.totalSlots {
            if abs(currentGainDb[slot] - tuning.curve.gainsDb[slot]) >= AuraBeatEqualizer.settledDb { return false }
        }
        return true
    }

    private func prepareSections() -> Int {
        var active = 0
        for slot in 0..<AuraBeatEqLayout.totalSlots {
            if abs(currentGainDb[slot]) >= AuraBeatEqualizer.settledDb {
                updateCoefficients(slot: slot)
                activeSlots[active] = slot
                active += 1
                running[slot] = true
            } else if running[slot] {
                clearState(slot: slot)
                running[slot] = false
            }
        }
        return active
    }

    private func updateCoefficients(slot: Int) {
        let spec = AuraBeatEqLayout.slots[slot]
        let a = pow(10.0, currentGainDb[slot] / 40.0)
        let q = max(AuraBeatEqualizer.minQ, currentQ[slot])
        let base = tan(Float.pi * usableFrequency(hz: spec.frequencyHz) / Float(sampleRate))
        let g: Float
        let k: Float
        switch spec.kind {
        case .bell:
            g = base
            k = 1.0 / (q * a)
            mixInput[slot] = 1.0
            mixBand[slot] = k * (a * a - 1.0)
            mixLow[slot] = 0.0
        case .lowShelf:
            g = base / sqrt(a)
            k = 1.0 / q
            mixInput[slot] = 1.0
            mixBand[slot] = k * (a - 1.0)
            mixLow[slot] = a * a - 1.0
        case .highShelf:
            g = base * sqrt(a)
            k = 1.0 / q
            mixInput[slot] = a * a
            mixBand[slot] = k * (1.0 - a) * a
            mixLow[slot] = 1.0 - a * a
        }
        let d = 1.0 / (1.0 + g * (g + k))
        coeffA1[slot] = d
        coeffA2[slot] = g * d
        coeffA3[slot] = g * (g * d)
    }

    private func usableFrequency(hz: Float) -> Float {
        return max(AuraBeatEqualizer.minHz, min(hz, Float(sampleRate) * AuraBeatEqualizer.maxFrequencyFraction))
    }

    private func prepareChannelGains() {
        let preamp = pow(10.0, currentPreampDb / 20.0)
        if channels == 2 {
            channelGain[0] = preamp * min(1.0, 1.0 - currentBalance)
            channelGain[1] = preamp * min(1.0, 1.0 + currentBalance)
        } else {
            for i in 0..<channels {
                channelGain[i] = preamp
            }
        }
    }

    @inline(__always)
    private func section(slot: Int, channel: Int, input: Float) -> Float {
        let i = (channel * AuraBeatEqLayout.totalSlots + slot) * 2
        let ic1 = state[i]
        let ic2 = state[i + 1]
        let v3 = input - ic2
        let v1 = coeffA1[slot] * ic1 + coeffA2[slot] * v3
        let v2 = ic2 + coeffA2[slot] * ic1 + coeffA3[slot] * v3
        state[i] = 2.0 * v1 - ic1
        state[i + 1] = 2.0 * v2 - ic2
        return mixInput[slot] * input + mixBand[slot] * v1 + mixLow[slot] * v2
    }

    private func clearState(slot: Int) {
        for channel in 0..<channels {
            let i = (channel * AuraBeatEqLayout.totalSlots + slot) * 2
            state[i] = 0.0
            state[i + 1] = 0.0
        }
    }

    private func flushDenormals(active: Int) {
        for index in 0..<active {
            let slot = activeSlots[index]
            for channel in 0..<channels {
                let i = (channel * AuraBeatEqLayout.totalSlots + slot) * 2
                if abs(state[i]) < AuraBeatEqualizer.denormalFloor { state[i] = 0.0 }
                if abs(state[i + 1]) < AuraBeatEqualizer.denormalFloor { state[i + 1] = 0.0 }
            }
        }
    }

    public func processInterleaved(block: UnsafeMutablePointer<Float>, count: Int) {
        if count == 0 || channels == 0 || sampleRate == 0 { return }
        let tuning = target
        if isFlat(tuning: tuning) && isSettled(tuning: tuning) { return }

        var index = 0
        while index < count {
            let remaining = count - index
            let blockSize = min(remaining, AuraBeatEqualizer.glideFrames * channels)
            glideTowards(tuning: tuning)
            let active = prepareSections()
            prepareChannelGains()

            var at = index
            let end = index + blockSize
            while at < end {
                for channel in 0..<channels {
                    if at >= end { break }
                    var sample = block[at]
                    for slotIdx in 0..<active {
                        sample = section(slot: activeSlots[slotIdx], channel: channel, input: sample)
                    }
                    block[at] = sample * channelGain[channel]
                    at += 1
                }
            }
            flushDenormals(active: active)
            index = end
        }
    }

    public func processPlanar(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int) {
        if frames == 0 || channels < 2 || sampleRate == 0 { return }
        let tuning = target
        if isFlat(tuning: tuning) && isSettled(tuning: tuning) { return }

        var index = 0
        while index < frames {
            let remaining = frames - index
            let blockSize = min(remaining, AuraBeatEqualizer.glideFrames)
            glideTowards(tuning: tuning)
            let active = prepareSections()
            prepareChannelGains()

            let end = index + blockSize
            for at in index..<end {
                var sL = left[at]
                for slotIdx in 0..<active {
                    sL = section(slot: activeSlots[slotIdx], channel: 0, input: sL)
                }
                left[at] = sL * channelGain[0]

                var sR = right[at]
                for slotIdx in 0..<active {
                    sR = section(slot: activeSlots[slotIdx], channel: 1, input: sR)
                }
                right[at] = sR * channelGain[1]
            }
            flushDenormals(active: active)
            index = end
        }
    }
}

// MARK: - 16. Component 5: AuraBeatPCMProcessor (Processing Order Parity)

public final class AuraBeatPCMProcessor {
    public let spatialProcessor: AuraBeatSpatialAudioProcessor
    public let equalizer: AuraBeatEqualizer
    public private(set) var isCurrentlySilent: Bool = false
    public private(set) var silenceSkippedSeconds: Double = 0.0
    private var consecutiveSilenceFrames: Int = 0

    public init(spatialProcessor: AuraBeatSpatialAudioProcessor, equalizer: AuraBeatEqualizer) {
        self.spatialProcessor = spatialProcessor
        self.equalizer = equalizer
    }

    public func reset() {
        spatialProcessor.reset()
        equalizer.reset()
        isCurrentlySilent = false
        silenceSkippedSeconds = 0.0
        consecutiveSilenceFrames = 0
    }

    public func processInterleaved(
        ptr: UnsafeMutablePointer<Float>,
        frames: Int,
        silenceSkippingEnabled: Bool,
        sampleRate: Double
    ) {
        // Stage 1: Spatial Audio Widening (DesktopAudioEngine.kt: blend)
        if spatialProcessor.enabled && spatialProcessor.applies {
            spatialProcessor.processInterleaved(samples: ptr, count: frames * 2)
        }

        // Stage 2: Equalizer and Preamp (DesktopEqualizer)
        equalizer.processInterleaved(block: ptr, count: frames * 2)

        // Stage 3: Silence Detection (RMS < 0.001 / -60 dBFS)
        var sumEnergy: Float = 0.0
        for i in 0..<frames {
            let l = ptr[i * 2]
            let r = ptr[i * 2 + 1]
            sumEnergy += (l * l + r * r) * 0.5
        }
        let rms = sqrt(sumEnergy / Float(frames))
        updateSilence(rms: rms, frames: frames, silenceSkippingEnabled: silenceSkippingEnabled, sampleRate: sampleRate)
    }

    public func processPlanar(
        left: UnsafeMutablePointer<Float>,
        right: UnsafeMutablePointer<Float>,
        frames: Int,
        silenceSkippingEnabled: Bool,
        sampleRate: Double
    ) {
        // Stage 1: Spatial Audio Widening
        if spatialProcessor.enabled && spatialProcessor.applies {
            spatialProcessor.processPlanar(left: left, right: right, frames: frames)
        }

        // Stage 2: Equalizer and Preamp
        equalizer.processPlanar(left: left, right: right, frames: frames)

        // Stage 3: Silence Detection
        var sumEnergy: Float = 0.0
        for i in 0..<frames {
            let l = left[i]
            let r = right[i]
            sumEnergy += (l * l + r * r) * 0.5
        }
        let rms = sqrt(sumEnergy / Float(frames))
        updateSilence(rms: rms, frames: frames, silenceSkippingEnabled: silenceSkippingEnabled, sampleRate: sampleRate)
    }

    private func updateSilence(rms: Float, frames: Int, silenceSkippingEnabled: Bool, sampleRate: Double) {
        let sr = sampleRate > 0 ? sampleRate : 44100.0
        if rms < 0.001 { // -60 dBFS
            consecutiveSilenceFrames += frames
            let silentSeconds = Double(consecutiveSilenceFrames) / sr
            if silentSeconds >= 1.0 {
                isCurrentlySilent = true
                if silenceSkippingEnabled {
                    silenceSkippedSeconds += Double(frames) / sr
                }
            }
        } else {
            consecutiveSilenceFrames = 0
            isCurrentlySilent = false
        }
    }
}

// MARK: - 17. Component 6: AuraBeatAudioLifecycleManager

public final class AuraBeatAudioLifecycleManager {
    private unowned let dspEngine: AuraBeatDSPEngine

    public init(dspEngine: AuraBeatDSPEngine) {
        self.dspEngine = dspEngine
    }

    public func onTrackChanged() {
        dspEngine.reset()
        dspEngine.resetTapCounters()
    }

    public func onSeek() {
        dspEngine.equalizer.resetStateOnly()
        dspEngine.spatialAudio.reset()
    }

    public func onFormatChanged(format: AudioStreamBasicDescription) {
        dspEngine.prepare(format: format)
    }

    public func onPause() {
    }

    public func onResume() {
    }
}

// MARK: - 18. Component 7: AuraBeatDSPDiagnostics

public struct AuraBeatDSPDiagnostics {
    public let sampleRate: Double
    public let channels: Int
    public let isFormatValid: Bool
    public let isNonInterleaved: Bool
    public let spatialEnabled: Bool
    public let spatialActive: Bool
    public let spatialBypassReason: String
    public let equalizerEnabled: Bool
    public let eqMode: String
    public let preampAttenuationDb: Float
    public let balance: Float
    public let preset: String
    public let callbackCount: Int64
    public let processedFrames: Int64
    public let silenceSkippingEnabled: Bool
    public let isCurrentlySilent: Bool
    public let silenceSkippedSeconds: Double

    public func toDictionary() -> [String: Any] {
        return [
            "sampleRate": sampleRate,
            "channels": channels,
            "isFormatValid": isFormatValid,
            "isNonInterleaved": isNonInterleaved,
            "spatialEnabled": spatialEnabled,
            "spatialActive": spatialActive,
            "spatialBypassReason": spatialBypassReason,
            "equalizerEnabled": equalizerEnabled,
            "eqMode": eqMode,
            "preampAttenuationDb": preampAttenuationDb,
            "balance": balance,
            "preset": preset,
            "callbackCount": callbackCount,
            "processedFrames": processedFrames,
            "silenceSkippingEnabled": silenceSkippingEnabled,
            "isCurrentlySilent": isCurrentlySilent,
            "silenceSkippedSeconds": silenceSkippedSeconds
        ]
    }
}

// MARK: - 19. Component 8: AuraBeatDSPEngine (Master Orchestrator Facade)

public final class AuraBeatDSPEngine {
    public static let shared = AuraBeatDSPEngine()

    public let config = AuraBeatDSPConfiguration.shared
    public private(set) var sampleRate: Double = 44100.0
    public private(set) var channels: Int = 2

    public private(set) var streamFormat: AudioStreamBasicDescription? = nil
    public private(set) var isFormatValid: Bool = true
    public private(set) var isNonInterleaved: Bool = false

    public private(set) var spatialAudio: AuraBeatSpatialAudioProcessor
    public private(set) var equalizer: AuraBeatEqualizer
    public private(set) var pcmProcessor: AuraBeatPCMProcessor
    public private(set) var lifecycle: AuraBeatAudioLifecycleManager!

    public private(set) var callbackCount: Int64 = 0
    public private(set) var processedFrames: Int64 = 0

    // Backward compatibility properties matching RealtimeAudioProcessor
    public var spatialEnabled: Bool {
        get { return spatialAudio.enabled }
        set { setSpatialAudio(enabled: newValue) }
    }

    public var preampAttenuationDb: Float {
        return equalizer.currentPreampDb
    }

    public var isEffectivelyFlat: Bool {
        return equalizer.isEffectivelyFlat
    }

    public var isBassBoostActive: Bool {
        return config.bassBoostEnabled && config.bassBoostGain > 0.1
    }

    public var isWidenerActive: Bool {
        return spatialAudio.enabled && spatialAudio.applies
    }

    private init() {
        self.spatialAudio = AuraBeatSpatialAudioProcessor(channels: 2, sampleRate: 44100.0)
        self.equalizer = AuraBeatEqualizer(channels: 2, sampleRate: 44100.0)
        self.pcmProcessor = AuraBeatPCMProcessor(spatialProcessor: spatialAudio, equalizer: equalizer)
        self.lifecycle = AuraBeatAudioLifecycleManager(dspEngine: self)
        self.spatialAudio.enabled = config.spatialAudioEnabled
        applyConfigurationToEqualizer()
    }

    public func syncWithConfiguration() {
        self.spatialAudio.enabled = config.spatialAudioEnabled
        applyConfigurationToEqualizer()
    }

    public func prepare(format: AudioStreamBasicDescription) {
        self.streamFormat = format
        let validation = AuraBeatAudioFormatValidator.validateASBD(format)
        self.isFormatValid = validation.isValid
        self.isNonInterleaved = validation.isNonInterleaved
        self.sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 44100.0
        self.channels = Int(format.mChannelsPerFrame > 0 ? format.mChannelsPerFrame : 2)

        let currentSpatialEnabled = self.spatialAudio.enabled
        self.spatialAudio = AuraBeatSpatialAudioProcessor(channels: self.channels, sampleRate: self.sampleRate)
        self.spatialAudio.enabled = currentSpatialEnabled

        self.equalizer.configure(channels: self.channels, sampleRate: self.sampleRate)
        self.pcmProcessor = AuraBeatPCMProcessor(spatialProcessor: spatialAudio, equalizer: equalizer)

        reset()
        applyConfigurationToEqualizer()
        print("[AuraBeatDSPEngine] Prepared format: \(self.sampleRate) Hz, \(self.channels) ch, isNonInterleaved=\(self.isNonInterleaved), valid=\(self.isFormatValid)")
    }

    public func prepare(sampleRate: Double, channels: Int) {
        var desc = AudioStreamBasicDescription()
        desc.mFormatID = kAudioFormatLinearPCM
        desc.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked
        desc.mSampleRate = sampleRate > 0 ? sampleRate : 44100.0
        desc.mChannelsPerFrame = UInt32(channels > 0 ? channels : 2)
        desc.mBitsPerChannel = 32
        desc.mBytesPerFrame = desc.mChannelsPerFrame * 4
        desc.mFramesPerPacket = 1
        desc.mBytesPerPacket = desc.mBytesPerFrame
        prepare(format: desc)
    }

    public func reset() {
        pcmProcessor.reset()
    }

    public func resetTapCounters() {
        callbackCount = 0
        processedFrames = 0
        spatialAudio.resetCounters()
    }

    public func setSpatialAudio(enabled: Bool) {
        config.spatialAudioEnabled = enabled
        spatialAudio.enabled = enabled
    }

    public func setSpatial(enabled: Bool, width: Float = 2.5) {
        setSpatialAudio(enabled: enabled)
    }

    public func setEqualizerMode(mode: String) {
        switch mode.lowercased() {
        case "off":
            config.eqMode = .off
        case "dynamic":
            config.eqMode = .dynamicMode
        default:
            config.eqMode = .manual
        }
        applyConfigurationToEqualizer()
    }

    public func setManualBands(_ bands: [Float]) {
        for (i, val) in bands.prefix(7).enumerated() {
            config.manualBands[i] = val
        }
        config.presetName = AuraBeatEqualizerPreset.matching(bandsDb: config.manualBands).rawValue
        if config.eqMode != .manual {
            config.eqMode = .manual
        }
        applyConfigurationToEqualizer()
    }

    public func setTonePad(x: Int, y: Int, focused: Bool) {
        config.toneX = max(-5, min(x, 5))
        config.toneY = max(-5, min(y, 5))
        config.toneFocused = focused
        config.eqMode = .dynamicMode
        applyConfigurationToEqualizer()
    }

    public func setBalance(_ balance: Float) {
        config.balance = max(-1.0, min(balance, 1.0))
        applyConfigurationToEqualizer()
    }

    public func setPreset(_ preset: String) {
        let normalized = preset.uppercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
        if let p = AuraBeatEqualizerPreset(rawValue: normalized) ?? AuraBeatEqualizerPreset(rawValue: preset.uppercased()), p != .custom {
            config.presetName = p.rawValue
            let pBands = p.bandsDb
            for i in 0..<min(7, pBands.count) {
                config.manualBands[i] = pBands[i]
            }
            config.eqMode = .manual
            applyConfigurationToEqualizer()
        } else if normalized == "AUDIOPHILE_CLEAR" {
            config.presetName = "AUDIOPHILE_CLEAR"
            config.manualBands = [4.5, 3.5, 1.0, 1.5, 2.0, 2.5, 3.0]
            config.eqMode = .manual
            applyConfigurationToEqualizer()
        } else if normalized == "SUB_BASS" {
            config.presetName = "SUB_BASS"
            config.manualBands = [6.0, 4.5, 1.5, 0.5, 1.0, 1.5, 2.0]
            config.eqMode = .manual
            applyConfigurationToEqualizer()
        } else if normalized == "AURA_SIGNATURE" {
            config.presetName = "AURA_SIGNATURE"
            config.manualBands = [3.0, 2.0, 1.5, 1.0, 1.5, 2.0, 2.5]
            config.eqMode = .manual
            applyConfigurationToEqualizer()
        }
    }

    public func setBassBoost(enabled: Bool, gainDb: Float = 12.0) {
        config.bassBoostEnabled = enabled
        config.bassBoostGain = gainDb
        if enabled {
            config.manualBands[0] = min(12.0, gainDb * 0.5)
            config.manualBands[1] = min(12.0, gainDb * 0.3)
        } else {
            config.manualBands[0] = 0.0
            config.manualBands[1] = 0.0
        }
        applyConfigurationToEqualizer()
    }

    public func setSubBass(enabled: Bool, gainDb: Float = 12.0) {
        setBassBoost(enabled: enabled, gainDb: gainDb)
    }

    public func setSilenceSkipping(enabled: Bool) {
        config.silenceSkippingEnabled = enabled
    }

    public func setPlaybackSpeed(_ speed: Float) {
        config.playbackSpeed = max(0.25, min(speed, 3.0))
    }

    private func applyConfigurationToEqualizer() {
        switch config.eqMode {
        case .off:
            equalizer.setTuning(enabled: false, curve: .flat, balance: config.balance)
        case .manual:
            let curve = AuraBeatEqCurve.manualCurve(bandsDb: config.manualBands)
            equalizer.setTuning(enabled: true, curve: curve, balance: config.balance)
        case .dynamicMode:
            let curve = AuraBeatEqCurve.toneCurve(x: config.toneX, y: config.toneY, focused: config.toneFocused)
            equalizer.setTuning(enabled: true, curve: curve, balance: config.balance)
        }
    }

    public func processAudioBufferList(_ bufferListInOut: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        guard frames > 0 else { return }
        callbackCount += 1

        guard isFormatValid else {
            spatialAudio.recordError("Invalid ASBD: non-Float or non-LPCM")
            return
        }

        let layout = AuraBeatAudioFormatValidator.classifyBufferList(
            bufferListInOut,
            isNonInterleaved: isNonInterleaved,
            frames: frames
        )

        switch layout {
        case .interleavedStereo(let ptr):
            pcmProcessor.processInterleaved(
                ptr: ptr,
                frames: frames,
                silenceSkippingEnabled: config.silenceSkippingEnabled,
                sampleRate: sampleRate
            )
            processedFrames += Int64(frames)

        case .planarStereo(let left, let right):
            pcmProcessor.processPlanar(
                left: left,
                right: right,
                frames: frames,
                silenceSkippingEnabled: config.silenceSkippingEnabled,
                sampleRate: sampleRate
            )
            processedFrames += Int64(frames)

        case .monoBypass:
            // Bit-identical full-pipeline bypass: spatial widening, crossfeed, biquad EQ,
            // and preamp attenuation are completely skipped to preserve mono signal 100% untouched.
            break

        case .multichannelBypass:
            // Bit-identical full-pipeline bypass: spatial widening, crossfeed, biquad EQ,
            // and preamp attenuation are completely skipped to preserve discrete channel beds.
            break

        case .invalid(let reason):
            spatialAudio.recordError(reason)
        }
    }

    public func processInterleaved(samples: inout [Float], frameCount: Int) {
        samples.withUnsafeMutableBufferPointer { bufferPtr in
            guard let baseAddr = bufferPtr.baseAddress else { return }
            pcmProcessor.processInterleaved(
                ptr: baseAddr,
                frames: frameCount,
                silenceSkippingEnabled: config.silenceSkippingEnabled,
                sampleRate: sampleRate
            )
        }
    }

    public func getDiagnostics() -> AuraBeatDSPDiagnostics {
        let spatialActive = spatialAudio.enabled && spatialAudio.applies && isFormatValid
        let bypassReason: String
        if !isFormatValid {
            bypassReason = "Invalid ASBD Format"
        } else if !spatialAudio.enabled {
            bypassReason = "Disabled by User"
        } else if !spatialAudio.applies {
            bypassReason = channels == 1 ? "Mono Input (Bit-Identical Bypass)" : "Multichannel Input (Bit-Identical Bypass)"
        } else {
            bypassReason = "None (Active)"
        }

        return AuraBeatDSPDiagnostics(
            sampleRate: sampleRate,
            channels: channels,
            isFormatValid: isFormatValid,
            isNonInterleaved: isNonInterleaved,
            spatialEnabled: spatialAudio.enabled,
            spatialActive: spatialActive,
            spatialBypassReason: bypassReason,
            equalizerEnabled: !isEffectivelyFlat,
            eqMode: config.eqMode.rawValue,
            preampAttenuationDb: preampAttenuationDb,
            balance: config.balance,
            preset: config.presetName,
            callbackCount: callbackCount,
            processedFrames: processedFrames,
            silenceSkippingEnabled: config.silenceSkippingEnabled,
            isCurrentlySilent: pcmProcessor.isCurrentlySilent,
            silenceSkippedSeconds: pcmProcessor.silenceSkippedSeconds
        )
    }

    public func getDiagnosticsDictionary() -> [String: Any] {
        return getDiagnostics().toDictionary()
    }
}

// MARK: - 20. Backward Compatibility Aliases
public typealias RealtimeAudioProcessor = AuraBeatDSPEngine
public typealias DesktopSpatialAudio = AuraBeatSpatialAudioProcessor
public typealias EqualizerEngine = AuraBeatEqualizer
