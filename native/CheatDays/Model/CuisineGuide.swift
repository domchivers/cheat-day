import Foundation

/// What to order at a kind of place (2 Jan): the dishes worth having, a usual serve of each and its numbers, worked out
/// from the app's own food tables by tools/food-data/build-cuisine-guide.js. Handed to the assistant only when they're
/// asking about that cuisine, so it picks from real dishes instead of remembering a few everyone knows.
enum CuisineGuide {
    private static let guides: [String: String] = {
        guard let url = Bundle.main.url(forResource: "cuisine-guide", withExtension: "json"), let d = try? Data(contentsOf: url),
              let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: String] else { return [:] }
        return j
    }()

    static let schema: JSON = ["type": "object", "required": ["cuisine"], "properties": [
        "cuisine": ["type": "string", "enum": ["chinese", "korean", "japanese", "indian", "thai", "vietnamese", "malaysian", "other", "none"]] as JSON] as JSON]

    /// Tested word for word in tools/ai-test/eat-out-route-check.js.
    static func ask(_ message: String, earlier: String) -> String {
        """
        A message to the assistant in a food diary app. Are they asking what to order, or how to go about it, at a KIND of place to eat?
        Yes only when all of this is so: they are going out or ordering in; they name or mean a kind of food or place, not one particular restaurant; they want to know what to have there; and nothing is ordered or eaten yet ("Korean BBQ tonight, what should I get?", "what's good at a Sichuan place?", "dosa place for lunch, ideas?", "off to a noodle shop", "sushi tonight, 800 kcal to spend", "what's worth getting at a Thai place?", "hotpot tonight, how do I do it on 900 kcal?"). Hotpot, Korean barbecue, yum cha and the like are places to eat unless they say they're doing it at home. Carrying on that same talk is yes too ("something spicier?", "what about the noodles?"), until they've ordered or eaten.
        Then cuisine is chinese (also dim sum, hotpot, Cantonese, Sichuan, Lanzhou, Taiwanese), korean, japanese (also ramen, sushi, izakaya, udon), indian (also South Indian, Pakistani), thai, vietnamese, malaysian (also Indonesian, Singaporean), or other for any other kind.
        Otherwise cuisine is none, whatever food it is about: a particular restaurant or chain by its name or nickname ("Gami tonight?", "White Tomato, what should I order?", "heading to Maccas, what should I get"); wanting to know WHERE to go, whatever dish or kind they name ("good Korean places near me?", "any nice Thai spots in Richmond?", "where's good for dumplings in town?"); anything cooked at home, or a recipe ("how do I cook bulgogi at home", "something Korean to make for dinner"); what a food has in it ("how many calories in a masala dosa"); food they ate or are eating ("had Korean BBQ last night", "shared a hotpot with Sam"); dishes already ordered or a menu in front of them; what to eat with no kind of place in it ("what should I have for dinner?"); and anything else.
        \(earlier.isEmpty ? "" : "The conversation so far:\n\(earlier)\n")Their message: "\(message)"
        """
    }

    /// Asked of the quick model beside the router, for every typed message (about a fiftieth of a cent).
    @MainActor static func read(_ turns: [Assistant.Turn]) async -> JSON? {
        guard let last = turns.last, last.me else { return nil }
        let earlier: String = turns.dropLast().suffix(4).map { (t: Assistant.Turn) -> String in "\(t.me ? "They" : "You"): \(t.text.prefix(300))" }.joined(separator: "\n")
        return await Gemini.askClaude("quick", schema: schema, parts: [["text": ask(last.text, earlier: earlier)]])
    }

    /// The cuisine they're asking about ("other" for one with no guide); nil when they aren't asking that.
    static func asked(_ reading: JSON?) -> String? {
        let c: String = str(reading?["cuisine"])
        return c.isEmpty || c == "none" ? nil : c
    }

    /// Word for word as tools/ai-test/eat-out-check.js sends it.
    static func prompt(_ reading: JSON?) -> String? {
        guard let c = asked(reading) else { return nil }
        // (another cuisine has no guide yet, but the same shape of answer)
        return (guides[c].map { lead + $0 + "\n" } ?? "") + shape
    }

    static let lead = "What to order at this kind of place, each with its usual serve and its numbers from the app's food tables. Pick only from the part for the kind of place they are going to (a fried chicken shop has no barbecue or stews, a noodle shop no roast duck), using these numbers as they are (in step when you suggest more or less of it); a dish that isn't here is your own estimate. A share is what one person eats of a dish in the middle, so their own meal is their shares added up, and a dish ordered for the table is two or three shares. A few that suit them, never the whole list:\n"
    static let shape = "The reply now, complete in this one message: three or four dishes, each with its calories and protein, then the order you would get and its total against what they have left. With others at the table, say what to order for everyone, and give the total for what they eat themselves: only their own part comes off what they have left, never the whole table's. Talk about the food the way a friend who loves it would: no telling them to skip, avoid, hold back on or go easy on anything, no lean-over-tasty advice, and nothing left for them to ask for."
}
