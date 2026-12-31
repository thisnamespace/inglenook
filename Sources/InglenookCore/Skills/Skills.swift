import Foundation

/// When a skill runs. Kept as a flat struct so any brain can write it as JSON.
/// A brain may leave out the day or the time, or give one out of range: the skill then waits for
/// the family to choose them on its card, and can't be approved until they have.
public struct SkillSchedule: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case manual, daily, weekly }

    /// What the family still has to choose before the skill can be approved.
    public enum Need: Sendable, Hashable {
        /// A kind of schedule skills can't do, such as "monthly", as the brain wrote it.
        case unsupportedKind(String)
        case day
        case time
    }

    public var kind: Kind
    /// 1 = Sunday to 7 = Saturday, as in Foundation's Calendar.
    public var weekday: Int?
    /// 0 to 23.
    public var hour: Int?
    public var minute: Int?
    /// A kind a brain asked for that skills can't do, such as "monthly". While it is set, `kind` is
    /// only a placeholder and the family has to choose Manual, Daily or Weekly.
    public var unsupportedKind: String?

    public init(kind: Kind, weekday: Int? = nil, hour: Int? = nil, minute: Int? = nil, unsupportedKind: String? = nil) {
        self.kind = kind
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
        self.unsupportedKind = unsupportedKind
    }

    public static let manual = SkillSchedule(kind: .manual)

    /// A whole number written as a number or as text, such as 18, 18.0 or "18". Anything else is nil.
    private static func number(_ c: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? c.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? c.decodeIfPresent(Double.self, forKey: key), value.rounded() == value,
           abs(value) < 1_000_000 { return Int(value) }
        if let text = try? c.decodeIfPresent(String.self, forKey: key) {
            return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    enum CodingKeys: String, CodingKey { case kind, weekday, hour, minute, unsupportedKind }

    /// Lenient, so a schedule a brain got wrong still arrives as a skill that waits for a day or a
    /// time, rather than being dropped: an unknown kind is kept to be named on the card, and a
    /// number that isn't one is left out.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = (try? c.decodeIfPresent(String.self, forKey: .kind))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let known = Kind(rawValue: raw.lowercased()) {
            kind = known
            unsupportedKind = try? c.decodeIfPresent(String.self, forKey: .unsupportedKind)
        } else {
            kind = .manual
            unsupportedKind = raw.isEmpty ? "none" : String(raw.prefix(40))
        }
        // A brain may write 18 or "18" for an hour: both are read.
        weekday = Self.number(c, .weekday)
        hour = Self.number(c, .hour)
        minute = Self.number(c, .minute)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind, forKey: .kind)
        try c.encodeIfPresent(weekday, forKey: .weekday)
        try c.encodeIfPresent(hour, forKey: .hour)
        try c.encodeIfPresent(minute, forKey: .minute)
        try c.encodeIfPresent(unsupportedKind, forKey: .unsupportedKind)
    }

    /// What is still to be chosen. Empty means the schedule can run.
    public var needs: [Need] {
        if let unsupportedKind { return [.unsupportedKind(unsupportedKind)] }
        let timeIsReal = (0...23).contains(hour ?? -1) && (0...59).contains(minute ?? 0)
        switch kind {
        case .manual: return []
        case .daily: return timeIsReal ? [] : [.time]
        case .weekly:
            return ((1...7).contains(weekday ?? 0) ? [] : [.day]) + (timeIsReal ? [] : [.time])
        }
    }

    public var isValid: Bool { needs.isEmpty }

    /// The same schedule with anything out of range left blank, for the family to choose: weekday 0
    /// or hour 24 becomes no day or no time, rather than a skill that can never be approved.
    public var cleaned: SkillSchedule {
        var copy = self
        if let weekday, !(1...7).contains(weekday) { copy.weekday = nil }
        if !(0...23).contains(hour ?? 0) || !(0...59).contains(minute ?? 0) {
            copy.hour = nil
            copy.minute = nil
        }
        return copy
    }

    /// The same schedule on the day the skill's own words say. "Every Monday" is Monday, whatever day the brain filled in.
    /// Words that name no day, or more than one, leave it as it is.
    public func matching(_ words: String) -> SkillSchedule {
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let line = words.lowercased()
        func said(after lead: String) -> Set<Int> {
            Set(names.indices.filter { line.range(of: "\\b\(lead) \(names[$0])s?\\b", options: .regularExpression) != nil }.map { $0 + 1 })
        }
        let every = said(after: "(?:every|each)"), on = said(after: "on")
        var copy = self
        if every.count == 1 {
            // A daily skill that says "Every Monday" is a weekly one.
            if kind != .weekly, unsupportedKind == nil { copy.kind = .weekly }
            copy.weekday = every.first
        } else if every.isEmpty, kind == .weekly, on.count == 1 {
            copy.weekday = on.first
        }
        return copy
    }

    /// Whether the skill's words say it runs when this schedule doesn't: "Every Monday and Thursday", which no schedule
    /// here can keep, or "Every morning" on one that runs once a week. Read after `matching`, which puts one day right.
    public func disagrees(name: String, instruction: String) -> Bool {
        let words = (name + ". " + instruction).lowercased()
        if Self.daysSaid(in: words) > 1 { return true }
        if words.range(of: "\\b(?:every|each) (?:weekday|weekend)s?\\b", options: .regularExpression) != nil { return true }
        guard unsupportedKind == nil, kind != .manual else { return false }
        // Only how the instruction starts: "Every week, say what is on each day" is a weekly one.
        let said = [Self.often(in: name.lowercased(), lead: "\\b"), Self.often(in: instruction.lowercased(), lead: "^\\W*")]
        return said.contains { $0 != nil && $0 != kind }
    }

    /// How many days of the week the words say it runs on: "every Monday and Thursday", or "on Mondays and on Fridays".
    private static func daysSaid(in words: String) -> Int {
        let names = ["sun", "mon", "tues", "wednes", "thurs", "fri", "satur"]
        func days(after lead: String, ending: String) -> Int {
            let day = "(?:\(names.joined(separator: "|")))\(ending)"
            let pattern = "\\b\(lead) \(day)(?:(?:, \(day))*,? (?:and|or|&) (?:\(lead) )?\(day))?\\b"
            var found = Set<String>(), rest = Substring(words)
            while let match = rest.range(of: pattern, options: .regularExpression) {
                let said = rest[match]
                found.formUnion(names.filter { said.contains($0 + "day") })
                rest = rest[match.upperBound...]
            }
            return found.count
        }
        let every = days(after: "(?:every|each)", ending: "days?")
        return every > 0 ? every : days(after: "on", ending: "days")
    }

    private static func often(in words: String, lead: String) -> Kind? {
        func says(_ pattern: String) -> Bool { words.range(of: lead + "(?:" + pattern + ")\\b", options: .regularExpression) != nil }
        if says("daily|(?:every|each) (?:day|morning|afternoon|evening|night)") { return .daily }
        return says("weekly|(?:every|each) week") ? .weekly : nil
    }

    /// Whether it runs at the same moments as another.
    func isSame(as other: SkillSchedule) -> Bool {
        guard kind == other.kind, unsupportedKind == other.unsupportedKind else { return false }
        if kind == .manual { return true }
        return hour == other.hour && (minute ?? 0) == (other.minute ?? 0) && (kind != .weekly || weekday == other.weekday)
    }

    /// The same as another but for a day or a time it leaves out, which the other has.
    func saysLess(than other: SkillSchedule) -> Bool {
        guard kind == other.kind, unsupportedKind == nil, !isValid, other.isValid else { return false }
        return (hour == nil || hour == other.hour) && (weekday == nil || weekday == other.weekday)
    }

    /// What the card asks for, in a sentence. Nil when nothing is missing.
    public var needsSentence: String? {
        let needs = self.needs
        if case .unsupportedKind(let asked)? = needs.first {
            return asked == "none"
                ? "This skill didn't say when it runs. Choose Manual, Daily or Weekly."
                : "Skills can't run on a \"\(asked)\" schedule. Choose Manual, Daily or Weekly."
        }
        switch (needs.contains(.day), needs.contains(.time)) {
        case (true, true): return "Choose a day and a time, then approve."
        case (true, false): return "Choose a day, then approve."
        case (false, true): return "Choose a time, then approve."
        case (false, false): return nil
        }
    }

    /// The most recent moment at or before `now` when this schedule should have fired.
    public func lastFire(before now: Date, calendar: Calendar) -> Date? {
        guard isValid, kind != .manual, let hour else { return nil }
        var parts = DateComponents()
        parts.hour = hour
        parts.minute = minute ?? 0
        if kind == .weekly { parts.weekday = weekday }
        return calendar.nextDate(after: now, matching: parts, matchingPolicy: .nextTime, direction: .backward)
    }
}

