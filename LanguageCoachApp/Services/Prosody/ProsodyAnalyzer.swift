import Foundation

/// Turns a recording into melody feedback. Runs entirely on the device: no key, no quota, no network.
public enum ProsodyAnalyzer {
    /// Beyond this many syllables, natural speech blurs neighbouring tones too much to judge each one.
    public static let maxToneSyllables = 4

    /// Returns nil when this card or language has nothing to check.
    public static func analyze(
        samples: [Float],
        sampleRate: Double,
        card: DeckCard,
        mode: ProsodyMode?,
        register: ToneClassifier.Register = .unknown,
        reference: ProsodyReport? = nil
    ) -> ProsodyReport? {
        switch mode {
        case .tones:
            let expected = PinyinTones.parse(card.romanization ?? "", hanzi: card.prompt)
            guard !expected.isEmpty, expected.count <= maxToneSyllables else { return nil }
            return prepared(samples, sampleRate, labels: expected.map(\.text)) { frames, spans, report in
                addTones(expected, frames, spans, register, reference, &report)
            }
        case .stress:
            let words = StressMarks.parse(card.syllables ?? "")
            guard words.reduce(0, { $0 + $1.syllables.count }) > 1 else { return nil }
            return prepared(samples, sampleRate, labels: words.flatMap(\.syllables)) { frames, spans, report in
                addStress(words, frames, spans, &report)
                addPace(frames, spans, reference, &report)
                if let melody = card.melody { addMelody(melody, frames, spans, &report) }
                report.target = reference?.curve ?? []
                doubtWhereReferenceFails(reference, &report)
            }
        case nil:
            return nil
        }
    }

    // MARK: - Shared steps

    private static func prepared(
        _ samples: [Float], _ sampleRate: Double, labels: [String],
        _ judge: ([ProsodyFrame], [SyllableSpan], inout ProsodyReport) -> Void
    ) -> ProsodyReport {
        var report = ProsodyReport()
        report.syllables = labels
        let frames = PitchTracker.track(samples: samples, sampleRate: sampleRate)
        guard let speech = SyllableSegmenter.speechRange(frames),
              let spans = SyllableSegmenter.segment(frames, count: labels.count) else {
            report.problem = "I couldn't hear every syllable. Say the whole phrase a little slower, close to the microphone."
            return report
        }
        let levels = frames.map(\.energy)
        let background = PitchTracker.percentile(levels, 0.05)
        let voice = PitchTracker.percentile(Array(levels[speech]), 0.75)
        // With hardly any silence in the clip, the quietest part is speech and says nothing about noise.
        if frames.count - speech.count > 20, voice - background < 12 {
            report.problem = "There's too much background noise to hear your pitch. Try again somewhere quieter."
            return report
        }
        report.spokenSeconds = Double(speech.count) * PitchTracker.hop
        report.curve = curve(frames, spans)
        judge(frames, spans, &report)
        return report
    }

    /// Pitch relative to the speaker's own middle, positioned by syllable.
    private static func curve(_ frames: [ProsodyFrame], _ spans: [SyllableSpan]) -> [PitchPoint] {
        let pitches = spans.flatMap { $0.range.compactMap { frames[$0].f0 } }.map(PitchTracker.semitones)
        let middle = PitchTracker.percentile(pitches, 0.5)
        var points: [PitchPoint] = []
        var segment = 0
        var wasVoiced = false
        for (k, span) in spans.enumerated() {
            for i in span.range {
                guard let f0 = frames[i].f0 else {
                    if wasVoiced { segment += 1 }
                    wasVoiced = false
                    continue
                }
                let x = Double(k) + (Double(i - span.range.lowerBound) + 0.5) / Double(span.range.count)
                points.append(PitchPoint(id: points.count, x: x, semitones: PitchTracker.semitones(f0) - middle, segment: segment))
                wasVoiced = true
            }
        }
        return points
    }

    /// If the model voice fails the same check, the check is the problem, not the learner.
    private static func doubtWhereReferenceFails(_ reference: ProsodyReport?, _ report: inout ProsodyReport) {
        guard let reference else { return }
        for i in report.checks.indices where report.checks[i].verdict == .retry {
            let model = reference.checks.first { $0.id == report.checks[i].id }
            if let model, model.verdict == .retry || model.verdict == .unclear {
                report.checks[i].verdict = .unclear
                report.checks[i].detail = "The app can't judge this reliably here: it misreads the model voice too. Listen and compare by ear."
            }
        }
    }

    // MARK: - Mandarin tones

