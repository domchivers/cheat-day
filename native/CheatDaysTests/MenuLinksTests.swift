import XCTest
@testable import CheatDays

/// Ordering from a pasted link (2 Jan, MenuLinks.swift): reading the link, our own numbers on its dishes, one pick of two places.
final class MenuLinksTests: XCTestCase {
    private let shared = "Almost 2k kcal left. Check out RIA Ayam Penyet on DoorDash! https://www.doordash.com/store/1076445?utm_source=share&user=abc Or Lanzhou lamian?"

    private func dish(_ n: String, _ k: Double, _ p: Double, _ tier: String = "served", price: String = "", kind: String = "main") -> JSON {
        ["name": n, "kind": kind, "published": tier, "kj": 0, "kcal": k, "protein_g": p, "carbs_g": 60, "fat_g": 25, "price": price]
    }
    private func place(_ n: String) -> Takeaway.Place {
        Takeaway.Place(name: n, area: "", link: Takeaway.Link(url: "https://www.doordash.com/store/" + String(n.count), name: n, site: "DoorDash"))
    }

    func testASharedLinkIsItsPlace() {
        let l: [Takeaway.Link] = Takeaway.links(in: shared)
        XCTAssertEqual(l, [Takeaway.Link(url: "https://www.doordash.com/store/1076445", name: "RIA Ayam Penyet", site: "DoorDash")], "the tracking taken off")
        XCTAssertEqual(Takeaway.withoutLinks(shared), "Almost 2k kcal left. Or Lanzhou lamian?")
        XCTAssertEqual(Takeaway.withoutLinks(shared, named: true), "Almost 2k kcal left. RIA Ayam Penyet (a link to its DoorDash page) Or Lanzhou lamian?")
    }

    func testTwoLinksAndANameInTwoScripts() {
        let t = "Check out RIA Ayam Penyet on DoorDash! https://www.doordash.com/store/1076445\nCheck out Biang! Biang! Swanston Street \u{53E4}\u{57CE}\u{79E6}\u{5473} on DoorDash! https://www.doordash.com/store/30827925"
        XCTAssertEqual(Takeaway.links(in: t).map { (l: Takeaway.Link) -> String in l.name }, ["RIA Ayam Penyet", "Biang! Biang! Swanston Street"])
        XCTAssertEqual(Takeaway.withoutLinks(t), "")
    }

    func testAnAddressAloneAndOtherSites() {
        XCTAssertEqual(Takeaway.links(in: "https://www.doordash.com/store/biang-biang-melbourne-30827925/").first?.name, "Biang Biang Melbourne")
        XCTAssertEqual(Takeaway.links(in: "https://www.doordash.com/store/30827925").first?.name, "")
        XCTAssertEqual(Takeaway.links(in: "make this https://www.example.com/recipes/curry").first?.site, "", "not a delivery app's")
        XCTAssertTrue(Takeaway.links(in: "had 2 eggs and toast").isEmpty)
        XCTAssertEqual(Takeaway.withoutLinks("had 2 eggs and toast"), "had 2 eggs and toast")
    }

    func testOnePlaceWrittenTwoWays() {
        XCTAssertTrue(Takeaway.sameName("biang biang", "Biang! Biang! Swanston Street"))
        XCTAssertFalse(Takeaway.sameName("RIA Ayam Penyet", "Biang! Biang!"))
        XCTAssertFalse(Takeaway.sameName("", ""))
        let turns = [Assistant.Turn(me: true, text: shared)]
        XCTAssertEqual(Takeaway.linked("ria", in: turns)?.url, "https://www.doordash.com/store/1076445")
        XCTAssertNil(Takeaway.linked("Gami", in: turns))
        let both: [Takeaway.Place] = Takeaway.places(["RIA Ayam Penyet", "Lanzhou lamian"], links: Takeaway.links(in: shared), turns: turns, area: "Melbourne")
        XCTAssertEqual(both.map { (p: Takeaway.Place) -> String in p.name }, ["RIA Ayam Penyet", "Lanzhou lamian"], "the linked one once")
        XCTAssertNil(both[1].link)
    }

    func testAPriceOnlyFromWhereTheyOrder() {
        XCTAssertEqual(Takeaway.priceShown("A$23.80", on: "DoorDash", link: "DoorDash"), "A$23.80")
        XCTAssertEqual(Takeaway.priceShown("$16.50", on: "Uber Eats", link: "DoorDash"), "Price on DoorDash")
        XCTAssertEqual(Takeaway.priceShown("", on: "DoorDash", link: "DoorDash"), "Price on DoorDash")
        let a: [Takeaway.Item] = Takeaway.items(["items": [dish("A", 500, 40, price: "A$23.80"), dish("B", 500, 40, price: "A$17.50"), dish("C", 500, 40, price: "Price on DoorDash")]])
        XCTAssertEqual(Takeaway.total(Takeaway.Combo(dishes: [(a[0], 1), (a[1], 1)])), "A$41.30")
        XCTAssertEqual(Takeaway.total(Takeaway.Combo(dishes: [(a[0], 1), (a[2], 1)])), "", "never part of a price")
    }