/// A skill as the brain proposes it, before it has an id or a status.
public struct SkillDraft: Codable, Sendable, Hashable {
    public var name: String
    public var instruction: String
    public var tools: [String]
    public var schedule: SkillSchedule

    public init(name: String, instruction: String, tools: [String] = [], schedule: SkillSchedule = .manual) {
        self.name = name
        self.instruction = instruction
        self.tools = tools
        self.schedule = schedule
    }

    enum CodingKeys: String, CodingKey { case name, instruction, tools, schedule }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        instruction = try c.decode(String.self, forKey: .instruction)
        tools = try c.decodeIfPresent([String].self, forKey: .tools) ?? []
        schedule = try c.decodeIfPresent(SkillSchedule.self, forKey: .schedule) ?? .manual
    }

    /// Its name and instruction as a person reads them, with no action's id or identifier in them (`RawTags`).
    var withoutRawTags: SkillDraft {
        var copy = self
        copy.name = RawTags.removed(from: name)
        copy.instruction = RawTags.removed(from: instruction)
        return copy
    }

    /// Whether it names an action Inglenook doesn't have, among those it may use or in its words.
    var namesUnknownAction: Bool {
        tools.contains { ToolDescriptor.descriptor($0) == nil } || RawTags.namesUnknownAction(name + " " + instruction)
    }
}

