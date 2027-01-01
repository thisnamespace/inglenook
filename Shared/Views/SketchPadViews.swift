#if os(iOS)
import InglenookCore
import PencilKit
import SwiftUI
import UIKit

// "Draw it here": a sketchpad for a finger or Apple Pencil, on an iPad or an iPhone. Done makes a picture of what is
// drawn and seals it as a photo of a drawing is sealed (`sealStoryDrawing`). The strokes themselves aren't kept.

/// The canvas and what has been done on it. White paper, whether the phone is light or dark.
@MainActor @Observable
private final class SketchCanvas: NSObject, PKCanvasViewDelegate {
    struct Ink: Identifiable, Equatable {
        let name: String
        let colour: UIColor
        var id: String { name }
    }

    static let inks = [Ink(name: "Black", colour: .black), Ink(name: "Red", colour: UIColor(red: 0.8, green: 0.13, blue: 0.1, alpha: 1)),
                       Ink(name: "Yellow", colour: UIColor(red: 0.98, green: 0.76, blue: 0.08, alpha: 1)),
                       Ink(name: "Green", colour: UIColor(red: 0.13, green: 0.55, blue: 0.24, alpha: 1)),
                       Ink(name: "Blue", colour: UIColor(red: 0.08, green: 0.36, blue: 0.75, alpha: 1)),
                       Ink(name: "Brown", colour: UIColor(red: 0.48, green: 0.29, blue: 0.13, alpha: 1))]

    let view = PKCanvasView()
    var ink = SketchCanvas.inks[0] { didSet { isRubber = false; takeUpTool() } }
    var isThick = false { didSet { takeUpTool() } }
    var isRubber = false { didSet { takeUpTool() } }
    private(set) var hasStrokes = false
    /// How it was before each touch, for Undo.
    private var before: [PKDrawing] = []

    var canUndo: Bool { !before.isEmpty }

    override init() {
        super.init()
        view.drawingPolicy = .anyInput
        view.overrideUserInterfaceStyle = .light
        view.backgroundColor = .white
        view.isOpaque = true
        view.isScrollEnabled = false
        view.delegate = self
        view.isAccessibilityElement = true
        view.accessibilityLabel = "Drawing paper"
        view.accessibilityTraits = .allowsDirectInteraction
        view.accessibilityIdentifier = "sketch-paper"
        takeUpTool()
    }

    private func takeUpTool() {
        view.tool = isRubber ? PKEraserTool(.bitmap, width: isThick ? 48 : 24)
            : PKInkingTool(.pen, color: ink.colour, width: isThick ? 18 : 6)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) { before.append(canvasView.drawing) }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) { hasStrokes = !canvasView.drawing.strokes.isEmpty }

    func undo() {
        let now = view.drawing.dataRepresentation()
        while let last = before.popLast() {
            guard last.dataRepresentation() != now else { continue }
            view.drawing = last
            break
        }
        hasStrokes = !view.drawing.strokes.isEmpty
    }

    func startAgain() {
        view.drawing = PKDrawing()
        before = []
        hasStrokes = false
    }

    /// What is drawn, on white, no larger than what is kept. Nil with nothing drawn.
    func picture() -> CGImage? {
        guard !view.drawing.strokes.isEmpty else { return nil }
        // Turning an iPad makes the paper smaller than what was drawn on it, so that is taken in too.
        let area = CGRect(origin: .zero, size: view.bounds.size).union(view.drawing.bounds)
        guard area.width > 0, area.height > 0 else { return nil }
        let scale = CGFloat(SealedPicture.longestSide) / max(area.width, area.height)
        let size = CGSize(width: (area.width * scale).rounded(.down), height: (area.height * scale).rounded(.down))
        var drawn = UIImage()
        // As light, or dark ink would come out pale on the white.
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { drawn = view.drawing.image(from: area, scale: scale) }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            drawn.draw(in: CGRect(origin: .zero, size: size))
        }.cgImage
    }
}

private struct SketchPaper: UIViewRepresentable {
    let canvas: SketchCanvas

    func makeUIView(context: Context) -> PKCanvasView { canvas.view }

    func updateUIView(_ view: PKCanvasView, context: Context) {}
}

struct SketchPad: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Told the sealed picture's identifier, on Done, on Keep it and as Inglenook locks.
    let done: (ItemPicture.ID) -> Void
    @State private var canvas = SketchCanvas()
    @State private var saver = UUID()
    @State private var leaving = false
    @State private var confirmingStartAgain = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                SketchPaper(canvas: canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.3)).allowsHitTesting(false))
                    .frame(minHeight: 200)
                    .layoutPriority(1)
                if let problem { NoticeRow(problem, kind: .problem) }
                // At the largest text the buttons scroll, and the paper keeps its room.
                ViewThatFits(in: .vertical) {
                    controls
                    ScrollView { controls }
                }
            }
            .padding()
            .background(Brand.page.ignoresSafeArea())
            .navigationTitle("Draw it here")
            .navigationBarTitleDisplayMode(.inline)
            // A finger moving down the paper draws, and never puts the sheet away.
            .wayOut(.answer("Cancel"), holdsSwipe: true) { if canvas.hasStrokes { leaving = true } else { dismiss() } }
            .saveButton("Done", missing: nil, identifier: "sketch-done") { keep() }
            .alert("Keep this drawing?", isPresented: $leaving) {
                Button("Keep it") { keep() }
                Button("Leave it out", role: .destructive) { dismiss() }
                Button("Keep drawing", role: .cancel) {}
            }
        }
        .presentationSizing(.page)
        // As Inglenook locks, what is drawn is sealed, and the form under this keeps which picture it is.
        .onAppear { model.placeKeeper.joinSaver(saver) { seal() } }
        .onDisappear { model.placeKeeper.leaveSaver(saver) }
    }

    private var controls: some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))]) {
                ForEach(SketchCanvas.inks) { ink in
                    let isChosen = canvas.ink == ink && !canvas.isRubber
                    Button { canvas.ink = ink } label: {
                        Circle()
                            .fill(Color(uiColor: ink.colour))
                            .frame(width: 36, height: 36)
                            .padding(6)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: isChosen ? 3 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(ink.name)
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))]) {
                tool("Thin", "lineweight", isChosen: !canvas.isThick) { canvas.isThick = false }
                tool("Thick", "lineweight", isChosen: canvas.isThick) { canvas.isThick = true }
                tool("Rubber", "eraser", isChosen: canvas.isRubber) { canvas.isRubber.toggle() }
                tool("Undo", "arrow.uturn.backward") { canvas.undo() }
                    .disabled(!canvas.canUndo)
                tool("Start again", "trash") { confirmingStartAgain = true }
                    .disabled(!canvas.hasStrokes)
                    .confirmationDialog("Start again?", isPresented: $confirmingStartAgain, titleVisibility: .visible) {
                        Button("Start again", role: .destructive) { canvas.startAgain() }
                    } message: {
                        Text("The paper is cleared.")
                    }
            }
        }
    }

    private func tool(_ title: String, _ symbol: String, isChosen: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: isChosen ? "checkmark" : symbol)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("sketch-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))")
    }

    /// Seals what is drawn. False when it couldn't be, and says so.
    @discardableResult
    private func seal() -> Bool {
        guard let picture = canvas.picture() else { return true }
        do {
            done(try model.sealStoryDrawing(picture))
            return true
        } catch {
            problem = error.localizedDescription
            return false
        }
    }

    private func keep() {
        if seal() { dismiss() }
    }
}
#endif
