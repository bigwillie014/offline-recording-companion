import AVFoundation
import SwiftUI

@MainActor
final class Library: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var saved: SavedClip?
    @Published private(set) var available: Clip?
    @Published private(set) var sourceStatus = "Checking source"
    @Published private(set) var isSaving = false
    @Published private(set) var playback = "Ready to play"
    @Published var problem: String?

    private let archive = Archive()
    private var player: AVAudioPlayer?
    private let session: URLSession
    private let origin: URL

    override init() {
        let specifiedPort = UserDefaults.standard.integer(forKey: "sample-port")
        let port = (1...65535).contains(specifiedPort) ? specifiedPort : 8729
        origin = URL(string: "http://localhost:" + String(port))!
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 4
        session = URLSession(configuration: config)
        super.init()
        do { saved = try archive.load() } catch { problem = error.localizedDescription }
    }

    private func fetch(_ path: String) async throws -> Data {
        let (bytes, response) = try await session.data(from: origin.appendingPathComponent(path))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw RecordingError.source
        }
        return bytes
    }

    func refresh() async {
        sourceStatus = "Checking source"
        do {
            let clip = try await JSONDecoder().decode(Clip.self, from: fetch("clip"))
            guard clip.id == Archive.clipID else { throw RecordingError.unexpectedClip }
            available = clip
            sourceStatus = "Source online"
        } catch {
            available = nil
            sourceStatus = "Source offline"
        }
    }

    func save() async {
        guard let clip = available, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let audio = try await fetch("audio/" + clip.id)
            saved = try archive.save(clip: clip, audio: audio)
            problem = nil
        } catch { problem = error.localizedDescription }
    }

    func play() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback)
            try session.setActive(true)
            let audio = try AVAudioPlayer(contentsOf: archive.audioURL)
            audio.delegate = self
            player = audio
            guard audio.prepareToPlay(), audio.play() else { throw RecordingError.invalidWave }
            playback = "Playing from archive"
            problem = nil
        } catch { finish(success: false); problem = error.localizedDescription }
    }

    private func finish(success: Bool) {
        playback = success ? "Playback complete" : "Playback failed"
        player = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.finish(success: flag) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in self.finish(success: false) }
    }
}
