import Foundation
import UIKit

// MARK: - SpotifyService
// Handles Spotify OAuth login + polling the currently-playing track every 500ms.
// Uses Spotify's remote-control (Web API) approach via Authorization Code flow.
// We do NOT use the Spotify iOS SDK binary (it's deprecated & hard to distribute).
// Instead we use the Web API with a PKCE Authorization Code flow — no client secret needed.
//
// Flow:
//   1. User taps "Connect Spotify" → we open Safari with the auth URL
//   2. Spotify redirects to our custom URL scheme → AppDelegate/Scene catches it
//   3. We exchange the code for access + refresh tokens
//   4. We poll /me/player/currently-playing every 500ms
//   5. Between polls we interpolate progress locally using Date() for smooth sync

// TODO: Fill these in before first run:
// 1. Go to https://developer.spotify.com/dashboard → Create App
// 2. Set Redirect URI to:  latinasummer26://spotify-callback
//    (Also add it in Xcode → Info → URL Types with scheme "latinasummer26")
// 3. Enable "Web API" scope. No SDK needed.
private let kSpotifyClientID     = "YOUR_SPOTIFY_CLIENT_ID"
private let kSpotifyRedirectURI  = "latinasummer26://spotify-callback"
private let kSpotifyScopes       = "user-read-playback-state user-read-currently-playing"

@MainActor
final class SpotifyService: ObservableObject {

    static let shared = SpotifyService()
    private init() { loadTokens() }

    // MARK: - Published state

    @Published var currentTrack: SpotifyTrack? = nil
    @Published var isLoggedIn: Bool = false
    @Published var authError: String? = nil

    // MARK: - Private state

    private var accessToken: String? {
        didSet { isLoggedIn = accessToken != nil }
    }
    private var refreshToken: String?
    private var tokenExpiry: Date = .distantPast

    private var codeVerifier: String = ""          // PKCE verifier
    private var pollTask: Task<Void, Never>?

    // Local interpolation: track the last known server timestamp
    private var lastPollDate: Date = .now
    private var lastKnownProgressMs: Int = 0
    private var isPlayingLocally: Bool = false

    // MARK: - Auth URL

    var authURL: URL {
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        codeVerifier = PKCE.generateVerifier()
        let challenge = PKCE.challenge(from: codeVerifier)

        components.queryItems = [
            .init(name: "client_id",             value: kSpotifyClientID),
            .init(name: "response_type",         value: "code"),
            .init(name: "redirect_uri",          value: kSpotifyRedirectURI),
            .init(name: "scope",                 value: kSpotifyScopes),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge",        value: challenge),
        ]
        return components.url!
    }

    // MARK: - OAuth callback (called from Scene delegate)

