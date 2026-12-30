import XCTest
@testable import CheatDays

/// A pack scanned into the chat (16 Dec): it goes with the message, and its part is always at its own numbers.
final class ChatScanTests: XCTestCase {
    private let yogurt: JSON = ["source": "barcode", "name": "Greek Yogurt Plain", "brand": "Chobani, Chobani Pty", "unit": "g", "kcalPer100": 56,
                                "p100": 10, "c100": 3.9, "f100": 0.2, "servingSize": 170]
    private let pasta: JSON = ["source": "barcode", "name": "Penne Rigate", "brand": "Barilla", "unit": "g", "kcalPer100": 359, "p100": 13, "c100": 71, "f100": 2]

    private func part(_ name: String, _ g: Double, _ k: Double, p: Double = 0, from: String = "label", tags: String = "") -> JSON {
        ["name": name, "grams": g, "kcal": k, "protein_g": p, "carbs_g": 0, "fat_g": 0, "numbers_from": from, "tags": tags]
    }

    func testNameAndLine() {
        XCTAssertEqual(ChatScan.name(yogurt), "Chobani Greek Yogurt Plain")
        XCTAssertEqual(ChatScan.name(["name": "Chobani Fit", "brand": "Chobani"]), "Chobani Fit")
        XCTAssertEqual(ChatScan.line(yogurt), "per 100 g · 56 kcal · P 10 · C 3.9 · F 0.2")
    }

    func testThePacksPartIsAtItsOwnNumbers() {
        // whatever the AI made of it, and however it spelled it
        for name in ["Chobani Greek Yogurt Plain", "Chobani Greek yoghurt, plain", "Greek yoghurt"] {
            let x = ChatScan.counted(part(name, 170, 120, p: 9), [yogurt])
            XCTAssertEqual(num(x["kcal"]), 95, name)
            XCTAssertEqual(num(x["protein_g"]) ?? 0, 17, accuracy: 0.01, name)
            XCTAssertEqual(str(x["numbers_from"]), "label", name)
        }
        // the berries with it are left alone
        let berries = ChatScan.counted(part("Mixed berries", 80, 38, from: "estimate"), [yogurt])
        XCTAssertEqual(num(berries["kcal"]), 38); XCTAssertNil(berries["scanned"])
        // and so is a food that only shares a word with the pack
        XCTAssertNil(ChatScan.counted(part("Yogurt dressing", 20, 60, from: "estimate"), [yogurt])["scanned"])
    }

    func testTwoPacksAreToldApart() {
        let vanilla: JSON = ["name": "Greek Yogurt Vanilla", "brand": "Chobani", "kcalPer100": 92, "p100": 8, "c100": 12, "f100": 0.2]
        XCTAssertEqual(num(ChatScan.counted(part("Chobani Greek Yogurt Vanilla", 100, 60), [yogurt, vanilla])["kcal"]), 92)
        XCTAssertEqual(num(ChatScan.counted(part("Chobani Greek yogurt", 100, 90), [yogurt, vanilla])["kcal"]), 92)
        XCTAssertEqual(num(ChatScan.counted(part("Chobani Greek yogurt", 100, 58), [yogurt, vanilla])["kcal"]), 56)
    }

    func testCookedPastaKeepsTheWorking() {
        // 100 g dry, 240 g cooked: never 240 g at the dry pasta's 359
        let x = ChatScan.counted(part("Barilla Penne Rigate, cooked", 240, 359, p: 13, tags: "cooked"), [pasta])
        XCTAssertEqual(num(x["kcal"]), 359)
        XCTAssertEqual(str(x["numbers_from"]), "label")
    }

    func testTheirOwnNumbersBeatThePacks() {
        let x = ChatScan.counted(part("Chobani Greek Yogurt Plain", 100, 65, p: 9, from: "them"), [yogurt])
        XCTAssertEqual(num(x["kcal"]), 65); XCTAssertEqual(str(x["numbers_from"]), "them")
        // the same when the AI calls it the label's: the figure is one they typed
        let a: JSON = ["kind": "estimate", "estimate": ["parts": [part("Chobani Greek Yogurt Plain", 170, 110.5, p: 15.3)]] as JSON]
        func kcal(_ said: String) -> Double? { num(list(dict(ChatScan.counted(answer: a, [yogurt], said: [said])["estimate"])["parts"]).first?["kcal"]) }
        XCTAssertEqual(kcal("the pack actually says 65 kcal per 100 g, not 56"), 110.5)
        XCTAssertEqual(kcal("170 g of this"), 95)
    }

