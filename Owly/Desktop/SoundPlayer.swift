// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AVFoundation

@MainActor final class SoundPlayer {
    private var players: [Sound: AVAudioPlayer] = [:]
    private var lastPlayed: [Sound: Date] = [:]

    func play(_ s: Sound, volume: Float = 0.5) {
        guard Prefs.shared.sounds else { return }
		
        if let t = lastPlayed[s], Date().timeIntervalSince(t) < 0.08 { return }
        lastPlayed[s] = Date()
        guard let p = players[s] ?? (try? AVAudioPlayer(data: s.wav)) else { return }
        players[s] = p
        p.volume = volume
        p.currentTime = 0
        p.play()
    }

    func stop() { for p in players.values { p.stop() } }
}
