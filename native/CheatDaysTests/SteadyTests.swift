import XCTest
@testable import CheatDays

/// Amor Roma's tiramisu, 14 Nov: a long black and half a box of cocoa-dusted tiramisu went 560, 249, 396 and 233 kcal
/// over four messages, every time at cocoa powder's 20 g protein a 100 g.
final class SteadyTests: XCTestCase {
    private func part(_ name: String, _ g: Double, kcal: Double, p: Double, c: Double, f: Double, size: String = "") -> JSON {
        ["name": name, "grams": g, "kcal": kcal, "protein_g": p, "carbs_g": c, "fat_g": f, "size": size, "numbers_from": "estimate"]
    }
    private func card(_ parts: [JSON]) -> JSON { ["name": "Long black and half a box of classic tiramisu", "parts": parts] }
    private func grams(_ e: JSON, _ name: String) -> Double? { CheatDays.list(e["parts"]).first { str($0["name"]) == name }.flatMap { num($0["grams"]) } }
    private let coffee = ["name": "Long black", "grams": 180.0, "kcal": 4.0, "protein_g": 0.3, "carbs_g": 0.0, "fat_g": 0.0, "size": "", "numbers_from": "estimate"] as JSON

    // 1. a dessert at more protein than a dessert can have isn't cocoa powder, and isn't counted as checked
    func testCocoaDustedTiramisuIsNotCocoaPowder() {
        XCTAssertNil(FoodReference.match("Tiramisu, cocoa dusted"))
        XCTAssertNil(FoodReference.match("Cocoa dusted tiramisu"))
        XCTAssertEqual(FoodReference.match("Cocoa powder")?.kcal, 327, "cocoa itself still is")
        XCTAssertTrue(Assistant.wrongFor(part("Tiramisu, cocoa dusted", 170, kcal: 556, p: 34, c: 25, f: 35)))
        XCTAssertFalse(Assistant.wrongFor(part("Tiramisu, cocoa dusted", 75, kcal: 190, p: 3.5, c: 12, f: 14)))
        let flagged = Assistant.sane(card([part("Tiramisu, cocoa dusted", 170, kcal: 556, p: 34, c: 25, f: 35)]))
        XCTAssertEqual(Assistant.checkedCount(CheatDays.list(flagged["parts"]).map { var x = $0; x["src"] = "afcd"; return x }), 0)
    }

    @MainActor
    func testTiramisuIsCheckedAgainstTiramisu() async {
        let e = await Assistant.ground(["name": "Tiramisu", "kcal_total": 556, "parts": [part("Tiramisu, cocoa dusted", 170, kcal: 556, p: 34, c: 25, f: 35)]])
        let p = CheatDays.list(e["parts"])[0]
        XCTAssertEqual(str(p["match"]), "Tiramisu, coffee, homemade")
        XCTAssertEqual(num(p["kcal"]), 432)   // 254 a 100 g
        XCTAssertEqual(num(p["protein_g"]) ?? 0, 8, accuracy: 0.1)
    }

    func testDessertsPastriesIceCreamAndSaucesHaveProteinCeilings() {
        XCTAssertEqual(Sanity.range("Tiramisu")?.proteinMax, 10)
        XCTAssertEqual(Sanity.range("Chocolate mousse")?.proteinMax, 10)
        XCTAssertEqual(Sanity.range("Croissant, plain")?.proteinMax, 12)
        XCTAssertEqual(Sanity.range("Vanilla ice cream")?.proteinMax, 6)
        XCTAssertEqual(Sanity.range("Hoisin sauce")?.proteinMax, 5)
        XCTAssertNotEqual(Sanity.range("Fish cake")?.label, "a cake or dessert", "a fish cake isn't a dessert")
        XCTAssertNotEqual(Sanity.range("Soy sauce")?.label, "a sauce or dressing", "soy sauce has real protein")
        XCTAssertNotEqual(Sanity.range("Satay sauce")?.label, "a sauce or dressing", "peanut sauces have real protein")
        XCTAssertNotEqual(Sanity.range("Ham and cheese croissant")?.label, "a pastry")
    }

