import XCTest
@testable import CheatDays

/// Past cards replayed through every step after the AI (tidied, held, the food tables, earlier cards), with no
/// network: the web label lookup and the food server are stand-ins, and their own scans and logs are left out. Each
/// one is a card that once came out wrong; the AI's answer is as it was, so only the app's own steps are tested.
@MainActor
final class ReplayTests: XCTestCase {
    private func offline(label: JSON? = nil) {
        let was = (Assistant.findLabel, Assistant.findFoods)
        Assistant.ownFoods = false
        Assistant.findFoods = { _ in nil }
        Assistant.findLabel = { _ in label }
        addTeardownBlock { @MainActor in
            Assistant.ownFoods = true
            (Assistant.findLabel, Assistant.findFoods) = was
        }
    }

    /// The whole chain after the AI, as the chat runs it.
    private func replay(_ e: JSON, said: String, photos: Bool = false, before: JSON? = nil, earlier: [JSON] = [], reply: String = "", chat: [String] = []) async -> JSON {
        let shown = Assistant.shown(e, said: said, photos: photos, before: before, via: "Claude", reply: reply, chat: chat).estimate
        return await Assistant.checkedCard(shown, before: before, earlier: earlier)
    }

    private func dinner(_ chicken: Double = 150, _ rice: Double = 180, _ broccoli: Double = 80) -> JSON {
        ["name": "Grilled chicken, rice and broccoli", "parts": [
            part("Chicken breast, grilled", chicken, chicken * 1.65, chicken * 0.31, 0, chicken * 0.036),
            part("Rice, white, boiled", rice, rice * 1.3, rice * 0.027, rice * 0.28, rice * 0.003),
            part("Broccoli, steamed", broccoli, broccoli * 0.34, broccoli * 0.028, broccoli * 0.04, broccoli * 0.004),
        ] as [Any]]
    }
    private func grams(_ e: JSON) -> Double { list(e["parts"]).reduce(0) { $0 + (num($1["grams"]) ?? 0) } }

    /// "Weighed it?" with the photo: the AI's split is kept but brought to the scale's total, every part held there,
    /// and the checks after don't move it.
    func testAWeighedPlateAddsUpToTheScale() async {
        offline()
        let out = await replay(dinner(), said: "Dinner · weighed 520 g in total", photos: true)
        XCTAssertEqual(grams(out), 520, accuracy: 3)
        XCTAssertEqual(num(out["weighedTotal"]), 520)
        for p in list(out["parts"]) { XCTAssertEqual(p["locked"] as? Bool, true, str(p["name"])); XCTAssertEqual(str(p["weighed"]), "share") }
        let rice = list(out["parts"]).first { str($0["name"]).hasPrefix("Rice") }
        XCTAssertEqual(num(rice?["grams"]) ?? 0, 180 * 520 / 410, accuracy: 3, "the AI's split kept")
        XCTAssertGreaterThan(num(out["kcal_total"]) ?? 0, 600)
    }

    /// The next message about it keeps the weighed grams and says it was weighed.
    func testAFollowUpKeepsTheScalesWeight() async {
        offline()
        let first = await replay(dinner(), said: "Dinner · weighed 520 g in total", photos: true)
        let out = await replay(dinner(130, 200, 60), said: "The rice was jasmine", before: first)
        XCTAssertEqual(grams(out), 520, accuracy: 6)
        XCTAssertEqual(num(out["weighedTotal"]), 520)
    }

    /// A kitchen scale in the photo, read by the AI: the same hold, marked as read off the scale.
    func testAScaleReadOffThePhotoIsUsed() async {
        offline()
        let out = await replay(dinner(), said: "Dinner", photos: true, reply: "I read 480 g off your scale, so that's what I've shared out.")
        XCTAssertEqual(grams(out), 480, accuracy: 3)
        XCTAssertEqual(str(out["weighedFrom"]), "scale")
        // no scale, no hold
        let plain = await replay(dinner(), said: "Dinner", photos: true, reply: "Looks like about 410 g.")
        XCTAssertNil(plain["weighedTotal"])
    }

