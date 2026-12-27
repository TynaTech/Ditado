import Foundation

/// A mono Float32 WAV that grows while recording. Every append goes straight to the file,
/// and the reader takes what is there, so the sizes in the header only matter to other players.
final class RecoveryFile {
    private static let headerSize = 44
    private let handle: FileHandle
    private var dataSize: UInt32 = 0

    init(url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.header(dataSize: .max - UInt32(Self.headerSize)).write(to: url)
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    func append(_ samples: [Float]) {
        let data = samples.withUnsafeBytes { Data($0) }
        // A full disk must not stop the recording: the samples are also in memory.
        guard (try? handle.write(contentsOf: data)) != nil else { return }
        dataSize += UInt32(data.count)
    }

    func close() {
        try? handle.seek(toOffset: 0)
        try? handle.write(contentsOf: Self.header(dataSize: dataSize))
        try? handle.close()
    }

    static func read(_ url: URL) throws -> [Float] {
        let data = try Data(contentsOf: url)
        guard data.count > headerSize else { return [] }
        // Everything but the two sizes must be what `header` writes.
        let expected = header(dataSize: 0)
        guard data[0..<4] == expected[0..<4], data[8..<40] == expected[8..<40] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let count = (data.count - headerSize) / MemoryLayout<Float>.size
        return data.withUnsafeBytes { bytes in
            (0..<count).map {
                bytes.loadUnaligned(fromByteOffset: headerSize + $0 * MemoryLayout<Float>.size, as: Float.self)
            }
        }
    }

    private static func header(dataSize: UInt32) -> Data {
        var header = Data()
        func text(_ value: String) { header.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { header.append(contentsOf: $0) }
        }
        let rate = UInt32(AudioFormat.sampleRate)
        text("RIFF")
        number(dataSize + UInt32(headerSize - 8))
        text("WAVE")
        text("fmt ")
        number(UInt32(16))
        number(UInt16(3)) // IEEE float
        number(UInt16(1)) // mono
        number(rate)
        number(rate * 4) // bytes per second
        number(UInt16(4)) // bytes per frame
        number(UInt16(32)) // bits per sample
        text("data")
        number(dataSize)
        return header
    }
}
