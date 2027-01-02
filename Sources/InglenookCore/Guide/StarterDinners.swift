import Foundation

// Dinners to start a week from, for a family with no recipes in yet (agreed 1 Jan 2027). Each is a short recipe for four
// written for Inglenook, so the shopping list, the amounts and the allergy check work from the first day. One is only
// put in the recipe book once it has been picked.

public enum StarterDinner: String, CaseIterable, Sendable, Hashable, Identifiable {
    case bolognese, roastChicken, fishFingers, chilli, tomatoPasta, curry, jackets, stirFry, sausageMash, salmon, omelette, fajitas,
         lentilSoup, cottagePie, chickpeaCurry, traybake

    public var id: String { rawValue }

    /// So that one kind of thing isn't two nights running.
    enum Kind: Sendable { case meat, poultry, fish, veg }

    public var title: String { about.title }
    public var minutes: Int { about.minutes }
    var kind: Kind { about.kind }

    private var about: (title: String, minutes: Int, kind: Kind) {
        switch self {
        case .bolognese: ("Spaghetti bolognese", 45, .meat)
        case .roastChicken: ("Roast chicken and potatoes", 100, .poultry)
        case .fishFingers: ("Fish fingers, potatoes and peas", 30, .fish)
        case .chilli: ("Chilli and rice", 45, .meat)
        case .tomatoPasta: ("Tomato and cheese pasta", 20, .veg)
        case .curry: ("Mild chicken curry", 35, .poultry)
        case .jackets: ("Jacket potatoes and beans", 75, .veg)
        case .stirFry: ("Chicken stir-fry and noodles", 20, .poultry)
        case .sausageMash: ("Sausages and mash", 40, .meat)
        case .salmon: ("Baked salmon and new potatoes", 30, .fish)
        case .omelette: ("Cheese omelette and salad", 20, .veg)
        case .fajitas: ("Chicken fajitas", 30, .poultry)
        case .lentilSoup: ("Lentil soup and bread", 35, .veg)
        case .cottagePie: ("Cottage pie", 75, .meat)
        case .chickpeaCurry: ("Chickpea and spinach curry", 30, .veg)
        case .traybake: ("Roast vegetable and bean traybake", 50, .veg)
        }
    }

    /// For four, as the recipe page shows it.
    public func recipe(now: Date) -> Recipe {
        Recipe(title: title, serves: 4, ingredients: IngredientParser.ingredients(from: lines), steps: steps, minutes: minutes,
               sourceNote: "From Inglenook's starter dinners", createdAt: now)
    }

    private var lines: String {
        switch self {
        case .bolognese: "400 g beef mince\n1 onion, chopped\n2 carrots, grated\n2 cloves garlic, crushed\n2 tins chopped tomatoes\n2 tbsp tomato purée\n350 g spaghetti\n1 tbsp oil"
        case .roastChicken: "1 whole chicken (about 1.6 kg)\n1 kg potatoes, in chunks\n4 carrots, in sticks\n1 head broccoli\n2 tbsp oil\n1 lemon"
        case .fishFingers: "12 fish fingers\n800 g potatoes, in wedges\n300 g frozen peas\n1 tbsp oil"
        case .chilli: "400 g beef mince\n1 onion, chopped\n1 red pepper, chopped\n2 cloves garlic, crushed\n1 tsp chilli powder\n1 tsp ground cumin\n1 tin chopped tomatoes\n1 tin kidney beans, drained\n300 g rice\n1 tbsp oil"
        case .tomatoPasta: "350 g pasta\n1 onion, chopped\n2 cloves garlic, crushed\n2 tins chopped tomatoes\n100 g cheddar cheese, grated\n1 tbsp oil"
        case .curry: "500 g chicken breast, in pieces\n1 onion, chopped\n2 tbsp mild curry powder\n1 tin coconut milk\n200 g frozen peas\n300 g rice\n1 tbsp oil"
        case .jackets: "4 baking potatoes\n2 tins baked beans\n100 g cheddar cheese, grated\n1 cucumber, sliced"
        case .stirFry: "500 g chicken breast, in strips\n2 carrots, in thin sticks\n1 red pepper, sliced\n1 head broccoli, in small pieces\n2 cloves garlic, crushed\n3 tbsp soy sauce\n250 g egg noodles\n1 tbsp oil"
        case .sausageMash: "8 pork sausages\n1 kg potatoes\n100 ml milk\n300 g frozen peas\n1 onion, sliced\n1 tbsp oil"
        case .salmon: "4 salmon fillets\n750 g new potatoes\n250 g green beans\n1 lemon\n1 tbsp oil"
        case .omelette: "8 eggs\n100 g cheddar cheese, grated\n1 lettuce\n4 tomatoes\n4 slices bread\n1 tbsp oil"
        case .fajitas: "500 g chicken breast, in strips\n2 red peppers, sliced\n1 onion, sliced\n2 tsp smoked paprika\n1 tsp ground cumin\n8 tortilla wraps\n150 g natural yoghurt\n1 tbsp oil"
        case .lentilSoup: "250 g red lentils\n1 onion, chopped\n3 carrots, chopped\n2 sticks celery, chopped\n1 tin chopped tomatoes\n1 vegetable stock cube\n4 slices bread\n1 tbsp oil"
        case .cottagePie: "500 g beef mince\n1 onion, chopped\n3 carrots, chopped\n2 tbsp tomato purée\n1 beef stock cube\n1 kg potatoes\n100 ml milk\n200 g frozen peas\n1 tbsp oil"
        case .chickpeaCurry: "2 tins chickpeas, drained\n1 onion, chopped\n2 cloves garlic, crushed\n2 tbsp mild curry powder\n1 tin chopped tomatoes\n1 tin coconut milk\n200 g spinach\n300 g rice\n1 tbsp oil"
        case .traybake: "2 red peppers, in chunks\n2 courgettes, in chunks\n1 red onion, in wedges\n400 g cherry tomatoes\n2 tins butter beans, drained\n2 cloves garlic, crushed\n2 tbsp oil\n4 slices bread"
        }
    }