    /// A can with its label numbers beside the plate isn't part of what was on the scale.
    func testALabelledDrinkComesOffTheTotal() async {
        offline()
        var e = dinner()
        e["parts"] = list(e["parts"]) + [part("Coke Zero can", 375, 1, 0, 0, 0, from: "label")]
        let out = await replay(e, said: "Dinner · weighed 520 g in total", photos: true)
        let can = list(out["parts"]).first { str($0["name"]).hasPrefix("Coke") }
        XCTAssertEqual(num(can?["grams"]), 375)
        XCTAssertEqual(grams(out) - 375, 520, accuracy: 3)
    }

    private func part(_ name: String, _ g: Double, _ k: Double, _ p: Double, _ c: Double, _ f: Double, from: String = "estimate") -> JSON {
        ["name": name, "grams": g, "kcal": k, "protein_g": p, "carbs_g": c, "fat_g": f, "numbers_from": from]
    }

    /// The owner's hotpot recheck, 15 Nov: a label found on the web gave the soup base 1,269 kcal for a 41 g serving,
    /// so the 26 g they drank came out at 793 and the card at 1,426 where the AI had said about 820.
    func testTheHotpotRecheckStaysNearTheAIs() async {
        offline(label: ["found": true, "serving_g": 41, "kcal": 1269, "protein_g": 10, "carbs_g": 70, "fat_g": 105, "source": "a web page"])
        let e: JSON = ["name": "Hotpot noodles with fatty beef rolls and cabbage", "kcal_total": 820, "portion_g": 466, "parts": [
            part("LIHAILONG Spicy Instant Pot soup base, drunk", 26, 120, 1, 3, 11, from: "brand"),
            part("Instant noodles from the pack, boiled", 180, 300, 7, 45, 10),
            part("Fatty beef rolls, simmered", 125, 360, 20, 0, 31),
            part("Cabbage, simmered in the soup", 135, 42, 1.7, 6, 0.2),
        ] as [Any]]
        let out = await replay(e, said: "Recheck: I ate all the noodles and veg, only left the broth. The beef rolls are the fatty kind", photos: true)
        let parts = list(out["parts"])
        for p in parts { XCTAssertTrue(Assistant.physical(p), "\(str(p["name"])) can't be true: \(num(p["kcal"]) ?? 0) kcal for \(num(p["grams"]) ?? 0) g") }
        let base = parts.first { str($0["name"]).contains("soup base") }
        XCTAssertNotEqual(str(base?["src"]), "web", "the impossible label isn't used")
        XCTAssertLessThan(num(base?["kcal"]) ?? 999, 200)
        let total = num(out["kcal_total"]) ?? 0
        XCTAssertTrue((650...1000).contains(total), "the card came out at \(total)")
        // the beef was matched to Swedish minced meat rolls once
        let beef = parts.first { str($0["name"]).lowercased().contains("beef") }
        XCTAssertFalse(str(beef?["match"]).lowercased().contains("minced"), str(beef?["match"]))
    }

    /// A branded product's label that can be true is used, per its serving.
    func testAPossibleLabelIsUsed() async {
        offline(label: ["found": true, "serving_g": 85, "kcal": 385, "protein_g": 8, "carbs_g": 52, "fat_g": 16, "source": "the maker's page"])
        let out = await replay(["name": "Mi goreng", "kcal_total": 400, "parts": [part("Indomie Mi Goreng, cooked", 85, 400, 8, 54, 17, from: "brand")] as [Any]],
                               said: "Had a mi goreng")
        let p = list(out["parts"])[0]
        XCTAssertEqual(str(p["src"]), "web")
        XCTAssertEqual(num(p["kcal"]), 385)
    }

    /// Lamb gyros came out as lean lamb fillet (160 kcal a 100 g); it's the fatty spit meat.
    func testLambGyrosIsTheSpitMeat() async {
        offline()
        let out = await replay(["name": "Lamb gyros plate", "kcal_total": 240, "parts": [part("Lamb gyros meat, grilled", 150, 240, 30, 0, 13)] as [Any]],
                               said: "Lamb gyros plate, just the meat")
        let p = list(out["parts"])[0]
        XCTAssertEqual(str(p["match"]), "Lamb gyros meat")
        XCTAssertEqual(num(p["kcal"]) ?? 0, 402, accuracy: 3)
    }

