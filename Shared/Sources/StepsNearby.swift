#if os(iOS)
import Foundation
import InglenookCore
import Network

// Steps together, straight from phone to phone (Michael's decision, 30 Dec 2026). Apple's Network framework finds the
// family's other phones nearby, on the same Wi-Fi or with none, and passes one sealed envelope each way. Thin on
// purpose: who is family, what is sealed and what is taken in are in `InglenookCore` (`NearbyTalk`, `StepsTogether`).
//
// This is the one connection Inglenook opens that doesn't go through `NetworkGuard`, since there is no host to guard:
// it is device to device (rule 1), only on the local link, never over mobile data. It is made only while Inglenook is
// open and unlocked and Steps together is switched on, which needs Family. The name it goes by is random, new each
// time, and says nothing of anyone. Each envelope sent is listed in the Sent log.

@MainActor
final class StepsNearby: StepsCarrier {
    static let shared = StepsNearby()

    nonisolated let name = "Nearby, device to device"
    /// Envelopes have come, for the app to open.
    var onArrival: (() -> Void)?
    /// One is on its way out, with its size, for the Sent log.
    var onSend: ((StepsLetter) -> Void)?
    /// iOS won't let Inglenook look nearby: Local Network is off for it in the Settings app.
    private(set) var isRefused = false

    private var identity: NearbyIdentity?
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var ownName = ""
    private var found: Set<NWEndpoint> = []
    private var lastCalled: [NWEndpoint: Date] = [:]
    private var calls: [UUID: Call] = [:]
    private var waiting: [UUID: StepsLetter] = [:]
    private var taken: Set<String> = []
    private var arrived: [StepsEnvelope] = []

    /// A phone is called again only after this, so one that isn't family isn't troubled.
    private static let between: TimeInterval = 20
    private static let mostCalls = 6
    private static let patience: TimeInterval = 15

    private final class Call {
        let connection: NWConnection
        var talk: NearbyTalk
        init(_ connection: NWConnection, _ talk: NearbyTalk) {
            self.connection = connection
            self.talk = talk
        }
    }