    // 2. their weight is never put aside for a new look at the photo
    func testTheirWeightLocksThePart() {
        let first = Assistant.held(card([part("Tiramisu, cocoa dusted", 170, kcal: 432, p: 8, c: 27.5, f: 31.5, size: "range 60–170 g; 10 × ~17 g pieces, against the saucer"), coffee]),
                                   before: nil, said: "Long black and half the tiramisu, was very light and fluffy.").estimate
        let tir = CheatDays.list(first["parts"])[0]
        XCTAssertEqual(num(tir["low"]), 60); XCTAssertEqual(num(tir["high"]), 170)
        let second = Assistant.held(card([part("Tiramisu, cocoa dusted", 75, kcal: 190, p: 3.5, c: 12, f: 14), coffee]),
                                    before: first, said: "I'd say the box weight was around 150 g").estimate
        let locked = CheatDays.list(second["parts"])[0]
        XCTAssertEqual(locked["locked"] as? Bool, true)
        XCTAssertEqual(num(locked["low"]), 68); XCTAssertEqual(num(locked["high"]), 83)
        XCTAssertNil(CheatDays.list(second["parts"])[1]["locked"], "the coffee didn't change")
        let third = Assistant.held(card([part("Tiramisu, cocoa dusted", 120, kcal: 305, p: 5.6, c: 19, f: 22), coffee]),
                                   before: second, said: "Maybe can check female hand size in the photo")
        XCTAssertEqual(grams(third.estimate, "Tiramisu, cocoa dusted"), 75)
        XCTAssertEqual(num(third.estimate["kcal_total"]), 195)
        XCTAssertTrue(third.notes.first?.contains("75 g") == true)
        let fourth = Assistant.held(card([part("Tiramisu, cocoa dusted", 70, kcal: 178, p: 3.3, c: 11, f: 13), coffee]),
                                    before: third.estimate, said: "Pieces are about 1.5 m")
        XCTAssertEqual(grams(fourth.estimate, "Tiramisu, cocoa dusted"), 75, "a size doesn't move their weight")
        let fifth = Assistant.held(card([part("Tiramisu, cocoa dusted", 100, kcal: 254, p: 4.7, c: 16, f: 18.5), coffee]),
                                   before: third.estimate, said: "Actually I ate 100g of it")
        XCTAssertEqual(grams(fifth.estimate, "Tiramisu, cocoa dusted"), 100, "a new weight from them does")
    }

    // the same chat asked again after the fix: the old card's cocoa-powder numbers aren't copied onto the new one
    func testAnOldCardsWrongNumbersAreNotCarriedOn() {
        var bad = part("Tiramisu, cocoa dusted", 70, kcal: 229, p: 14, c: 10, f: 14); bad["src"] = "reference"; bad["match"] = "Cocoa powder"
        var good = part("Tiramisu, cocoa dusted", 70, kcal: 178, p: 3.3, c: 11.3, f: 13); good["src"] = "afcd"; good["match"] = "Tiramisu, coffee, homemade"
        let kept = Assistant.keepingEarlier(card([good]), card([bad]))
        XCTAssertEqual(str(CheatDays.list(kept["parts"])[0]["match"]), "Tiramisu, coffee, homemade")
        XCTAssertEqual(num(CheatDays.list(Assistant.steady(card([good]), earlier: [card([bad])])["parts"])[0]["kcal"]), 178)
        var batch = part("Chicken breast, boiled, 553 g batch", 100, kcal: 160, p: 37.4, c: 0, f: 2); batch["numbers_from"] = "them"
        XCTAssertFalse(Assistant.stale(batch), "their own boiled-down batch is theirs")
    }

    // 3. asking again with nothing new changes nothing
    func testAskingAgainChangesNothing() {
        let first = Assistant.held(card([part("Tiramisu, cocoa dusted", 80, kcal: 203, p: 3.8, c: 13, f: 15, size: "range 60–120 g")]), before: nil, said: "half the tiramisu").estimate
        let again = Assistant.held(card([part("Tiramisu, cocoa dusted", 110, kcal: 279, p: 5.2, c: 18, f: 20)]), before: first, said: "Can you check again?")
        XCTAssertEqual(grams(again.estimate, "Tiramisu, cocoa dusted"), 80)
        XCTAssertTrue(Assistant.asksAgainOnly("are you sure?"))
        XCTAssertTrue(Assistant.asksAgainOnly("Recheck"))
        XCTAssertFalse(Assistant.asksAgainOnly("check against the hand in the photo"))
        XCTAssertFalse(Assistant.asksAgainOnly("check again, it was 150 g"))
    }