    /// Asked again without new photos, the parts already worked out keep the last card's numbers.
    func testAFollowUpKeepsTheLastCardsNumbers() async {
        offline()
        let before: JSON = ["name": "Hotpot", "kcal_total": 409, "portion_g": 311, "parts": [
            ["name": "Beef rolls, thin sliced, simmered in the soup", "grams": 125, "kcal": 194, "protein_g": 20, "carbs_g": 0, "fat_g": 12.5, "src": "ai"] as JSON,
            ["name": "Cabbage, simmered in the soup", "grams": 135, "kcal": 42, "protein_g": 1.7, "carbs_g": 6, "fat_g": 0.2, "src": "ai"] as JSON,
        ] as [Any]]
        let e: JSON = ["name": "Hotpot", "kcal_total": 520, "parts": [
            part("Beef rolls, thin sliced, simmered in the soup", 125, 300, 22, 0, 23),
            part("Cabbage, simmered in the soup", 135, 60, 2, 9, 0.5),
        ] as [Any]]
        let out = await replay(e, said: "What's the protein in that?", before: before, earlier: [before])
        let cab = list(out["parts"]).first { str($0["name"]).hasPrefix("Cabbage") }
        XCTAssertEqual(num(cab?["kcal"]) ?? 0, 42, accuracy: 1)
    }

    /// Every step that changed the card is on its trace, starting with what the AI said, and the report has it all.
    func testTheTraceRecordsEachStep() async {
        offline(label: ["found": true, "serving_g": 41, "kcal": 1269, "protein_g": 10, "carbs_g": 70, "fat_g": 105, "source": "a web page"])
        let e: JSON = ["name": "Lamb gyros plate", "kcal_total": 240, "parts": [part("Lamb gyros meat, grilled", 150, 240, 30, 0, 13)] as [Any]]
        let out = await replay(e, said: "Lamb gyros plate")
        let trace = list(out["trace"])
        XCTAssertEqual(str(trace.first?["step"]), "AI (Claude)")
        XCTAssertEqual((trace.first?["lines"] as? [String])?.first, "Lamb gyros meat, grilled · 150 g · 240 kcal · P30 C0 F13 · estimate")
        XCTAssertTrue(trace.contains { str($0["step"]) == "checked against the food tables" })
        XCTAssertEqual((trace.last?["lines"] as? [String])?.last, "total \(Int(num(out["kcal_total"]) ?? 0)) kcal")
        let report = Assistant.report([Assistant.Turn(me: true, text: "Lamb gyros plate"), Assistant.Turn(me: false, text: "About 400.", result: ["estimate": out])])
        XCTAssertTrue(report.contains("Me: Lamb gyros plate"))
        XCTAssertTrue(report.contains("[checked against the food tables]"))
        XCTAssertTrue(report.contains("(Lamb gyros meat)"))
        // a step that changes nothing isn't added
        XCTAssertEqual(list(Assistant.traced("again", out)["trace"]).count, trace.count)
    }

    // MARK: the mince batch (8 Dec)

    private func mix(_ share: Double, mince: String = "Jindurra Station Extra Lean Beef Mince, raw", from: String = "label") -> JSON {
        func p(_ name: String, _ g: Double, _ k: Double, _ pr: Double, _ c: Double, _ fat: Double, _ from: String = "estimate") -> JSON {
            ["name": name, "grams": g * share, "kcal": k * share, "protein_g": pr * share, "carbs_g": c * share, "fat_g": fat * share, "numbers_from": from, "tags": "raw"]
        }
        return ["name": "Beef mince mix", "parts": [
            p(mince, 300, 396, 58.5, 1.8, 15, from), p("Soy sauce", 15, 8, 1, 0.5, 0), p("Dark soy sauce", 6, 5, 0.2, 1, 0),
            p("Oyster sauce", 15, 17, 0.4, 3.2, 0.2), p("Brown sugar", 10, 37, 0, 9.7, 0), p("Sesame oil", 2, 18, 0, 0, 2),
        ] as [Any]]
    }
    private func kcal(_ e: JSON) -> Double { list(e["parts"]).reduce(0) { $0 + (num($1["kcal"]) ?? 0) } }

