import XCTest
@testable import CheatDays

/// A check never moves a part a long way from the estimate unnoticed (15 Dec: 10 g of rice vinegar, 2 kcal, took the
/// owner's "Sea Salt & Balsamic Vinegar Flavoured Rice Cakes" label and became 40 kcal; the card read 215 for 177).
final class FarCheckTests: XCTestCase {
    private func part(_ name: String, _ g: Double, _ kcal: Double, p: Double = 0, c: Double = 0, f: Double = 0, src: String = "ai", from: String = "estimate") -> JSON {
        ["name": name, "grams": g, "kcal": kcal, "protein_g": p, "carbs_g": c, "fat_g": f, "src": src, "numbers_from": from]
    }

    func testOwnFoodMustBeAboutAsDense() {
        XCTAssertFalse(Assistant.nearOwn(400, part("Rice vinegar", 10, 2, c: 0.5)))          // the rice cakes
        XCTAssertTrue(Assistant.nearOwn(193, part("Mayonnaise", 15, 47, f: 5)))               // their light mayo, 29 for 47
        XCTAssertTrue(Assistant.nearOwn(106, part("Ice cream", 100, 195, c: 22, f: 11)))      // Kenny's, 106 for 195
        XCTAssertTrue(Assistant.nearOwn(400, part("Mystery", 10, 0)))                         // nothing to compare with
    }

    func testFarCheckIsNotBelieved() {
        let vinegar = part("Rice vinegar", 10, 2, c: 0.5)
        XCTAssertTrue(Assistant.tooFar(part("Rice vinegar", 10, 40, p: 0.8, c: 7.1, f: 0.8, src: "label"), from: vinegar))
        XCTAssertTrue(Assistant.tooFar(part("Soft drink, diet lemon", 375, 184, c: 46, src: "afcd"), from: part("Soft drink, diet lemon", 375, 8, c: 1)))
        // down as well as up: a cream sauce counted as skim milk
        XCTAssertTrue(Assistant.tooFar(part("Cream sauce", 100, 35, src: "usda"), from: part("Cream sauce", 100, 180, p: 2, c: 5, f: 16)))
    }

    func testOrdinaryCorrectionsStand() {
        // a spoonful the AI had low: the table's (8 Dec)
        XCTAssertFalse(Assistant.tooFar(part("Olive oil", 10, 88, f: 10, src: "afcd"), from: part("Olive oil", 10, 45, f: 5)))
        // far in ratio but a handful of calories: vinegar on the balsamic entry
        XCTAssertFalse(Assistant.tooFar(part("Rice vinegar", 10, 9, c: 1.7, src: "afcd"), from: part("Rice vinegar", 10, 2, c: 0.5)))
        // AI numbers that can't be true say nothing: 5 g of oyster sauce at 25 kcal and 6 g carbs
        XCTAssertFalse(Assistant.tooFar(part("Oyster sauce", 5, 5, c: 1, src: "afcd"), from: part("Oyster sauce", 5, 25, c: 6)))
        // the same food, checked: chicken thigh 318 to 286
        XCTAssertFalse(Assistant.tooFar(part("Chicken thigh, raw", 275, 286, p: 52.5, f: 8.2, src: "reference"), from: part("Chicken thigh, raw", 275, 318, p: 54, f: 11.3)))
    }

    /// Far apart: what the food usually has, found online, decides between the two.
    func testOnlineSettlesIt() {
        func found(_ kcal: Double, p: Double = 0, c: Double = 0, f: Double = 0) -> JSON { ["found": true, "serving_g": 100.0, "kcal": kcal, "protein_g": p, "carbs_g": c, "fat_g": f, "source": "USDA"] }
        let vinegar = part("Rice vinegar", 10, 2, c: 0.5)
        var cakes = part("Rice vinegar", 10, 40, p: 0.8, c: 7.1, f: 0.8, src: "label"); cakes["match"] = "Sea Salt & Balsamic Vinegar Flavoured Rice Cakes"
        // rice vinegar is about 18 kcal per 100 g: the estimate stands
        let a = Assistant.settle(vinegar, cakes, online: found(18, c: 0.4))
        XCTAssertEqual(num(a.part["kcal"]), 2); XCTAssertEqual(str(a.part["src"]), "ai"); XCTAssertTrue(a.note.contains("another food"))
        // the estimate was the one that was out: a diet drink the AI had as sugared, the entry right
        let cola = part("Cola, no sugar", 375, 150, c: 37), diet = part("Cola, no sugar", 375, 2, src: "afcd")
        XCTAssertFalse(Assistant.tooFar(diet, from: part("Cola, no sugar", 375, 8)))   // a few calories apart is not far
        let b = Assistant.settle(cola, diet, online: found(0.4))
        XCTAssertEqual(num(b.part["kcal"]), 2); XCTAssertEqual(str(b.part["src"]), "afcd"); XCTAssertEqual(b.note, "")
        // neither fits: the online numbers are used
        let c = Assistant.settle(part("Tahini", 20, 20, f: 2), part("Tahini", 20, 12, src: "usda"), online: found(595, p: 17, c: 21, f: 54))
        XCTAssertEqual(num(c.part["kcal"]), 119); XCTAssertEqual(str(c.part["src"]), "web")
        // nothing found, or numbers that can't be true: the estimate, flagged
        let d = Assistant.settle(vinegar, cakes, online: nil)
        XCTAssertEqual(num(d.part["kcal"]), 2); XCTAssertEqual(d.part["flagged"] as? Bool, true)
        let e = Assistant.settle(vinegar, cakes, online: found(1200))
        XCTAssertEqual(num(e.part["kcal"]), 2); XCTAssertEqual(e.part["flagged"] as? Bool, true)
    }

    func testTheirOwnNumbersAlwaysStand() {
        let guess = part("Protein bar", 60, 90, p: 5, c: 10, f: 3)
        XCTAssertFalse(Assistant.tooFar(part("Protein bar", 60, 290, p: 20, c: 25, f: 9, src: "label", from: "label"), from: guess))
        XCTAssertFalse(Assistant.tooFar(part("Protein bar", 60, 290, src: "them", from: "them"), from: guess))
        XCTAssertFalse(Assistant.tooFar(part("Protein bar", 60, 290, src: "web", from: "brand"), from: guess))
    }
}