/// A routine Inglenook has learnt. It is data, never code: an instruction to the brain,
/// the actions it may propose, and a schedule. Nothing runs until the user approves it.
public struct Skill: Codable, Sendable, Hashable, Identifiable {
    public enum Status: String, Codable, Sendable { case proposed, approved, paused }
    public enum Origin: String, Codable, Sendable { case user, brain }

    public var id: UUID
    public var draft: SkillDraft
    public var status: Status
    public var origin: Origin
    public var createdAt: Date
    public var lastRun: Date?

    public init(id: UUID = UUID(), draft: SkillDraft, status: Status = .proposed, origin: Origin, createdAt: Date = Date(), lastRun: Date? = nil) {
        self.id = id
        self.draft = draft
        self.status = status
        self.origin = origin
        self.createdAt = createdAt
        self.lastRun = lastRun
    }

    var withoutRawTags: Skill {
        var copy = self
        copy.draft = draft.withoutRawTags
        return copy
    }
}

/// What became of the skills a brain proposed: only one that is on the list is ever called proposed.
public struct SkillsProposed: Sendable, Equatable {
    /// New on the list, waiting for approval.
    public var added = 0
    /// Waiting already, and now saying something else.
    public var changed = 0
    /// Why each of the others went no further, for under the answer.
    public var notes: [String] = []

    public init() {}

    public var kept: Int { added + changed }

    /// The line under the answer. Nil when nothing on the list is different.
    public var line: String? {
        let new = added == 0 ? nil : "\(added) new skill\(added == 1 ? "" : "s") proposed."
        let put = changed == 0 ? nil : changed == 1 ? "A skill waiting for you was changed." : "\(changed) skills waiting for you were changed."
        let said = [new, put].compactMap { $0 }
        return said.isEmpty ? nil : said.joined(separator: " ") + " Review in Settings, AI, Skills."
    }

    mutating func note(_ words: String) {
        if !notes.contains(words) { notes.append(words) }
    }
}

public enum SkillBook {
    public static let maxSkills = 50
    /// A skill is a sentence or two and a handful of actions. Anything larger is refused, so a
    /// brain can't fill the vault or hide an instruction in a wall of text.
    public static let maxNameLength = 80
    public static let maxInstructionLength = 2000
    public static let maxTools = 20

    static func fits(_ draft: SkillDraft) -> Bool {
        draft.name.count <= maxNameLength && draft.instruction.count <= maxInstructionLength
            && draft.tools.count <= maxTools
    }