    /// The batch from a photo of the pack keeps their weights, and a pack's label never sends it to the shop's numbers
    /// (the 500 g pack resized 300 g of mince and its sauces to 431 g and 687 kcal).
    func testAPackPhotoKeepsTheBatchAsWeighed() async {
        offline()
        var first = await replay(mix(1), said: "Lean beef in image - 300g 15g soy sauce 6g dark soy sauce 15g oyster sauce 10g brown sugar 2g sesame oil", photos: true)
        XCTAssertEqual(grams(first), 348, accuracy: 1)
        XCTAssertEqual(kcal(first), 479, accuracy: 12)
        first["shop"] = "Aldi"; first["shop_items"] = "Extra lean beef mince x1"
        let shop = await Assistant.fromShop(first)
        XCTAssertNil(shop)
    }

    /// "Raw", after being asked: a third of each part. The AI's share came back with numbers that can't be true (5 g of
    /// oyster sauce at 25 kcal, 1 g of sesame oil at 17) and they stood as its own, 206 kcal where a third is about 161.
    func testAShareWithImpossibleNumbersTakesTheTables() async {
        offline()
        let first = await replay(mix(1), said: "Lean beef in image - 300g 15g soy sauce 6g dark soy sauce 15g oyster sauce 10g brown sugar 2g sesame oil", photos: true)
        let wrong: JSON = ["name": "Beef mince mix", "parts": [
            ["name": "Jindurra Station Extra Lean Beef Mince", "grams": 101, "kcal": 133, "protein_g": 21.7, "carbs_g": 0, "fat_g": 5, "numbers_from": "brand"] as JSON,
            ["name": "Soy sauce", "grams": 5, "kcal": 3, "protein_g": 0.4, "carbs_g": 0.3, "fat_g": 0, "numbers_from": "estimate"] as JSON,
            ["name": "Dark soy sauce", "grams": 2, "kcal": 1, "protein_g": 0.1, "carbs_g": 0.1, "fat_g": 0, "numbers_from": "estimate"] as JSON,
            ["name": "Oyster sauce", "grams": 5, "kcal": 25, "protein_g": 0.4, "carbs_g": 6.2, "fat_g": 0.5, "numbers_from": "estimate"] as JSON,
            ["name": "Brown sugar", "grams": 3, "kcal": 25, "protein_g": 0, "carbs_g": 6.2, "fat_g": 0, "numbers_from": "estimate"] as JSON,
            ["name": "Sesame oil", "grams": 1, "kcal": 17, "protein_g": 0, "carbs_g": 0, "fat_g": 1.9, "numbers_from": "estimate"] as JSON,
        ] as [Any]]
        let out = await replay(wrong, said: "Raw", earlier: [first])
        for p in list(out["parts"]) { XCTAssertTrue(Assistant.physical(p), "\(str(p["name"])): \(num(p["kcal"]) ?? 0) kcal for \(num(p["grams"]) ?? 0) g") }
        XCTAssertEqual(kcal(out), 161, accuracy: 12)
    }

    /// A share by cooked weight comes back as each raw part at that share (46% of the batch: 138 g of raw mince), and
    /// the checks after leave it there: it isn't pulled back to a third of the raw weights.
    func testACookedShareOfTheBatchHolds() async {
        offline()
        let first = await replay(mix(1), said: "Lean beef in image - 300g 15g soy sauce 6g dark soy sauce 15g oyster sauce 10g brown sugar 2g sesame oil", photos: true)
        let out = await replay(mix(117.0 / 255), said: "cooked, 255g", earlier: [first])
        XCTAssertEqual(kcal(out), 479 * 117.0 / 255, accuracy: 12)
        let haiku = await replay(mix(117.0 / 255, mince: "Beef mince, extra lean, raw", from: "brand"), said: "cooked, 255g", earlier: [first])
        XCTAssertEqual(kcal(haiku), 479 * 117.0 / 255, accuracy: 15)
    }

