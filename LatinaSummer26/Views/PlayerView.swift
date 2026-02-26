import SwiftUI

// MARK: - PlayerView
// Mini now-playing bar that sits below the LyricView.
// Shows album art, track title, artist, play/pause indicator, and a "Connect Spotify" button
// when the user is not yet authenticated.

struct PlayerView: View {

    @ObservedObject var spotify = SpotifyService.shared
    let track: SpotifyTrack?

    var body: some View {
        if spotify.isLoggedIn {
            nowPlayingBar
        } else {
            connectBar
        }
    }

    // MARK: - Now Playing Bar

    private var nowPlayingBar: some View {
        HStack(spacing: 12) {
            // Album art
            albumArtView
                .frame(width: 48, height: 48)
                .cornerRadius(6)
                .shadow(radius: 4)

            // Track info
            VStack(alignment: .leading, spacing: 2) {
                Text(track?.title  ?? "Not Playing")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(track?.artist ?? "—")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
            }

            Spacer()

            // Playing indicator
            playingIndicator

            // Logout button
            Button {
                spotify.logout()
            } label: {
                Image(systemName: "rectangle.portrait.and.arrow.right")
                    .font(.system(size: 16))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(.trailing, 4)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial.opacity(0.9))
    }

    // MARK: - Connect Spotify Bar

    private var connectBar: some View {
        Button {
            spotify.openAuthInSafari()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "music.note")
                    .font(.system(size: 18, weight: .semibold))
                Text("Connect Spotify")
                    .font(.system(size: 16, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(Color(red: 0.11, green: 0.73, blue: 0.33))  // Spotify green
            .foregroundStyle(.white)
            .cornerRadius(30)
            .padding(.horizontal, 24)
        }
        .padding(.vertical, 8)
        .alert("Auth Error", isPresented: Binding(
            get: { spotify.authError != nil },
            set: { if !$0 { spotify.authError = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(spotify.authError ?? "")
        }
    }

    // MARK: - Sub-components

    @ViewBuilder
    private var albumArtView: some View {
        if let url = track?.albumArt {
            AsyncImage(url: url) { phase in
                switch phase {
                case .success(let img): img.resizable().scaledToFill()
                default: placeholderArt
                }
            }
        } else {
            placeholderArt
        }
    }

    private var placeholderArt: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(Color.white.opacity(0.15))
            .overlay(
                Image(systemName: "music.note")
                    .foregroundStyle(.white.opacity(0.4))
            )
    }

    private var playingIndicator: some View {
        Group {
            if track?.isPlaying == true {
                // Animated bars
                AnimatedBarsView()
                    .frame(width: 20, height: 20)
            } else {
                Image(systemName: "pause.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
    }
}

// MARK: - Animated Playing Bars
// Three vertical bars that animate up/down to indicate active playback.

private struct AnimatedBarsView: View {
    @State private var phase: Double = 0

    let barCount = 3
    let barWidth: CGFloat = 3
    let spacing: CGFloat = 2

    var body: some View {
        HStack(spacing: spacing) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color(red: 0.11, green: 0.73, blue: 0.33))
                    .frame(width: barWidth)
                    .scaleEffect(y: barScale(for: i), anchor: .bottom)
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) {
                phase = 1
            }
        }
    }

    private func barScale(for index: Int) -> CGFloat {
        let offset = Double(index) / Double(barCount)
        let t = (phase + offset).truncatingRemainder(dividingBy: 1)
        // Sine wave: 0.3 → 1.0 range
        return CGFloat(0.3 + 0.7 * abs(sin(t * .pi)))
    }
}

// MARK: - Preview

#Preview {
    VStack {
        Spacer()
        PlayerView(track: SpotifyTrack(
            id: "preview",
            title: "Malamente",
            artist: "Rosalía",
            albumArt: nil,
            durationMs: 214_000,
            progressMs: 45_000,
            isPlaying: true
        ))
    }
    .background(Color.black)
    .preferredColorScheme(.dark)
}
