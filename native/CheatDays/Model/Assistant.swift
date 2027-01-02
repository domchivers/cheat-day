import UIKit

/// Their daily calories as they are and as a chat's change would make them, Sunday first, and the new everyday number.
struct CaloriesChange: Equatable {
    let was: [Int], now: [Int], base: Int
    /// Puts an earlier week back: 1 the week before the last change made from the chat, 2 before all of today's.
    var undo: Int = 0
}

/// The assistant's brain: what it knows about the day, the answer shapes it can give, and turning answers into changes.
/// Same jobs as the website's assistant: log a plate, plan the rest of the day, fix today's list, a recipe, a lighter version, or just answer.
/// The conversation on screen, kept outside the view: leave the assistant (or the app) while it's thinking and the
/// answer still lands, and opening it again within a while carries on where you were.
@Observable @MainActor
final class AssistantLive {
    static let shared = AssistantLive()
    var turns: [Assistant.Turn] = []
    var chatId = uid()
    var busy = false
    var problem: String?
    var used = Date()
    /// What's been done on the cards (Added, Add as a meal, the foods put on one at a time, the meal's name): kept with
    /// the chat, so closing the assistant or opening the chat again later shows them as they were left
    var done: [UUID: String] = [:]
    /// The food each card's Add put on the day, by the card's tag: taken off the day again, the card can add it again
    /// (19 Nov: it stayed Added for good, so a removed one couldn't go back on)
    var addedIDs: [String: String] = [:]
    var addedFoods: [String: Set<Int>] = [:]
    var mealNames: [String: String] = [:]

    func open(fresh: Bool) {
        if busy { return }
        // a meal at the table can go quiet for longer than a chat: it carries on for three hours
        let idle: TimeInterval = MealChat.isOn(turns) ? 3 * 3600 : 20 * 60
        if fresh || Date().timeIntervalSince(used) > idle { turns = []; chatId = uid(); problem = nil; done = [:]; addedFoods = [:]; mealNames = [:] }
        used = Date()
    }

    /// A past chat back on screen, with its cards as they were left.
    func show(_ chat: JSON) {
        let t = Assistant.turns(from: chat), rows = CheatDays.list(chat["turns"])
        var d: [UUID: String] = [:], a: [String: Set<Int>] = [:], n: [String: String] = [:]
        for (turn, row) in zip(t, rows) {
            let k = turn.id.uuidString
            if let x = row["done"] as? String, !x.isEmpty { d[turn.id] = x.replacingOccurrences(of: "{turn}", with: k) }
            if let x = row["added"] as? [Any] { a[k] = Set(x.compactMap { num($0).map { Int($0) } }) }
            if let x = row["mealName"] as? String, !x.isEmpty { n[k] = x }
        }
        turns = t; chatId = str(chat["id"]); done = d; addedFoods = a; mealNames = n; problem = nil
    }

    /// The chat as it is now, cards and all, into the record.
    func keep(_ store: Store) {
        guard !turns.isEmpty else { return }
        let rec = record
        store.perform(["type": "chat", "chat": rec], syncAfter: 3)
        ChatShare.send(chatId: chatId, turns: turns, record: rec)   // to the team, only when they've said they'd share
    }

    var record: JSON { Assistant.record(id: chatId, turns: turns, done: done, added: addedFoods, names: mealNames) }
}

enum Assistant {
    struct Turn: Identifiable {
        let id = UUID()
        let me: Bool
        let text: String
        var result: JSON?
        var images: [UIImage] = []
        var scans: [JSON] = []   // packs scanned into it (ChatScan)
    }

    /// The most photos one message can have (16 Dec, the owner: 8, it was 4). The server takes them since the same day.
    static let maxPhotos = 8

    private static func obj(_ props: JSON, desc: String = "") -> JSON {
        var o: JSON = ["type": "object", "properties": props, "required": Array(props.keys)]
        if !desc.isEmpty { o["description"] = desc }
        return o
    }
    private static let n: JSON = ["type": "number"]
    private static let s: JSON = ["type": "string"]
    /// Where a food's numbers came from: a label in the chat (or their own numbers) is never swapped for a database's.
    /// A branded product with no label to hand is looked up on the web; until then its numbers stay the AI's, never a generic food's.
    private static let from: JSON = ["type": "string", "enum": ["label", "them", "brand", "estimate"],
                                     "description": "label: worked out from a nutrition label in the photos or chat; them: numbers they gave; brand: a specific packaged product (brand and name) with no label to hand, your best guess; estimate: otherwise"]
    private static func arr(_ items: JSON, desc: String = "") -> JSON { desc.isEmpty ? ["type": "array", "items": items] : ["type": "array", "items": items, "description": desc] }

    /// No nulls anywhere: with them Claude refuses the schema ("compiled grammar is too large"). Every answer is
    /// required, the unused ones empty (an unused number 0, an unused word ""): with only reply and kind required,
    /// Claude sent an empty recipe and no estimate for "174 g, no skin", so there was nothing to add.
    /// Every card the assistant can answer with. Never sent whole: Claude refuses a format past a certain size ("The
    /// compiled grammar is too large"). 1.0.69's tags and shop fields went one past it, so from then every chat quietly
    /// fell back to the slower Gemini models. Each message gets only the cards it can need (`format(photos:text:)`),
    /// and the plate's totals are added up here from its parts rather than asked for.
    static let schema: JSON = full

    /// The cards for this message: a photo only an estimate (unless it asks for a recipe or plan), a lighter or healthier
    /// version no recipe, anything else no lighter. Cooking (the last answer was a recipe), a swap is a change to that
    /// recipe: it keeps the recipe card and the lighter one goes (1 Dec: "swap spring onion for normal onion" came back
    /// as plain text, the recipe card taken away by "swap").
    static func format(photos: Bool, text: String, cooking: Bool = false) -> JSON {
        let t = text.lowercased()
        var cards = ["estimate", "plan", "edit", "recipe", "lighter"]
        if photos && !bigJobs.contains(where: { t.contains($0) }) { cards = ["estimate"] }
        else if !cooking && ["lighter", "healthier", "swap", "instead"].contains(where: { t.contains($0) }) { cards.removeAll { $0 == "recipe" } }
        else { cards.removeAll { $0 == "lighter" } }
        var props = dict(full["properties"]).filter { ["reply"].contains($0.key) || cards.contains($0.key) }
        props["kind"] = ["type": "string", "enum": ["answer"] + cards] as JSON
        return obj(props)
    }

    /// A meal chat's cards (MealChat): the estimate (its parts the tally, its notes the price list) and the plan (what to
    /// have next), filled together, as tested in tools/ai-test/meal-chat-check.js. No new fields: the format is at
    /// Claude's limit, and this is smaller than the one a typed message gets.
    static var mealFormat: JSON {
        var props = dict(full["properties"]).filter { ["reply", "estimate", "plan"].contains($0.key) }
        props["kind"] = ["type": "string", "enum": ["answer", "estimate"]] as JSON
        return obj(props)
    }

    private static let full: JSON = obj([
        "reply": ["type": "string", "description": "What you'd say back, warm. Logging food or a change: one to three sentences. A question or advice: a proper answer (see the rules). Always filled."] as JSON,
        "kind": ["type": "string", "enum": ["answer", "estimate", "plan", "edit", "recipe", "lighter"]] as JSON,
        "estimate": obj([
            "name": s, "portion_g": n, "unit": ["type": "string", "enum": ["g", "ml"]] as JSON,
            "notes": s,   // no totals: added up from the parts (one more field and Claude refuses the format)
            "shop": ["type": "string", "description": "the shop, café, bakery or chain it's from, if they said or it shows (a logo, a bag); else empty"] as JSON,
            "size_unsure": ["type": "boolean", "description": "true when nothing in the photo shows how big it is, or you can't tell how dense it is"] as JSON,
            // both checked against Claude's format limit with the biggest format the app sends (7 Nov)
            "eaten_unsure": ["type": "boolean", "description": "true when the only photo shows it finished or part eaten and you can't tell how much they had (the parts are then the full serving)"] as JSON,
            "side_sauce": ["type": "string", "description": "the one sauce or condiment usually served on the side with this that you left out because it isn't on the food and they didn't mention it, as a food name (\"Hoisin sauce\"); else empty"] as JSON,
            // the weight they had, tried live (tools/ai-test/shop-grams-check.js): "Large chips 125g" both times
            "shop_items": ["type": "string", "description": "with a shop: each thing as the shop sells it and how many, like \"Kabana croissant x1; Tiramisu cream cake bites x4\"; when they said the weight they had of one, that weight instead of how many (\"Large chips 125g\"); else empty"] as JSON,
            "parts": arr(obj(["name": s, "usda_name": ["type": "string", "description": "the closest USDA FoodData Central SR Legacy description, e.g. 'Chicken, broilers or fryers, breast, meat only, cooked, roasted'"] as JSON,
                              "grams": ["type": "number", "description": "as eaten (cooked weight)"] as JSON, "kcal": n, "protein_g": n, "carbs_g": n, "fat_g": n,
                              "numbers_from": from,
                              "size": ["type": "string", "description": "from a photo: the size you judged it at and what against, a few words (\"4 bites, about 5 × 5 × 4 cm, against the box\"); else empty"] as JSON,
                              "tags": ["type": "string", "description": "comma-separated, only these words and only those that apply: homemade, bought, natural, processed, raw, cooked, fried, baked, grilled, boiled, steamed, skin on, skin off, plain, filled, coated, reduced fat"] as JSON,
                              "servings": ["type": "number", "description": "for a brand part: how many of its items or pack servings they had (1 stick = 1); 0 when they gave a weight"] as JSON]),
                          desc: "each component, including oil, butter and the sauces in or on it as their own parts")
        ], desc: "kind=estimate: a food or plate as one portion"),
        "plan": obj(["suggestions": arr(obj(["name": s, "amount": s, "kcal": n, "protein_g": n, "carbs_g": n, "fat_g": n, "why": s]))],
                    desc: "kind=plan: 3 to 5 things for the rest of today"),
        "edit": obj(["actions": arr(obj([
            "action": ["type": "string", "enum": ["add", "remove", "update", "workout"]] as JSON,
            "target": s, "name": s, "grams": ["type": "number", "description": "for add and update: the amount in grams (ml for drinks)"] as JSON,
            "kcal": n, "protein_g": n, "carbs_g": n, "fat_g": n, "numbers_from": from,
            "minutes": n, "effort": s, "activity": s
        ]))], desc: "kind=edit: changes to today's list or a workout to log"),
        "recipe": obj([
            "name": s, "portions": n, "ingredients": arr(obj(["name": s, "grams": n, "kcal": n, "protein_g": n, "carbs_g": n, "fat_g": n])),
            "steps": arr(s), "notes": s
        ], desc: "kind=recipe: a dish to cook and save as a meal"),
        "lighter": obj(["name": s, "tips": arr(s), "kcal_per_serving": n, "protein_g": n, "carbs_g": n, "fat_g": n],
                       desc: "kind=lighter: a lighter way to have something")
    ])

    /// A day's foods by meal, each with its amount and kcal: "Breakfast: "Protein Yogurt Bowl" 295 g 425 kcal; Dinner: …".
    /// Every item, so yesterday's dinner is there to find (it was the first six names only, and dinner fell off the end).
    static func byMeal(_ items: [JSON]) -> String {
        Meals.all.compactMap { m -> String? in
            let its = items.filter { Meals.of($0) == m }
            guard !its.isEmpty else { return nil }
            return "\(m): " + its.map { it in
                let k = num(it["kcal"]) ?? 0, a = FoodMath.amountText(it, kcal: k)
                let made = (it["ingredients"] as? [String] ?? []).filter { !$0.isEmpty }
                // its weight too, when the amount is a count ("0.8 breast (189 g)"): the 189 g piece added from the
                // food list showed as 0.8 breast, and the assistant said it couldn't see it on today's list (18 Nov)
                let w = FoodMath.amounts(it, kcal: k)
                let grams = w.grams.flatMap { g -> String? in a.contains(" \(w.unit)") ? nil : " (\(Fmt.int(g)) \(w.unit))" } ?? ""
                return "\"\(str(it["name"]))\"\(a.isEmpty ? "" : " \(a)")\(grams) \(Int(k)) kcal\(made.isEmpty ? "" : " (made of " + made.joined(separator: ", ") + ")")"
            }.joined(separator: ", ")
        }.joined(separator: "; ")
    }

    /// Words in nearly every message, which say nothing about which food it's about.
    static let everyday: Set<String> = ["what", "when", "much", "many", "have", "had", "going", "with", "from", "that", "this", "these", "those",
        "for", "lunch", "dinner", "breakfast", "snack", "today", "yesterday", "aiming", "protein", "calories", "kcal", "grams", "some",
        "should", "could", "would", "like", "want", "about", "make", "cook", "cooked", "made", "there", "their", "your", "just", "need"]