    // MARK: the 8 Dec read-through of the checks

    /// A card set to 66% and then asked for in full: the full grams stand. With no percentage on the card, the weights
    /// they set are still held.
    func testTheFullOneComesBackAfterAPercentage() {
        var before = mix(0.66)
        before["parts"] = list(before["parts"]).map { p -> JSON in var x = p; x["locked"] = true; return x }
        before["pctBase"] = 348.0; before["portion_g"] = 348 * 0.66
        let full = Assistant.held(mix(1), before: before, said: "Give me the full original one").estimate
        XCTAssertEqual(grams(full), 348, accuracy: 2)
        before["pctBase"] = 348 * 0.66
        let kept = Assistant.held(mix(1), before: before, said: "Give me the full original one").estimate
        XCTAssertEqual(grams(kept), 348 * 0.66, accuracy: 2)
    }

    /// Numbers they gave earlier in the chat are still theirs when a later message only says how much; a label typed
    /// out with its figures is a label without a photo.
    func testTheirNumbersFromEarlierInTheChatStayTheirs() {
        func from(_ e: JSON) -> String { str(list(e["parts"]).first?["numbers_from"]) }
        let chicken: JSON = ["parts": [["name": "Chicken breast, boiled", "grams": 200, "numbers_from": "them"] as JSON]]
        XCTAssertEqual(from(Assistant.tidied(chicken, said: "I'm having 200 g for lunch", photos: false, chat: ["918 g chicken breast, boiled, now 553 g"])), "them")
        XCTAssertEqual(from(Assistant.tidied(chicken, said: "I'm having 200 g for lunch", photos: false)), "estimate")
        let typed: JSON = ["parts": [["name": "Roast chicken", "grams": 150, "numbers_from": "label"] as JSON]]
        XCTAssertEqual(from(Assistant.tidied(typed, said: "The packet says 163 kcal and 28 g protein per 100 g, I had 150 g", photos: false)), "label")
    }

    /// One name for one food, and numbers that only just could be true.
    func testNamesAndSmallPartsAreToldApart() {
        XCTAssertTrue(Assistant.sameNamed("Soy sauce", "Dark soy sauce"))
        XCTAssertFalse(Assistant.sameNamed("Soy sauce", "Oyster sauce"))
        XCTAssertFalse(Assistant.sameNamed("Sesame oil", "Sesame seeds"))
        XCTAssertFalse(Assistant.believable(["name": "Oyster sauce", "grams": 5, "kcal": 25, "protein_g": 0.3, "carbs_g": 5.5, "fat_g": 0]))
        XCTAssertTrue(Assistant.believable(["name": "Oyster sauce", "grams": 15, "kcal": 17, "protein_g": 0.4, "carbs_g": 3.2, "fat_g": 0.2]))
        XCTAssertTrue(Sanity.prefersDatabase(884, aiKcal: 45, grams: 10, name: "Olive oil"))
        XCTAssertEqual(Assistant.gramsSaid(2.5), "2.5")
        XCTAssertEqual(Assistant.gramsSaid(150.4), "150")
    }

    /// A plate they put on the scale is never swapped for a shop's serve weights.
    func testAWeighedPlateIsntSentToTheShop() async {
        var plate = dinner()
        plate["shop"] = "Nando's"; plate["shop_items"] = "Chicken, rice and broccoli x1"; plate["weighedTotal"] = 520.0
        let shop = await Assistant.fromShop(plate)
        XCTAssertNil(shop)
    }

    /// A weight they typed for one part isn't shared out again when the plate's total comes from the scale.
    func testATypedPartKeepsItsWeightOnAWeighedPlate() {
        var plate = dinner(150, 200, 150)
        var parts = list(plate["parts"])
        parts[0]["locked"] = true
        plate["parts"] = parts
        let out = Assistant.totalled(plate, 520, from: "typed")
        XCTAssertEqual(num(list(out["parts"])[0]["grams"]) ?? 0, 150, accuracy: 0.5)
        XCTAssertEqual(grams(out), 520, accuracy: 3)
    }

