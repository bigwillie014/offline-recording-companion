import Foundation

struct Clip: Codable, Equatable {
    let id: String
    let title: String
    let transcript: String
    let answer: String
}

enum RecordingError: LocalizedError {
    case invalidWave, unexpectedClip, source
    var errorDescription: String? {
        switch self {
        case .invalidWave: return "The recording is incomplete or has an unsupported WAV format."
        case .unexpectedClip: return "The source returned an unexpected recording."
        case .source: return "The recording source is unavailable."
        }
    }
}

struct SavedClip: Codable {
    let clip: Clip
    let seconds: Double
    let peaks: [Double]
}

struct Archive {
    static let clipID = "greenhouse-rounds"
    let root: URL
    private var entry: URL { root.appendingPathComponent(Self.clipID, isDirectory: true) }
    var audioURL: URL { entry.appendingPathComponent("recording.wav") }

    init() {
        root = URL.applicationSupportDirectory.appendingPathComponent("FieldRecordings", isDirectory: true)
    }

    func load() throws -> SavedClip? {
        guard FileManager.default.fileExists(atPath: entry.path) else { return nil }
        let data = try Data(contentsOf: entry.appendingPathComponent("clip.json"))
        let item = try JSONDecoder().decode(SavedClip.self, from: data)
        guard item.clip.id == Self.clipID, FileManager.default.fileExists(atPath: audioURL.path) else {
            throw RecordingError.unexpectedClip
        }
        return item
    }

    func save(clip: Clip, audio: Data) throws -> SavedClip {
        guard clip.id == Self.clipID else { throw RecordingError.unexpectedClip }
        if let existing = try load() { return existing }
        let (seconds, peaks) = try Self.analyze(audio)
        let item = SavedClip(clip: clip, seconds: seconds, peaks: peaks)
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        var directory = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)

        // Only the final directory is visible to readers. An interrupted write cannot publish half a clip.
        for old in try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            where old.lastPathComponent.hasPrefix(".import-") {
            try files.removeItem(at: old)
        }
        let stage = root.appendingPathComponent(".import-" + UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        defer { if files.fileExists(atPath: stage.path) { try? files.removeItem(at: stage) } }
        try audio.write(to: stage.appendingPathComponent("recording.wav"), options: .completeFileProtection)
        try JSONEncoder().encode(item).write(to: stage.appendingPathComponent("clip.json"), options: .completeFileProtection)
        try files.moveItem(at: stage, to: entry)
        return item
    }

    // Verify the RIFF envelope and calculate waveform peaks from mono, 16-bit, 16 kHz PCM.
    private static func analyze(_ data: Data) throws -> (Double, [Double]) {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            func tag(_ n: Int) -> String { String(decoding: bytes[n..<n+4], as: UTF8.self) }
            func u16(_ n: Int) -> UInt16 {
                UInt16(littleEndian: bytes.loadUnaligned(fromByteOffset: n, as: UInt16.self))
            }
            func u32(_ n: Int) -> Int {
                Int(UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: n, as: UInt32.self)))
            }
            guard bytes.count >= 44, tag(0) == "RIFF", tag(8) == "WAVE", u32(4) == bytes.count - 8
            else { throw RecordingError.invalidWave }
            var offset = 12
            var pcm: Range<Int>?
            var validFormat = false
            while offset + 8 <= bytes.count {
                let size = u32(offset + 4), start = offset + 8, end = start + size
                guard end <= bytes.count else { throw RecordingError.invalidWave }
                switch tag(offset) {
                case "fmt ":
                    validFormat = size >= 16 && u16(start) == 1 && u16(start+2) == 1
                        && u32(start+4) == 16_000 && u16(start+12) == 2 && u16(start+14) == 16
                case "data": pcm = start..<end
                default: break
                }
                offset = end + size % 2
            }
            guard offset == bytes.count, validFormat, let pcm, !pcm.isEmpty, pcm.count.isMultiple(of: 2)
            else { throw RecordingError.invalidWave }
            let frames = pcm.count / 2
            var peaks = [Double](repeating: 0, count: min(54, frames))
            for index in 0..<frames {
                let sample = Double(Int16(bitPattern: u16(pcm.lowerBound + index * 2)))
                let bin = index * peaks.count / frames
                peaks[bin] = max(peaks[bin], abs(sample) / 32768)
            }
            return (Double(frames) / 16_000, peaks)
        }
    }
}
