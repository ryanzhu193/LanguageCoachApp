import PencilKit
import SwiftUI

struct DictationWritingView: View {
    @Environment(AppDependencies.self) private var deps

    let bundle: LanguagePackBundle

    @State private var currentIndex = 0
    @State private var typedAnswer = ""
    @State private var preferRomanization = false
    @State private var showAnswer = false
    @State private var lastScore: Double?
    @State private var detectedTags: [WritingErrorTag] = []
    @State private var hasChecked = false
    @State private var drawing = PKDrawing()

    private var activeCard: DeckCard? {
        guard !bundle.cards.isEmpty else { return nil }
        return bundle.cards[currentIndex % bundle.cards.count]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let card = activeCard {
                    promptCard(card)

                    if card.romanization != nil {
                        Toggle("Type pinyin instead of characters", isOn: $preferRomanization)
                            .font(.subheadline)
                            .padding(.horizontal, 4)
                    }

                    typingSection(card)

                    if hasChecked {
                        let target = card.dictationTarget(preferRomanization: preferRomanization)
                        resultSection(expected: target, actual: typedAnswer)
                    }

                    if bundle.pack.usesPencilCanvas {
                        Divider().padding(.vertical, 4)
                        PencilCanvasView(
                            drawing: $drawing,
                            guideCharacter: showAnswer ? card.prompt : nil
                        )

                        Button {
                            recordHandwritingSelfCheck(card: card, recalled: true)
                        } label: {
                            Label("I wrote it correctly", systemImage: "checkmark.circle.fill")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.green)

                        Button {
                            recordHandwritingSelfCheck(card: card, recalled: false)
                        } label: {
                            Label("I need more practice", systemImage: "arrow.counterclockwise")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .tint(.orange)
                    }
                } else {
                    ContentUnavailableView("Empty Deck", systemImage: "tray")
                }
            }
            .padding()
        }
        .navigationTitle(bundle.pack.usesPencilCanvas ? "Writing" : "Spelling")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Next Card") {
                    advanceCard()
                }
                .disabled(bundle.cards.count <= 1)
            }
        }
    }

    private func promptCard(_ card: DeckCard) -> some View {
        VStack(spacing: 8) {
            Text(card.translation)
                .font(.title2.bold())
            // Hints often spell out the pinyin, so hold them back while pinyin is the question.
            if let hint = card.hint, showAnswer || !preferRomanization || card.romanization == nil {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if showAnswer {
                Text(card.dictationTarget(preferRomanization: preferRomanization))
                    .font(.title3.monospaced())
                    .foregroundStyle(.indigo)
                    .padding(.top, 4)
            }
            Button(showAnswer ? "Hide Answer" : "Peek Answer") {
                showAnswer.toggle()
            }
            .font(.caption.weight(.medium))
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
    }

    private func typingSection(_ card: DeckCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Type what you recall…", text: $typedAnswer)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)

            Button {
                checkAnswer(card: card)
            } label: {
                Text("Check spelling")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .disabled(typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func resultSection(expected: String, actual: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ScoreBadgeView(label: "Accuracy", score: lastScore ?? 0)
                Spacer()
                if detectedTags.isEmpty {
                    Label("Exact match!", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    VStack(alignment: .trailing, spacing: 4) {
                        Text("To work on:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 4) {
                            ForEach(detectedTags) { tag in
                                Text(tag.displayName)
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.orange.opacity(0.18), in: Capsule())
                            }
                        }
                    }
                }
            }

            CharacterDiffView(expected: expected, actual: actual)
        }
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    private func checkAnswer(card: DeckCard) {
        let target = card.dictationTarget(preferRomanization: preferRomanization)
        let score = CharacterDiffService.accuracyScore(expected: target, actual: typedAnswer)
        let tags = CharacterDiffService.detectTags(expected: target, actual: typedAnswer, pack: bundle.pack)

        lastScore = score
        detectedTags = tags
        hasChecked = true
        showAnswer = true

        deps.adaptiveStore.recordWritingAttempt(
            pack: bundle.pack,
            card: card,
            expectedText: target,
            actualText: typedAnswer,
            score: score,
            tags: tags,
            mode: .dictation
        )
    }

    private func recordHandwritingSelfCheck(card: DeckCard, recalled: Bool) {
        let tags: [WritingErrorTag] = recalled ? [] : [.characterRecall]
        deps.adaptiveStore.recordWritingAttempt(
            pack: bundle.pack,
            card: card,
            expectedText: card.prompt,
            actualText: recalled ? card.prompt : "[handwriting miss]",
            score: recalled ? 95 : 40,
            tags: tags,
            mode: .handwriting
        )
        advanceCard()
    }

    private func advanceCard() {
        currentIndex = (currentIndex + 1) % max(1, bundle.cards.count)
        typedAnswer = ""
        hasChecked = false
        showAnswer = false
        lastScore = nil
        detectedTags = []
        drawing = PKDrawing()
    }
}
