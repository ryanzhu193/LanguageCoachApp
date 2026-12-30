import PencilKit
import SwiftUI

/// Reusable PencilKit handwriting canvas for script/character packs (e.g., Mandarin Hanzi, Japanese Kanji).
/// Automatically enabled whenever `LanguagePack.usesPencilCanvas` is `true`.
struct PencilCanvasView: View {
    @Binding var drawing: PKDrawing
    let guideCharacter: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Handwriting Canvas (PencilKit)", systemImage: "pencil.tip.crop.circle")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Clear", role: .destructive) {
                    drawing = PKDrawing()
                }
                .font(.caption.weight(.medium))
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(uiColor: .secondarySystemBackground))

                // Subtle rice-grid / practice crosshair guides for Hanzi & Kanji.
                PracticeGridOverlay()
                    .stroke(Color.secondary.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                    .clipShape(RoundedRectangle(cornerRadius: 14))

                if let guideCharacter, !guideCharacter.isEmpty {
                    Text(guideCharacter)
                        .font(.system(size: 110, weight: .ultraLight))
                        .foregroundStyle(Color.secondary.opacity(0.18))
                        .allowsHitTesting(false)
                }

                PKCanvasRepresentable(drawing: $drawing)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .frame(minHeight: 220)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
            )

            Text("Supports Apple Pencil on iPad and finger drawing on iPhone.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct PracticeGridOverlay: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct PKCanvasRepresentable: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.tool = PKInkingTool(.pen, color: .label, width: 6)
        canvas.drawing = drawing
        canvas.delegate = context.coordinator
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        if uiView.drawing != drawing {
            uiView.drawing = drawing
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(drawing: $drawing)
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        @Binding var drawing: PKDrawing

        init(drawing: Binding<PKDrawing>) {
            _drawing = drawing
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            drawing = canvasView.drawing
        }
    }
}