    private var steps: [String] {
        switch self {
        case .bolognese: ["Fry the onion, carrots and garlic in the oil until soft.", "Add the mince and brown it all over.", "Stir in the tomatoes and purée, and simmer for 25 minutes.", "Cook the spaghetti as the packet says, and serve with the sauce."]
        case .roastChicken: ["Heat the oven to 190°C, or 170°C fan.", "Roast the chicken as its label says, about 90 minutes, with the lemon halved inside.", "Toss the potatoes in the oil and roast them beside it for the last hour. Boil the carrots and broccoli near the end.", "Check the juices run clear and no meat is pink, then rest it for 10 minutes before carving."]
        case .fishFingers: ["Toss the wedges in the oil and bake at 200°C for 25 minutes.", "Bake the fish fingers as the packet says.", "Boil the peas for 3 minutes."]
        case .chilli: ["Fry the onion, pepper and garlic in the oil until soft.", "Add the mince and brown it all over, then stir in the spices.", "Add the tomatoes and beans, and simmer for 25 minutes.", "Cook the rice as the packet says."]
        case .tomatoPasta: ["Fry the onion and garlic in the oil until soft.", "Add the tomatoes and simmer while the pasta cooks.", "Stir the pasta into the sauce with the cheese on top."]
        case .curry: ["Fry the onion in the oil until soft, then add the curry powder.", "Add the chicken and fry for 5 minutes.", "Pour in the coconut milk and simmer for 15 minutes, until no meat is pink. Add the peas for the last 3.", "Cook the rice as the packet says."]
        case .jackets: ["Prick the potatoes and bake at 200°C for about an hour, until soft inside.", "Warm the beans.", "Serve with the cheese and cucumber."]
        case .stirFry: ["Cook the noodles as the packet says, and drain.", "Stir-fry the chicken in the oil over a high heat until no meat is pink.", "Add the vegetables and garlic, and fry for 4 minutes.", "Add the noodles and soy sauce, and toss until hot."]
        case .sausageMash: ["Cook the sausages as the packet says, until no pink is left.", "Boil the potatoes until soft, then mash with the milk.", "Fry the onion in the oil until brown. Boil the peas for 3 minutes."]
        case .salmon: ["Boil the potatoes for 20 minutes, with the beans in for the last 5.", "Bake the salmon with the oil and some lemon at 200°C for 12 to 15 minutes, until it flakes."]
        case .omelette: ["Beat the eggs. Cook in the oil, half at a time, until set.", "Add the cheese and fold over.", "Serve with the lettuce, tomatoes and bread."]
        case .fajitas: ["Toss the chicken in the spices and fry in the oil for 8 minutes, until no meat is pink.", "Add the peppers and onion, and fry for 5 minutes.", "Serve in the wraps with the yoghurt."]
        case .lentilSoup: ["Fry the onion, carrots and celery in the oil until soft.", "Add the lentils, tomatoes, stock cube and 1.2 litres of water.", "Simmer for 20 minutes, until the lentils are soft. Serve with the bread."]
        case .cottagePie: ["Fry the onion and carrots in the oil, then brown the mince.", "Add the purée, stock cube and 300 ml of water, and simmer for 20 minutes.", "Boil the potatoes until soft, and mash with the milk.", "Top the mince with the mash and bake at 200°C for 25 minutes. Serve with the peas."]
        case .chickpeaCurry: ["Fry the onion and garlic in the oil until soft, then add the curry powder.", "Add the chickpeas, tomatoes and coconut milk, and simmer for 15 minutes.", "Stir in the spinach until it wilts. Cook the rice as the packet says."]
        case .traybake: ["Heat the oven to 200°C.", "Toss the vegetables and garlic in the oil, and roast for 30 minutes.", "Stir in the beans and roast for 10 minutes more. Serve with the bread."]
        }
    }
}

