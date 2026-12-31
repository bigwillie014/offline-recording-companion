import AVFoundation
import SwiftUI

@MainActor
final class Library: ObservableObject {
    @Published private(set) var saved: SavedClip?
    @Published private(set) var available: Clip?
    @Published private(set) var sourceStatus = "Checking source"
    @Published private(set) var isSaving = false
    @Published private(set) var playback = "Ready to play"
    @Published var problem: String?

    private let archive = Archive()
    private var player: AVPlayer?
    private var playbackObservers: [NSObjectProtocol] = []
    private var timeControl: NSKeyValueObservation?
    private let session: URLSession
    private let origin: URL

    init() {
        let specifiedPort = UserDefaults.standard.integer(forKey: "sample-port")
        let port = (1...65535).contains(specifiedPort) ? specifiedPort : 8729
        origin = URL(string: "http://localhost:" + String(port))!
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 4
        session = URLSession(configuration: config)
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

    var playingOrPreparing: Bool { player != nil }

    func play() {
        guard player == nil else { return }
        let item = AVPlayerItem(url: archive.audioURL)
        let audio = AVPlayer(playerItem: item)
        player = audio
        problem = nil
        playback = "Preparing playback"
        let center = NotificationCenter.default
        playbackObservers = [
            center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.finish(success: true) }
            },
            center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.finish(success: false) }
            }
        ]
        timeControl = audio.observe(\.timeControlStatus, options: [.new]) { [weak self] player, _ in
            if player.timeControlStatus == .playing {
                Task { @MainActor in
                    if self?.player === player { self?.playback = "Playing from archive" }
                }
            }
        }
        audio.playImmediately(atRate: 1)
    }

    private func finish(success: Bool) {
        for token in playbackObservers { NotificationCenter.default.removeObserver(token) }
        playbackObservers.removeAll()
        timeControl = nil
        player = nil
        playback = success ? "Playback complete" : "Playback failed"
        if !success { problem = "The archived recording could not be played." }
    }
}