    func handleCallback(url: URL) {
        guard url.scheme == "latinasummer26",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let code = components.queryItems?.first(where: { $0.name == "code" })?.value
        else {
            if let error = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "error" })?.value {
                authError = "Spotify auth error: \(error)"
            }
            return
        }

        Task { await exchangeCode(code) }
    }

    // MARK: - Token exchange

    private func exchangeCode(_ code: String) async {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var params = URLComponents()
        params.queryItems = [
            .init(name: "grant_type",    value: "authorization_code"),
            .init(name: "code",          value: code),
            .init(name: "redirect_uri",  value: kSpotifyRedirectURI),
            .init(name: "client_id",     value: kSpotifyClientID),
            .init(name: "code_verifier", value: codeVerifier),
        ]
        request.httpBody = params.percentEncodedQuery?.data(using: .utf8)

        await performTokenRequest(request)
    }

    private func refreshAccessToken() async {
        guard let refresh = refreshToken else { return }

        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var params = URLComponents()
        params.queryItems = [
            .init(name: "grant_type",    value: "refresh_token"),
            .init(name: "refresh_token", value: refresh),
            .init(name: "client_id",     value: kSpotifyClientID),
        ]
        request.httpBody = params.percentEncodedQuery?.data(using: .utf8)

        await performTokenRequest(request)
    }

    private func performTokenRequest(_ request: URLRequest) async {
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let resp = try JSONDecoder().decode(TokenResponse.self, from: data)
            accessToken = resp.access_token
            if let r = resp.refresh_token { refreshToken = r }
            tokenExpiry = Date().addingTimeInterval(TimeInterval(resp.expires_in - 30))
            saveTokens()
            startPolling()
        } catch {
            authError = error.localizedDescription
        }
    }

    // MARK: - Polling loop

    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                await self.pollCurrentlyPlaying()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Interpolated progress (call from UI tick, e.g. 60Hz display link)

    /// Returns smoothly interpolated progress_ms by advancing from last poll using wall-clock time.
    var interpolatedProgressMs: Int {
        guard isPlayingLocally else { return lastKnownProgressMs }
        let elapsed = Int(Date().timeIntervalSince(lastPollDate) * 1000)
        return lastKnownProgressMs + elapsed
    }

    // MARK: - Private: API call

    private func pollCurrentlyPlaying() async {
        // Refresh token if needed
        if Date() >= tokenExpiry { await refreshAccessToken() }
        guard let token = accessToken else { return }

        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/currently-playing")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return }

            if http.statusCode == 204 {
                // Nothing playing
                currentTrack = nil
                return
            }
            guard http.statusCode == 200 else { return }

            let player = try JSONDecoder().decode(PlayerResponse.self, from: data)
            let item = player.item

            let artURL = item.album.images.first.flatMap { URL(string: $0.url) }
            var track = SpotifyTrack(
                id: item.id,
                title: item.name,
                artist: item.artists.map { $0.name }.joined(separator: ", "),
                albumArt: artURL,
                durationMs: item.duration_ms,
                progressMs: player.progress_ms ?? 0,
                isPlaying: player.is_playing
            )

            // Update interpolation anchors
            lastPollDate = Date()
            lastKnownProgressMs = track.progressMs
            isPlayingLocally = track.isPlaying

            // Inject smooth progress before publishing
            track.progressMs = interpolatedProgressMs
            currentTrack = track

        } catch {
            // Network hiccup — keep last known state, don't surface error
        }
    }

    // MARK: - Token persistence

    private func saveTokens() {
        UserDefaults.standard.set(accessToken,   forKey: "spotify_access_token")
        UserDefaults.standard.set(refreshToken,  forKey: "spotify_refresh_token")
        UserDefaults.standard.set(tokenExpiry,   forKey: "spotify_token_expiry")
    }

    private func loadTokens() {
        accessToken  = UserDefaults.standard.string(forKey: "spotify_access_token")
        refreshToken = UserDefaults.standard.string(forKey: "spotify_refresh_token")
        tokenExpiry  = (UserDefaults.standard.object(forKey: "spotify_token_expiry") as? Date) ?? .distantPast
        if accessToken != nil { startPolling() }
    }

    func logout() {
        stopPolling()
        accessToken  = nil
        refreshToken = nil
        currentTrack = nil
        ["spotify_access_token", "spotify_refresh_token", "spotify_token_expiry"]
            .forEach { UserDefaults.standard.removeObject(forKey: $0) }
    }

    func openAuthInSafari() {
        UIApplication.shared.open(authURL)
    }
}

// MARK: - PKCE helpers

private enum PKCE {
    static func generateVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 64)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncoded()
    }

    static func challenge(from verifier: String) -> String {
        guard let data = verifier.data(using: .utf8) else { return verifier }
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        data.withUnsafeBytes { _ = CC_SHA256($0.baseAddress, CC_LONG(data.count), &digest) }
        return Data(digest).base64URLEncoded()
    }
}

private extension Data {
    func base64URLEncoded() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Spotify API response models

private struct PlayerResponse: Decodable {
    let item: TrackItem
    let progress_ms: Int?
    let is_playing: Bool
}

private struct TrackItem: Decodable {
    let id: String
    let name: String
    let duration_ms: Int
    let artists: [Artist]
    let album: Album
}

private struct Artist: Decodable { let name: String }
private struct Album: Decodable  { let images: [AlbumImage] }
private struct AlbumImage: Decodable { let url: String }

private struct TokenResponse: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int
}
