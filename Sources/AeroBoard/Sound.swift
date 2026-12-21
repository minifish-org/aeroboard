import AVFAudio
import SwiftUI

/// Owned by a single game window. Only the serial audio queue touches the
/// players. They play once and sleep between actions. Stop also cancels cues
/// scheduled on the audio clock when the window leaves play or is muted.
final class SoundPlayer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.minifish.aeroboard.audio", qos: .userInitiated)
    private var players: [GameSound: AVAudioPlayer] = [:]
    private var firedAt = 0.0
    private var readyForResult = 0.0

    func play(_ cues: [GameSound]) {
        guard !cues.isEmpty else { return }
        queue.async { [self] in
            #if os(iOS)
                // Silent switch, no microphone, no interruption of other audio.
                let session = AVAudioSession.sharedInstance()
                if session.category != .ambient {
                    do { try session.setCategory(.ambient) } catch { return }
                }
            #endif
            for cue in cues {
                guard let player = player(for: cue) else { continue }
                guard player.prepareToPlay() else { continue }
                let now = player.deviceCurrentTime
                var start = now
                switch cue {
                case .fire: firedAt = now
                case .hit, .sink, .splash, .ripple:
                    start = max(now, firedAt + 0.14)
                    if cue == .sink { readyForResult = start + 0.48 }
                case .flip, .cascade: start += 0.08
                case .disc: readyForResult = now + 0.29
                case .takeoff: readyForResult = now + 0.48
                case .finish, .settle: start = max(now, readyForResult)
                default: break
                }
                player.currentTime = 0
                if start > now { player.play(atTime: start) } else { player.play() }
            }
        }
    }

    private func player(for cue: GameSound) -> AVAudioPlayer? {
        if let player = players[cue] { return player }
        guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav"),
            let player = try? AVAudioPlayer(contentsOf: url)
        else { return nil }
        players[cue] = player
        return player
    }

    func stop() {
        queue.async { [self] in
            for player in players.values { player.stop() }
            players.removeAll()
            firedAt = 0
            readyForResult = 0
        }
    }
}

struct SoundToggle: View {
    @Environment(Game.self) private var game

    var body: some View {
        @Bindable var game = game
        Toggle(isOn: $game.soundsEnabled) {
            Label("Sound effects", systemImage: game.soundsEnabled ? "speaker.wave.2" : "speaker.slash")
        }
        .accessibilityIdentifier("Sound effects")
    }
}
