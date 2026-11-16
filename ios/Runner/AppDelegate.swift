import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let channelName = "com.aurabeat.audio/quality"
  private let atmosChannelName = "aurabeat/dolby_atmos"
  private let atmosPlayer = AtmosPlayer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    setupMethodChannel()
    setupDolbyAtmosChannel()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  private func setupMethodChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else { return }
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: controller.binaryMessenger)

    channel.setMethodCallHandler { (call: FlutterMethodCall, result: @escaping FlutterResult) in
      let audioManager = AuraBeatAudioManager.shared
      let prefManager = QualityPreferenceManager.shared

      switch call.method {
      case "init":
        audioManager.configureAudioSession(forSampleRate: 192000.0, isSpatial: true)
        result(true)

      case "play":
        let args = call.arguments as? [String: Any]
        let title = args?["title"] as? String ?? "Now Playing"
        let url = args?["url"] as? String
        let sampleRate = args?["sampleRate"] as? Double ?? 192000.0
        audioManager.play(title: title, urlString: url, sampleRate: sampleRate)
        result(true)

      case "pause":
        audioManager.pause()
        result(true)

      case "setVolume":
        let volume = (call.arguments as? Double) ?? 1.0
        audioManager.setVolume(Float(volume))
        result(true)

      case "setSpatialAudio":
        let enabled: Bool
        if let b = call.arguments as? Bool {
          enabled = b
        } else if let dict = call.arguments as? [String: Any], let b = dict["enabled"] as? Bool {
          enabled = b
        } else {
          enabled = false
        }
        audioManager.setSpatialAudio(enabled: enabled)
        result(true)

      case "setSpatial":
        if let args = call.arguments as? [String: Any], let enabled = args["enabled"] as? Bool {
          audioManager.setSpatialAudio(enabled: enabled)
        } else if let enabled = call.arguments as? Bool {
          audioManager.setSpatialAudio(enabled: enabled)
        } else {
          audioManager.setSpatialAudio(enabled: false)
        }
        result(true)

      case "setBassBoost":
        guard let args = call.arguments as? [String: Any] else {
          result(false)
          return
        }
        let enabled = args["enabled"] as? Bool ?? true
        let gainDb = Float(args["gainDb"] as? Double ?? 12.0)
        audioManager.setBassBoost(enabled: enabled, gainDb: gainDb)
        result(true)

      case "setEqualizer":
        if let bands = call.arguments as? [Double] {
          audioManager.setEqualizer(bands: bands.map { Float($0) })
          result(true)
        } else {
          result(false)
        }

      case "configureAudioSession":
        let sampleRate = (call.arguments as? Double) ?? 192000.0
        audioManager.configureAudioSession(forSampleRate: sampleRate, isSpatial: true)
        result(true)

      case "getOptimalQuality":
        let pref = prefManager.globalQuality
        let optimal = QualitySelector.optimalQuality(for: audioManager.currentConnectionType, userPreference: pref)
        result([
          "qualityId": optimal.rawValue,
          "name": optimal.displayName,
          "sampleRate": optimal.sampleRate,
          "bitDepth": optimal.bitDepth,
          "bitrateKbps": optimal.bitrateKbps,
          "isLossless": optimal.isLossless,
          "isHiRes": optimal.isHiRes,
          "connectionType": audioManager.currentConnectionType.rawValue
        ])

      case "getNetworkStatus":
        result(audioManager.currentConnectionType.rawValue)

      case "setPlaybackSpeed":
        let speed = (call.arguments as? Double) ?? 1.0
        audioManager.setPlaybackSpeed(Float(speed))
        result(true)

      case "setSilenceSkipping":
        let enabled = (call.arguments as? Bool) ?? false
        audioManager.setSilenceSkipping(enabled)
        result(true)

      case "setModernHlsTapEnabled":
        let enabled = (call.arguments as? Bool) ?? false
        audioManager.enableModernHlsAudioTap = enabled
        result(true)

      case "isModernHlsTapEnabled":
        result(audioManager.enableModernHlsAudioTap)

      case "getPipelineTelemetry":
        result(audioManager.getPipelineTelemetry().toDictionary())

      case "setQualityPreference":
        if let raw = call.arguments as? Int, let q = AudioQuality(rawValue: raw) {
          prefManager.globalQuality = q
          result(true)
        } else {
          result(false)
        }

      case "getQualityPreference":
        result(prefManager.globalQuality.rawValue)

      case "setArtistQualityOverride":
        guard let args = call.arguments as? [String: Any],
              let artistId = args["artistId"] as? String,
              let raw = args["quality"] as? Int,
              let q = AudioQuality(rawValue: raw) else {
          result(false)
          return
        }
        prefManager.saveOverride(quality: q, forArtistId: artistId)
        result(true)

      case "getArtistQualityOverride":
        guard let artistId = call.arguments as? String,
              let q = prefManager.quality(forArtistId: artistId) else {
          result(nil)
          return
        }
        result(q.rawValue)

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func setupDolbyAtmosChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else { return }
    let channel = FlutterMethodChannel(name: atmosChannelName, binaryMessenger: controller.binaryMessenger)

    channel.setMethodCallHandler { [weak self] (call: FlutterMethodCall, result: @escaping FlutterResult) in
      guard let self = self else {
        result(FlutterError(code: "PLAYER_UNAVAILABLE", message: "Player unavailable", details: nil))
        return
      }

      switch call.method {
      case "load":
        guard let args = call.arguments as? [String: Any],
              let url = args["url"] as? String else {
          result(FlutterError(code: "INVALID_ARGUMENT", message: "Missing stream URL", details: nil))
          return
        }

        let title = args["title"] as? String
        let artist = args["artist"] as? String
        let album = args["album"] as? String
        let duration = args["duration"] as? Double
        let codec = args["codec"] as? String
        let hasJoc = args["hasJoc"] as? Bool
        let jocState = args["jocState"] as? String
        let channelLayout = args["channelLayout"] as? String
        let bandwidth = args["bandwidth"] as? Int

        do {
          try self.atmosPlayer.load(
            urlString: url,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            codec: codec,
            hasJoc: hasJoc,
            jocState: jocState,
            channelLayout: channelLayout,
            bandwidth: bandwidth
          )
          result(true)
        } catch {
          result(FlutterError(code: "LOAD_ERROR", message: error.localizedDescription, details: nil))
        }

      case "play":
        self.atmosPlayer.play()
        result(true)

      case "pause":
        self.atmosPlayer.pause()
        result(true)

      case "seek":
        guard let args = call.arguments as? [String: Any],
              let seconds = args["seconds"] as? Double else {
          result(false)
          return
        }
        self.atmosPlayer.seek(seconds: seconds)
        result(true)

      case "status":
        result(self.atmosPlayer.getStatus())

      case "dispose":
        self.atmosPlayer.dispose()
        result(true)

      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
