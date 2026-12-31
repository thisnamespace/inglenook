import Foundation
import Testing
@testable import InglenookCore

// Which lane a question goes to (Michael, 31 Dec 2026), and that the readers in front of the lanes leave ordinary
// questions alone. Everything here is invented (rule 7).

private let family = ["Sam Okafor", "Sam", "Ella", "Robin", "Gran", "Percy"]

/// What people ask Claude or Google.
private let ordinary = """
How do I make pancakes?
What can I cook with leftover rice?
How long do you boil an egg for soft yolks?
Give me a recipe for lentil soup
What temperature should a roast chicken reach inside?
Why won't my sourdough rise?
Can you freeze cooked pasta?
What's a good substitute for buttermilk?
How many grams are in an ounce?
Is it safe to reheat rice twice?
How do you joint a chicken?
What wine goes with mushroom risotto?
Why did my cake sink in the middle?
How long does fresh pesto keep?
What is the difference between baking soda and baking powder?
What is seven eighths as a decimal?
Explain photosynthesis to a nine year old
Who was Ada Lovelace?
What caused the Great Fire of London?
How do you find the area of a triangle?
What is a fronted adverbial?
Why is the sky blue?
How far away is the moon?
What's the capital of Peru?
What does onomatopoeia mean?
Can you explain long division step by step?
What are the parts of a flower?
When did the Romans leave Britain?
How do magnets work?
What is the longest river in the world?
How do you say thank you in Portuguese?
Why is my boiler losing pressure?
How do I bleed a radiator?
How do I fix a leaking tap?
Why does my washing machine smell?
How do I get candle wax out of a carpet?
What size screw do I need for a curtain pole?
Can I paint over wallpaper?
How do I unblock a sink without chemicals?
Why is there condensation on my windows?
How do I reset a tripped fuse box?
How often should you descale a kettle?
What kills moss on a lawn?
When should I prune roses?
Why are my tomato leaves turning yellow?
How do I remove limescale from a shower head?
Replace a washer in a kitchen tap
Remove a red wine stain from a carpet
Fix a bike chain that keeps slipping
How old is Judi Dench?
Who directed Paddington?
How old is the film Jaws?
What were the football results yesterday?
Who won the men's final at Wimbledon?
When is the next Ashes series?
Who sang Dancing Queen?
What's a good book for a long flight?
How many seasons of Taskmaster are there?
What time does the Tate Modern close?
Write an email asking my landlord to fix the heating
How should I phrase an email declining a wedding invitation?
Draft a complaint to a parcel company
Reword this so it sounds friendlier: send it now
Is this sentence grammatical: me and him went
Proofread this paragraph for me
How do you spell necessary?
Is it practise or practice?
What's another word for happy?
Summarise the plot of Hamlet
Translate good night into French
Write a short poem about autumn
Tell me a joke
Give me a list of films set in Scotland
Help me write a speech for a retirement
https://example.com/article
https://github.com/example/project
What does this page say https://example.org/guide
Can you summarise https://example.com/report
How do I get next to the airport cheaply?
What's the cheapest way to travel to Edinburgh?
Do I need a visa for Morocco?
How long is the flight to New York?
What is there to see in Lisbon?
Plan a three day itinerary for Rome
What currency do they use in Iceland?
Is tap water safe to drink in Spain?
How early should I arrive for a flight?
What's the baggage allowance on most airlines?
Why does my knee hurt when I run?
How much water should I drink a day?
What are the symptoms of hay fever?
Can I take ibuprofen with paracetamol?
How long does a cold usually last?
Is coffee bad for you?
How can I sleep better?
What is a normal resting heart rate?
How does a fixed rate mortgage work?
What is compound interest?
Can my landlord keep my deposit?
How do I appeal a parking fine?
What is the speed limit on a single carriageway?
How long do I have to return something bought online?
What is an ISA?
How do I cancel a gym membership?
Why is my wifi so slow?
How do I take a screenshot on a Windows laptop?
My phone battery drains quickly, what can I do?
How do I recover a deleted file?
What is two factor authentication?
How do I merge two spreadsheets?
Why won't my printer connect?
What's the difference between RAM and storage?
How do I block spam calls?
Is a heat pump worth it?
How much does it cost to run a tumble dryer?
What's the best way to learn the guitar?
How do you tie a tie?
How do you fold a fitted sheet?
What should I wear to a smart casual event?
How do I get better at public speaking?
What are some good questions to ask at an interview?
How do I ask for a pay rise?
What's a nice present for someone who likes gardening?
How do I teach a puppy to sit?
Why does my cat knock things over?
Can dogs eat grapes?
How often should I feed a goldfish?
How do I look after an orchid?
What is the meaning of the word serendipity?
How many days are there until spring?
What day of the week was 1 January 2000?
Turn 20 miles into kilometres
Convert 350 Fahrenheit to Celsius
What is 15 percent of 64?
How do I work out a tip for a table of six?
What's the difference between a virus and bacteria?
How does a microwave heat food?
What are the rules of chess castling?
How do you play rummy?
Who wrote Middlemarch?
What is the offside rule?
How tall is Ben Nevis?
Why do leaves change colour?
What's the best way to clean an oven?
How do I get chewing gum off a shoe?
Is it cheaper to leave the heating on low all day?
What plants grow well in shade?
How do I make a paper aeroplane?
What does my dream about flying mean?
Should I learn Spanish or Italian?
What are good stretches before cycling?
How do trains tilt on bends?
What is inflation?
"""

