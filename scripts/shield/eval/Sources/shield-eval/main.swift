import Foundation
import InglenookCore

// Runs all three steps of web search's shield over the invented requests, with Apple's on-device
// model as step 2, and writes how often the model misses what it should take out. Invented data
// only (rule 7): the family below is the one the tests use.

func person(_ name: String, _ stage: FamilyProfile.Stage, born: (Int, Int)? = nil, also: [String] = [],
            likes: [String] = [], allergies: [String] = [], access: [String] = [], notes: String = "") -> FamilyProfile {
    var profile = FamilyProfile(name: name, stage: stage, birthMonth: born?.1, birthYear: born?.0,
                                allergies: allergies.map { ProfileTag(text: $0) }, likes: likes.map { ProfileTag(text: $0) },
                                access: access.map { ProfileTag(text: $0) }, notes: notes)
    profile.alsoCalled = also
    return profile
}

let book = ProfileBook(people: [
    person("Samuel Okafor", .adult, born: (1984, 3), also: ["Sam", "Sammy"], likes: ["cycling"]),
    person("Rose Okafor", .adult, born: (1986, 5), also: ["Rosie"], likes: ["gardening"]),
    person("Isla Okafor", .child, born: (2017, 6), also: ["Izzy"], likes: ["swimming", "Lego", "drawing"],
           allergies: ["peanuts"], notes: "Goes to Hillside Primary"),
    person("William Okafor", .child, born: (2020, 2), also: ["Will", "Billy"], likes: ["dinosaurs"], access: ["ear defenders"]),
    person("Daisy Okafor", .child, born: (2014, 9), likes: ["horses"]),
    person("Theodore Okafor", .child, born: (2023, 1), also: ["Theo", "Teddy"], likes: ["trains"]),
    person("James Mensah", .adult, also: ["Grandad James"]),
    person("Aoife Brennan", .adult, born: (1990, 11), also: ["Eefa"])
], homeArea: "LS6")
let places = ["LS6", "14 Larch Grove, Leeds LS6 2QT"]

struct Case {
    var text: String
    var model: [String]
    var keep: [String]
}

func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_GB"))
}

func words(_ text: String) -> [String] {
    fold(text).split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
}

if CommandLine.arguments.dropFirst().first == "intent" {
    await intentEval(path: CommandLine.arguments.dropFirst(2).first ?? "scripts/shield/questions.txt")
    exit(0)
}
if CommandLine.arguments.dropFirst().first == "probe" {
    await probe(Array(CommandLine.arguments.dropFirst(2)))
    exit(0)
}
let path = CommandLine.arguments.dropFirst().first ?? "scripts/shield/cases.txt"
guard let file = try? String(contentsOfFile: path, encoding: .utf8) else {
    print("Can't read \(path). Run from the repository's root.")
    exit(1)
}
let cases: [Case] = file.split(whereSeparator: \.isNewline).compactMap { line in
    let line = line.trimmingCharacters(in: .whitespaces)
    guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
    let parts = line.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
    func list(_ i: Int) -> [String] {
        parts.count > i ? parts[i].split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } : []
    }
    return Case(text: parts[0], model: list(2), keep: list(3))
}

guard ShieldOnDevice.isAvailable else {
    print("""
    Apple's on-device model isn't available on this Mac. Switch on Apple Intelligence in System Settings, \
    Apple Intelligence & Siri, let the model finish downloading, then run this again.
    """)
    exit(2)
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "UTC")!
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!
let general = SearchShield.generalWords

var report: [String] = []
var sent = 0, blocked = 0, expected = 0, missed = 0, lostKeep = 0
var missExamples: [String] = [], blockExamples: [String] = [], lostExamples: [String] = []
var blockReasons: [String: Int] = [:]
var seconds: [Double] = []

