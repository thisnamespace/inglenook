import CoreText
import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

// Enjoying a story: played, with its pictures one after another and the words read out, and as pages to print or save.
// Playing starts on a tap and stops at a tap, or at "stop" in a hands-free conversation. Printing and saving are the
// person's own tap, each time after a warning that it then leaves Inglenook's lock. Inglenook writes no file itself:
// iOS's own sheet saves it where the person chooses.

// MARK: Playing

/// Reads a story's moments out in turn, and says which one is being read.
@MainActor
@Observable
final class StoryPlayer {
    private(set) var index = 0
    private(set) var isReading = false
    @ObservationIgnored private var lines: [String] = []
    @ObservationIgnored private var voice: VoiceSettings = .automatic

    func set(_ lines: [String], voice: VoiceSettings) {
        self.lines = lines
        self.voice = voice
        index = min(index, max(lines.count - 1, 0))
    }

    /// Reads on from where it is, or from the start once it has all been read.
    func play(from start: Int? = nil) {
        index = start ?? index
        guard lines.indices.contains(index) else { return }
        isReading = true
        AnswerSpeaker.shared.speak(lines[index], voice: voice, plainly: true)
        AnswerSpeaker.shared.afterwards = { [weak self] in self?.next() }
    }

    /// The words of the next one, once those before have been said. One story is one turn of a hands-free conversation.
    private func next() -> (words: String, voice: VoiceSettings)? {
        guard isReading, lines.indices.contains(index + 1) else {
            isReading = false
            return nil
        }
        index += 1
        AnswerSpeaker.shared.afterwards = { [weak self] in self?.next() }
        return (words: lines[index], voice: voice)
    }

    /// One on or back, by hand. It reads that one if it was reading.
    func step(_ by: Int) {
        guard lines.indices.contains(index + by) else { return }
        if isReading { play(from: index + by) } else { index += by }
    }

    func stop() {
        guard isReading else { return }
        isReading = false
        AnswerSpeaker.shared.stop()
    }

    /// The voice went quiet. Between two moments there is more to say, so only a stop leaves nothing being said.
    func voiceWentQuiet() {
        if isReading, AnswerSpeaker.shared.saying.isEmpty { isReading = false }
    }
}

struct StoryPlayView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    let storyID: FamilyStory.ID
    var startsByItself = true
    @State private var player = StoryPlayer()

    var body: some View {
        let parts = model.mayKeepStories ? model.vault.stories.partsToPlay(of: storyID) : []
        let moments = parts.flatMap(\.moments)
        let moment = moments.indices.contains(player.index) ? moments[player.index] : nil
        ScrollView {
            if let moment {
                VStack(alignment: .leading, spacing: 12) {
                    if let chapter = parts.first(where: { part in part.moments.contains { $0.id == moment.id } })?.name, !chapter.isEmpty {
                        Text(chapter).font(.headline).foregroundStyle(Brand.tileInk)
                    }
                    Text(StoryWords.when(moment.when, calendar: .current)).foregroundStyle(Brand.inkMuted)
                    if let picture = moment.picture { StoryPictureView(picture: picture, height: 420).frame(maxWidth: .infinity) }
                    if !moment.title.isEmpty { Text(moment.title).font(.title3.weight(.semibold)).foregroundStyle(Color.primary) }
                    if !moment.words.isEmpty { Text(moment.words).font(.title2).foregroundStyle(Color.primary) }
                    if let by = StoryWords.by(moment) { Text(by).foregroundStyle(Brand.inkMuted) }
                    if !moment.liked.isEmpty { Text(moment.liked).foregroundStyle(Color.primary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: 640, alignment: .leading)
                .padding(20)
                .frame(maxWidth: .infinity)
                .id(moment.id)
                .accessibilityElement(children: .combine)
            } else {
                EmptyState(title: "Nothing to play", systemImage: "book.pages", message: "Add a moment, and it can be read out here.")
                    .padding(20)
            }
        }
        .safeAreaInset(edge: .bottom) { if !moments.isEmpty { controls(count: moments.count) } }
        .background(Brand.page.ignoresSafeArea())
        .pushedTitle(model.vault.stories.story(storyID)?.title ?? "Story")
        .onAppear {
            player.set(moments.map { StoryWords.aloud($0, calendar: .current) }, voice: model.vault.voice)
            // With VoiceOver on, two voices would talk at once, so it waits to be asked.
            if startsByItself, !voiceOver { player.play() }
        }
        .onDisappear { player.stop() }
        .onChange(of: VoicePresence.shared.speaking) { _, speaking in if !speaking { player.voiceWentQuiet() } }
        #if os(iOS)
        .onChange(of: player.isReading, initial: true) { _, reading in
            if reading { ScreenAwake.hold(.story) } else { ScreenAwake.release(.story) }
        }
        .onDisappear { ScreenAwake.release(.story) }
        #endif
    }

    private func controls(count: Int) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { player.step(-1) } label: { Text("Back").frame(maxWidth: .infinity, minHeight: 32) }
                .disabled(player.index == 0)
            Button { if player.isReading { player.stop() } else { player.play(from: player.index == count - 1 ? 0 : nil) } } label: {
                Text(player.isReading ? "Stop" : "Play").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("story-stop")
            Button { player.step(1) } label: { Text("Next").frame(maxWidth: .infinity, minHeight: 32) }
                .disabled(player.index >= count - 1)
        }
        .buttonStyle(.bordered)
        .padding(12)
        .background(Brand.page)
    }
}

