#if DEBUG
import Foundation

/// Invented questions, each with the size of AI it needs and why, to measure how well a size is chosen (Michael, 30 Dec 2026).
/// `ModelSizeTests` scores plain code on them and holds a floor, and a Debug build runs the same ones through Apple's
/// on-device AI on a real device (`SizeCheckView`). In Debug builds only, and nothing real is in them (rule 7).
///
/// `size` is the smallest that should give a good answer. It is a judgement, written down before the rules in `SizeChooser` were.
public struct SizeQuestion: Sendable, Equatable, Identifiable {
    public var words: String
    public var job: JobKind
    public var size: ModelSize
    public var why: String
    /// Kept out of sight while the rules were being put right, so its score is the honest one.
    public var isHeldBack: Bool
    public var id: String { words }

    public static let all: [SizeQuestion] = first + heldBack

    private static func q(_ words: String, _ job: JobKind, _ size: ModelSize, _ why: String) -> SizeQuestion {
        SizeQuestion(words: words, job: job, size: size, why: why, isHeldBack: false)
    }

    private static func h(_ words: String, _ job: JobKind, _ size: ModelSize, _ why: String) -> SizeQuestion {
        SizeQuestion(words: words, job: job, size: size, why: why, isHeldBack: true)
    }

    static let first: [SizeQuestion] = [
        // Rewording.
        q("Make this shorter: we are so sorry but we can't make it to the party on Saturday as Ella has a cold", .rewording, .small, "One sentence, nothing to work out"),
        q("Reword this so it sounds friendlier: please move your car", .rewording, .small, "One line, a change of tone"),
        q("Can you fix the spelling in this: Percys recital is on wensday", .rewording, .small, "Spelling only"),
        q("Translate good luck in your exam into French", .rewording, .small, "A set phrase"),
        q("Write a thank you note to Gran for the jumper", .rewording, .small, "Short, and nothing to look up"),
        q("Write a message to the school saying Sam will be late on Monday", .rewording, .small, "Short, and says what to say"),
        q("Turn this into three bullet points: bring wellies, a packed lunch and a coat, and be at the gate by nine", .rewording, .small, "The points are already there"),
        q("Write a polite but firm letter to the builder about the leak he hasn't fixed after three visits and the deposit we want back", .rewording, .middle, "Tone and several facts to put in order"),
        q("Write a speech for Gran's 80th birthday that brings in the whole family", .rewording, .middle, "Longer writing that has to hold together"),
        // Sorting.
        q("Put these in alphabetical order: Robin, Ella, Sam, Juno", .sorting, .small, "One rule, four things"),
        q("Sort my shopping list by aisle", .sorting, .small, "A short list into plain groups"),
        q("Group these into indoor and outdoor jobs: mow the lawn, hoover, wash the car, dust", .sorting, .small, "Two groups, and obvious ones"),
        q("Which of my reminders are overdue?", .pickingOut, .small, "One list, one test"),
        q("Sort my to-do list by what matters most this week", .sorting, .middle, "Has to judge what matters against the week"),
        q("Put these jobs into a sensible order for the morning: school run, washing, dentist at ten, dog walk", .sorting, .middle, "The order depends on times"),
        // Picking out.
        q("What time is the dentist?", .pickingOut, .small, "One event to find"),
        q("When is Ella's next swimming lesson?", .pickingOut, .small, "One event to find"),
        q("Where is the parents' evening?", .pickingOut, .small, "One event to find"),
        q("Who is picking up Robin on Thursday?", .pickingOut, .small, "One event to find"),
        q("Is there anything about the boiler in my reminders?", .pickingOut, .small, "One list, one word"),
        q("Summarise what's on this week", .pickingOut, .small, "A list said more shortly"),
        q("Pull out the dates from this: term ends 18 July, sports day is 4 July and the fair is 11 July", .pickingOut, .small, "The dates are in the words"),
        q("What did I say I would take to the picnic?", .pickingOut, .small, "One thing to find"),
        q("How many events have we got on Saturday?", .pickingOut, .small, "One day, counted"),
        q("What have I forgotten to plan for this week?", .weighingUp, .middle, "Has to notice what isn't there"),
        // Changes.
        q("Remind me to buy stamps", .change, .small, "One change, all of it said"),
        q("Add football practice on Tuesday at 5pm", .change, .small, "One change, all of it said"),
        q("Move the haircut to Friday", .change, .small, "One change, all of it said"),
        q("Put milk and eggs on the shopping list", .change, .small, "One change, all of it said"),
        q("Set up a check-in for Percy's inhaler every morning at 8", .change, .small, "One change, all of it said"),
        q("Remember that Gran doesn't eat shellfish", .change, .small, "One fact to keep"),
        q("Add all of Sam's cricket matches: 2 May at Elm Park, 9 May away, 16 May at home and 23 May away, all at 10", .change, .small, "Several, but each is spelled out"),
        q("Move everything on Thursday to other days so I can have the day off", .planning, .middle, "Each has to go somewhere that is free"),
        // Quick facts.
        q("How long do you boil an egg?", .quickFact, .small, "Common knowledge"),
        q("What is the capital of Peru?", .quickFact, .small, "Common knowledge"),
        q("How many grams in an ounce?", .quickFact, .small, "Common knowledge"),
        q("What does RSVP stand for?", .quickFact, .small, "Common knowledge"),
        q("Can you freeze cooked rice?", .quickFact, .small, "Common knowledge"),
        q("What temperature should a baby's bath be?", .quickFact, .small, "One well-known figure"),
        q("Tell me a joke about penguins", .quickFact, .small, "Light, and nothing to get wrong"),
        q("How does a heat pump work?", .quickFact, .small, "A common explanation, in brief"),
        q("Why is the sky blue?", .quickFact, .small, "A common explanation, in brief"),
        q("Explain fractions to Percy, who is seven", .quickFact, .middle, "Has to be pitched right and be right"),
        q("Explain how inheritance tax works when a house is left to two children in the UK", .quickFact, .middle, "Easy to get wrong in the detail"),
        // Comparing.
        q("Which is healthier, butter or margarine?", .comparing, .small, "Two everyday things, a common answer"),
        q("What's the difference between a tent and a tarp?", .comparing, .small, "Two everyday things"),
        q("Compare the two holiday cottages I saved: which suits us better with a toddler and a dog?", .comparing, .middle, "Two things against two needs"),
        q("Is it better to go to Gran's on Saturday or Sunday?", .comparing, .middle, "Two days against what is in them"),
        q("Compare a repayment mortgage with an interest only one for a family with one income", .comparing, .middle, "Several differences that matter"),
        q("What are the pros and cons of a hamster and a guinea pig for a seven year old?", .comparing, .middle, "Both sides of two things"),
        q("Which of these three nurseries fits best around both our jobs, the cost and Ottilie's naps?", .weighingUp, .large, "Three choices against three needs at once"),
        // Planning over days.
        q("Plan dinners for this week", .planning, .middle, "Several days, no repeats, what each person eats"),
        q("Plan a birthday party for Percy on a Saturday next month", .planning, .middle, "Steps in order, and a free day"),
        q("Find a free evening next week when we can both go out", .planning, .middle, "Two people over several days"),
        q("Make me a revision timetable for Ella for the next two weeks around her clubs", .planning, .large, "Two weeks to fill round things already there"),
        q("Plan our week in Cornwall with something for each of the children every day, and nothing over an hour's drive", .planning, .large, "Seven days, several people and a limit"),
        q("Plan the move: we complete on 14 March, the school term ends on 28 March and Robin is away for ten days in between", .planning, .large, "Dates that depend on each other"),
        q("What should I pack for a weekend camping?", .planning, .small, "A usual list"),
        q("Help me plan the morning so we are out by eight", .planning, .middle, "Times that have to add up"),
        q("Work out a rota so three of us share the school runs fairly for the next month", .planning, .large, "A month, three people and a rule of fairness"),
        q("Rearrange next week so I can visit Mum in hospital every afternoon and the children are still picked up", .planning, .large, "Every day changes, and two things must hold"),
        // Weighing up.
        q("Should I take an umbrella tomorrow?", .quickFact, .small, "One thing to look at"),
        q("Should Sam do karate or football?", .comparing, .middle, "Two choices for one person"),
        q("Should we move Ella to a different school before her exams?", .weighingUp, .large, "A hard choice with much at stake"),
        q("Should I go part time or put Ottilie in nursery for five days?", .weighingUp, .large, "Money, work and a child together"),
        q("What would you do about Gran living on her own after her fall?", .weighingUp, .large, "A hard choice with much at stake"),
        q("Is it worth repairing a nine year old washing machine?", .weighingUp, .middle, "A few things to weigh"),
        q("Help me decide whether to accept the job in Leeds, given the commute, the pay and the children's schools", .weighingUp, .large, "Several things pulling different ways"),
        q("Can we afford to go away at Easter?", .sums, .middle, "Money in and out, not a hard sum"),
        // Sums, with health or money in them.
        q("What's 15% of 80?", .sums, .small, "One step"),
        q("Split 126 pounds between four of us", .sums, .small, "One step"),
        q("How much would 12 pounds a week be over a year?", .sums, .small, "One step"),
        q("If we save 150 a month from March, when will we have enough for a 2,000 pound holiday?", .sums, .middle, "Two steps and a date"),
        q("How much paracetamol can Percy have in a day if he is seven, and he had some at ten this morning?", .sums, .middle, "A dose, where a slip matters"),
        q("Is it cheaper to pay the car insurance monthly at 62 pounds or 640 for the year?", .sums, .middle, "Two totals to set side by side"),
        q("Work out what we would pay each month if we overpay the mortgage by 200 and it is 180,000 at 4.5% over 22 years", .sums, .large, "A long sum where a slip matters"),
        q("Work out whether it's better to pay off the loan at 7% or put 300 a month into savings at 4% for the next five years", .sums, .large, "Two long sums compared"),
        q("How much should we each put into the joint account if I earn 2,100 and Robin earns 3,400 and the bills are 1,950?", .sums, .middle, "A share in proportion"),
        // Talk.
        q("I'm so tired today", .chat, .small, "A kind word, briefly"),
        q("Thanks, that's really helpful", .chat, .small, "Nothing to work out"),
        q("What do you think of my new job title?", .chat, .small, "A short, friendly answer"),
        q("I've had a row with my sister and I don't know what to say to her", .weighingUp, .middle, "Needs care more than knowledge"),
        q("Any ideas for a rainy afternoon?", .ideas, .small, "Everyday ideas"),
        q("Give me some ideas for a present for a man who says he wants nothing", .ideas, .small, "Everyday ideas"),
        // Written after the first rules, in the words people really use, and scored before they were put right.
        q("My text to the plumber sounds rude, soften it for me: when are you finally coming", .rewording, .small, "One line, a change of tone"),
        q("Could you turn my rambling notes from the parents' meeting into something I can send to Robin?", .rewording, .small, "The words are there, made tidy"),
        q("I need a eulogy for Grandad, he loved cricket, his shed and bad puns", .rewording, .middle, "Longer writing that has to hold together"),
        q("Which jobs on my list could be done in ten minutes?", .sorting, .small, "One rule over a short list"),
        q("Split the packing list into mine, Robin's and the children's", .sorting, .small, "Plain groups"),
        q("What needs doing first out of all this?", .sorting, .middle, "Has to judge what matters"),
        q("Ella's inset day, when is it again?", .pickingOut, .small, "One event to find"),
        q("Did the school say what to wear on Thursday?", .pickingOut, .small, "One thing to find"),
        q("Anything on tonight?", .pickingOut, .small, "One evening to look at"),
        q("Name of the man who fixed the gutter?", .pickingOut, .small, "One thing to find"),
        q("Stick nappies and wipes on the shop", .change, .small, "One change, all of it said"),
        q("Push the optician back an hour", .change, .small, "One change, all of it said"),
        q("Pop a reminder in for the MOT on the 12th", .change, .small, "One change, all of it said"),
        q("Clear my Friday afternoon, but keep the call with the bank and find another slot for the rest", .planning, .middle, "Each has to go somewhere that is free"),
        q("Best way to get beetroot out of a white shirt?", .quickFact, .small, "A usual tip"),
        q("Is honey safe for a baby under one?", .quickFact, .small, "Well known"),
        q("Whereabouts is Lake Garda?", .quickFact, .small, "Common knowledge"),
        q("What happens to my maternity pay if I go back early?", .quickFact, .middle, "Easy to get wrong in the detail"),
        q("Walk me through how pension credit is worked out", .quickFact, .middle, "Easy to get wrong in the detail"),
        q("Gas or induction hob?", .comparing, .small, "Two everyday things"),
        q("Would the train or the car be less hassle for getting to the wedding with a baby?", .comparing, .middle, "Two things against a need"),
        q("Look at the two quotes for the bathroom and tell me what one covers that the other doesn't", .comparing, .middle, "Two lists set side by side"),
        q("Sketch out half term so nobody is bored and I still get two working days", .planning, .large, "A week, several people and two things that must hold"),
        q("When could the four of us see Gran this month?", .planning, .middle, "Several people over several weeks"),
        q("Give me a running order for Christmas dinner, eating at two", .planning, .middle, "Times that have to add up"),
        q("Get us from now to the baby arriving in June: the room, the classes, my leave and Percy settling", .planning, .large, "Months of steps that depend on each other"),
        q("Three nights in Rome with a pushchair, what would you do each day?", .planning, .middle, "A few days with one limit"),
        q("Dad wants to keep driving and I'm not sure he's safe, how do I handle it?", .weighingUp, .large, "A hard choice with much at stake"),
        q("Is a dog a mad idea with both of us out all day?", .weighingUp, .middle, "A few things to weigh"),
        q("Stay put and extend, or sell up and move nearer to work?", .weighingUp, .large, "Money, work and a home together"),
        q("A third off 54 pounds is what?", .sums, .small, "One step"),
        q("Our gas has gone from 94 to 131 a month, what does that add up to by next April?", .sums, .middle, "Two steps and a date"),
        q("Fix at 4.1% for five years or take the tracker at 3.8%, with 212,000 left and 19 years to go?", .sums, .large, "Two long sums compared"),
        q("Rubbish day, everything went wrong", .chat, .small, "A kind word, briefly"),
        q("Cheers for that", .chat, .small, "Nothing to work out"),
        q("Something fun to do with cardboard boxes?", .ideas, .small, "Everyday ideas")
    ]

