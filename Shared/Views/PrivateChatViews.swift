import InglenookCore
import SwiftUI

// A private chat on the screen (Michael, 30 Dec 2026): the way to start one, what it says before anything is asked, the
// bar that stays over it, and the line when it has ended. The words are `PrivateChatWords`, and what it does is
// `AppModel+PrivateChat.swift`.

/// The conversation's own menu: a private chat, or the way out of one. Nothing where no brain can answer, since there is
/// no conversation to have, or on a device that has no private chats (`Vault.offersPrivateChats`).
struct ConversationMenu: View {
    @Environment(AppModel.self) private var model

    private var thinking: Bool {
        model.exchanges.last.map { $0.result == nil && $0.error == nil } ?? false
    }

    var body: some View {
        if (model.brainAvailable && model.vault.offersPrivateChats) || model.privateChat != nil {
            Menu {
                if model.privateChat == nil {
                    Button { model.startPrivateChat() } label: {
                        Text("Start a private chat")
                        Text(PrivateChatWords.menu)
                        Image(systemName: "eye.slash")
                    }
                    .disabled(thinking)
                    .accessibilityIdentifier("private-start")
                } else {
                    Button("End private chat", systemImage: "xmark") { model.endPrivateChat() }
                }
            } label: {
                Label(model.privateChat == nil ? "More" : "Private chat", systemImage: "ellipsis.circle")
            }
            .accessibilityIdentifier("conversation-menu")
        }
    }
}

/// You, Private chats: what one is, and the way to start one.
struct PrivateChatsPage: View {
    @Environment(AppModel.self) private var model
    /// Shows the conversation, once there is one.
    let started: () -> Void

    var body: some View {
        Form {
            Section {
                Text(PrivateChatWords.goes)
                Text(PrivateChatWords.sentLog)
                Text(PrivateChatWords.changes)
            }
            .lookRows()
            Section {
                Button(model.privateChat == nil ? "Start a private chat" : "Back to the private chat") {
                    model.startPrivateChat()
                    started()
                }
                .accessibilityIdentifier("private-chat-start")
            } footer: {
                FooterText("Or say \u{201C}private chat\u{201D}.")
            }
            .lookRows()
        }
        .pushedTitle("Private chats")
        .lookPage()
    }
}

/// Puts the bar over a private chat, and says out loud for VoiceOver when one starts or ends.
struct PrivateChatMark: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                if model.privateChat != nil { PrivateChatBar() }
            }
            .onChange(of: model.privateChat?.id) { before, after in
                let words = after == nil ? model.privateEnded?.words : before == nil ? PrivateChatWords.now : PrivateChatWords.again
                if let words { AccessibilityNotification.Announcement(words).post() }
            }
    }
}

/// Always in sight in a private chat: a symbol and its name, who answers, who may still hold it, and End.
private struct PrivateChatBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest text sizes the bar keeps to a word and a symbol, so the thread has the screen. Who answers is
        // the first thing in the thread, under each answer, and in what VoiceOver says here.
        let isLarge = typeSize.isAccessibilitySize, line = model.privateBrainLine
        HStack(spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "eye.slash")
                    .font(.headline)
                    .foregroundStyle(Color.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isLarge ? "Private" : "Private chat")
                        .font(.headline)
                        .foregroundStyle(Color.primary)
                    if !isLarge {
                        Text(line)
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Private chat. \(line)")
            .accessibilityIdentifier("private-chat-bar")
            Spacer(minLength: 8)
            Button {
                model.endPrivateChat()
            } label: {
                if isLarge {
                    Image(systemName: "xmark").foregroundStyle(Color.primary)
                } else {
                    Text("End").foregroundStyle(Color.primary)
                }
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("End private chat")
            .accessibilityHint("Its words go, and nothing of it is saved")
            .accessibilityIdentifier("private-end")
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// What a private chat is, before anything is said, and still the first thing in it afterwards.
struct PrivateChatIntro: View {
    @Environment(AppModel.self) private var model

    private var lines: [String] {
        let start = model.exchanges.isEmpty ? [] : [PrivateChatWords.goes]
        let before = model.privateChat.flatMap { PrivateChatWords.before($0.before) }
        return start + [model.privateBrainLine, PrivateChatWords.sentLog, PrivateChatWords.changes] + [before].compactMap { $0 }
    }

    var body: some View {
        Section {
            if model.exchanges.isEmpty {
                EmptyState(title: PrivateChatWords.title, systemImage: "eye.slash", message: PrivateChatWords.goes)
                    .id("start")
            }
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .lookRows()
    }
}

/// How the last private chat ended, until it has been read or something else is asked.
struct PrivateEndedRow: View {
    /// Its name in the thread, to scroll to.
    static let top = "private-ended"
    @Environment(AppModel.self) private var model

    var body: some View {
        if let ended = model.privateEnded {
            Section {
                NoticeRow(ended.words, kind: .note)
                    .accessibilityIdentifier("private-ended")
                    .id(Self.top)
                Button("OK") { model.privateEnded = nil }
                    .accessibilityIdentifier("private-ended-ok")
            }
            .lookRows()
        }
    }
}

/// "Shall I keep it?", said to something in a private chat that would stay after it. A yes, said or typed, does the same.
struct PrivateKeepRows: View {
    @Environment(AppModel.self) private var model
    let turn: AppModel.Exchange.ID
    var disabled = false

    var body: some View {
        Button("Keep it") { Task { await model.keepFromPrivate(turn) } }
            .disabled(disabled)
            .accessibilityIdentifier("private-keep")
        Button("Leave it out") { model.leaveOut(turn, asked: "Leave it out") }
            .disabled(disabled)
            .accessibilityIdentifier("private-leave-out")
    }
}
