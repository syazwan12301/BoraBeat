import AVFoundation
import Combine
import Foundation
import MediaPlayer

struct Song: Identifiable, Equatable {
    let url: URL
    var title: String
    var artist: String
    var id: String { url.lastPathComponent }
}

/// Main fail audio milik pengguna (mp3, m4a, wav, flac). Tiada lagu dibundle dalam app.
final class MusicPlayer: NSObject, ObservableObject {
    @Published private(set) var songs: [Song] = []
    @Published private(set) var current: Song?
    @Published private(set) var isPlaying = false
    @Published private(set) var timeline: SongTimeline?
    @Published private(set) var isAnalysing = false
    @Published var message: String?

    private var player: AVAudioPlayer?
    private let analysis = DispatchQueue(label: "borabeat.analysis", qos: .userInitiated)

    var duration: Double { player?.duration ?? 0 }
    var time: Double { player?.currentTime ?? 0 }

    /// Masa yang telinga dengar, bukan masa yang app dah hantar ke speaker.
    var audibleTime: Double { time - AVAudioSession.sharedInstance().outputLatency }

    override init() {
        super.init()
        try? FileManager.default.createDirectory(at: MusicPlayer.folder, withIntermediateDirectories: true)
        reload()
        setUpRemote()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(interrupted(_:)),
                           name: AVAudioSession.interruptionNotification, object: nil)
        center.addObserver(self, selector: #selector(routeChanged(_:)),
                           name: AVAudioSession.routeChangeNotification, object: nil)
    }

    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    // MARK: Senarai lagu

    func reload() {
        let kinds: Set<String> = ["mp3", "m4a", "aac", "wav", "aif", "aiff", "flac", "caf"]
        let files = (try? FileManager.default.contentsOfDirectory(at: MusicPlayer.folder, includingPropertiesForKeys: nil)) ?? []
        let old = Dictionary(uniqueKeysWithValues: songs.map { ($0.id, $0) })
        songs = files
            .filter { kinds.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { old[$0.lastPathComponent] ?? Song(url: $0, title: $0.deletingPathExtension().lastPathComponent, artist: "") }
        for song in songs where old[song.id] == nil { loadTags(song) }
    }

    func add(_ urls: [URL]) {
        var failed = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let target = MusicPlayer.folder.appendingPathComponent(url.lastPathComponent)
            if target.standardizedFileURL == url.standardizedFileURL { continue }
            do {
                if !FileManager.default.fileExists(atPath: target.path) {
                    try FileManager.default.copyItem(at: url, to: target)
                }
                analysis.async { _ = try? SongAnalyzer.timeline(for: target) }
            } catch {
                failed += 1
            }
        }
        if failed > 0 { message = "\(failed) fail tak dapat dimasukkan." }
        reload()
    }

    func remove(_ song: Song) {
        if song.id == current?.id { stop() }
        try? FileManager.default.removeItem(at: song.url)
        reload()
    }

    private func loadTags(_ song: Song) {
        Task { [weak self] in
            let asset = AVURLAsset(url: song.url)
            guard let items = try? await asset.load(.commonMetadata) else { return }
            var title: String?
            var artist: String?
            if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierTitle).first {
                title = try? await item.load(.stringValue)
            }
            if let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtist).first {
                artist = try? await item.load(.stringValue)
            }
            let newTitle = title ?? song.title
            let newArtist = artist ?? ""
            DispatchQueue.main.async { [weak self] in
                guard let self = self, let i = self.songs.firstIndex(where: { $0.id == song.id }) else { return }
                self.songs[i].title = newTitle
                self.songs[i].artist = newArtist
                if self.current?.id == song.id {
                    self.current = self.songs[i]
                    self.updateNowPlaying()
                }
            }
        }
    }

    // MARK: Main lagu

    func play(_ song: Song) {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
            let p = try AVAudioPlayer(contentsOf: song.url)
            p.delegate = self
            player?.stop()
            player = p
            current = song
            timeline = nil
            isPlaying = p.play()
            updateNowPlaying()
            analyse(song)
        } catch {
            message = "Tak boleh main fail ni. Lagu dari Apple Music atau Spotify memang dikunci, guna mod Mic."
        }
    }

    private func analyse(_ song: Song) {
        isAnalysing = true
        analysis.async { [weak self] in
            let result = try? SongAnalyzer.timeline(for: song.url)
            DispatchQueue.main.async { [weak self] in
                guard let self = self, self.current?.id == song.id else { return }
                self.timeline = result
                self.isAnalysing = false
            }
        }
    }

    func toggle() {
        guard let player = player else {
            if let first = songs.first { play(first) }
            return
        }
        if player.isPlaying {
            player.pause()
            isPlaying = false
        } else {
            let session = AVAudioSession.sharedInstance()
            try? session.setCategory(.playback, mode: .default, options: [])
            try? session.setActive(true)
            isPlaying = player.play()
        }
        updateNowPlaying()
    }

    func pause() {
        if isPlaying { toggle() }
    }

    func stop() {
        player?.stop()
        player = nil
        current = nil
        timeline = nil
        isPlaying = false
        isAnalysing = false
        updateNowPlaying()
    }

    func seek(to seconds: Double) {
        player?.currentTime = min(max(0, seconds), max(0, duration - 0.1))
        updateNowPlaying()
    }

    func skip(_ step: Int) {
        guard !songs.isEmpty else { return }
        if step < 0 && time > 3 {
            seek(to: 0)
            return
        }
        let i = songs.firstIndex(where: { $0.id == current?.id }) ?? 0
        play(songs[(i + step + songs.count) % songs.count])
    }

    // MARK: Lock screen dan gangguan

    private func setUpRemote() {
        let remote = MPRemoteCommandCenter.shared()
        remote.playCommand.addTarget { [weak self] _ in
            guard let self = self else { return .commandFailed }
            if !self.isPlaying { self.toggle() }
            return .success
        }
        remote.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }
        remote.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.toggle()
            return .success
        }
        remote.nextTrackCommand.addTarget { [weak self] _ in
            self?.skip(1)
            return .success
        }
        remote.previousTrackCommand.addTarget { [weak self] _ in
            self?.skip(-1)
            return .success
        }
        remote.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: e.positionTime)
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let song = current else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: song.title,
            MPMediaItemPropertyArtist: song.artist,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
    }

    @objc private func interrupted(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        let options = AVAudioSession.InterruptionOptions(
            rawValue: note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
        DispatchQueue.main.async {
            guard self.player != nil else { return }
            if type == .began {
                self.isPlaying = false
                self.updateNowPlaying()
            } else if options.contains(.shouldResume), !self.isPlaying {
                self.toggle()
            }
        }
    }

    @objc private func routeChanged(_ note: Notification) {
        guard let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
        // Earphone dicabut: jangan tiba-tiba keluar ikut speaker.
        DispatchQueue.main.async { self.pause() }
    }
}

extension MusicPlayer: AVAudioPlayerDelegate {
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { self.skip(1) }
    }
}
