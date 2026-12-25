import Foundation
import Testing
@testable import InglenookCore

// Plain code makes named places general and decides health words (Michael's decisions of
// 26 Dec 2026). Everything here is invented (rule 7).

@Suite("Web search shield: named places")
struct ShieldPlacesTests {
    static func scrub(_ text: String) -> String {
        SearchShield.scrub(text, people: ShieldFamily.people(query: text), places: ShieldFamily.places,
                           now: ShieldFamily.now, calendar: ShieldFamily.calendar).text
    }

    @Test(arguments: [
        ("Headingley swimming club kit", "a swimming club kit"),
        ("Hillside Primary uniform", "a primary school uniform"),
        ("Hillside Primary School uniform", "a primary school uniform"),
        ("Kirkstall Valley Primary term dates", "a primary school term dates"),
        ("St Barnabas school jumper", "a school jumper"),
        ("Leeds Grammar School open day", "a grammar school open day"),
        ("Roundhay School uniform shop", "a school uniform shop"),
        ("Bramley Park Academy PE kit", "a school PE kit"),
        ("Oakwood Nursery fees", "a nursery fees"),
        ("Little Acorns nursery fees", "a nursery fees"),
        ("parking near Leeds General Infirmary", "parking near a hospital"),
        ("is the Leeds General Infirmary car park open", "is the hospital car park open"),
        ("my doctor at Kirkstall Health Centre", "my doctor at a surgery"),
        ("St James's Hospital visiting times", "a hospital visiting times"),
        ("University of Leeds open day", "a university open day"),
        ("bin days from Leeds City Council", "bin days from the council"),
        ("Brownies uniform for the pack at St Chad's Church Hall", "Brownies uniform for the pack at St Chad's Church Hall")
    ])
    func namedPlacesBecomeGeneral(text: String, expected: String) {
        #expect(Self.scrub(text).lowercased() == expected.lowercased())
    }

    @Test(arguments: [
        "Clarks school shoes size 2", "Leeds school term dates", "school uniform at Asda", "after school club ideas",
        "swimming club near me", "Lego club magazine", "Games Workshop paints", "John Lewis opening times",
        "the best primary school bags", "Sports Direct football boots"
    ])
    func shopsAndKindsAreLeftAlone(text: String) {
        #expect(Self.scrub(text) == SearchShield.tidied(SearchShield.normalised(text)))
    }

    @Test func aWorkplaceGoes() {
        #expect(Self.scrub("my friend works at Barclays, commuter bike") == "my friend works, commuter bike")
        #expect(Self.scrub("office at Deloitte Leeds, where to park") == "office, where to park")
        #expect(Self.scrub("works for Leeds City Council, cycle to work scheme") == "works for the council, cycle to work scheme")
    }

    @Test func theLastCheckFindsANamedPlace() {
        #expect(SearchShield.check("Headingley swimming club kit", people: []) == [.club])
        #expect(SearchShield.check("a swimming club kit", people: []).isEmpty)
        #expect(SearchShield.check("Hillside Primary uniform", people: []) == [.school])
    }

    @Test func theKindsAreNamed() {
        #expect(SearchShield.scrub("Headingley swimming club", people: []).removed == [.club])
        #expect(ShieldDetail.sentence([.club, .medicalPlace]) == "a club and a hospital or surgery")
    }
}

@Suite("Web search shield: health words")
struct ShieldHealthTests {
    static func scrub(_ text: String) -> String { ShieldPlacesTests.scrub(text) }

