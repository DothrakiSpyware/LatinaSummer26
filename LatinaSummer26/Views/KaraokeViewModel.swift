import Foundation
import SwiftUI
import Combine

// MARK: - KaraokeViewModel
// The bridge between SpotifyService (track info + progress) and LyricView.
// Responsibilities:
//   • Observes SpotifyService.currentTrack
//   • Fetches lyrics from lrclib.net when track changes
//   • Triggers translation via TranslationService
//   • Derives the active line index from interpolated progress_ms
//   • Drives a 30Hz UI tick timer for smooth progress bar updates

@MainActor
final class KaraokeViewModel: ObservableObject {

    // MARK: - Published

    @Published var state: KaraokeState = .idle
    @Published var lineIndex: Int = 0
    @Published var currentProgressMs: Int = 0
    @Published var tappedWord: SpanishWord? = nil
    @Published var track: SpotifyTrack? = nil

    // MARK: - Mock mode (non-nil → bypass Spotify, use Timer)

    private var isMockMode: Bool = false

    // MARK: - Private

    private var lines: [LyricLine] = []
    private var cancellables = Set<AnyCancellable>()
    private var uiTimer: Timer?
    private var mockTimer: Timer?
    private var mockProgressMs: Int = 0

    // Last track ID we loaded lyrics for — avoids re-fetching on every progress poll
    private var loadedTrackId: String? = nil

    // MARK: - Init

    /// Pass a non-nil track to enable mock mode (used in previews / step-1 demo)
    init(track: SpotifyTrack? = nil) {
        if let track {
            isMockMode = true
            self.track = track
            startMockPlayback(track: track)
        } else {
            bindToSpotify()
        }
        startUITimer()
    }

    deinit {
        uiTimer?.invalidate()
        mockTimer?.invalidate()
    }

    // MARK: - Mock playback (step 1 – hardcoded Rosalía demo)

    private func startMockPlayback(track: SpotifyTrack) {
        mockProgressMs = 0
        loadLyrics(for: track)

        // Advance mock progress every 100ms
        mockTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.mockProgressMs += 100
                if self.mockProgressMs > track.durationMs { self.mockProgressMs = 0 }
                self.currentProgressMs = self.mockProgressMs
                self.updateLineIndex()
            }
        }
    }

    // MARK: - Spotify binding

    private func bindToSpotify() {
        SpotifyService.shared.$currentTrack
            .receive(on: RunLoop.main)
            .sink { [weak self] newTrack in
                guard let self else { return }
                Task { @MainActor in
                    self.track = newTrack
                    guard let newTrack else {
                        self.state = .idle
                        self.lines = []
                        self.loadedTrackId = nil
                        return
                    }
                    // Only reload lyrics when the track actually changes
                    if newTrack.id != self.loadedTrackId {
                        self.loadedTrackId = newTrack.id
                        await self.loadLyrics(for: newTrack)
                    }
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - UI tick (30Hz)

    private func startUITimer() {
        uiTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                if !self.isMockMode {
                    self.currentProgressMs = SpotifyService.shared.interpolatedProgressMs
                    self.updateLineIndex()
                }
            }
        }
    }

    // MARK: - Active line calculation

    private func updateLineIndex() {
        guard !lines.isEmpty else { return }
        let ms = currentProgressMs

        // Binary search for the last line whose startMs ≤ ms
        var lo = 0, hi = lines.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lines[mid].startMs <= ms { lo = mid } else { hi = mid - 1 }
        }
        lineIndex = lo
    }

    // MARK: - Lyrics loading pipeline

    @discardableResult
    func loadLyrics(for track: SpotifyTrack) async -> [LyricLine] {
        // 1. Check cache
        if let cached = LyricCache.shared.load(for: track.id) {
            lines = cached
            state = .ready(cached)
            return cached
        }

        // 2. Fetch raw LRC from lrclib.net
        state = .loadingLyrics
        let rawLRC: String
        do {
            rawLRC = try await fetchLRC(title: track.title, artist: track.artist)
        } catch {
            state = .error("Lyrics fetch failed: \(error.localizedDescription)")
            return []
        }

        guard !rawLRC.isEmpty else {
            state = .noLyrics
            return []
        }

        // 3. Parse LRC → [LyricLine] (Spanish text only)
        let parsed = LrcParser.parse(rawLRC)
        guard !parsed.isEmpty else {
            state = .noLyrics
            return []
        }

        // 4. Translate
        state = .translating
        let translated: [LyricLine]
        do {
            translated = try await TranslationService.shared.translate(lines: parsed)
        } catch {
            // Fall back to untranslated if DeepL fails
            translated = parsed
        }

        // 5. Cache & publish
        LyricCache.shared.save(translated, for: track.id)
        lines = translated
        state = .ready(translated)
        return translated
    }

    // MARK: - lrclib.net fetch

    private func fetchLRC(title: String, artist: String) async throws -> String {
        // lrclib.net GET /api/get — free, no auth, returns LRC text in `syncedLyrics` field
        // Docs: https://lrclib.net/docs
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "track_name",  value: title),
        ]
        guard let url = components.url else { throw URLError(.badURL) }

        var request = URLRequest(url: url)
        request.setValue("LatinaSummer26 iOS App (github.com/DothrakiSpyware/LatinaSummer26)",
                          forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }

        if http.statusCode == 404 { return "" }
        guard http.statusCode == 200 else { throw URLError(.badServerResponse) }

        let json = try JSONDecoder().decode(LrclibResponse.self, from: data)
        return json.syncedLyrics ?? ""
    }
}

