import Foundation

/// Ordering from a pasted link (design/menu-link-mockup.html, OKd 2 Jan): "Check out Biang! Biang! on DoorDash!" and its
/// link is opened and the rest of that branch's menu looked up; two or three places are compared, with one pick; and what a
/// menu has of a kind of dish ("what are my noodle options?") is listed, not planned as the same order again. Dishes with no
/// published energy take their numbers from the app's own list of how dishes come (ServedDishes), said to be estimated.
/// The planner itself is Takeaway.swift.
extension Takeaway {
    // MARK: links

    /// A link in a message: its address with the tracking taken off, the place's name when the share text or the address has
    /// it, and the delivery app it's on ("" for any other website).
    struct Link: Hashable { var url: String; var name: String; var site: String }

    /// Delivery apps by their web address. order.online is DoorDash's own ordering page for a shop, drd.sh its short link.
    private static let hosts: [(String, String)] = [("doordash.com", "DoorDash"), ("drd.sh", "DoorDash"), ("ubereats.com", "Uber Eats"), ("menulog.com", "Menulog"),
                                                    ("just-eat.co.uk", "Just Eat"), ("deliveroo.co", "Deliveroo"), ("grubhub.com", "Grubhub")]

    static func site(_ host: String) -> String {
        let h: String = host.lowercased()
        return hosts.first { (x: (String, String)) -> Bool in h == x.0 || h.hasSuffix("." + x.0) || (x.0.hasSuffix(".co") && h.contains(x.0)) }?.1 ?? ""
    }

    private static func found(_ text: String) -> [(range: Range<String.Index>, url: URL)] {
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        let all = NSRange(text.startIndex..., in: text)
        return d.matches(in: text, range: all).compactMap { (m: NSTextCheckingResult) -> (range: Range<String.Index>, url: URL)? in
            guard let u = m.url, ["http", "https"].contains((u.scheme ?? "").lowercased()), u.host != nil, let r = Range(m.range, in: text) else { return nil }
            return (r, u)
        }
    }

    /// What a delivery app puts before the link when it's shared: "Check out RIA Ayam Penyet on DoorDash!".
    private static let sharing = #"check out\s+((?:(?!check out).)+?)\s+on\s+(door\s?dash|uber\s?eats|menulog|deliveroo|just eat|grubhub)\s*[!.:]*\s*$"#

    static func links(in text: String) -> [Link] {
        var out: [Link] = [], from = text.startIndex
        for f in found(text) {
            let before: String = String(text[from..<f.range.lowerBound])
            from = f.range.upperBound
            var c = URLComponents(url: f.url, resolvingAgainstBaseURL: false)
            c?.query = nil; c?.fragment = nil; c?.scheme = "https"
            guard let clean = c?.string else { continue }
            let on: String = site(f.url.host ?? "")
            var name = ""
            if let r = before.range(of: sharing, options: [.regularExpression, .caseInsensitive]) {
                let said: String = String(before[r])
                name = said.replacingOccurrences(of: sharing, with: "$1", options: [.regularExpression, .caseInsensitive])
            } else if !on.isEmpty { name = slug(f.url.path) }
            let l = Link(url: clean, name: plainName(name), site: on)
            if !out.contains(where: { (o: Link) -> Bool in o.url == l.url }) { out.append(l) }
        }
        return out
    }

