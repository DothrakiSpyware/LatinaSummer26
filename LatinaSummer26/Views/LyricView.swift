import SwiftUI

// MARK: - LyricView
// The main karaoke screen.
// Layout (top to bottom):
//   • Previous line  (dimmed)
//   • Current Spanish line  (highlighted, word-tappable)
//   • Current English line  (highlighted, below Spanish)
//   • Next line  (dimmed)
//
// The view observes a KaraokeViewModel that drives the active line index and progress.

struct LyricView: View {

    @StateObject private var vm: KaraokeViewModel

    init(track: SpotifyTrack? = nil) {
        _vm = StateObject(wrappedValue: KaraokeViewModel(track: track))
    }

    var body: some View {
        ZStack {
            // Background gradient
            LinearGradient(
                colors: [Color("AccentPurple", bundle: nil).opacity(0.9), Color.black],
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
            WordDefinitionSheet(word: word)
                .presentationDetents([.fraction(0.3)])
        }
    }

    // MARK: - Subviews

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

            // Previous line
            if let prev {
                dimmedLine(prev.spanish)
                    .transition(.opacity)
            }

            Spacer().frame(height: 24)

            // Current Spanish (highlighted, tappable words)
            if let current {
                TappableSpanishLine(
                    line: current,
                    onWordTap: { vm.tappedWord = $0 }
                )
                .padding(.horizontal, 24)
                .transition(.scale.combined(with: .opacity))

                Spacer().frame(height: 12)

                // Current English
                Text(current.english.isEmpty ? " " : current.english)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
            }

            Spacer().frame(height: 24)

            // Next line
            if let next {
                dimmedLine(next.spanish)
                    .transition(.opacity)
            }

            Spacer()

            // Progress bar
            progressBar(lines: lines)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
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
        let progress = Double(vm.currentProgressMs) / Double(total)

        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.2))
                    .frame(height: 3)
                Capsule()
                    .fill(.white.opacity(0.8))
                    .frame(width: geo.size.width * CGFloat(progress), height: 3)
            }
        }
        .frame(height: 3)
    }
}

// MARK: - Tappable Spanish Line
// Splits the Spanish lyric into individual word tokens so each can be tapped.

private struct TappableSpanishLine: View {

    let line: LyricLine
    let onWordTap: (SpanishWord) -> Void

    var body: some View {
        // Wrap words into a flowing layout using a custom FlowLayout (iOS 16+).
        // We fall back to a simple HStack that clips for very long lines.
        flowLayout
    }

    private var flowLayout: some View {
        // Use ViewThatFits / custom approach. For simplicity we use a wrapping
        // technique with fixed-size chunks joined by spaces, laid out in a VStack
        // of HStacks (word-wrap simulation).
        let words = tokenize(line.spanish)
        return WrappingHStack(tokens: words) { word in
            Text(word)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 2)
                .onTapGesture { handleTap(word: word) }
        }
    }

    private func tokenize(_ text: String) -> [String] {
        // Split on spaces, preserve punctuation attached to words
        text.components(separatedBy: " ").filter { !$0.isEmpty }
    }

    private func handleTap(word: String) {
        // Strip punctuation for lookup
        let clean = word.trimmingCharacters(in: .punctuationCharacters).lowercased()
        guard !clean.isEmpty else { return }

        // Find the word in the English translation using a simple heuristic:
        // position of the tapped Spanish word → same position English word
        let esWords = tokenize(line.spanish.lowercased().trimmingCharacters(in: .punctuationCharacters))
        let enWords = tokenize(line.english)
        let idx = esWords.firstIndex(of: clean) ?? 0
        let enWord = idx < enWords.count ? enWords[idx] : line.english

        onWordTap(SpanishWord(text: word, english: enWord))
    }
}

// MARK: - WrappingHStack
// A simple word-wrap layout built on Layout protocol (iOS 16+).

private struct WrappingHStack<Token: Hashable, Content: View>: View {
    let tokens: [Token]
    let content: (Token) -> Content

    var body: some View {
        GeometryReader { geo in
            self.generateContent(in: geo)
        }
    }

    private func generateContent(in geo: GeometryProxy) -> some View {
        var width: CGFloat = 0
        var height: CGFloat = 0
        var lastRowHeight: CGFloat = 0
        let maxWidth = geo.size.width
        let spacing: CGFloat = 6
        let lineHeight: CGFloat = 36  // approximate for font size 26

        return ZStack(alignment: .topLeading) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { idx, token in
                content(token)
                    .alignmentGuide(.leading) { d in
                        if (width + d.width + spacing) > maxWidth {
                            width = 0
                            height -= (lastRowHeight + 4)
                            lastRowHeight = 0
                        }
                        let result = -width
                        width += d.width + spacing
                        lastRowHeight = max(lastRowHeight, lineHeight)
                        return result
                    }
                    .alignmentGuide(.top) { _ in
                        let result = height
                        if idx == tokens.count - 1 { width = 0; height = 0; lastRowHeight = 0 }
                        return result
                    }
            }
        }
    }
}

// MARK: - Word Definition Sheet

private struct WordDefinitionSheet: View {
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
                .foregroundStyle(.primary)

            Text(word.english)
                .font(.system(size: 22))
                .foregroundStyle(.secondary)

            Button("Dismiss") { dismiss() }
                .buttonStyle(.bordered)
                .padding(.top, 8)

            Spacer()
        }
        .padding()
        .background(Color(.systemBackground))
    }
}

// MARK: - Preview

#Preview {
    // Mock preview with hardcoded Rosalía "Malamente" lines
    LyricView(track: nil)
        .preferredColorScheme(.dark)
}