/// What only the family's own lane can answer or do.
private let ours = """
What's on today?
What's on tomorrow?
What's on this weekend?
Anything on Friday?
Are we free Saturday?
Am I busy on Tuesday afternoon?
What have I got on?
What have we got on this week?
What's in my calendar next week?
Show me my reminders
What's on our shopping list?
Is milk on the list?
Add milk to the shopping list
Add dentist Friday at 9
Can you add football on Saturday at 10?
Remind me to ring the plumber tomorrow
Move swimming to Tuesday
Cancel the dentist on Friday
Delete that reminder
What's for dinner?
What's for tea tonight?
When is my next appointment?
When is our holiday?
Where is our meeting?
Who's home?
Is anyone home?
Who is picking up from school?
When is Ella's swimming?
What is Sam doing on Friday?
Has Robin got football this week?
Can Gran do Thursday?
What size shoes does Percy wear?
What does Ella like for lunch?
Did I pay the water bill?
How much have we spent this month?
What bills are due in my budget?
Do we have any eggs?
Have I got anything on tomorrow?
Do I have to pay anything this week?
What did we need to buy?
What's on my to-do list?
Add bin day to the calendar
Put lunch with a friend in the diary on Sunday at 1
Can you move my appointment?
Book the car in for Monday at 8
Set a reminder for 6pm
Tick off the washing on my list
What's left on my chores?
What's in our meal plan this week?
Turn off the kitchen lights
Switch on the lamp
Turn on the heating
What are our plans for the weekend?
What time is my train on my trip?
Can we fit a day out on our week?
Is there anything on tonight?
What's our week looking like?
Did I remember to book the boiler service?
Put swimming on Mondays in the calendar
Can you schedule a haircut for next week?
"""

private func lines(_ text: String) -> [String] {
    text.split(separator: "\n").map(String.init)
}

@Suite("Everyday questions: which lane")
struct EverydayLaneTests {
    @Test func thereAreEnoughOfEach() {
        #expect(lines(ordinary).count >= 150)
        #expect(lines(ours).count >= 60)
    }

    @Test(arguments: lines(ordinary))
    func anOrdinaryQuestionIsEveryday(_ question: String) {
        #expect(EverydayQuestion.lane(question, names: family) == .everyday, "\(question)")
    }

    @Test(arguments: lines(ours))
    func aFamilyOneStaysWithTheFamily(_ question: String) {
        #expect(EverydayQuestion.lane(question, names: family) == .family, "\(question)")
    }

