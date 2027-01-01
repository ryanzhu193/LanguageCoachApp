import SwiftUI

/// A scrolling page of grouped rows that looks like a grouped `List`.
///
/// Used instead of `List` for screens people come back to. On iPad, returning to a scrolled `List`
/// could leave SwiftUI measuring rows forever and freeze the app (seen in the iPad simulator, 2027-01-01).
struct GroupedPage<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) { content }
                .padding()
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
    }
}

struct GroupedSection<Content: View>: View {
    let title: String
    var footer: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title).font(.headline).foregroundStyle(.secondary).padding(.horizontal).accessibilityAddTraits(.isHeader)
            }
            // The one-point gaps between rows show the separator colour behind them.
            VStack(spacing: 1) { content }
                .background(Color(.separator))
                .clipShape(RoundedRectangle(cornerRadius: 20))
            if let footer {
                Text(footer).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            }
        }
    }
}

struct GroupedRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .labelStyle(RowLabelStyle())
            .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Color(.secondarySystemGroupedBackground))
    }
}

/// A row that opens another Practice screen.
struct GroupedLink<Content: View>: View {
    @Environment(\.isEnabled) private var isEnabled

    let route: PracticeRoute
    @ViewBuilder let content: Content

    var body: some View {
        NavigationLink(value: route) {
            GroupedRow {
                HStack {
                    content.opacity(isEnabled ? 1 : 0.5)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
    }
}

/// Keeps the text of every row lined up, whatever the width of its icon.
private struct RowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.icon.foregroundStyle(Color.accentColor).frame(width: 30)
            configuration.title
        }
    }
}

/// Unlike `.plain`, it leaves locked rows alone: fading the whole row would let the separator colour through.
private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.6 : 1)
    }
}