    // 4. a new estimate outside the last range, with nothing hard from them, is brought back inside it
    func testOutsideTheRangeIsClamped() {
        let first = Assistant.held(card([part("Tiramisu, cocoa dusted", 80, kcal: 203, p: 3.8, c: 13, f: 15, size: "range 60–120 g")]), before: nil, said: "half the tiramisu").estimate
        let wider = Assistant.held(card([part("Tiramisu, cocoa dusted", 170, kcal: 432, p: 8, c: 27.5, f: 31.5, size: "range 140–200 g")]), before: first, said: "use the cup to size it")
        XCTAssertEqual(grams(wider.estimate, "Tiramisu, cocoa dusted"), 120)
        XCTAssertEqual(num(CheatDays.list(wider.estimate["parts"])[0]["kcal"]), 305)
        XCTAssertTrue(wider.notes.first?.contains("60–120 g") == true)
        let narrower = Assistant.held(card([part("Tiramisu, cocoa dusted", 75, kcal: 190, p: 3.5, c: 12, f: 14, size: "range 65–90 g")]), before: first, said: "use the cup to size it")
        XCTAssertEqual(grams(narrower.estimate, "Tiramisu, cocoa dusted"), 75)
        let p = CheatDays.list(narrower.estimate["parts"])[0]
        XCTAssertEqual(num(p["low"]), 65); XCTAssertEqual(num(p["high"]), 90)
        XCTAssertTrue(narrower.notes.isEmpty)
        let theirs = Assistant.held(card([part("Tiramisu, cocoa dusted", 170, kcal: 432, p: 8, c: 27.5, f: 31.5)]), before: first, said: "I had 10 pieces, about 17 g each")
        XCTAssertEqual(grams(theirs.estimate, "Tiramisu, cocoa dusted"), 170, "their count outranks the range")
    }

    // two parts of a new card are never both held to the one part of the card before
    func testOneEarlierPartHoldsOneNewPart() {
        let first = Assistant.held(card([part("Chicken gyros meat, grilled", 200, kcal: 400, p: 50, c: 0, f: 20, size: "range 160–300 g")]), before: nil, said: "chicken gyros plate").estimate
        let mixed = Assistant.held(card([part("Lamb gyros meat, grilled", 130, kcal: 300, p: 30, c: 0, f: 20, size: "range 100–160 g"),
                                         part("Chicken gyros meat, grilled", 130, kcal: 260, p: 32, c: 0, f: 13, size: "range 100–160 g")]), before: first, said: "it was the mixed one")
        XCTAssertEqual(grams(mixed.estimate, "Lamb gyros meat, grilled"), 130, "new to the chat: as it was sized")
        XCTAssertEqual(grams(mixed.estimate, "Chicken gyros meat, grilled"), 160, "the same part as before: held to its range")
        XCTAssertEqual(mixed.notes.count, 1)
    }

    // 5 and 7 are the AI's (density, count × grams per piece, in the rules); the range it writes is read back here
    func testTheRangeIsReadFromTheSize() {
        XCTAssertEqual(Assistant.range(inSize: "range 60–120 g; 10 × ~8 g pieces, against the saucer")?.low, 60)
        XCTAssertEqual(Assistant.range(inSize: "Range 60-120 g")?.high, 120)
        XCTAssertEqual(Assistant.range(inSize: "range about 60 g to 120 g")?.high, 120)
        XCTAssertNil(Assistant.range(inSize: "about 8 × 10 cm, against the cup"))
        XCTAssertTrue(Assistant.rules.contains("10 × ~7.5 g"))
        XCTAssertTrue(Assistant.rules.contains("light, fluffy, airy"))
    }

    // 6. a food's size in metres is asked about
    func testMetresAreQuestioned() {
        XCTAssertEqual(Assistant.unitQuestion("pieces about 1.5 m"), "Did you mean 1.5 cm?")
        XCTAssertNil(Assistant.unitQuestion("pieces about 1.5 cm"))
        XCTAssertNil(Assistant.unitQuestion("150 ml of milk"))
        XCTAssertNil(Assistant.unitQuestion("walked 20 m"), "20 m is a real distance, not a slip for a food's size")
    }

    func testAWeightOrCountIsTold() {
        XCTAssertTrue(Assistant.givesAmount("I'd say the box weight was around 150 g"))
        XCTAssertTrue(Assistant.givesAmount("I had 10"))
        XCTAssertTrue(Assistant.givesAmount("6 pieces"))
        XCTAssertFalse(Assistant.givesAmount("pieces about 1.5 cm"))
        XCTAssertFalse(Assistant.givesAmount("Maybe can check female hand size"))
    }

