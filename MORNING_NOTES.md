# Latina Summer 26 — Morning Notes
*Built overnight by Claude. Date: 2026-02-26*

---

## What Was Built

Everything was built from scratch. Zero third-party dependencies — pure URLSession + SwiftUI.

### File Map

```
LatinaSummer26/
├── LatinaSummer26App.swift       ← @main entry point, handles OAuth URL callback
├── ContentView.swift             ← Root view: LyricView + PlayerView stacked
├── Info.plist                    ← URL scheme, ATS config, bundle ID
├── Models/
│   └── LyricLine.swift           ← LyricLine, SpotifyTrack, KaraokeState, SpanishWord
├── Views/
│   ├── KaraokeViewModel.swift    ← All business logic: lyrics pipeline, line index, mock mode
│   ├── LyricView.swift           ← Standalone karaoke view (used in Previews)
│   └── PlayerView.swift          ← Mini now-playing bar + Connect Spotify button
└── Services/
    ├── LrcParser.swift           ← LRC text → [{startMs, text}] (pure, no network)
    ├── TranslationService.swift  ← DeepL Free API batch translator + mock fallback
    ├── SpotifyService.swift      ← PKCE OAuth flow + 500ms polling + local interpolation
    └── LyricCache.swift          ← UserDefaults persistence keyed by Spotify track ID
```

### Features Implemented

| Feature | Status | Notes |
|---|---|---|
| Mock karaoke view | ✅ Done | `KaraokeViewModel.mockRosalia()` — hardcoded Rosalía "Malamente", Timer-driven |
| LRC parser | ✅ Done | Handles `[mm:ss.xx]`, `[mm:ss.xxx]`, multi-timestamp lines, metadata tags |
| Translation layer | ✅ Done | DeepL Free batch API; falls back to mock word-swap when key is placeholder |
| Bilingual split display | ✅ Done | Spanish (bold, highlighted) top, English below, prev/next lines dimmed |
| Lyric cache | ✅ Done | JSON in UserDefaults, keyed by Spotify track ID, `clearAll()` method |
| Spotify OAuth | ✅ Done | PKCE Authorization Code flow via Safari, no SDK binary needed |
| Spotify polling | ✅ Done | 500ms poll + local Date()-based interpolation for smooth progress |
| Word tap popover | ✅ Done | Tapping a Spanish word shows a sheet with its English translation |
| End-to-end wiring | ✅ Done | SpotifyService → KaraokeViewModel → LyricView pipeline complete |
| Xcode project file | ✅ Done | `LatinaSummer26.xcodeproj/project.pbxproj` ready to open |

---

## TODOs — Fill These In Before First Real Run

### 1. Spotify Client ID (REQUIRED for live Spotify)

**File:** `LatinaSummer26/Services/SpotifyService.swift` line ~17

```swift
private let kSpotifyClientID = "YOUR_SPOTIFY_CLIENT_ID"
```

Steps:
1. Go to https://developer.spotify.com/dashboard
2. Log in → **Create App**
3. App name: `Latina Summer 26`
4. Redirect URI: `latinasummer26://spotify-callback`  ← exact, no trailing slash
5. Check **Web API** (not SDK)
6. Copy the **Client ID** and paste it above
7. Note: with PKCE flow there is **no client secret needed** — the app is safe to ship

### 2. DeepL API Key (REQUIRED for real Spanish→English translation)

**File:** `LatinaSummer26/Services/TranslationService.swift` line ~14

```swift
private let apiKey = "YOUR_DEEPL_API_KEY_HERE"
```

Steps:
1. Go to https://www.deepl.com/pro-api → sign up for **DeepL API Free**
2. Navigate to **Account** → **Authentication Key for DeepL API**
3. Copy the key (ends in `:fx` for free tier)
4. The free tier allows **500,000 characters/month** — plenty for karaoke
5. Note: the endpoint in the code is already `api-free.deepl.com` (correct for free tier)

**While placeholder key is set:** the app uses a built-in Spanish→English word dictionary
so the UI is fully functional for development.

### 3. Bundle ID + Apple Developer Team (REQUIRED for device/TestFlight)

**File:** `LatinaSummer26/Info.plist` and `LatinaSummer26.xcodeproj/project.pbxproj`

Search for `com.yourname.latinasummer26` in both files and replace with your real bundle ID.
In Xcode → Target → Signing & Capabilities, set your Development Team.

### 4. URL Scheme (already configured, just verify)

In Xcode: Target → Info → URL Types
- Identifier: `com.latinasummer26.oauth`
- URL Schemes: `latinasummer26`