    private static func addTones(
        _ expected: [PinyinTones.Syllable], _ frames: [ProsodyFrame], _ spans: [SyllableSpan],
        _ register: ToneClassifier.Register, _ reference: ProsodyReport?, _ report: inout ProsodyReport
    ) {
        let contours = spans.map { ToneContour(frames: frames, span: $0) }
        // Neutral syllables have no shape of their own, so they must not sway the estimate of the voice.
        let judged = expected.indices.filter { expected[$0].tone != .neutral && contours[$0] != nil }
        let result = ToneClassifier.classify(judged.compactMap { contours[$0] }, register: register)
        if !judged.isEmpty { report.voiceCenter = result.center }

        for (i, syllable) in expected.enumerated() {
            let title = "\(syllable.text) · \(syllable.tone.displayName)"
            let id = "tone-\(i)"
            if syllable.tone == .neutral {
                let long = i > 0 && spans[i].nucleus.count > spans[i - 1].nucleus.count
                    && spans[i].peak > spans[i - 1].peak - 3
                report.checks.append(ProsodyCheck(
                    id: id, title: title, verdict: long ? .close : .good,
                    detail: long ? "Make this syllable shorter and lighter than the one before it." : "Short and light, as it should be."
                ))
                continue
            }
            guard let position = judged.firstIndex(of: i) else {
                report.checks.append(ProsodyCheck(
                    id: id, title: title, verdict: .unclear,
                    detail: "Too little voice to measure. Hold the vowel a bit longer."
                ))
                continue
            }

            let odds = result.probabilities[position]
            let match = odds[syllable.tone] ?? 0
            let heard = odds.max { $0.value < $1.value }?.key ?? syllable.tone
            let isLast = i == expected.count - 1
            let tip = tip(for: syllable.tone, isLast: isLast)
            let verdict: ProsodyVerdict = match >= 0.6 ? .good : match >= 0.25 ? .close : .retry
            var detail: String
            switch verdict {
            case .good: detail = "Your pitch has the right shape."
            case .close: detail = "Nearly there. \(tip)"
            default: detail = "It sounded more like \(heard.displayName). \(tip)"
            }
            if syllable.tone != syllable.written {
                detail += " (Written as \(syllable.written.displayName), but it changes before the next syllable.)"
            }
            report.checks.append(ProsodyCheck(
                id: id, title: title, verdict: verdict, detail: detail, statKey: syllable.tone.statKey
            ))
        }
        report.target = targetCurve(expected)
        doubtWhereReferenceFails(reference, &report)
    }

    private static func tip(for tone: MandarinTone, isLast: Bool) -> String {
        switch tone {
        case .high: return "Start high and hold it level, like singing one long note."
        case .rising: return "Start in the middle and climb, like asking “huh?”"
        case .dipping:
            return isLast ? "Drop to the bottom of your voice first, then let it lift slightly."
                : "Go low and stay low. Don't rise before the next syllable."
        case .falling: return "Start high and drop fast, like a firm “No!”"
        case .neutral: return "Keep it short and light."
        }
    }

    /// Textbook tone shapes, drawn behind the learner's curve.
    private static func targetCurve(_ expected: [PinyinTones.Syllable]) -> [PitchPoint] {
        var points: [PitchPoint] = []
        for (k, syllable) in expected.enumerated() {
            let shape: [Double]
            switch syllable.tone {
            case .high: shape = [4, 4, 4, 4, 4]
            case .rising: shape = [-1, -1, 0, 2, 4]
            case .dipping: shape = k == expected.count - 1 ? [-2, -4, -6, -4, 0] : [-3, -4, -5, -5, -5]
            case .falling: shape = [5, 4, 1, -2, -5]
            case .neutral: shape = [-1, -1.5, -2]
            }
            for (i, value) in shape.enumerated() {
                let x = Double(k) + 0.2 + 0.7 * Double(i) / Double(shape.count - 1)
                points.append(PitchPoint(id: points.count, x: x, semitones: value, segment: k))
            }
        }
        return points
    }

    // MARK: - Stress, pace and sentence melody

