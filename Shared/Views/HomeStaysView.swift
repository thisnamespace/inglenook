import InglenookCore
import SwiftUI

/// Keeping a room warm while someone stays, beside the rooms (30 Dec 2026). A form, and one tap that confirms the sentence
/// saying all of it. It would say when someone is staying and when they aren't, so it is on this screen and nowhere else: no
/// notification, no Board, no widget, and no brain is told.
struct HomeStaysView: View {
    @Environment(AppModel.self) private var model
    @State private var roomID = ""
    @State private var from = Date()
    @State private var until = Calendar.current.date(byAdding: .day, value: 2, to: Date()) ?? Date()
    @State private var degrees = 19.0
    @State private var confirming: HomeStay?
    @State private var ending: HomeStay?

    var body: some View {
        let session = model.homeExtras
        Form {
            HomeExtrasStatus(isRead: session.stays != nil) { await model.readStays() }
            if let stays = session.stays {
                if !stays.stays.isEmpty { now(stays) }
                if stays.rooms.isEmpty {
                    Section {
                        EmptyState(title: "No rooms to warm", systemImage: "thermometer.medium",
                                   message: "Your home has no room with heating that this phone may set.")
                    }
                    .lookRows()
                } else {
                    form(stays)
                }
            }
        }
        .pushedTitle("Warm a room for a stay")
        .lookPage()
        .task { if session.stays == nil { await model.readStays() } }
        .refreshable { await model.readStays() }
        .confirmationDialog("End this now?", isPresented: Binding(get: { ending != nil }, set: { if !$0 { ending = nil } }),
                            titleVisibility: .visible, presenting: ending) { stay in
            Button("End it") { Task { await model.changeStay(.end(stay.room), said: "Ended. Your home puts the heating back as it was.") } }
        } message: { _ in
            Text("Your home puts the heating in that room back as it was.")
        }
    }

    private func now(_ stays: HomeStays) -> some View {
        Section {
            ForEach(stays.stays) { stay in
                let words = stay.sentence(in: stays, calendar: .current)
                VStack(alignment: .leading, spacing: 10) {
                    Text(words).fixedSize(horizontal: false, vertical: true)
                    Button("End it") { ending = stay }
                        .buttonStyle(.bordered)
                        .disabled(model.homeExtras.busy)
                        .accessibilityLabel("End it: \(words)")
                }
                .padding(.vertical, 4)
            }
        } header: {
            SectionHeader("Kept warm")
        }
        .lookRows()
    }

    private func form(_ stays: HomeStays) -> some View {
        let room = stays.rooms.first { $0.id == roomID } ?? stays.rooms[0]
        let warm = min(max(degrees, room.min), room.max)
        let made = Result { try HomeStay.make(room: room, from: from, until: until, temperature: warm, in: stays, now: Date(), calendar: .current) }
        return Section {
            Picker("Room", selection: Binding(get: { room.id }, set: { roomID = $0 })) {
                ForEach(stays.rooms) { Text($0.name).tag($0.id) }
            }
            DatePicker("First day", selection: $from, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
            DatePicker("Last day", selection: $until, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
            Stepper(value: Binding(get: { warm }, set: { degrees = $0 }), in: room.min...room.max, step: 0.5) {
                Text("\(warm.formatted(.number.precision(.fractionLength(0...1)))) degrees").fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel("Temperature")
            switch made {
            case .success(let stay):
                Text(stay.sentence(in: stays, calendar: .current)).fixedSize(horizontal: false, vertical: true)
                Button("Keep it warm") { confirming = stay }
                    .disabled(model.homeExtras.busy || !model.vault.homeControlOn)
                    .confirmationDialog(stay.sentence(in: stays, calendar: .current), isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
                                        titleVisibility: .visible, presenting: confirming) { stay in
                        Button("Yes, keep it warm") { Task { await model.changeStay(.add(stay), said: "Your home will keep it warm.") } }
                    } message: { _ in
                        Text("After the last day your home puts the heating back as it was.")
                    }
            case .failure(let refusal):
                NoticeRow((refusal as? HomeRefusal)?.message ?? "Check the days and the temperature.", kind: .warning)
            }
        } header: {
            SectionHeader(stays.stay(in: room.id) == nil ? "A room to keep warm" : "Change this room")
        } footer: {
            FooterText("Both days are included. Your home is told the room, the days and the temperature, and not who is staying. It isn't shown on any screen at home, in a notification or on the Board, and no AI is told.")
        }
        .lookRows()
    }
}