// MARK: - lrclib response model

private struct LrclibResponse: Decodable {
    let syncedLyrics: String?
    // Other fields we don't need: id, name, trackName, artistName, albumName, duration, plainLyrics
}

// MARK: - Mock Demo Factory
// Call this to get a ready-to-use KaraokeViewModel with hardcoded Rosalía "Malamente" data.
// Used for step-1 demo and Xcode Previews.

extension KaraokeViewModel {

    static func mockRosalia() -> KaraokeViewModel {
        let track = SpotifyTrack(
            id: "mock_malamente",
            title: "Malamente",
            artist: "Rosalía",
            albumArt: nil,
            durationMs: 214_000,
            progressMs: 0,
            isPlaying: true
        )

        let vm = KaraokeViewModel(track: track)

        // Pre-load hardcoded lyrics so the mock works without network
        let hardcoded: [LyricLine] = [
            LyricLine(startMs: 1_000,  spanish: "Malamente", english: "Badly"),
            LyricLine(startMs: 5_200,  spanish: "Capitana", english: "Captain"),
            LyricLine(startMs: 9_800,  spanish: "Lo sabía yo", english: "I knew it"),
            LyricLine(startMs: 14_400, spanish: "Que la cosa no iba bien", english: "That things weren't going well"),
            LyricLine(startMs: 19_000, spanish: "Con el cielo negro", english: "With the black sky"),
            LyricLine(startMs: 23_600, spanish: "Lo supe de madrugada", english: "I knew it at dawn"),
            LyricLine(startMs: 28_200, spanish: "Cuando empezó a llover", english: "When it started to rain"),
            LyricLine(startMs: 32_800, spanish: "Y mi madre en un sueño me dijo", english: "And my mother in a dream told me"),
            LyricLine(startMs: 37_400, spanish: "Hija, ten cuidado", english: "Daughter, be careful"),
            LyricLine(startMs: 42_000, spanish: "Se estaba partiendo la tierra", english: "The earth was breaking apart"),
            LyricLine(startMs: 46_600, spanish: "Tronaba, relampagueaba sin parar", english: "It thundered and lightning without stop"),
            LyricLine(startMs: 51_200, spanish: "Caballos corriendo por la playa", english: "Horses running along the beach"),
            LyricLine(startMs: 55_800, spanish: "Desatados eran señales", english: "Unleashed, they were signs"),
            LyricLine(startMs: 60_400, spanish: "Todas malas", english: "All bad"),
            LyricLine(startMs: 65_000, spanish: "Anunciaban desgracias", english: "They foretold misfortunes"),
            LyricLine(startMs: 69_600, spanish: "Malamente", english: "Badly"),
            LyricLine(startMs: 73_200, spanish: "La mar brama", english: "The sea roars"),
            LyricLine(startMs: 77_800, spanish: "Rota está la tierra", english: "The land is broken"),
            LyricLine(startMs: 82_400, spanish: "Rota, rota, rota", english: "Broken, broken, broken"),
        ]

        // Inject directly (bypass loading pipeline for mock mode)
        vm.lines = hardcoded
        vm.state = .ready(hardcoded)

        return vm
    }
}
