import Foundation
import os

/// Recognises quick taps of a modifier key pressed alone, and counts consecutive ones.
/// A key held for long, or used in a shortcut such as right ⌘ + C, is not a tap.
struct TapDetector {
    enum Key: Equatable { case rightCommand, function }

    enum Event {
        case pressed(Key)
        case released(Key)
        /// Any other key or a mouse click.
        case otherInput
    }

    static let longestTap: TimeInterval = 0.3
    /// From one press to the next.
    static let longestInterval: TimeInterval = 0.4
    private static let log = Logger(subsystem: "tech.tyna.ditado", category: "hotkey")

    private var held: (key: Key, since: TimeInterval)?
    private var last: (key: Key, pressedAt: TimeInterval, count: Int)?

    /// Returns how many taps in a row this event completes, or nil when it completes none.
    mutating func handle(_ event: Event, at time: TimeInterval) -> Int? {
        switch event {
        case .otherInput:
            reset()
            return nil
        case .pressed(let key):
            held = (key, time)
            return nil
        case .released(let key):
            guard let press = held, press.key == key else {
                reset()
                return nil
            }
            let duration = time - press.since
            Self.log.notice("key pressed alone for \(duration, format: .fixed(precision: 3)) s")
            guard duration <= Self.longestTap else {
                reset()
                return nil
            }
            held = nil
            var count = 1
            if let last, last.key == key, press.since - last.pressedAt <= Self.longestInterval {
                count = last.count + 1
            }
            last = (key, press.since, count)
            return count
        }
    }

    mutating func reset() {
        held = nil
        last = nil
    }
}
