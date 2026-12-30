import InglenookCore
import SwiftUI

// Money's own screen (30 Dec 2026: months and budgets could only be reached through Bills). Opened from Settings, and
// from home's Money card, which is there once something is kept or when Edit home puts it there.

/// Everything about money in one list: the latest month, then bills, months and budgets, and where you could save.
struct MoneyView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var reading = false
    @State private var door: MoneyDoor?

    var body: some View {
        List {
            if model.moneyLockIsOn { MoneyLockedSection(sheet: $sheet) }
            if let kept = model.moneyMonths { latest(kept) }
            Section {
                NavigationLink { BillsView() } label: {
                    way("Bills and renewals", "What is due and when, and what it comes to.", systemImage: "doc.text")
                }
                .accessibilityIdentifier("money-bills")
                NavigationLink { MoneyMonthsView() } label: {
                    way("Months and budgets", "Where each month's money went, and what you plan to spend.", systemImage: "chart.bar.doc.horizontal")
                }
                .accessibilityIdentifier("money-months")
                NavigationLink { MoneySavingsView() } label: {
                    way("Where you could save", "Subscriptions you don't use, prices that went up, and better deals.", systemImage: "magnifyingglass")
                }
                .accessibilityIdentifier("money-savings")
            }
            .lookRows()
            Section {
                ReadStatementRows { reading = true }
            } footer: {
                FooterText("Inglenook isn't connected to your bank, and never pays or moves money. It knows only what you put in, and no AI sees an amount.")
            }
            .lookRows()
            Section {
                NavigationLink { MoneyLockView() } label: { ValueRow("Money lock", value: model.moneyLockLabel) }
                    .accessibilityIdentifier("money-lock-settings")
            } footer: {
                FooterText("A PIN or password of its own for amounts, so opening Inglenook doesn't show them. Each payment on a statement is kept only with it on.")
            }
            .lookRows()
            SavePaymentsLink()
            CompanyLogosLink()
        }
        .pushedTitle("Money")
        .moneySheet($sheet)
        .sheet(isPresented: $reading) { StatementView(bills: model.spendingBills).talksInFront() }
        .navigationDestination(item: $door) { $0.destination }
        .lookPage()
    }

    /// The newest month with something in, as its page says it, or how to start.
    @ViewBuilder private func latest(_ kept: MoneyMonths) -> some View {
        let soFar = model.spentSoFar
        if let month = (kept.months + soFar.months).max() {
            let page = MoneyMonthPage(kept, month: month, today: StatementDay(Date(), calendar: .current), soFar: soFar)
            Section {
                MoneyDoorRow { door = .month(month) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(month.label).font(.headline)
                        Text(page.headline)
                    }
                }
                .accessibilityIdentifier("money-latest")
            } header: {
                SectionHeader("Latest month")
            }
            .lookRows()
        } else {
            Section {
                EmptyState(title: "See where the money goes", systemImage: "sterlingsign.circle",
                           message: "Read a statement from your bank or card, or add a bill. Inglenook adds it up here, on this device.")
            }
            .lookRows()
        }
    }

    private func way(_ title: String, _ line: String, systemImage: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color.primary)
                Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        } icon: {
            Image(systemName: systemImage)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Reading a statement, wherever it is offered

/// "Read a bank statement". It needs Capture, so with that off it says so and switches it on here.
struct ReadStatementRows: View {
    @Environment(AppModel.self) private var model
    /// What it is for, where more than a statement is read.
    var what = "Reading a statement"
    let read: () -> Void

    var body: some View {
        if model.captureOn {
            Button("Read a bank statement", systemImage: "doc.text.magnifyingglass", action: read)
                .accessibilityIdentifier("money-read-statement")
        } else {
            Text("\(what) needs Capture, which reads only what you hand it, on this device.")
            Button("Turn on Capture", systemImage: "text.viewfinder") { Task { await model.turnOnCapture() } }
                .accessibilityIdentifier("money-turn-on-capture")
        }
    }
}

extension AppModel {
    /// Capture's own switch, from a screen that needs it. What a cloud brain may see stays as it was.
    func turnOnCapture() async {
        var grant = vault.policy.grant(for: .capture)
        grant.access = .read
        await setGrant(grant, for: .capture)
    }

    /// The money lock in a word, beside its row.
    var moneyLockLabel: String { moneyIsSetAside ? "Set aside" : !moneyLockIsOn ? "Off" : moneyIsLocked ? "Locked" : "Open" }
}

// MARK: Opening a screen with amounts on it

/// A screen opened from a list of amounts.
enum MoneyDoor: Hashable {
    case month(MoneyMonth), group(MoneyMonth, SpendingMonth.Group.ID), place(MoneyMonth, PlaceTotal)
    case deal(DueItem)
    /// Payments on no statement yet, and one of them.
    case spent, payment(UUID)
    /// Logos for the places in a month that have none.
    case logos(MoneyMonth)

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .month(let month): MoneyMonthsView(month: month)
        case .group(let month, let id): SpendingGroupView(month: month, groupID: id)
        case .place(let month, let place): SpendingPlaceView(month: month, start: place)
        case .deal(let item): DealLookView(item: item)
        case .spent: SpentPaymentsView()
        case .payment(let id): SpentPaymentView(paymentID: id)
        case .logos(let month): MonthPlaceLogosView(month: month)
        }
    }
}

/// A row that opens a `MoneyDoor` its screen holds. Not a NavigationLink: the row goes when money locks itself, and a
/// link takes the screen it opened with it, so unlocking couldn't put the person back.
struct MoneyDoorRow<Label: View>: View {
    let open: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: open) {
            HStack(spacing: 8) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
    }
}
