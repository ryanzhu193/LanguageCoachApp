import SwiftUI

extension CourseLine {
    /// `[name]` becomes "(your name)", so the learner knows what to fill in.
    var shownText: String { Self.fill(text) }
    var shownTranslation: String { Self.fill(translation) }
    /// Safe to read aloud: without the parts that only the learner knows.
    var spokenText: String { text.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression) }

    private static func fill(_ text: String) -> String {
        text.replacingOccurrences(of: #"\[([^\]]*)\]"#, with: "(your $1)", options: .regularExpression)
    }
}

struct LessonCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct WideButton: View {
    let title: String
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
        }
        .buttonStyle(.borderedProminent)
        .disabled(isDisabled)
    }
}

/// Plays a line at normal or slow speed.
struct ListenButtons: View {
    let text: String
    let locale: String
    let voice: ReferenceVoiceService
    var isLarge = false

    var body: some View {
        HStack(spacing: 12) {
            Button { voice.speak(text, locale: locale) } label: {
                Label("Listen", systemImage: "speaker.wave.2.fill")
            }
            Button { voice.speak(text, locale: locale, slowly: true) } label: {
                Label("Slowly", systemImage: "tortoise.fill")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(isLarge ? .large : .regular)
    }
}

/// Records the learner and hands back what the speech recogniser heard.
struct SayItButton: View {
    @Environment(AppDependencies.self) private var deps

    let line: String
    let pack: LanguagePack
    let onHeard: (String) -> Void

    @State private var isChecking = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 8) {
            Button {
                Task { await toggle() }
            } label: {
                Label(title, systemImage: deps.recorder.isRecording ? "stop.fill" : "mic.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(deps.recorder.isRecording ? .red : .accentColor)
            .disabled(isChecking)

            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.red)
            }
        }
        .onDisappear { deps.recorder.stopRecording() }
    }

    private var title: String {
        if isChecking { return "Checking…" }
        return deps.recorder.isRecording ? "Done" : "Say it"
    }

    private func toggle() async {
        problem = nil
        if !deps.recorder.isRecording {
            await deps.recorder.startRecording()
            if let error = deps.recorder.lastError {
                problem = error
                return
            }
            // The sample mode used for screenshots has its recording straight away.
            if deps.recorder.isRecording { return }
        }
        deps.recorder.stopRecording()
        isChecking = true
        defer { isChecking = false }
        do {
            onHeard(try await deps.wordsHeard(expecting: line, pack: pack))
        } catch {
            problem = "Nothing was recognised. Try again a little closer to the microphone. (\(error.localizedDescription))"
        }
    }
}

/// A text field with the four letters an English keyboard lacks.
struct GermanField: View {
    let placeholder: String
    @Binding var text: String
    var isMultiline = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(placeholder, text: $text, axis: isMultiline ? .vertical : .horizontal)
                .textFieldStyle(.roundedBorder)
                .lineLimit(isMultiline ? 4...8 : 1...1)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            HStack {
                ForEach(["ä", "ö", "ü", "ß"], id: \.self) { letter in
                    Button(letter) { text += letter }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Insert \(letter)")
                }
            }
        }
    }
}

/// One line of a scene, with its English hidden until asked for.
struct SceneLineRow: View {
    let line: CourseLine
    let locale: String
    let voice: ReferenceVoiceService
    let showsEnglish: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { voice.speak(line.spokenText, locale: locale) } label: {
                Image(systemName: "speaker.wave.2.fill")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Listen to \(line.speaker)")
            VStack(alignment: .leading, spacing: 2) {
                Text(line.speaker).font(.caption.bold()).foregroundStyle(line.isLearner ? Color.accentColor : .secondary)
                Text(line.shownText).font(.title3)
                if showsEnglish { Text(line.shownTranslation).font(.footnote).foregroundStyle(.secondary) }
            }
        }
    }
}
