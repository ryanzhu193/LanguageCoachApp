import SwiftUI

/// Shows one exercise, checks the answer and says why it was wrong.
struct ExerciseView: View {
    private struct Option: Identifiable, Equatable {
        let id: Int
        let text: String
        let isRight: Bool
    }

    let exercise: Exercise
    let course: Course
    let pack: LanguagePack
    let voice: ReferenceVoiceService
    let onResult: (Bool) -> Void
    let onContinue: () -> Void
    /// Nil where speaking can't be swapped for something else.
    var onCantSpeak: (() -> Void)?

    @State private var isIntroduced = false
    @State private var options: [Option] = []
    @State private var tiles: [Option] = []
    @State private var chosen: [Option] = []
    @State private var typed = ""
    @State private var attempts = 0
    @State private var lastHeard: String?
    @State private var result: AnswerResult?

    private var phrase: CoursePhrase { exercise.phrase }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if exercise.isNew && !exercise.isReview && !isIntroduced {
                introduction
            } else {
                Text(title).font(.title2.bold())
                prompt
                if let result {
                    feedback(result)
                } else {
                    answerArea
                }
            }
        }
        .onAppear(perform: prepare)
    }

    private var title: String {
        switch exercise.kind {
        case .pictureMatch: return "Which picture fits?"
        case .meaningMatch: return "What does it mean?"
        case .listenOnly: return "Listen. What does it mean?"
        case .repeatLine: return "Listen and repeat"
        case .readAloud: return "Read it aloud"
        case .sayWithHint: return "Say it in German, with a hint"
        case .sayFromMemory: return "Say it in German"
        case .fillGap: return "Fill the gap"
        case .buildSentence: return "Put it in order"
        case .dictation: return "Write what you hear"
        case .fixMistake: return "Fix the mistake"
        case .writeFromMemory: return "Write it in German"
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("New sentence").font(.title2.bold())
            LessonCard {
                if let picture = course.picture(for: phrase) { Text(picture).font(.system(size: 56)) }
                Text(phrase.text).font(.title.bold())
                Text(phrase.translation).foregroundStyle(.secondary)
                ListenButtons(text: phrase.text, locale: pack.id, voice: voice)
            }
            WideButton(title: "Try it") {
                isIntroduced = true
                playIfNeeded()
            }
        }
    }

    // MARK: - Question

    @ViewBuilder private var prompt: some View {
        LessonCard {
            switch exercise.kind {
            case .pictureMatch, .meaningMatch, .repeatLine:
                Text(phrase.text).font(.title.bold())
                ListenButtons(text: phrase.text, locale: pack.id, voice: voice)
            case .readAloud:
                Text(phrase.text).font(.title.bold())
            case .listenOnly, .dictation:
                ListenButtons(text: phrase.text, locale: pack.id, voice: voice, isLarge: true)
            case .sayWithHint:
                Text(phrase.translation).font(.title.bold())
                Text(hint).font(.title3.monospaced()).foregroundStyle(.secondary)
            case .sayFromMemory, .writeFromMemory, .buildSentence:
                Text(phrase.translation).font(.title.bold())
            case .fillGap:
                Text(phrase.text.replacingOccurrences(of: gapWord, with: "____")).font(.title.bold())
                Text(phrase.translation).foregroundStyle(.secondary)
            case .fixMistake:
                Text(exercise.mistake?.wrong ?? "").font(.title.bold())
                Text("Something is wrong here. Write it correctly.").foregroundStyle(.secondary)
            }
        }
    }

    /// First letter of each word.
    private var hint: String {
        GermanText.words(phrase.text).map { $0.prefix(1) + String(repeating: "·", count: max(0, $0.count - 1)) }.joined(separator: " ")
    }

    /// The word most worth practising: a longer one that appears once.
    private var gapWord: String {
        let words = GermanText.words(phrase.text)
        let taught = Set(course.goal(exercise.goalId)?.words.flatMap(\.forms) ?? [])
        let once = words.filter { word in phrase.text.components(separatedBy: word).count == 2 }
        // Not the first word: it gives the least to go on, and is often just a greeting.
        let best = once.filter { taught.contains($0.lowercased()) && $0 != words.first }
        return (best.isEmpty ? once : best).max { $0.count < $1.count } ?? words.last ?? phrase.text
    }

    // MARK: - Answer

    @ViewBuilder private var answerArea: some View {
        switch exercise.kind {
        case .pictureMatch, .meaningMatch, .listenOnly:
            let isPicture = exercise.kind == .pictureMatch
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: isPicture ? 2 : 1), spacing: 10) {
                ForEach(options) { option in
                    Button {
                        finish(AnswerResult(isCorrect: option.isRight, note: nil, expected: phrase.text))
                    } label: {
                        Text(option.text)
                            .font(isPicture ? .system(size: 60) : .body)
                            .frame(maxWidth: .infinity, minHeight: isPicture ? 90 : 34)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier(option.isRight ? "right-option" : "wrong-option")
                }
            }
        case .repeatLine, .readAloud, .sayWithHint, .sayFromMemory:
            if let lastHeard {
                Text(lastHeard.isEmpty ? "I didn't catch anything. Once more?" : "I heard “\(lastHeard)”. Once more?")
                    .foregroundStyle(.orange)
            }
            SayItButton(line: phrase.text, pack: pack, onHeard: checkSpeech)
            if let onCantSpeak {
                Button("I can't speak right now", action: onCantSpeak).frame(maxWidth: .infinity)
            }
        case .buildSentence:
            FlowRow(items: chosen) { tile in
                chosen.removeAll { $0.id == tile.id }
            }
            .frame(minHeight: 44)
            Divider()
            FlowRow(items: tiles.filter { tile in !chosen.contains { $0.id == tile.id } }) { chosen.append($0) }
            WideButton(title: "Check", isDisabled: chosen.count < tiles.count) {
                checkWriting(chosen.map(\.text).joined(separator: " "))
            }
        case .fillGap, .dictation, .fixMistake, .writeFromMemory:
            GermanField(placeholder: exercise.kind == .fillGap ? "Missing word" : "Type in German", text: $typed)
                .onSubmit { checkTyped() }
            WideButton(title: "Check", isDisabled: typed.trimmingCharacters(in: .whitespaces).isEmpty, action: checkTyped)
        }
    }

    private struct FlowRow: View {
        let items: [Option]
        let onTap: (Option) -> Void

        var body: some View {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], alignment: .leading, spacing: 8) {
                ForEach(items) { item in
                    Button(item.text) { onTap(item) }.buttonStyle(.bordered)
                }
            }
        }
    }

    // MARK: - Feedback

    private func feedback(_ result: AnswerResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            LessonCard {
                Label(result.isCorrect ? "Right" : "Not quite", systemImage: result.isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(result.isCorrect ? .green : .orange)
                if !exercise.kind.isProductive || !result.isCorrect || result.note != nil || exercise.kind == .listenOnly {
                    Text(result.expected).font(.title3.bold())
                    if !phrase.translation.isEmpty { Text(phrase.translation).foregroundStyle(.secondary) }
                }
                if let note = result.note { Text(note) }
                ListenButtons(text: result.expected, locale: pack.id, voice: voice)
            }
            if !result.isCorrect, !typed.isEmpty, exercise.kind != .fillGap {
                CharacterDiffView(expected: result.expected, actual: typed)
            }
            WideButton(title: "Continue", action: onContinue)
        }
    }

    private func finish(_ answer: AnswerResult) {
        guard result == nil else { return }
        result = answer
        onResult(answer.isCorrect)
    }

    private func checkTyped() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // For a gap, the rest of the sentence is given, so check the whole sentence with the learner's word in it.
        checkWriting(exercise.kind == .fillGap ? phrase.text.replacingOccurrences(of: gapWord, with: text) : text)
    }

    private func checkWriting(_ text: String) {
        // Only an English prompt can have several right answers.
        let hasFixedAnswer = [.dictation, .fillGap].contains(exercise.kind)
        let target = hasFixedAnswer ? CoursePhrase(text: phrase.text, translation: "") : phrase
        finish(AnswerChecker.checkWritten(text, for: target, in: course))
    }

    private func checkSpeech(_ heard: String) {
        let isOpenAnswer = [.sayFromMemory, .sayWithHint].contains(exercise.kind)
        let accepted = isOpenAnswer ? AnswerChecker.acceptedAnswers(for: phrase, in: course) : [phrase.text]
        attempts += 1
        if let match = accepted.first(where: { AnswerChecker.wasSaid($0, heard: heard) }) {
            finish(AnswerResult(isCorrect: true, note: nil, expected: match))
        } else if attempts < 2 {
            // Speech recognition mishears too, so one miss doesn't count.
            lastHeard = heard
        } else {
            finish(AnswerResult(isCorrect: false, note: heard.isEmpty ? nil : "I heard “\(heard)”.", expected: phrase.text))
        }
    }

    // MARK: - Setup

    private func prepare() {
        guard options.isEmpty, tiles.isEmpty else { return }
        switch exercise.kind {
        case .pictureMatch:
            let right = course.picture(for: phrase) ?? "❓"
            let words = Set(GermanText.words(phrase.text).map { $0.lowercased() })
            let others = Set(course.pictures.filter { words.isDisjoint(with: $0.forms) }.map(\.picture)).subtracting([right])
            options = choices(right: right, others: Array(others))
        case .meaningMatch, .listenOnly:
            let nearby = course.goal(exercise.goalId)?.sentences.map(\.translation) ?? []
            options = choices(right: phrase.translation, others: Array(Set(nearby).subtracting([phrase.translation])))
        case .buildSentence:
            let words = GermanText.words(phrase.text).enumerated().map { Option(id: $0.offset, text: $0.element, isRight: true) }
            tiles = words.shuffled()
            if tiles == words { tiles.reverse() }
        default: break
        }
        if !exercise.isNew || exercise.isReview { playIfNeeded() }
    }

    private func choices(right: String, others: [String]) -> [Option] {
        let texts = ([right] + others.shuffled().prefix(3)).shuffled()
        return texts.enumerated().map { Option(id: $0.offset, text: $0.element, isRight: $0.element == right) }
    }

    private func playIfNeeded() {
        if [.listenOnly, .dictation, .repeatLine].contains(exercise.kind) { voice.speak(phrase.text, locale: pack.id) }
    }
}
