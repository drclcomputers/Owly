// Copyright (c) 2026 @drclcomputers. All rights reserved.
//
// This work is licensed under the terms of the MIT license.
// For a copy, see <https://opensource.org/licenses/MIT>.

import AppKit
import QuartzCore

@MainActor final class FrameClock: NSObject {
	var onFrame: (TimeInterval) -> Void = { _ in }
	private(set) var rate = 60
	private var link: CADisplayLink?
	private var display: CGDirectDisplayID = 0
	private var backup: Timer?
	private var running = false
	private var lastFrame: TimeInterval = 0, lastCall: TimeInterval = 0
	private var interval = 1.0 / 60, rescuing = false
	private var activity: NSObjectProtocol?

	func start(on screen: NSScreen?) {
		stop()
		running = true
		attach(to: screen ?? NSScreen.main)
		stayAwake(rate >= 30)
		checkSoon(0.05)
		#if DEBUG
		watchIdleTime()
		#endif
	}

	func stop() {
		running = false
		link?.invalidate(); link = nil
		backup?.invalidate(); backup = nil
		display = 0; lastFrame = 0; lastCall = 0; rescuing = false
		stayAwake(false)
	}

	func follow(_ screen: NSScreen?) {
		guard link != nil, let screen, Self.id(of: screen) != display else { return }
		attach(to: screen)
	}

	func setRate(_ new: Int) {
		guard new != rate else { return }
		rate = new
		link?.preferredFrameRateRange = range
		stayAwake(new >= 30)
	}

	private var range: CAFrameRateRange {
		CAFrameRateRange(minimum: Float(rate) * 0.8, maximum: Float(rate), preferred: Float(rate))
	}

	private static func id(of s: NSScreen) -> CGDirectDisplayID {
		(s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
	}

	private func attach(to screen: NSScreen?) {
		link?.invalidate()
		guard let screen else { link = nil; return }
		display = Self.id(of: screen)
		let l = screen.displayLink(target: self, selector: #selector(refresh))
		l.preferredFrameRateRange = range
		l.add(to: .main, forMode: .common)
		link = l
	}

	@objc private func refresh(_ l: CADisplayLink) {
		// The real pace: in Low Power Mode the screen can be slower than asked.
		interval = max(1 / Double(rate), min(0.05, l.targetTimestamp - l.timestamp))
		rescuing = false
		frame(max(l.targetTimestamp, CACurrentMediaTime()))
	}

	private func frame(_ t: TimeInterval) {
		lastFrame = max(t, lastFrame)
		lastCall = CACurrentMediaTime()
		// Without the pool, memory can build up until the next click or key press.
		autoreleasepool { onFrame(lastFrame) }
	}

	private func checkSoon(_ delay: TimeInterval) {
		let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
			MainActor.assumeIsolated { self?.check() }
		}
		RunLoop.main.add(t, forMode: .common)
		backup = t
	}

	private func check() {
		guard CGDisplayIsAsleep(display) == 0 else { checkSoon(0.25); return }
		let now = CACurrentMediaTime()
		let patience = rescuing ? interval * 0.9 : interval * 2.5
		guard now - lastCall >= patience else { checkSoon(max(0.001, lastCall + patience - now)); return }
		rescuing = true
		#if DEBUG
		rescues += 1
		#endif
		frame(now)
		if running { checkSoon(interval) }
	}

	private func stayAwake(_ on: Bool) {
		if on, activity == nil {
			activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Owly is moving")
		} else if !on, let a = activity {
			ProcessInfo.processInfo.endActivity(a)
			activity = nil
		}
	}

	#if DEBUG
	private var observer: CFRunLoopObserver?
	private var sleptAt: TimeInterval = 0, slept: TimeInterval = 0
	private var rescues = 0

	func takeReport() -> (idle: TimeInterval, rescues: Int) {
		defer { slept = 0; rescues = 0 }
		return (slept, rescues)
	}

	private func watchIdleTime() {
		guard observer == nil else { return }
		let watching = CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue
		observer = CFRunLoopObserverCreateWithHandler(nil, watching, true, 0) { [weak self] _, activity in
			MainActor.assumeIsolated {
				guard let self else { return }
				if activity == .beforeWaiting { self.sleptAt = CACurrentMediaTime() }
				else if self.sleptAt > 0 { self.slept += CACurrentMediaTime() - self.sleptAt; self.sleptAt = 0 }
			}
		}
		CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
	}
	#endif
}