    func testOurNumbersOnADishWeKnow() throws {
        let at: Int = try XCTUnwrap(ServedDishes.all.firstIndex { (d: ServedDishes.Dish) -> Bool in d.name == "Biang biang noodles, spicy beef" })
        let menu: JSON = ["items": [dish("BiangBiang Noodle with Spicy Beef", 850, 35, "none"), dish("Burger", 600, 30, "full")]]
        let out: [Takeaway.Item] = Takeaway.items(Takeaway.withKnown(menu, matches: [(0, at, 1), (1, at, 1), (9, at, 1)], dishes: ServedDishes.all))
        let d = ServedDishes.all[at]
        XCTAssertEqual(out[0].tier, "served")
        XCTAssertEqual(out[0].kcal, Double(d.kcal)); XCTAssertEqual(out[0].p, Double(d.protein))
        XCTAssertEqual(4 * out[0].p + 4 * out[0].c + 9 * out[0].f, out[0].kcal, accuracy: 1)
        XCTAssertEqual(out[1].tier, "full", "a place's own numbers are never touched")
        XCTAssertEqual(out[1].kcal, 600)
        let card: JSON = Takeaway.json(Takeaway.Combo(dishes: [(out[0], 1)]), note: "", restaurant: "Biang! Biang!", kcal: 1900)
        XCTAssertEqual(card["warn"] as? Bool, true)
        XCTAssertNil(card["kcalLo"])
        XCTAssertTrue(str(card["source"]).contains("doesn't publish calories"), str(card["source"]))
    }

    func testOnePickOfTwoPlaces() {
        let yard: JSON = ["opened": true, "items": [dish("Spicy Beef Noodles", 1010, 58, price: "A$23.80"), dish("Sliced Beef", 560, 51, price: "A$16.80")]]
        let corner: JSON = ["opened": true, "items": [dish("Grilled Chicken", 700, 53), dish("Chicken Satay", 530, 41)]]
        let r: JSON = Takeaway.compared([(place("Satay Corner"), corner), (place("Noodle Yard"), yard)], kcal: 1900, protein: 140, meal: "Dinner")
        let ps: [JSON] = list(dict(r["places"])["places"])
        XCTAssertEqual(str(r["kind"]), "places")
        XCTAssertEqual(ps.map { (p: JSON) -> String in str(p["name"]) }, ["Noodle Yard", "Satay Corner"])
        XCTAssertEqual(ps[0]["pick"] as? Bool, true); XCTAssertEqual(ps[1]["pick"] as? Bool, false)
        XCTAssertEqual(num(ps[0]["kcal"]), 1570); XCTAssertEqual(num(ps[0]["protein_g"]), 109)
        XCTAssertEqual(str(ps[0]["foot"]), "A$40.60 \u{00B7} leaves 330 kcal")
        XCTAssertEqual(str(ps[1]["foot"]), "Leaves 670 kcal")
        XCTAssertTrue(str(r["reply"]).contains("closer to 140 g"), str(r["reply"]))
        XCTAssertTrue(str(r["reply"]).contains("Go Satay Corner if you want something lighter"), str(r["reply"]))
        XCTAssertNotNil(Takeaway.asLink(ps[0]), "a tap opens the same menu")
    }

    func testAMenuThatCouldntBeReadIsSaid() {
        let yard: JSON = ["opened": true, "items": [dish("Spicy Beef Noodles", 1010, 58)]]
        let one: JSON = Takeaway.compared([(place("Noodle Yard"), yard), (place("Satay Corner"), nil)], kcal: 1900, protein: 140, meal: "Dinner")
        XCTAssertTrue(str(one["reply"]).contains("couldn't read Satay Corner's menu"), str(one["reply"]))
        let none: JSON = Takeaway.compared([(place("Noodle Yard"), nil), (place("Satay Corner"), nil)], kcal: 1900, protein: 140, meal: "Dinner")
        XCTAssertEqual(none["menuMissing"] as? Bool, true)
    }

    func testWhatItHasAndATap() throws {
        let menu: JSON = ["opened": true, "items": [dish("Spicy Beef Noodles", 1010, 58), dish("Stewed Pork Noodles", 1010, 39), dish("Sliced Beef", 560, 51)]]
        let its: [Takeaway.Item] = Takeaway.items(menu)
        let r: JSON = Takeaway.listed([its[1], its[0]], with: [its[2]], asked: "noodles", missingWith: [], place: place("Noodle Yard"), restaurant: "Noodle Yard", kcal: 1900, protein: 140, meal: "Dinner")
        let op: JSON = dict(r["options"]), rows: [JSON] = list(op["items"])
        XCTAssertEqual(rows.map { (x: JSON) -> String in str(x["name"]) }, ["Spicy Beef Noodles", "Stewed Pork Noodles"], "most protein first")
        XCTAssertEqual(num(rows[0]["kcal"]), 1570, "with the sliced beef in it")
        XCTAssertTrue(str(r["reply"]).contains("include the Sliced Beef"), str(r["reply"]))
        let o: JSON = try XCTUnwrap(Takeaway.ordered("spicy beef noodles", from: op, menu: menu, meal: "Dinner"))
        let c: JSON = try XCTUnwrap(list(dict(o["takeaway"])["combos"]).first)
        XCTAssertEqual(num(c["kcal"]), 1570); XCTAssertEqual(list(c["lines"]).count, 2)
        XCTAssertFalse(str(dict(o["takeaway"])["link"]).isEmpty)
        XCTAssertNil(Takeaway.ordered("Pizza", from: op, menu: menu, meal: "Dinner"))
    }

    func testAMissingDishAsksForAScreenshot() {
        let r: JSON = Takeaway.unseen("the cumin beef bun", partial: true, site: "DoorDash", restaurant: "Noodle Yard")
        XCTAssertEqual(r["menuMissing"] as? Bool, true)
        XCTAssertEqual(str(r["reply"]), "I can't see the cumin beef bun. DoorDash only showed me part of the menu, so it may still be there. Send a screenshot and I'll work from that.")
    }
}
