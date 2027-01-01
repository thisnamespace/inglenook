import Foundation

// A source that asks with the person's own key can do nothing without one, so until there is one it is off: it isn't
// counted as on, no server is open to it, and its page says what it needs. Its switch is kept as it was left, so a key
// that is added again finds it as the person had it.

extension Vault {
    /// Whether this source can't work without a key and has none. A source with a part that needs no key isn't one:
    /// Food photos names foods on the device, and only Ask Claude under one needs a key.
    public func lacksKey(for id: ConnectorID) -> Bool {
        switch id {
        case .newStickers, .fridgePhotos, .askPictures, .placeSorting, .placeLogos: brainKey(for: .claude) == nil
        case .storyPictures: ownBrainKey(for: StoryPainting.company.kind) == nil
        case .webSearch: webSearch.kind.needsAPIKey && brainKey(for: webSearch.kind) == nil
        case .nationalRail: ways.railKey == nil
        default: false
        }
    }

    /// Whether a source is on, as every screen says it: switched on, with the key it needs.
    public func isOn(_ id: ConnectorID) -> Bool {
        guard policy.grant(for: id).access > .off, !lacksKey(for: id) else { return false }
        // Agreed to on its own screen as well.
        return id != .webSearch || webSearchOn
    }

    /// The grants as they stand, with a source that has no key off. What the network guard goes by.
    public var workingPolicy: AccessPolicy {
        var working = policy
        for id in policy.enabledConnectors where lacksKey(for: id) { working.set(.off, for: id) }
        return working
    }
}