    @Test(arguments: [
        ("autism friendly cinema for William", "autism friendly cinema"),
        ("coeliac friendly birthday cake for Izzy", "coeliac friendly birthday cake"),
        ("wheelchair accessible days out for Grandad James", "wheelchair accessible days out"),
        ("autism-friendly soft play for Daisy and Will", "autism-friendly soft play"),
        ("dementia friendly cafe for my mum", "dementia friendly cafe"),
        ("asthma friendly pets for Daisy age 12", "asthma friendly pets"),
        ("allergy safe restaurant for Isla's birthday", "allergy safe restaurant birthday")
    ])
    func aWordDescribingAPlaceOrProductStaysAloneWithIt(text: String, expected: String) {
        let cleaned = Self.scrub(text)
        #expect(cleaned.lowercased() == expected.lowercased())
        for word in ["year-old", "likes", "child", "adult", "baby", " for "] { #expect(!cleaned.contains(word), "\(word)") }
    }

    @Test(arguments: [
        ("my son has autism, sensory toys", "my son, sensory toys"),
        ("insulin cool bag for Rose", "cool bag for a 40-year-old"),
        ("eczema cream for Teddy", "cream for a 3-year-old"),
        ("ADHD fidget toys", "fidget toys"),
        ("epilepsy alarm for a bed", "alarm for a bed"),
        ("cough medicine for a 6 year old", "medicine for a 6 year old"),
        ("gluten free pizza for Sam's coeliac disease", "gluten free pizza for the 42-year-old's"),
        ("Fever-Tree tonic", "Fever-Tree tonic"),
        ("Cancer Research shop opening times", "Cancer Research shop opening times")
    ])
    func aWordDescribingAPersonGoes(text: String, expected: String) {
        #expect(Self.scrub(text) == expected)
    }

    @Test func theLastCheckFindsAPersonalHealthWordOnly() {
        #expect(SearchShield.check("asthma inhaler spacer", people: []) == [.health])
        #expect(SearchShield.check("autism friendly cinema", people: []).isEmpty)
    }

    @Test func aDescribingWordTheModelFindsStaysAloneToo() async {
        let outcome = await WebSearchShield.clean("sensory friendly cinema for Daisy", people: ShieldFamily.people(query: "x"),
                                                  now: ShieldFamily.now, calendar: ShieldFamily.calendar) { _ in
            ShieldModelResult(found: [ShieldFinding("sensory", .health)])
        }
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == "sensory friendly cinema")
    }

    // A medicine bought in a shop stays as the product, and then says nothing of who it is for
    // (Michael's decision of 26 Dec 2026). A question about a dose isn't shopping.
    @Test(arguments: [
        ("any offers on Calpol for Isla", "any offers on Calpol"),
        ("cheapest ibuprofen", "cheapest ibuprofen"),
        ("Piriton multipack deals for Teddy age 3", "Piriton multipack deals"),
        ("buy Sudocrem for my daughter", "buy Sudocrem"),
        ("paracetamol price at the chemist", "paracetamol price at the chemist")
    ])
    func aShopMedicineStaysAsTheProduct(text: String, expected: String) {
        let cleaned = Self.scrub(text)
        #expect(cleaned == expected)
        #expect(SearchShield.check(cleaned, people: []).isEmpty)
    }

    @Test(arguments: [
        ("ibuprofen dose for a 6 year old", "dose for a 6 year old"),
        ("how much Calpol can I give a toddler", "how much can I give a toddler"),
        ("is it safe to buy Nurofen and take with paracetamol", "is it safe to buy and take"),
        ("Calpol for Isla", "for a 9-year-old")
    ])
    func aMedicineThatIsntShoppingGoes(text: String, expected: String) {
        #expect(Self.scrub(text) == expected)
    }

    @Test func aShopMedicineTheModelFindsStays() async {
        let query = "where can I buy Bonjela for Will"
        let outcome = await WebSearchShield.clean(query, people: ShieldFamily.people(query: query),
                                                  now: ShieldFamily.now, calendar: ShieldFamily.calendar) { _ in
            ShieldModelResult(found: [ShieldFinding("Bonjela", .health)])
        }
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(search.text == "where can I buy Bonjela")
    }

    @Test func someonesMedicineTheModelFindsGoes() async {
        let query = "cheapest refill for my son's Ritalin"
        let outcome = await WebSearchShield.clean(query, people: [], now: ShieldFamily.now, calendar: ShieldFamily.calendar) { _ in
            ShieldModelResult(found: [ShieldFinding("Ritalin", .health)])
        }
        guard case .ready(let search) = outcome else { Issue.record("blocked: \(outcome)"); return }
        #expect(!search.text.lowercased().contains("ritalin"))
    }
}