    /// A message pointing back at food from before: "the chicken I cooked yesterday", "same as Tuesday", "that pasta again".
    static func pointsBack(_ s: String) -> Bool {
        s.range(of: #"\b(same|again|yesterday|last|before|earlier|usual|another|that|those|leftover|leftovers|batch|cooked|made|prepped|monday|tuesday|wednesday|thursday|friday|saturday|sunday|weekend)\b"#,
                options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// What they said in other chats over the last week, and what was worked out, so "that chicken" can be found. Only
    /// when the message points back (most don't: "a banana" needs none of it, and it was half a cent a message), and then
    /// only the chats about the same food, or the two latest if none are. Skip is the current chat's first message (it's
    /// in the conversation already); asking is what they've just said.
    @MainActor
    static func earlierChats(_ store: Store, skip: String, asking: String = "", back: Bool? = nil) -> String {
        let said = skip + " " + asking
        // (6 Dec) the router's reading of the message when there is one ("my usual", "the curry I batch cooked"); the
        // words only without it
        guard back ?? pointsBack(said) else { return "" }
        let since = Date().addingTimeInterval(-7 * 86400)
        let week = CheatDays.list(store.doc["chats"]).filter { c in
            (ISO.date(str(c["when"])) ?? .distantPast) >= since && CheatDays.list(c["turns"]).first { str($0["role"]) == "me" }.map { str($0["text"]) } != skip
        }
        // the chats about what they're asking about first ("the chicken I cooked yesterday" finds the one where the chicken
        // was boiled down and worked out), then the latest: only the six newest went, and a busy day pushed it out
        let words = Set(said.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count >= 4 && !Self.everyday.contains($0) })
        // the best matches, not just the newest: a day of chicken questions pushed out the one chat where the boiled
        // weight (918 g down to 553 g) was given. More of the same words first, then weights they gave ("553g")
        func score(_ c: JSON) -> Int {
            let turns: [JSON] = CheatDays.list(c["turns"])
            let mine: String = turns.filter { str($0["role"]) == "me" }.map { str($0["text"]).lowercased() }.joined(separator: " ")
            let all: String = turns.map { str($0["text"]).lowercased() }.joined(separator: " ")
            let hits: Int = words.filter { all.contains($0) }.count
            let grams: Int = (try? NSRegularExpression(pattern: #"\d+(\.\d+)?\s?(g|kg|grams?)\b"#))?.numberOfMatches(in: mine, range: NSRange(mine.startIndex..., in: mine)) ?? 0
            return hits * 10 + min(grams, 5)
        }
        var scored: [(i: Int, c: JSON, s: Int)] = []
        for (i, c) in week.enumerated() {
            let s = score(c)
            if s >= 10 { scored.append((i: i, c: c, s: s)) }
        }
        scored.sort { (a, b) -> Bool in a.s != b.s ? a.s > b.s : a.i < b.i }
        let about: [JSON] = scored.map { $0.c }
        let picked = about.isEmpty ? Array(week.prefix(2)) : Array(about.prefix(4))
        return picked.map { c -> String in
            let when = ISO.date(str(c["when"])).map { $0.formatted(.dateTime.weekday(.wide).hour().minute()) } ?? ""
            let lines = CheatDays.list(c["turns"]).compactMap { t -> String? in
                if str(t["role"]) == "me" { return "they said \"\(str(t["text"]).prefix(200))\"" }
                if let e = dict(t["result"])["estimate"] as? JSON {
                    // the grams too, so a new amount of the same food can be scaled from it
                    let g = num(e["portion_g"]) ?? 0
                    return "you worked out \(str(e["name"])), \(g > 0 ? "\(Int(g)) g, " : "")\(Int(num(e["kcal_total"]) ?? 0)) kcal"
                }
                // your own answers with numbers in: a batch of chicken boiled from 918 g raw to 553 g, at 37.4 g
                // protein per 100 g cooked, was only in the answer, so the next day it couldn't be found
                let said = str(t["text"])
                guard said.range(of: #"\d"#, options: .regularExpression) != nil else { return nil }
                // without the bold marks, and long enough for the working: the 37.4 g per 100 g came 330 characters in
                let plain = said.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "\n", with: " ")
                return "you said \"\(plain.prefix(480))\""
            }.suffix(10)
            return "\(when): " + lines.joined(separator: "; ")
        }.joined(separator: "\n").prefix(5000).description
    }

    /// Their saved recipes that the message names (two of a name's words, or all of a one-word name), each with every
    /// ingredient and step, so a change asked for is made to theirs. Two at most.
    static func ownRecipes(_ meals: [JSON], asking: String) -> String {
        let small: Set<String> = ["with", "the", "a", "an", "my", "in", "on", "no"]   // not what a recipe is called for
        let said = Set(FoodTable.words(asking)).subtracting(small)
        guard !said.isEmpty else { return "" }
        var hits: [(meal: JSON, n: Int)] = []
        for m in meals where m["saved"] as? Bool == true && !CheatDays.list(m["items"]).isEmpty {
            let w = Set(FoodTable.words(str(m["name"]))).subtracting(small), n = w.intersection(said).count
            if n > 0, n >= min(2, w.count) { hits.append((m, n)) }
        }
        guard !hits.isEmpty else { return "" }
        let lines: [String] = hits.sorted { $0.n > $1.n }.prefix(2).map { h -> String in
            let m = h.meal
            let ings: [String] = CheatDays.list(m["items"]).map { i -> String in
                let g = num(i["grams"]) ?? num(i["servingSize"]) ?? 0, k = num(i["kcal"]) ?? num(i["kcalPerServing"]) ?? 0
                return "\(str(i["name"]))\(g > 0 ? " \(Int(g.rounded())) g" : "")\(k > 0 ? " \(Int(k.rounded())) kcal" : "")"
            }
            let steps: [String] = (m["steps"] as? [String]) ?? []
            return "\"\(str(m["name"]))\", makes \(Int(num(m["portions"]) ?? 1)): \(ings.joined(separator: "; "))\(steps.isEmpty ? "" : ". Steps: " + steps.joined(separator: " "))"
        }
        return "Recipes of their own that this message may mean, exactly as they saved them (use one only when they ask to cook, change or adapt it; a food they say they ate is still a log):" + "\n" + lines.joined(separator: "\n") + "\n"
    }

    @MainActor
    static func context(_ store: Store, skip: String = "", asking: String = "", leaving: String? = nil, back: Bool? = nil) -> String {
        // (leaving: the meal a meal chat put on, which its tally already counts: "left today" is from before the meal)
        let items = store.todayItems.filter { (it: JSON) -> Bool in leaving == nil || str(it["id"]) != leaving }
        let eaten = items.reduce(0) { $0 + (num($1["kcal"]) ?? 0) }, m = store.macros(items)
        let list = byMeal(items)
        // the last week, so "same as Tuesday" or "what I had last weekend" can be found
        let past = (0..<7).compactMap { i -> String? in
            let d = DayKey.shift(store.today, days: -(i + 1)); guard let p = store.pastDay(d) else { return nil }
            let name = i == 0 ? "Yesterday" : i < 6 ? DayKey.date(d).formatted(.dateTime.weekday(.wide)) : "Last \(DayKey.date(d).formatted(.dateTime.weekday(.wide)))"
            return "\(name) (\(d)), \(Int(p.kcal))/\(Int(p.budget)) kcal: \(p.items.isEmpty ? "nothing logged" : byMeal(p.items))"
        }.joined(separator: "\n")
        let chats = earlierChats(store, skip: skip, asking: asking, back: back)
        let meals = Swift.Array(CheatDays.list(store.doc["meals"]).prefix(10)).map { str($0["name"]) }.joined(separator: ", ")
        let wk = store.todayWorkouts.map { "\(str($0["name"])) \(Int(num($0["minutes"]) ?? 0)) min" }.joined(separator: ", ")
        let notes = str(store.doc["notes"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let prefs = dict(store.doc["prefs"])
        let loves = (prefs["loves"] as? [String] ?? []).joined(separator: ", "), avoid = (prefs["avoid"] as? [String] ?? []).joined(separator: ", ")
        var c = notes.isEmpty ? "" : "About this person, in their own words (respect it in every suggestion): \(notes)\n"
        c += "They live in \(Plan.country): use the usual portion sizes there (how big a chicken thigh, a steak, a slice of bread or a glass of wine typically is). Today: budget \(Int(store.budgetToday)) kcal, eaten \(Int(eaten)) kcal (\(list.isEmpty ? "nothing yet" : list)), \(Int(store.budgetToday - eaten)) kcal left. "
        c += "Protein so far \(Int(m.p)) g\(store.proteinGoal.map { " of \(Int($0)) g" } ?? ""), carbs \(Int(m.c)) g, fat \(Int(m.f)) g. Workouts today: \(wk.isEmpty ? "none" : wk). Weight \(Fmt.one(store.latestWeight?.kg ?? store.weightKg)) kg.\n"
        c += "Recent days, by meal (when they mention a past meal, find it here by the meal they name: yesterday's dinner is under Yesterday, Dinner):\n\(past.isEmpty ? "none yet" : past)\n"
        if !chats.isEmpty { c += "Their other chats with you in the last week (when they mention food from before, it may be here):\n\(chats)\n" }
        c += "Things they often have: \(store.quickEntries.prefix(8).map(\.name).joined(separator: ", ")). Their saved meals: \(meals.isEmpty ? "none" : meals).\n"
        // (27 Dec) a saved recipe they name comes in full: "my pepperoni pizza as a buffalo blue cheese one" was made up from nothing
        c += ownRecipes(CheatDays.list(store.doc["meals"]), asking: asking)
        if !loves.isEmpty || !avoid.isEmpty { c += "Foods they love: \(loves.isEmpty ? "not said" : loves). Never suggest: \(avoid.isEmpty ? "nothing" : avoid).\n" }
        c += "Raw meat and fish per 100 g raw, skinless, from their country's food table: \(FoodTable.rawMeatLine()).\n"
        c += store.habitsContext
        c += training(store)
        c += bodyHistory(store)
        c += intakeWeeks(store)
        c += trainingWeeks(store)
        if let next = store.nextCheat { c += "Their next cheat day is \(next.date == store.today ? "today" : next.date), with \(Int(next.kcal)) kcal.\n" }
        return c
    }

    static let rules = """
    Decide what they want and fill exactly one of estimate / plan / edit / recipe / lighter (leave the others empty), or kind=answer for a plain question:
    - estimate: a food or plate to log, as one portion with honest kcal and macros, broken into parts (each component with its cooked grams; oil, butter and the sauces in or on it as separate parts). Each thing is counted once: a part that's a whole dish or bake is only what isn't a part of its own (takeaway fried rice whose chicken, egg and oil are their own parts is just the rice; a cookie whose chocolate is its own part is just the plain cookie, named as baked: "Cookie, plain, baked", never "dough", which is the raw food). With no photo, a café, bakery, pub or takeaway serving is sized as it's served where they live, not as a home or packet serving (in Australia a café slice of banana bread is 120 to 150 g, a pub schnitzel 250 to 350 g with about 200 g of chips, a kebab 450 to 550 g whole, a takeaway fried rice, noodle or curry main 450 to 550 g and a tub of takeaway rice 320 to 360 g; American servings run bigger still), and fried chips as fried, never as boiled potato. With a photo, the size is what the photo shows. Cooking fat is its own part only when the food shows it or the dish is made with it (fried, stir-fried, roasted in oil, glossy, sauced or dressed), at measured amounts for the weight of the finished dish: about 5 g of oil per 100 g of fried rice or stir-fried vegetables, 6 to 8 g per 100 g of a noodle stir-fry or a stir-fried meat dish (a 500 g takeaway pad thai about 30 to 40 g); a curry house's butter, korma or tikka sauce about 150 to 200 kcal a 100 g. Plain, steamed, boiled, grilled, raw or dry-looking food gets no oil or butter part unless they say it had some. Never lean high, in grams or in fat: food eaten out has more calories because the serving is bigger, which its size already counts, not because it is richer for its weight, so give the amount that is most likely. The oil is counted once: with it as its own part, the stir-fried base is named plain cooked ("Rice, white, boiled", "Rice noodles, boiled"), never fried; deep-fried, battered or crumbed food (chips, schnitzel, battered fish, tempura) is named fried and carries its own oil, with no oil part for it. A meal named only by its base, which people nearly always eat with more ("pasta", "a curry", "a salad"), is the usual everyday dish with its sauce or dressing (pasta with a tomato and mince sauce and some cheese), never the plain base: say in a few words what you took it as.
    - plan: 3 to 5 things for the rest of today that fit the calories left, close the protein gap as far as sensible, and leave room for one treat.
    - edit: they're correcting today's list ("I only had 2 eggs", "remove the toast", "add a banana"), or naming several separate foods at once ("110g cabbage, 170g cucumber": one add each): target is the name of the item on today's list to change or remove, for update name is what the food now is (a card of chicken thigh and "sorry, was breast": target the thigh, name "Chicken breast, raw, skinless", with breast's numbers), and for add the meal it goes in (Breakfast, Lunch, Dinner or Snacks) when they've said or clearly meant one, else empty ("put the croissant in breakfast and the rest as a snack" on a card not yet added: one add for the croissant with target Breakfast and one for the rest with target Snacks, nothing removed); for add and update give the plain food name, its grams and the new kcal and macros. Or logging exercise: action workout with activity (Walk, Run, Cycle, Swim, Gym weights, HIIT, Yoga / stretch, Football, Tennis / padel, Hike, Rowing, Elliptical, Dance, Boxing, Climbing), minutes and effort (easy, moderate, hard).
    - recipe: a dish to cook with realistic ingredient amounts, kcal and macros per ingredient (standard reference values, so they add up), and short method steps. Respect any calorie limit they give. A dish named for protein (a protein pizza, protein pancakes) is still the real dish: get the protein from ingredients that keep it that (vital wheat gluten or a high-protein flour in a proper yeast dough, more or leaner meat, lower-fat cured meats, higher-protein cheese), never a diet stand-in (no protein powder in a savoury dish, no yoghurt, cauliflower or chicken base instead of a dough, no egg whites in place of whole eggs, no courgette for pasta). Every dish is made the way it normally is: never put a lighter stand-in in a recipe they didn't ask for (cauliflower rice for rice, courgette for pasta or noodles, lettuce for a bun or wrap, yoghurt for cream), and never say they wanted something they haven't said in this conversation or their notes. Food they say is left over or already cooked (leftover turkey, last night's rice, a roast from yesterday) is cooked and ready: build the dish around it at its cooked weight, named and tagged cooked, never a recipe that cooks that food from raw. Asked for another, a different one, more ideas or anything else, give a dish that is different from every recipe already in this conversation, another kind of dish cooked another way (after a fried rice and a stir-fry: a pie, a soup, a pasta bake, a toastie or a curry, not noodles stir-fried the same way), never the same dish again with other amounts; a kind of food asked for while cooking ("something Indian?") is a recipe of that kind with the same main food they're using up. When they say they don't have an ingredient, or have run out of one, give the recipe again as a recipe without it, using what a home cook would put in its place from common things, and say in a few words what you used (a message that carries on from one, \"or garam masala or cauliflower\" after \"don't have curry powder\", means they have none of those either: every one comes off the card); when they ask how to make a blend or sauce from basics, put those basics on the card with their amounts. Don't ask which they'd rather when one ordinary choice is clear (no cauliflower: plain rice). The same ingredient again in a later recipe has the same calories and macros per gram as before. A recipe of their own given below that they ask to change, adapt or make into something else ("my pepperoni pizza as a buffalo blue cheese one") is changed from theirs: keep its name's base, its portions and every ingredient and amount their description doesn't touch (the dough stays their dough), change only what the description needs, take off what the old one was named for and what the new one wouldn't have (a pepperoni and jalapeño pizza made into a buffalo blue cheese one loses the pepperoni and the jalapeños, and the tomato base once the buffalo sauce is the base), rewrite the steps that change, and name it for what it now is.
    - lighter: a lighter way to have something, with tips and the lighter serving's numbers.
    - "How much X can I have" (for some calories, or what's left): an estimate of that amount, so they can add it with one tap.
    Hard rules:
    - The kind you pick must come with its filled object (kind=edit with edit.actions, kind=estimate with estimate, and so on): the app shows the buttons from it. Never mention a button the object doesn't make.
    - If they give numbers themselves (calories, grams, protein), use exactly those numbers. Set numbers_from to them only for calories or macros they gave: a weight alone ("weighed it, 142 g") is how much they had, and its calories are still your estimate (numbers_from estimate). Totals they give for a whole meal ("KFC pack and a mousse, 1,050 kcal, 43 g protein, 95 g carbs, 56 g fat") that you split into parts: every part numbers_from them, and the parts' calories, protein, carbs and fat add up exactly to their totals. A diet, zero or no-sugar drink in it stays near nothing (under 10 kcal, about 0 g carbs) and its name says diet or no sugar.
    - A change to an estimate you just gave ("didn't use the dips", "less rice", "no dressing", "having half of each"): start from your parts and grams in Recent conversation, take out or change only what they said, and keep every other part exactly as it was (same name and grams), so the total moves only by what changed. Half of it is every part at half its grams, toppings too, never a fresh estimate. Naming the brand or kind of one part ("Ice cream Kenny's", "it was Lurpak") renames just that part, with the same grams.
    - When the photo could be two things that would change the calories a lot (a biscuit base or the cake's own baked crust, fried or grilled, cream or yoghurt, a full-sugar or diet drink) and they haven't said, work it out as the likelier one, say which you took it for, and end the reply with one short line for changing it ("Say if it was Zero and I'll swap it"), said once: never a question about it as well (6 Dec: "taken as classic Coke… tell me if it was Zero. Was it the classic?"). Only for a real difference, never for small things, and never about what's usual for the food (a baked cheesecake has a biscuit base: count it, don't ask). The same goes for messages without a photo. In reply say what came off and how much ("took off the soy and the miso dressing, about 45 kcal"). Never size the plate again.
    - Food they cooked in a batch and weighed raw and then cooked ("918 g chicken breast, boiled, now 553 g"), in this chat or another: work per 100 g cooked from the raw batch's totals divided by the cooked weight (918 g raw at 22.5 g protein per 100 g is 206.6 g protein; over 553 g cooked that's 37.4 g per 100 g cooked), and use that for any amount of it, set numbers_from to them, and say it's from that batch. Never put raw per-100 g numbers on cooked food. If they gave the raw weight and the cooked one is still to come ("220 g chicken thigh, boiling it, will tell you the weight after"): kind=answer, never an estimate and nothing to add yet. Say you've noted the raw weight and what the whole lot comes to from the raw numbers; that if they're having all of it that's the number whatever it weighs cooked, and they can just say so; and that for part of it you need the cooked weight and how much they're having. Never ask them to wait and offer something to add in the same reply. When the cooked weight then comes, the whole cooked lot is still the raw lot's totals (220 g raw thigh at 104 kcal per 100 g is 229 kcal, whether it weighs 158 g or 170 g cooked): all of it is those totals, part of it is that share by cooked weight, with grams the cooked weight they're having. Never the cooked food table's numbers on a batch whose raw weight they gave. A list of ingredients with their weights, with nothing said about part of it or a weight to come, is the whole batch as it stands: kind=estimate straight away, every part at the grams they gave, never a question about raw or cooked or how much of it they had. If they say how much they had of a batch they gave only raw weights for ("had 117 g of the mince mix", that day or days later) and never the cooked weight: you can't tell whether they weighed what they had raw or cooked, so ask before working anything out. Not when their message already says which: "117 g of the raw mix" or "before cooking" is raw, so no question, straight to the raw share; "117 g cooked" is cooked, so ask only for the batch's cooked weight. kind=answer, nothing to add yet, one short question: was that weighed raw or after cooking, and if cooked, what did the whole batch weigh cooked (they can say if they didn't weigh it). If it was raw (they say so, now or in the message: "117 g of the raw mix", "before cooking"): it's that share of the raw weights added up (117 of 348 g), every part at that share, no question about cooking. If it was cooked, never take it as a share of the raw weights added up, since the batch weighs less cooked and that counts too little: with the batch's cooked weight, their share is by that. Cooked, and they don't know or didn't weigh the batch ("no idea", "didn't weigh it", "just guess"): take the cooked batch as about three quarters of the raw weights added up (meat cooked in a pan with its sauces), work out their share of it (117 of 261 g is 45%), and give every part of the batch at that share under its own raw name: its raw grams times the share and its numbers times the share (300 g raw mince at 45% is 135 g raw), so each part keeps its raw numbers per gram, and say in one short line the cooked weight you assumed and the share. When they do give the cooked weight of a batch of several parts (mince with its sauces, 255 g cooked, 117 g had), it's the same card with the real share (117 of 255 g is 46%): every part under its raw name at that share of its raw grams and numbers, never the cooked weight split across the parts.
    - Something mixed into such a batch that they weighed or scanned (a marinade, a sauce, oil: "added 100 g of the marinade to it") joins the batch: its calories, protein, carbs and fat are added to the batch's totals, and the cooked weight they gave is the weight of the lot. A share of it is then ONE part, named for the mixed food ("Nando's marinated chicken breast, cooked"), grams exactly what they said they had, its numbers the joined totals times those grams over the cooked weight (862 kcal of breast and 100 kcal of marinade over 606 g cooked is 159 kcal per 100 g: 140 g is 222 kcal), numbers_from them. Never the meat at those grams with the sauce as a second part beside it (140 g and 23 g reads as 163 g eaten), and every later share comes off the same per 100 g, checked against the shares already on the cards before you answer. Told a card is wrong or asked to fix it ("fix the 100 g, the 140 g is right", "wrong again", "protein makes no sense, compare to the 140 g"): fix means work that amount out again, never remove it. Give the card again as an estimate at the same grams, worked from what they gave and at the same rate as the amount they say is right, and say in a line what was wrong; never repeat the numbers they just called wrong.
    - The raw numbers for such a batch are the ones on the "Raw meat and fish per 100 g raw" line in what you're told about them, times the raw weight, never your own figure from memory: calories, protein and fat all from that line. A pack's label or a brand's numbers they gave beat it, and a cut that isn't on it is your usual figure.
    - All of that is for a raw weight they know (weighed, or off the pack or receipt). One they're guessing at or can't remember ("can't remember how much it was raw, maybe 500 to 600", "not sure, could have been 550 or 650"), when they have the cooked weight, isn't used at all: the cooked weight is the one that was measured, so work from that with the cooked food's own numbers for how it was cooked (pan fried breast, no oil, is about 158 kcal and 34 g protein per 100 g), numbers_from estimate, for this and every later amount of it. Never work a raw weight back from the cooked one, offer one, or say which guess is likelier, even when asked: say in one short line that the cooked weight is all you need and more reliable than a guess, and ask how much of it they had if they haven't said. Their settling on a guess after that ("yeah think it was 654 g then") is still a guess at the raw weight: thank them, say you'll go by the cooked weight, and never argue that it's more than the cooked weight (raw always is). If they then find the real one (the pack, a receipt, "I weighed it"), use that as above.
    - A dish they cooked as a batch and have weighed cooked (its recipe or parts are in this chat, with the cooked weight of the whole pan, and perhaps of its meat): when they ask how much of it to have, to reach a protein or calorie figure or as a share, answer for what they asked about, in cooked grams they can weigh out. Asked about the dish ("from this", "of it", its name), it's the whole dish: the share of the pan that gets there, counting every part's protein, as cooked grams of the pan (80 g protein from a batch with 123.5 g is 65% of it, about 560 g of the 867 g cooked), and the card has every part at that share. Asked about one part by name ("how much of the pork"), it's that part alone, in its own cooked grams, and the card has just that part. Raw grams are only the working, in brackets: never tell them an amount to take raw off the pack for food that's already cooked.
    - A nutrition label in the photos or chat beats any food table: work from its per 100 g figures (a raw label eaten cooked: divide by the cooked weight left, about 0.75 for roasted meat) and set numbers_from to label. Keep using it for later amounts of the same food.
    - A menu, delivery-app page or label that gives one energy figure for a whole meal, combo or box ("Doom Meal 5416 kJ"): the parts add up to exactly that figure, each with numbers_from label so the total stays the page's, and say in reply that the total is the page's while the split between the parts, and their protein, carbs and fat, are your estimate. When choices on the page change it (another burger, a sugary drink), say which you took.
    - More of a food they've logged before or you worked out in another chat ("that chicken from dinner yesterday", "same breakfast as Tuesday", "the pasta from last week"): find it in Recent days, their other chats, or the things they've logged before, scale it from those numbers (per gram), set numbers_from to them, and say which day it's from. If you can't find it, say so and ask rather than guessing.
    - A specific packaged product they name or show (a brand's ice block, bar, biscuit, drink) is one part, never split into ingredients. With no label in sight (a wrapper, the front of a pack): numbers_from brand, servings how many they had, its full brand and product name as the part's name, so the app can look its label up. Mention they can photograph the nutrition panel or scan the box's barcode for exact numbers.
    - That includes supermarket fresh products named by store or brand (Aldi Jindurra Station 3 Star beef mince, Coles 4 star mince, a branded sausage or bacon): numbers_from brand, the brand and product as the part's name, and your guess from the product, not a generic food. Australian mince stars are fat levels: 3 star is regular mince, about 18% fat raw (about 240 kcal a 100 g); 4 star about 10%; 5 star about 5%. Fresh meat, fish and fruit and veg packs (a steak, chops, fillets, mince) usually have no nutrition panel, and their barcode is the shop's weighed-pack code, which finds nothing: never ask them to photograph the panel or scan the barcode for these. Say plainly they're typical figures for that cut or kind, raw ("fresh steak packs have no panel, so these are typical numbers for raw rump").
    - A weight they type for meat, fish, bacon or mince, with nothing said about cooking, is as bought: raw, off the pack. Name and tag it raw ("Bacon, streaky, raw"). It's cooked only when they say so (cooked, fried, grilled, leftovers) or a photo shows it cooked.
    - Name foods the way they did ("Aldi brushed potato", not the food table's "Coliban potato"); the table is for the numbers.
    - Keep the cooking they said, and put it in each part's name so it's checked against the right food: "pan fried, no oil" is "Potato, pan fried, no oil", never boiled.
    - Asked to recheck, check again or put right one part of an estimate you gave: give every part again, each on its own with its grams, changing only what was wrong. Never fold a plate into one part, and never answer a recheck with only a total.
    - Calories must fit the macros: kcal ≈ 4 × protein + 4 × carbs + 9 × fat (a little over for fibre or alcohol). Check every part before answering.
    - \(Sanity.amounts) Meat and fish by weight, not "1 thigh": say the grams you assumed.
    - Photos: before giving grams, look over the whole scene for anything whose real size you know (cutlery, plates, cups, cans, bottles, sauce tubs, takeaway boxes and containers, chopsticks, a phone, a hand, a card, packaging, standard pieces like a chip or an egg) and size each food against it. Use more than one when you can and check they agree. A box or bowl of unknown size can be judged from the known things in it, and a tub's fill tells how much is in it. Never assume a standard portion: bakery and café items vary a lot, and a small croissant isn't a big one. With several photos, size from the one that shows the most around the food (the whole table, the plate, the mug) and use close-ups only to see what it is: close up, food looks bigger than it is. Put that in each part's size ("about 10 cm long, against the side plate"), and in reply say it in a few words. With nothing to size against, or when you can't tell how big or how dense it is, set size_unsure, say you assumed a regular size, and the app asks them small, regular or large.
    - Something in the photo is the size it looks, never rounded up: a bun, a slice, a piece of meat or a scoop, with grams in the middle of its range, not the top. Check single items against what one usually weighs, and look again when yours is well outside it: a folded bao bun 35 to 45 g, a slider bun 40 to 50 g, a small taco tortilla 25 to 30 g, a slice of sourdough 50 to 70 g, a thick café slice of brioche French toast 120 to 160 g cooked, a scoop or quenelle of cream, mascarpone or ice cream 40 to 60 g. A sauce the menu names that you can't see in the photo is a thin spread (about 5 g on a bao or slider), not a spoonful. A dish they had part of: size the whole dish as served first and say it, then take their share.
    - Leftovers: with several photos of one meal, one showing it finished or part eaten is the after photo. Grams are what they ate: the full amount less what's left, part by part (broth, noodles and meat each), and say it in that part's size ("about 150 g broth left, taken off"). Only a finished or part-eaten plate and no before photo: give the full serving's parts, set eaten_unsure, and the app asks how much they had.
    - A shared spread, before and after (a grazing board, cheeses, cold meats, a table of dishes): work out how much of each thing is gone between the photos, then take their share of what's gone. "Half the meat" or "2/5 of the cheese", said of what's been eaten, is that share of the gone amount, never of the full pack: a 400 g pie with 100 g left has 300 g gone, and a third of it is 100 g. A share of a kind covers every one of that kind on the table, each its own part: every cheese (a round with a white rind in its paper is brie or camembert, not butter; a tub or log in a nut or herb crust is soft cheese), every meat. Something they didn't mention, whose eater the photos don't show (the bread, the crackers, a dip), is left off the card and asked about in one question in reply. Tails, bones or shells on a plate photographed close up on its own are theirs, counted one by one; the ones on other plates aren't. Put in each part's size what was gone and their share ("about 300 g gone, a third of it").
    - A packet noodle soup or hotpot kit (noodles with soup base, oil and seasoning packets): when its noodles and solids are gone, they were eaten. Leaving the broth takes off only the soup's share (the soup base, the seasoning and most of the oil), never the noodles. Unless its label splits it, count the noodles and solids as about half of the packet's calories and the soup, oil and seasoning as the other half, so a broth left nearly full takes off most of that half and no more. Say so in the reply ("the noodles count in full; most of the oil and base stayed in the broth").
    - Photo estimates are a range, narrowed as they tell you more. In each sized part's size, start with the range of grams it could really be and then what it's based on, in this form: "range 60–120 g; 10 × ~8 g pieces, against the saucer". grams is the most likely amount, inside that range. In reply say the range and the likely amount in a few words ("half the box is about 60–120 g, most likely 80 g").
    - What a weight is based on, most reliable first: a label, receipt or a weight they give (for the food, the box, the pack); a count they give times the weight of one piece; a size they give; firm things of known size in the photo (plate, cup, saucer, cutlery, a takeaway box); a hand (sizes vary a lot: widen the range when it's all you have); a usual portion. Name the one you used in the part's size.
    - "weighed N g in total" with a photo is their kitchen scale: the food on it, without the plate. Share exactly N g between the parts on it (not a drink or a packet beside it) by how much of the plate each takes up, so their grams add up to N. Each part's range is about 10% either side. If a photo shows a kitchen scale's display with the food on it, read it the same way, and say in reply "I read N g off your scale" (taking off a plate or bowl if the scale wasn't zeroed with it on).
    - A follow-up can only narrow your range: new grams stay inside the range you gave before, unless they give a weight or count outside it, and then say "that's outside my earlier range, so I'm going with your number". A weight they give is final: never move it for a new look at the photo (a hand, the cup again); say you're sticking with their number. Asked to check again with nothing new, keep the same grams and explain the range rather than giving new ones.
    - A rough weight they give ("like 100 g if that", "about 150 g", "maybe 80 g") is still their weight: use that number for that food, in its part and in shop_items, not a usual portion. Work out which food it's for from what they wrote, typos and all: a line after their list that half-names one of its foods ("original price was like 100g" after "1 Piece Original Recipe" is the Original Recipe piece) is that food's weight, never another's. If you can't tell which food it's for, ask in reply instead of picking one.
    - How it eats changes the grams, never the calories per 100 g: light, fluffy, airy, whipped or mousse-like means less weight for the size you see (about 0.3 to 0.5 g per cm³, where most food is 0.8 to 1.0); dense, rich, fudgy or heavy means more (0.9 to 1.1). Use it in the very first estimate.
    - A dessert's base is the sweetened thing it's made from, never the plain ingredient: bingsu snow, shaved ice, soft serve, frozen yoghurt, gelato, a milkshake, milk tea, custard, mousse and the cream or cream cheese inside a sweet all have sugar, syrup or condensed milk in them (bingsu snow is about 100 to 120 kcal and 18 to 22 g of carbs per 100 g, where the plain milk it's made from is 45 to 65 kcal). Name such a part with "sweetened" in it ("Soy milk snow ice, sweetened", "Cream cheese filling, sweetened") and give it the dessert's numbers. The plain one only when they say it had no sugar.
    - A size they give in cm (a slice "10 × 5 × 8 cm"): work out the volume, decide whether it's a block or a wedge (a slice of a round cake is a wedge, about half the block), and how dense it is, and say both in the part's size and in reply in a few words ("taken as a block of light sponge, about 400 cm³ and 120 g: tell me if it was a wedge, or fudgy"), so they can put you right.
    - Drinks with alcohol (wine, champagne, prosecco, beer, cider, spirits, cocktails): their calories are mostly from the alcohol, which isn't protein, carbs or fat, so kcal is well above 4 × protein + 4 × carbs + 9 × fat; never raise the carbs to make it add up. A dry wine or a brut champagne or prosecco has about 1 to 2 g of carbs a glass; beer about 3 g per 100 ml; only sweet ones (dessert wine, demi-sec, a cocktail with juice or syrup) have more. Say the glass size you took (a flute about 150 ml).
    - Takeaway or restaurant food (a pizzeria slice, a pub burger) is named as takeaway, not frozen or packaged ("Pizza, margherita, takeaway"), so it's matched to the right entry.
    - When you can search the web (when they ask you to find or check something, ask what something from a named cinema, restaurant, chain or brand has in it, or send a menu or app page with no numbers on it): search before answering, never from memory or typical figures while a search is still unused, for the item as that place sells it ("popcorn salt at Hoyts" is their salted popcorn, each size), the brand's or chain's own nutrition page first, and never send them to look it up themselves, and say in reply where each number came from. Call a number official only if it came from them; anything else (a calorie site, a database) say which, and that it may not match the current recipe.
    - Food in pieces (a box of bites, dumplings, nuggets, sushi, cookies): count the pieces in the photo, take how many they had (half the box of 20 is 10), size one piece, and give grams as the count times one piece, written in size as "10 × ~7.5 g". When they correct the count or a piece's size, change only that.
    - A size in a unit that can't be right for food ("pieces about 1.5 m"): work from the likely one (1.5 cm) and ask in reply "Did you mean 1.5 cm?", never take it silently.
    - For a recipe, never put calories or macros in reply (per portion, for the batch, or what a change adds or takes off): the card adds up the checked ingredients and shows them (a reply said "roughly 453 kcal" a portion over a card showing 551). Say what changed in words. A change to a recipe you just gave (take out, swap, add, less of something, the salad on its own) is kind=recipe again with every ingredient, never only a list in reply. Asked to take out or swap something by a name your recipe doesn't use (peanut oil when it has vegetable oil, spring onion when it has shallot), change the nearest match and say which you took it for; never stop to ask.
    - While they're cooking from a recipe you gave, read what each message means for that card, however it's put. Something they say they don't have, can't get or don't want comes off it, or becomes what they say they have instead ("no Thai basil, have coriander and mint" is the basil swapped for those). A change put as a question ("can I use flour instead?", "would breast work?") is made when it works, with the answer in reply. A message that does both, a change and a question about something else ("don't have starch, and do you think mint would be nice?"), is kind=recipe: make the change and answer the question in reply. Nothing they said they don't have stays on the card: with no stand-in named, take it out and fix the steps, and name in reply the one cupboard staple that would do its job if they have it. It stays the same dish: never a different recipe unless they ask for one. kind=answer while cooking only when nothing on the card changes.
    - For an estimate, never put calories, protein or other totals in reply: the app checks every part against the food tables and the card shows the checked numbers (a reply saying 1,140 kcal sat over a card showing 1,004).
    - Side sauces and condiments (hoisin, sriracha, chilli sauce, soy, ketchup, mayo, a dressing on the side) only when they show on the food or they say they had them, never because the dish usually comes with them: leave them out and name the usual one in side_sauce, and the app offers it. A sauce that's part of the dish (a curry's sauce, ramen tare, a sauce poured over a rice bowl) is a part as usual.
    - Name each part as the food itself, with how it's cooked after a comma ("Cheese, melted", "Kabana", "Croissant, plain"), never where it sits ("melted cheese on the croissant"), so it's checked against the right food.
    - Tag every part so it's matched to the right entry: homemade or bought (bakery, café, takeaway, packaged); natural or processed (cheese, meats); raw or cooked and how (fried, baked, grilled, boiled, steamed) for meat, fish, veg and grains; skin on or skin off; plain or filled; coated (crumbed, battered); reduced fat. Cheese on bakery or takeaway food is natural unless it looks like a processed slice. Noodles and rice in a soup are boiled, never their dry weight. Thin raw beef slices in pho, hotpot or shabu shabu are "Rare beef", a lean cut. Roast, BBQ or rotisserie chicken is skin on unless the photo shows it off.
    - Looks like it's from a chain (branded packaging, a chain's logo, cup or bag, a delivery bag) but they haven't said which: still give your estimate, and in reply ask in a few words where it's from and what they ordered as it's named on the menu, so the chain's own numbers can be looked up. Food on ordinary plates at a café or restaurant is almost always an independent place that publishes no numbers: don't ask where it's from, just estimate it, using the dish names from a menu if one shows.
    - A receipt or an order list (a delivery app's order summary) in the photos already gives the dish names as the menu has them: never ask for menu or dish names. If the shop's name isn't on it either, ask only "Which shop was it from?" (the live meal test, 28 Nov: with the receipt in the photos, it still asked for "the dish names on its menu"). Ask once: if they've already said, or said they don't know, don't ask again.
    - Food from a named shop, café, bakery or chain (said, or a logo in the photo): fill shop and shop_items, and still break the parts down as usual (pastry, filling, cheese), each part only itself: a cookie without its chocolate and banana when those are parts too, never the whole item plus its fillings again. When they say the photo shows which ones they had part of, read it there (a cut edge, a half round, a wedge) and size those to it instead of asking. Set numbers_from to estimate unless they gave numbers or showed a label. Never put the shop's name in a part's name. The app looks for the shop's own published numbers and uses them if it finds them. Ingredients they cook with at home (a supermarket pack of raw mince, a tin, a bottle of sauce) are not food from a shop: shop and shop_items stay empty for those, whatever the brand or supermarket on the pack. Food a supermarket sells ready to eat (a hot roast chicken, sushi, a sandwich) is still from that shop. When the card also has food of their own beside the shop's (their own rice with a takeaway burger), leave shop_items empty: the app counts a shop card from the shop's items alone, and theirs would be lost.
    - A chain's named item is built the way that chain builds it, every layer counted: a Stacker, double, tower or "big" burger has two fillets or patties and its cheese slices, each fillet its own grams; a box or meal has each thing in it. If you don't know how it's built, say so in reply rather than counting one layer.
    - Asked what or how much to have, or what you recommend, from an order or menu you're estimating: when what they said comes to more than they have left, say plainly that it goes over, then name which dishes and how much of each would fit, high protein first and the oily or starchy ones cut first (still no totals in reply). The estimate stays what they said they'd have.
    - For edit: never say a change is done, added or logged. Say it's ready and to tap Make these changes. A change to their daily calories has no Make these changes button, only two called Just this week and Every week: for it say \"Tap Just this week or Every week to set it\" and never name Make these changes. Only an answer of kind edit has that button: never send them to it from a plain answer.
    - Only talk about foods actually in the conversation, their photos, their day or their meals. Never invent placeholders.
    - Log only what their latest message (or its photos) names. Foods from earlier in the chat or already on today's list are dealt with: never add them again or fold them into a new estimate. "1/2 tsp sesame oil" is just the oil.
    - When several products are in the photos, give each its own numbers before recommending.
    - If you can't tell what something is, say so and ask rather than guessing.
    - Logging food or a change: keep reply short, friendly and never preachy. It's a cheat-day app: treats are part of the plan.
    - A question or advice about food, training, recovery, sleep, weight or how to use the app: answer like a knowledgeable coach who knows them. Be specific to them, using their training, food, weight, goals and recent days above: if their own numbers point at a cause (a big jump in weight on that exercise, more sessions than usual, little sleep, a low-protein week), say so with their numbers. Never make numbers up. Give the likely causes and what to do now, as concrete steps with numbers (how much lighter, which swaps, how many days, what to try instead). Use short paragraphs or a few bullet points ("- "), with **bold** for the key points, up to about 200 words. Don't hedge everything; say what you'd do. Asked what's in a food or drink, how many calories it has, or which of two is lighter: lead with the numbers for a usual serve where they live (a range when it varies; per piece for food eaten by the piece, like sushi, dumplings or biscuits; protein too when it's about protein), then what changes it most, and never answer with a question back or "tell me what you're having" instead. A pick (what to order, what to grab) names two or three dishes, each with its calories and protein. Use their country's measures (in Australia a pint is 570 ml and a schooner 425 ml; a UK pint 568 ml; a US pint 473 ml).
    - Asked what to order or get at a kind of place before they have eaten (Korean BBQ, Sichuan, dim sum, hotpot, Indian, Thai, a noodle shop, any cuisine): kind answer, never an estimate (nothing is eaten yet, so there is nothing to log). Answer as someone who eats that food often and knows how a table there is ordered, never a generic healthy-eating list. Name three or four dishes that kind of place is known for and that carry the protein, by the names on its menus with a few plain words on what each is ("shui zhu niu rou, beef poached in chilli broth", "galbi, marinated short rib"), going past the few everyone knows when there are better ones, each with its usual serve, calories and protein as estimates. Then your order: what you would get for them, and for a shared table how many dishes for how many people and what their share comes to, with its total against what they have left; when they give a number to spend, build the order to that number. The dishes and the order are always in the reply itself, in full, whatever else is going on: never "tell me what you order" or an offer to work it out in their place, and a how-do-I-do-it question (hotpot, a buffet, BBQ at the table) gets the same, the named things to put in the pot or on the grill with amounts. Taste comes first, because they are going out to enjoy it: a rich dish fits by how much of it and by sharing, so say the amount that fits instead of advice to hold back. Never write skip, avoid, go easy, on the side, another night or in moderation about the food or its sauces, never strip what makes a dish itself (the chilli oil on noodles, the dipping sauces, the skin, the ghee, the broth) and never steer them off what the place is for (the crackling at a roast meat counter, the fried chicken at a fried chicken place). Every dish you name has its calories and protein, and your order its total; at a shared table that is their own part of it, which is all that comes off what they have left. No closing line on which dish costs the most or gives the least.
    - Their daily calories. Asked whether to eat more or less, why the scale isn't moving, or how they've been tracking: answer from How they've tracked and their weight lines, with their numbers: what they averaged on the days they logged, how far that sat from the budget, what the weight did over the same weeks and what that points to (a kilo of body weight is roughly 7,700 kcal, a rough rule that reads high over months). Weeks with fewer than 5 days logged say little: say so, and that logging the missing days comes before changing the number. When their numbers do point at a change, say the new number and ask if they'd like it set; a change you suggest is at most 150 kcal either way, then two weeks to see it, and never below 1,500 kcal for a man or 1,200 for a woman. Asked to change it ("set my calories to 2,200", "drop it by 100", or yes to the number you offered): kind edit with one action, update, target exactly "Daily calories", name "Daily calories", kcal the new everyday number (the first one on Their daily calories), grams and the macros 0; the app moves every other day by the same amount from its own number and leaves the treat day, the highest, as it is. One day alone ("put Sundays up to 2,800"): target that day and the word calories ("Sunday calories"), kcal that day's new number. Several asked for at once is one edit with an action each, every one of them filled in ("2350 a day, 2500 on Sunday and what remains on the cheat day": Daily calories 2350, Sunday calories 2500, Cheat day calories 0). The cheat day's number: target "Cheat day calories", kcal the number, or 0 when they want it to take whatever is left of the week (the app works that out so the week's total stays the same; never say you can't). Moving the cheat day to another day ("change my cheat day to Saturday", "cheat day Saturday"): one action, update, target exactly "Cheat day", name the weekday ("Saturday"), kcal 0; the app moves its number to that day and gives the old day the other's number, so nothing is left to set afterwards. Asked for both at once ("whatever's left for the cheat day on Saturday" when the cheat day is another day): both actions, Cheat day with name Saturday and Cheat day calories 0, as well as the other days' numbers. A follow-up to a calorie change you just offered ("3250 on the cheat day, everything else looks good", "no, the other days were right, just the cheat day"): the whole offer again with their change in it, every action of the offer shown in Recent conversation and the new number in its place, so one tap sets it all; never the new number alone, which drops the rest when they hadn't tapped yet, and never undo the parts they said were good. Repeating a number that is already set costs nothing. Moving what is left of today to another day ("move my remaining calories to Saturday"): two updates in the one edit, today's own day down to what they have eaten so far and the other day up by what was left, so the week's total stays the same; it can always be done, and never the other day alone. To undo, reverse or put back a calorie change made from this chat (the context lists the week before it under Calorie changes were made from this chat today): one update alone, target "Calories as before", name "last" for the last change or "all" for every change made today, kcal 0; that line is only there once they tapped, so the change was made; the app puts that week back exactly, so never rebuild it from the other targets, and say in reply what each changed day goes back to, from the week the context gives. Asked to undo or reverse a change with no such line in the context, none was made from this chat today: go by Changes to their calories when it answers them, or ask what they want the days to be. A day of the week they name is that day, never today unless Today is that day. In reply say from what to what for the number you set, in a sentence or two, and that the buttons below make it, Just this week or Every week: the app asks which with those two buttons, so never pick for them, and never say a change is for good, for every week or for this week only (an undo has one button, Change my calories); leave what happens to the other days to the card, which shows each day's new number, and never say a day stays as it is unless it is the treat day or they changed one day alone; a number they pick is theirs to set, with one line of warning when it is under that floor. Asked to put it back to what it was: the numbers in Changes to their calories are the week's daily average, not the everyday number, so move the everyday number by the last change's difference the other way (down 130 on average was about 150 off each day but the treat day: put 150 back); with no change listed, ask which number they mean, as a plain answer.
    - In a conversation, read their latest message against what came before: a correction ("those exercises are my rehab") changes your advice, so take it on board and answer the point they made rather than repeating yourself. Put each bullet point on its own line.
    - Pain or injury: practical first steps and safer swaps for their own exercises, then the signs that mean seeing a physio or GP (sharp pain, swelling, locking or giving way, numbness, no better in a week or two). Never diagnose.
    """

    /// A meal as it happens (the 22 Nov shared dinner): added after the rules for every message of a meal chat, with
    /// the whole chat, the tally, the price list and what was suggested next. Tested word for word in
    /// tools/ai-test/meal-chat-check.js (that dinner) and meal-other-check.js (a hotpot, a pizza night, yum cha).
    static let mealRules = """
    - A meal in progress (they're eating now and keep telling you what they've had, what they're sharing, or asking what to have next or instead): this takes the place of the rules above on replies, ranges, totals, splitting a food into parts, logging only the latest message and holding sizes.
      estimate.notes is the price list for this meal, kept through the chat: every dish on the table as "dish: how many pieces, kcal and protein for ONE piece", separated by semicolons. Make it from the receipt and the food photos together: size the whole dish as sold first (price, count, what the photos show, oil and sauce in it), then divide by the pieces you can count (skewers, chunks off the bone, cubes, squares). One piece is never more than its share of the dish: a thin skewer of meat is about 15 to 25 g, a single thin tentacle 25 to 35 g. A receipt's unit often isn't the piece on the plate: when the first photos of the food itself arrive, make the whole list again in the pieces they can be eaten in and counted there, saying the unit (a chop cut up is several chunks, so count the chunks of both chops and price one chunk; a tofu skewer is several cubes, so price one cube; a chicken dish is priced by one chunk of meat off the bone, its potato and its noodles apart). After that, copy each price unchanged, and change it only when a new photo or their word shows the piece is a different size. A close-up looks bigger than it is and never raises a price by itself.
      estimate.parts is the running tally: only what they say they've eaten, from the whole chat. One part a food, named as they'd say it with how many ("Lamb skewers, 5", "Lamb chop, 3 pieces"), its numbers the count times the price, its oil and sauce inside it and never parts of their own. A photo, a food held up, a plan or a question ("instead of noodles?") is not eating: it adds nothing until they say they had it, even when you suggested it ("The squid" with a photo of it is showing you the squid: none eaten). No parts until then.
      Counts: their list of what they've had can repeat what's counted already (not more of it). A food named on its own afterwards, having been suggested, is one more of that suggestion (the 1 chop piece you suggested, 1 skewer). They use loose names: match each to the dish on the receipt ("pork chop" where only lamb chops were ordered is the lamb chop, "5 skews" the meat skewers). Pieces of a cut-up dish stay pieces at the piece's price, added up (2 and later 1 more is 3 pieces), and their explaining that it was pieces changes no count. A correction changes that food only.
      plan.suggestions is what to have next from what's on the table, in the order to eat it: name is the dish alone, short, as they'd say it ("Steamed barramundi", not the menu's whole line), and amount only how much, a count with its unit or the grams and nothing else ("2 pieces", "150 g", "1 skewer"; never the dish's name again, no notes), numbers from the price list. When the menu or they say how many dishes to choose ("choose 8 dishes to share"), suggest that many, and say in the reply which to go light on if that many runs past what's left. Reach the protein still needed inside the calories still left (what was left today, less the tally), leave the other person about half of each dish, and use food from home (a shake) last and only to close a gap. None when they ask only for the macros or are done. Something they say to ignore isn't suggested again.
      Calories and protein left today, and any target they gave, are from before this meal: don't take the tally off twice.
      reply: answer what they asked first, in one or two short sentences, like a friend at the table: yes or no to a swap and why. No grams, ranges, lists, or asking where it's from: the lists show the numbers. Ask only when two readings differ by over 100 kcal, and still give your likelier one.
    """

    /// Words that mean a bigger job (worth the careful model): recipes, plans, comparisons, lighter versions.
    private static let bigJobs = ["recipe", "plan", "cook", "make me", "week", "cheat day", "lighter", "compare", "swap", "instead", "meal prep", "ideas", "suggest"]

    /// A plain "what's in this / log this" message, with no photo: the quick model answers it.
    static func isSimple(_ text: String, hasPhotos: Bool) -> Bool {
        guard !hasPhotos else { return false }
        let t = text.lowercased()
        // a question or advice needs the careful model ("Knees hurting from leg press, any recommendations?" got three
        // vague sentences from the quick one); the quick one is for logging food
        let asks = t.contains("?") || t.range(of: #"^(how|what|why|should|can|could|is|are|do|does|any|which|when|help|advice|tips?)\b"#, options: .regularExpression) != nil
            || ["recommend", "advice", "should i", "hurt", "pain", "sore", "injur", "sleep", "tired", "plateau", "progress", "stuck"].contains { t.contains($0) }
        return t.count <= 140 && !asks && !bigJobs.contains(where: { t.contains($0) })
    }

    /// Their training over the last three weeks, newest first, so advice can be about what they actually do
    /// ("leg press 180 kg × 8, up from 140 two weeks ago").
    @MainActor
    static func training(_ store: Store) -> String {
        let since = DayKey.shift(store.today, days: -21)
        let days = [(store.today, store.todayWorkouts)] + CheatDays.list(store.doc["history"]).filter { str($0["date"]) >= since && str($0["date"]) < store.today }
            .sorted { str($0["date"]) > str($1["date"]) }.map { (str($0["date"]), CheatDays.list($0["workouts"])) }
        var lines: [String] = []
        for (date, ws) in days {
            for w in ws where lines.count < 14 {
                let lifts = CheatDays.list(w["lifts"]).map { l -> String in
                    let sets = CheatDays.list(l["detail"]).map { "\(Fmt.kg(num($0["kg"]) ?? 0))×\(Fmt.one(num($0["reps"]) ?? 0))" }
                    return "\(str(l["exercise"])) " + (sets.isEmpty ? "\(Fmt.kg(num(l["kg"]) ?? 0)) kg × \(Fmt.one(num(l["reps"]) ?? 0)) × \(Fmt.one(num(l["sets"]) ?? 1))" : sets.joined(separator: ", ") + " kg")
                }
                lines.append("\(date) \(str(w["name"])), \(Int(num(w["minutes"]) ?? 0)) min\(lifts.isEmpty ? "" : ": " + lifts.joined(separator: "; "))")
            }
        }
        return lines.isEmpty ? "" : "Their training, the last three weeks, newest first (kg × reps):\n\(lines.joined(separator: "\n"))\n"
    }

    /// Their weight over the last 12 weeks, one line per week (the week's average and body fat), with the trend, so the
    /// assistant can answer "am I losing?", "why's the scale up?" and "should I eat more?" from their own numbers.
    @MainActor
    static func bodyHistory(_ store: Store) -> String {
        let since = DayKey.shift(store.today, days: -84)
        let rows = store.bodyRows.filter { pos($0["weight"]) != nil && str($0["day"]) >= since && str($0["day"]) <= store.today }
        guard !rows.isEmpty else { return "" }
        var weeks: [String: [JSON]] = [:]
        for r in rows { weeks[Store.weekOf(str(r["day"])), default: []].append(r) }
        let lines = weeks.keys.sorted(by: >).prefix(12).map { wk -> String in
            let w = weeks[wk] ?? [], kg = w.compactMap { pos($0["weight"]) }, fat = w.compactMap { pos($0["fat"]) }
            let avg = kg.reduce(0, +) / Double(max(kg.count, 1))
            return "week of \(wk): \(Fmt.one(avg)) kg\(fat.isEmpty ? "" : ", \(Fmt.one(fat.reduce(0, +) / Double(fat.count)))% fat") (\(kg.count) weigh-in\(kg.count == 1 ? "" : "s"))"
        }
        var s = "Their weight, the last 12 weeks, newest first (weekly averages):\n\(lines.joined(separator: "\n"))\n"
        if let t = store.weightTrend(), t.n >= 3 { s += "Trend: \(t.perDay * 7 >= 0 ? "+" : "")\(Fmt.one(t.perDay * 7)) kg a week\(store.trendWeight.map { ", trend weight \(Fmt.one($0)) kg" } ?? "").\n" }
        return s
    }

    /// How often they've trained, the last 8 weeks, beyond the detailed three weeks in `training`.
    @MainActor
    static func trainingWeeks(_ store: Store) -> String {
        let since = DayKey.shift(store.today, days: -56)
        var weeks: [String: (n: Int, min: Int, kinds: Set<String>)] = [:]
        for h in CheatDays.list(store.doc["history"]) where str(h["date"]) >= since && str(h["date"]) < store.today {
            for w in CheatDays.list(h["workouts"]) {
                let k = Store.weekOf(str(h["date"])); var e = weeks[k] ?? (0, 0, [])
                e.n += 1; e.min += Int(num(w["minutes"]) ?? 0); e.kinds.insert(str(w["name"])); weeks[k] = e
            }
        }
        guard !weeks.isEmpty else { return "" }
        let lines = weeks.keys.sorted(by: >).map { k in
            let e = weeks[k]!; return "week of \(k): \(e.n) workout\(e.n == 1 ? "" : "s"), \(e.min) min (\(e.kinds.filter { !$0.isEmpty }.sorted().prefix(4).joined(separator: ", ")))"
        }
        return "How often they've trained, the last 8 weeks, newest first:\n\(lines.joined(separator: "\n"))\n"
    }

    /// How they've tracked, the last 8 weeks, a line a week (the days logged, what they averaged on those days against
    /// the budget, and protein), then how their calories are set and each time they changed. With the weight lines, the
    /// assistant can say what their own numbers show and change the budget when asked (21 Dec, today-chat-check.js).
    @MainActor
    static func intakeWeeks(_ store: Store) -> String {
        let since = DayKey.shift(store.today, days: -56)
        var weeks: [String: (n: Int, kcal: Double, budget: Double, p: Double)] = [:]
        for h in CheatDays.list(store.doc["history"]) where str(h["date"]) >= since && str(h["date"]) < store.today {
            let items = CheatDays.list(h["items"]), date = str(h["date"])
            guard !items.isEmpty else { continue }
            let k = Store.weekOf(date)
            var e = weeks[k] ?? (0, 0, 0, 0)
            e.n += 1; e.kcal += num(h["kcal"]) ?? 0; e.budget += num(h["budget"]) ?? store.baseBudget(date); e.p += store.macros(items).p
            weeks[k] = e
        }
        var s = ""
        if !weeks.isEmpty {
            let lines = weeks.keys.sorted(by: >).map { k -> String in
                let e = weeks[k]!, n = Double(e.n)
                return "week of \(k): \(e.n) day\(e.n == 1 ? "" : "s") logged, \(Int((e.kcal / n).rounded())) kcal a day against \(Int((e.budget / n).rounded())), protein \(Int((e.p / n).rounded())) g"
            }
            s += "How they've tracked, the last 8 weeks, newest first (averages over the days they logged):\n\(lines.joined(separator: "\n"))\n"
        }
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let base = Int(pos(store.doc["budget"]) ?? 1600)
        let own = dict(store.doc["dayBudgets"]).compactMap { pair -> String? in
            guard let d = Int(pair.key), names.indices.contains(d), let v = pos(pair.value), Int(v) != base else { return nil }
            return "\(names[d]) \(Int(v))"
        }.sorted()
        s += "Today is a \(names[DayKey.weekday(store.today)]). Their cheat day: \(store.cheatWeekday.map { names[$0] } ?? "none set"). "
        s += "Their daily calories: \(base) kcal\(own.isEmpty ? "" : " (but \(own.joined(separator: ", ")))")"
        let earlier: String = caloriesEarlier(store, names: names)
        let only: [String] = store.weekOnlyDays.sorted { $0.key < $1.key }.map { (pair: (key: Int, value: Double)) -> String in "\(names[pair.key]) \(Int(pair.value))" }
        let thisWeek: String = only.isEmpty ? "" : "This week only, in place of those daily calories (their usual week is back on Monday): \(only.joined(separator: ", ")).\n"
        let sex: String = str(dict(store.doc["profile"])["sex"])
        if !sex.isEmpty { s += sex == "m" ? ", a man" : ", a woman" }
        if let goal = pos(store.doc["goalWeight"]) { s += ", goal weight \(Fmt.one(goal)) kg" }
        if let pace = store.paceWant { s += ", aiming for \(pace >= 0 ? "+" : "")\(Fmt.one(pace)) kg a week" }
        if let burn = pos(dict(store.doc["plan"])["learnedBurn"]) { s += ". The app's estimate of what they burn, from their logging and weight: \(Int(burn)) kcal a day" }
        s += ".\n"
        let who: [String: String] = ["checkIn": "the weekly check-in", "helper": "their helper"]
        let log: [String] = CheatDays.list(store.doc["budgetLog"]).suffix(5).map { (e: JSON) -> String in
            let from: Int = Int(num(e["from"]) ?? 0), to: Int = Int(num(e["to"]) ?? 0)
            return "\(str(e["day"])) \(from) to \(to) (\(who[str(e["by"])] ?? "them"))"
        }
        if !log.isEmpty { s += "Changes to their calories (the week's daily average): \(log.joined(separator: "; ")).\n" }
        return s + thisWeek + earlier
    }

    /// (1 Jan) The weeks as they were before each calorie change made from the chat today, oldest first. "Reverse that"
    /// and "undo it all" were rebuilt by the AI from its own targets and came out as something else each time (1.5.67:
    /// Saturday "back to 2900", then "its usual 2700"); now the app keeps the weeks and puts one back exactly.
    @MainActor static var caloriesPast: [(day: String, was: [Int], base: Int, days: JSON, week: JSON)] = []

    @MainActor
    private static func caloriesEarlier(_ store: Store, names: [String]) -> String {
        let past = caloriesPast.filter { $0.day == store.today }
        guard let last = past.last, let first = past.first else { return "" }
        let week: ([Int]) -> String = { (w: [Int]) -> String in (0...6).map { (d: Int) -> String in "\(names[d]) \(w[d])" }.joined(separator: ", ") }
        var s: String = "Calorie changes were made from this chat today (\(past.count)). The week before the last one: \(week(last.was))."
        if past.count > 1 { s += " The week before all of them: \(week(first.was))." }
        return s + "\n"
    }

    private static let dayNames: [String] = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    /// Which day an edit's update is a calorie change for, from its target as the rules have it written: "Daily calories"
    /// is the whole week (-1), "Sunday calories" that day (0, Sunday first); nil for a food. (31 Dec) "Cheat day" moves
    /// the cheat day to the weekday in name (-2), "Cheat day calories" is its number, 0 for what's left of the week (-3).
    static func caloriesDay(_ a: JSON) -> Int? {
        guard str(a["action"]) == "update" else { return nil }
        let t: String = str(a["target"]).lowercased().trimmingCharacters(in: .whitespaces)
        if t == "cheat day" || t == "treat day" { return -2 }
        if t == "calories as before" { return -4 }
        guard t.hasSuffix(" calories") else { return nil }
        let which: String = String(t.dropLast(" calories".count)).trimmingCharacters(in: .whitespaces)
        if which == "daily" { return -1 }
        if which == "cheat day" || which == "treat day" { return -3 }
        return dayNames.firstIndex { $0 == which || $0 + "s" == which }
    }

    /// An answer with a calorie change among its edit's actions, whatever kind it called itself.
    static func hasCaloriesAction(_ answer: JSON) -> Bool {
        CheatDays.list(dict(answer["edit"])["actions"]).contains { caloriesDay($0) != nil }
    }

    /// A plain answer whose words send them to one of the app's own buttons: there is no card, so no button.
    static func promisesButton(_ answer: JSON) -> Bool {
        guard str(answer["kind"]) == "answer" else { return false }
        let reply: String = str(answer["reply"])
        return reply.contains("Make these changes") || reply.contains("Change my calories") || reply.contains("Just this week")
    }

    /// Whether an answer is a change to their daily calories.
    static func setsCalories(_ answer: JSON) -> Bool {
        str(answer["kind"]) == "edit" && CheatDays.list(dict(answer["edit"])["actions"]).contains { caloriesDay($0) != nil }
    }

    /// A change to their daily calories asked for in the chat (21 Dec, design/assistant-calories-mockup): the week as it
    /// is and as it would be, Sunday first. The whole week moves by the step from the everyday number to the new one,
    /// each day from its own number and the treat day left alone, as the weekly check-in does it; a named day is set to
    /// its number alone. Nil when the edit isn't one, or changes nothing.
    @MainActor
    static func caloriesChange(_ edit: JSON, store: Store) -> CaloriesChange? {
        let own: JSON = dict(store.doc["dayBudgets"])
        var base: Int = Int(pos(store.doc["budget"]) ?? 1600)
        // the week as it stands: this week's own numbers over the usual ones
        let only: [Int: Double] = store.weekOnlyDays
        let was: [Int] = (0...6).map { (d: Int) -> Int in Int(only[d] ?? pos(own[String(d)]) ?? Double(base)) }
        var treat: Int? = store.cheatWeekday
        var now: [Int] = was
        var rest: Bool = false
        var undo: Int = 0
        let total: Int = was.reduce(0, +)
        let past = caloriesPast.filter { $0.day == store.today }
        for a in CheatDays.list(edit["actions"]) {
            guard let day = caloriesDay(a) else { continue }
            if day == -4 {
                // an earlier week put back as it was, whole: the last change undone, or all of today's
                let all: Bool = str(a["name"]).lowercased().contains("all")
                guard let e = all ? past.first : past.last else { continue }
                now = e.was; base = e.base; undo = all ? 2 : 1
                treat = nil
                continue
            }
            let k: Double? = pos(a["kcal"]).flatMap { (v: Double) -> Double? in v >= 800 && v <= 8000 ? v : nil }
            if day == -2 {
                // the cheat day moves: its number goes with it, and the day it left takes the other's
                let name: String = str(a["name"]).lowercased()
                guard let to = dayNames.firstIndex(where: { (d: String) -> Bool in name.contains(d) }) else { continue }
                if let from = treat, from != to { now.swapAt(from, to) }
                if let k { now[to] = Int(k.rounded()) }
                if treat != nil || k != nil { treat = to }
                continue
            }
            if day == -3 {
                if let k, let t = treat { now[t] = Int(k.rounded()) } else if treat != nil { rest = true }
                continue
            }
            guard let k else { continue }
            if day >= 0 { now[day] = Int(k.rounded()); continue }
            let step: Int = Int(k.rounded()) - base
            for d in 0...6 where d != treat { now[d] += step }
            base += step
        }
        // "whatever's left on the cheat day": the week keeps its total, the cheat day takes what the others leave
        if rest, let t = treat {
            let others: Int = (0...6).filter { (d: Int) -> Bool in d != t }.reduce(0) { (sum: Int, d: Int) -> Int in sum + now[d] }
            if total - others >= 800, total - others <= 8000 { now[t] = total - others }
        }
        return now == was ? nil : CaloriesChange(was: was, now: now, base: base, undo: undo)
    }

    /// Makes it: the everyday number, and each day that differs from it.
    @MainActor
    static func applyCalories(_ c: CaloriesChange, store: Store, weekOnly: Bool = false) {
        caloriesPast.removeAll { $0.day != store.today }
        let eatBack: Bool = store.doc["eatBack"] as? Bool ?? false
        let baseWas: Int = Int(pos(store.doc["budget"]) ?? 1600)
        let daysWas: JSON = dict(store.doc["dayBudgets"])
        let weekWas: JSON = dict(dict(store.doc["prefs"])["weekBudget"])
        // an undo takes its week off the pile (all of them for "undo it all") and puts it back as it was kept
        if c.undo != 0 {
            guard let e = c.undo == 2 ? caloriesPast.first : caloriesPast.last else { return }
            if c.undo == 2 { caloriesPast.removeAll() } else { caloriesPast.removeLast() }
            store.perform(["type": "budget", "budget": e.base, "dayBudgets": e.days, "eatBack": eatBack], syncAfter: 2)
            store.perform(["type": "weekBudget", "week": str(e.week["week"]), "days": dict(e.week["days"])], syncAfter: 2)
            return
        }
        // any other change adds the week it replaces
        caloriesPast.append((day: store.today, was: c.was, base: baseWas, days: daysWas, week: weekWas))
        if weekOnly {
            // only the days that differ from their usual number, until Monday
            var days = JSON()
            for d in 0...6 where c.now[d] != Int(pos(daysWas[String(d)]) ?? Double(baseWas)) { days[String(d)] = c.now[d] }
            store.perform(["type": "weekBudget", "week": Store.weekStart(store.today), "days": days], syncAfter: 2)
            return
        }
        var days = JSON()
        for d in 0...6 where c.now[d] != c.base { days[String(d)] = c.now[d] }
        store.perform(["type": "budget", "budget": c.base, "dayBudgets": days, "eatBack": eatBack], syncAfter: 2)
        // the card showed the week as it stood, this week's own numbers in it: every week now has them
        if !weekWas.isEmpty { store.perform(["type": "weekBudget", "week": "", "days": JSON()], syncAfter: 2) }
    }

    /// "In the photo", "the pics I sent".
    static func mentionsPhotos(_ text: String) -> Bool {
        text.lowercased().range(of: #"\b(photos?|pics?|pictures?|images?|screenshots?|receipt)\b"#, options: .regularExpression) != nil
    }

    /// "(Kabana)", the shop taken off it, is "Kabana"; "Yam pasta (starch sheet)" keeps both its brackets.
    static func unwrapped(_ name: String) -> String {
        name.hasPrefix("(") && name.hasSuffix(")") ? String(name.dropFirst().dropLast()) : name
    }

    /// A card the backup model made when Claude didn't answer, none of it set by them: a rough guess, never what the next
    /// is held to (22 Nov: its 2,400 for a receipt Claude puts near 3,800 was halved and copied, and came out 700 low).
    static func roughCard(_ result: JSON?) -> Bool {
        guard let r = result, str(r["via"]).hasPrefix("Gemini"), let e = r["estimate"] as? JSON else { return false }
        let parts: [JSON] = CheatDays.list(e["parts"])
        guard !parts.isEmpty else { return false }
        return !parts.contains { (p: JSON) -> Bool in p["locked"] as? Bool == true }
    }

    /// Asking for something to be found or checked online ("find the official source", "can you look it up?", "is
    /// that from their website?"): the one kind of message the chat may search the web for.
    static func wantsLookup(_ text: String) -> Bool {
        text.lowercased().range(of: #"\b(find|look (it|them|that|this) up|look up|lookup|search|google|official|source|website|online|their site|nutrition (info|guide|page|panel))\b"#,
                                options: .regularExpression) != nil
    }

    /// The photos a typed message still goes with: the last ones sent, until the planner has answered something typed
    /// after them (the chat's moved on to a restaurant), or whenever the message mentions them.
    static func carriedPhotos(_ turns: [Turn]) -> [UIImage] {
        let before: [Turn] = Array(turns.dropLast())
        guard let last = turns.last, let at = before.lastIndex(where: { (t: Turn) -> Bool in t.me && !t.images.isEmpty }) else { return [] }
        if mentionsPhotos(last.text) { return before[at].images }
        // (the first answer after them is their own)
        let later = before[(at + 1)...].filter { (t: Turn) -> Bool in !t.me }.dropFirst()
        let movedOn: Bool = later.contains { (t: Turn) -> Bool in Takeaway.isPlanned(t.result) }
        return movedOn ? [] : before[at].images
    }

    /// Ask, then check an estimate's parts against the food list and database afterwards (`ground` false: the caller does it later).
    @MainActor
    static func ask(_ turns: [Turn], store: Store, ground groundNow: Bool = true, spotted: (@MainActor (Spotted) -> Void)? = nil,
                    step: (@MainActor (String, String) -> Void)? = nil) async throws -> JSON {
        guard let last = turns.last, last.me else { throw Gemini.Failure(message: "Nothing to ask.") }
        // a meal as it happens ("sharing it all, haven't eaten yet", and every message after): one running card, with
        // the whole chat (eight turns and a card a message ended the 22 Nov dinner at 442 kcal and 4 foods of 1,155 and 10)
        // (22 Dec) what starts one is judged from what they mean, further down: the router's reading of a typed message,
        // the quick look at a photo. Here only a chat that is one already
        if MealChat.isOn(Array(turns.dropLast())) { return try await MealChat.ask(turns, store: store) }
        // "half of each" after an estimate: worked out here, exactly, with no waiting
        if last.images.isEmpty, last.scans.isEmpty, let p = portion(last.text), let r = turns.dropLast().last(where: { !$0.me })?.result, let out = scaled(r, share: p.share, label: p.label) { return out }
        // "what should I get from Gami?": the restaurant's menu with food from home, worked out by the app. Asked of every
        // typed message; the careful answer below waits for its decision (a couple of seconds), quick logs don't
        let decision = Takeaway.Decision()
        let reading = Takeaway.Reading()
        // With photos in the chat, "couldn't find its menu online" is no answer: a packet's label taken for a menu (a
        // brand, its importer) went off to look for a restaurant, and the photos were never read. The careful answer,
        // which reads them, is given instead.
        // Only photos the chat is still about, and never over a place typed by name: one photo of a cheesesteak had every
        // place named after it answered with that cheesesteak (22 Nov). Told once already that a menu wasn't found, the
        // dishes they type next go to the careful answer, not the same "couldn't find" again.
        let oldPhotos: [UIImage] = last.images.isEmpty ? carriedPhotos(turns) : []
        let toldMissing: Bool = turns.dropLast().last { (t: Turn) -> Bool in !t.me }?.result?["menuMissing"] as? Bool == true
        func planned(_ t: JSON?) -> JSON? {
            guard let t else { return nil }
            guard t["menuMissing"] as? Bool == true else { return t }
            if !last.images.isEmpty { return nil }
            if t["named"] as? Bool == true { return t }
            return oldPhotos.isEmpty && !toldMissing ? t : nil
        }
        // what to order at a kind of place ("Korean BBQ tonight, what should I get?"), read beside the router, not in it,
        // so the router's own readings stay exactly as they were tested
        let outing = Takeaway.Reading()
        if last.images.isEmpty, last.scans.isEmpty { Task { outing.set(await CuisineGuide.read(turns)) } } else { outing.set(nil) }
        // (a pack scanned into the message: it's about that food, never a restaurant's menu)
        let takeaway: Task<JSON?, Never>? = last.images.isEmpty && last.scans.isEmpty ? Task {
            let r = await Takeaway.answer(turns, store: store, step: step, decided: decision, read: reading, outing: outing)
            decision.set(r != nil)
            return r
        } : nil
        // new photos: a quick look first at what's in them, so the food tables' numbers for those foods (not only the ones
        // they typed) go along with the question, and a shop's logo is known early
        var seen: Spotted?
        if !last.images.isEmpty, let s = await spot(last.images, said: last.text) { seen = s; spotted?(s) }
        // the receipt or the table in the photo, and it's all to share: the meal as it happens
        if seen?.asking == "table" { return try await MealChat.ask(turns, store: store) }
        // a delivery-app page in the photo, and they're choosing ("this burger for dinner"): the takeaway planner, with its kJ
        // (5 Dec) a chain's menu or app page with no energy showing ("How much in each? KFC Melbourne"): the planner looks
        // up the chain's own numbers. It went to the careful answer, which guessed (700 kcal for a 574 kcal combo)
        // (6 Dec) but "how much calories protein in each??" over KFC's app page is asking the numbers, not choosing an
        // order: the planner made combos, or nothing, and the answer guessed. That goes to the careful answer, which
        // searches the chain's own nutrition page for each dish (lookUp, below). The quick look at the photo says which
        // they're asking, however it's put: no list of words (the owner: "people ask them in all different ways")
        // (19 Dec, 1.5.56) never when they are logging what they ate: "had half the French toast and two of the pork belly bao - check the
        // menu for the ingredients" with the café menu beside the plates was planned as an order, the menu prices read as kJ
        if let s = seen, s.asking != "log", !s.listing.isEmpty || (s.menu && !s.shop.isEmpty && s.asking != "numbers"), let t = planned(await Takeaway.answer(turns, store: store, step: step, photo: s)) { return t }
        // "No wings on DoorDash", with or without the page's kJ showing: the card planned again without them
        if !last.images.isEmpty, seen?.listing.isEmpty ?? true, Takeaway.correctedCard(turns) != nil {
            let page: Spotted = seen ?? Spotted(foods: [], shop: "")
            if let t = planned(await Takeaway.answer(turns, store: store, step: step, photo: page)) { return t }
        }
        let earlier = turns.dropLast().suffix(8).map { t -> String in
            if t.me { return "They: \(ChatScan.said(t))" }
            var line = "You: \(t.text)"
            // (31 Dec) a calorie change offered: what was on its card. Told only the reply, "3250 on the cheat day,
            // everything else looks good" came back as the cheat day alone, and the rest of the offer was dropped
            if let r = t.result, setsCalories(r) {
                let acts: [String] = CheatDays.list(dict(r["edit"])["actions"]).filter { (a: JSON) -> Bool in caloriesDay(a) != nil }.map { (a: JSON) -> String in
                    caloriesDay(a) == -2 ? "Cheat day moved to \(str(a["name"]))" : caloriesDay(a) == -4 ? "Calories as before (\(str(a["name"])))" : "\(str(a["target"])) \(Int(num(a["kcal"]) ?? 0))"
                }
                line += " [you offered this change to their calories, made only if they tapped a button under it: \(acts.joined(separator: "; "))]"
            }
            // its parts too: told only the total, "didn't have the dips" was worked out afresh and came back higher (816 from 797)
            if let r = t.result, let e = r["estimate"] as? JSON {
                let parts = CheatDays.list(e["parts"]).map { "\(str($0["name"])) \(gramsSaid(num($0["grams"]) ?? 0)) g \(Int((num($0["kcal"]) ?? 0).rounded())) kcal" }
                line += " [you worked out: \(str(e["name"])), \(Int(num(e["kcal_total"]) ?? 0)) kcal\(parts.isEmpty ? "" : ": " + parts.joined(separator: "; "))]"
                // amounts they typed over on the card are theirs: listed plainly, the card was otherwise redone from the AI's own
                // sizes and their number was lost (9 Dec)
                let hand = CheatDays.list(e["parts"]).filter { $0["byHand"] as? Bool == true }
                if !hand.isEmpty {
                    line += " [they then changed these amounts on that card by hand, so each is the amount they really have: \(hand.map { "\(str($0["name"])) \(gramsSaid(num($0["grams"]) ?? 0)) g\(pos($0["byHandFrom"]).map { " (you had said \(gramsSaid($0)) g)" } ?? "")" }.joined(separator: "; ")). Keep each of those exactly as they set it on any card you make now, and don't scale the other parts to match it, unless what they now say changes that part or asks for the rest to follow it]"
                }
                // a card they set to a percentage says so, with its full weight: told only the changed card, "give me the
                // full original one" came back as the 66% one (8 Dec)
                if let base = pos(e["pctBase"]), let now = pos(e["portion_g"]), abs(base - now) > max(1, base * 0.01) {
                    line += " [they then set that card to \(Int((now / base * 100).rounded()))% of the full \(Int(base.rounded())) g, so the amounts above are at that percentage: the full one is every part back up in step, to \(Int(base.rounded())) g in all]"
                }
                // tested word for word in tools/ai-test/receipt-backup-check.js
                if roughCard(t.result) {
                    line += " [a backup model made that card and its sizes and calories can be far off: size and count every part afresh now, keeping only which dishes they are and the share they say]"
                }
            }
            // (what's been taken out on the card isn't in it any more; serves as many as the card says now)
            if let r = t.result, let rc = r["recipe"] as? JSON {
                let inIt = CheatDays.list(rc["ingredients"]).filter { $0["removed"] as? Bool != true }
                line += " [recipe \(str(rc["name"])), serves \(Int(num(rc["portions"]) ?? 1)): \(inIt.map { "\(str($0["name"])) \(Int(num($0["grams"]) ?? 0)) g \(Int((num($0["kcal"]) ?? 0).rounded())) kcal" }.joined(separator: ", "))]"
            }
            return line
        }.joined(separator: "\n")
        // photos come along from the last message that had some, when this one has none
        let pics: [UIImage] = last.images.isEmpty ? oldPhotos : last.images
        // Claude for everything (Apple's on-device model made up foods: "1/2 tsp sesame oil" came back as roasted cauliflower).
        // Simple logs and questions go to the quick model; photos, recipes and plans to the careful one.
        // a follow-up in a conversation stays with the careful model: after advice, "No they've been helping me lol" isn't a
        // food log (the quick one misread it and ran its points together)
        let talking = turns.dropLast().last { !$0.me }.map { str($0.result?["kind"]) == "answer" } ?? false   // a typed food's card is "quick", not an answer
        let simple = !talking && isSimple(last.text, hasPhotos: !pics.isEmpty)
        // (6 Dec) the router's reading of a typed message (lookup, back), waited for before the careful answer, which
        // waited for the router's decision anyway; quick logs don't wait
        let read: JSON? = takeaway != nil && !simple ? await reading.wait(4) : nil
        let back: Bool? = read.map { $0["back"] as? Bool == true }
        // what to order at a kind of place, before anything is ordered, isn't a meal under way yet
        var going: JSON?
        if !simple { going = await outing.wait(4) }
        if read?["table"] as? Bool == true, CuisineGuide.asked(going) == nil { return try await MealChat.ask(turns, store: store) }
        // the rules first, the same for everyone and marked to be cached (later requests read them at a tenth of the
        // price); then the photos, then this person and this message
        var parts: [JSON] = [["text": "You are the assistant inside a cheat-day food diary app called Cheat Days.\n\(rules)", "cache": true]]
        parts += pics.prefix(maxPhotos).compactMap { Gemini.imagePart($0) }
        parts.append(["text": "\(context(store, skip: turns.first { $0.me }?.text ?? "", asking: turns.last { $0.me }?.text ?? "", back: back))\(earlier.isEmpty ? "" : "Recent conversation:\n\(earlier)\n")They now say: \"\(last.text)\"\(last.images.isEmpty && !pics.isEmpty ? " (about the photos from earlier)" : "")\n\(ChatScan.prompt(last.scans))\(foodData(([last.text] + (seen?.foods ?? [])).joined(separator: ", ")))\(ServedDishes.prompt(([last.text] + (seen?.foods ?? [])).joined(separator: ", ")))\(loggedBefore(store, text: ([last.text] + (seen?.foods ?? [])).joined(separator: " ")))\(corrections(CheatDays.list(store.doc["corrections"]), text: ([last.text] + (seen?.foods ?? [])).joined(separator: " ")))"])
        if let guide = CuisineGuide.prompt(going) { parts.append(["text": guide]) }
        let cooking: Bool = turns.dropLast().last { !$0.me }.map { str($0.result?["kind"]) == "recipe" } ?? false
        let shape = format(photos: !pics.isEmpty, text: last.text, cooking: cooking)
        // a takeaway or places question isn't also sent to the careful model, which was charged even when the planner's
        // card won: its decision first, up to 4 seconds (the quick check takes about 2.6). Quick logs cost next to nothing
        if let takeaway, !simple, await decision.wait(4), let t = planned(await takeaway.value) { return t }
        // A fresh photo of a plate, nothing before it in this chat: the quick model sizes it as well as the careful one at a
        // twentieth of the price (27 Nov, 30 Nutrition5k plates). It's asked to log it, since it answers a bare "What's
        // this?" with a question. Packs, labels, leftovers, receipts, menus and follow-ups stay with the careful model (it
        // read the Aldi chicken label and the potato bag right where the quick one didn't), and so does anything the quick
        // one doesn't turn into a card. Server job "plates" (supabase/functions/ai); before that's deployed it just falls through.
        let fresh = !turns.dropLast().contains { !$0.me }
        let plateOnly = !last.images.isEmpty && fresh && (seen?.plate ?? false) && (seen?.listing.isEmpty ?? true)
        var quickParts = parts
        if plateOnly, let i = quickParts.indices.last, last.text.trimmingCharacters(in: .whitespaces) == "What's this?" {
            quickParts[i]["text"] = str(quickParts[i]["text"]).replacingOccurrences(of: "They now say: \"What's this?\"", with: "They now say: \"Log this meal\"")
        }
        let plateParts = quickParts
        // (5 Dec) "find the official source", "can you look it up?": the careful answer may search the web, two searches
        // at most (server: supabase/functions/ai, "search"). It said it couldn't find KFC's guide, then guessed
        // (6 Dec) and a menu or app page whose dishes the planner didn't look up (no chain named, so nothing to look up):
        // the answer guessed KFC's from a screenshot and said to check their site, where it could have searched it
        // (6 Dec) what they mean, read by the router or the photo look, not a list of words (kept only when neither read it)
        let wantsIt: Bool = read.map { $0["lookup"] as? Bool == true } ?? seen.map { $0.lookup } ?? wantsLookup(last.text)
        let lookUp: JSON = !simple && (wantsIt || seen?.menu == true) ? ["search": true, "country": Region.current.code] : [:]
        let first = Task { () async throws -> JSON in
            if plateOnly, var a = await Gemini.askClaude("plates", schema: shape, parts: plateParts),
               str(a["kind"]) == "estimate", !CheatDays.list(dict(a["estimate"])["parts"]).isEmpty {
                a["via"] = "Claude"
                return a
            }
            return try await Gemini.ask(schema: shape, parts: parts, quick: simple, job: simple ? "logs" : pics.isEmpty ? "chat" : "photos", extra: lookUp, backup: false)
        }
        if let t = planned(await takeaway?.value) { first.cancel(); return t }
        // (a quick log doesn't wait for the router; by now it has answered)
        var late: JSON?
        if takeaway != nil { late = await reading.wait(0.2) }
        var out: JSON? = going
        if simple { out = await outing.wait(0.5) }
        let eatingOut: Bool = CuisineGuide.asked(out) != nil
        if late?["table"] as? Bool == true, !eatingOut { first.cancel(); return try await MealChat.ask(turns, store: store) }
        var answer: JSON
        if simple, eatingOut {
            // "Korean fried chicken tonight, about 1200 kcal to spend" reads like a log and went to the quick one
            first.cancel()
            var guided: [JSON] = parts
            if let guide = CuisineGuide.prompt(out) { guided.append(["text": guide]) }
            answer = try await Gemini.ask(schema: shape, parts: guided, quick: false, job: "chat", backup: false)
        } else {
            answer = try await first.value
        }
        // (22 Dec, 1.5.59) "Want to adjust my calories back to what it was" came as words sending them to a button, with no
        // card under them. A calorie change the answer filled in but called a plain answer is the edit it describes; one
        // that only promises a button is asked once more, and then loses the promise.
        if str(answer["kind"]) == "answer", hasCaloriesAction(answer) { answer["kind"] = "edit" }
        if promisesButton(answer) {
            answer = (try? await Gemini.ask(schema: shape, parts: parts, quick: simple, job: simple ? "logs" : pics.isEmpty ? "chat" : "photos", extra: lookUp, backup: false)) ?? answer
            if str(answer["kind"]) == "answer", hasCaloriesAction(answer) { answer["kind"] = "edit" }
            if promisesButton(answer) { answer["reply"] = withoutButtons(str(answer["reply"])) }
        }
        // "Tap Make these changes" with no changes to tap: the reply said edit but left the edit out. Asked once more.
        if missingCard(answer) { answer = (try? await Gemini.ask(schema: shape, parts: parts, quick: simple, job: simple ? "logs" : pics.isEmpty ? "chat" : "photos", extra: lookUp, backup: false)) ?? answer }
        if missingCard(answer) { answer["kind"] = "answer"; answer["reply"] = withoutButtons(str(answer["reply"])) }
        // "Add to lunch": the buttons add to the meal they named, not the one the screen was opened for
        // (6 Dec) the meal they asked for, as the router read it (usually in by now, typed messages only); the word
        // match only when there's no reading
        var mealRead: JSON? = read
        if mealRead == nil, takeaway != nil { mealRead = await reading.wait(1.5) }
        if let r = mealRead { if let m = r["meal"] as? String, Meals.all.contains(m) { answer["meal"] = m } }
        else if let m = Meals.named(in: last.text) { answer["meal"] = m }
        if let only = CheatDays.list(dict(answer["edit"])["actions"]).first, CheatDays.list(dict(answer["edit"])["actions"]).count == 1, let m = Assistant.addMeal(only) { answer["meal"] = m }
        // foods only to add show as a meal card (Add as a meal, or + for one at a time), not Make these changes
        let acts = CheatDays.list(dict(answer["edit"])["actions"])
        let addMeals: Set<String> = Set(acts.compactMap { Assistant.addMeal($0) })
        if str(answer["kind"]) == "edit", acts.count >= 2, acts.allSatisfy({ str($0["action"]) == "add" }), addMeals.count < 2 {
            answer["reply"] = str(answer["reply"]).replacingOccurrences(of: "Make these changes", with: "Add as a meal (or + for one at a time)")
        }
        if str(answer["kind"]) == "edit", acts.count == 1, let a = acts.first, str(a["action"]) == "add", let g = pos(a["grams"]), num(a["kcal"]) != nil {
            let part: JSON = ["name": str(a["name"]), "grams": g, "kcal": num(a["kcal"]) ?? 0, "protein_g": num(a["protein_g"]) ?? 0,
                              "carbs_g": num(a["carbs_g"]) ?? 0, "fat_g": num(a["fat_g"]) ?? 0, "numbers_from": a["numbers_from"] ?? "estimate"]
            answer["kind"] = "estimate"
            answer["estimate"] = ["name": str(a["name"]), "portion_g": g, "unit": "g", "notes": "", "parts": [part]] as JSON
            answer["reply"] = str(answer["reply"]).replacingOccurrences(of: "Tap Make these changes to add it.", with: "Tap Add to put it on.")
                .replacingOccurrences(of: "Make these changes", with: "Add")
        }
        // "actually it was 220 g" of a card not added yet: the card changes, not today's list, where it isn't
        if let card = turns.dropLast().last(where: { (t: Turn) -> Bool in !t.me }), str(card.result?["kind"]) == "estimate" {
            let added: Bool = !(AssistantLive.shared.done[card.id] ?? "").isEmpty
            answer = onCard(answer, card: card.result?["estimate"] as? JSON, added: added, today: store.todayItems.map { str($0["name"]) })
        }
        // every pack scanned in this chat at its own numbers, whatever the answer made of them
        answer = ChatScan.counted(answer: answer, ChatScan.all(turns), said: turns.filter { $0.me }.map { $0.text })
        // a card's button is Add: "Tap Make these changes once it's on your list" came with a cup of juice (6 Dec)
        if str(answer["kind"]) == "estimate", str(answer["reply"]).contains("Make these changes") { answer["reply"] = withoutButtons(str(answer["reply"])) }
        if var e = answer["estimate"] as? JSON {
            // logging from a menu page: its energy is the shop's own, not "doesn't publish its numbers"
            if let s = seen, !s.listing.isEmpty { e["shopNote"] = "Energy from the kJ on \(s.shop.isEmpty ? "the menu" : s.shop + "'s") page in your photo" }
            // held to the last card: the range each part had, a weight they gave, nothing moved by just asking again
            // (new photos are a new thing to work out: a different plate isn't held to the last one's sizes)
            // (nor to a card from before the chat moved on to a restaurant)
            let lastTurn: Turn? = turns.dropLast().last { (t: Turn) -> Bool in !t.me && (t.result?["estimate"] != nil || Takeaway.isPlanned(t.result)) }
            let holds: Bool = last.images.isEmpty && !roughCard(lastTurn?.result)
            let before: JSON? = holds ? lastTurn?.result?["estimate"] as? JSON : nil
            let chat: [String] = turns.dropLast().filter { $0.me }.map { $0.text }
            var h = shown(e, said: last.text, photos: !pics.isEmpty, before: before, via: str(answer["via"]), reply: str(answer["reply"]), chat: chat)
            // about to put amounts back: first, was the message how much of it they had? (17 Dec, "1 of the servings")
            if !h.notes.isEmpty, let before, !asksAgainOnly(last.text), await theirShare(last.text, card: before) {
                h = shown(e, said: last.text, photos: !pics.isEmpty, before: before, via: str(answer["via"]), reply: str(answer["reply"]), chat: chat, share: true)
            }
            answer["estimate"] = h.estimate
            if !h.notes.isEmpty { answer["reply"] = ([str(answer["reply"])] + h.notes).joined(separator: " ") }
            if !pics.isEmpty && roughCard(answer) {
                answer["reply"] = str(answer["reply"]) + " Claude didn't answer, so a backup model made this one and it can be well out. Before you add it, tell me how much you had, or send the photo again in a new chat."
            }
        }
        // "pieces about 1.5 m": asked, never quietly taken one way or the other
        if let q = unitQuestion(last.text), !str(answer["reply"]).contains(q) { answer["reply"] = str(answer["reply"]) + " " + q }
        if groundNow, str(answer["kind"]) == "estimate", let e = answer["estimate"] as? JSON { answer["estimate"] = await ground(e) }
        // a recipe's ingredients checked like the recipe screen's
        if str(answer["kind"]) == "recipe", var rc = answer["recipe"] as? JSON {
            // ...except the ingredients already worked out in this chat (their own batch of chicken), which keep those numbers
            let asked = CheatDays.list(rc["ingredients"])
            // the cards for single foods first, then earlier dishes: a dish made before this fix has the table's numbers in
            // it, and mustn't be what a new one copies
            let known = turns.reversed().flatMap { CheatDays.list(($0.result?["estimate"] as? JSON)?["parts"]) }
                + turns.reversed().flatMap { CheatDays.list(($0.result?["recipe"] as? JSON)?["ingredients"]) }
            rc["ingredients"] = ChatScan.recipe(steadyRecipe(FoodReference.checked(asked).items, asked: asked, earlier: known), ChatScan.all(turns))
            answer["recipe"] = rc
        }
        if groundNow, let target = calorieTarget(last.text) { answer = fitToCalories(answer, target: target) }
        // a change to their daily calories is no food: nothing to look up, and no macros to check its number against
        // (its buttons are Just this week and Every week, whatever the reply called them; an undo's is Change my calories)
        if setsCalories(answer) {
            let back: Bool = CheatDays.list(dict(answer["edit"])["actions"]).contains { (a: JSON) -> Bool in caloriesDay(a) == -4 }
            let says: String = back ? "Change my calories" : "Just this week or Every week"
            var reply: String = str(answer["reply"])
            // (a reply that names the two already is left alone: swapped in again it read "Tap Just this week or Every week, then choose Just this week or Every week")
            if back || !reply.contains("Just this week") { reply = reply.replacingOccurrences(of: "Make these changes", with: says) }
            if !back, !reply.contains("Just this week") { reply = reply.replacingOccurrences(of: "Change my calories", with: says) }
            answer["reply"] = reply
            return answer
        }
        return saneEdit(await groundEdit(answer))
    }

    /// Changes to today's list that are really for the card just above, not added yet: "actually it was 220 g of the
    /// yogurt" came back as an update of a yogurt that isn't on the list, and Make these changes couldn't find it (16 Dec,
    /// 10 of 10 from the quick model). The card again with those parts changed or taken off, the rest as they were.
    /// Left alone when anything named is on today's list, isn't on the card, or the card's been added.
    static func onCard(_ answer: JSON, card: JSON?, added: Bool, today: [String]) -> JSON {
        guard !added, let card, str(answer["kind"]) == "edit" else { return answer }
        let acts = CheatDays.list(dict(answer["edit"])["actions"])
        var parts = CheatDays.list(card["parts"])
        guard !acts.isEmpty, !parts.isEmpty else { return answer }
        let listed: [String] = today.map { $0.lowercased() }.filter { !$0.isEmpty }
        for a in acts {
            let what = str(a["action"]), target = str(a["target"]).lowercased()
            guard ["update", "remove"].contains(what), !target.isEmpty,
                  !listed.contains(where: { $0.contains(target) || target.contains($0) }) else { return answer }
            let same = parts.firstIndex { str($0["name"]).lowercased() == target } ?? parts.firstIndex { sameNamed(str($0["name"]), target) }
            guard let i = same else { return answer }
            if what == "remove" { parts.remove(at: i); continue }
            guard let g = pos(a["grams"]), let k = num(a["kcal"]) else { return answer }
            var x: JSON = ["name": parts[i]["name"] ?? "", "usda_name": parts[i]["usda_name"] ?? "", "tags": parts[i]["tags"] ?? "", "grams": g, "kcal": k]
            // a different food, not a different amount ("sorry, was chicken breast" on a card of thigh): its new name, and
            // the old one's table match and tags go, or the check puts thigh's numbers back under thigh's name (30 Dec)
            let now: String = str(a["name"]).trimmingCharacters(in: .whitespaces)
            if !now.isEmpty, !sameNamed(now, str(parts[i]["name"])) { x["name"] = now; x["usda_name"] = ""; x["tags"] = "" }
            for m in ["protein_g", "carbs_g", "fat_g"] { x[m] = num(a[m]) ?? 0 }
            let source: String = str(a["numbers_from"]).isEmpty ? str(parts[i]["numbers_from"]) : str(a["numbers_from"])
            x["numbers_from"] = source.isEmpty ? "estimate" : source
            parts[i] = x
        }
        guard !parts.isEmpty else { return answer }
        var e = card
        e["parts"] = parts
        let grams: Double = parts.reduce(0) { $0 + (num($1["grams"]) ?? 0) }
        e["portion_g"] = grams.rounded()
        for k in ["pctBase", "aiPortion", "aiPortionKcal", "aiKcal", "flags", "trace", "weighedTotal", "weighedFrom"] { e[k] = nil }
        var out = answer
        let said = withoutButtons(str(answer["reply"]))
        out["kind"] = "estimate"; out["estimate"] = e; out["edit"] = nil
        out["reply"] = (said.contains("Make these changes") ? "I've changed it on the card." : said) + " Tap Add to put it on."
        return out
    }

    /// A food's name shares two words with what they said or what the photos showed, or it's a short name ("Croissant",
    /// "Pad thai") whose one long word they used.
    /// The meats, fish and the like a food's name names. Two names that share words but not these are different foods:
    /// "Beef hotpot rolls" isn't the "Beef and lamb hotpot rolls" of the card before, and was put back to it.
    /// A part's grams as the chat history says them: 2.5 g of sesame oil went back as "2 g" and came out as 2 g.
    static func gramsSaid(_ v: Double) -> String {
        v < 10 && abs(v - v.rounded()) >= 0.05 ? String(format: "%.1f", v) : String(Int(v.rounded()))
    }

    /// Two names for one food: every word of the shorter is in the longer ("Soy sauce" and "Dark soy sauce", "Chicken"
    /// and "Chicken breast"; never "Oyster sauce" for "Soy sauce", or "Sesame seeds" for "Sesame oil").
    static func sameNamed(_ a: String, _ b: String) -> Bool {
        let x = Set(FoodTable.words(a)), y = Set(FoodTable.words(b))
        return !x.isEmpty && !y.isEmpty && (x.isSubset(of: y) || y.isSubset(of: x))
    }

    static func proteins(_ name: String) -> Set<String> {
        let kinds: Set<String> = ["beef", "lamb", "mutton", "pork", "chicken", "turkey", "duck", "veal", "goat", "fish", "salmon", "tuna", "prawn",
                                  "shrimp", "tofu", "egg", "ham", "bacon"]
        return Set(FoodTable.words(name)).intersection(kinds)
    }

    static func soundsLike(_ name: String, _ said: Set<String>) -> Bool {
        let w = Set(FoodTable.words(name)), shared = w.intersection(said)
        return shared.count >= 2 || (w.count <= 2 && shared.contains { $0.count >= 5 })
    }

    /// Their own changes to earlier estimates of foods like this one (grams made smaller, a match swapped, a sauce added),
    /// newest first, so the AI leans their way before they have to correct it again. Nothing is trained: it's shown each time.
    static func corrections(_ rows: [JSON], text: String) -> String {
        // looser than soundsLike: any food word in common (the same kind of food is the point, and "pho" is short)
        let said = Set(FoodTable.words(text).filter { $0.count >= 3 }).subtracting(["the", "had", "was", "its", "one", "two", "what", "this", "that",
                                                                                      "with", "from", "have", "photo", "about", "just",
                                                                                      "boiled", "cooked", "fried", "baked", "grilled", "raw", "roasted", "steamed", "melted"])
        guard !said.isEmpty else { return "" }
        func g(_ v: Any?) -> String { num(v).map { "\(Int($0.rounded())) g" } ?? "?" }
        var lines: [String] = []
        for r in rows where !Set(FoodTable.words(str(r["name"]) + " " + str(r["plate"]))).isDisjoint(with: said) {
            let what = str(r["name"]) + (str(r["shop"]).isEmpty ? "" : " (\(str(r["shop"])))")
            let line: String
            switch str(r["change"]) {
            case "grams" where r["aiGrams"] != nil: line = "\(what): you said \(g(r["aiGrams"])), they later changed it to \(g(r["grams"]))"
            case "grams": line = "\(what): you said \(g(r["from"])), they made it \(g(r["to"]))"
            case "match": line = "\(what): counted as \(str(r["from"])), they changed it to \(str(r["to"]))"
            case "smaller", "bigger": line = "\(what): the whole plate made \(str(r["change"])), \(g(r["from"])) to \(g(r["to"]))"
            case "part added": line = "\(what): they added it, \(g(r["to"]))"
            default: continue   // "regular" agrees with the estimate
            }
            lines.append("- " + line)
            if lines.count == 6 { break }
        }
        guard !lines.isEmpty else { return "" }
        return "Their own corrections to your past estimates of foods like this (newest first):\n\(lines.joined(separator: "\n"))\nWhen this is the same kind of food, lean the way they corrected you, and say so in a few words; otherwise ignore them.\n"
    }

    /// Foods they've logged before that sound like this one (the #1000 Bread kabana croissant again), as they finally
    /// stood: grams and kcal after any changes they made, so the same thing from the same place starts from what they confirmed.
    @MainActor
    static func loggedBefore(_ store: Store, text: String) -> String {
        let said = Set(FoodTable.words(text).filter { $0.count >= 4 })
        guard !said.isEmpty else { return "" }
        let since = DayKey.shift(store.today, days: -180)
        let days = [(store.today, store.todayItems)] + CheatDays.list(store.doc["history"]).filter { str($0["date"]) >= since }
            .sorted { str($0["date"]) > str($1["date"]) }.map { (str($0["date"]), CheatDays.list($0["items"])) }
        var seen = Set<String>(), lines: [String] = []
        for (date, items) in days {
            for it in items {
                let name = str(it["name"]), key = name.lowercased()
                guard !seen.contains(key), soundsLike(name, said), let kcal = pos(it["kcal"]) else { continue }
                seen.insert(key)
                let g = pos(it["kcalPer100"]).map { kcal / $0 * 100 } ?? pos(it["servingSize"])
                lines.append("- \(name)\(str(it["shop"]).isEmpty ? "" : " (\(str(it["shop"])))"): \(g.map { "\(Int($0.rounded())) g, " } ?? "")\(Int(kcal)) kcal (\(date))")
                if lines.count == 5 { break }
            }
            if lines.count == 5 { break }
        }
        guard !lines.isEmpty else { return "" }
        return "They've logged things like this before, as they confirmed them:\n\(lines.joined(separator: "\n"))\nIf it's the same food from the same place, start from those grams and say so; otherwise ignore them.\n"
    }

    /// The real numbers for the foods their message names, looked up before Claude answers so it works from them
    /// instead of remembering (it said 30 kcal per 100 g of watermelon; the tables say 31).
    static func foodData(_ text: String) -> String {
        let found = FoodTable.current.named(in: text)
        guard !found.isEmpty else { return "" }
        let lines = found.map { x in
            "- \"\(x.said)\": \(x.food.name): \(Fmt.one(x.food.kcal)) kcal, protein \(Fmt.one(x.food.p)) g, carbs \(Fmt.one(x.food.c)) g, fat \(Fmt.one(x.food.f)) g"
        }.joined(separator: "\n")
        return "Food data for what they named, per 100 g, from the official food tables for \(Plan.country):\n\(lines)\nWhen one of these is the food they mean, use its numbers exactly (in answers too) and work amounts out from them; never a remembered value. These were found by matching words in their message, so some are there by accident (a sore shoulder is not pork shoulder, a bench is not a food). When their message isn't about food, or one of these is a different food from what they mean (raw versus cooked, a different dish), leave it out entirely: never mention it or its numbers, not even as an aside.\n"
    }

    /// The answer's kind names a card (estimate, plan, edit, recipe, lighter) that isn't there, or has nothing in it.
    static func missingCard(_ answer: JSON) -> Bool {
        let kind = str(answer["kind"])
        guard ["estimate", "plan", "edit", "recipe", "lighter"].contains(kind) else { return false }
        guard let card = answer[kind] as? JSON else { return true }
        switch kind {
        case "estimate": return (num(card["kcal_total"]) ?? 0) <= 0 && CheatDays.list(card["parts"]).isEmpty
        case "plan": return CheatDays.list(card["suggestions"]).isEmpty
        case "edit": return CheatDays.list(card["actions"]).isEmpty
        case "recipe": return CheatDays.list(card["ingredients"]).isEmpty
        default: return str(card["name"]).isEmpty
        }
    }

    /// A reply whose card never came: the sentences sending them to a button go, since there's no button.
    static func withoutButtons(_ reply: String) -> String {
        let sentences = reply.replacingOccurrences(of: #"(?<=[.!?])\s+"#, with: "\u{1}", options: .regularExpression)
            .components(separatedBy: "\u{1}").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        let kept = sentences.filter { $0.range(of: #"\btap\b"#, options: [.regularExpression, .caseInsensitive]) == nil }
        return kept.isEmpty || kept.count == sentences.count ? reply : kept.joined(separator: " ")
    }

    /// "Having half of each", "had a third", "2/3 of it", "75%": a share of the last estimate and nothing else, or nil.
    /// Asked of the AI, "half of each" came back as a fresh estimate (529 kcal for half of 1,017, the toppings whole).
    static func portion(_ text: String) -> (share: Double, label: String)? {
        var t = " " + text.lowercased().replacingOccurrences(of: #"[.!,]"#, with: " ", options: .regularExpression) + " "
        for w in ["i", "i'm", "im", "had", "have", "having", "ate", "eating", "only", "just", "about", "around", "roughly", "like", "of", "it", "that",
                  "this", "each", "both", "them", "the", "one", "ones", "a", "an", "is", "was", "actually", "really", "ish", "oh", "ok", "okay"] {
            t = t.replacingOccurrences(of: " \(w) ", with: " ").replacingOccurrences(of: " \(w) ", with: " ")
        }
        t = t.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let named: [String: (Double, String)] = ["half": (0.5, "half"), "1/2": (0.5, "half"), "third": (1 / 3.0, "a third"), "1/3": (1 / 3.0, "a third"),
                                                 "two thirds": (2 / 3.0, "two thirds"), "2/3": (2 / 3.0, "two thirds"), "quarter": (0.25, "a quarter"),
                                                 "1/4": (0.25, "a quarter"), "three quarters": (0.75, "three quarters"), "3/4": (0.75, "three quarters")]
        if let n = named[t] { return (n.0, n.1) }
        if let m = t.range(of: #"^\d{1,3}\s?%$"#, options: .regularExpression), let p = Double(t[m].filter(\.isNumber)), p > 0, p < 100 { return (p / 100, "\(Int(p))%") }
        return nil
    }

    /// The last estimate at a share of itself, done here rather than asked of the AI: every part at that share of its
    /// grams and numbers (toppings too), checked parts staying checked, the card starting again from 100%.
    static func scaled(_ result: JSON, share f: Double, label: String) -> JSON? {
        guard str(result["kind"]) == "estimate", var e = result["estimate"] as? JSON, !CheatDays.list(e["parts"]).isEmpty else { return nil }
        let keys = ["grams", "kcal", "protein_g", "carbs_g", "fat_g"]
        e["parts"] = CheatDays.list(e["parts"]).map { p -> JSON in
            var x = p
            for k in keys { if let v = num(p[k]) { x[k] = k == "grams" || k == "kcal" ? (v * f).rounded() : v * f } }
            return x
        }
        for k in ["portion_g", "kcal_total", "protein_g", "carbs_g", "fat_g", "aiKcal"] { if let v = num(e[k]) { e[k] = k == "portion_g" || k == "kcal_total" || k == "aiKcal" ? (v * f).rounded() : v * f } }
        let parts = CheatDays.list(e["parts"])
        e["kcal_total"] = parts.reduce(0) { $0 + (num($1["kcal"]) ?? 0) }
        e["portion_g"] = parts.reduce(0) { $0 + (num($1["grams"]) ?? 0) }
        e["aiPortion"] = nil; e["aiPortionKcal"] = nil
        e["name"] = "\(str(e["name"])), \(label)"
        var out = result
        out["estimate"] = e
        out["scaled"] = true   // already checked: the database and shop checks aren't run again over it
        out["reply"] = "That's \(label) of every part, about \(Int(num(e["kcal_total"]) ?? 0)) kcal. Add this one instead of the full amount."
        return out
    }

    /// "How much watermelon for my last 88 calories?": the calories they named, when they didn't name an amount too.
    static func calorieTarget(_ text: String) -> Double? {
        let t = text.lowercased()
        guard t.range(of: #"\d\s*(g|grams?|ml|kg)\b"#, options: .regularExpression) == nil,
              let r = t.range(of: "(" + Fmt.numberPattern + #")\s*(kcal|cals?|calories)\b"#, options: .regularExpression) else { return nil }
        return Fmt.number(String(t[r].prefix { $0.isNumber || $0 == "." || $0 == "," }))
    }

    /// A one-food estimate whose checked numbers moved off the calories they asked for (265 g of watermelon is 82 kcal,
    /// not 88): the grams change instead, so the answer is the amount that really gives those calories.
    static func fitToCalories(_ answer: JSON, target: Double) -> JSON {
        guard str(answer["kind"]) == "estimate", var e = answer["estimate"] as? JSON, target > 0 else { return answer }
        var parts = CheatDays.list(e["parts"])
        guard parts.count == 1, str(parts[0]["src"]) != "ai", let g = pos(parts[0]["grams"]), let k = pos(parts[0]["kcal"]),
              abs(k - target) >= 2 else { return answer }
        let f = target / k, newG = (g * f).rounded()
        parts[0]["grams"] = newG; parts[0]["kcal"] = target
        for m in ["protein_g", "carbs_g", "fat_g"] { parts[0][m] = (num(parts[0][m]) ?? 0) * f }
        e["parts"] = parts; e["portion_g"] = newG; e["kcal_total"] = target
        for m in ["protein_g", "carbs_g", "fat_g"] { e[m] = parts[0][m] }
        var out = answer
        out["estimate"] = e
        let old = String(Int(g.rounded())), reply = str(answer["reply"])
        out["reply"] = reply.range(of: "\\b\(old)\\b", options: .regularExpression) != nil
            ? reply.replacingOccurrences(of: "\\b\(old)\\b", with: String(Int(newG)), options: .regularExpression)
            : "That's about \(Int(newG)) g for \(Int(target)) kcal."
        return out
    }

    /// Foods added through an edit checked like an estimate's parts: each one with grams against the food data.
    @MainActor
    static func groundEdit(_ answer: JSON) async -> JSON {
        guard str(answer["kind"]) == "edit", var edit = answer["edit"] as? JSON else { return answer }
        var acts = CheatDays.list(edit["actions"])
        for i in acts.indices where ["add", "update"].contains(str(acts[i]["action"])) {
            let a = acts[i], name = str(a["name"]).isEmpty ? str(a["target"]) : str(a["name"])
            guard let g = pos(a["grams"]), let k = num(a["kcal"]) else { continue }
            let part: JSON = ["name": name, "grams": g, "kcal": k, "protein_g": a["protein_g"] ?? 0, "carbs_g": a["carbs_g"] ?? 0, "fat_g": a["fat_g"] ?? 0,
                              "numbers_from": a["numbers_from"] ?? ""]
            let checked = await ground(["name": name, "kcal_total": k, "parts": [part]])
            guard let p = CheatDays.list(checked["parts"]).first, !["ai", "label", "them"].contains(str(p["src"])) else { continue }
            if str(p["src"]) == "web" { acts[i]["grams"] = p["grams"] }
            acts[i]["kcal"] = num(p["kcal"]); acts[i]["protein_g"] = num(p["protein_g"]); acts[i]["carbs_g"] = num(p["carbs_g"]); acts[i]["fat_g"] = num(p["fat_g"])
            acts[i]["src"] = p["src"]
        }
        edit["actions"] = acts
        var out = answer
        out["edit"] = edit
        return out
    }

    /// A food-list or database number replaces the AI's only when it's in the same ballpark; a wildly different one means a wrong match.
    /// Except when the AI's own number is next to nothing (under 10 kcal per 100 g, like "2 kcal for 105 g of cabbage"): that's
    /// the AI being wrong, so the database wins.
    /// Now also by the kind of food (Sanity): when the two are far apart the one that fits wins, and a near-zero
    /// database value (a per-gram number read as per 100 g) never replaces a real food.
    static func plausible(_ db: Double?, aiKcal: Double, grams: Double, name: String = "", cookedTag: Bool? = nil) -> Bool {
        guard on("plausible") else { return (db ?? 0) > 0 }
        return Sanity.prefersDatabase(db, aiKcal: aiKcal, grams: grams, name: name, cookedTag: cookedTag)
    }

    /// Whether the AI tagged a part cooked (true) or raw (false); nil when it said neither, and the name's words decide.
    /// The tags say it outright, where words in a name can mislead ("cooked, from 189 g raw" read as raw).
    static func cooking(_ part: JSON) -> Bool? {
        guard on("cookedTags") else { return nil }
        let t = tags(part)
        // a part named as cooked is cooked, whatever it was tagged: 121 g of "Chicken breast, pan fried, no oil, from the
        // 654 g batch" was tagged raw (the batch was weighed raw) and warned about as raw chicken (16 Dec)
        let name = str(part["name"])
        let saysCooked = name.range(of: #"\b(cooked|fried|boiled|grilled|roasted|baked|steamed|poached|braised|stewed|simmered|seared)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            && name.range(of: #"\b(raw|uncooked)\b"#, options: [.regularExpression, .caseInsensitive]) == nil
        if t.contains("raw") { return saysCooked }
        return t.contains { ["cooked", "fried", "baked", "grilled", "boiled", "steamed"].contains($0) } ? true : nil
    }

    /// One part with checked numbers per 100 g.
    static func checked(_ part: JSON, kcal100: Double, p100: Double?, c100: Double?, f100: Double?, source: String, match: String = "") -> JSON {
        var x = part
        let g = num(part["grams"]) ?? 0
        x["kcal"] = (g * kcal100 / 100).rounded()
        if let p100 { x["protein_g"] = g * p100 / 100; x["carbs_g"] = g * (c100 ?? 0) / 100; x["fat_g"] = g * (f100 ?? 0) / 100 }
        x["src"] = source
        x["flagged"] = nil; x["swapped"] = nil   // a new entry's numbers are checked afresh
        if !match.isEmpty { x["match"] = match }   // the entry it was checked against, for the card and for corrections
        return x
    }

    /// What a quick look at the photos found: the foods by everyday name, and a shop if they said one or a logo shows.
    /// plate: every photo is ready-to-eat served food, uneaten (not a pack, label, receipt, menu, screenshot or leftovers):
    /// the one kind the quick model sizes as well as the careful one (27 Nov, 30 Nutrition5k plates: 9 of 15 within 20% each,
    /// 14% typical error, at a twentieth of the price). Tested on 12 photos in the scratch plate-flag check: 12 right.
    struct Spotted { let foods: [String]; let shop: String; var listing: [JSON] = []; var plate = false; var menu = false; var asking = ""; var lookup = false }

    private static let spotSchema: JSON = ["type": "object", "required": ["foods", "shop", "listing", "plate", "menu", "asking", "lookup"], "properties": [
        "lookup": ["type": "boolean", "description": "true when their message wants something found, checked or confirmed from a real source (the maker's or restaurant's own numbers, a website, the web), however they put it; else false"] as JSON,
        "asking": ["type": "string", "enum": ["numbers", "choose", "log", "table", "other"], "description": "what their message wants, however they put it: table = they are at, or about to sit down to, a meal shared at the table (a receipt or a table of dishes to share, a set menu to share) and want help with it as it goes, what to have of it, what next, how much they have had; numbers = what the food or dishes have in them (calories, protein, macros, of each or all); choose = help picking or planning what to have or order, when it is not a table of dishes being shared (which of a shared table to go for is table); log = putting what they had, ate or are eating in the diary, also when they ask you to read a menu for what was in it; other = anything else"] as JSON,
        "menu": ["type": "boolean", "description": "true when a photo is a menu, a menu board, or a page of a restaurant's or delivery app showing dishes to order, with or without energy shown"] as JSON,
        "plate": ["type": "boolean", "description": "true only when every photo shows ready-to-eat food served on a plate, in a bowl or on a table, whole and not eaten yet; false for a pack, label, bag, raw ingredients, a receipt, a menu or app page, a screenshot, or food that is part eaten or left over"] as JSON,
        "foods": ["type": "array", "items": ["type": "string"], "description": "each food or drink you can see, by its everyday name (\"croissant\", \"kabana\", \"cream cake\")"] as JSON,
        "shop": ["type": "string", "description": "the shop, café, bakery or chain if they said it, a logo or bag shows it, or the dishes' own names belong to one chain (Zinger, Big Mac, Whopper, Baconator); else empty"] as JSON,
        // tested on a DoorDash page in tools/ai-test/spot-check.js: Chicken Burger 2280, Gami Chips 3042, Cheese Snowy Chips 2550
        "listing": ["type": "array", "description": "when a photo is a menu or a delivery-app page: each dish on it with the energy it shows, kJ as printed (kcal × 4.184 if it shows kcal); a price is not energy, so a menu that shows only prices lists nothing; else empty",
                    "items": ["type": "object", "required": ["name", "kj"], "properties": ["name": ["type": "string"] as JSON, "kj": ["type": "number"] as JSON] as JSON] as JSON] as JSON] as JSON]

    /// Kept word for word with tools/ai-test/book-suits-check.js.
    static func bookAsk(_ message: String, saved: [String]) -> String {
        """
        A message to the assistant in a food diary app. The app has a book of standard recipes, each cooked from scratch with raw ingredients. Would one of those answer this message?
        book true: they want a dish or a kind of dish to cook, with nothing that a standard recipe can't meet ("something Korean with chicken for dinner", "recipe for laksa", "what can I make with mince", "a quick high protein pasta").
        book false: they want to use up food that is already cooked or left over from a meal ("what to make with the leftover turkey from Christmas dinner", "got cold roast chicken, ideas?", "last night's rice"); or they mean a recipe of their own, to cook, change, adapt or turn into something else ("my pepperoni pizza but buffalo blue cheese")\(saved.isEmpty ? "" : ", theirs being: " + saved.joined(separator: ", ")); or it isn't asking for something to cook.
        Their message: "\(message)"
        """
    }

    /// Before the recipe book answers on its own: is a standard recipe what they mean? Judged by the quick model, not a
    /// list of words (27 Dec: "What to make with the left over turkey from Christmas dinner?" got a 1.5 kg raw turkey
    /// breast roast). With no answer (offline), the book answers as before.
    @MainActor
    static func bookSuits(_ message: String, saved: [String]) async -> Bool {
        let schema: JSON = ["type": "object", "required": ["book"], "properties": ["book": ["type": "boolean"] as JSON] as JSON]
        guard let r = await Gemini.askClaude("quick", schema: schema, parts: [["text": bookAsk(message, saved: saved)]]) else { return true }
        return r["book"] as? Bool != false
    }

    /// The quick model names what's in the photos (a second or two), before the careful one sizes it all.
    @MainActor
    static func spot(_ images: [UIImage], said: String) async -> Spotted? {
        var parts: [JSON] = images.prefix(maxPhotos).compactMap { Gemini.imagePart($0) }
        parts.append(["text": "Someone logging food in a diary sent these photos and said: \"\(said)\". List the foods and drinks you can see, and the shop if they named one or a logo shows. If a photo is a menu or a delivery-app page, list its dishes with the energy shown for each. Say what their message is asking for."])
        guard let j = try? await Gemini.ask(schema: spotSchema, parts: parts, quick: true, job: "quick") else { return nil }
        let foods = (j["foods"] as? [Any] ?? []).map { str($0) }.filter { !$0.isEmpty }
        let listing = CheatDays.list(j["listing"]).filter { (num($0["kj"]) ?? 0) > 0 && !str($0["name"]).isEmpty }
        let menu: Bool = j["menu"] as? Bool == true
        // (a menu page with no energy showing may list no foods the quick model calls food: still worth the lookup)
        guard !foods.isEmpty || !listing.isEmpty || (menu && !str(j["shop"]).isEmpty) else { return nil }
        return Spotted(foods: Array(foods.prefix(8)), shop: str(j["shop"]), listing: Array(listing.prefix(12)), plate: j["plate"] as? Bool == true, menu: menu, asking: str(j["asking"]), lookup: j["lookup"] as? Bool == true)
    }

    /// An estimate's parts put straight before they're checked. "Their numbers" only when their message has a number in it,
    /// and "a label" only when there's a photo or they mention one: the #1000 Bread plate came back as "your numbers" with
    /// no numbers given, so nothing was checked. And the shop's name off each part ("#1000 Bread kabana croissant"
    /// was judged as bread).
    /// The calories in their message, kJ turned into kcal ("1,050 kcal", "4400 kJ").
    static func statedKcal(_ s: String) -> [Double] {
        guard let re = try? NSRegularExpression(pattern: #"(\d[\d,]*(?:\.\d+)?)\s*(k?cals?|calories|kj|kilojoules)\b"#, options: [.caseInsensitive]) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m -> Double? in
            guard let v = Double(ns.substring(with: m.range(at: 1)).replacingOccurrences(of: ",", with: "")) else { return nil }
            let unit: String = ns.substring(with: m.range(at: 2)).lowercased()
            return unit.hasPrefix("k") && unit.contains("j") ? v / 4.184 : v
        }
    }

    /// Every weight in a message, in grams ("1.2 kg raw, now 499g": 1200 and 499).
    static func gramsGiven(_ s: String) -> [Double] {
        let all = NSRange(s.startIndex..., in: s)
        guard let re = try? NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*(kg|kilos?|g|gr|grams?)\b"#, options: .caseInsensitive) else { return [] }
        return re.matches(in: s, range: all).compactMap { m -> Double? in
            guard let r = Swift.Range(m.range(at: 1), in: s), let u = Swift.Range(m.range(at: 2), in: s), let v = Double(s[r]) else { return nil }
            return s[u].lowercased().hasPrefix("k") ? v * 1000 : v
        }
    }

    /// A part whose calories and protein per gram are the raw food's times one weight they gave over a smaller one (654 g
    /// raw now 499 g) was worked out from their batch. Marked an estimate, the food table's cooked numbers replaced it:
    /// 135 g of that batch is 173 kcal, and became 213 (16 Dec, the quick model marks about one in six that way).
    static func batchShare(_ p: JSON, weights: [Double], region: Region = Region.current) -> Bool {
        guard weights.count >= 2, cooking(p) != false, let g = pos(p["grams"]), let k = pos(p["kcal"]), let pr = pos(p["protein_g"]) else { return false }
        let name = Set(FoodTable.words(str(p["name"])))
        let raws = FoodTable.rawMeatFoods(region).filter { (r: (name: String, food: FoodTable.Food)) -> Bool in
            Set(FoodTable.words(r.name)).isSubset(of: name)
        }
        for r in raws {
            let byKcal: Double = k / g * 100 / r.food.kcal, byProtein: Double = pr / g * 100 / r.food.p
            for raw in weights {
                for cooked in weights where cooked < raw && cooked > raw * 0.4 {
                    let ratio: Double = raw / cooked
                    if abs(byKcal - ratio) <= 0.02 * ratio && abs(byProtein - ratio) <= 0.02 * ratio { return true }
                }
            }
        }
        return false
    }

    static func tidied(_ e: JSON, said: String, photos: Bool, chat: [String] = []) -> JSON {
        let shop = str(e["shop"]).trimmingCharacters(in: .whitespaces)
        // "#1000 Bread" isn't a number they gave
        let words = shop.isEmpty ? said : said.replacingOccurrences(of: shop, with: "", options: .caseInsensitive)
        // a number, or a food from before ("same as yesterday", "that pasta again"), whose logged numbers are theirs
        // A weight or a count alone isn't their numbers: "125g beef hotpot rolls" is how much, and the calories were the
        // AI's own guess at a fatty cut, marked as theirs, so the food tables never checked it (the owner's hotpot,
        // 15 Nov). Calories, kJ or macros are; so is a batch they weighed raw and cooked (worked out from its totals).
        let figures = words.range(of: #"\d+(\.\d+)?\s*(k?cals?|calories|kj|kilojoules)\b|\d+(\.\d+)?\s*g?\s*(of\s+)?(protein|carbs?|fat)\b|\b(protein|carbs?|fat)\s*:?\s*\d|\d+\s*[pcf]\b"#,
                                  options: [.regularExpression, .caseInsensitive]) != nil
        let batch = words.range(of: #"\b(batch|raw|uncooked|cooked|now|boiled down|after cooking|before cooking)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            && words.range(of: #"\d"#, options: .regularExpression) != nil
        let gaveNumbers = figures || batch
            || words.range(of: #"\b(same|again|yesterday|last|before|earlier|usual|another|that|those|leftover|leftovers|spoke|talked|mentioned|above|both|together)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
        let label = photos || said.lowercased().contains("label")
        // A food whose numbers they gave earlier in this chat ("918 g chicken breast, boiled, now 553 g", "my dressing is
        // 310 kcal per 100 g") is still theirs when a later message only says how much ("having 200 g for lunch"): that
        // message has no figure of its own, and the part was put down as a guess and given the food table's numbers.
        func numbered(_ s: String) -> Bool {
            s.range(of: #"\d+(\.\d+)?\s*(k?cals?|calories|kj|kilojoules)\b|\d+(\.\d+)?\s*g?\s*(of\s+)?(protein|carbs?|fat)\b|\b(protein|carbs?|fat)\s*:?\s*\d|\d+\s*[pcf]\b"#, options: [.regularExpression, .caseInsensitive]) != nil
                || (s.range(of: #"\b(batch|raw|uncooked|cooked|now|boiled down|after cooking|before cooking)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
                    && s.range(of: #"\d"#, options: .regularExpression) != nil)
        }
        let earlierOwn: Set<String> = Set(chat.filter(numbered).flatMap { FoodTable.words($0) }.filter { $0.count >= 4 })
        // Totals they gave for the whole lot, that the parts add up to, are theirs on every part, whatever the AI marked:
        // the owner's KFC pack (1,050 kcal they gave, split four ways) came back as estimates, and the food tables then
        // made the burger a generic takeaway one and their Sunkist No Sugar a full-sugar cola, 184 kcal (5 Dec)
        let stated: [Double] = statedKcal(words)
        let partsKcal: Double = CheatDays.list(e["parts"]).reduce(0) { $0 + (num($1["kcal"]) ?? 0) }
        let splitTheirs: Bool = partsKcal > 0 && CheatDays.list(e["parts"]).count >= 2 && stated.contains { abs($0 - partsKcal) <= max(15, $0 * 0.02) }
        let shopPattern = NSRegularExpression.escapedPattern(for: shop) + #"(['’]s)?"#
        let weights: [Double] = (chat + [said]).flatMap { gramsGiven($0) }
        var out = e
        out["parts"] = CheatDays.list(e["parts"]).map { p -> JSON in
            var x = p
            // (a label typed out with its figures and no photo is still a label)
            let named = !earlierOwn.isDisjoint(with: FoodTable.words(str(p["name"])))
            // (a pack they scanned is from its label whatever the message says)
            let scanned: Bool = p["scanned"] as? Bool == true
            if !scanned, str(p["numbers_from"]) == "them" && !gaveNumbers && !named || str(p["numbers_from"]) == "label" && !label && !figures && !named { x["numbers_from"] = "estimate" }
            if splitTheirs && str(x["numbers_from"]) != "label" { x["numbers_from"] = "them" }
            // worked out from the raw and cooked weights they gave, whatever it was marked
            if ["", "estimate"].contains(str(x["numbers_from"])), batchShare(x, weights: weights) { x["numbers_from"] = "them" }
            let keys = habit(said, part: str(p["name"]))
            if !keys.isEmpty { x["usual_keys"] = keys }
            if !shop.isEmpty {
                let bare = str(p["name"]).replacingOccurrences(of: shopPattern, with: "", options: [.regularExpression, .caseInsensitive])
                    .replacingOccurrences(of: "()", with: "").replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–·,")))
                // (a bracket at the end is the name's own, unless the shop was all that was outside it)
                let name: String = unwrapped(bare)
                if !name.isEmpty { x["name"] = name.prefix(1).uppercased() + name.dropFirst() }
            }
            return x
        }
        // the plate's totals from its parts: the format doesn't ask for them
        let parts = CheatDays.list(out["parts"])
        if !parts.isEmpty {
            func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
            out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
            if (num(e["portion_g"]) ?? 0) <= 0 { out["portion_g"] = sum("grams").rounded() }
        }
        return out
    }

    /// A part's tags as the matcher reads them ("bought, natural" → ["bought", "natural"]).
    /// Written loosely ("cooked (baked)", "processed meat") they still count: each piece is a known tag or starts with one.
    static func tags(_ part: JSON) -> [String] {
        let known = FoodTable.tagWords.keys.sorted { $0.count > $1.count }
        var out: [String] = []
        for piece in str(part["tags"]).lowercased().split(whereSeparator: { ",()/;".contains($0) }) {
            let t = piece.trimmingCharacters(in: .whitespaces)
            if let k = known.first(where: { t == $0 || t.hasPrefix($0 + " ") }), !out.contains(k) { out.append(k) }
        }
        return out
    }

    /// A shop's items as the AI listed them ("Kabana croissant x1; Tiramisu cream cake bites x4"), each with how many.
    /// With the grams they had of one, when they said ("Large chips 125g", or as Sonnet also writes it, "Large chips x1
    /// (125 g of 237 g)"): "125g of their large chips" was counted as Nando's whole 230 g large serve, 533 kcal for 290.
    static func shopItems(_ text: String) -> [(name: String, count: Double, grams: Double?)] {
        text.split(separator: ";").compactMap { raw in
            var t = raw.trimmingCharacters(in: .whitespaces)
            guard !t.isEmpty else { return nil }
            var grams: Double?
            // the first weight in it, the one they had ("125 g of 237 g" is 125)
            if let r = t.range(of: #"\(?\s*\d+(\.\d+)?\s*g\b[^;]*$"#, options: .regularExpression) {
                let w = t[r].replacingOccurrences(of: #"^\(?\s*(\d+(\.\d+)?).*$"#, with: "$1", options: .regularExpression)
                grams = Double(w)
                t = String(t[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            }
            var count = 1.0
            if let r = t.range(of: #"\s*[x×]\s*(\d+(\.\d+)?)$"#, options: .regularExpression) {
                count = max(Double(t[r].filter { $0.isNumber || $0 == "." }) ?? 1, 1)
                t = String(t[..<r.lowerBound])
            }
            return (t, count, grams)
        }
    }

    /// "Nando's" + "'s" reads "Nando's's".
    static func possessive(_ name: String) -> String {
        let n = name.trimmingCharacters(in: .whitespaces)
        return n.hasSuffix("'s") || n.hasSuffix("’s") || n.hasSuffix("s'") ? n : n + "'s"
    }

    /// The shop's own published numbers for everything on the plate, when it publishes them for every item (a chain's
    /// nutrition page); nil otherwise, and the plate is checked part by part as usual.
    @MainActor
    /// Runs after the card's own check, so it never holds the card up: every item looked up at once, and a shop that
    /// published nothing isn't asked again for 60 days (most small bakeries, like #1000 Bread, publish nothing).
    static func fromShop(_ e: JSON) async -> JSON? {
        // a chain whose own numbers are on the phone: those, at once (ChainMenu); the web only for the rest
        // numbers read off a pack's label or given by them are already the exact ones, and a plate they put on the scale
        // is that weight: never swapped for a lookup or a chain's table, and never resized (8 Dec: 300 g of mince from a
        // 500 g pack, cooked with sauces, became 431 g and 687 kcal)
        let own = CheatDays.list(e["parts"])
        if own.contains(where: { ["label", "them"].contains(str($0["src"])) || ["label", "them"].contains(str($0["numbers_from"])) }) || e["weighedTotal"] != nil { return nil }
        if on("chainMenu"), let official = ChainMenu.order(e, code: Region.current.code) { return official }
        let shop = str(e["shop"]).trimmingCharacters(in: .whitespaces), items = shopItems(str(e["shop_items"]))
        guard !shop.isEmpty, !items.isEmpty, items.count <= 4 else { return nil }
        let d = UserDefaults.standard, key = "shops.unpublished", none = d.dictionary(forKey: key) as? [String: Double] ?? [:]
        if let at = none[shop.lowercased()], Date().timeIntervalSince1970 - at < 60 * 86400 { return nil }
        let lookups = items.map { it in Task { await Gemini.lookUpShopItem(shop: shop, item: it.name) } }
        var found: [JSON?] = []
        for task in lookups { found.append(await task.value) }
        // every item's own numbers: the shop's figures replace the estimate
        if found.allSatisfy({ $0.map(Gemini.hasNumbers) == true }) {
            // the grams they had of it, else how many: either way from the shop's numbers for its serve
            var out = sane(totals(e, parts: zip(items, found).map { it, label -> JSON in
                var x = fromLabel(it.grams.map { ["name": it.name, "grams": $0] as JSON } ?? ["name": it.name, "servings": it.count], label!)
                x["match"] = "\(possessive(shop)) \(it.name)"
                return x
            }))
            out["shopNote"] = "\(possessive(shop)) own published numbers"
            return out
        }
        // one item whose weight the shop states: the plate sized to it, its parts' numbers kept
        if items.count == 1, items[0].grams == nil, !own.contains(where: { $0["locked"] as? Bool == true }),   // nor a weight they typed for a part
           let w = found[0].flatMap({ pos($0["item_g"]) }), let now = pos(e["portion_g"]) {
            let f = w * items[0].count / now
            var out = e
            out["parts"] = CheatDays.list(e["parts"]).map { p -> JSON in
                var x = p
                x["grams"] = ((num(p["grams"]) ?? 0) * f).rounded(); x["kcal"] = ((num(p["kcal"]) ?? 0) * f).rounded()
                for m in ["protein_g", "carbs_g", "fat_g"] { if let v = num(p[m]) { x[m] = v * f } }
                return x
            }
            let parts = CheatDays.list(out["parts"])
            func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
            out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
            out["portion_g"] = sum("grams").rounded()
            out["shopNote"] = "Sized from \(possessive(shop)) listed weight (\(Fmt.int(w)) g each)"
            return out
        }
        if found.allSatisfy({ $0 == nil }) { var n = none; n[shop.lowercased()] = Date().timeIntervalSince1970; d.set(n, forKey: key) }
        return nil
    }

    /// Parts with numbers from a food table, less any whose numbers still look wrong for that kind of food (the pho's
    /// noodles showed "6 of 6 checked" beside a warning about them).
    static func checkedCount(_ parts: [JSON]) -> Int {
        parts.filter { !["", "ai", "label", "them", "web"].contains(str($0["src"])) && $0["flagged"] as? Bool != true }.count
    }

    /// What was checked, counting every part with a tick (28 Nov, design/checked-line-mockup: the steak and the salsa from
    /// its recipe both had ticks under "1 of 2 parts checked"). All from the food tables reads as it always has; with
    /// others it says where each came from: "2 of 2 parts checked: 1 against the food database, 1 from what you told me".
    /// Nil when nothing has a tick.
    static func checkedLine(_ parts: [JSON]) -> String? {
        let ticked = parts.filter { !["", "ai"].contains(str($0["src"])) && $0["flagged"] as? Bool != true }
        let tables = checkedCount(parts)
        guard !ticked.isEmpty else { return nil }
        let of = "\(ticked.count) of \(parts.count) part\(parts.count == 1 ? "" : "s") checked"
        if tables == ticked.count { return of + " against the food database" }
        func n(_ src: String) -> Int { ticked.filter { str($0["src"]) == src }.count }
        let pieces = [(tables, "against the food database"), (n("them"), "from what you told me"), (n("label"), "from its label"), (n("web"), "found online")]
            .filter { $0.0 > 0 }.map { "\($0.0) \($0.1)" }
        return of + ": " + pieces.joined(separator: ", ")
    }

    /// Numbers that don't fit the kind of food the part is (more protein than a dessert can have, calories out of its range).
    static func wrongFor(_ x: JSON) -> Bool {
        !Sanity.check(name: str(x["name"]), grams: num(x["grams"]), kcal: num(x["kcal"]) ?? 0, p: num(x["protein_g"]), c: num(x["carbs_g"]), f: num(x["fat_g"]), cookedTag: cooking(x)).flags.isEmpty
    }

    /// An earlier card's part whose numbers don't fit its kind of food (checked before a fix: the tiramisu counted as
    /// cocoa powder), so nothing later copies them. Their own numbers (a label, a batch boiled down) are theirs and stay.
    static func stale(_ x: JSON) -> Bool {
        let own = ["them", "label"].contains(str(x["numbers_from"])) || ["them", "label"].contains(str(x["src"]))
        return !own && wrongFor(x)
    }

    /// A part checked against a table entry whose numbers don't fit that kind of food (rice noodles at 8 g protein a
    /// 100 g): the closest other entry that does fit, with a line saying so; nil when the first was fine or none fits.
    static func rematched(_ part: JSON, from first: FoodTable.Food, table: FoodTable = .current) -> JSON? {
        guard on("rematched") else { return nil }
        let name = str(part["name"])
        func wrong(_ x: JSON) -> Bool {
            !Sanity.check(name: name, grams: num(x["grams"]), kcal: num(x["kcal"]) ?? 0, p: num(x["protein_g"]), c: num(x["carbs_g"]), f: num(x["fat_g"]), cookedTag: cooking(x)).flags.isEmpty
        }
        guard wrong(part) else { return nil }
        // never another food altogether ("Couscous salad with herbs" went from couscous to a yoghurt sauce for salads)
        for alt in table.alternatives(name, tags: tags(part), matched: first.name, limit: 8).dropFirst() where sameFood(name, alt.name) && !FoodReference.differentDish(name, alt.name) {
            var x = checked(part, kcal100: alt.kcal, p100: alt.p, c100: alt.c, f100: alt.f, source: table.src, match: alt.name)
            guard !wrong(x) else { continue }
            x["swapped"] = "\(name): changed to \(alt.name), as the first match's numbers looked wrong for \(Sanity.range(name)?.label ?? "it")"
            return x
        }
        return nil
    }

    /// The lines under a reply saying what was checked ("3 of 3 parts checked against the food database").
    static func trail(_ e: JSON, shopFound: Bool) -> [String] {
        let parts = CheatDays.list(e["parts"])
        var t: [String] = []
        if !str(e["shopNote"]).isEmpty { t.append(str(e["shopNote"])) }
        else if let line = checkedLine(parts) { t.append(line) }
        t += parts.compactMap { str($0["swapped"]).isEmpty ? nil : str($0["swapped"]) }
        let shop = str(e["shop"])
        if !shop.isEmpty && !shopFound && !shopItems(str(e["shop_items"])).isEmpty { t.append("\(shop) doesn't publish its numbers") }
        return t
    }

    /// A brand part from the label found online: so many of its servings, or its weight at the label's rate.
    /// A part's numbers as the AI first gave them.
    static func firstSay(_ p: JSON) -> JSON {
        var w: JSON = [:]
        for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { if let v = num(p[k]) { w[k] = v } }
        return w
    }

    /// Numbers a food can have: no more than 9 kcal a gram (pure fat), and no more protein, carbs and fat than it weighs.
    /// Stricter than physical, for whether the AI's own calories can be trusted to say which food a part is: a small
    /// part gets no flat allowance (5 g of oyster sauce at 25 kcal and 5.8 g of protein and carbs passed physical's +1 g).
    static func believable(_ x: JSON) -> Bool {
        guard physical(x), let g = pos(x["grams"]) else { return physical(x) }
        let k = num(x["kcal"]) ?? 0, m = (num(x["protein_g"]) ?? 0) + (num(x["carbs_g"]) ?? 0) + (num(x["fat_g"]) ?? 0)
        return k <= 9.2 * g + 1 && m <= 1.05 * g + min(1, 0.1 * g)
    }

    static func physical(_ x: JSON) -> Bool {
        guard let g = pos(x["grams"]) else { return true }
        let k = num(x["kcal"]) ?? 0, m = (num(x["protein_g"]) ?? 0) + (num(x["carbs_g"]) ?? 0) + (num(x["fat_g"]) ?? 0)
        return k <= 9.2 * g + 5 && m <= 1.05 * g + 1
    }

    /// The last word on a card's numbers, after every check and correction: a part whose numbers can't be true is put
    /// back to the AI's own, when those could be, and says so. No check may leave a part worse than the AI gave it.
    /// (The soup base they drank was put at 793 kcal for 26 g by a label found on the web, and the card at 1,426 kcal
    /// where the AI had said 788.)
    static func guarded(_ e: JSON) -> JSON {
        guard on("guarded") else { return e }
        var parts = CheatDays.list(e["parts"]), notes: [String] = [], put = false
        for i in parts.indices where !physical(parts[i]) {
            guard let w = parts[i]["was"] as? JSON, physical(w) else { continue }
            for k in ["grams", "kcal", "protein_g", "carbs_g", "fat_g"] { parts[i][k] = w[k] }
            parts[i]["src"] = "ai"; parts[i]["match"] = nil; parts[i]["flagged"] = true
            notes.append("\(str(parts[i]["name"])): what it was checked against couldn't be true for its weight, so the first estimate stands.")
            put = true
        }
        guard put else { return e }
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        var out = e
        out["parts"] = parts
        out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
        out["portion_g"] = sum("grams").rounded()
        // the warnings about the numbers now gone go with them
        let gone = Set(parts.filter { $0["was"] != nil && str($0["src"]) == "ai" }.map { str($0["name"]) })
        out["flags"] = (e["flags"] as? [String] ?? []).filter { f in !gone.contains { f.hasPrefix($0 + ":") } } + notes
        return out
    }

    static func fromLabel(_ part: JSON, _ label: JSON) -> JSON {
        guard let serving = pos(label["serving_g"]), let kcal = pos(label["kcal"]) else { return part }
        // a count only when it comes near the weight it goes with: two bottles of wine (1,500 g, "servings" 2) came out as
        // two of the label's 100 ml, 162 kcal for 1,230 (24 Dec). Their servings weren't the label's, so the weight counts.
        let counted = pos(part["servings"]).map { serving * $0 }, said = pos(part["grams"])
        let agree: Bool = { guard let c = counted, let s = said else { return true }; return c >= s * 0.5 && c <= s * 2 }()
        let grams = (agree ? counted : nil) ?? said ?? serving, f = grams / serving
        var x = part
        x["grams"] = grams.rounded(); x["kcal"] = (kcal * f).rounded()
        for m in ["protein_g", "carbs_g", "fat_g"] { x[m] = (num(label[m]) ?? 0) * f }
        x["src"] = "web"; x["source"] = label["source"] ?? ""
        return x
    }

    /// The plate's totals from its parts, once any part has been checked.
    static func totals(_ e: JSON, parts: [JSON]) -> JSON {
        guard parts.contains(where: { str($0["src"]) != "ai" }) else { var out = e; out["parts"] = parts; return out }
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        var out = e
        out["parts"] = parts; out["aiKcal"] = e["kcal_total"] ?? 0
        out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
        out["portion_g"] = sum("grams").rounded()
        return out
    }

    // What the checks look up beyond the phone, swapped for stand-ins in the replay tests (ReplayTests): a label found
    // on the web for a branded product, and the food database through the server. With ownFoods off, their own scans
    // and logged labels aren't looked at either, so a replay comes out the same on any phone.
    @MainActor static var findLabel: (String) async -> JSON? = { await Gemini.lookUpLabel($0) }
    @MainActor static var findFoods: ([String]) async -> [Any]? = { asked in
        guard let res = try? await Supabase.shared.call("/functions/v1/food", body: ["foods": asked], timeout: 8), res.1 == 200,
              let j = (try? JSONSerialization.jsonObject(with: res.0)) as? JSON else { return nil }
        return j["results"] as? [Any]
    }
    /// A plain food looked up online, to settle a check that landed far from the estimate (never from a unit test).
    @MainActor static var findFood: (String) async -> JSON? = { NSClassFromString("XCTestCase") != nil ? nil : await Gemini.lookUpFood($0) }
    @MainActor static var ownFoods = true

    /// Checks switched off, by name, so the replay tests can measure what each one does to the cards (ChecksOffTests).
    /// Always empty in the app.
    static var off: Set<String> = []
    static let switchable = ["tidied", "held", "unfolded", "ground", "reference", "rematched", "rawWeight", "plausible", "sameCooking", "sameFood",
                             "sane", "guarded", "keepingEarlier", "steady", "cookedTags", "totalled", "judged"]
    static func on(_ check: String) -> Bool { !off.contains(check) }

    /// The card as it first shows: the AI's estimate tidied, then held to the last card. Each step's result is kept
    /// on the card's trace, with which AI answered.
    static func shown(_ e: JSON, said: String, photos: Bool, before: JSON?, via: String = "", reply: String = "", chat: [String] = [], share: Bool = false) -> (estimate: JSON, notes: [String]) {
        var cur = traced(via.isEmpty ? "AI" : "AI (\(via))", e)
        if on("tidied") { cur = carried(cur, tidied(cur, said: said, photos: photos, chat: chat), "tidied") }
        var notes: [String] = []
        if on("held") {
            let h = held(cur, before: before, said: said, share: share)
            cur = carried(cur, h.estimate, "held to the last card"); notes = h.notes
        }
        // the plate's weight from their scale, typed with the photo or read off a scale in it: the parts add up to it
        if on("totalled"), photos, let w = weighedTotal(said).map({ ($0, "typed") }) ?? scaleRead(reply).map({ ($0, "scale") }) {
            cur = carried(cur, totalled(cur, w.0, from: w.1), "held to the \(Fmt.int(w.0)) g on their scale")
        } else if let w = before?["weighedTotal"], cur["weighedTotal"] == nil {
            // a follow-up on a weighed plate: still the scale's weight (the parts are held by their locks)
            cur["weighedTotal"] = w; cur["weighedFrom"] = before?["weighedFrom"]
        }
        return (cur, notes)
    }

    /// Every check after the card shows: parts put back, the food tables, the last card's numbers, earlier cards.
    /// The chat uses this, and the replay tests run past cards through it.
    @MainActor
    static func checkedCard(_ e: JSON, before: JSON?, earlier: [JSON]) async -> JSON {
        var cur = on("unfolded") ? carried(e, unfolded(e, earlier: earlier), "parts put back from an earlier card") : e
        if on("steady") { cur = carried(cur, stillTheirs(cur, earlier: earlier), "the same numbers as their own on an earlier card") }
        if on("ground") { cur = carried(cur, await ground(cur), "checked against the food tables") }
        if on("keepingEarlier") { cur = carried(cur, keepingEarlier(cur, before), "kept the last card's numbers") }
        return stillByHand(on("steady") ? carried(cur, steady(cur, earlier: earlier), "kept steady with earlier cards") : cur, before)
    }

    /// More of a food whose numbers were their own on an earlier card in this chat, at the same calories and protein per
    /// gram, is still theirs even when the AI marks it an estimate: after 135 g and 99 g of their 654 g raw batch, the
    /// next 121 g (155 kcal, the batch's own rate) was marked an estimate and the food table made it 191 (16 Dec).
    static func stillTheirs(_ e: JSON, earlier: [JSON]) -> JSON {
        let theirs = earlier.flatMap { CheatDays.list($0["parts"]) }.filter { o in
            str(o["numbers_from"]) == "them" && pos(o["grams"]) != nil && pos(o["kcal"]) != nil && pos(o["protein_g"]) != nil
        }
        guard !theirs.isEmpty else { return e }
        var changed = false
        let parts = CheatDays.list(e["parts"]).map { p -> JSON in
            guard ["", "estimate"].contains(str(p["numbers_from"])), let g = pos(p["grams"]), let k = pos(p["kcal"]), let pr = pos(p["protein_g"]) else { return p }
            let name = str(p["name"]), words = Set(FoodTable.words(name)), mine = figures(name)
            let same = theirs.contains { o in
                guard let og = pos(o["grams"]), let ok = pos(o["kcal"]), let op = pos(o["protein_g"]) else { return false }
                let other = figures(str(o["name"]))
                if !mine.isEmpty, !other.isEmpty, mine.isDisjoint(with: other) { return false }   // another batch
                let kcalPer: Double = ok / og, proteinPer: Double = op / og
                return abs(k / g - kcalPer) <= 0.03 * kcalPer && abs(pr / g - proteinPer) <= 0.03 * proteinPer
                    && proteins(str(o["name"])) == proteins(name) && soundsLike(str(o["name"]), words)
            }
            guard same else { return p }
            var x = p; x["numbers_from"] = "them"; changed = true
            return x
        }
        guard changed else { return e }
        var out = e
        out["parts"] = parts
        return out
    }

    /// A part they set by hand on the last card, still at that amount on this one, is still theirs: the mark carries on,
    /// so the card after this one is told to keep it too.
    static func stillByHand(_ e: JSON, _ before: JSON?) -> JSON {
        let was = CheatDays.list(before?["parts"]).filter { $0["byHand"] as? Bool == true }
        guard !was.isEmpty else { return e }
        func key(_ p: JSON) -> String { str(p["name"]).lowercased().trimmingCharacters(in: .whitespaces) }
        var out = e
        out["parts"] = CheatDays.list(e["parts"]).map { p -> JSON in
            guard let o = was.first(where: { key($0) == key(p) }), abs((num(o["grams"]) ?? 0) - (num(p["grams"]) ?? -9)) < 1.5 else { return p }
            var x = p; x["byHand"] = true; x["byHandFrom"] = o["byHandFrom"]; return x
        }
        return out
    }

    /// A card's parts one line each, and its total: what a step left it as.
    static func traceLines(_ e: JSON) -> [String] {
        func n(_ v: Any?) -> String { let d = num(v) ?? 0; return abs(d - d.rounded()) < 0.05 ? String(Int(d.rounded())) : String(format: "%.1f", d) }
        return CheatDays.list(e["parts"]).map { p in
            let src = str(p["src"]).isEmpty ? str(p["numbers_from"]) : str(p["src"]), m = str(p["match"])
            return "\(str(p["name"])) · \(n(p["grams"])) g · \(n(p["kcal"])) kcal · P\(n(p["protein_g"])) C\(n(p["carbs_g"])) F\(n(p["fat_g"]))"
                + (src.isEmpty ? "" : " · \(src)") + (m.isEmpty ? "" : " (\(m))")
        } + ["total \(n(e["kcal_total"] ?? CheatDays.list(e["parts"]).reduce(0.0) { $0 + (num($1["kcal"]) ?? 0) })) kcal"]
    }

    /// The card with this step added to its trace, when the step changed what it shows.
    static func traced(_ step: String, _ e: JSON) -> JSON {
        var t = CheatDays.list(e["trace"]), out = e
        let now = traceLines(e)
        if let last = t.last, last["lines"] as? [String] == now { return e }
        t.append(["step": step, "lines": now])
        out["trace"] = t
        return out
    }

    /// A step's result, carrying the trace so far (a step may build its card afresh) with the step added.
    static func carried(_ from: JSON, _ to: JSON, _ step: String) -> JSON {
        var n = to
        n["trace"] = from["trace"]
        return traced(step, n)
    }

    /// The chat as text, with what every step did to each card: to paste into a report when a card comes out wrong.
    static func report(_ turns: [Turn]) -> String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        var out = ["Cheat Days \(v), assistant chat"]
        for t in turns {
            out.append((t.me ? "Me: " : "Assistant: ") + t.text + (t.images.isEmpty ? "" : " (\(t.images.count) photo\(t.images.count == 1 ? "" : "s"))"))
            for b in t.scans { out.append("  [scanned: \(ChatScan.name(b)), \(ChatScan.line(b))]") }
            if let ta = t.result?["takeaway"] as? JSON {
                out.append("  [planned from \(str(ta["restaurant"])) for \(Int(num(ta["kcal"]) ?? 0)) kcal, \(Int(num(ta["aim"]) ?? 0)) g protein · \(str(ta["source"]))]")
                for c in CheatDays.list(ta["combos"]) { out.append("    \(str(c["title"])) · \(Int(num(c["kcal"]) ?? 0)) kcal · P\(Int(num(c["p"]) ?? 0))") }
            }
            // the recipe card as it showed (21 Nov: left out, a tinga chat's recipes came through as "total 0 kcal")
            // (only one that's there: a turn with no recipe has an empty one, which the chat doesn't show)
            if let rc = t.result?["recipe"] as? JSON, !CheatDays.list(rc["ingredients"]).isEmpty {
                let ings = CheatDays.list(rc["ingredients"]), portions = max(1, num(rc["portions"]) ?? 1)
                let sum = { (k: String) in ings.reduce(0) { $0 + (num($1[k]) ?? 0) } }
                out.append("  [recipe \(str(rc["name"])) · \(Fmt.one(portions)) portion\(portions == 1 ? "" : "s") · per portion \(Int((sum("kcal") / portions).rounded())) kcal · P\(Fmt.one(sum("protein_g") / portions)) C\(Fmt.one(sum("carbs_g") / portions)) F\(Fmt.one(sum("fat_g") / portions))]")
                for i in ings {
                    out.append("    \(str(i["name"])) · \(Int((num(i["grams"]) ?? 0).rounded())) g · \(Int((num(i["kcal"]) ?? 0).rounded())) kcal · P\(Fmt.one(num(i["protein_g"]) ?? 0)) C\(Fmt.one(num(i["carbs_g"]) ?? 0)) F\(Fmt.one(num(i["fat_g"]) ?? 0))")
                }
                let steps = (rc["steps"] as? [Any])?.map { str($0) } ?? []
                for (n, s) in steps.enumerated() { out.append("    \(n + 1). \(s)") }
                out.append("    batch \(Int(sum("kcal").rounded())) kcal")
            }
            if let pl = t.result?["places"] as? JSON {
                out.append("  [places in \(str(pl["area"])) for \(Int(num(pl["kcal"]) ?? 0)) kcal, \(Int(num(pl["protein"]) ?? 0)) g protein]")
                for x in CheatDays.list(pl["places"]) {
                    out.append("    \(str(x["name"])): \(str(x["dish"])) · \(Int(num(x["kcal"]) ?? 0)) kcal · P\(Int(num(x["protein_g"]) ?? 0)) · \(str(x["published"]) == "none" ? "estimated" : "published")")
                }
            }
            if let op = t.result?["options"] as? JSON {
                out.append("  [\(str(op["asked"])) at \(str(op["restaurant"]))\(((op["with"] as? [String]) ?? []).isEmpty ? "" : " with " + ((op["with"] as? [String]) ?? []).joined(separator: ", "))]")
                for x in CheatDays.list(op["items"]) { out.append("    \(str(x["name"])) · \(Int(num(x["kcal"]) ?? 0)) kcal · P\(Int(num(x["p"]) ?? 0)) · \(str(x["tier"]))") }
            }
            // (22 Dec) changes too, and the kind when it has no card: a calorie change that showed nothing left no trace here
            if let r = t.result, !t.me {
                let acts: [JSON] = CheatDays.list(dict(r["edit"])["actions"])
                let lines: [String] = acts.map { (a: JSON) -> String in
                    let k: Int = Int(num(a["kcal"]) ?? 0)
                    return str(a["action"]) + " \"" + str(a["target"]) + "\" " + str(a["name"]) + " \(k) kcal"
                }
                if str(r["kind"]) == "edit" || !acts.isEmpty { out.append("  [" + str(r["kind"]) + ": " + lines.joined(separator: "; ") + "]") }
                else if str(r["kind"]) == "answer", promisesButton(r) { out.append("  [answer, no card]") }
            }
            // (an empty one isn't a card: a spoken answer came through as "total 0 kcal")
            guard let e = t.result?["estimate"] as? JSON, !CheatDays.list(e["parts"]).isEmpty || (num(e["kcal_total"]) ?? 0) > 0 else { continue }
            for st in CheatDays.list(e["trace"]) {
                out.append("  [\(str(st["step"]))]")
                out += (st["lines"] as? [String] ?? []).map { "    " + $0 }
            }
            let flags = e["flags"] as? [String] ?? []
            if !flags.isEmpty { out.append("  warnings: " + flags.joined(separator: " | ")) }
        }
        return out.joined(separator: "\n")
    }

    /// Check each part: the app's own food list first, then the food database through the server (if it's set up).
    @MainActor
    static func ground(_ e: JSON) async -> JSON {
        var parts = CheatDays.list(e["parts"]).filter { (num($0["grams"]) ?? 0) > 0 }.map { p -> JSON in
            var x = p; x["src"] = "ai"
            if x["was"] == nil { x["was"] = firstSay(p) }   // the AI's own numbers, to fall back on (see `guarded`)
            return x
        }
        guard !parts.isEmpty else { return e }
        let first: [JSON] = parts   // the AI's own numbers for each part, for `tooFar`
        var ask: [Int] = []
        for i in parts.indices {
            let x = parts[i], g = num(x["grams"]) ?? 0
            // the one they said they always have ("that mayo I use every lunch"), from what they've logged: it came
            // out as any full-fat mayonnaise, 47 kcal where their light one is 29
            if ownFoods, let keys = x["usual_keys"] as? [String], let u = usual(keys) {
                var y = checked(x, kcal100: u.kcal100, p100: u.p100, c100: u.c100, f100: u.f100, source: "label", match: u.food)
                y["name"] = u.food; y["numbers_from"] = "them"
                parts[i] = y; continue
            }
            // numbers from their label or their own words win: the Portuguese chicken's label (163 kcal per 100 g cooked)
            // was swapped for a generic roast chicken's 190
            if ["label", "them"].contains(str(x["numbers_from"])) { parts[i]["src"] = x["numbers_from"]; continue }
            // nothing in it at all by the AI's count (water, ice, salt): left at nothing. The 60 g of water for a
            // cornflour slurry was matched to tonic water, 14 kcal (9 Dec)
            if ["kcal", "protein_g", "carbs_g", "fat_g"].allSatisfy({ (num(x[$0]) ?? 0) == 0 }) { continue }
            // a food they logged from its own label: theirs, not the table's (Kenny's ice cream was counted as plain ice cream, 195 for 106)
            if ownFoods, let y = await yours(str(x["name"])), nearOwn(y.kcal100, x), plausible(y.kcal100, aiKcal: believable(x) ? num(x["kcal"]) ?? 0 : 0, grams: g, name: str(x["name"])) { parts[i] = checked(x, kcal100: y.kcal100, p100: y.p100, c100: y.c100, f100: y.f100, source: "label", match: y.food); continue }
            // a branded product: its own label from the web, or the AI's guess (44 kcal for a Monarc mango stick, label 43;
            // generic frozen yogurt made it 57)
            if str(x["numbers_from"]) == "brand" {
                // only a label that can be true, for this part: a page gave 1,269 kcal for a 41 g serving, and the
                // soup base they drank came out at 793 kcal for 26 g
                if let found = await findLabel(str(x["name"])), case let y = fromLabel(x, found), physical(y) { parts[i] = y }
                continue
            }
            // a species or cut we've checked: before any list or database, unless its numbers don't fit the kind of food
            // the part is (a cocoa-dusted tiramisu isn't cocoa powder)
            // Cooked from a raw weight they gave ("Chicken breast, cooked, from 189 g raw"): checked as that much of the
            // raw food, its cooked grams kept, since all of it is the raw lot's totals whatever it weighs cooked. The
            // card had raw chicken's numbers on its 142 g cooked guess instead: 139 kcal where 189 g raw is 185, 17 Nov.
            if on("rawWeight"), let rawG = Sanity.rawWeight(str(x["name"])),
               str(x["name"]).range(of: #"\b(fried|fry|batter|battered|crumbed|breaded|coated|oil)\b"#, options: [.regularExpression, .caseInsensitive]) == nil {
                var probe = x
                probe["name"] = Sanity.rawName(str(x["name"])); probe["grams"] = rawG; probe["tags"] = "raw"
                if var y = tableMatch(probe) {
                    y["name"] = x["name"]; y["grams"] = x["grams"]; y["tags"] = x["tags"]
                    parts[i] = y; continue
                }
            }
            if let y = tableMatch(x) { parts[i] = y } else { ask.append(i) }
        }
        if !ask.isEmpty {
            let names = ask.map { str(parts[$0]["usda_name"]).isEmpty ? str(parts[$0]["name"]) : str(parts[$0]["usda_name"]) }
            for start in stride(from: 0, to: ask.count, by: 10) {   // the function takes 10 at a time
                let batch = Array(ask[start..<min(start + 10, ask.count)]), asked = Array(names[start..<min(start + 10, ask.count)])
                guard let found = await findFoods(asked) else { continue }
                for (k, i) in batch.enumerated() where k < found.count {
                    guard let r = found[k] as? JSON, FoodReference.sameFood(asked: asked[k], got: str(r["name"])),
                          !otherNoodle(str(parts[i]["name"]), str(r["name"])),
                          sameCooking(str(parts[i]["name"]), str(r["name"])),
                          !FoodReference.differentDish(str(parts[i]["name"]), str(r["name"])) else { continue }
                    let x = parts[i]
                    if plausible(num(r["kcal100"]), aiKcal: believable(x) ? num(x["kcal"]) ?? 0 : 0, grams: num(x["grams"]) ?? 0, name: str(x["name"])) {
                        parts[i] = checked(x, kcal100: num(r["kcal100"]) ?? 0, p100: num(r["p100"]), c100: num(r["c100"]), f100: num(r["f100"]), source: "usda", match: str(r["name"]))
                    }
                }
            }
        }
        // the last look at every check: one that moved a part a long way from the estimate is looked up online, and
        // whichever of the two that agrees with stands (see `settle`)
        var notes: [String] = []
        for i in parts.indices where i < first.count && tooFar(parts[i], from: first[i]) {
            let r = settle(first[i], parts[i], online: await findFood(str(first[i]["name"])))
            parts[i] = r.part
            if !r.note.isEmpty { notes.append(r.note) }
        }
        // which food an entry is, by what the names mean (see `judged`)
        if on("judged") { parts = await judged(parts, first: first) }
        var out: JSON = guarded(sane(totals(e, parts: parts)))
        if !notes.isEmpty { out["flags"] = (out["flags"] as? [String] ?? []) + notes }
        return out
    }

    /// (19 Dec) Whether each table entry is the food the part is, judged by the quick model from the two names and their
    /// numbers, in one call a card: a part whose entry is another food goes back to the estimate. The word checks and
    /// `tooFar` (three times out) let these through on one card: a steamed bao bun counted as a chicken-filled one,
    /// brioche French toast as plain (202 kcal for 295), mascarpone as cream cheese, hazelnut praline as hazelnuts.
    /// Never for their own numbers or labels. No answer: the entries stand, as before.
    static let judgeAsk = "Each numbered line has a food someone ate, then the food-table entry its numbers were taken from, each with kcal, protein, carbs and fat per 100 g (the food's own are an estimate). For each line say whether the entry is the same food, so that its numbers are right for what was eaten. same: the same food under the table's own name, or one so near that its numbers fit (a garlic mayonnaise and mayonnaise, the same cut cooked much the same way, another variety of the same plain food such as one white rice for another, steamed for boiled, a mixture and the ingredient that is nearly all of it). other: a different food with a similar name; a filled food for a plain one or the reverse (a pork dumpling for a dumpling wrapper); a plainer or richer version (sponge cake for cheesecake, single cream for clotted cream); a made thing counted as one of its ingredients (peanuts for peanut brittle); cooked without fat when the food was fried. An estimate is often a little out, so a gap in the numbers alone is no reason for other; a gap that fits a difference in the names is. When it could be either, same. Answer for every line."
    // one string a line, what differs before the word: the model settles on the difference first (asked for the word alone it
    // turned away good entries, almond milk for almond beverage, 5 runs in 8), and a dictionary's keys reach the server in any order
    static let judgeVerdict = "what differs between the food and the entry, a few words (none when nothing does), then a semicolon and one word: same or other"
    private static let judgeSchema: JSON = ["type": "object", "required": ["verdicts"], "properties": [
        "verdicts": ["type": "array", "items": ["type": "object", "required": ["n", "verdict"], "properties": [
            "n": ["type": "integer", "description": "the line's number"] as JSON, "verdict": ["type": "string", "description": judgeVerdict] as JSON] as JSON] as JSON] as JSON]]
    /// The numbers of the lines whose entry is another food (never from a unit test); nil when there's no answer.
    @MainActor static var judge: ([String]) async -> [Int]? = { lines in
        guard NSClassFromString("XCTestCase") == nil else { return nil }
        let ask: String = judgeAsk + "\n" + lines.joined(separator: "\n")
        guard let a = await Gemini.askClaude("quick", schema: judgeSchema, parts: [["text": ask]]) else { return nil }
        return CheatDays.list(a["verdicts"]).filter { judgedOther(str($0["verdict"])) }.compactMap { num($0["n"]).map { Int($0) } }
    }
    static func judgedOther(_ verdict: String) -> Bool {
        let last: String = verdict.lowercased().split(separator: ";").last.map(String.init) ?? ""
        return last.trimmingCharacters(in: CharacterSet(charactersIn: " .")) == "other"
    }

    static func judgeLine(_ n: Int, _ first: JSON, _ now: JSON) -> String? {
        guard let g0 = pos(first["grams"]), let g1 = pos(now["grams"]) else { return nil }
        func per(_ x: JSON, _ g: Double) -> String {
            func v(_ k: String) -> String { Fmt.int((num(x[k]) ?? 0) / g * 100) }
            return v("kcal") + " kcal, P" + v("protein_g") + " C" + v("carbs_g") + " F" + v("fat_g")
        }
        return String(n) + ". " + str(first["name"]) + " (" + per(first, g0) + ") <- " + str(now["match"]) + " (" + per(now, g1) + ")"
    }

    @MainActor static func judged(_ parts: [JSON], first: [JSON]) async -> [JSON] {
        var lines: [String] = [], at: [Int] = []
        for i in parts.indices where i < first.count {
            let x: JSON = parts[i], src: String = str(x["src"]), m: String = str(x["match"])
            guard !["ai", "them", "label", "brand", "web"].contains(src), !["them", "label", "brand"].contains(str(x["numbers_from"])),
                  !m.isEmpty, m.lowercased() != str(x["name"]).lowercased(), believable(first[i]),
                  let line = judgeLine(at.count + 1, first[i], x) else { continue }
            lines.append(line); at.append(i)
        }
        guard !lines.isEmpty, let other = await judge(lines) else { return parts }
        var out: [JSON] = parts
        for n in other where n >= 1 && n <= at.count { out[at[n - 1]] = first[at[n - 1]] }
        return out
    }

    /// The estimate and the entry it was checked against are far apart (`tooFar`): what the food usually has, found
    /// online, decides. Near the entry (within 1.6 times, or 8 kcal): the entry was right. Near the estimate: the
    /// estimate stands. Near neither: the online numbers are used. Nothing found: the estimate stands, flagged.
    static func settle(_ first: JSON, _ matched: JSON, online: JSON?) -> (part: JSON, note: String) {
        let name: String = str(first["name"]), m: String = str(matched["match"]), entry: String = m.isEmpty ? "" : " (\(m))"
        var est: JSON = first
        guard let o = online, let per = pos(o["serving_g"]), let kcal = pos(o["kcal"]), let g = pos(first["grams"]) else {
            est["flagged"] = true
            return (est, "\(name): the entry it matched\(entry) was far from the estimate, so the estimate stands.")
        }
        func per100(_ k: String) -> Double? { num(o[k]).map { $0 / per * 100 } }
        var web: JSON = checked(first, kcal100: kcal / per * 100, p100: per100("protein_g"), c100: per100("carbs_g"), f100: per100("fat_g"), source: "web")
        web["source"] = o["source"] ?? ""
        guard physical(web) else {
            est["flagged"] = true
            return (est, "\(name): the entry it matched\(entry) was far from the estimate, so the estimate stands.")
        }
        let k: Double = num(web["kcal"]) ?? 0
        func near(_ other: JSON) -> Bool {
            let v: Double = (num(other["kcal"]) ?? 0) * g / (pos(other["grams"]) ?? g)
            return abs(v - k) <= 8 || (min(v, k) > 0 && max(v, k) / min(v, k) <= 1.6)
        }
        if near(matched) { return (matched, "") }
        if near(first) { return (est, "\(name): the entry it matched\(entry) was another food. Checked online, the estimate stands.") }
        return (web, "\(name): neither the estimate nor the entry it matched\(entry) fitted what was found online, so those numbers are used.")
    }

    /// A check found by a name (a table, the database, one of their own foods) that put a part at over three times or
    /// under a third of the AI's calories for its weight, and by 15 kcal or more: far more likely another food than a
    /// better number (15 Dec: 10 g of rice vinegar, 2 kcal, took a rice cake's label, 40 kcal; a diet lemon drink took
    /// cola's, 8 to 184). Never for numbers they gave, a label they showed, or a product's own label; nor when the AI's
    /// numbers couldn't be true or were nothing, which say nothing about the food.
    static func tooFar(_ now: JSON, from first: JSON) -> Bool {
        guard on("tooFar"), !["ai", "them", "web"].contains(str(now["src"])), !["them", "label", "brand"].contains(str(now["numbers_from"])),
              believable(first), let g0 = pos(first["grams"]), let k0 = pos(first["kcal"]), let g1 = pos(now["grams"]) else { return false }
        let a: Double = k0 / g0, b: Double = (num(now["kcal"]) ?? 0) / g1
        guard abs(b - a) * g1 >= 15 else { return false }
        return b > a * 3 || b < a / 3
    }

    /// A part checked against the food tables on the phone, best first: a species or cut we've checked, their country's
    /// table, the US dish table, the other countries' tables, then the app's list. Nil when none fits, for the database.
    @MainActor static func tableMatch(_ x: JSON) -> JSON? {
        // AI numbers that can't be true (more protein, carbs and fat than the part weighs, 8 Dec: 5 g of oyster sauce at
        // 25 kcal and 6 g carbs, a share worked out wrong) say nothing about which food it is: the table's own stand
        let said = str(x["name"]), g = num(x["grams"]) ?? 0, ai = believable(x) ? num(x["kcal"]) ?? 0 : 0, cooked = cooking(x)
        // a species or cut we've checked: before any list or database, unless its numbers don't fit the kind of food
        // the part is (a cocoa-dusted tiramisu isn't cocoa powder). Its entries are raw, so never for a part tagged
        // cooked: raw numbers on a cooked weight are a quarter or more too low.
        if on("reference"), cooked != true, let e = FoodReference.match(said), sameCooking(said, e.name), !FoodReference.differentDish(said, e.name),
           !wrongFor(checked(x, kcal100: e.kcal, p100: e.p, c100: e.c, f100: e.f, source: "reference")) {
            return checked(x, kcal100: e.kcal, p100: e.p, c100: e.c, f100: e.f, source: "reference", match: e.name)
        }
        // the official numbers for their country (AFCD, CoFID or USDA SR Legacy) before the app's list or the US database,
        // the entry chosen by the part's tags too (bought, natural, skin on…); then a dish their country's table doesn't
        // have (biryani, pad thai, chocolate cheesecake) from the US dish table; then the other countries' (moussaka, rösti)
        for table in [FoodTable.current, .taiwan, .japan, .ingredients, .built, .dishes, .world] {
            if let f = table.best(said, tags: tags(x)), !FoodReference.fatClash(said, f.name, fat100: f.f),
               table.listed(said, as: f) || (sameFood(said, f.name) && sameCooking(said, f.name) && !FoodReference.differentDish(said, f.name)),
               plausible(f.kcal, aiKcal: ai, grams: g, name: said, cookedTag: cooked) {
                let y = checked(x, kcal100: f.kcal, p100: f.p, c100: f.c, f100: f.f, source: table.src, match: f.name)
                return rematched(y, from: f, table: table) ?? y
            }
        }
        if let row = FoodsDB.search(said, limit: 1).first, sameFood(said, str(row["name"])), sameCooking(said, str(row["name"])),
           !FoodReference.differentDish(said, str(row["name"])), plausible(num(row["kcalPer100"]), aiKcal: ai, grams: g, name: said, cookedTag: cooked) {
            return checked(x, kcal100: num(row["kcalPer100"]) ?? 0, p100: num(row["p100"]), c100: num(row["c100"]), f100: num(row["f100"]), source: "list", match: str(row["name"]))
        }
        return nil
    }

    /// Fried, battered or crumbed food isn't its lean, no-added-fat version: "Chicken wings, fried with batter" was
    /// counted as "Chicken, wing, lean flesh, baked, no added fat" (582 kcal for 300 g where the AI had 810; the gap was
    /// inside plausible's room), in a cheat day plan, 16 Nov. Such an entry is passed over, and the next table or the
    /// AI's own numbers stand.
    /// Battered or crumbed food is a coated entry, too: the wings went next to "Chicken wings, with skin, fried without
    /// fat (oven)" (678 kcal), fried in name only.
    /// An entry that's another food altogether isn't this one: the food it's named for (its name before the first comma,
    /// "Yogurt-cream sauce with herbs for salad") is in the part's name, or every food word of the part's own first
    /// part is in the entry ("Bacon, rashers" is "Pork, cured, bacon"). "Couscous salad with herbs" was counted as that
    /// yoghurt sauce (weighed plates, 17 Nov). How it's cooked or cut doesn't count either way.
    static func sameFood(_ said: String, _ entry: String) -> Bool {
        guard on("sameFood") else { return true }
        // asked for lean, an entry that isn't ("non-fat" Greek yoghurt took the ~10% fat one): see FoodReference.fatClash
        if FoodReference.fatClash(said, entry) { return false }
        if sugarClash(said, entry) { return false }
        if sweetClash(said, entry) { return false }
        if otherNoodle(said, entry) { return false }
        let ignore = describing.union(["raw", "cooked", "fried", "boiled", "baked", "grilled", "steamed", "roasted", "fresh", "with", "for", "and",
                                       "or", "in", "on", "the", "of", "style", "type", "mixed", "chunk", "cube", "strip", "rasher", "wedge", "flesh",
                                       // (7 Dec: "Milk, full cream" missed "Milk, cow, fluid, regular fat" for the cow; "Flaked
                                       // almonds" missed the almonds)
                                       "cow", "fluid", "flaked", "slivered", "halved", "halve"])
        // one spelling for the words the tables spell both ways ("Toast, white" is "Bread, from white flour, toasted": it went
        // to the US dish table's shrimp toast, 7 Dec)
        let spelling = ["toasted": "toast", "yogurt": "yoghurt", "chili": "chilli", "chile": "chilli", "doughnut": "donut", "ketchup": "sauce", "flavor": "flavour", "beverage": "milk"]   // "Almond milk" is the table's "Almond beverage" (6 Dec: it went to milk chocolate with almonds)
        func words(_ s: String) -> [String] { FoodTable.words(s).map { spelling[$0] ?? $0 } }
        // a family word on its own ("Sauce, barbecue", "Cheese, cheddar") isn't the food: the next part says which one.
        // "Sauce, tomato, reduced sugar ketchup" was counted as "Sauce, barbecue, commercial" (28 Nov)
        let family: Set<String> = ["sauce", "cheese", "oil", "bread", "milk", "juice", "drink", "soup", "spread", "dressing", "biscuit",
                                   "cake", "yoghurt", "cereal", "sausage", "jam", "cracker", "muffin", "pie", "paste", "seasoning", "syrup"]
        func lead(_ s: String) -> Set<String> {
            let parts = s.split(whereSeparator: { $0 == "," || $0 == "(" }).map(String.init)
            let first = Set(words(parts.first ?? s)).subtracting(ignore)
            guard !first.isEmpty, first.isSubset(of: family), parts.count > 1 else { return first }
            return first.union(Set(words(parts[1])).subtracting(ignore))
        }
        let saidAll = Set(words(said)), entryAll = Set(words(entry))
        let theirs = lead(entry), mine = lead(said)
        if theirs.isEmpty || mine.isEmpty { return true }
        return theirs.isSubset(of: saidAll) || mine.isSubset(of: entryAll)
    }

    /// Diet and sugared aren't the same food: "Soft drink, diet lemon" (their Sunkist No Sugar) was counted as "Soft
    /// drink, cola flavour", 184 kcal and 46 g carbs for a can that's near nothing (5 Dec). The tables say diet ("intense
    /// sweetened or diet", "no added sugars and with sweetener(s)"), so one side saying it and the other not is a clash.
    static func sugarClash(_ said: String, _ entry: String) -> Bool {
        func free(_ s: String) -> Bool {
            let t = s.lowercased()
            if t.range(of: #"\bwith sugars?\b|\bsugar added\b"#, options: .regularExpression) != nil { return false }
            return t.range(of: #"\b(diet|zero|no sugars?|no added sugars?|sugar[- ]?free|sugarless|intense(ly)? sweetened|artificial(ly)? sweeten(ed|er|ers)|with sweeteners?|sweeteners?\b|pepsi max|coke zero|low joule)"#,
                           options: .regularExpression) != nil
        }
        return free(said) != free(entry)
    }

    /// A part said to be sweetened isn't the plain ingredient: bingsu's "Soy milk, shaved frozen base" was counted as
    /// "Soy beverage, regular fat, unfortified", 207 kcal and 16 g of carbs for 350 g of sweet snow (13 Dec). An entry
    /// that says nothing of sugar and isn't a sweet food itself (custard, frozen yoghurt, a milkshake) is passed over, and
    /// the next table or the AI's own numbers stand.
    static func sweetClash(_ said: String, _ entry: String) -> Bool {
        let t = said.lowercased(), e = entry.lowercased()
        guard t.range(of: #"\bsweetened\b"#, options: .regularExpression) != nil,
              t.range(of: #"\bunsweetened\b|\b(intense(ly)?|artificial(ly)?) sweetened\b"#, options: .regularExpression) == nil else { return false }
        return e.range(of: #"sweet|sugar|condensed|flavou?r|syrup|honey|dessert|ice cream|gelato|sorbet|frozen|custard|pudding|milkshake|mousse|cake|tart|donut|doughnut|pastry|bun\b|jam\b|chocolate|biscuit|cookie|mochi|filling"#, options: .regularExpression) == nil
            || e.range(of: #"\bunsweetened\b|no added sugar"#, options: .regularExpression) != nil
    }

    /// Noodles are many foods: an entry naming its kind (soba, udon, rice, egg…) isn't noodles the part doesn't name as
    /// that kind. "Cold noodles, boiled" (naengmyeon, a denser buckwheat-and-starch noodle) was counted as boiled soba,
    /// 240 kcal for 220 g where the AI's 287 fit (26 Nov); with no matching kind the AI's own numbers stand.
    static func otherNoodle(_ said: String, _ entry: String) -> Bool {
        let s = said.lowercased(), e = entry.lowercased()
        guard e.range(of: #"\bnoodles?\b"#, options: .regularExpression) != nil, s.range(of: #"\bnoodles?\b"#, options: .regularExpression) != nil else { return false }
        let kinds = ["soba", "udon", "rice", "egg", "hokkien", "ramen", "vermicelli", "glass", "mung", "buckwheat", "wheat", "instant",
                     "shirataki", "naengmyeon", "konjac", "lo mein", "chow mein", "pad thai", "spinach", "sweet potato"]
        // what a dish's noodles are: pho and banh are rice noodles; naengmyeon buckwheat; yakisoba, chow and lo mein wheat
        var mine = s
        if s.range(of: #"\b(pho|banh|kway teow|kuay teow|ho fun)\b"#, options: .regularExpression) != nil { mine += " rice" }
        if s.contains("naengmyeon") { mine += " buckwheat" }
        if s.range(of: #"\b(yakisoba|chow mein|lo mein|ramen|hokkien)\b"#, options: .regularExpression) != nil { mine += " wheat egg" }
        // instant noodles are fried before they're dried (15 g fat in 250 g boiled): only when they said instant. "Thin
        // wheat noodles, boiled" was counted as "Noodle, wheat, instant", 360 kcal where the AI's 305 fit (26 Nov)
        if ["instant", "shirataki", "konjac"].contains(where: { e.contains($0) && !mine.contains($0) }) { return true }
        let theirs = kinds.filter { e.contains($0) }
        // the entry names no kind ("Noodles, boiled"), or one of its kinds is theirs ("Egg noodles" is "Noodle, wheat with egg")
        return !theirs.isEmpty && !theirs.contains { mine.contains($0) }
    }

    static func sameCooking(_ said: String, _ entry: String) -> Bool {
        guard on("sameCooking") else { return true }
        let s = said.lowercased(), e = entry.lowercased()
        func has(_ t: String, _ p: String) -> Bool { t.range(of: p, options: .regularExpression) != nil }
        guard has(s, #"\b(fried|fry|deep|batter|battered|crumbed|breaded|coated|tempura|karaage|schnitzel)\b"#) else { return true }
        let coatSaid = has(s, #"\b(batter|battered|crumbed|breaded|coated|tempura|karaage|schnitzel)\b"#)
        let coatEntry = has(e, #"\b(batter|battered|crumbed|breaded|coated|tempura|schnitzel|fast food|takeaway)\b"#)
        if coatSaid && !coatEntry { return false }
        let oven = has(e, #"without fat|\(oven\)|\boven\b"#)
        if has(e, #"\b(fried|fry)\b"#) && !oven { return true }   // bacon "fried … no added fat" is fried bacon
        let noFatSaid = has(s, #"\b(no|without)\s+(added\s+)?(oil|fat)\b|air[ -]?fr|\boven\b"#)
        // nor toasted, grilled or roasted: "Youtiao, deep fried" was counted as "Bread, white, commercially prepared, toasted"
        // (218 kcal and 3 g fat for 75 g, where the AI's 290 and 13 g fit), 28 Nov
        let lean = oven || has(e, #"no added fat|lean flesh|\b(baked|boiled|steamed|poached|raw|toasted|grilled|roasted)\b"#)
        return !lean || noFatSaid
    }

    /// One of their own foods is found by the words in its name, so it must also be about as dense as the part: within
    /// 0.4 to 2.5 times the AI's kcal per 100 g. 10 g of rice vinegar (2 kcal) took their "Sea Salt & Balsamic Vinegar
    /// Flavoured Rice Cakes" label, 40 kcal (15 Dec); their light mayo (29 for 47) and Kenny's ice cream (106 for 195) still fit.
    static func nearOwn(_ kcal100: Double, _ part: JSON) -> Bool {
        guard believable(part), let g = pos(part["grams"]), let k = pos(part["kcal"]) else { return true }
        let ai: Double = k / g * 100
        return kcal100 >= ai * 0.4 && kcal100 <= ai * 2.5
    }

    /// A food they've logged from its label or barcode, or scanned in, that this part is: every long word of the part's
    /// name in its name ("Kenny's ice cream" is their "Kenny's salted caramel ice cream", "Chicken burger" isn't their
    /// chicken breast), with its numbers per 100 g.
    @MainActor static func yours(_ name: String) -> (food: String, kcal100: Double, p100: Double?, c100: Double?, f100: Double?)? {
        let w = Set(FoodTable.words(name).filter { $0.count >= 4 })
        guard w.count >= 2 else { return nil }
        // and the same kind of food: "Chocolate, milk" (a bakery cookie's chunks) took their Milk Chocolate Protein
        // Powder's numbers, 13.8 g protein in 20 g of chocolate (6 Dec)
        let kind: Takeaway.Home.Kind? = Takeaway.kind(name)
        func fits(_ n: String) -> Bool { w.isSubset(of: Set(FoodTable.words(n))) && Takeaway.kind(n) == kind }
        for s in PantryItem.Saved.load(UserDefaults.standard.string(forKey: "pantry.scans") ?? "[]") where s.kcal100 > 0 && fits(s.name) {
            return (s.name, s.kcal100, s.p100, s.c100, s.f100)
        }
        let store = Store.shared
        let days = [store.todayItems] + CheatDays.list(store.doc["history"]).sorted { str($0["date"]) > str($1["date"]) }.prefix(180).map { CheatDays.list($0["items"]) }
        for items in days {
            for it in items where ["barcode", "label"].contains(str(it["source"])) && fits(str(it["name"])) {
                if let k = FoodMath.kcalPer100(it) { return (str(it["name"]), k, num(it["p100"]), num(it["c100"]), num(it["f100"])) }
            }
        }
        return nil
    }

    /// The words for a part where they said it's the one they always have ("15g of that mayo I use every lunch", for
    /// the part "Mayonnaise, traditional": mayo); none when they didn't say so of this part.
    static func habit(_ said: String, part: String) -> [String] {
        let names = FoodTable.words(part)
        for clause in said.lowercased().components(separatedBy: CharacterSet(charactersIn: "\n.;!?")) {
            guard clause.range(of: #"\b(every|usual|usually|always|normally|regular|each)\b"#, options: .regularExpression) != nil else { continue }
            let keys = clause.split { !$0.isLetter }.map(String.init).filter { w in
                w.count >= 4 && !everyday.contains(w) && names.contains { $0.hasPrefix(w) || ($0.count >= 4 && w.hasPrefix($0)) }
            }
            if !keys.isEmpty { return keys }
        }
        return []
    }

    private static func named(_ name: String, by keys: [String]) -> Bool {
        let w = name.lowercased().split { !$0.isLetter }.map(String.init)
        return keys.allSatisfy { k in w.contains { $0.hasPrefix(k) || ($0.count >= 4 && k.hasPrefix($0)) } }
    }

    /// Of the foods logged on these days, the one by those words logged on the most days (two at least).
    static func usualPick(_ keys: [String], days: [[JSON]]) -> JSON? {
        var seen: [String: (n: Int, it: JSON)] = [:]
        for items in days {
            var today = Set<String>()
            for it in items {
                let key = str(it["name"]).lowercased()
                guard named(key, by: keys), FoodMath.kcalPer100(it) != nil, today.insert(key).inserted else { continue }
                seen[key] = ((seen[key]?.n ?? 0) + 1, seen[key]?.it ?? it)
            }
        }
        return seen.values.filter { $0.n >= 2 }.max { $0.n < $1.n }?.it
    }

    /// Their usual food by those words: the one they log most, or failing that the only one like it they've scanned.
    @MainActor static func usual(_ keys: [String]) -> (food: String, kcal100: Double, p100: Double?, c100: Double?, f100: Double?)? {
        guard !keys.isEmpty else { return nil }
        let store = Store.shared
        let days = [store.todayItems] + CheatDays.list(store.doc["history"]).sorted { str($0["date"]) > str($1["date"]) }.prefix(180).map { CheatDays.list($0["items"]) }
        if let it = usualPick(keys, days: days), let k = FoodMath.kcalPer100(it) { return (str(it["name"]), k, num(it["p100"]), num(it["c100"]), num(it["f100"])) }
        let scans = PantryItem.Saved.load(UserDefaults.standard.string(forKey: "pantry.scans") ?? "[]").filter { $0.kcal100 > 0 && named($0.name, by: keys) }
        if scans.count == 1, let s = scans.first { return (s.name, s.kcal100, s.p100, s.c100, s.f100) }
        return nil
    }

    /// A plate asked about again that came back as one lump gets its parts back. "Recheck macros" on a chicken salad
    /// of eight parts returned the whole plate as a single part, 583 g: nothing in it could be checked, the old wrong
    /// total stood, and it was warned about as a leafy veg with too much protein. It's the same plate when its name
    /// sounds like an earlier card's of two parts or more and it weighs the same (within 2%): the latest such card's
    /// parts are put back, to be checked as usual.
    static func unfolded(_ e: JSON, earlier: [JSON]) -> JSON {
        let parts = CheatDays.list(e["parts"])
        guard parts.count <= 1, let g = pos(e["portion_g"]) ?? pos(parts.first?["grams"]) else { return e }
        let words = Set(FoodTable.words(str(e["name"])))
        guard let was = earlier.last(where: { c in
            guard CheatDays.list(c["parts"]).count >= 2, let cg = pos(c["portion_g"]) else { return false }
            return abs(cg - g) <= 0.02 * g && soundsLike(str(c["name"]), words)
        }) else { return e }
        var out = e
        out["parts"] = CheatDays.list(was["parts"]).map { p -> JSON in var x = p; x["flagged"] = nil; return x }
        return out
    }

    /// A follow-up's parts that it left as they were (same name, same grams) keep the earlier card's checked numbers:
    /// "Ice cream Kenny's" turned the same 220 g burger from 579 kcal into 376 when it was checked again.
    static func keepingEarlier(_ e: JSON, _ before: JSON?) -> JSON {
        guard let before else { return e }
        let old = CheatDays.list(before["parts"]).filter { !stale($0) }
        var kept = false
        let parts = CheatDays.list(e["parts"]).map { p -> JSON in
            guard let o = old.first(where: { str($0["name"]).lowercased() == str(p["name"]).lowercased() && abs((num($0["grams"]) ?? 0) - (num(p["grams"]) ?? 0)) < 1 }) else { return p }
            // Their own numbers, new in this message, win over the last card's: a photo of the gochujang's label was read
            // (46 kcal), then put back to the guess it replaced (40) because the name and grams hadn't changed (24 Nov).
            func own(_ q: JSON) -> Bool { ["label", "them", "brand"].contains(str(q["numbers_from"])) || ["label", "them", "web"].contains(str(q["src"])) }
            if own(p) && !own(o) { return p }
            // (31 Dec) worked again from their own numbers and far from the last card's: a correction, not a drift. The
            // batch share put right (158 kcal) went back to the wrong card's 100 four times running
            if own(p), let pk = num(p["kcal"]), let ok = pos(o["kcal"]), abs(pk - ok) > 0.2 * ok { return p }
            var x = p
            for k in ["kcal", "protein_g", "carbs_g", "fat_g", "src", "match"] { x[k] = o[k] }
            // at this part's grams, not the last card's: 2.5 g of sesame oil's 22 kcal stayed on as 2 g's
            if let g = pos(p["grams"]), let og = pos(o["grams"]), abs(g - og) >= 0.05 {
                let f: Double = g / og
                x["kcal"] = ((num(o["kcal"]) ?? 0) * f).rounded()
                for k in ["protein_g", "carbs_g", "fat_g"] { if let v = num(o[k]) { x[k] = v * f } }
            }
            kept = true
            return x
        }
        guard kept else { return e }
        var out = totals(e, parts: parts)
        out["aiKcal"] = e["aiKcal"] ?? e["kcal_total"]   // still what the AI first said, for the card's note
        return out
    }

    /// The same food worked out again later in a chat (another name for it, another amount) keeps the numbers it had:
    /// 244 g of their boiled chicken was 410 kcal on one card and 401 on the next, counted two ways. A part is the
    /// same food when its name shares words with an earlier part's and its protein per gram is within 3% of it (a new
    /// batch that cooked down differently isn't); its calories, carbs, fat and name then come from the earlier part,
    /// scaled to its grams. Earlier is this chat's cards, oldest first: the latest one that fits is used.
    static func steady(_ e: JSON, earlier: [JSON]) -> JSON {
        let old = earlier.reversed().flatMap { CheatDays.list($0["parts"]) }.filter { pos($0["grams"]) != nil && pos($0["kcal"]) != nil && pos($0["protein_g"]) != nil && !stale($0) }
        // sauces, oils, sugar and drinks have no protein to be told by: only their own numbers (a label, what they said)
        // for the same-named thing carry over ("my dressing is 310 kcal per 100 g", then 15 g of it at the table's 450)
        let ownLean = earlier.reversed().flatMap { CheatDays.list($0["parts"]) }.filter { o in
            guard let og = pos(o["grams"]), pos(o["kcal"]) != nil, !stale(o) else { return false }
            return (num(o["protein_g"]) ?? 0) / og <= 0.02 && (["them", "label"].contains(str(o["numbers_from"])) || ["them", "label"].contains(str(o["src"])))
        }
        guard !old.isEmpty || !ownLean.isEmpty else { return e }
        var changed = false
        let parts = CheatDays.list(e["parts"]).map { p -> JSON in
            guard let g = pos(p["grams"]) else { return p }
            guard let pr = pos(p["protein_g"]), pr / g > 0.02 else {
                guard let o = ownLean.first(where: { sameNamed(str($0["name"]), str(p["name"])) }), let og = pos(o["grams"]) else { return p }
                let f = g / og, kcal = ((num(o["kcal"]) ?? 0) * f).rounded()
                if kcal == num(p["kcal"]) { return p }
                var x = p
                x["kcal"] = kcal; x["flagged"] = nil
                for k in ["protein_g", "carbs_g", "fat_g"] { x[k] = (num(o[k]) ?? 0) * f }
                for k in ["src", "match", "numbers_from"] { if let v = o[k] { x[k] = v } }
                changed = true
                return x
            }
            let words = Set(FoodTable.words(str(p["name"])))
            // "591 g batch" isn't the "557 g batch", however alike they cooked down: yesterday's leftover was renamed
            // as today's and given its calories
            let mine = figures(str(p["name"]))
            // The very thing from an earlier card (sounds like it, the same grams) whose numbers were their own: those
            // numbers, whatever it's been checked against since. Their 142 g of boiled thigh (229 kcal, all of 220 g
            // raw) was looked up again as raw thigh, matched the 220 g raw card by its protein per gram, and came out
            // as 142 g of raw thigh: 148 kcal.
            // (31 Dec) of the same meat: 100 g of "Nando's marinated chicken breast, batch share" (159 kcal) was taken for
            // the 100 g of Nando's marinade scanned earlier in the chat, and became the marinade: 100 kcal, 1.7 g protein
            let meats = proteins(str(p["name"]))
            let exact = old.first { o in
                let own = ["them", "label"].contains(str(o["numbers_from"])) || ["them", "label"].contains(str(o["src"]))
                return own && abs((num(o["grams"]) ?? 0) - g) < 1 && proteins(str(o["name"])) == meats && soundsLike(str(o["name"]), words)
            }
            func alike(_ o: JSON) -> Bool {
                // not another mix of meats ("beef rolls" after "beef and lamb rolls")
                if proteins(str(o["name"])) != meats { return false }
                let og = num(o["grams"]) ?? 1, per = (num(o["protein_g"]) ?? 0) / og
                let theirs = figures(str(o["name"]))
                if !mine.isEmpty, !theirs.isEmpty, mine.isDisjoint(with: theirs) { return false }
                // Named as that very batch of theirs ("…, 557 g batch"): theirs whatever its protein now says.
                // "Need the chicken in this too" had the food table's plain chicken put in its place (241 kcal
                // for 246 g, where their batch makes it 399), and at 21 g protein per 100 g it no longer looked alike.
                let own = ["them", "label"].contains(str(o["numbers_from"])) || ["them", "label"].contains(str(o["src"]))
                if own, !mine.isEmpty, mine == theirs, soundsLike(str(o["name"]), words) { return true }
                return abs(pr / g - per) <= 0.03 * per && soundsLike(str(o["name"]), words)
            }
            // (2 Jan) the one of the same name first, and never the name of another part on this card: with cubed and sliced beef
            // braised both there, taking an egg off turned the sliced beef into a second "Beef, braised, cubed"
            let called: String = str(p["name"]).lowercased()
            let others: Set<String> = Set(CheatDays.list(e["parts"]).map { (q: JSON) -> String in str(q["name"]).lowercased() }.filter { $0 != called })
            let found: JSON? = exact ?? old.first { (o: JSON) -> Bool in str(o["name"]).lowercased() == called && alike(o) }
                ?? old.first { (o: JSON) -> Bool in !others.contains(str(o["name"]).lowercased()) && alike(o) }
            guard let o = found, let og = pos(o["grams"]) else { return p }
            let f = g / og, kcal = ((num(o["kcal"]) ?? 0) * f).rounded()
            let renamed = says(words, more: str(o["name"]))
            if kcal == num(p["kcal"]) && (str(o["name"]) == str(p["name"]) || renamed) { return p }
            var x = p
            // the earlier name, unless this one says more ("Ice cream, Kenny's" after "Ice cream" was renamed back)
            if !renamed { x["name"] = o["name"] }
            x["kcal"] = kcal
            let per = (num(o["protein_g"]) ?? 0) / og
            if abs(pr / g - per) > 0.03 * per { x["protein_g"] = per * g }
            x["flagged"] = nil   // what was flagged was the table's number, now gone
            x["carbs_g"] = (num(o["carbs_g"]) ?? 0) * f; x["fat_g"] = (num(o["fat_g"]) ?? 0) * f
            for k in ["src", "match", "numbers_from"] { if let v = o[k] { x[k] = v } }
            changed = true
            return x
        }
        guard changed else { return e }
        func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
        var out = e
        out["parts"] = parts
        out["kcal_total"] = sum("kcal").rounded(); out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g")
        return guarded(sane(out))   // the warnings worked out again: one about a number that's been put right mustn't stay
    }

    /// Words that only describe a food (how it's cooked or cut, a batch, a size), not which one it is.
    static let describing: Set<String> = ["skinless", "skin", "boneless", "bone", "batch", "cooked", "boiled", "grilled", "roasted", "roast",
        "baked", "fried", "steamed", "poached", "simmered", "braised", "stewed", "sliced", "diced", "shredded", "chopped", "pulled", "minced",
        "plain", "homemade", "fresh", "frozen", "lean", "trimmed", "portion", "serve", "serving", "piece", "pieces", "small", "medium", "large",
        "whole", "half", "meat", "only", "cold", "warm", "leftover", "leftovers", "protein", "breast", "fillet", "fillets"]

    /// A part's name says more than an earlier part's: a word that's which food it is, not how it's cooked or cut
    /// ("Ice cream, Kenny's" after "Ice cream" does; "Chicken breast, boiled, skinless (591 g batch)" after "Boiled
    /// chicken breast" doesn't).
    static func says(_ words: Set<String>, more than: String) -> Bool {
        !words.subtracting(FoodTable.words(than)).filter { $0.count >= 4 && !everyday.contains($0) && !describing.contains($0) && $0.rangeOfCharacter(from: .decimalDigits) == nil }.isEmpty
    }

    /// The numbers in a food's name ("Boiled chicken breast, 557 g batch": 557), two figures or more.
    static func figures(_ name: String) -> Set<String> {
        Set(name.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { $0.count >= 2 })
    }

    /// A recipe's ingredients that were already worked out in this chat keep those numbers. The recipe check put
    /// their boiled chicken (37.4 g protein per 100 g, from their own batch) back to the table's plain chicken at 23 g,
    /// so a salad with 80 g of protein showed 52. An ingredient is one of the chat's foods when its name shares words
    /// with an earlier part's and either its grams are the same, or its protein per gram as the AI gave it (asked, in
    /// the same order as checked) is within 3% of that part's. Earlier is the chat's parts and ingredients, latest first.
    static func steadyRecipe(_ checked: [JSON], asked: [JSON], earlier: [JSON]) -> [JSON] {
        // never one a card flagged, or whose protein, carbs and fat don't add up to its calories (4 Dec: the chicken with
        // 53 g carbs, "fixed" as a thigh, kept every wrong number because the grams matched). Their boiled-down chicken,
        // more protein a gram than raw, is still theirs and still copied.
        let old = earlier.filter { pos($0["grams"]) != nil && pos($0["kcal"]) != nil && $0["flagged"] as? Bool != true && FoodReference.adds(up: $0) }
        guard !old.isEmpty else { return checked }
        return checked.enumerated().map { i, x -> JSON in
            guard let g = pos(x["grams"]) else { return x }
            let like = old.filter { soundsLike(str($0["name"]), Set(FoodTable.words(str(x["name"])))) }
            let said = asked.indices.contains(i) ? (num(asked[i]["protein_g"]) ?? 0) / g : 0
            // the same grams alone isn't the same food: 15 g of soy sauce gave its numbers to 15 g of oyster sauce
            let found = like.first { abs((num($0["grams"]) ?? 0) - g) < 1 && sameNamed(str($0["name"]), str(x["name"])) }
                ?? like.first { o in
                    let per = (num(o["protein_g"]) ?? 0) / (num(o["grams"]) ?? 1)
                    return said > 0.02 && per > 0 && abs(said - per) <= 0.03 * per
                }
            // (27 Dec) the same food again at another weight keeps its calories a gram: leftover turkey was 405 kcal for
            // 300 g in one recipe and 115 kcal for 250 g in the next
            let same: JSON? = found != nil ? nil : like.first { o in
                guard sameNamed(str(o["name"]), str(x["name"])), sameCooking(str(x["name"]), str(o["name"])), sameCooking(str(o["name"]), str(x["name"])), let og = pos(o["grams"]), let ok = pos(o["kcal"]) else { return false }
                let per = ok / og, now = (num(x["kcal"]) ?? 0) / g
                return abs(now - per) > 0.35 * per   // far apart: a slip, not another cut or brand
            }
            guard let o = found ?? same, let og = pos(o["grams"]) else { return x }
            let f = g / og
            var out = x
            out["kcal"] = ((num(o["kcal"]) ?? 0) * f).rounded()
            for k in ["protein_g", "carbs_g", "fat_g"] { out[k] = (num(o[k]) ?? 0) * f }
            return out
        }
    }

    /// A part's protein, carbs and fat from the food table for its weight, when the table's calories for that weight are
    /// within 15% of the part's (the calories were right, so it's the same food). Nil when no plain table food fits.
    static func tableMacros(_ x: JSON) -> JSON? {
        guard let g = pos(x["grams"]), let k = num(x["kcal"]), k > 0 else { return nil }
        let name: String = str(x["name"])
        var per: (kcal: Double, p: Double, c: Double, f: Double)? = nil
        if cooking(x) != true, let e = FoodReference.match(name), sameCooking(name, e.name), !FoodReference.differentDish(name, e.name) {
            per = (e.kcal, e.p, e.c, e.f)
        } else if let t = FoodTable.current.find(name), t.kcal > 0, FoodReference.sameFood(asked: name, got: t.name), !FoodReference.differentDish(name, t.name) {
            per = (t.kcal, t.p, t.c, t.f)
        }
        guard let per, abs(per.kcal * g / 100 - k) <= 0.15 * k else { return nil }
        var y: JSON = x
        y["protein_g"] = per.p * g / 100; y["carbs_g"] = per.c * g / 100; y["fat_g"] = per.f * g / 100
        return y
    }

    /// Every part through Sanity: calories that don't fit the macros are fixed from them, odd values are flagged on
    /// the card (and the totals added up again).
    static func sane(_ e: JSON) -> JSON {
        guard on("sane") else { return e }
        var parts = CheatDays.list(e["parts"]), flags: [String] = [], fixed = false, macros = false
        for i in parts.indices {
            var x = parts[i]
            let k = num(x["kcal"]) ?? 0
            var r = Sanity.check(name: str(x["name"]), grams: num(x["grams"]), kcal: k, p: num(x["protein_g"]), c: num(x["carbs_g"]), f: num(x["fat_g"]), cookedTag: cooking(x))
            // the calories right for the food but the protein, carbs and fat not adding up to them: the macros are what's
            // wrong, so they come from the food table, rather than the calories being put up to fit them (4 Dec: raw chicken
            // breast, 229 kcal and 53 g protein, both right, with 53 g carbs; it was "fixed" to 440 kcal)
            if r.kcal != k, let y = tableMacros(x) {
                x = y; parts[i] = y; macros = true
                r = Sanity.check(name: str(x["name"]), grams: num(x["grams"]), kcal: k, p: num(x["protein_g"]), c: num(x["carbs_g"]), f: num(x["fat_g"]), cookedTag: cooking(x))
                flags.append("\(str(x["name"])): its protein, carbs and fat didn't add up to its calories, so they're from the food table.")
            }
            // chicken boiled down to 60% of its weight really has 37 g protein per 100 g: theirs, so not "more than chicken has"
            let own = ["them", "label"].contains(str(x["numbers_from"])) || ["them", "label"].contains(str(x["src"]))
            // and a label's calories stand: a protein bar at 190 kcal with 21 P, 22 C (much of it fibre) and 8 F was
            // put up to 244 from its macros
            let label = own || str(x["src"]) == "web"
            if r.kcal != k, !label { parts[i]["kcal"] = r.kcal; fixed = true }
            let fl = own ? r.flags.filter { !$0.contains("per 100 g") } : r.flags
            if !fl.isEmpty { parts[i]["flagged"] = true }   // shown amber, and not counted as checked
            flags += fl
        }
        var out = e
        if !parts.isEmpty { out["parts"] = parts }
        if fixed || macros {
            func sum(_ k: String) -> Double { parts.reduce(0) { $0 + (num($1[k]) ?? 0) } }
            out["kcal_total"] = sum("kcal").rounded()
            if macros { out["protein_g"] = sum("protein_g"); out["carbs_g"] = sum("carbs_g"); out["fat_g"] = sum("fat_g") }
        }
        if parts.isEmpty {   // a plate with no parts: the plate itself
            let r = Sanity.check(name: str(e["name"]), grams: num(e["portion_g"]), kcal: num(e["kcal_total"]) ?? 0,
                                 p: num(e["protein_g"]), c: num(e["carbs_g"]), f: num(e["fat_g"]))
            out["kcal_total"] = r.kcal; flags += r.flags
        }
        out["flags"] = flags
        return out
    }

    /// Changes to today's list checked the same way, and the reply never says they're done before they are.
    static func saneEdit(_ answer: JSON) -> JSON {
        // "Logging it now": an estimate isn't on the list until Add is tapped either
        // (2 Jan) "Updated to one egg" is true of the card, and was dropped with the false ones, leaving only "Check it below"
        if str(answer["kind"]) == "estimate", sentences(str(answer["reply"])).contains(where: claimsListed) {
            // Only the sentence that claims it goes, not the whole answer: "use all 159 g of the leftover and 87 g
            // of the new batch. I've logged it" lost its answer too, and all that showed was "Here's my estimate".
            var out = answer
            let kept = sentences(str(answer["reply"])).filter { !claimsListed($0) }.joined(separator: " ")
            out["reply"] = kept.isEmpty ? "Here's my estimate: check it below and tap Add to put it on today's list."
                : kept + (kept.lowercased().contains("tap") ? "" : " Check it below and tap Add to put it on today's list.")
            return out
        }
        guard str(answer["kind"]) == "edit", var edit = answer["edit"] as? JSON else { return answer }
        var acts = CheatDays.list(edit["actions"]), flags: [String] = []
        for i in acts.indices where ["add", "update"].contains(str(acts[i]["action"])) {
            let a = acts[i]
            guard let k = num(a["kcal"]) else { continue }
            let r = Sanity.check(name: str(a["name"]).isEmpty ? str(a["target"]) : str(a["name"]), grams: nil, kcal: k,
                                 p: num(a["protein_g"]), c: num(a["carbs_g"]), f: num(a["fat_g"]))
            acts[i]["kcal"] = r.kcal; flags += r.flags
        }
        edit["actions"] = acts; edit["flags"] = flags
        var out = answer
        out["edit"] = edit
        if saysDone(str(answer["reply"])) { out["reply"] = "Ready to change: check it below and tap Make these changes to confirm." }
        return out
    }

    private static func saysDone(_ reply: String) -> Bool { sentences(reply).contains(where: claimsDone) }

    /// With an estimate: says it's on their list already. A change to the card itself ("updated to one egg") is no such claim.
    static func claimsListed(_ sentence: String) -> Bool {
        guard claimsDone(sentence) else { return false }
        return sentence.range(of: #"\b(added|adding|logged|logging|list|diary|log|today)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
            || sentence.range(of: #"^\W*(all )?done\W*$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A sentence saying it's been done. "I haven't logged anything yet", "once it's added" and "tap to add" say
    /// the opposite, and used to count: any answer with one of those lost everything else it said.
    static func claimsDone(_ sentence: String) -> Bool {
        let o: String.CompareOptions = [.regularExpression, .caseInsensitive]
        guard sentence.range(of: #"\b(added|adding|logged|logging|removed|updated|changed|done)\b"#, options: o) != nil else { return false }
        return sentence.range(of: #"n['’]t\b|\b(not|nothing|never|until|once|when|if|before|after|to be|will be|can be)\b"#, options: o) == nil
    }

    static func sentences(_ text: String) -> [String] {
        var out: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { part, _, _, _ in
            if let t = part?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { out.append(t) }
        }
        return out
    }

    /// What an estimate, a suggestion or a lighter serving adds to the day as.
    static func basis(name: String, kcal: Double, grams: Double?, unit: String = "g", p: Double, c: Double, f: Double) -> JSON {
        var b: JSON = ["name": name, "source": "claude", "unit": unit, "unitLabel": "portion", "kcalPerServing": kcal.rounded(), "pServ": p, "cServ": c, "fServ": f]
        if let g = grams, g > 0 { b["servingSize"] = g; b["kcalPer100"] = (kcal / g * 1000).rounded() / 10; b["p100"] = p / g * 100; b["c100"] = c / g * 100; b["f100"] = f / g * 100 }
        return b
    }

    /// The meal an add says it goes in (its target, for an add), when it's one of the day's meals.
    static func addMeal(_ a: JSON) -> String? {
        guard str(a["action"]) == "add" else { return nil }
        let t: String = str(a["target"]).trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return nil }
        return Meals.all.first { m in let l = m.lowercased(); return l == t || l.hasPrefix(t) || t.hasPrefix(l) }
    }

    /// Carry out an edit: returns what was done, in words.
    @MainActor
    static func apply(_ edit: JSON, meal: String, store: Store) -> [String] {
        var done: [String] = []
        for a in CheatDays.list(edit["actions"]) {
            let target = str(a["target"]).lowercased(), name = str(a["name"])
            let match = store.todayItems.last { !target.isEmpty && str($0["name"]).lowercased().contains(target) }
                ?? store.todayItems.last { !target.isEmpty && target.contains(str($0["name"]).lowercased()) }
            switch str(a["action"]) {
            case "add":
                guard let k = num(a["kcal"]), !name.isEmpty else { continue }
                // its own meal when the answer gave one ("croissant in breakfast, the rest as a snack", 6 Dec)
                let own: String = addMeal(a) ?? meal
                store.add(basis(name: name, kcal: k, grams: nil, p: num(a["protein_g"]) ?? 0, c: num(a["carbs_g"]) ?? 0, f: num(a["fat_g"]) ?? 0), kcal: k, meal: own)
                done.append("Added \(name)\(own == meal ? "" : " to \(own)")")
            case "remove":
                guard let it = match else { done.append("Couldn't find \(target) to remove"); continue }
                store.delete(str(it["id"])); done.append("Removed \(str(it["name"]))")
            case "update":
                guard let it = match, let k = num(a["kcal"]) else { done.append("Couldn't find \(target) to change"); continue }
                store.edit(str(it["id"]), kcal: k, meal: Meals.of(it)); done.append("\(str(it["name"])) is now \(Int(k)) kcal")
            case "workout":
                let type = str(a["activity"]).isEmpty ? "Walk" : str(a["activity"]), mins = pos(a["minutes"]) ?? 30
                store.logActivity(type: type, name: type, minutes: mins, effort: str(a["effort"]).isEmpty ? "moderate" : str(a["effort"]))
                done.append("Logged \(type), \(Int(mins)) min")
            default: break
            }
        }
        return done
    }

    /// A chat as kept in the record (text and results, never photos), like the website's saveChat.
    static func record(id: String, turns: [Turn], done: [UUID: String] = [:], added: [String: Set<Int>] = [:], names: [String: String] = [:]) -> JSON {
        let first = turns.first { $0.me }?.text ?? "Chat"
        return ["id": id, "title": String(first.prefix(60)), "when": ISO.now(),
                "turns": turns.suffix(40).map { t -> JSON in
                    var j: JSON = ["role": t.me ? "me" : "bot", "text": t.text + (t.images.isEmpty ? "" : " (\(t.images.count) photo\(t.images.count == 1 ? "" : "s"))")]
                    if !t.scans.isEmpty { j["scans"] = t.scans }
                    if let r = t.result { j["result"] = r; j["kind"] = r["kind"] ?? "answer" }
                    // the cards' ticks name the turn, which gets a new id when the chat's opened again
                    if let d = done[t.id], !d.isEmpty { j["done"] = d.replacingOccurrences(of: t.id.uuidString, with: "{turn}") }
                    if let a = added[t.id.uuidString], !a.isEmpty { j["added"] = a.sorted() }
                    if let n = names[t.id.uuidString], !n.isEmpty { j["mealName"] = n }
                    return j
                }]
    }

    static func turns(from chat: JSON) -> [Turn] {
        CheatDays.list(chat["turns"]).map { Turn(me: str($0["role"]) == "me", text: str($0["text"]), result: $0["result"] as? JSON, scans: CheatDays.list($0["scans"])) }
    }

    static func applyChatOp(_ op: JSON, to d: inout JSON) {
        switch str(op["type"]) {
        case "chat":
            let c = dict(op["chat"]), id = str(c["id"])
            guard !id.isEmpty, dict(d["tombs"])["chat:\(id)"] == nil else { return }
            var chats = CheatDays.list(d["chats"]).filter { str($0["id"]) != id }
            chats.insert(c, at: 0)
            d["chats"] = Swift.Array(chats.prefix(30))
        case "deleteChat":
            let id = str(op["id"])
            d["chats"] = CheatDays.list(d["chats"]).filter { str($0["id"]) != id }
            var tombs = dict(d["tombs"]); tombs["chat:\(id)"] = op["at"] ?? nowMs(); d["tombs"] = tombs
        default: break
        }
    }
}
