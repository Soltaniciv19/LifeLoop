import AVFoundation
import Foundation
import Observation

@MainActor @Observable
final class AudioEngine {
    private(set) var isPlaying = false
    private(set) var errorMessage: String?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var retiringPlayer: AVAudioPlayer?
    @ObservationIgnored private var fadeTask: Task<Void, Never>?
    @ObservationIgnored private var loaded: Soundscape?
    @ObservationIgnored private var automaticContext = false
    @ObservationIgnored private var automaticPlayback = false

    func synchronize(_ preferences: Preferences, autoPlay: Bool) {
        let changedContext = automaticContext != autoPlay
        automaticContext = autoPlay
        if changedContext, autoPlay {
            if !isPlaying { play(preferences, automatic: true) }
        } else if changedContext, automaticPlayback {
            pause()
        }
        if isPlaying && loaded != preferences.sound {
            play(preferences, automatic: automaticPlayback)
        } else if isPlaying {
            player?.setVolume(volume(preferences), fadeDuration: 0.18)
        }
    }

    func toggle(_ preferences: Preferences) {
        if isPlaying { pause() } else { play(preferences, automatic: false) }
    }

    private func play(_ preferences: Preferences, automatic: Bool) {
        errorMessage = nil
        do {
            if loaded != preferences.sound || player == nil {
                guard let url = Bundle.main.url(forResource: preferences.sound.file, withExtension: "m4a") else {
                    throw CocoaError(.fileNoSuchFile)
                }
                let replacement = try AVAudioPlayer(contentsOf: url)
                replacement.numberOfLoops = -1
                replacement.volume = 0
                replacement.prepareToPlay()
                retire(player, stop: true)
                player = replacement
                loaded = preferences.sound
            } else {
                cancelFade()
            }
            guard player?.play() == true else { throw CocoaError(.fileReadUnknown) }
            isPlaying = true
            automaticPlayback = automatic
            player?.setVolume(volume(preferences), fadeDuration: 0.32)
        } catch {
            isPlaying = false
            automaticPlayback = false
            errorMessage = "Couldn’t play \(preferences.sound.rawValue). \(error.localizedDescription)"
        }
    }

    private func pause() {
        isPlaying = false
        automaticPlayback = false
        retire(player, stop: false)
    }

    private func volume(_ preferences: Preferences) -> Float {
        preferences.muted ? 0 : Float(preferences.volume)
    }

    private func cancelFade() {
        fadeTask?.cancel()
        fadeTask = nil
        if let retiringPlayer, retiringPlayer !== player { retiringPlayer.stop() }
        retiringPlayer = nil
    }

    private func retire(_ player: AVAudioPlayer?, stop: Bool) {
        cancelFade()
        guard let player, player.isPlaying else { return }
        retiringPlayer = player
        player.setVolume(0, fadeDuration: 0.24)
        fadeTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(260)) } catch { return }
            if stop { player.stop() } else { player.pause() }
            self?.retiringPlayer = nil
        }
    }
}