extension MealBook {
    /// The recipe for one, from the book if something of that name is in it, or put in now. Nil with no room.
    mutating func keep(_ dinner: StarterDinner, now: Date) -> Recipe? {
        if let there = recipes.first(where: { MealText.folded($0.title) == MealText.folded(dinner.title) }) { return there }
        return try? save(dinner.recipe(now: now))
    }
}

/// A week's dinners, from the nights, the time there is, and what goes down well.
enum DinnerGuide {
    static func people(_ answers: GuideAnswers, in world: GuideWorld) -> [FamilyProfile] {
        let all = world.people, picked = all.filter { answers.has($0.id.uuidString, for: .who) }
        return picked.isEmpty ? all : picked
    }

    /// Those that suit everyone eating, by what their profiles say: nothing named as an allergy, a diet or a dislike.
    static func suits(_ people: [FamilyProfile], now: Date) -> [StarterDinner] {
        StarterDinner.allCases.filter { dinner in
            var book = MealBook.empty
            guard let recipe = book.keep(dinner, now: now) else { return false }
            let dish = Dish(recipeID: recipe.id, title: recipe.title, eaters: people.map(\.id))
            return !MealCheck.warnings(for: dish, in: book, people: people).contains { $0.kind != .notKnown }
        }
    }

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        let all = world.people
        var questions: [GuideQuestion] = []
        if all.count > 1 {
            questions.append(GuideQuestion(.who, "Who usually eats dinner at home?", "Everyone, if you skip this.", kind: .many,
                                           all.map { GuideChoice($0.id.uuidString, $0.name) }))
        }
        questions += [
            GuideQuestion(.days, "Which nights do you want planned?", "Leave a night or two for leftovers, or a takeaway.", kind: .many,
                          WorkoutGuide.week.map { GuideChoice(String($0), world.calendar.standaloneWeekdaySymbols[$0 - 1]) } + [.unsure]),
            GuideQuestion(.minutes, "How long do you have to cook on a weeknight?", "From starting to sitting down. Weekends can take longer.", [
                GuideChoice("20", "About 20 minutes"), GuideChoice("30", "About half an hour"), GuideChoice("45", "About 45 minutes"),
                GuideChoice("any", "As long as it takes"), .unsure
            ])
        ]
        let suit = suits(people(answers, in: world), now: world.now)
        if !suit.isEmpty {
            questions.append(GuideQuestion(.liked, "Which of these go down well?", "Tick any. They become favourites, and the week is made from them first. "
                                               + "Any with an allergy, a diet or a dislike you've told Inglenook about are left out.", kind: .many,
                                           suit.map { GuideChoice($0.rawValue, $0.title, "\($0.minutes) minutes") }))
        }
        return questions
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        let eating = people(answers, in: world), suit = suits(eating, now: world.now)
        let liked = suit.filter { answers.has($0.rawValue, for: .liked) }
        let picked = Set(WorkoutGuide.week.filter { answers.has(String($0), for: .days) })
        // Not sure is the five weeknights.
        let nights = picked.isEmpty ? Set(2...6) : picked
        let limit: Int? = answers.one(.minutes) == "any" ? nil : answers.one(.minutes).flatMap(Int.init) ?? 30
        // Today counts until it is too late to shop for it.
        let first = world.calendar.component(.hour, from: world.now) < 15 ? 0 : 1
        let ids = eating.map(\.id)

        var used = Set<StarterDinner>(), last: StarterDinner.Kind?, items: [GuideItem] = []
        for offset in first..<(first + 7) {
            let date = world.day(after: offset), weekday = world.calendar.component(.weekday, from: date)
            let stamp = MealDay.stamp(date, calendar: world.calendar)
            guard nights.contains(weekday), world.vault.meals.plan.meal(on: stamp, at: .dinner) == nil else { continue }
            let isWeekend = weekday == 1 || weekday == 7
            let most = isWeekend ? Int.max : limit ?? Int.max
            let free = (liked + suit.filter { !liked.contains($0) }).filter { !used.contains($0) && $0.minutes <= most }
            guard let dinner = free.first(where: { liked.contains($0) && $0.kind != last }) ?? free.first(where: liked.contains)
                ?? free.first(where: { $0.kind != last }) ?? free.first else { continue }
            used.insert(dinner)
            last = dinner.kind
            let eaters = world.vault.meals.usualEaters(on: stamp, at: .dinner, people: ids, calendar: world.calendar)
            guard !eaters.isEmpty || ids.isEmpty else { continue }
            let portions = eaters.isEmpty ? "" : ", for \(eaters.count == 1 ? "1 person" : "\(eaters.count) people")"
            items.append(GuideItem("dinner-\(stamp)", in: "Dinners", dinner.title,
                                   value: "\(world.calendar.standaloneWeekdaySymbols[weekday - 1]), \(dinner.minutes) minutes\(portions)",
                                   .dinner(dinner, day: stamp, eaters: eaters)))
        }
        items += liked.filter { world.vault.meals.favourite(named: $0.title) == nil }.map {
            GuideItem("favourite-\($0.rawValue)", in: "Favourites", $0.title, .favourite($0))
        }
        return items
    }
}