    /// "Just beef rolls" after "beef and lamb rolls" is a new food: it keeps its own name and numbers.
    func testAnotherMixOfMeatsIsNotTheSameFood() {
        let before = card([part("Beef and lamb hotpot rolls, boiled", 100, kcal: 205, p: 18, c: 0, f: 14)])
        let now = card([part("Beef hotpot rolls, boiled", 150, kcal: 330, p: 30, c: 0, f: 22)])
        let out = Assistant.steady(now, earlier: [before])
        XCTAssertEqual(str(CheatDays.list(out["parts"])[0]["name"]), "Beef hotpot rolls, boiled")
        XCTAssertEqual(Assistant.proteins("Beef and lamb hotpot rolls"), ["beef", "lamb"])
    }

    /// A part they've renamed keeps its new name: "Ice cream, Kenny's" was put back to the earlier card's "Ice cream".
    func testARenamedPartKeepsItsName() {
        let earlier: JSON = ["parts": [["name": "Ice cream", "grams": 100, "kcal": 200, "protein_g": 3.5, "carbs_g": 24, "fat_g": 10, "src": "AFCD"] as JSON] as [Any]]
        let e: JSON = ["name": "Ice cream", "kcal_total": 210, "parts": [["name": "Ice cream, Kenny's", "grams": 100, "kcal": 210, "protein_g": 3.5, "carbs_g": 24, "fat_g": 11] as JSON] as [Any]]
        let out = list(Assistant.steady(e, earlier: [earlier])["parts"])[0]
        XCTAssertEqual(str(out["name"]), "Ice cream, Kenny's")
    }

    /// A weight set on the card outside the photo's range (a half, a weight typed in) stays where they put it.
    func testAWeightTheySetOnTheCardStays() {
        var half = part("Tiramisu, cocoa dusted", 40, kcal: 102, p: 1.9, c: 6.5, f: 7.5); half["low"] = 60; half["high"] = 120
        let after = Assistant.held(card([part("Tiramisu, cocoa dusted", 40, kcal: 102, p: 1.9, c: 6.5, f: 7.5)]), before: card([half]), said: "it was the dense kind")
        XCTAssertEqual(grams(after.estimate, "Tiramisu, cocoa dusted"), 40)
        var typed = half; typed["grams"] = 150; typed["kcal"] = 381
        let moved = Assistant.held(card([part("Tiramisu, cocoa dusted", 110, kcal: 279, p: 5.2, c: 18, f: 20)]), before: card([typed]), said: "what's the protein in that")
        XCTAssertEqual(grams(moved.estimate, "Tiramisu, cocoa dusted"), 150)
        XCTAssertEqual(CheatDays.list(moved.estimate["parts"])[0]["locked"] as? Bool, true)
    }

    /// 24 Nov: a sauce's few grams they gave stay put on a follow-up ("This was the gochujang"), quietly.
    func testASaucesGramsStayOnAFollowUp() {
        var soy = part("Dark soy sauce", 3.8, kcal: 2, p: 0.3, c: 0.1, f: 0); soy["low"] = 3.4; soy["high"] = 4.2; soy["locked"] = true
        var oil = part("Sesame oil", 2.5, kcal: 22, p: 0, c: 0, f: 2.5); oil["low"] = 2.3; oil["high"] = 2.8; oil["locked"] = true
        let after = Assistant.held(card([part("Dark soy sauce", 3, kcal: 2, p: 0.2, c: 0.1, f: 0), part("Sesame oil", 2, kcal: 18, p: 0, c: 0, f: 2)]),
                                   before: card([soy, oil]), said: "This was the gochujang")
        XCTAssertEqual(grams(after.estimate, "Dark soy sauce"), 3.8)
        XCTAssertEqual(grams(after.estimate, "Sesame oil"), 2.5)
        XCTAssertEqual(num(CheatDays.list(after.estimate["parts"])[1]["kcal"]), 23, "18 kcal at 2 g, scaled back to 2.5 g")
        XCTAssertTrue(after.notes.isEmpty, "under a gram: put back without a word")
    }

