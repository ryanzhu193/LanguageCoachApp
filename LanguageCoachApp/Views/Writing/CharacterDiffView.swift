import SwiftUI

/// Displays a character-level diff for typing and dictation drills using styled AttributedString.
struct CharacterDiffView: View {
    let expected: String
    let actual: String

    private var segments: [DiffSegment] {
        CharacterDiffService.diff(expected: expected, actual: actual)
    }

    private var attributedDiff: AttributedString {
        var output = AttributedString()
        for segment in segments {
            var part = AttributedString(segment.character)
            switch segment.kind {
            case .equal:
                part.foregroundColor = .primary
            case .missing:
                part.foregroundColor = .green
                part.backgroundColor = Color.green.opacity(0.18)
                part.underlineStyle = .single
            case .extra:
                part.foregroundColor = .red
                part.backgroundColor = Color.red.opacity(0.18)
                part.strikethroughStyle = .single
            }
            output.append(part)
        }
        return output
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your answer compared")
                .font(.caption.bold())
                .foregroundStyle(.secondary)

            Text(attributedDiff)
                .font(.title3.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))

            HStack(spacing: 14) {
                Label("Should be there", systemImage: "underline")
                    .foregroundStyle(.green)
                Label("Shouldn't be there", systemImage: "strikethrough")
                    .foregroundStyle(.red)
            }
            .font(.caption2)
        }
    }
}
