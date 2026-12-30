#if DEBUG
import InglenookCore
import SwiftUI

/// Whether Apple's on-device AI is good enough to say how big a model a question needs (Michael, 30 Dec 2026). Runs the
/// invented questions in `SizeQuestion` through it on this device and shows how it did beside plain code. Debug builds
/// only: nothing leaves the device, nothing real is asked, and nothing is kept once the screen closes.
struct SizeCheckView: View {
    /// One question, and what came of it.
    private struct Asked: Identifiable {
        let question: SizeQuestion
        let one: SizeByDevice.Try
        var id: String { question.id }
    }

    @State private var tries: [Asked] = []
    @State private var running: Task<Void, Never>?

    private let questions = SizeQuestion.all

    var body: some View {
        List {
            Section {
                if OnDeviceBrain.isAvailable {
                    if running == nil {
                        Button(tries.isEmpty ? "Run \(questions.count) questions" : "Run them again", action: run)
                            .accessibilityIdentifier("size-check-run")
                    } else {
                        ThinkingRow(words: "\(tries.count) of \(questions.count)")
                        Button("Stop", action: stop)
                    }
                } else {
                    NoticeRow(OnDeviceBrain.unavailableReason, kind: .note)
                }
            } footer: {
                FooterText("Invented questions, asked of Apple's on-device AI one at a time. Nothing leaves this device and nothing is kept. Keep the screen on until it ends.")
            }
            .lookRows()
            plainCode
            if !tries.isEmpty {
                figures("Where plain code isn't sure", tries.filter { !Self.guess($0.question).isSure })
                figures("Every question", tries)
                wrong
            }
        }
        .lookPage()
        .navigationTitle("Check sizes")
        .onDisappear(perform: stop)
    }

    /// How plain code does on the same questions.
    private var plainCode: some View {
        let sizes = questions.map { (needs: $0.size, got: SizeChooser.size(Self.guess($0))) }
        let right = sizes.filter { $0.needs == $0.got }.count
        let small = sizes.filter { $0.got < $0.needs }.count
        let big = sizes.filter { $0.got > $0.needs }.count
        return Section {
            ValueRow("Right", value: "\(right) of \(sizes.count)")
            ValueRow("Too small", value: "\(small)")
            ValueRow("Too big", value: "\(big)")
            ValueRow("Not sure of", value: "\(questions.filter { !Self.guess($0).isSure }.count)")
        } header: {
            SectionHeader("Plain code")
        }
        .lookRows()
    }

    private func figures(_ title: String, _ asked: [Asked]) -> some View {
        let score = SizeByDevice.Score(asked.map { $0.one })
        func value(_ count: Int) -> String { "\(count), \(score.part(count)) in 100" }
        return Section {
            ValueRow("Asked", value: "\(score.asked)")
            ValueRow("Agreed", value: value(score.agreed))
            ValueRow("Too small", value: value(score.tooSmall))
            ValueRow("Too big", value: value(score.tooBig))
            ValueRow("Refused, or no label", value: value(score.refused))
            ValueRow("Over a second", value: value(score.late))
            ValueRow("Time, the middle one", value: Self.seconds(score.middleTime))
            ValueRow("Time, the longest", value: Self.seconds(score.longestTime))
            NoticeRow(score.isGoodEnough ? "Good enough to help choose." : "Not good enough to help choose.", kind: score.isGoodEnough ? .done : .warning)
        } header: {
            SectionHeader(title)
        } footer: {
            FooterText("Good enough is too small in under \(SizeByDevice.mostTooSmall) in 100, over a second in under \(SizeByDevice.mostLate) in 100, and right in \(SizeByDevice.leastRight) or more.")
        }
        .lookRows()
    }

    private var wrong: some View {
        let missed = tries.filter { $0.one.said != $0.one.needs }
        return Section {
            ForEach(missed) { item in
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.question.words)
                    Text("Needs \(item.one.needs.rawValue), said \(item.one.said?.rawValue ?? "nothing"). \(item.question.why).")
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
        } header: {
            SectionHeader("Where it differed")
        }
        .lookRows()
    }

    private static func guess(_ question: SizeQuestion) -> SizeGuess { SizeChooser.guess(SizeAsk(question.words)) }

    private static func seconds(_ time: Duration) -> String {
        let whole = Double(time.components.seconds) + Double(time.components.attoseconds) / 1e18
        return String(format: "%.2f seconds", whole)
    }

    private func run() {
        tries = []
        running = Task { @MainActor in
            let clock = ContinuousClock()
            for question in questions {
                let start = clock.now
                let said = try? await OnDeviceSizer.ask(question.words)
                guard !Task.isCancelled else { return }
                tries.append(Asked(question: question, one: SizeByDevice.Try(needs: question.size, said: said, took: clock.now - start)))
            }
            running = nil
        }
    }

    private func stop() {
        running?.cancel()
        running = nil
    }
}
#endif