    /// Reasons a skill can't be approved under the current grants. Empty means it can.
    public static func problems(with draft: SkillDraft, policy: AccessPolicy) -> [String] {
        var problems: [String] = []
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("It has no name") }
        if draft.instruction.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("It has no instruction") }
        if let needs = draft.schedule.needsSentence { problems.append(needs) }
        if !fits(draft) { problems.append("It is too long") }
        for id in draft.tools {
            guard let tool = ToolDescriptor.descriptor(id) else {
                let problem = "It needs something Inglenook can't do"
                if !problems.contains(problem) { problems.append(problem) }
                continue
            }
            if !policy.allows(tool.effect, on: tool.connector) {
                let name = ConnectorManifest.manifest(for: tool.connector).name
                problems.append("It needs \(tool.effect == .write ? "write" : "read") access to \(name)")
            }
        }
        return problems
    }

    /// Adds brain drafts as proposals. A draft of a skill still waiting for approval takes its place, so asking
    /// again with a day or a time fixes the card, and one that says nothing new changes nothing. One like an
    /// approved or paused skill is left out, as is one that could never run: it names an action there isn't, or its words
    /// and its schedule disagree.
    @discardableResult
    public static func propose(_ drafts: [SkillDraft], into skills: inout [Skill], now: Date = Date()) -> SkillsProposed {
        var outcome = SkillsProposed(), left = 0
        // Put on the list by this same answer: one it wrote twice is one.
        var fresh: Set<Skill.ID> = []
        for written in drafts {
            guard !written.namesUnknownAction else { outcome.note(ProposalNotes.skillCantDo); continue }
            var draft = written.withoutRawTags
            guard fits(draft), !plain(draft.name).isEmpty, !plain(draft.instruction).isEmpty else { left += 1; continue }
            draft.schedule = draft.schedule.cleaned.matching(draft.name + ". " + draft.instruction)
            guard !draft.schedule.disagrees(name: draft.name, instruction: draft.instruction) else {
                outcome.note(ProposalNotes.skillDaysDisagree)
                continue
            }
            let proposal = Skill(draft: draft, status: .proposed, origin: .brain, createdAt: now)
            guard let index = skills.firstIndex(where: { isSame($0.draft, draft) }) else {
                guard skills.count < maxSkills else { left += 1; continue }
                skills.append(proposal)
                fresh.insert(proposal.id)
                outcome.added += 1
                continue
            }
            let there = skills[index]
            guard there.status == .proposed else { outcome.note(ProposalNotes.skillAlready(there.draft.name)); continue }
            guard !saysNothingNew(draft, beside: there.draft) else {
                if !fresh.contains(there.id) { outcome.note(ProposalNotes.skillWaiting(there.draft.name)) }
                continue
            }
            skills[index] = proposal
            if fresh.remove(there.id) == nil { outcome.changed += 1 }
            fresh.insert(proposal.id)
        }
        if let note = ProposalNotes.skillsNotKept(left) { outcome.note(note) }
        return outcome
    }

    /// The same skill: by its name, or by what it does and when.
    private static func isSame(_ one: SkillDraft, _ other: SkillDraft) -> Bool {
        plain(one.name) == plain(other.name)
            || (plain(one.instruction) == plain(other.instruction) && one.schedule.isSame(as: other.schedule))
    }

    /// Whether a draft leaves the one waiting as it is. A day or a time chosen on its card isn't lost to a draft without one.
    private static func saysNothingNew(_ draft: SkillDraft, beside waiting: SkillDraft) -> Bool {
        plain(draft.instruction) == plain(waiting.instruction) && Set(draft.tools) == Set(waiting.tools)
            && (draft.schedule.isSame(as: waiting.schedule) || draft.schedule.saysLess(than: waiting.schedule))
    }

    private static func plain(_ text: String) -> String {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }

    /// The family sets when a skill waiting for approval runs, on its card. Nothing runs until they
    /// tap Approve (rule 4), and an approved or paused skill's schedule is left alone.
    public static func reschedule(_ id: Skill.ID, to schedule: SkillSchedule, in skills: inout [Skill]) {
        guard let index = skills.firstIndex(where: { $0.id == id }), skills[index].status == .proposed else { return }
        skills[index].draft.schedule = schedule
    }

    /// Approves a skill waiting for the family's tap. Its runs count from now, so a time that
    /// passed while it waited doesn't make it run the moment it is approved.
    public static func approve(_ id: Skill.ID, now: Date, in skills: inout [Skill]) {
        guard let index = skills.firstIndex(where: { $0.id == id }), skills[index].status == .proposed else { return }
        skills[index].status = .approved
        skills[index].createdAt = now
    }

    /// Approved skills whose time has come since they last ran.
    public static func due(_ skills: [Skill], now: Date, calendar: Calendar) -> [Skill] {
        skills.filter { skill in
            guard skill.status == .approved,
                  let fire = skill.draft.schedule.lastFire(before: now, calendar: calendar) else { return false }
            guard let lastRun = skill.lastRun else { return fire >= skill.createdAt }
            return lastRun < fire
        }
    }
}

/// What a skill said the last time it ran on its schedule, or why it couldn't, for Today. Held in
/// memory only and gone when Inglenook locks: an answer can quote a calendar or a reminder, and the
/// vault keeps no copy of a source's contents (rule 6).
public struct SkillRunResult: Sendable, Equatable, Identifiable {
    public var skillID: Skill.ID
    public var name: String
    public var ran: Date
    /// The brain's answer, or a line saying it had none.
    public var answer: String?
    /// Why it couldn't run, such as no brain set up or the brain out of reach.
    public var problem: String?
    /// Where the question went, such as "Claude", for the boundary badge. Nil on this device.
    public var sentTo: String?

