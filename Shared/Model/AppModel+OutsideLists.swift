import Foundation
import InglenookCore

// Meals and groceries, step 5b (docs/plans/meals.md, section 7): keeping the shopping list in step
// with a list outside Inglenook, so the family can add by voice. `ListBridge` in InglenookCore
// works out what to change; this carries it out. It runs only while Inglenook is unlocked, since
// the list is in the vault. Nothing here is a brain's doing: it is the user's own standing choice,
// made in Shopping list, Add by voice.
extension AppModel {
    /// What stands in the way of a Reminders list being kept in step, or nil.
    var remindersListProblem: String? {
        if !canWriteReminders { return "Set Reminders to Read and write in Settings, Connections, to keep a list in step." }
        if !sources.remindersAllowed { return "iOS hasn't given Inglenook access to your reminders. You can change this in the Settings app." }
        return nil
    }

    /// Connects, changes or disconnects an outside list, then brings it in step.
    func setOutsideList(_ kind: OutsideListKind, listID: String?, name: String, access: OutsideListAccess) async {
        setMeals { book in
            if let listID, !listID.isEmpty {
                book.setOutsideList(kind, listID: listID, name: name, access: access)
            } else {
                book.removeOutsideList(kind)
            }
        }
        outsideListNotes[kind.rawValue] = nil
        await refreshReminders()
        await syncOutsideLists()
    }

    /// Pulls new and ticked items from each outside list that is on, then pushes Inglenook's own.
    /// A list that can't be read is left alone and said so; Inglenook carries on with its own copy.
    func syncOutsideLists() async {
        guard state == .unlocked, !isUITest, !syncingOutsideLists else { return }
        syncingOutsideLists = true
        defer { syncingOutsideLists = false }
        for entry in vault.meals.outsideLists where entry.access != .off {
            switch entry.kind {
            case .reminders: await syncRemindersList(entry)
            case .homeAssistant: await syncHomeAssistantList(entry)
            }
        }
    }

    private func syncRemindersList(_ entry: OutsideList) async {
        let key = entry.kind.rawValue
        if let problem = remindersListProblem {
            outsideListNotes[key] = problem
            return
        }
        let open: [OutsideItem]
        do {
            open = try await sources.openListItems(listID: entry.listID)
        } catch {
            outsideListNotes[key] = "The \(entry.name) list couldn't be read, so nothing was changed. Pick the list again in Everyday, Shopping list, Add by voice."
            return
        }
        // The vault may have locked, or the list been changed, while Reminders was read.
        guard state == .unlocked, let current = vault.meals.outsideList(entry.kind), current.listID == entry.listID,
              current.access != .off else { return }
        let plan = ListBridge.plan(for: current, open: open, list: vault.meals.list)
        var failed = 0
        for id in plan.completeOutside {
            do { try sources.setReminder(id: id, done: true) } catch { failed += 1 }
        }
        var added: [UUID: String] = [:]
        for item in plan.addOutside {
            do { added[item.id] = try sources.addListItem(item.line, listID: current.listID) } catch { failed += 1 }
        }
        if !plan.isEmpty {
            setMeals { book in
                guard var link = book.outsideList(entry.kind) else { return }
                ListBridge.apply(plan, to: &link, list: &book.list, added: added)
                book.outsideLists.removeAll { $0.kind == entry.kind }
                book.outsideLists.append(link)
                book.outsideLists.sort { $0.kind.rawValue < $1.kind.rawValue }
            }
        }
        outsideListNotes[key] = failed == 0
            ? "In step with \(current.name) at \(Date().formatted(.dateTime.hour().minute()))."
            : "\(failed) \(failed == 1 ? "change" : "changes") couldn't be written to \(current.name). Inglenook will try again."
    }

    // MARK: Home Assistant (step 5c): a to-do list there, which is how Alexa's shopping list is reached