    static let heldBack: [SizeQuestion] = [
        h("This reads like a robot, make it sound like me: I am writing to inform you of our absence", .rewording, .small, "One line, a change of tone"),
        h("What's a nicer way of saying no to a playdate?", .rewording, .small, "One line, a change of tone"),
        h("Welsh for happy birthday?", .rewording, .small, "A set phrase"),
        h("Help me word an appeal against the school's decision not to give Percy a place", .rewording, .middle, "Tone and an argument to put in order"),
        h("Pick the three shortest jobs off my list", .sorting, .small, "One rule over a short list"),
        h("Sort Ella's reading books into ones she's finished and ones she hasn't", .sorting, .small, "Two plain groups"),
        h("I've got two hours, which of my jobs should I get through?", .sorting, .middle, "Has to judge time against what matters"),
        h("Remind me what we said about the fence", .pickingOut, .small, "One thing to find"),
        h("Is Juno in on Wednesday morning?", .pickingOut, .small, "One person, one morning"),
        h("Who still hasn't replied about the party?", .pickingOut, .small, "One list, one test"),
        h("Read me tomorrow's plans", .pickingOut, .small, "One day read out"),
        h("Ella's swimming is now at five instead of four", .change, .small, "One change, all of it said"),
        h("We're out of washing powder", .change, .small, "One thing for the list"),
        h("Get rid of Saturday's reminder about the bins", .change, .small, "One change, all of it said"),
        h("Make the haircut repeat every six weeks", .change, .small, "One change, all of it said"),
        h("What do hedgehogs eat?", .quickFact, .small, "Common knowledge"),
        h("Do I need to descale a kettle if we've got soft water?", .quickFact, .small, "A usual tip"),
        h("How late can you plant tulip bulbs?", .quickFact, .small, "Well known"),
        h("What are the rules on taking a child out of school in term time?", .quickFact, .middle, "Easy to get wrong in the detail"),
        h("Slow cooker or air fryer?", .comparing, .small, "Two everyday things"),
        h("We've seen two childminders, one is nearer and the other has more experience, how should we choose?", .comparing, .middle, "Two choices against two needs"),
        h("What's better for Percy's asthma, wooden floors or carpet?", .comparing, .middle, "A health question with two sides"),
        h("Can you fit a run in for me three times next week?", .planning, .middle, "A week to look through"),
        h("What's a realistic plan for potty training Ottilie over the bank holiday?", .planning, .middle, "A few days, in order"),
        h("We've got nine people for Sunday lunch, two are vegan and one can't have nuts, what do I cook and when?", .planning, .large, "Several needs at once, and times that have to add up"),
        h("Build me a training plan for a half marathon in May that fits round nights on shift", .planning, .large, "Months to fill round something fixed"),
        h("Do we tell the children about Grandad now or after the holiday?", .weighingUp, .large, "A hard choice with much at stake"),
        h("Is it daft to get a second freezer?", .weighingUp, .middle, "A few things to weigh"),
        h("Robin has been offered nights for more money but we'd hardly see each other, thoughts?", .weighingUp, .large, "Money, work and family together"),
        h("What's 7 times 13?", .sums, .small, "One step"),
        h("How much is left from 200 after 34 and 61?", .sums, .small, "Two easy steps"),
        h("We use 11 units a day at 27p, so what's the electricity for a quarter?", .sums, .middle, "Three steps"),
        h("If I put 400 a month into a pension from 38, what might I get at 67 with tax relief?", .sums, .large, "A long sum with much to assume"),
        h("Morning! Sleep well?", .chat, .small, "Nothing to work out"),
        h("Ugh, what a week", .chat, .small, "A kind word, briefly"),
        h("Need a bedtime story with a dragon who is scared of the dark", .ideas, .small, "Everyday make-believe")
    ]
}
#endif