    /// A count for one food doesn't lock the others named alongside it.
    func testACountLocksOnlyTheFoodItsFor() {
        var dumplings = part("Pork dumplings", 120, kcal: 270, p: 11, c: 28, f: 12); dumplings["low"] = 90; dumplings["high"] = 160
        var rice = part("Steamed rice", 200, kcal: 260, p: 5, c: 57, f: 0.6); rice["low"] = 150; rice["high"] = 250
        let out = Assistant.held(card([part("Pork dumplings", 50, kcal: 113, p: 4.6, c: 11.7, f: 5), part("Steamed rice", 300, kcal: 390, p: 7.5, c: 85, f: 0.9)]),
                                 before: card([dumplings, rice]), said: "I had 2 dumplings and the rice").estimate
        XCTAssertEqual(grams(out, "Pork dumplings"), 50, "their count")
        XCTAssertEqual(CheatDays.list(out["parts"])[0]["locked"] as? Bool, true)
        XCTAssertEqual(grams(out, "Steamed rice"), 250, "the rice is held to its range, not locked at a new guess")
        XCTAssertNil(CheatDays.list(out["parts"])[1]["locked"])
    }

    /// "Know how much?" asks about the two foods with the most calories judged from the photo, never an extra, a
    /// label's or one they gave; the same two after one's weighed, which then leaves.
    func testTheFoodsWorthWeighing() {
        var chicken = part("Chicken thigh, grilled", 180, kcal: 331, p: 45, c: 0, f: 16); chicken["low"] = 140; chicken["high"] = 220
        let rice = part("White rice, boiled", 160, kcal: 242, p: 4, c: 53, f: 0.5)
        let broccoli = part("Broccoli, steamed", 70, kcal: 24, p: 2, c: 3, f: 0.3)
        let oil = part("Olive oil", 12, kcal: 106, p: 0, c: 0, f: 12)
        var bread = part("Bread roll", 70, kcal: 190, p: 6, c: 35, f: 2); bread["numbers_from"] = "label"
        let plate = card([chicken, rice, broccoli, oil, bread])
        XCTAssertEqual(Assistant.worthWeighing(plate), [0, 1])
        var weighed = chicken; weighed["weighed"] = "weighed"; weighed["locked"] = true
        XCTAssertEqual(Assistant.worthWeighing(card([weighed, rice, broccoli, oil, bread])), [1], "the chicken leaves, nothing new comes in")
        var said = chicken; said["locked"] = true
        XCTAssertEqual(Assistant.worthWeighing(card([said, rice, broccoli])), [1], "a weight in their message isn't asked again")
        let r = Assistant.kcalRange(card([chicken, rice]))
        XCTAssertEqual(r?.low, 500); XCTAssertEqual(r?.high, 650)
        // 24 Nov: every weight given in their message, so no "Could be" range at all, only the slack a follow-up has
        var givenChicken = chicken; givenChicken["low"] = 162; givenChicken["high"] = 198; givenChicken["locked"] = true
        var givenRice = rice; givenRice["low"] = 144; givenRice["high"] = 176; givenRice["locked"] = true
        XCTAssertNil(Assistant.kcalRange(card([givenChicken, givenRice])), "weights they gave aren't a guess")
        XCTAssertEqual(Assistant.kcalRange(card([givenChicken, chicken]))?.low, 590, "only the part judged by eye gives a range")
        XCTAssertEqual(Assistant.pieces("range 150–250 g; 8 × ~25 g, against the box")?.n, 8)
        XCTAssertEqual(Assistant.pieces("8 × ~25 g")?.each, 25)
        XCTAssertNil(Assistant.pieces("about 5 × 5 × 4 cm"))
        XCTAssertEqual(Assistant.worthWeighing(card([part("Chicken, broiled", 200, kcal: 330, p: 50, c: 0, f: 14), part("Potato, salted, roasted", 150, kcal: 180, p: 3, c: 30, f: 5)])), [0, 1], "broiled and salted aren't an oil or salt")
        // weighed raw: its numbers are the raw weight's, so it isn't asked for (18 Nov)
        XCTAssertEqual(Assistant.worthWeighing(card([part("Chicken breast, cooked, from 147 g raw", 110, kcal: 144, p: 33, c: 0, f: 1)])), [], "a part weighed raw isn't weighed again")
    }