    /// "/store/biang-biang-melbourne-30827925/" is "Biang Biang Melbourne"; nothing when it's only a number.
    private static func slug(_ path: String) -> String {
        let bits: [String] = path.split(separator: "/").map { String($0) }
        guard let at = bits.firstIndex(of: "store"), at + 1 < bits.count else { return "" }
        let raw: String = bits[at + 1].removingPercentEncoding ?? bits[at + 1]
        let ws: [String] = raw.split(separator: "-").map { String($0) }.filter { (w: String) -> Bool in w.range(of: #"^\d{4,}$"#, options: .regularExpression) == nil }
        return ws.map { (w: String) -> String in w.prefix(1).uppercased() + w.dropFirst() }.joined(separator: " ")
    }

    /// A name in two scripts keeps the one it starts with in the chat's language: "Biang! Biang! Swanston Street 古城秦味".
    static func plainName(_ s: String) -> String {
        let t: String = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.range(of: "[A-Za-z]{3}", options: .regularExpression) != nil else { return t }
        let cut: String = t.replacingOccurrences(of: #"[\p{Han}\p{Hangul}\p{Hiragana}\p{Katakana}\p{Thai}]+"#, with: "", options: .regularExpression)
        return cut.replacingOccurrences(of: #"\(\s*\)|\s{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The message with its links, and the share text before them, taken out; `named`: each link said as the place it is, for
    /// the router, which reads names and not addresses.
    static func withoutLinks(_ text: String, named: Bool = false) -> String {
        var out = "", from = text.startIndex
        for f in found(text) {
            var before: String = String(text[from..<f.range.lowerBound])
            from = f.range.upperBound
            let l: Link? = links(in: before + f.url.absoluteString).first
            before = before.replacingOccurrences(of: sharing, with: "", options: [.regularExpression, .caseInsensitive])
            out += before
            if named {
                let name: String = l?.name ?? "", on: String = l?.site ?? ""
                out += (name.isEmpty ? "this place" : name) + (on.isEmpty ? " (a link to a web page)" : " (a link to its \(on) page)")
            }
        }
        out += String(text[from...])
        return out.replacingOccurrences(of: #"[ \t]{2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Two ways of writing one place, whatever its punctuation: "Biang Biang" and "Biang! Biang! Swanston Street".
    static func sameName(_ a: String, _ b: String) -> Bool {
        func bare(_ s: String) -> String { String(s.lowercased().filter { (c: Character) -> Bool in c.isLetter || c.isNumber }) }
        let x: String = bare(a), y: String = bare(b)
        if x == y { return !x.isEmpty }
        return x.count > 2 && y.count > 2 && (x.hasPrefix(y) || y.hasPrefix(x))
    }

    /// The link this chat has for a place named again without it ("the sliced beef instead" at Biang! Biang!).
    static func linked(_ name: String, in turns: [Assistant.Turn]) -> Link? {
        for t in turns.reversed() {
            if t.me {
                if let l = links(in: t.text).first(where: { (l: Link) -> Bool in !l.site.isEmpty && sameName(l.name, name) }) { return l }
                continue
            }
            var cards: [JSON] = list((t.result?["places"] as? JSON)?["places"])
            if let ta = t.result?["takeaway"] as? JSON { cards.append(["name": str(ta["restaurant"]), "link": str(ta["link"])]) }
            if let op = t.result?["options"] as? JSON { cards.append(["name": str(op["restaurant"]), "link": str(op["link"])]) }
            if let c = cards.first(where: { (c: JSON) -> Bool in !str(c["link"]).isEmpty && sameName(str(c["name"]), name) }) { return asLink(c) }
        }
        return nil
    }

    static func asLink(_ c: JSON) -> Link? {
        let url: String = str(c["link"])
        guard !url.isEmpty else { return nil }
        return Link(url: url, name: str(c["name"]), site: site(URL(string: url)?.host ?? ""))
    }

    // MARK: asking

    private static let aText: JSON = ["type": "string"], aNumber: JSON = ["type": "number"], aFlag: JSON = ["type": "boolean"]

    static let talkSchema: JSON = ["type": "object", "required": ["kind", "places", "dishes", "with"], "properties": [
        "kind": ["type": "string", "enum": ["compare", "options", "none"]] as JSON, "places": ["type": "array", "items": aText] as JSON,
        "dishes": aText, "with": ["type": "array", "items": aText] as JSON] as JSON]

    /// Read beside the router, not in it, so the router's own readings stay as they were tested. Every prompt here is read
    /// from this file by tools/ai-test/menu-talk-check.js and menu-link-live.js.
    static func talkAsk(_ message: String, earlier: String) -> String {
        """
        A message to the assistant in a food diary app. Which is it?
        compare: they are deciding between two or more particular places to eat or order from (restaurants, takeaways, chains, each by its name or a link), and haven't settled on one: both in this message ("RIA or Lanzhou Lamian?", "Nando's or Guzman tonight?"), or another put beside the one already being looked at ("or here?" with a link, a link to a second place with nothing else said, "or Gami?", "would Nando's be better?").
        options: they want to see what one place's menu has of some kind of dish, or which of them is best, so they can choose: the place is the one being looked at in the conversation, or is named or linked now ("what are my noodle options?", "what soups do they have?", "doing the sliced beef, what are my options for noodles", "which curries does it have").
        none: anything else. Asking for an order to be picked ("what should I get?", "any other options?", "something else?", "what would you get"); moving on to another place instead of the last ("try Gami instead"); the first place they name or link; naming one dish ("the lamb one", "what about the cumin beef bun?"); two dishes at one place ("beef or chicken?"); kinds of food with no particular place ("Thai or Indian tonight?"); asking where to go; cooking at home; food they ate; numbers; and anything not about ordering.
        \(earlier.isEmpty ? "" : "The conversation so far:\n\(earlier)\n")Their message: "\(message)"
        places: for compare, every place they are deciding between, its name as written, with the one already being looked at when a new one is put beside it; else empty. dishes: for options, the kind of dish they want to see, in a few words ("noodles"); else empty. with: for options, dishes they have already settled on having with it ("sliced beef"); else empty.
        """
    }

    static let linkSchema: JSON = ["type": "object", "required": ["found", "opened", "partial", "restaurant", "source", "items", "tips"], "properties": [
        "found": aFlag, "opened": aFlag, "partial": aFlag, "restaurant": aText, "source": aText, "tips": ["type": "array", "items": aText] as JSON,
        "items": ["type": "array", "items": ["type": "object", "required": ["name", "kind", "published", "kj", "kcal", "protein_g", "carbs_g", "fat_g", "price", "price_site"], "properties": [
            "name": aText, "kind": ["type": "string", "enum": ["main", "side", "drink", "dessert"]] as JSON,
            "published": ["type": "string", "enum": ["full", "energy", "none"]] as JSON,
            "kj": aNumber, "kcal": aNumber, "protein_g": aNumber, "carbs_g": aNumber, "fat_g": aNumber, "price": aText, "price_site": aText] as JSON] as JSON] as JSON] as JSON]

    static func linkAsk(_ url: String, name: String, site: String, want: [String]) -> String {
        """
        Read the current menu of \(name.isEmpty ? "the restaurant" : name) from its \(site.isEmpty ? "web" : site) page: \(url)
        Open that page first with web_fetch. A delivery app's page often shows only a few featured dishes, so then find the rest of this same branch's menu: search the web for it, and open its own website, its order.online page or another delivery app's page for the same branch. List up to 40 of its dishes, mains first, then sides, each one once, as one serving as sold, named as the menu names it (with its size or pieces when it has them). Only dishes you read on one of those pages for this place: never one from memory, or one it probably has.\(want.isEmpty ? "" : " They want: \(want.joined(separator: ", ")). Look for those, and list them when a page has them.")
        For each: published is full when the restaurant gives its calories and protein, energy when it gives only kJ or kcal, none when it gives nothing. kj: exactly as published, else 0. kcal: as published, else kJ ÷ 4.184, else your honest estimate. protein_g, carbs_g and fat_g: as published, else your honest estimate from what the dish is and its usual restaurant serve, oil and sauce included. Never guess a kJ: a dish whose energy you didn't read on a page has kj 0 and published none. kind: main, side, drink or dessert. price: its price as the page shows it ("$23.80"), else empty. price_site: the site that price was on (DoorDash, Uber Eats, Menulog, order.online, its own website), else empty; when two sites have the dish, give the price from the \(site.isEmpty ? "linked page" : site + " page").
        opened: true only when the linked page itself opened and showed dishes. partial: true when there are likely dishes you couldn't see. restaurant: its name. found: false if you read none of its dishes. tips: up to 2 short tips for ordering there with more protein or fewer calories, from what its menu has, each under 15 words; else empty. source: where the dishes came from, a few words.
        """
    }

    static let knownSchema: JSON = ["type": "object", "required": ["matches"], "properties": [
        "matches": ["type": "array", "items": ["type": "object", "required": ["item", "dish", "share"], "properties": ["item": aNumber, "dish": aNumber, "share": aNumber] as JSON] as JSON] as JSON] as JSON]
    /// Which of a menu's dishes are ones the app knows the usual serve of.
    static func knownAsk(_ menu: [String], dishes: [String]) -> String {
        """
        A restaurant's menu, and a list of dishes whose usual serve is known, each numbered. Give every menu item that is the same dish as one on the list: the same main ingredient, made the same way, with the same noodles or rice in it. Another name, spelling or language for it is fine. Leave out an item that is only like one (another meat, a plain version for one with meat in its sauce, a soup for a dry dish, with rice when the list's has none), a set or combo of several things, and a family size. At most one from the list for each item, the closest. share: its size against one usual serve: 1 unless its name says otherwise (a half serve 0.5, a large 1.3).
        The menu:
        \(menu.enumerated().map { "\($0.offset). \($0.element)" }.joined(separator: "\n"))
        The list:
        \(dishes.enumerated().map { "\($0.offset). \($0.element)" }.joined(separator: "\n"))
        """
    }

    static let pickSchema: JSON = ["type": "object", "required": ["options", "with"], "properties": [
        "options": ["type": "array", "items": aNumber] as JSON, "with": ["type": "array", "items": aNumber] as JSON] as JSON]
    /// Which of a menu's dishes are what they asked for.
    static func pickAsk(_ menu: [String], asked: String, with: [String]) -> String {
        """
        A restaurant's menu, each dish numbered:
        \(menu.enumerated().map { "\($0.offset). \($0.element)" }.joined(separator: "\n"))
        Someone ordering there asked for: \(asked).
        options: the number of every dish on it that is what they asked for, whatever the menu calls it or however it is spelt (up to 9). Only ones that really are: empty when the menu has none, never the nearest thing. When they say how they want it and not what it is (something light, spicy, high in protein, good value), the few dishes that best are.
        with: \(with.isEmpty ? "empty." : "they are also having \(with.joined(separator: ", ")): the number of the one dish on the menu for each of those, leaving out any it hasn't got. Never in options too.")
        """
    }

    // MARK: reading the menu

    @MainActor static func talk(_ said: String, earlier: String) async -> JSON? {
        await Gemini.askClaude("quick", schema: talkSchema, parts: [["text": talkAsk(said, earlier: earlier)]])
    }

    private static func keptMenus() -> [String: JSON] { (UserDefaults.standard.dictionary(forKey: "takeaway.menus") as? [String: JSON]) ?? [:] }

    /// Kept for a week like any other menu; the list is read again just before it's written, since two places are looked up at once.
    /// `short`: for two hours only (a link that wouldn't open, so most of its menu is missing).
    static func keep(_ m: JSON, key: String, short: Bool = false) {
        let now: Double = Date().timeIntervalSince1970
        var kept: [String: JSON] = keptMenus().filter { (x: (key: String, value: JSON)) -> Bool in now - (num(x.value["at"]) ?? 0) < 7 * 86400 }
        kept[key] = ["at": short ? now - 7 * 86400 + 7200 : now, "menu": m] as JSON
        if let ok = try? JSONSerialization.data(withJSONObject: kept), ok.count < 400_000 { UserDefaults.standard.set(kept, forKey: "takeaway.menus") }
    }

    /// The menu behind a link; a dish not on the one kept doesn't send it looking again (the rest of it couldn't be seen).
    @MainActor static func linkMenu(_ link: Link, name: String, want: [String] = [], fresh: Bool = false) async -> JSON? {
        let key: String = "link|" + link.url
        let old: JSON? = keptMenus()[key]
        if !fresh, let k = old, let at = num(k["at"]), Date().timeIntervalSince1970 - at < 7 * 86400, let m = k["menu"] as? JSON { return m }
        let ask: [JSON] = [["text": linkAsk(link.url, name: name, site: link.site, want: dishes(want))]]
        let country: JSON = ["country": Region.current.code]
        var got: JSON? = await Gemini.askClaude("menu", schema: linkSchema, parts: ask, extra: country)
        // the page is sometimes refused ("too many requests") and opens a few seconds later: tried once more, the fuller kept
        if let first = got, first["opened"] as? Bool != true {
            try? await Task.sleep(for: .seconds(4))
            if let second = await Gemini.askClaude("menu", schema: linkSchema, parts: ask, extra: country), items(second).count > items(first).count { got = second }
        }
        guard var m = got, m["found"] as? Bool == true, !items(m).isEmpty else { return old?["menu"] as? JSON }
        m["items"] = list(m["items"]).map { (i: JSON) -> JSON in
            var x = i
            x["price"] = priceShown(str(i["price"]), on: str(i["price_site"]), link: link.site)
            return x
        }
        m = await known(m)
        keep(m, key: key, short: m["opened"] as? Bool != true)
        return m
    }

    /// A price is shown only when it was read on the app they'd order from: another app's is often a few dollars off (Biang!
    /// Biang!'s noodles, 16.50 on one and 23.80 on DoorDash). Without one, where to see it.
    static func priceShown(_ price: String, on site: String, link: String) -> String {
        let p: String = price.trimmingCharacters(in: .whitespaces)
        func bare(_ s: String) -> String { s.lowercased().replacingOccurrences(of: " ", with: "") }
        let has: Bool = p.contains { (c: Character) -> Bool in c.isNumber }
        if has, !link.isEmpty, bare(site).hasPrefix(bare(link)) { return p }
        return link.isEmpty ? "" : "Price on \(link)"
    }

    /// Our own numbers on the dishes we know the usual serve of, where the place publishes none. Asked of the quick model in
    /// lots of 14 at once: one list of 37 took 7 seconds.
    @MainActor static func known(_ menu: JSON) async -> JSON {
        let all: [JSON] = list(menu["items"]), ours: [ServedDishes.Dish] = ServedDishes.all
        let blank: [Int] = all.indices.filter { (i: Int) -> Bool in
            str(all[i]["published"]) == "none" && (num(all[i]["kj"]) ?? 0) <= 0 && str(all[i]["kind"]) != "drink"
        }
        guard !blank.isEmpty, !ours.isEmpty else { return menu }
        let names: [String] = ours.map { (d: ServedDishes.Dish) -> String in d.name }
        let lots: [[Int]] = stride(from: 0, to: blank.count, by: 14).map { (a: Int) -> [Int] in Array(blank[a..<min(a + 14, blank.count)]) }
        let jobs: [Task<JSON?, Never>] = lots.map { (lot: [Int]) -> Task<JSON?, Never> in
            let asked: String = knownAsk(lot.map { (i: Int) -> String in str(all[i]["name"]) }, dishes: names)
            return Task { await Gemini.askClaude("quick", schema: knownSchema, parts: [["text": asked]]) }
        }
        var matches: [(item: Int, dish: Int, share: Double)] = []
        for (j, lot) in zip(jobs, lots) {
            for m in list((await j.value)?["matches"]) {
                let i: Int = Int(num(m["item"]) ?? -1), d: Int = Int(num(m["dish"]) ?? -1)
                if lot.indices.contains(i), ours.indices.contains(d) { matches.append((lot[i], d, num(m["share"]) ?? 1)) }
            }
        }
        return withKnown(menu, matches: matches, dishes: ours)
    }

    /// The matched dishes' numbers put in: our calories and protein, the carbs and fat fitted to them ("served").
    static func withKnown(_ menu: JSON, matches: [(item: Int, dish: Int, share: Double)], dishes ours: [ServedDishes.Dish]) -> JSON {
        var all: [JSON] = list(menu["items"])
        for m in matches where all.indices.contains(m.item) && ours.indices.contains(m.dish) && str(all[m.item]["published"]) == "none" {
            let share: Double = min(2, max(0.25, m.share)), d = ours[m.dish]
            let k: Double = (Double(d.kcal) * share / 10).rounded() * 10
            let f = fitted(kcal: k, p: (Double(d.protein) * share).rounded(), c: num(all[m.item]["carbs_g"]) ?? 0, f: num(all[m.item]["fat_g"]) ?? 0)
            all[m.item]["published"] = "served"
            all[m.item]["like"] = d.name
            all[m.item]["kcal"] = k
            all[m.item]["protein_g"] = f.p; all[m.item]["carbs_g"] = f.c; all[m.item]["fat_g"] = f.f
        }
        var out = menu
        out["items"] = all
        return out
    }

    /// Which dishes on a menu are what they asked for, by what they mean: "cumin beef roujiamo" is this menu's "Pastry
    /// Stuffed with Cumin Beef". nil when it couldn't be asked.
    @MainActor static func picked(_ menu: JSON, asked: String, with: [String]) async -> (options: [Item], with: [Item])? {
        let its: [Item] = items(menu).filter { (i: Item) -> Bool in i.kind != "drink" }
        let names: [String] = its.map { (i: Item) -> String in i.like.isEmpty ? i.name : "\(i.name) (\(i.like))" }
        guard !its.isEmpty, let r = await Gemini.askClaude("quick", schema: pickSchema, parts: [["text": pickAsk(names, asked: asked, with: with)]]) else { return nil }
        func these(_ k: String) -> [Item] {
            var out: [Item] = []
            for x in (r[k] as? [Any]) ?? [] {
                let i: Int = Int(num(x) ?? -1)
                if its.indices.contains(i), !out.contains(its[i]) { out.append(its[i]) }
            }
            return out
        }
        let side: [Item] = with.isEmpty ? [] : Array(these("with").prefix(with.count))
        return (these("options").filter { (i: Item) -> Bool in !side.contains(i) }, side)
    }

    // MARK: this place or that one

    struct Place { var name: String; var area: String; var link: Link? }

    /// The places to choose between: the links in the message first, then the names, each once, three at most.
    static func places(_ said: [String], links: [Link], turns: [Assistant.Turn], area: String) -> [Place] {
        var out: [Place] = links.filter { (l: Link) -> Bool in !l.name.isEmpty }.map { (l: Link) -> Place in Place(name: l.name, area: "", link: l) }
        for s in said {
            let name: String = plainName(s)
            guard !name.isEmpty, !deliveryApp(name), !out.contains(where: { (p: Place) -> Bool in sameName(p.name, name) }) else { continue }
            let l: Link? = linked(name, in: turns)
            out.append(Place(name: l?.name ?? name, area: l == nil ? area : "", link: l))
        }
        return Array(out.prefix(3))
    }

    @MainActor static func compare(_ places: [Place], want: [String], avoid: [String], kcal: Double, protein: Double, meal: String,
                                   step: (@MainActor (String, String) -> Void)?) async -> JSON {
        let opening: Int = places.filter { (p: Place) -> Bool in p.link != nil }.count
        step?("Asked about \(places.map { (p: Place) -> String in p.name }.joined(separator: " and "))",
              opening == places.count ? "Opening \(opening == 2 ? "both" : "the") links…" : "Reading their menus…")
        let jobs: [Task<JSON?, Never>] = places.map { (p: Place) -> Task<JSON?, Never> in
            Task {
                if let l = p.link { return await linkMenu(l, name: p.name, want: want) }
                return await menu(p.name, area: p.area, want: want)
            }
        }
        var menus: [JSON?] = []
        for j in jobs { menus.append(await j.value) }
        return compared(Array(zip(places, menus)), want: want, avoid: avoid, kcal: kcal, protein: protein, meal: meal)
    }

    /// Each place's best order, the best of those picked, and why, in the app's own sums.
    static func compared(_ all: [(Place, JSON?)], want: [String] = [], avoid: [String] = [], kcal: Double, protein: Double, meal: String) -> JSON {
        var rows: [(place: Place, combo: Combo, opened: Bool)] = [], lost: [String] = []
        for (p, m) in all {
            let its: [Item] = m.map { (x: JSON) -> [Item] in items(x) } ?? []
            let wants: [String] = onMenu(want, its).want
            guard let c = plan(menu: its, home: [], kcal: kcal, protein: protein, want: wants, avoid: avoid, place: p.name, count: 1).combos.first?.0 else { lost.append(p.name); continue }
            rows.append((p, c, m?["opened"] as? Bool == true))
        }
        let lostNames: String = lost.map { (n: String) -> String in whose(n) }.joined(separator: " or ")
        let missed: String = lost.isEmpty ? "" : " I couldn't read \(lostNames) menu, so send a screenshot if you want it in this."
        guard let best = pick(rows.map { (r: (place: Place, combo: Combo, opened: Bool)) -> Combo in r.combo }, kcal: kcal, protein: protein, over: true),
              let at = rows.firstIndex(where: { (r: (place: Place, combo: Combo, opened: Bool)) -> Bool in r.combo.key == best.key && r.combo.kcal == best.kcal }) else {
            return ["kind": "answer", "menuMissing": true, "reply": "I couldn't read either menu online. Send a screenshot of each and I'll pick for \(Int(protein)) g protein in about \(Fmt.int(kcal)) kcal."]
        }
        let top = rows[at], others = rows.enumerated().filter { $0.offset != at }.map { $0.element }
        var reply: String
        if others.isEmpty {
            reply = "**\(top.place.name)** has an order that suits."
        } else {
            let most: Double = others.map { (r: (place: Place, combo: Combo, opened: Bool)) -> Double in r.combo.p }.max() ?? 0
            let meets: Bool = top.combo.p >= protein - 0.5
            // (within a few grams of each other, estimates can't say which has more)
            var why = "There isn't much in it on protein, and it makes the best use of what you have left."
            if meets && most < protein - 0.5 { why = "It's the one that gets you to \(Int(protein)) g protein." }
            else if top.combo.p > most + 5 { why = "It gets you closer to \(Int(protein)) g protein." }
            reply = "**\(top.place.name)**. " + why
            if let light = others.min(by: { $0.combo.kcal < $1.combo.kcal }), light.combo.kcal < top.combo.kcal - 150 {
                reply += " Go \(light.place.name) if you want something lighter."
            }
        }
        reply += missed + " Tap one to see the order:"
        let lined: [(place: Place, combo: Combo, opened: Bool)] = [top] + others
        let cards: [JSON] = lined.enumerated().map { (i: Int, r: (place: Place, combo: Combo, opened: Bool)) -> JSON in
            let j: JSON = json(r.combo, note: "", restaurant: r.place.name, kcal: kcal), left: Double = kcal - r.combo.kcal
            let room: String = left >= 0 ? "leaves \(Fmt.int((left / 10).rounded() * 10)) kcal" : "\(Fmt.int((-left / 10).rounded() * 10)) kcal over"
            let cost: String = total(r.combo), alone: String = String(room.prefix(1)).uppercased() + String(room.dropFirst())
            let foot: String = cost.isEmpty ? alone : cost + " · " + room
            let tiers: [String] = r.combo.dishes.map { (d: (Item, Double)) -> String in d.0.tier }
            let tier: String = tiers.contains("none") || tiers.contains("served") ? "none" : tiers.contains("energy") ? "energy" : "full"
            return ["name": r.place.name, "area": r.place.area, "cuisine": "", "dish": str(j["title"]), "published": tier, "kj": 0, "kcal": r.combo.kcal.rounded(),
                    "protein_g": r.combo.p.rounded(), "carbs_g": r.combo.c.rounded(), "fat_g": r.combo.f.rounded(), "foot": foot, "pick": i == 0 && lined.count > 1, "link": r.place.link?.url ?? ""] as JSON
        }
        let linked = rows.filter { $0.place.link != nil }, opened: Int = linked.filter { $0.opened }.count
        var trail = "Read their menus on the web"
        if opened > 0, opened == rows.count { trail = (opened == 1 ? "Opened the link" : opened == 2 ? "Opened both links" : "Opened the links") + " · rest of the menus from the web" }
        else if opened > 0 { trail = "Opened \(opened) link\(opened == 1 ? "" : "s") · the others from the web" }
        let near: String = all.map { (x: (Place, JSON?)) -> String in x.0.area }.first { (a: String) -> Bool in !a.isEmpty } ?? ""
        return ["kind": "places", "reply": reply, "meal": meal, "trail": [trail],
                "places": ["area": near, "asked": "", "meal": meal, "kcal": kcal, "protein": protein, "proteinAsked": true, "compared": true, "want": want, "places": cards] as JSON]
    }

    /// What an order costs, when every dish in it has a price read on the app it's ordered from; else nothing.
    static func total(_ c: Combo) -> String {
        var sum = 0.0, sign = ""
        for (d, _) in c.dishes {
            guard !d.price.hasPrefix("Price"), let r = d.price.range(of: #"\d+([.,]\d{2})?"#, options: .regularExpression),
                  let v = Double(d.price[r].replacingOccurrences(of: ",", with: ".")) else { return "" }
            sum += v
            if sign.isEmpty { sign = String(d.price[..<r.lowerBound]) }
        }
        return sum > 0 ? sign + String(format: "%.2f", sum) : ""
    }

    // MARK: what's on it

    /// What the menu has of a kind of dish, listed most protein first; with a dish they're already having, the sums include it.
    static func listed(_ options: [Item], with: [Item], asked: String, missingWith: [String], place: Place, restaurant: String, kcal: Double, protein: Double, meal: String) -> JSON {
        let ranked: [Item] = options.sorted { (a: Item, b: Item) -> Bool in (a.p, -a.kcal) > (b.p, -b.kcal) }
        func sums(_ i: Item) -> Combo { Combo(dishes: ([i] + with).map { (d: Item) -> (Item, Double) in (d, 1) }) }
        let guessed: Bool = ranked.contains { (i: Item) -> Bool in ["none", "served"].contains(i.tier) }
        var reply = ""
        if let top = ranked.first {
            let name: String = cutName(top.name)
            reply = ranked.count == 1 ? "The \(name) is the only one I can see." : "The \(name) has the most protein."
            if let light = ranked.min(by: { $0.kcal < $1.kcal }), ranked.count > 1 {
                if light == top { reply = "The \(name) has the most protein and the fewest calories." }
                else if light.kcal < top.kcal - 100 { reply += " The \(cutName(light.name)) is the lightest." }
            }
        }
        if !with.isEmpty {
            let w = Combo(dishes: with.map { (d: Item) -> (Item, Double) in (d, 1) })
            reply += " These totals include the \(with.map { (d: Item) -> String in cutName(d.name) }.joined(separator: " and ")) (\(Fmt.int(w.kcal)) kcal, \(Int(w.p.rounded())) g)."
        }
        if !missingWith.isEmpty { reply += " I couldn't see the \(missingWith.joined(separator: " or ").lowercased()) on the menu, so it isn't counted here." }
        reply += " Tap one to put it on your order:"
        func row(_ i: Item, _ c: Combo) -> JSON {
            ["name": i.name, "price": i.price, "tier": i.tier, "kcal": c.kcal.rounded(), "p": c.p.rounded(), "over": max(0, c.kcal - kcal).rounded()] as JSON
        }
        return ["kind": "options", "reply": reply, "meal": meal, "trail": ["From \(whose(restaurant)) menu"],
                "options": ["restaurant": restaurant, "area": place.area, "link": place.link?.url ?? "", "asked": asked, "with": with.map { (d: Item) -> String in d.name },
                            "kcal": kcal, "aim": protein, "guessed": guessed, "items": ranked.map { (i: Item) -> JSON in row(i, sums(i)) }] as JSON]
    }

    /// Said when a menu hasn't got what they asked for: what couldn't be seen, and a screenshot asked for. Never the nearest thing.
    static func unseen(_ what: String, partial: Bool, site: String, restaurant: String) -> JSON {
        let why: String = partial ? "\(site.isEmpty ? "I could only see" : "\(site) only showed me") part of the menu, so it may still be there." : "It isn't on \(whose(restaurant)) menu online."
        return ["kind": "answer", "menuMissing": true, "reply": "I can't see \(what). \(why) Send a screenshot and I'll work from that."]
    }

    @MainActor static func options(_ asked: String, with: [String], place: Place, kcal: Double, protein: Double, meal: String,
                                   step: (@MainActor (String, String) -> Void)?) async -> JSON {
        step?("Asked what \(place.name) has", "Looking through its menu…")
        var got: JSON?
        if let l = place.link { got = await linkMenu(l, name: place.name) } else { got = await menu(place.name, area: place.area) }
        guard let m = got else {
            return ["kind": "answer", "menuMissing": true, "reply": "I couldn't find \(whose(place.name)) menu online. Send a screenshot of it and I'll go through what they have."]
        }
        let shown: String = place.name.isEmpty ? plainName(str(m["restaurant"])) : place.name
        let sides: [Task<Item?, Never>] = with.map { (w: String) -> Task<Item?, Never> in Task { await picked(m, asked: w, with: [])?.options.first } }
        guard let p = await picked(m, asked: asked, with: with) else {
            return ["kind": "answer", "reply": "I couldn't go through the menu just now. Ask me again in a moment."]
        }
        var side: [Item] = [], lost: [String] = []
        for (w, j) in zip(with, sides) {
            if let i = await j.value { if !side.contains(i) { side.append(i) } } else { lost.append(w) }
        }
        let those: [Item] = p.options.filter { (i: Item) -> Bool in !side.contains(i) }
        guard !those.isEmpty else { return unseen("any \(asked.lowercased())", partial: m["partial"] as? Bool ?? true, site: place.link?.site ?? "", restaurant: shown) }
        return listed(those, with: side, asked: asked, missingWith: lost, place: place, restaurant: shown, kcal: kcal, protein: protein, meal: meal)
    }

    /// A dish tapped on that list: the order with it, and with what they said they're having with it.
    static func ordered(_ dish: String, from op: JSON, menu m: JSON, meal: String) -> JSON? {
        let its: [Item] = items(m), side: [String] = op["with"] as? [String] ?? []
        guard let d = its.first(where: { (i: Item) -> Bool in i.name.lowercased() == dish.lowercased() }) else { return nil }
        let also: [Item] = side.compactMap { (w: String) -> Item? in its.first { (i: Item) -> Bool in i.name == w } }
        let c = Combo(dishes: ([d] + also).map { (i: Item) -> (Item, Double) in (i, 1) })
        let kcal: Double = num(op["kcal"]) ?? 0, aim: Double = num(op["aim"]) ?? 0, place: String = str(op["restaurant"])
        let p = Picks(combos: [(c, "Your order")], low: [], sides: [], tried: 1, meets: c.p >= aim - 0.5)
        var out: JSON = result(p, home: [], menu: its, shown: place, kcal: kcal, protein: aim, meal: meal, smallest: 0)
        let left: Double = kcal - c.kcal
        out["reply"] = "That's \(Fmt.int(c.kcal)) kcal and \(Int(c.p.rounded())) g protein, " + (left >= 0 ? "with \(Fmt.int(left)) kcal left." : "\(Fmt.int(-left)) kcal over what's left.")
        return stamped(out, link: asLink(["link": str(op["link"]), "name": place]), menu: m)
    }

    /// A planned card that came from a link keeps it, and says truthfully whether the link opened.
    static func stamped(_ r: JSON, link: Link?, menu m: JSON) -> JSON {
        guard let l = link else { return r }
        var out = r
        if var ta = out["takeaway"] as? JSON { ta["link"] = l.url; out["takeaway"] = ta }
        let what: String = l.site.isEmpty ? "the link" : "the \(l.site) link"
        out["trail"] = [m["opened"] as? Bool == true ? "Opened \(what) · rest of the menu from the web" : "Couldn't open \(what) · menu from the web"]
        return out
    }
}