    /// True once Home Assistant is switched on with an address and a token.
    var homeAssistantReady: Bool {
        vault.policy.allows(.write, on: .homeAssistant) && HostName.host(of: vault.homeAssistantHost) != nil
            && !vault.homeAssistantToken.isEmpty
    }

    /// Saves the address and token and switches the Home Assistant source on, then asks it for its
    /// to-do lists as a check. Returns what to tell the user when that didn't work, or nil.
    func connectHomeAssistant(host: String, token: String) async -> String? {
        let host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard HostName.host(of: host) != nil else { return HomeAssistantError.badAddress.message }
        if let problem = HostName.problem(with: host) { return problem }
        guard !token.isEmpty || !vault.homeAssistantToken.isEmpty else { return HomeAssistantError.noToken.message }
        update { vault in
            vault.homeAssistantHost = host
            if !token.isEmpty { vault.homeAssistantToken = token }
        }
        var grant = vault.policy.grant(for: .homeAssistant)
        grant.access = .readWrite
        await setGrant(grant, for: .homeAssistant)
        do {
            _ = try await homeAssistantLists()
            return nil
        } catch {
            return homeAssistantProblem(error)
        }
    }

    /// Switches the source off and forgets the token and the list. Nothing in Home Assistant is touched.
    func disconnectHomeAssistant() async {
        setMeals { $0.removeOutsideList(.homeAssistant) }
        update { $0.homeAssistantToken = "" }
        outsideListNotes[OutsideListKind.homeAssistant.rawValue] = nil
        await setGrant(.off, for: .homeAssistant)
    }

    /// The to-do lists Home Assistant has, for the picker. Only their names are read from the reply.
    func homeAssistantLists() async throws -> [HomeAssistantList] {
        guard !isUITest else { return [] }
        var sent = 0
        let line = beginHomeAssistant("Asked Home Assistant for its to-do lists")
        let data: Data
        do {
            data = try await homeAssistant(HomeAssistantToDo.statesPath, body: nil, sent: &sent)
            finishHomeAssistant(line, .answered, bytes: sent)
        } catch {
            finishHomeAssistant(line, SendOutcome.of(error), bytes: sent)
            throw error
        }
        return try HomeAssistantToDo.lists(fromStates: data)
    }