    /// Their own numbers for a sauce carry to the next amount of it, though it has no protein to be told by.
    func testTheirOwnDressingKeepsItsNumbers() {
        let first: JSON = ["parts": [["name": "Dressing", "grams": 20, "kcal": 62, "protein_g": 0, "carbs_g": 2, "fat_g": 6, "numbers_from": "them", "src": "them"] as JSON]]
        let next: JSON = ["parts": [["name": "Dressing", "grams": 15, "kcal": 68, "protein_g": 0.2, "carbs_g": 1, "fat_g": 7, "src": "afcd"] as JSON]]
        let out = Assistant.steady(next, earlier: [first])
        XCTAssertEqual(num(list(out["parts"])[0]["kcal"]) ?? 0, 47, accuracy: 1)
    }

    // Cards from the chats people shared (the 8 Dec audit of chat_shares), as the AI gave them.

    /// "Yes 358g", after a batch weighed raw (1013 g) and cooked (815 g) earlier in the chat: the share worked out from
    /// their weights stays theirs. It was put down as a guess and given the table's baked chicken, 445 kcal made 544.
    func testAShareOfTheirBatchKeepsItsNumbers() async {
        offline()
        let share: JSON = ["name": "Chicken breast", "parts": [
            part("Chicken breast, cooked with marinade, from the 815 g batch", 358, 445, 100, 1, 4, from: "them")] as [Any]]
        let chat = ["1013g raw chicken breast and 22g of this sauce. Will cook for 35 mins, let you know the weight after",
                    "How many cals for 100g protein?", "Final weight 815g"]
        let out = await replay(share, said: "Yes 358g", chat: chat)
        XCTAssertEqual(kcal(out), 445, accuracy: 2)
        XCTAssertEqual(grams(out), 358, accuracy: 1)
    }

    /// "Had 121g cooked", the third share of 654 g raw that cooked to 499 g: marked an estimate and tagged raw, so the
    /// table made 155 kcal 191 and it was warned about as raw chicken (16 Dec).
    func testAThirdShareOfTheirBatchIsStillTheirs() async {
        offline()
        let was: [JSON] = [["parts": [part("Chicken breast, pan fried, no oil", 135, 173, 40, 0, 1.3, from: "them")] as [Any]],
                           ["parts": [part("Chicken breast, pan fried, no oil", 99, 127, 29.2, 0, 0.9, from: "them")] as [Any]]]
        var p = part("Chicken breast, pan fried, no oil, from the 654 g batch", 121, 155, 36, 0, 1.4)
        p["tags"] = "raw"
        let out = await replay(["name": "Chicken breast", "kcal_total": 155, "parts": [p] as [Any]], said: "Had 121g  cooked",
                               before: was[1], earlier: was, chat: ["Yea think it was 654g then", "Had 135g cooked", "And another 99g cooked"])
        XCTAssertEqual(kcal(out), 155, accuracy: 2)
        XCTAssertEqual(str(list(out["parts"])[0]["src"]), "them")
        XCTAssertTrue((out["flags"] as? [String] ?? []).isEmpty, "no warning on their own cooked chicken")

        // other chicken, at other numbers, is still the table's to check
        let other: JSON = ["parts": [part("Chicken breast, grilled", 120, 198, 37, 0, 4)] as [Any]]
        XCTAssertEqual(str(list(Assistant.stillTheirs(other, earlier: was)["parts"])[0]["numbers_from"]), "estimate")
    }

