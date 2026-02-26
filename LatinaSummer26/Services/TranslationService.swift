import Foundation

// MARK: - TranslationService
// Translates an array of Spanish LyricLines → bilingual LyricLines using DeepL Free API.
// Lines are sent in a single batch request to stay within rate limits.
// Results are NOT cached here — LyricCache handles persistence keyed by trackId.

final class TranslationService {

    static let shared = TranslationService()
    private init() {}

    // TODO: Replace with your DeepL Free API key from https://www.deepl.com/pro-api
    // Free tier allows 500,000 characters/month. Sign up → API Keys section.
    private let apiKey = "YOUR_DEEPL_API_KEY_HERE"

    // DeepL Free endpoint (note the "-free" suffix — paid uses api.deepl.com)
    private let endpoint = URL(string: "https://api-free.deepl.com/v2/translate")!

    // MARK: - Public API

    /// Translates `lines` (Spanish) and returns new LyricLine array with `english` filled in.
    /// Throws on network error or non-200 HTTP response.
    func translate(lines: [LyricLine]) async throws -> [LyricLine] {
        guard !lines.isEmpty else { return [] }

        // Bail out early with a mock result when the placeholder key is still set,
        // so the app is usable during development without a real DeepL key.
        if apiKey == "YOUR_DEEPL_API_KEY_HERE" {
            return mockTranslate(lines: lines)
        }

        let texts = lines.map { $0.spanish }
        let translations = try await fetchTranslations(texts: texts)

        return zip(lines, translations).map { line, en in
            LyricLine(id: line.id, startMs: line.startMs, spanish: line.spanish, english: en)
        }
    }

    // MARK: - Private: DeepL API call

    private func fetchTranslations(texts: [String]) async throws -> [String] {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!

        // DeepL accepts repeated `text` query items, one per line
        var items: [URLQueryItem] = [
            URLQueryItem(name: "auth_key", value: apiKey),
            URLQueryItem(name: "source_lang", value: "ES"),
            URLQueryItem(name: "target_lang", value: "EN-US"),
            URLQueryItem(name: "split_sentences", value: "0"),  // we own the splits
        ]
        texts.forEach { items.append(URLQueryItem(name: "text", value: $0)) }
        components.queryItems = items

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = components.percentEncodedQuery?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? "unknown"
            throw TranslationError.httpError(body)
        }

        let decoded = try JSONDecoder().decode(DeepLResponse.self, from: data)
        return decoded.translations.map { $0.text }
    }

    // MARK: - Mock translation (used when API key is placeholder)

    private func mockTranslate(lines: [LyricLine]) -> [LyricLine] {
        // Simple word-by-word lookup of common Spanish→English words.
        // Good enough for UI development before real API key is added.
        let dict: [String: String] = [
            "malamente": "badly", "capitana": "captain", "lo": "it",
            "sabía": "knew", "yo": "I", "que": "that", "la": "the",
            "cosa": "thing", "no": "no", "iba": "was going",
            "bien": "well", "con": "with", "el": "the", "cielo": "sky",
            "negro": "black", "supe": "I knew", "de": "of",
            "madrugada": "dawn", "cuando": "when", "empezó": "began",
            "a": "to", "llover": "rain", "y": "and", "mi": "my",
            "madre": "mother", "en": "in", "un": "a", "sueño": "dream",
            "me": "me", "dijo": "told", "hija": "daughter", "ten": "have",
            "cuidado": "care", "se": "it", "estaba": "was",
            "partiendo": "breaking", "tierra": "land", "tronaba": "thundered",
            "relampagueaba": "lightning", "sin": "without",
            "parar": "stopping", "caballos": "horses", "corriendo": "running",
            "por": "for", "playa": "beach", "desatados": "unleashed",
            "eran": "were", "señales": "signs", "todas": "all",
            "malas": "bad", "anunciaban": "announced", "desgracias": "misfortunes",
            "rota": "broken", "está": "is", "mar": "sea",
            "brama": "roars", "rota,": "broken,", "brama,": "roars,",
        ]

        return lines.map { line in
            let words = line.spanish
                .lowercased()
                .components(separatedBy: " ")
                .map { dict[$0] ?? $0 }
                .joined(separator: " ")
            return LyricLine(id: line.id, startMs: line.startMs, spanish: line.spanish, english: words)
        }
    }
}

// MARK: - DeepL response models

private struct DeepLResponse: Decodable {
    let translations: [DeepLTranslation]
}

private struct DeepLTranslation: Decodable {
    let text: String
}

// MARK: - Errors

enum TranslationError: LocalizedError {
    case httpError(String)

    var errorDescription: String? {
        switch self {
        case .httpError(let body): return "DeepL API error: \(body)"
        }
    }
}