    private static func addStress(
        _ words: [StressMarks.Word], _ frames: [ProsodyFrame], _ spans: [SyllableSpan], _ report: inout ProsodyReport
    ) {
        var start = 0
        for (index, word) in words.enumerated() {
            let part = Array(spans[start..<(start + word.syllables.count)])
            start += word.syllables.count
            guard word.syllables.count > 1, !word.stressed.isEmpty else { continue }

            let odds = StressDetector.probabilities(frames: frames, spans: part, phraseFinal: index == words.count - 1)
            let match = word.stressed.map { odds[$0] }.max() ?? 0
            let heard = odds.indices.max { odds[$0] < odds[$1] } ?? 0
            let wanted = word.syllables[word.stressed.min() ?? 0]
            let verdict: ProsodyVerdict
            let detail: String
            if word.stressed.contains(heard) {
                verdict = .good
                detail = "“\(word.syllables[heard])” stands out, as it should."
            } else if match < 0.2, odds[heard] > 0.5 {
                verdict = .retry
                detail = "The weight landed on “\(word.syllables[heard])”. Make “\(wanted)” longer and stronger, and shorten the rest."
            } else {
                verdict = .close
                detail = "Make “\(wanted)” stand out more: longer first, then a little louder."
            }
            report.checks.append(ProsodyCheck(
                id: "stress-\(index)", title: "Stress in “\(word.text)”", verdict: verdict, detail: detail, statKey: "word stress"
            ))
        }
    }

    private static func addPace(
        _ frames: [ProsodyFrame], _ spans: [SyllableSpan], _ reference: ProsodyReport?, _ report: inout ProsodyReport
    ) {
        guard spans.count >= 4, let first = spans.first, let last = spans.last else { return }
        let seconds = Double(last.range.upperBound - first.range.lowerBound) * PitchTracker.hop
        let loud = spans.map(\.peak).max() ?? 0

        var longestGap = 0, gap = 0
        for i in first.range.lowerBound..<last.range.upperBound {
            gap = frames[i].f0 == nil && frames[i].vowelEnergy < loud - 25 ? gap + 1 : 0
            longestGap = max(longestGap, gap)
        }

        let slow: Bool, fast: Bool
        if let model = reference?.spokenSeconds, model > 0 {
            slow = seconds > model * 1.6
            fast = seconds < model * 0.6
        } else {
            let rate = Double(spans.count) / seconds
            slow = rate < 2.2
            fast = rate > 8
        }

        let verdict: ProsodyVerdict
        let detail: String
        if longestGap > 30 {
            (verdict, detail) = (.close, "There's a pause in the middle. Link the words in one breath.")
        } else if slow {
            (verdict, detail) = (.close, "A bit slow. Keep the stressed syllables long and squeeze the others.")
        } else if fast {
            (verdict, detail) = (.close, "Very quick. Slow down so each stressed vowel gets its full length.")
        } else {
            (verdict, detail) = (.good, "Smooth, natural speed.")
        }
        report.checks.append(ProsodyCheck(id: "pace", title: "Pace", verdict: verdict, detail: detail))
    }

    private static func addMelody(
        _ expected: SentenceMelody, _ frames: [ProsodyFrame], _ spans: [SyllableSpan], _ report: inout ProsodyReport
    ) {
        let heard = finalMelody(frames, spans)
        let verdict: ProsodyVerdict = heard == nil ? .close : heard == expected ? .good : .retry
        let detail: String
        switch (verdict, expected) {
        case (.good, .falling): detail = "Your voice falls at the end, so it sounds finished."
        case (.good, .rising): detail = "Your voice rises at the end, so it sounds like a question."
        case (.retry, .falling): detail = "It rose like a question. Let your voice drop on the last word."
        case (.retry, .rising): detail = "It fell like a statement. Lift your voice on the last word."
        case (_, .falling): detail = "The end stayed level. Let your voice drop further on the last word."
        case (_, .rising): detail = "The end stayed level. Lift your voice more on the last word."
        }
        report.checks.append(ProsodyCheck(
            id: "melody", title: "Sentence melody", verdict: verdict, detail: detail, statKey: "sentence melody"
        ))
    }

    /// Compares where the voice ends with the lowest and highest points of the last two syllables.
    static func finalMelody(_ frames: [ProsodyFrame], _ spans: [SyllableSpan]) -> SentenceMelody? {
        let all = spans.flatMap { $0.range.compactMap { frames[$0].f0 } }.map(PitchTracker.semitones)
        let tail = spans.suffix(2).flatMap { $0.range.compactMap { frames[$0].f0 } }.map(PitchTracker.semitones)
        guard tail.count >= 10 else { return nil }
        let end = PitchTracker.percentile(Array(tail.suffix(5)), 0.5)
        let rise = end - PitchTracker.percentile(tail, 0.1)
        let fall = PitchTracker.percentile(tail, 0.9) - end
        let middle = PitchTracker.percentile(all, 0.5)
        if rise >= 3, rise > fall, end > middle { return .rising }
        if end < middle - 1 || (fall >= 2.5 && fall > rise) { return .falling }
        return nil
    }
}