// MARK: Printing and saving

/// A made file for iOS's own save sheet, so Inglenook writes it nowhere itself.
struct StoryFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf, .html] }
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// A story on paper, or as a file that needs no app: which pictures go in it, then a warning, then where it goes.
struct StoryLeaveView: View {
    private enum Way { case paper, pdf, page }

    @Environment(AppModel.self) private var model
    let storyID: FamilyStory.ID
    @State private var leftOut: Set<StoryMoment.ID> = []
    @State private var asking: Way?
    @State private var isWorking = false
    @State private var file: StoryFile?
    @State private var kind: UTType = .pdf
    @State private var saving = false
    @State private var result: (words: String, worked: Bool)?

    var body: some View {
        let story = model.mayKeepStories ? model.vault.stories.story(storyID) : nil
        let parts = story == nil ? [] : model.vault.stories.partsToLeave(of: storyID)
        let pictured = parts.flatMap(\.moments).filter { $0.picture?.mayLeave == true }
        List {
            if !pictured.isEmpty {
                Section {
                    ForEach(pictured) { moment in
                        Toggle(isOn: Binding(get: { !leftOut.contains(moment.id) },
                                             set: { on in if on { leftOut.remove(moment.id) } else { leftOut.insert(moment.id) } })) {
                            VStack(alignment: .leading, spacing: 4) {
                                if let picture = moment.picture { StoryPictureView(picture: picture, height: 80) }
                                Text(StoryWords.when(moment.when, calendar: .current))
                            }
                        }
                    }
                } header: {
                    SectionHeader("Pictures to put in it")
                } footer: {
                    FooterText("Drawn again for this, with nothing of where they were taken. One that isn't on this device is left out, and the words stay.")
                }
                .lookRows()
            }
            Section {
                #if os(iOS)
                Button("Print it", systemImage: "printer") { asking = .paper }
                #endif
                Button("Save as a PDF", systemImage: "doc.richtext") { asking = .pdf }
                Button("Save as a web page", systemImage: "globe") { asking = .page }
                    .accessibilityIdentifier("story-save-page")
                if isWorking { NoticeRow("Making it") }
                if let result { NoticeRow(result.words, kind: result.worked ? .done : .problem) }
            } footer: {
                FooterText("Either file opens without Inglenook, so it can be theirs one day. Anything marked Just me, or not to be brought up, is left out.")
            }
            .disabled(isWorking || parts.isEmpty)
            .lookRows()
        }
        .alert(StoryWords.leavesTitle, isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { way in
            Button("Cancel", role: .cancel) {}
            Button("Carry on") { Task { await make(way) } }
        } message: { _ in
            Text(StoryWords.leaves)
        }
        .fileExporter(isPresented: $saving, document: file, contentType: kind, defaultFilename: story?.title ?? "Story") { outcome in
            file = nil
            switch outcome {
            case .success: result = ("Saved where you chose.", true)
            case .failure(let error): result = ("It wasn't saved. \(error.localizedDescription)", false)
            }
        }
        .pushedTitle("Print or save it")
        .lookPage()
    }

    private func make(_ way: Way) async {
        guard let story = model.vault.stories.story(storyID) else { return }
        let parts = model.vault.stories.partsToLeave(of: storyID)
        isWorking = true
        result = nil
        defer { isWorking = false }
        let chosen = parts.flatMap(\.moments).filter { !leftOut.contains($0.id) }
        guard let pictures = await model.picturesToLeave(chosen) else { return }
        if way == .page {
            file = StoryFile(data: Data(StoryPage.html(title: story.title, parts: parts, pictures: pictures, calendar: .current).utf8))
            kind = .html
            saving = true
            return
        }
        guard let pages = StoryPaper.pdf(title: story.title, parts: parts, pictures: pictures, calendar: .current) else {
            result = ("Inglenook couldn't make the pages. Try again with fewer pictures.", false)
            return
        }
        #if os(iOS)
        if way == .paper {
            PlainPaper.print(pages: pages)
            return
        }
        #endif
        file = StoryFile(data: pages)
        kind = .pdf
        saving = true
    }
}

/// A story as A4 pages: the title, each chapter, and each moment with its day, its picture and its words. Drawn in memory.
enum StoryPaper {
    static func pdf(title: String, parts: [StoryBook.Part], pictures: [StoryMoment.ID: Data], calendar: Calendar) -> Data? {
        let made = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: made as CFMutableData), let context = CGContext(consumer: consumer, mediaBox: &page, nil) else { return nil }
        let pen = Pen(context, page: page)
        pen.write(title, size: 28, isBold: true, after: 20)
        for part in parts {
            if !part.name.isEmpty {
                pen.keepTogether(120)
                pen.write(part.name, size: 20, isBold: true, after: 10)
            }
            for moment in part.moments {
                let picture = pictures[moment.id].flatMap(image)
                pen.keepTogether(picture.map { pen.height(of: $0) + 60 } ?? 60)
                pen.write(StoryWords.when(moment.when, calendar: calendar), size: 10, after: 4)
                if let picture { pen.draw(picture) }
                if !moment.title.isEmpty { pen.write(moment.title, size: 13, isBold: true, after: 4) }
                if !moment.words.isEmpty { pen.write(moment.words, size: 13, after: 4) }
                if let by = StoryWords.by(moment) { pen.write(by, size: 10, after: 4) }
                if !moment.liked.isEmpty { pen.write(moment.liked, size: 11, after: 4) }
                pen.space(18)
            }
        }
        pen.finish()
        return made as Data
    }

