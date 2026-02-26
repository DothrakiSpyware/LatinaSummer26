import SwiftUI

// MARK: - App Entry Point

@main
struct LatinaSummer26App: App {

    // SceneDelegate-style callback handling for Spotify OAuth redirect
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    // Handle Spotify OAuth callback URL:
                    // latinasummer26://spotify-callback?code=...
                    SpotifyService.shared.handleCallback(url: url)
                }
        }
    }
}

// MARK: - AppDelegate
// Needed to handle openURL during OAuth redirect on older iOS versions
// and to configure any third-party SDKs if added later.

class AppDelegate: NSObject, UIApplicationDelegate {

    func application(
        _ app: UIApplication,
        open url: URL,
        options: [UIApplication.OpenURLOptionsKey: Any] = [:]
    ) -> Bool {
        // Forward deep links to SpotifyService
        if url.scheme == "latinasummer26" {
            Task { @MainActor in
                SpotifyService.shared.handleCallback(url: url)
            }
            return true
        }
        return false
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        return true
    }
}
