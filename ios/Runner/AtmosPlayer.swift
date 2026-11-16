//
//  AtmosPlayer.swift
//  Runner
//
//  AuraBeat — Complete Dolby Atmos Online Streaming
//  Native AVPlayer with AVAudioSession (.playback, .moviePlayback),
//  HLS E-AC-3 JOC stream playback, background audio, lock-screen controls,
//  interruption handling, and route change management.
//

import Foundation
import AVFoundation
import MediaPlayer

final class AtmosPlayer: NSObject {

    private var player: AVPlayer?
    private var currentURL: URL?
    private var timeObserverToken: Any?

    // Now Playing Metadata
    private var currentTitle: String = "Dolby Atmos Stream"
    private var currentArtist: String = "AuraBeat"
    private var currentAlbum: String = "Spatial Audio"
    private var currentDuration: Double = 0.0

    override init() {
        super.init()
        setupAudioSessionNotifications()
        setupRemoteCommandCenter()
    }

    deinit {
        dispose()
    }

    func load(
        urlString: String,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        duration: Double? = nil
    ) throws {

        guard let url = URL(string: urlString),
              url.scheme == "https" else {
            throw NSError(
                domain: "AuraBeatAtmos",
                code: 1001,
                userInfo: [
                    NSLocalizedDescriptionKey:
                    "A valid HTTPS streaming URL is required."
                ]
            )
        }

        currentURL = url
        if let title = title { currentTitle = title }
        if let artist = artist { currentArtist = artist }
        if let album = album { currentAlbum = album }
        if let duration = duration { currentDuration = duration }

        let session = AVAudioSession.sharedInstance()

        try session.setCategory(
            .playback,
            mode: .moviePlayback,
            options: []
        )

        try session.setActive(true)

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)

        // Clean up previous observers
        removeTimeObserver()

        player = AVPlayer(playerItem: item)
        player?.automaticallyWaitsToMinimizeStalling = true

        setupPeriodicTimeObserver()
        updateNowPlayingInfo()
    }

    func play() {
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        player?.play()
        updateNowPlayingPlaybackState(isPlaying: true)
    }

    func pause() {
        player?.pause()
        updateNowPlayingPlaybackState(isPlaying: false)
    }

    func seek(seconds: Double) {
        let time = CMTime(
            seconds: seconds,
            preferredTimescale: 600
        )
        player?.seek(to: time) { [weak self] _ in
            self?.updateNowPlayingInfo()
        }
    }

    func getStatus() -> [String: Any] {

        guard let player = player,
              let item = player.currentItem else {
            return [
                "loaded": false,
                "playing": false,
                "status": "idle"
            ]
        }

        let status: String

        switch item.status {
        case .readyToPlay:
            status = "ready"
        case .failed:
            status = "failed"
        default:
            status = "loading"
        }

        let dur = item.duration.seconds.isFinite ? item.duration.seconds : currentDuration
        let cur = player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0.0

        return [
            "loaded": true,
            "playing": player.timeControlStatus == .playing,
            "status": status,
            "currentTime": cur,
            "duration": dur
        ]
    }

    func dispose() {
        removeTimeObserver()
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        currentURL = nil

        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    // MARK: - Remote Command Center (Lock Screen & Control Center)

    private func setupRemoteCommandCenter() {
        let commandCenter = MPRemoteCommandCenter.shared()

        commandCenter.playCommand.isEnabled = true
        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.play()
            return .success
        }

        commandCenter.pauseCommand.isEnabled = true
        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }

        commandCenter.togglePlayPauseCommand.isEnabled = true
        commandCenter.togglePlayPauseCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if self.player?.timeControlStatus == .playing {
                self.pause()
            } else {
                self.play()
            }
            return .success
        }

        commandCenter.changePlaybackPositionCommand.isEnabled = true
        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let positionEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            self?.seek(seconds: positionEvent.positionTime)
            return .success
        }
    }

    // MARK: - Now Playing Info Center

    private func updateNowPlayingInfo() {
        guard let player = player else { return }

        let item = player.currentItem
        let duration = (item?.duration.seconds.isFinite == true ? item?.duration.seconds : currentDuration) ?? 0.0
        let currentTime = (player.currentTime().seconds.isFinite == true ? player.currentTime().seconds : 0.0)

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentTitle,
            MPMediaItemPropertyArtist: currentArtist,
            MPMediaItemPropertyAlbumTitle: currentAlbum,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: player.timeControlStatus == .playing ? 1.0 : 0.0
        ]

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func updateNowPlayingPlaybackState(isPlaying: Bool) {
        guard var info = MPNowPlayingInfoCenter.default().nowPlayingInfo else {
            updateNowPlayingInfo()
            return
        }
        let currentTime = (player?.currentTime().seconds.isFinite == true ? player?.currentTime().seconds : 0.0) ?? 0.0
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        info[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    // MARK: - Audio Session Interruption & Route Change Handling

    private func setupAudioSessionNotifications() {
        let center = NotificationCenter.default

        center.addObserver(
            self,
            selector: #selector(handleInterruption),
            name: AVAudioSession.interruptionNotification,
            object: nil
        )

        center.addObserver(
            self,
            selector: #selector(handleRouteChange),
            name: AVAudioSession.routeChangeNotification,
            object: nil
        )
    }

    @objc private func handleInterruption(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: typeValue) else {
            return
        }

        switch type {
        case .began:
            pause()
        case .ended:
            guard let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt else { return }
            let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
            if options.contains(.shouldResume) {
                play()
            }
        @unknown default:
            break
        }
    }

    @objc private func handleRouteChange(notification: Notification) {
        guard let userInfo = notification.userInfo,
              let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else {
            return
        }

        switch reason {
        case .oldDeviceUnavailable:
            // Headphones unplugged / Bluetooth disconnected
            pause()
        default:
            break
        }
    }

    // MARK: - Time Observer

    private func setupPeriodicTimeObserver() {
        let interval = CMTime(seconds: 1.0, preferredTimescale: 600)
        timeObserverToken = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            self?.updateNowPlayingInfo()
        }
    }

    private func removeTimeObserver() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
    }
}