    private static var parameters: NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        parameters.acceptLocalOnly = true
        parameters.prohibitedInterfaceTypes = [.cellular]
        return parameters
    }

    // MARK: Starting and stopping

    /// Listens and looks, as this phone in this family. Does nothing more if it is already.
    func start(_ identity: NearbyIdentity) {
        self.identity = identity
        guard listener == nil else { return }
        ownName = String(UUID().uuidString.prefix(8))
        guard let listener = try? NWListener(using: Self.parameters) else { return }
        listener.service = NWListener.Service(name: ownName, type: NearbyTalk.serviceType)
        listener.newConnectionHandler = { [weak self] connection in
            MainActor.assumeIsolated { self?.open(connection) }
        }
        listener.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready: self?.isRefused = false
                case .waiting(let error): self?.note(error)
                case .failed: self?.stop()
                default: break
                }
            }
        }
        self.listener = listener
        listener.start(queue: .main)

        let browser = NWBrowser(for: .bonjour(type: NearbyTalk.serviceType, domain: nil), using: Self.parameters)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            MainActor.assumeIsolated { self?.saw(Set(results.map(\.endpoint))) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated { if case .waiting(let error) = state { self?.note(error) } }
        }
        self.browser = browser
        browser.start(queue: .main)
    }

    /// Everything goes: what was to be sent, what came and the keys. Called at a lock, on leaving Inglenook and when it
    /// is switched off.
    func stop() {
        listener?.cancel()
        browser?.cancel()
        for call in calls.values { call.connection.cancel() }
        listener = nil
        browser = nil
        identity = nil
        calls = [:]
        found = []
        lastCalled = [:]
        waiting = [:]
        taken = []
        arrived = []
    }

    private func note(_ error: NWError) {
        // kDNSServiceErr_PolicyDenied: the person said no to Local Network.
        if case .dns(let code) = error, code == -65_570 { isRefused = true }
    }

    // MARK: StepsCarrier

    func put(_ letters: [StepsLetter]) async throws -> Set<String> {
        for letter in letters { waiting[letter.to] = letter }
        callAll()
        return taken
    }

    func collect(_ mailboxes: Set<String>) async throws -> [StepsEnvelope] {
        let here = arrived.filter { mailboxes.contains($0.mailbox) }
        arrived = []
        return here
    }

    // MARK: Calling and answering

    private func saw(_ endpoints: Set<NWEndpoint>) {
        found = endpoints.filter { endpoint in
            if case .service(let name, _, _, _) = endpoint { return name != ownName }
            return false
        }
        callAll()
    }

    /// Calls each phone nearby while there is something to send. One with nothing to send waits to be called.
    private func callAll() {
        let now = Date()
        // Nothing goes after the midnight it ends at.
        waiting = waiting.filter { $0.value.envelope.until > now }
        guard !waiting.isEmpty else { return }
        for endpoint in found where calls.count < Self.mostCalls {
            if let last = lastCalled[endpoint], now.timeIntervalSince(last) < Self.between { continue }
            lastCalled[endpoint] = now
            open(NWConnection(to: endpoint, using: Self.parameters))
        }
    }

    private func open(_ connection: NWConnection) {
        guard let identity, calls.count < Self.mostCalls else { return connection.cancel() }
        let id = UUID()
        calls[id] = Call(connection, NearbyTalk(identity, letters: Array(waiting.values)))
        connection.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                switch state {
                case .ready:
                    self?.greet(id)
                case .failed, .cancelled: self?.calls[id] = nil
                default: break
                }
            }
        }
        connection.start(queue: .main)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.patience))
            self?.close(id)
        }
    }

    private func greet(_ id: UUID) {
        guard let call = calls[id] else { return }
        send(call.talk.hello, on: call.connection)
        read(id)
    }

    private func close(_ id: UUID) {
        calls[id]?.connection.cancel()
        calls[id] = nil
    }

    // MARK: Frames: four bytes of length, then the frame

    private func send(_ frame: Data, on connection: NWConnection) {
        let length = UInt32(frame.count)
        let head = Data([UInt8(truncatingIfNeeded: length >> 24), UInt8(truncatingIfNeeded: length >> 16),
                         UInt8(truncatingIfNeeded: length >> 8), UInt8(truncatingIfNeeded: length)])
        connection.send(content: head + frame, completion: .contentProcessed { _ in })
    }

    private func read(_ id: UUID) {
        guard let connection = calls[id]?.connection else { return }
        connection.receive(minimumIncompleteLength: 4, maximumLength: 4) { [weak self] head, _, _, _ in
            MainActor.assumeIsolated {
                guard let head, head.count == 4 else { self?.close(id); return }
                let length = head.reduce(0) { $0 << 8 | Int($1) }
                guard length > 0, length <= NearbyTalk.maxFrameBytes else { self?.close(id); return }
                connection.receive(minimumIncompleteLength: length, maximumLength: length) { [weak self] frame, _, _, _ in
                    MainActor.assumeIsolated {
                        guard let frame, frame.count == length else { self?.close(id); return }
                        self?.heard(frame, id)
                    }
                }
            }
        }
    }

    private func heard(_ frame: Data, _ id: UUID) {
        guard let call = calls[id], let turn = try? call.talk.receive(frame) else { return close(id) }
        for reply in turn.replies { send(reply, on: call.connection) }
        if let letter = turn.sent { onSend?(letter) }
        if let letter = turn.delivered {
            taken.insert(letter.envelope.mailbox)
            // Unless a newer one has taken its place meanwhile.
            if waiting[letter.to] == letter { waiting[letter.to] = nil }
        }
        if !turn.arrived.isEmpty {
            arrived += turn.arrived
            onArrival?()
        }
        guard turn.isDone else { return read(id) }
        // A moment for the last reply to be read before the line goes.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.close(id)
        }
    }
}
#endif
