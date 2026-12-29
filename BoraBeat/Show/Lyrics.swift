import Combine
import Foundation

struct LyricLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

/// Baca format LRC: "[01:23.45]teks".
enum LRC {
    private static let stamp = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]"#)
    private static let wordStamp = #"<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>"#
    private static let offsetTag = #"(?i)^\[offset:\s*([+-]?\d+)\s*\]"#

    static func parse(_ text: String) -> [LyricLine] {
        var offset = 0.0
        var found: [(time: Double, text: String)] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.range(of: offsetTag, options: .regularExpression) != nil {
                // Milisaat; positif bermaksud lirik muncul lebih awal.
                let digits = line.filter { $0.isNumber || $0 == "-" }
                offset = (Double(digits) ?? 0) / 1000
                continue
            }
            let whole = line as NSString
            let marks = stamp.matches(in: line, range: NSRange(location: 0, length: whole.length))
            guard let last = marks.last else { continue }
            let words = whole.substring(from: last.range.location + last.range.length)
                .replacingOccurrences(of: wordStamp, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            for mark in marks {
                let minutes = Double(whole.substring(with: mark.range(at: 1))) ?? 0
                let seconds = Double(whole.substring(with: mark.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
                found.append((minutes * 60 + seconds, words))
            }
        }
        // Baris kosong = bahagian tanpa vokal; simpan satu sahaja kalau berturut-turut.
        var lines: [LyricLine] = []
        for item in found.sorted(by: { $0.time < $1.time }) {
            if item.text.isEmpty && lines.last?.text == "♪" { continue }
            lines.append(LyricLine(id: lines.count, time: max(0, item.time - offset),
                                   text: item.text.isEmpty ? "♪" : item.text))
        }
        return lines
    }
}

/// Lagu yang liriknya dicari.
struct LyricsQuery: Equatable {
    var key: String
    var titles: [String]
    var artist: String
    var duration: Double
}

/// Satu versi lirik dari LRCLIB.
struct LyricsHit: Decodable, Identifiable {
    var id: Int
    var trackName: String?
    var artistName: String?
    var duration: Double?
    var syncedLyrics: String?

    var isHangul: Bool {
        (syncedLyrics ?? "").unicodeScalars.contains { (0xAC00...0xD7A3).contains($0.value) }
    }

    var label: String {
        let length = duration.map { String(format: " · %d:%02d", Int($0) / 60, Int($0) % 60) } ?? ""
        return (isHangul ? "Hangul" : "Rumi / English") + length + " · #\(id)"
    }
}

/// Cari lirik bermasa di lrclib.net bila pengguna buka skrin Lirik, dan simpan dalam iPhone.
/// Tiada lirik dibundle dalam app.
@MainActor
final class LyricsStore: ObservableObject {
    enum State: Equatable {
        case empty
        case loading
        case ready([LyricLine])
        case failed(String)
    }

    @Published private(set) var state: State = .empty
    @Published private(set) var versions: [LyricsHit] = []

    private var query: LyricsQuery?
    private var task: Task<Void, Never>?
    private let store = UserDefaults.standard

    var lines: [LyricLine] {
        if case .ready(let lines) = state { return lines }
        return []
    }

    func load(_ query: LyricsQuery?) {
        guard query?.key != self.query?.key else { return }
        self.query = query
        task?.cancel()
        versions = []
        guard let query = query else {
            state = .empty
            return
        }
        if let text = try? String(contentsOf: file(for: query), encoding: .utf8) {
            let lines = LRC.parse(text)
            if !lines.isEmpty {
                state = .ready(lines)
                return
            }
        }
        search()
    }

    /// Cari dalam talian. Lirik yang tengah dipapar kekal kalau carian gagal.
    func search(keepingCurrent: Bool = false) {
        guard let query = query else { return }
        task?.cancel()
        if !keepingCurrent { state = .loading }
        task = Task { [weak self] in
            do {
                let hits = try await LyricsStore.fetch(query)
                guard !Task.isCancelled, let self = self else { return }
                self.versions = hits
                if keepingCurrent { return }
                let wantsLatin = self.store.bool(forKey: "lyricsLatin")
                // Tulisan pilihan hanya antara versi yang tempoh dan masanya sepadan dengan versi terbaik.
                let end = hits.first.map(LyricsStore.lastLine) ?? 0
                let close = hits.filter { hit in
                    abs((hit.duration ?? 0) - query.duration) <= 4 && abs(LyricsStore.lastLine(hit) - end) <= 15
                }
                if let best = close.first(where: { $0.isHangul != wantsLatin }) ?? hits.first {
                    self.use(best)
                } else {
                    self.state = .failed("Tak jumpa lirik bermasa untuk lagu ni. Boleh import fail .lrc sendiri.")
                }
            } catch {
                guard !Task.isCancelled, let self = self, !keepingCurrent else { return }
                self.state = .failed("Tak dapat cari lirik. Semak internet dan cuba lagi.")
            }
        }
    }

    /// Pilihan pengguna: ingat Hangul atau rumi untuk lagu lain.
    func choose(_ hit: LyricsHit) {
        store.set(!hit.isHangul, forKey: "lyricsLatin")
        use(hit)
    }

    func importFile(_ url: URL) {
        guard query != nil else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8), save(text) else {
            if lines.isEmpty { state = .failed("Fail tu tiada masa lirik. Guna fail .lrc.") }
            return
        }
    }

    // MARK: Dalaman

    private func use(_ hit: LyricsHit) {
        if !save(hit.syncedLyrics ?? "") { state = .failed("Lirik tu tak dapat dibaca.") }
    }

    private func save(_ text: String) -> Bool {
        let lines = LRC.parse(text)
        guard let query = query, !lines.isEmpty else { return false }
        task?.cancel()
        try? text.write(to: file(for: query), atomically: true, encoding: .utf8)
        state = .ready(lines)
        return true
    }

    private func file(for query: LyricsQuery) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("lyrics", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let name = query.key.replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent(name + ".lrc")
    }

    nonisolated private static func lastLine(_ hit: LyricsHit) -> Double {
        LRC.parse(hit.syncedLyrics ?? "").last?.time ?? 0
    }

    nonisolated private static func fetch(_ query: LyricsQuery) async throws -> [LyricsHit] {
        for title in query.titles {
            var url = URLComponents(string: "https://lrclib.net/api/search")!
            url.queryItems = [URLQueryItem(name: "track_name", value: title),
                              URLQueryItem(name: "artist_name", value: query.artist)]
            var request = URLRequest(url: url.url!)
            request.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let hits = rank(try JSONDecoder().decode([LyricsHit].self, from: data), query: query, title: title)
            if !hits.isEmpty { return hits }
        }
        return []
    }

    /// Tajuk yang sama dahulu, lepas tu tempoh paling dekat supaya masa lirik betul.
    nonisolated private static func rank(_ hits: [LyricsHit], query: LyricsQuery, title: String) -> [LyricsHit] {
        func distance(_ h: LyricsHit, _ lastLine: Double) -> Double {
            let gap = h.duration.map { abs($0 - query.duration) } ?? 60
            let sameTitle = BeatShow.words(h.trackName ?? "") == BeatShow.words(title)
            // Baris selepas lagu habis = masa lirik versi tu salah.
            let overruns = query.duration > 0 && lastLine > query.duration + 5
            return gap + (sameTitle ? 0 : 30) + (overruns ? 60 : 0)
        }
        var seen: Set<String> = []
        let timed = hits
            .compactMap { hit -> (hit: LyricsHit, last: Double, score: Double)? in
                guard let last = LRC.parse(hit.syncedLyrics ?? "").last else { return nil }
                return (hit, last.time, distance(hit, last.time))
            }
        // Versi yang habis jauh lebih awal dari versi lain = masa liriknya terlalu laju.
        let end = timed.filter { $0.score < 30 }.map { $0.last }.max() ?? 0
        return timed
            .map { (hit: $0.hit, score: $0.score + ($0.last < end - 25 ? 60 : 0)) }
            .sorted { $0.score < $1.score }
            .map { $0.hit }
            .filter { seen.insert($0.syncedLyrics ?? "").inserted }
    }
}