    /// 22 Nov, a shared order's receipt: "everything else around half" was outside the full serves' ranges, so it went back up.
    func testHalfOfTheOrderIsTheirAmount() {
        func part(_ name: String, _ grams: Double, _ kcal: Double) -> JSON {
            ["name": name, "grams": grams, "kcal": kcal, "protein_g": 10.0, "carbs_g": 10.0, "fat_g": 5.0]
        }
        func ranged(_ name: String, _ grams: Double, _ kcal: Double) -> JSON {
            var p: JSON = part(name, grams, kcal)
            p["low"] = grams * 0.8
            p["high"] = grams * 1.2
            return p
        }
        let full: [JSON] = [ranged("Spicy lamb skewers", 250, 580), ranged("Stinky tofu", 80, 100), ranged("Chicken noodles", 750, 850)]
        let before: JSON = ["parts": full]
        let halved: [JSON] = [part("Spicy lamb skewers", 125, 290), part("Stinky tofu", 80, 100), part("Chicken noodles", 375, 425)]
        let said = "Wanted the stinky tofu for myself everything else around half or what do you recommend?"
        let out = Assistant.held(["parts": halved], before: before, said: said)
        XCTAssertEqual(list(out.estimate["parts"]).map { num($0["grams"]) ?? 0 }, [125, 80, 375])
        XCTAssertTrue(out.notes.isEmpty)
        // only the dish they named
        let one = Assistant.held(["parts": halved], before: before, said: "half the noodles")
        XCTAssertEqual(list(one.estimate["parts"]).map { num($0["grams"]) ?? 0 }, [200, 80, 375])
        XCTAssertFalse(Assistant.saysShare("a quarter pounder"))
    }

    /// 9 Dec: 598 g typed over the pork on the card; "white pepper and sesame oil" then put it back to the label's 605 g.
    func testAWeightTypedOnTheCardStaysWhenTheCardIsRedone() {
        let pork: JSON = ["name": "Pork loin steaks", "grams": 598, "kcal": 646, "protein_g": 116, "carbs_g": 19.8, "fat_g": 10.8,
                          "low": 545, "high": 665, "byHand": true, "byHandFrom": 605, "src": "label"]
        let cabbage: JSON = ["name": "Cabbage, raw", "grams": 370, "kcal": 89, "protein_g": 4.4, "carbs_g": 14.1, "fat_g": 0, "low": 300, "high": 450]
        let before: JSON = ["parts": [pork, cabbage]]
        var back = pork; back["grams"] = 605; back["kcal"] = 653; back["byHand"] = nil; back["byHandFrom"] = nil
        let oil: JSON = ["name": "Sesame oil", "grams": 5, "kcal": 44, "protein_g": 0, "carbs_g": 0, "fat_g": 5]
        let out = Assistant.held(["parts": [back, cabbage, oil]], before: before, said: "Let's do white pepper and sesame oil")
        XCTAssertEqual(list(out.estimate["parts"]).map { num($0["grams"]) ?? 0 }, [598, 370, 5])
        XCTAssertTrue(out.notes.contains { $0.contains("598 g you set") })
        // the mark goes on to the new card, so the one after it is told too; a part they then change loses it
        let next = Assistant.stillByHand(out.estimate, before)
        XCTAssertEqual(list(next["parts"]).map { $0["byHand"] as? Bool == true }, [true, false, false])
        var moved = back; moved["grams"] = 300
        XCTAssertEqual(list(Assistant.stillByHand(["parts": [moved]], before)["parts"]).map { $0["byHand"] as? Bool == true }, [false])
        // a new weight from them is theirs too
        let told = Assistant.held(["parts": [moved, cabbage]], before: before, said: "the pork was 300 g")
        XCTAssertEqual(num(list(told.estimate["parts"])[0]["grams"]), 300)
    }

    // MARK: 17 Dec, a noodle salad typed out in grams that makes 3 servings, then "1 of the servings"

    private func salad(_ share: Double, locked: Bool = false) -> JSON {
        let all: [(String, Double, Double)] = [("Rice vermicelli, boiled", 492, 626), ("Cucumber, raw", 313, 34), ("Onion, raw", 84, 28), ("Mint, fresh", 4, 2),
                                               ("Coriander, fresh", 14, 4), ("Sesame oil", 5, 44), ("Garlic, raw", 15, 19), ("Lemon juice", 31, 8), ("Fish sauce", 30, 15)]
        let parts: [JSON] = all.map { a in
            let g: Double = (a.1 * share * 10).rounded() / 10
            var p: JSON = ["name": a.0, "grams": g, "kcal": (a.2 * share).rounded(), "protein_g": 1.0, "carbs_g": 1.0, "fat_g": 0.0, "numbers_from": "estimate"]
            // the noodles were never locked: "noodle" isn't in "Rice vermicelli"
            if locked, a.0 != "Rice vermicelli, boiled" { p["locked"] = true; p["low"] = (g * 0.9).rounded(); p["high"] = (g * 1.1).rounded() }
            return p
        }
        return ["name": "Bihoon salad", "parts": parts]
    }
    private func weights(_ e: JSON) -> [Double] { list(e["parts"]).map { num($0["grams"]) ?? 0 } }