    private static func image(_ jpeg: Data) -> CGImage? {
        guard let provider = CGDataProvider(data: jpeg as CFData) else { return nil }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// Writes down a page, and starts another when there is no more room. Core Text, so it is the same on a Mac.
    private final class Pen {
        private let context: CGContext
        private let page: CGRect
        private let margin: CGFloat = 56
        /// How far up the page the next thing goes, from the bottom.
        private var top: CGFloat = 0
        private var isOpen = false

        init(_ context: CGContext, page: CGRect) {
            self.context = context
            self.page = page
            newPage()
        }

        private var width: CGFloat { page.width - 2 * margin }
        private var room: CGFloat { top - margin }
        private var isFresh: Bool { top == page.height - margin }

        private func newPage() {
            if isOpen { context.endPDFPage() }
            context.beginPDFPage(nil)
            context.textMatrix = .identity
            isOpen = true
            top = page.height - margin
        }

        func finish() {
            if isOpen { context.endPDFPage() }
            isOpen = false
            context.closePDF()
        }

        func space(_ height: CGFloat) { if !isFresh { top -= height } }

        /// A new page unless this much fits, so a day isn't left at the foot of one without its words.
        func keepTogether(_ height: CGFloat) { if room < height, !isFresh { newPage() } }

        func height(of image: CGImage) -> CGFloat { size(of: image).height }

        private func size(of image: CGImage) -> CGSize {
            let scale = min(width / CGFloat(max(image.width, 1)), 320 / CGFloat(max(image.height, 1)))
            return CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        }

        func draw(_ image: CGImage) {
            let size = size(of: image)
            keepTogether(size.height)
            context.draw(image, in: CGRect(x: margin, y: top - size.height, width: size.width, height: size.height))
            top -= size.height + 8
        }

        func write(_ text: String, size: CGFloat, isBold: Bool = false, after: CGFloat) {
            let font = CTFontCreateWithName((isBold ? "Georgia-Bold" : "Georgia") as CFString, size, nil)
            let words = NSAttributedString(string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            let setter = CTFramesetterCreateWithAttributedString(words as CFAttributedString)
            var start = 0
            while start < words.length {
                if room < size * 1.6, !isFresh { newPage() }
                let box = CGRect(x: margin, y: margin, width: width, height: room)
                let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), CGPath(rect: box, transform: nil), nil)
                let shown = CTFrameGetVisibleStringRange(frame)
                guard shown.length > 0 else {
                    // Not even one line on an empty page: nothing more can be done with it.
                    if isFresh { break }
                    newPage()
                    continue
                }
                CTFrameDraw(frame, context)
                let used = CTFramesetterSuggestFrameSizeWithConstraints(setter, shown, nil, CGSize(width: width, height: room), nil)
                top -= ceil(used.height)
                start += shown.length
            }
            top -= after
        }
    }
}
