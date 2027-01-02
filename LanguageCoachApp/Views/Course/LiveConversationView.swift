import SwiftUI

/// A spoken conversation with the AI, its transcript, and the corrections afterwards.
struct LiveConversationView: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.scenePhase) private var scenePhase

    let scenario: LiveScenario
    let course: Course

    @State private var live = LiveConversationService()
    @State private var showsText = true
    @State private var promptIndex = 0
    @State private var hasSaved = false

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch live.phase {
                    case .idle: start
                    case .connecting: ProgressView("Connecting…").frame(maxWidth: .infinity)
                    case .listening, .speaking: conversation
                    case .ended: review
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                        if !live.turns.isEmpty { review } else { detailsSection }
                        WideButton(title: "Try again", action: begin)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding()
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .onChange(of: live.turns) {
                if live.isActive { withAnimation { scroller.scrollTo("end", anchor: .bottom) } }
            }
        }
        .safeAreaInset(edge: .bottom) { if live.phase == .listening || live.phase == .speaking { controls } }
        .navigationTitle(scenario.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear(perform: showSampleIfNeeded)
        .onDisappear { live.stop() }
        .onChange(of: scenePhase) { if scenePhase == .background { live.stop() } }
        .onChange(of: live.isActive) { if !live.isActive { save() } }
    }

    // MARK: - Before

    private var start: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(scenario.title).font(.title.bold())
            Text(scenario.subtitle).foregroundStyle(.secondary)
            if scenario.isMistakeTest {
                LessonCard {
                    Text("How it works").font(.headline)
                    Text("You'll see \(scenario.prompts.count) short sentences, one at a time. Read each exactly as written, wait for the answer, then tap Next. Some have a mistake on purpose, and the AI isn't told. At the end you'll see which ones it noticed.")
                }
            } else if !scenario.tasks.isEmpty {
                taskList
            }
            LessonCard {
                Label("Stuck? Ask for help in English, or say “Langsam, bitte”.", systemImage: "questionmark.bubble")
                Label("Headphones help it hear you clearly.", systemImage: "headphones")
                Label("Google receives your voice while you talk. On the free plan it may use it to improve its products, and people may review it. This app doesn't keep a recording.", systemImage: "hand.raised")
            }
            .font(.subheadline)
            if deps.isGeminiConfigured {
                WideButton(title: "Start talking", action: begin)
            } else {
                Text("This needs your free Gemini key. Add it in the Settings tab, then come back.").font(.headline)
            }
        }
    }

    private var taskList: some View {
        LessonCard {
            Text("Try to").font(.headline)
            ForEach(scenario.tasks, id: \.self) { Label($0.sentenceCased, systemImage: "circle") }
        }
    }

    // MARK: - During

    @ViewBuilder private var conversation: some View {
        if let hint = live.hint {
            Label(hint, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
        }
        if live.endingSoon {
            Label("Google will end this talk in a moment. You can start another one.", systemImage: "clock").foregroundStyle(.orange)
        }
        if scenario.isMistakeTest {
            LessonCard {
                Text("Read aloud, \(promptIndex + 1) of \(scenario.prompts.count)").font(.caption.bold()).foregroundStyle(.secondary)
                Text(scenario.prompts[promptIndex].text).font(.title.bold())
            }
        } else if !scenario.tasks.isEmpty {
            taskList
        }
        if showsText { transcript }
    }

    private var transcript: some View {
        ForEach(live.turns) { turn in
            Text(turn.text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.title3)
                .padding(12)
                .background(
                    turn.isLearner ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.15),
                    in: RoundedRectangle(cornerRadius: 14)
                )
                .frame(maxWidth: .infinity, alignment: turn.isLearner ? .trailing : .leading)
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            let isSpeaking = live.phase == .speaking
            SoundWave(color: isSpeaking ? .purple : .accentColor) { live.soundLevel }
            Label(
                isSpeaking ? "\(scenario.partner) is speaking" : live.isMuted ? "Microphone off" : "Listening to you",
                systemImage: isSpeaking ? "speaker.wave.2.fill" : live.isMuted ? "mic.slash" : "ear"
            )
            .font(.subheadline)
            .foregroundStyle(isSpeaking ? Color.purple : .primary)
            HStack {
                Button { live.isMuted.toggle() } label: {
                    Label(live.isMuted ? "Unmute" : "Mute", systemImage: live.isMuted ? "mic.slash.fill" : "mic.fill")
                }
                Button { showsText.toggle() } label: {
                    Label(showsText ? "Hide text" : "Show text", systemImage: "text.bubble")
                }
                if scenario.isMistakeTest && promptIndex + 1 < scenario.prompts.count {
                    Button("Next") { promptIndex += 1 }.buttonStyle(.borderedProminent)
                }
                Button("End", role: .destructive) { live.stop() }
            }
            .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity)
        .padding()
        .background(.bar)
    }

    // MARK: - After

    @ViewBuilder private var review: some View {
        if scenario.isMistakeTest {
            testReport
        } else {
            Text("What to remember").font(.title2.bold())
            if live.corrections.isEmpty {
                Text("The AI didn't note any mistakes. It can miss some.").foregroundStyle(.secondary)
            }
            // Three at most: more than that is hard to take in.
            ForEach(live.corrections.suffix(3)) { correctionCard($0) }
            if !live.corrections.isEmpty {
                Text("Sentences like these come back in your next lessons. These corrections are the AI's, and it can be wrong.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        DisclosureGroup("What was said") { transcript }
        if let model = live.modelInUse {
            Text("Voice model: \(model)").font(.caption).foregroundStyle(.secondary)
        }
        detailsSection
        if live.phase == .ended { WideButton(title: "Talk again", action: begin) }
    }

    /// For finding out what went wrong on a device we can't see.
    @ViewBuilder private var detailsSection: some View {
        if !live.details.isEmpty {
            DisclosureGroup("Problem with the voice?") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Copy these details and send them with your report. They don't contain your key or anything you said.")
                        .font(.footnote)
                    Button("Copy details", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = live.details.joined(separator: "\n")
                    }
                    .buttonStyle(.bordered)
                    Text(live.details.suffix(12).joined(separator: "\n")).font(.caption.monospaced())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func correctionCard(_ item: LiveCorrection) -> some View {
        LessonCard {
            Text(item.said).strikethrough().foregroundStyle(.secondary)
            Text(item.correct).font(.title3.bold())
            if !item.reason.isEmpty { Text(item.reason) }
        }
    }

    @ViewBuilder private var testReport: some View {
        // Sentences after the last one shown were never read, so they don't count.
        let report = MistakeTestReport(prompts: Array(scenario.prompts.prefix(promptIndex + 1)), corrections: live.corrections)
        Text("Noticed \(report.caught) of \(report.planted) mistakes").font(.title2.bold())
        Text(report.falseAlarms == 0 ? "It didn't correct anything that was right." : "It also corrected \(report.falseAlarms) that were right.")
        ForEach(Array(report.rows.enumerated()), id: \.offset) { _, row in
            let isGood = row.wasNoticed == (row.prompt.corrected != nil)
            LessonCard {
                Label {
                    Text(row.prompt.text).bold()
                } icon: {
                    Image(systemName: isGood ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(isGood ? .green : .orange)
                }
                if let corrected = row.prompt.corrected {
                    Text("Should be: \(corrected)")
                    Text(row.wasNoticed ? "Noticed" : "Missed").foregroundStyle(.secondary)
                } else {
                    Text(row.wasNoticed ? "This was right, but it was corrected" : "Right, and left alone").foregroundStyle(.secondary)
                }
            }
        }
        if !live.corrections.isEmpty {
            DisclosureGroup("Everything the AI noted") { ForEach(live.corrections) { correctionCard($0) } }
        }
    }

    // MARK: - Actions

    private func begin() {
        promptIndex = 0
        hasSaved = false
        live.start(scenario)
    }

    private func save() {
        guard !hasSaved, !scenario.isMistakeTest, !live.corrections.isEmpty else { return }
        hasSaved = true
        var progress = deps.adaptiveStore.courseProgress(for: course.packId)
        progress.bringBack(live.corrections, in: course)
        deps.adaptiveStore.saveCourseProgress(progress, for: course.packId)
    }

    private func showSampleIfNeeded() {
        #if DEBUG
        if let sample = ProcessInfo.processInfo.environment["SAMPLE_LIVE"], live.phase == .idle {
            live.showSample(ended: sample == "ended")
        }
        #endif
    }
}