    @MainActor func testThePackStaysFromItsLabelThroughTheChecks() async {
        let was = (Assistant.ownFoods, Assistant.findLabel, Assistant.findFoods)
        defer { (Assistant.ownFoods, Assistant.findLabel, Assistant.findFoods) = was }
        Assistant.ownFoods = false; Assistant.findLabel = { _ in nil }; Assistant.findFoods = { _ in nil }
        let a: JSON = ["kind": "estimate", "reply": "", "estimate": ["name": "Yogurt and berries", "portion_g": 250, "unit": "g", "notes": "",
            "parts": [part("Chobani Greek Yogurt Plain", 170, 100, p: 15, from: "estimate"), part("Mixed berries", 80, 38, from: "estimate")]] as JSON]
        let e = dict(ChatScan.counted(answer: a, [yogurt])["estimate"])
        // no photo and no word "label" in the message: still the label's
        let shown = Assistant.shown(e, said: "80 g mixed berries with 170 g of this", photos: false, before: nil).estimate
        let parts = list(await Assistant.checkedCard(shown, before: nil, earlier: [])["parts"])
        XCTAssertEqual(num(parts[0]["kcal"]), 95)
        XCTAssertEqual(str(parts[0]["src"]), "label")
    }

    func testSentWithNoWords() throws {
        let r = try XCTUnwrap(ChatScan.card([yogurt]))
        let e = dict(r["estimate"])
        XCTAssertEqual(num(e["kcal_total"]), 95); XCTAssertEqual(num(e["portion_g"]), 170)
        XCTAssertTrue(str(r["reply"]).contains("170 g"))
        // no serving on the label: 100 g, and it says so
        let p = try XCTUnwrap(ChatScan.card([pasta]))
        XCTAssertEqual(num(dict(p["estimate"])["kcal_total"]), 359); XCTAssertTrue(str(p["reply"]).contains("100 g"))
        // only "120 kcal a serving", no weight: the assistant's to answer
        XCTAssertNil(ChatScan.card([["name": "Bar", "kcalPerServing": 120]]))
    }

    func testAChangeToACardNotAddedYetGoesOnTheCard() {
        let card: JSON = ["name": "Yogurt and berries", "portion_g": 250, "parts": [part("Chobani Greek Yogurt Plain", 170, 95, p: 17), part("Mixed berries", 80, 38, from: "estimate")]]
        let change: JSON = ["action": "update", "target": "Chobani Greek Yogurt Plain", "name": "Chobani Greek Yogurt Plain", "grams": 220, "kcal": 123, "protein_g": 22, "numbers_from": "label"]
        let a: JSON = ["kind": "edit", "reply": "Got it, 220 g. Tap Make these changes to update today's list.", "edit": ["actions": [change]] as JSON]
        let out = Assistant.onCard(a, card: card, added: false, today: ["Toast"])
        XCTAssertEqual(str(out["kind"]), "estimate")
        let parts = list(dict(out["estimate"])["parts"])
        XCTAssertEqual(parts.count, 2)
        XCTAssertEqual(num(parts[0]["grams"]), 220); XCTAssertEqual(num(parts[1]["kcal"]), 38)
        XCTAssertEqual(num(dict(out["estimate"])["portion_g"]), 300)
        XCTAssertEqual(str(out["reply"]), "Got it, 220 g. Tap Add to put it on.")
        // a different food, not a different amount: the part takes its new name and loses the old table match
        let thigh: JSON = ["name": "Chicken", "portion_g": 880, "parts": [["name": "Chicken thigh, raw, skinless", "usda_name": "Chicken, thigh, raw", "tags": "raw", "grams": 880, "kcal": 915, "numbers_from": "estimate"] as JSON]]
        let swap: JSON = ["action": "update", "target": "Chicken thigh, raw, skinless", "name": "Chicken breast, raw, skinless", "grams": 880, "kcal": 932, "protein_g": 198, "fat_g": 15]
        let b = list(dict(Assistant.onCard(["kind": "edit", "reply": "Switched to breast.", "edit": ["actions": [swap]] as JSON], card: thigh, added: false, today: [])["estimate"])["parts"])
        XCTAssertEqual(str(b.first?["name"]), "Chicken breast, raw, skinless"); XCTAssertEqual(str(b.first?["usda_name"]), ""); XCTAssertEqual(num(b.first?["kcal"]), 932)
        // added already, or on today's list: today's list is what changes
        XCTAssertEqual(str(Assistant.onCard(a, card: card, added: true, today: [])["kind"]), "edit")
        XCTAssertEqual(str(Assistant.onCard(a, card: card, added: false, today: ["Chobani Greek Yogurt Plain"])["kind"]), "edit")
    }

    func testAScanIsKeptWithItsChat() {
        let t = Assistant.Turn(me: true, text: "170 g of this", scans: [yogurt])
        let rec = Assistant.record(id: "c", turns: [t])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(rec))
        let back = Assistant.turns(from: rec)
        XCTAssertEqual(back.first?.scans.count, 1)
        XCTAssertTrue(ChatScan.said(back[0]).contains("per 100 g 56 kcal"))
    }

    func testEightPhotosGoWithAMeal() {
        let img = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { _ in }
        func me(_ n: Int) -> Assistant.Turn { Assistant.Turn(me: true, text: "x", images: Array(repeating: img, count: n)) }
        XCTAssertEqual(MealChat.photos([me(8)]).count, 8)
        XCTAssertEqual(MealChat.photos([me(3), me(3)]).count, 4)
    }
}
