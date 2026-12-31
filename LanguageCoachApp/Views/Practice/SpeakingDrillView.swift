import SwiftUI

struct SpeakingDrillView: View {
    @Environment(AppDependencies.self) private var deps

    let bundle: LanguagePackBundle

    @State private var currentIndex = 0
    @State private var isAssessing = false
    @State private var outcome: LadderOutcome?
    @State private var prosody: ProsodyReport?
    @State private var errorMessage: String?

    private var activeCard: DeckCard? {
        guard !bundle.cards.isEmpty else { return nil }
        return bundle.cards[currentIndex % bundle.cards.count]
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let card = activeCard {
                    cardHeader(card)
                    recorderControls(card)

                    if let errorMessage {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }

                    if let prosody, let mode = bundle.pack.prosodyMode {
                        ProsodyCard(
                            report: prosody,
                            mode: mode,
                            wordsMissed: (outcome?.assessment.overallScore ?? 100) < 50
                        )
                    }

                    if let outcome {
                        assessmentResults(outcome)
                    }

                    QuotaMeterView(
                        usedMinutes: deps.quotaTracker.usedMinutes(),
                        capMinutes: deps.quotaTracker.monthlyCapMinutes
                    )
                } else {
                    ContentUnavailableView("Empty Deck", systemImage: "tray")
                }
            }
            .padding()
        }
        .navigationTitle("Speaking Drill")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Next Card") {
                    advanceCard()
                }
                .disabled(bundle.cards.count <= 1 || isAssessing)
            }
        }
    }

    private func cardHeader(_ card: DeckCard) -> some View {
        VStack(spacing: 8) {
            Text(bundle.pack.displayName)
                .font(.caption.bold())
                .foregroundStyle(.secondary)
            Text(card.prompt)
                .font(.largeTitle.bold())
                .multilineTextAlignment(.center)
            if let romanization = card.romanization {
                Text(romanization)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
            Text(card.translation)
                .font(.headline)
                .foregroundStyle(.blue)
            if let hint = card.hint {
                Text(hint)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 4)
            }
            Button {
                deps.prosodyCoach.referenceVoice.speak(card.prompt, locale: bundle.pack.id)
            } label: {
                Label("Hear It", systemImage: "speaker.wave.2.fill")
            }
            .buttonStyle(.bordered)
            .disabled(deps.recorder.isRecording)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
    }

    private func recorderControls(_ card: DeckCard) -> some View {
        VStack(spacing: 12) {
            Button {
                Task {
                    if deps.recorder.isRecording {
                        deps.recorder.stopRecording()
                    } else {
                        outcome = nil
                        prosody = nil
                        errorMessage = nil
                        deps.prosodyCoach.referenceVoice.stop()
                        await deps.recorder.startRecording()
                        if let recorderError = deps.recorder.lastError {
                            errorMessage = recorderError
                        }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: deps.recorder.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                        .font(.title2)
                    Text(
                        deps.recorder.isRecording
                            ? String(format: "Stop (%.1fs / 30s)", deps.recorder.elapsedSeconds)
                            : "Record Audio (16kHz WAV)"
                    )
                    .font(.headline)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(deps.recorder.isRecording ? .red : .blue)
            .disabled(isAssessing)

            HStack(spacing: 12) {
                Button {
                    Task { await runTier1(card: card) }
                } label: {
                    VStack(spacing: 2) {
                        Text("Check On-Device")
                            .font(.subheadline.weight(.semibold))
                        Text("Tier 1 • Unlimited")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .disabled(deps.recorder.lastRecordingURL == nil || deps.recorder.isRecording || isAssessing)

                Button {
                    Task { await runTier2(card: card) }
                } label: {
                    VStack(spacing: 2) {
                        Text("Score Pronunciation")
                            .font(.subheadline.weight(.semibold))
                        Text(deps.isAzureConfigured ? "Tier 2 • Azure" : "Fallback → Tier 1")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.indigo)
                .disabled(deps.recorder.lastRecordingURL == nil || deps.recorder.isRecording || isAssessing)
            }

            if isAssessing {
                ProgressView("Analyzing audio…")
                    .font(.caption)
            }
        }
    }

    private func assessmentResults(_ outcome: LadderOutcome) -> some View {
        let result = outcome.assessment
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(result.tier.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.12), in: Capsule())
                Spacer()
                Text(String(format: "%.1fs", result.durationSeconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                ScoreBadgeView(label: "Overall", score: result.overallScore)
                ScoreBadgeView(label: "Accuracy", score: result.accuracyScore)
                if let fluency = result.fluencyScore {
                    ScoreBadgeView(label: "Fluency", score: fluency)
                }
                if let prosody = result.prosodyScore {
                    ScoreBadgeView(label: "Prosody", score: prosody)
                }
            }

            if !result.recognizedText.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Heard:")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Text(result.recognizedText)
                        .font(.body)
                }
            }

            if let notice = result.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !result.words.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Word & Phoneme Breakdown")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    ForEach(result.words) { word in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(word.word)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text("\(Int(word.accuracyScore.rounded()))/100")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(word.accuracyScore < deps.coachThreshold ? .red : .green)
                            }
                            if !word.phonemes.isEmpty {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(word.phonemes) { ph in
                                            Text("/\(ph.symbol)/ \(Int(ph.accuracyScore.rounded()))")
                                                .font(.caption2.monospacedDigit())
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(
                                                    (ph.accuracyScore < deps.coachThreshold ? Color.red : Color.green).opacity(0.14),
                                                    in: Capsule()
                                                )
                                        }
                                    }
                                }
                            }
                        }
                        .padding(8)
                        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }

            if let feedback = outcome.coachFeedback {
                CoachFeedbackCard(feedback: feedback)
            } else if let coachNotice = outcome.coachNotice {
                Label(coachNotice, systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.background, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    private func runTier1(card: DeckCard) async {
        guard let url = deps.recorder.lastRecordingURL else { return }
        isAssessing = true
        errorMessage = nil
        defer { isAssessing = false }

        // Pitch analysis is free and local, so it still helps when word recognition fails.
        let melody = await deps.prosodyCoach.assess(audioURL: url, card: card, pack: bundle.pack)
        prosody = melody

        do {
            let result = try await deps.ladder.runTier1Check(
                audioURL: url,
                referenceText: card.prompt,
                pack: bundle.pack,
                durationSeconds: deps.recorder.lastDurationSeconds
            )
            outcome = result
            deps.adaptiveStore.recordPronunciation(pack: bundle.pack, card: card, result: result.assessment, prosody: melody)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func runTier2(card: DeckCard) async {
        guard let url = deps.recorder.lastRecordingURL else { return }
        isAssessing = true
        errorMessage = nil
        defer { isAssessing = false }

        // Pitch analysis is free and local, so it still helps when word recognition fails.
        let melody = await deps.prosodyCoach.assess(audioURL: url, card: card, pack: bundle.pack)
        prosody = melody

        do {
            let result = try await deps.ladder.runTier2Diagnostic(
                audioURL: url,
                referenceText: card.prompt,
                pack: bundle.pack,
                durationSeconds: deps.recorder.lastDurationSeconds,
                coachThreshold: deps.coachThreshold
            )
            outcome = result
            deps.adaptiveStore.recordPronunciation(pack: bundle.pack, card: card, result: result.assessment, prosody: melody)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func advanceCard() {
        currentIndex = (currentIndex + 1) % max(1, bundle.cards.count)
        outcome = nil
        prosody = nil
        errorMessage = nil
        deps.prosodyCoach.referenceVoice.stop()
        deps.recorder.clearRecording()
    }
}
