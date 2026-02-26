import SwiftUI

// MARK: - ContentView
// Root view. Stacks the full-screen LyricView with the mini PlayerView pinned to the bottom.

struct ContentView: View {

    @ObservedObject private var spotify = SpotifyService.shared
    // Shared KaraokeViewModel — owns the lyric pipeline and drives LyricView
    @StateObject private var karaokeVM = KaraokeViewModel()

    var body: some View {
        ZStack(alignment: .bottom) {
            // Full-screen karaoke display
            // We pass the VM so the view re-uses it (not a new instance)
            LyricViewWithVM(vm: karaokeVM)
                .ignoresSafeArea()

            // Pinned bottom player bar
            VStack(spacing: 0) {
                Spacer()
                PlayerView(track: spotify.currentTrack)
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

// MARK: - LyricViewWithVM
// Thin wrapper that accepts an *existing* KaraokeViewModel rather than constructing one.
// (LyricView uses @StateObject which always creates a new instance, which we don't want here.)

struct LyricViewWithVM: View {
    @ObservedObject var vm: KaraokeViewModel

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color.purple.opacity(0.85), Color.black],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()

            switch vm.state {
            case .idle:
                idleView
            case .loadingLyrics:
                statusView(icon: "music.note.list", message: "Finding lyrics…")
            case .translating:
                statusView(icon: "globe", message: "Translating…")
            case .noLyrics:
                statusView(icon: "questionmark.bubble", message: "No lyrics found for this track.")
            case .error(let msg):
                statusView(icon: "exclamationmark.triangle", message: msg)
            case .ready(let lines):
                karaokeContent(lines: lines)
            }
        }
        .sheet(item: $vm.tappedWord) { word in
            WordDefinitionView(word: word)
                .presentationDetents([.fraction(0.3)])
        }
    }

    // MARK: - Shared sub-views (duplicated from LyricView for direct VM binding)

    private var idleView: some View {
        VStack(spacing: 16) {
            Image(systemName: "music.note")
                .font(.system(size: 60))
                .foregroundStyle(.white.opacity(0.4))
            Text("Play a song on Spotify to start")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func statusView(icon: String, message: String) -> some View {
        VStack(spacing: 20) {
            Image(systemName: icon)
                .font(.system(size: 50))
                .foregroundStyle(.white.opacity(0.7))
            Text(message)
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 32)
        }
    }

    private func karaokeContent(lines: [LyricLine]) -> some View {
        let prev    = vm.lineIndex > 0                 ? lines[vm.lineIndex - 1] : nil
        let current = vm.lineIndex < lines.count       ? lines[vm.lineIndex]     : nil
        let next    = vm.lineIndex + 1 < lines.count   ? lines[vm.lineIndex + 1] : nil

        return VStack(spacing: 0) {
            Spacer()

            if let prev {
                dimmedLine(prev.spanish)
                    .transition(.opacity)
            }

            Spacer().frame(height: 24)

            if let current {
                TappableLineView(
                    line: current,
                    onWordTap: { vm.tappedWord = $0 }
                )
                .padding(.horizontal, 24)
                .transition(.scale.combined(with: .opacity))

                Spacer().frame(height: 12)

                Text(current.english.isEmpty ? " " : current.english)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
            }

            Spacer().frame(height: 24)

            if let next {
                dimmedLine(next.spanish)
                    .transition(.opacity)
            }

            Spacer()

            progressBar(lines: lines)
                .padding(.horizontal, 24)
                .padding(.bottom, 80)   // room for player bar
        }
        .animation(.easeInOut(duration: 0.3), value: vm.lineIndex)
    }

    private func dimmedLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 18, weight: .regular))
            .foregroundStyle(.white.opacity(0.35))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 32)
            .lineLimit(2)
    }

    private func progressBar(lines: [LyricLine]) -> some View {
        let total = vm.track?.durationMs ?? 1
        let progress = Double(vm.currentProgressMs) / Double(max(total, 1))

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.2))
                    .frame(height: 3)
                Capsule()
                    .fill(.white.opacity(0.8))
                    .frame(width: geo.size.width * CGFloat(min(progress, 1.0)), height: 3)
            }
        }
        .frame(height: 3)
    }
}

// MARK: - TappableLineView (public version used in ContentView)

struct TappableLineView: View {
    let line: LyricLine
    let onWordTap: (SpanishWord) -> Void

    var body: some View {
        FlowWordsView(text: line.spanish) { word in
            Text(word)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 2)
                .onTapGesture { handleTap(word: word) }
        }
    }

    private func handleTap(word: String) {
        let clean = word.trimmingCharacters(in: .punctuationCharacters).lowercased()
        guard !clean.isEmpty else { return }

        let esWords = line.spanish
            .lowercased()
            .trimmingCharacters(in: .punctuationCharacters)
            .components(separatedBy: " ")
        let enWords = line.english.components(separatedBy: " ")
        let idx = esWords.firstIndex(of: clean) ?? 0
        let enWord = idx < enWords.count ? enWords[idx] : line.english

        onWordTap(SpanishWord(text: word, english: enWord))
    }
}

// MARK: - FlowWordsView
// Renders a string as individual word tokens laid out in a wrapping flow.

struct FlowWordsView<Content: View>: View {
    let text: String
    let wordContent: (String) -> Content

    var body: some View {
        let words = text.components(separatedBy: " ").filter { !$0.isEmpty }
        return GeometryReader { geo in
            buildFlow(words: words, maxWidth: geo.size.width)
        }
    }

    private func buildFlow(words: [String], maxWidth: CGFloat) -> some View {
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        let wordSpacing: CGFloat = 6
        let lineHeight: CGFloat = 36
        let approxCharWidth: CGFloat = 14  // rough average for font size 26

        return ZStack(alignment: .topLeading) {
            ForEach(Array(words.enumerated()), id: \.offset) { idx, word in
                let wordWidth = CGFloat(word.count) * approxCharWidth + 4

                wordContent(word)
                    .alignmentGuide(.leading) { _ in
                        let result = -currentX
                        let nextX = currentX + wordWidth + wordSpacing
                        if nextX > maxWidth {
                            currentX = wordWidth + wordSpacing
                            currentY += lineHeight
                        } else {
                            currentX = nextX
                        }
                        if idx == words.count - 1 { currentX = 0; currentY = 0 }
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        return -currentY
                    }
            }
        }
    }
}

// MARK: - WordDefinitionView (public)

struct WordDefinitionView: View {
    let word: SpanishWord
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            RoundedRectangle(cornerRadius: 3)
                .fill(.secondary.opacity(0.4))
                .frame(width: 40, height: 4)
                .padding(.top, 8)

            Text(word.text)
                .font(.system(size: 32, weight: .bold))
            Text(word.english)
                .font(.system(size: 22))
                .foregroundStyle(.secondary)

            Button("Dismiss") { dismiss() }
                .buttonStyle(.bordered)
                .padding(.top, 4)
            Spacer()
        }
        .padding()
    }
}

// MARK: - Preview

#Preview {
    ContentView()
        .preferredColorScheme(.dark)
}