    func testOneOfTheServingsCutsEveryPart() {
        for said in ["1 of the servings", "one serve", "just my portion"] {
            let out = Assistant.held(salad(1 / 3.0), before: salad(1, locked: true), said: said)
            XCTAssertEqual(weights(out.estimate), [164, 104.3, 28, 1.3, 4.7, 1.7, 5, 10.3, 10], said)
            XCTAssertTrue(out.notes.isEmpty, said)
            XCTAssertEqual(list(out.estimate["parts"])[1]["locked"] as? Bool, true, "a third of their weight is still theirs")
        }
        // and the card after that one stays at the third
        let third = Assistant.held(salad(1 / 3.0), before: salad(1, locked: true), said: "1 of the servings").estimate
        let back = Assistant.held(salad(1), before: third, said: "it was the thin noodles")
        XCTAssertEqual(weights(back.estimate)[0], 164, "the noodles too")
        XCTAssertEqual(weights(back.estimate)[1], 104.3, accuracy: 0.5, "the whole batch coming back by itself is a slip")
        XCTAssertEqual(weights(Assistant.held(salad(2 / 3.0), before: third, said: "make it two serves", share: true).estimate)[1], 208.7, "unless they said so")
    }

    /// A food's name in the message doesn't keep the share from the rest, when the whole card came down.
    func testAShareOfADishNamedAfterOnePart() {
        let out = Assistant.held(salad(1 / 3.0), before: salad(1, locked: true), said: "a third of the cucumber noodle salad")
        XCTAssertEqual(weights(out.estimate)[2], 28, "the onion too")
        XCTAssertTrue(out.notes.isEmpty)
    }

    /// One part is a share only when the message was read as one; a new look still can't move their weight.
    func testAShareOfOnePart() {
        var pan = part("Chicken curry", 900, kcal: 1080, p: 90, c: 60, f: 50); pan["locked"] = true; pan["low"] = 810; pan["high"] = 990
        let quarter = part("Chicken curry", 225, kcal: 270, p: 22.5, c: 15, f: 12.5)
        XCTAssertEqual(grams(Assistant.held(card([quarter]), before: card([pan]), said: "1 of the servings", share: true).estimate, "Chicken curry"), 225)
        let held = Assistant.held(card([quarter]), before: card([pan]), said: "use the spoon to size it")
        XCTAssertEqual(grams(held.estimate, "Chicken curry"), 900)
        XCTAssertEqual(held.notes.count, 1)
    }

    func testOnlyPartsMovedAlikeAreAShare() {
        XCTAssertEqual(Assistant.inStep([(492, 164), (313, 104.3), (84, 28), (4, 1.3)])?.share ?? 0, 1 / 3.0, accuracy: 0.01)
        XCTAssertEqual(Assistant.inStep([(250, 125), (80, 80), (750, 375)])?.all, false, "the tofu stayed whole")
        XCTAssertNil(Assistant.inStep([(170, 75), (180, 180)]), "one part sized again")
        XCTAssertNil(Assistant.inStep([(200, 130), (180, 150), (80, 60)]), "each its own way")
        XCTAssertNil(Assistant.inStep([(150, 145), (200, 194)]), "as good as the same")
        XCTAssertNil(Assistant.inStep([(7.5, 3.7), (2.5, 1.2)]), "too small to tell")
    }

    /// Weights put back are one sentence, not one each.
    func testWeightsKeptAreOneSentence() {
        var moved = salad(1)
        moved["parts"] = list(moved["parts"]).enumerated().map { i, p -> JSON in var x = p; x["grams"] = (num(p["grams"]) ?? 0) * (0.7 + 0.07 * Double(i)); return x }
        let out = Assistant.held(moved, before: salad(1, locked: true), said: "it was the thin noodles")
        XCTAssertEqual(out.notes.filter { $0.contains("the weights you gave") }.count, 1)
        XCTAssertEqual(weights(out.estimate)[1], 313)
    }
}
