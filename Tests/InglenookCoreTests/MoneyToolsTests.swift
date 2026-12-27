@testable import InglenookCore
import Testing

/// No brain is asked for an amount (rule 4, and the bills promise in README.md): the tool that adds
/// a bill names no price, and says nothing that would invite one.
@Suite("Money: what a brain may be asked for") struct MoneyToolsTests {
    static let moneyWords = ["price", "amount", "cost", "pence", "pound", "£", "pay", "money"]

    @Test func addingABillDeclaresNoPriceOrAmount() throws {
        let tool = try #require(ToolDescriptor.descriptor(BuildTools.bill))
        for (name, meaning) in tool.arguments {
            for word in Self.moneyWords {
                #expect(!name.lowercased().contains(word), "bills.add declares \(name)")
                #expect(!meaning.lowercased().contains(word), "bills.add's \(name) asks for \(word)")
            }
        }
    }

    @Test func anAmountABrainSendsIsDropped() {
        let action = ProposedAction(tool: BuildTools.bill, arguments: [
            "title": "Water", "kind": "bill", "due": "2027-02-01", "amount": "38.50", "price": "38.50", "pence": "3850"
        ])
        let kept = action.keepingDeclaredArguments.arguments
        #expect(kept["amount"] == nil && kept["price"] == nil && kept["pence"] == nil)
        #expect(kept["title"] == "Water")
    }
}