    /// The first share of a batch weighed raw and cooked, marked an estimate: known by its numbers, so it stays theirs.
    func testAFirstShareOfAWeighedBatchIsTheirs() {
        var p = part("Chicken breast, pan fried, no oil", 135, 173, 40, 0, 1.4)
        p["tags"] = "cooked, fried, plain"
        XCTAssertEqual(Assistant.gramsGiven("654 g raw, now 499g. Had 135 grams"), [654, 499, 135])
        XCTAssertTrue(Assistant.batchShare(p, weights: [499, 654, 135], region: .au))
        XCTAssertFalse(Assistant.batchShare(p, weights: [499, 135], region: .au), "no raw weight given")
        // worked out from the cooked table instead: an estimate, still checked
        var table = part("Chicken breast, pan fried, no oil", 135, 213, 46.6, 0.9, 2.4)
        table["tags"] = "cooked, fried"
        XCTAssertFalse(Assistant.batchShare(table, weights: [499, 654, 135], region: .au))
        // all of it, as the thigh boiled down to 158 g
        var thigh = part("Chicken thigh, boiled", 158, 229, 42, 0, 6.6)
        thigh["tags"] = "boiled, skin off"
        XCTAssertTrue(Assistant.batchShare(thigh, weights: [220, 158], region: .au))
    }

    /// Every raw meat the assistant is given is in its country's table, raw, with numbers raw meat can have.
    func testRawMeatsAreInEachTable() {
        for region in [Region.au, .uk, .us] {
            let line = FoodTable.rawMeatLine(region), want = FoodTable.rawMeats[region] ?? []
            XCTAssertFalse(want.isEmpty)
            XCTAssertEqual(line.components(separatedBy: "; ").count, want.count, "an entry is missing from the table: \(line)")
            for m in want { XCTAssertTrue(m.entry.lowercased().contains("raw"), m.entry) }
        }
        XCTAssertTrue(FoodTable.rawMeatLine(.au).hasPrefix("chicken breast 98 kcal P22.5 F0.8"), FoodTable.rawMeatLine(.au))
        XCTAssertTrue(FoodTable.rawMeatLine(.us).hasPrefix("chicken breast 120 kcal P22.5 F2.6"), FoodTable.rawMeatLine(.us))
    }

    /// Fried chicken tagged raw is held to cooked chicken, and the table's own 34.5 g protein isn't warned about.
    func testFriedChickenIsntHeldToRaw() {
        var p = part("Chicken breast, pan fried, no oil", 121, 191, 41.7, 0.8, 2.2)
        p["tags"] = "raw"
        XCTAssertEqual(Assistant.cooking(p), true)
        XCTAssertFalse(Assistant.wrongFor(p))
        p["name"] = "Chicken breast, cooked, from 189 g raw"
        XCTAssertEqual(Assistant.cooking(p), false, "named from its raw weight: the tag stands")
    }

    /// "Pos 527g" with the pack's label in the photo: 527 g stays 527 g. The shop step made it the 500 g pack (859 kcal
    /// made 815).
    func testAWeightOffTheirLabelIsntThePack() async {
        offline()
        let mince: JSON = ["name": "Lean pork mince", "parts": [part("Lean pork mince, raw", 527, 859, 97, 9, 48.5, from: "label")] as [Any]]
        var out = await replay(mince, said: "Pos 527g", photos: true)
        XCTAssertEqual(grams(out), 527, accuracy: 1)
        XCTAssertEqual(kcal(out), 859, accuracy: 2)
        out["shop"] = "Aldi"; out["shop_items"] = "Ironbark lean pork mince x1"
        let shop = await Assistant.fromShop(out)
        XCTAssertNil(shop)
    }

    /// "150ml of champagne" is champagne, not the table's "Champagne punch" (105 kcal made 180, with 17 g of carbs).
    func testChampagneIsntThePunch() async {
        offline()
        let glass: JSON = ["name": "Champagne", "parts": [part("Champagne, 150 ml", 150, 105, 0.1, 1.8, 0)] as [Any]]
        let out = await replay(glass, said: "150ml of champagne")
        XCTAssertEqual(kcal(out), 110, accuracy: 15)
        XCTAssertLessThan(num(list(out["parts"])[0]["carbs_g"]) ?? 0, 6)
        XCTAssertNil(FoodTable.dishes.best("Champagne, 150 ml", tags: []).flatMap { $0.name.lowercased().contains("punch") ? $0 : nil })
    }
}
