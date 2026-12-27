import Foundation

enum AudioLevel {
    private static let silence: Float = -50
    private static let loud: Float = -12

    /// RMS in dB, mapped to 0...1 between `silence` and `loud`.
    static func level(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)
        guard power > 0 else { return 0 }
        let decibels = 10 * log10(power)
        return min(1, max(0, (decibels - silence) / (loud - silence)))
    }
}
