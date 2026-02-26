import Foundation

// MARK: - Core lyric line model
struct LyricLine: Identifiable, Codable, Equatable {
    let id: UUID
    let startMs: Int        // timestamp in milliseconds
    let spanish: String     // original Spanish text
    let english: String     // DeepL-translated English text

    init(id: UUID = UUID(), startMs: Int, spanish: String, english: String = "") {
        self.id = id
        self.startMs = startMs
        self.spanish = spanish
        self.english = english
    }

    static func == (lhs: LyricLine, rhs: LyricLine) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Spotify track info passed between services
struct SpotifyTrack: Equatable {
    let id: String
    let title: String
    let artist: String
    let albumArt: URL?
    let durationMs: Int
    var progressMs: Int
    var isPlaying: Bool
}

// MARK: - Karaoke state used by the view
enum KaraokeState {
    case idle               // nothing loaded yet
    case loadingLyrics      // fetching from lrclib
    case translating        // running DeepL
    case ready([LyricLine]) // fully ready
    case noLyrics           // lrclib had nothing
    case error(String)
}

// MARK: - Single Spanish word for tap-to-define popover
struct SpanishWord: Identifiable {
    let id = UUID()
    let text: String        // the tapped word (punctuation stripped)
    let english: String     // brief translation from the line's full translation
}
