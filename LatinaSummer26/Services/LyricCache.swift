import Foundation

// MARK: - LyricCache
// Persists fully-translated [LyricLine] arrays in UserDefaults, keyed by Spotify trackId.
// Encoding: JSON via Codable. Works offline after first successful fetch + translate.

final class LyricCache {

    static let shared = LyricCache()
    private init() {}

    private let defaults = UserDefaults.standard
    private let keyPrefix = "lyrics_v1_"      // bump suffix to invalidate all old cache

    // MARK: - Public API

    func save(_ lines: [LyricLine], for trackId: String) {
        guard let data = try? JSONEncoder().encode(lines) else { return }
        defaults.set(data, forKey: cacheKey(trackId))
    }

    func load(for trackId: String) -> [LyricLine]? {
        guard let data = defaults.data(forKey: cacheKey(trackId)),
              let lines = try? JSONDecoder().decode([LyricLine].self, from: data)
        else { return nil }
        return lines
    }

    func remove(for trackId: String) {
        defaults.removeObject(forKey: cacheKey(trackId))
    }

    /// Clears every cached lyric set (useful from Settings → Clear Cache).
    func clearAll() {
        let keys = defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(keyPrefix) }
        keys.forEach { defaults.removeObject(forKey: $0) }
    }

    // MARK: - Private

    private func cacheKey(_ trackId: String) -> String {
        keyPrefix + trackId
    }
}
