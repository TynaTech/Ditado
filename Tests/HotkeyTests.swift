import Testing

struct TapDetectorTests {
    private var detector = TapDetector()

    private mutating func tap(_ key: TapDetector.Key = .rightCommand, at time: Double, holding: Double = 0.08) -> Int? {
        _ = detector.handle(.pressed(key), at: time)
        return detector.handle(.released(key), at: time + holding)
    }

    @Test mutating func countsTwoQuickTaps() {
        #expect(tap(at: 0) == 1)
        #expect(tap(at: 0.25) == 2)
    }

    @Test mutating func slowTapsStartAgain() {
        #expect(tap(at: 0) == 1)
        #expect(tap(at: 0.5) == 1)
    }

    @Test mutating func holdingIsNotATap() {
        #expect(tap(at: 0, holding: 0.5) == nil)
        #expect(tap(at: 0.6) == 1)
    }

    @Test mutating func shortcutIsNotATap() {
        _ = detector.handle(.pressed(.rightCommand), at: 0)
        _ = detector.handle(.otherInput, at: 0.05)
        #expect(detector.handle(.released(.rightCommand), at: 0.1) == nil)
    }

    @Test mutating func typingBetweenTapsStartsAgain() {
        #expect(tap(at: 0) == 1)
        _ = detector.handle(.otherInput, at: 0.12)
        #expect(tap(at: 0.25) == 1)
    }

    @Test mutating func differentKeysDontAddUp() {
        #expect(tap(.rightCommand, at: 0) == 1)
        #expect(tap(.function, at: 0.2) == 1)
    }

    @Test mutating func resetForgetsTheFirstTap() {
        #expect(tap(at: 0) == 1)
        detector.reset()
        #expect(tap(at: 0.2) == 1)
    }
}