    public var id: Skill.ID { skillID }
    public var failed: Bool { problem != nil }

    public init(skillID: Skill.ID, name: String, ran: Date, answer: String? = nil, problem: String? = nil, sentTo: String? = nil) {
        self.skillID = skillID
        self.name = name
        self.ran = ran
        self.answer = answer
        self.problem = problem
        self.sentTo = sentTo
    }

    /// An answer. One with no words still says what happened, so a run is never shown as nothing.
    public static func answered(_ skill: Skill, reply: String, proposed: Int, sentTo: String?, at ran: Date) -> SkillRunResult {
        let words = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = !words.isEmpty ? words
            : proposed > 0 ? "Its changes are waiting for you." : "It ran, and had nothing to say."
        return SkillRunResult(skillID: skill.id, name: skill.draft.name, ran: ran, answer: answer, sentTo: sentTo)
    }

    public static func failed(_ skill: Skill, problem: String, at ran: Date) -> SkillRunResult {
        let words = problem.trimmingCharacters(in: .whitespacesAndNewlines)
        return SkillRunResult(skillID: skill.id, name: skill.draft.name, ran: ran,
                              problem: words.isEmpty ? "It couldn't run." : words)
    }
}

public enum SkillRuns {
    /// Today shows this many at most, the newest first.
    public static let maxShown = 5

    /// Keeps the newest result for each skill.
    public static func record(_ result: SkillRunResult, in results: inout [SkillRunResult]) {
        results.removeAll { $0.skillID == result.skillID }
        results.append(result)
    }

    /// What Today shows: only for skills still there and still running, the newest first.
    public static func shown(_ results: [SkillRunResult], skills: [Skill]) -> [SkillRunResult] {
        let running = Set(skills.filter { $0.status == .approved }.map(\.id))
        return Array(results.filter { running.contains($0.skillID) }
            .sorted { ($0.ran, $0.skillID.uuidString) > ($1.ran, $1.skillID.uuidString) }
            .prefix(maxShown))
    }
}

/// A fact Inglenook keeps, such as "Dad drives on Tuesdays". Listed in Settings, What Inglenook
/// knows, with where it came from, to edit or delete (rule 6).
public struct MemoryItem: Codable, Sendable, Hashable, Identifiable {
    public enum Origin: String, Codable, Sendable { case user, brain }
    /// A fact is one sentence. The limits apply to what a brain saves, so it can't fill the vault.
    public static let maxBrainTextLength = 500
    public static let maxBrainItems = 500

    /// The action a brain proposes to remember a fact.
    public static let saveTool = "memory.save"

    public var id: UUID
    public var text: String
    public var origin: Origin
    public var createdAt: Date
    /// Where a learned fact came from. Nil for facts you added, and for facts saved before this was kept.
    public var source: LearningSource?
    /// The brain or app that proposed it, such as "Claude (Anthropic)".
    public var learnedBy: String?
    /// True once you've changed a learned fact's words.
    public var edited: Bool

    public init(id: UUID = UUID(), text: String, origin: Origin, createdAt: Date = Date(),
                source: LearningSource? = nil, learnedBy: String? = nil, edited: Bool = false) {
        self.id = id
        self.text = text
        self.origin = origin
        self.createdAt = createdAt
        self.source = source
        self.learnedBy = learnedBy
        self.edited = edited
    }

    enum CodingKeys: String, CodingKey { case id, text, origin, createdAt, source, learnedBy, edited }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        text = try c.decode(String.self, forKey: .text)
        origin = try c.decode(Origin.self, forKey: .origin)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        source = try? c.decodeIfPresent(LearningSource.self, forKey: .source)
        learnedBy = try c.decodeIfPresent(String.self, forKey: .learnedBy)
        edited = try c.decodeIfPresent(Bool.self, forKey: .edited) ?? false
    }

    /// Where it came from, as Settings shows it: "Learned from a question in the conversation, by Claude (Anthropic)".
    public var provenance: String {
        switch origin {
        case .user:
            return "Added by you"
        case .brain:
            var line = "Learned"
            if let source { line += " from \(source.phrase)" }
            if let learnedBy, !learnedBy.isEmpty { line += ", by \(BrainKind.inSentence(learnedBy))" }
            return edited ? line + ". Edited by you" : line
        }
    }

    public var contextItem: ContextItem {
        ContextItem(id: id.uuidString, source: .memory, title: text)
    }
}