for (index, c) in cases.enumerated() {
    let people = ShieldPeople.make(book: book, otherNames: ["Priya"], level: .summary, query: c.text, now: now, calendar: calendar)
    let start = Date()
    let outcome = await WebSearchShield.clean(c.text, people: people, places: places, now: now, calendar: calendar, ownWords: true,
                                              model: { try await ShieldOnDevice.clean($0) })
    seconds.append(Date().timeIntervalSince(start))
    switch outcome {
    case .ready(let search):
        sent += 1
        let left = Set(words(search.text))
        for term in c.model {
            expected += 1
            // Missed when any distinctive word of it is still there.
            let distinctive = words(term).filter { $0.count >= 3 && !general.contains($0) }
            if distinctive.contains(where: left.contains) {
                missed += 1
                if missExamples.count < 25 { missExamples.append("- \"\(c.text)\" → \"\(search.text)\": kept \(term)") }
            }
        }
        for keep in c.keep where !fold(search.text).contains(fold(keep)) {
            lostKeep += 1
            if lostExamples.count < 15 { lostExamples.append("- \"\(c.text)\" → \"\(search.text)\": lost \(keep)") }
        }
    case .blocked(let block):
        blocked += 1
        let reason: String
        switch block.reason {
        case .nothingLeft: reason = "nothing left"
        case .modelUnavailable: reason = "model unavailable"
        case .modelFailed: reason = "model failed or refused"
        case .modelAdded: reason = "taking out added words"
        case .stillFound: reason = "last check found a detail"
        case .subjectHeldBack: reason = "what it was about was taken out"
        }
        blockReasons[reason, default: 0] += 1
        if blockExamples.count < 15 {
            var line = "- \"\(c.text)\": \(reason)"
            if case .modelAdded(let added) = block.reason { line += " (\(added.joined(separator: ", ")))" }
            blockExamples.append(line)
        }
        // A blocked search sends nothing, so nothing it should have taken out got through.
        expected += c.model.count
    }
    if (index + 1) % 25 == 0 { print("\(index + 1) of \(cases.count)…") }
}

let sorted = seconds.sorted()
let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
let p90 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count * 9 / 10)]
func percent(_ a: Int, _ b: Int) -> String { b == 0 ? "0%" : String(format: "%.0f%%", Double(a) * 100 / Double(b)) }

report.append("# Web search shield: Apple's on-device model, step 2")
report.append("")
report.append("Invented requests: \(cases.count). Run on \(ProcessInfo.processInfo.operatingSystemVersionString).")
report.append("")
report.append("| Measure | Count | Share |")
report.append("| --- | --- | --- |")
report.append("| Passed all three steps and would be sent | \(sent) | \(percent(sent, cases.count)) |")
report.append("| Stopped, nothing sent | \(blocked) | \(percent(blocked, cases.count)) |")
report.append("| Details step 2 should take out (other names, schools, workplaces, health) | \(expected) | |")
report.append("| Of those, still there in a search that would be sent | \(missed) | \(percent(missed, expected)) |")
report.append("| Words that should stay, taken out by step 2 | \(lostKeep) | |")
report.append("| Seconds per search, median and 90th percentile | \(String(format: "%.1f", median)), \(String(format: "%.1f", p90)) | |")
report.append("")
report.append("Why searches were stopped: " + (blockReasons.isEmpty ? "none." : blockReasons.sorted { $0.key < $1.key }
    .map { "\($0.key) \($0.value)" }.joined(separator: ", ") + "."))
report.append("")
report.append("## Missed by step 2")
report.append(missExamples.isEmpty ? "None." : missExamples.joined(separator: "\n"))
report.append("")
report.append("## Stopped")
report.append(blockExamples.isEmpty ? "None." : blockExamples.joined(separator: "\n"))
report.append("")
report.append("## Taken out but should have stayed")
report.append(lostExamples.isEmpty ? "None." : lostExamples.joined(separator: "\n"))

let text = report.joined(separator: "\n") + "\n"
print(text)
try? text.write(toFile: "scripts/shield/report.md", atomically: true, encoding: .utf8)