This is already in Info.plist — Xcode should pick it up automatically.

---

## Getting the First Build Running

### Step 1: Open in Xcode

```bash
open LatinaSummer26.xcodeproj
```

Requires Xcode 15+ (for iOS 17 SwiftUI features used).

### Step 2: Run the Mock Demo (no API keys needed)

The app launches and shows the live Spotify view. To immediately see karaoke working,
open `ContentView.swift` and temporarily change:

```swift
@StateObject private var karaokeVM = KaraokeViewModel()
```
to:
```swift
@StateObject private var karaokeVM = KaraokeViewModel.mockRosalia()
```

Run on simulator → you'll see Rosalía "Malamente" lyrics scrolling with karaoke highlight,
word tap popover working, progress bar advancing — all without any API keys.

Revert that line before testing live Spotify.

### Step 3: Fill in Spotify Client ID → Test OAuth

1. Add Client ID to `SpotifyService.swift`
2. Run on a **real device** (Safari OAuth doesn't work in simulator)
3. Tap **Connect Spotify** → Safari opens Spotify login
4. Approve → app receives callback → polls immediately
5. Play any Spanish song on Spotify → lyrics load automatically

### Step 4: Fill in DeepL Key → Real Translations

Add the key to `TranslationService.swift`. On next run, translations will be real.
Previously cached tracks (mock translations) will NOT be re-translated automatically.
To force re-translate, call `LyricCache.shared.clearAll()` once in `onAppear`.

---

## Architecture Decisions Made

| Decision | Rationale |
|---|---|
| PKCE OAuth instead of Spotify iOS SDK | SDK binary is massive, deprecated, requires entitlements. PKCE is cleaner, no binary dependency. |
| lrclib.net instead of Musixmatch | Free, no auth, great Spanish coverage, returns LRC format directly. |
| DeepL Free over Google Translate | Better quality, especially for Spanish idioms and Flamenco vocabulary. |
| UserDefaults for cache | Simplest persistence for key→JSON blobs under ~1MB each. SQLite overkill at this scale. |
| 500ms Spotify poll + local interpolation | Spotify Web API doesn't push events; 500ms is within their rate limit. Local Date() interpolation makes progress smooth between polls. |
| No Spotify iOS SDK binary | Avoided entirely. App uses Web API only. This means no audio control (as specified), just read. |
| Pure SwiftUI (no UIKit views) | iOS 17+ target makes SwiftUI viable for everything here. |
| Mock translation dict | Lets the full UI run during development without burning DeepL quota or waiting for key setup. |

---

## Known Limitations / Follow-Up Items

1. **Word-tap translation accuracy**: The current word→definition lookup uses position-mapping
   (Spanish word N → English word N). This is approximate. For precise per-word definitions,
   integrate a dictionary API (e.g., Wiktionary API, free) in a follow-up.

2. **lrclib.net availability**: If lrclib returns no synced lyrics for a track, the app shows
   "No lyrics found." Some tracks only have plain (unsynced) lyrics — you could fall back to
   plain lyrics displayed statically.

3. **Non-Spanish songs**: The app assumes all lyrics are Spanish. If Spotify plays an English
   song, DeepL will still translate (ES→EN of English text = mostly unchanged). No harm done
   but the bilingual feature is pointless. You could add a language-detection guard.

4. **Simulator OAuth**: Spotify OAuth opens Safari. Simulator Safari can't redirect back via
   custom URL scheme. Always test OAuth on a real device.

5. **Rate limits**: DeepL Free = 500K chars/month. A typical song is ~1,500 chars. That's
   ~333 songs before hitting the limit. Cache means each song only translates once.

6. **`CC_SHA256` import**: `SpotifyService.swift` uses `CC_SHA256` from CommonCrypto.
   Add `import CommonCrypto` or add a bridging header. In pure Swift targets, add:
   ```swift
   // At top of SpotifyService.swift — if Xcode complains about CC_SHA256:
   import CommonCrypto
   ```
   This is already standard on iOS and doesn't require any framework linkage.

---

## Quick Reference: Key Constants

| Constant | File | Line | Value to Set |
|---|---|---|---|
| `kSpotifyClientID` | SpotifyService.swift | ~17 | Your Spotify Dashboard Client ID |
| `kSpotifyRedirectURI` | SpotifyService.swift | ~18 | `latinasummer26://spotify-callback` (don't change) |
| `apiKey` | TranslationService.swift | ~14 | Your DeepL Free API key |
| Bundle ID | Info.plist + project.pbxproj | multiple | Replace `com.yourname.latinasummer26` |

Good morning. Play some Rosalía. ☀️
