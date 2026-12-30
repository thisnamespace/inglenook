import Foundation
import InglenookCore

/// `shield-eval intent`: how often deciding whether to search chooses wrongly, with the phrases
/// alone and with Apple's on-device model, over scripts/shield/questions.txt.
func intentEval(path: String) async {
    guard let file = try? String(contentsOfFile: path, encoding: .utf8) else {
        print("Can't read \(path). Run from the repository's root.")
        return
    }
    struct Question { var text: String; var expected: String; var last: String? }
    let questions: [Question] = file.split(whereSeparator: \.isNewline).compactMap { line in
        let line = line.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count >= 2 else { return nil }
        return Question(text: parts[0], expected: parts[1], last: parts.count > 2 && !parts[2].isEmpty ? parts[2] : nil)
    }

    func label(_ intent: WebSearchIntent) -> String {
        switch intent {
        case .search: "web"
        case .followUp: "followup"
        case .maybe: "unsure"
        case .sameAgain: "unsure"
        // It asks what to look up, and searches for nothing.
        case .none, .whatWasSent, .unclear: "device"
        }
    }

    struct Tally {
        var wrongSearch = 0, missedSearch = 0, asked = 0, askedNeedlessly = 0, right = 0
        var examples: [String] = []
    }
    func score(_ q: Question, _ got: String, into tally: inout Tally) {
        let wantsWeb = q.expected == "web" || q.expected == "followup"
        switch (q.expected, got) {
        case _ where got == q.expected: tally.right += 1
        case ("either", _): tally.right += 1
        case ("web", "followup"), ("followup", "web"): tally.right += 1
        case (_, "unsure"):
            tally.asked += 1
            if !wantsWeb { tally.askedNeedlessly += 1 }
        case ("device", _):
            tally.wrongSearch += 1
            tally.examples.append("- \"\(q.text)\"\(q.last.map { " (after \"\($0)\")" } ?? ""): searched, should not have")
        default:
            tally.missedSearch += 1
            tally.examples.append("- \"\(q.text)\"\(q.last.map { " (after \"\($0)\")" } ?? ""): didn't search, should have")
        }
    }

    var phrases = Tally(), model = Tally()
    var failures = 0, decisive = 0, byModel = 0
    var eitherChoices: [String] = []
    var seconds: [Double] = []
    let step = ShieldOnDevice.need
    for q in questions {
        score(q, label(WebSearchIntent.read(q.text, lastSearch: q.last)), into: &phrases)
        guard let step else { continue }
        let start = Date()
        let counter = Failures()
        let used = Failures()
        let counted: @Sendable (String, String?) async throws -> WebSearchIntent.Need = { question, last in
            await used.add()
            do { return try await step(question, last) } catch { await counter.add(); throw error }
        }
        let intent = await WebSearchIntent.decide(q.text, lastSearch: q.last, model: counted)
        seconds.append(Date().timeIntervalSince(start))
        failures += await counter.count
        if await used.count > 0 { byModel += 1 }
        if q.expected == "either" { eitherChoices.append("- \"\(q.text)\": \(label(intent))") }
        if q.expected != "either" { decisive += 1 }
        score(q, label(intent), into: &model)
    }

    func block(_ name: String, _ t: Tally) -> [String] {
        [
            "| \(name) | \(t.right) | \(t.wrongSearch) | \(t.missedSearch) | \(t.asked) (\(t.askedNeedlessly) needlessly) |"
        ]
    }
    var report: [String] = ["# Deciding whether a question needs the web", "",
                            "Invented questions: \(questions.count), \(decisive) with one right answer. Run on \(ProcessInfo.processInfo.operatingSystemVersionString).", "",
                            "| Route | Right | Searched when it shouldn't | Didn't search when it should | Asked \"Shall I search the web?\" |",
                            "| --- | --- | --- | --- | --- |"]
    report += block("Phrases alone", phrases)
    if step != nil {
        report += block("Phrases, then Apple's on-device model", model)
        let sorted = seconds.sorted()
        report += ["", "The phrases settled \(questions.count - byModel) questions and the model decided \(byModel). The model failed on \(failures) and the phrases decided those. Median \(String(format: "%.1f", sorted.isEmpty ? 0 : sorted[sorted.count / 2])) seconds a question."]
    } else {
        report += ["", "Apple's on-device model isn't available on this Mac, so only the phrases were measured."]
    }
    report += ["", "## Fair either way: what the model chose", eitherChoices.isEmpty ? "None." : eitherChoices.joined(separator: "\n"),
               "", "## Wrong with the model", model.examples.isEmpty ? "None." : model.examples.joined(separator: "\n"),
               "", "## Wrong with the phrases alone", phrases.examples.isEmpty ? "None." : phrases.examples.joined(separator: "\n")]
    let text = report.joined(separator: "\n") + "\n"
    print(text)
    try? text.write(toFile: "scripts/shield/intent-report.md", atomically: true, encoding: .utf8)
}

actor Failures {
    var count = 0
    func add() { count += 1 }
}