    @Test func aFollowUpStaysWhereTheTalkWas() {
        for words in ["Which one?", "And in London?", "Tell me more", "Is it any good?"] {
            #expect(EverydayQuestion.lane(words, names: family, previous: .everyday) == .everyday, "\(words)")
            #expect(EverydayQuestion.lane(words, names: family, previous: .family) == .family, "\(words)")
        }
        #expect(EverydayQuestion.lane("How do I bleed a radiator?", names: family, previous: .family) == .everyday)
        #expect(EverydayQuestion.lane("Add that to Saturday", names: family, previous: .everyday) == .family)
    }

    @Test func aNameThatIsAlsoAWordNeedsItsCapital() {
        #expect(EverydayQuestion.lane("How do I feed a robin?", names: family) == .everyday)
        #expect(EverydayQuestion.lane("What did Robin say?", names: family) == .family)
    }

    @Test func aNameThatIsAlsoAWordCountsAsTheFirstWordWhenItOwnsSomething() {
        #expect(EverydayQuestion.lane("Robin's dentist is when?", names: family) == .family)
        #expect(EverydayQuestion.lane("Robin\u{2019}s dentist is when?", names: family) == .family)
    }

    @Test func aLaterUseOfTheNameCounts() {
        #expect(EverydayQuestion.lane("Robin redbreasts aside, what did Robin say?", names: family) == .family)
    }

    @Test func aNameIsReadWithOrWithoutItsAccent() {
        #expect(EverydayQuestion.lane("When does Juno finish school?", names: ["Jun\u{00F3}"]) == .family)
        #expect(EverydayQuestion.lane("When does Jun\u{00F3} finish school?", names: ["Juno"]) == .family)
    }

    @Test func aLinkWantsTheWeb() {
        #expect(EverydayQuestion.isLink("https://example.com/page"))
        #expect(!EverydayQuestion.isLink("What is a link?"))
        #expect(EverydayQuestion.wantsTheWeb("https://example.com/page"))
        #expect(EverydayQuestion.wantsTheWeb("What were the football results?"))
        #expect(!EverydayQuestion.wantsTheWeb("How do you tie a tie?"))
    }

    /// The plain readers that act on the person's own things come before the lanes, so none may take these.
    @Test(arguments: lines(ordinary))
    func noReaderTakesAnOrdinaryQuestion(_ question: String) {
        let now = ShieldFamily.now
        let calendar = Calendar(identifier: .gregorian)
        let list = GroceryList()
        let shopping = HouseWords.shopping(question, book: HouseBook())
        #expect(shopping == nil, "\(question)")
        let house = HouseWords.read(question, book: HouseBook(), list: list)
        #expect(house == nil, "\(question)")
        let added = SaidToAdd.read(question, people: family, now: now, calendar: calendar)
        #expect(added == nil, "\(question)")
        #expect(!WhatICanDo.isAsked(question), "\(question)")
        let craft = CraftQuestion.read(question)
        #expect(craft == nil, "\(question)")
        let stock = CraftStock.read(question)
        #expect(stock == nil, "\(question)")
        let dayOut = DayOutQuestion.read(question, now: now, calendar: calendar)
        #expect(dayOut == nil, "\(question)")
        #expect(!NewsAsk.isForHeadlines(question), "\(question)")
        let check = CalendarCheckQuestion.read(question, now: now, calendar: calendar)
        #expect(check == nil, "\(question)")
        #expect(!HomePinWords.asks(question), "\(question)")
        let movement = MovementQuestion.read(question)
        #expect(movement == nil, "\(question)")
        let mail = MailQuestion.read(question)
        #expect(mail == nil, "\(question)")
        let eat = EatQuestion.read(question, afterOffer: false, now: now, calendar: calendar)
        #expect(eat == nil, "\(question)")
        let diary = DiaryQuestion.read(question, people: [:], now: now, calendar: calendar)
        #expect(diary == nil, "\(question)")
    }
}