    /// One call to the user's Home Assistant, through the network guard (rule 2). The guard allows
    /// that host only while the source is switched on.
    private func homeAssistant(_ path: String, body: Data?, sent: inout Int) async throws -> Data {
        guard !vault.homeAssistantToken.isEmpty else { throw HomeAssistantError.noToken }
        var request = URLRequest(url: try HomeAssistantToDo.url(host: vault.homeAssistantHost, path: path))
        request.timeoutInterval = 10
        request.setValue("Bearer \(vault.homeAssistantToken)", forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let result = try await GuardedHTTP.send(request, networkGuard: vault.networkGuard)
        sent += result.bytesSent
        return result.data
    }

    /// Lists what goes to Home Assistant in the Sent log before it goes: the address and why. Its
    /// id is for `finishHomeAssistant`, which adds how much went and how it ended.
    private func beginHomeAssistant(_ purpose: String) -> UUID? {
        guard let host = HostName.host(of: vault.homeAssistantHost) else { return nil }
        return beginSend(EgressRecord(host: host, purpose: purpose, sources: [.homeAssistant], bytesSent: 0))
    }

    private func finishHomeAssistant(_ line: UUID?, _ outcome: SendOutcome?, bytes: Int) {
        guard let line else { return }
        finishSend(line, outcome, bytesSent: bytes)
    }

    private func homeAssistantProblem(_ error: Error) -> String {
        if let known = error as? HomeAssistantError { return known.message }
        if let refused = error as? BrainError, case .provider(let status, _) = refused {
            return status == 401 || status == 403
                ? "Home Assistant refused the token. Make a new long-lived access token and try again."
                : "Home Assistant answered with an error (\(status))."
        }
        if error is NetworkGuardError { return "Home Assistant is switched off in Settings, Connections." }
        return "Home Assistant couldn't be reached. \(HostName.unreachable(vault.homeAssistantHost))"
    }

    private func syncHomeAssistantList(_ entry: OutsideList) async {
        let key = entry.kind.rawValue
        guard homeAssistantReady, HomeAssistantToDo.isList(entry.listID) else {
            outsideListNotes[key] = "Home Assistant isn't connected. Connect it in Everyday, Shopping list, Add by voice."
            return
        }
        var sent = 0
        let check = beginHomeAssistant("Checked \(entry.name) for new items")
        let open: [OutsideItem]
        do {
            let reply: Data
            do {
                reply = try await homeAssistant(HomeAssistantToDo.getItemsPath, body: HomeAssistantToDo.getItemsBody(entity: entry.listID), sent: &sent)
                finishHomeAssistant(check, .answered, bytes: sent)
            } catch {
                finishHomeAssistant(check, SendOutcome.of(error), bytes: sent)
                throw error
            }
            open = try HomeAssistantToDo.items(fromReply: reply, entity: entry.listID)
        } catch {
            // Nothing is changed on either side: Inglenook carries on with its own copy.
            outsideListNotes[key] = homeAssistantProblem(error) + " Nothing was changed."
            return
        }
        guard state == .unlocked, let current = vault.meals.outsideList(entry.kind), current.listID == entry.listID,
              current.access != .off else { return }
        let plan = ListBridge.plan(for: current, open: open, list: vault.meals.list)
        guard !plan.isEmpty else {
            outsideListNotes[key] = "In step with \(current.name) at \(Date().formatted(.dateTime.hour().minute()))."
            return
        }
        // The changes are a second line, before they go: they write to the user's list.
        sent = 0
        let tried = plan.completeOutside.count + plan.addOutside.count
        let write = tried == 0 ? nil : beginHomeAssistant("Kept the shopping list in step with \(entry.name)")
        var failed = 0
        for id in plan.completeOutside {
            do {
                _ = try await homeAssistant(HomeAssistantToDo.updateItemPath, body: HomeAssistantToDo.completeBody(entity: entry.listID, item: id), sent: &sent)
            } catch { failed += 1 }
        }
        var lines: [(id: UUID, text: String)] = []
        for item in plan.addOutside {
            do {
                _ = try await homeAssistant(HomeAssistantToDo.addItemPath, body: HomeAssistantToDo.addItemBody(entity: entry.listID, text: item.line), sent: &sent)
                lines.append((item.id, item.line))
            } catch { failed += 1 }
        }
        // Adding returns no id, so the list is read once more to learn which line is which.
        var added: [UUID: String] = [:]
        if !lines.isEmpty,
           let reply = try? await homeAssistant(HomeAssistantToDo.getItemsPath, body: HomeAssistantToDo.getItemsBody(entity: entry.listID), sent: &sent),
           let after = try? HomeAssistantToDo.items(fromReply: reply, entity: entry.listID) {
            added = HomeAssistantToDo.ids(forAdded: lines, before: open, after: after)
        }
        finishHomeAssistant(write, failed == tried ? .failed : .answered, bytes: sent)
        guard state == .unlocked else { return }
        // Inglenook's side is always carried out, so something said to Alexa is never lost to a failed write.
        setMeals { book in
            guard var link = book.outsideList(entry.kind), link.listID == entry.listID else { return }
            ListBridge.apply(plan, to: &link, list: &book.list, added: added)
            book.outsideLists.removeAll { $0.kind == entry.kind }
            book.outsideLists.append(link)
            book.outsideLists.sort { $0.kind.rawValue < $1.kind.rawValue }
        }
        outsideListNotes[key] = failed == 0
            ? "In step with \(current.name) at \(Date().formatted(.dateTime.hour().minute()))."
            : "\(failed) \(failed == 1 ? "change" : "changes") couldn't be written to \(current.name). Inglenook will try again."
    }
}
