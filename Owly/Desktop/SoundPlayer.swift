// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AVFoundation

@MainActor final class SoundPlayer {
	private var lastPlayed: [Sound: Date] = [:]
	private let speaker = Speaker()

	init() { speaker.prepare() }

	func play(_ s: Sound, volume: Float = 0.5) {
		guard Prefs.shared.sounds else { return }
		if let t = lastPlayed[s], Date().timeIntervalSince(t) < 0.08 { return }
		lastPlayed[s] = Date()
		speaker.play(s, volume)
	}

	func stop() { speaker.stop() }

	private final class Speaker: @unchecked Sendable {
		private let queue = DispatchQueue(label: "owly.sounds", qos: .userInitiated)
		private var players: [Sound: AVAudioPlayer] = [:]     

		private func player(_ s: Sound) -> AVAudioPlayer? {
			if let p = players[s] { return p }
			let p = try? AVAudioPlayer(data: s.wav)
			players[s] = p
			return p
		}

		func prepare() {
			queue.async { [self] in
				for s in [Sound.flap, .ouch, .thud, .squeak, .coo, .hoot, .pop, .tada, .clang, .rattle, .creak, .snore] + (0..<6).map(Sound.note) { _ = player(s) }
			}
		}

		func play(_ s: Sound, _ volume: Float) {
			queue.async { [self] in
				guard let p = player(s) else { return }
				p.volume = volume
				p.currentTime = 0
				p.play()
			}
		}

		func stop() { queue.async { [self] in for p in players.values { p.stop() } } }
	}
}
