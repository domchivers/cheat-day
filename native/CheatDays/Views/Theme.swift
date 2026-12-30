import SwiftUI
import UIKit

/// One colour for the app, picked in Settings: the accent (buttons, links, the + and the selected tab), the panel
/// behind Left to eat and its label, the bar's track, dinner's colour in the bar, and the text on accent buttons.
/// Everything else (the background, cards, other meals, warnings, ranks) stays the same whichever is picked.
struct Palette: Identifiable {
    let id: String, name: String
    let accent: Color, hero: Color, heroLabel: Color, track: Color, dinner: Color
    var snacks: Color? = nil   // pinks and reds move snacks off pink, so the bar still tells them apart
    var onAccent: Color = .white
    /// The Gradient theme's blue to violet (the app icon's): on the Left to eat panel and the +, the accent its middle.
    var gradient: [Color]? = nil
    /// The Left to eat panel: the gradient's dark (or, in light mode, pale) version, or the plain panel colour.
    var heroFill: AnyShapeStyle {
        gradient == nil ? AnyShapeStyle(hero) : AnyShapeStyle(LinearGradient(colors: [Self.both(0xD5E6FB, 0x13233B), Self.both(0xE2DDFB, 0x1D1D3F)], startPoint: .topLeading, endPoint: .bottomTrailing))
    }
    /// The + and the swatch in Settings: the gradient, or the accent.
    var accentFill: AnyShapeStyle {
        gradient.map { AnyShapeStyle(LinearGradient(colors: $0, startPoint: .topLeading, endPoint: .bottomTrailing)) } ?? AnyShapeStyle(accent)
    }

    private static func hex(_ v: Int) -> Color { Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255) }
    private static func ui(_ v: Int) -> UIColor { UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    /// One colour for light mode and another for dark, following whichever is on.
    static func both(_ light: UIColor, _ dark: UIColor) -> Color { Color(uiColor: UIColor { $0.userInterfaceStyle == .light ? light : dark }) }
    static func both(_ light: Int, _ dark: Int) -> Color { both(ui(light), ui(dark)) }
    /// The same hue, more saturated and darker: a pastel accent that reads on white.
    // (Nov 2026: the first light version's buttons were "a little too dark": 0.78 brightness and +0.15 saturation)
    private static func deeper(_ c: UIColor, saturation s: CGFloat = 1.25, brightness b: CGFloat = 0.88) -> UIColor {
        var h: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, a: CGFloat = 0
        c.getHue(&h, saturation: &sa, brightness: &br, alpha: &a)
        return UIColor(hue: h, saturation: min(1, sa * s + 0.1), brightness: br * b, alpha: a)
    }
    /// A little of the colour over a pale base: the light-mode panel and bar track.
    private static func tint(_ c: UIColor, _ amount: CGFloat, over base: UIColor) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0, r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        c.getRed(&r1, green: &g1, blue: &b1, alpha: &a1); base.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r2 + (r1 - r2) * amount, green: g2 + (g1 - g2) * amount, blue: b2 + (b1 - b2) * amount, alpha: 1)
    }
    /// Each colour as its dark-mode self and a light-mode one worked out from it: the accent deeper so links and
    /// buttons read on white (with white text on them), the panel and track a pale tint of the accent, dinner deeper.
    private var forBothModes: Palette {
        let a = UIColor(accent), white = UIColor.white
        return Palette(id: id, name: name,
                       accent: Self.both(Self.deeper(a), a),
                       // the panel a clear tint of the colour (13% read as almost white), its track a step deeper
                       hero: Self.both(Self.tint(a, 0.24, over: white), UIColor(hero)),
                       heroLabel: Self.both(Self.deeper(a, saturation: 1.3, brightness: 0.55), UIColor(heroLabel)),
                       track: Self.both(Self.tint(a, 0.34, over: UIColor(white: 0.9, alpha: 1)), UIColor(track)),
                       dinner: Self.both(Self.deeper(UIColor(dinner), saturation: 1.2, brightness: 0.88), UIColor(dinner)),
                       snacks: snacks, onAccent: Self.both(white, UIColor(onAccent)),
                       gradient: gradient.map { g in g.map { Self.both(Self.deeper(UIColor($0), saturation: 1.25, brightness: 0.92), UIColor($0)) } })
    }
    /// Classic blue first: it's what everyone has until they pick another.
    static let all: [Palette] = night.map(\.forBothModes)
    /// The colours as they're picked, for the dark look.
    private static let night: [Palette] = [
        Palette(id: "classic", name: "Classic blue", accent: Color(red: 0.49, green: 0.77, blue: 1.0), hero: Color(red: 0.06, green: 0.10, blue: 0.15),
                heroLabel: Color(red: 0.56, green: 0.73, blue: 0.87), track: Color(red: 0.11, green: 0.17, blue: 0.23), dinner: Color(red: 0.49, green: 0.77, blue: 1.0), onAccent: .black),
        // the app icon's blue to violet
        Palette(id: "gradient", name: "Gradient", accent: hex(0xA9B4FF), hero: hex(0x181D3D), heroLabel: hex(0xA9B8E6), track: hex(0x23284A), dinner: hex(0xA9B4FF),
                onAccent: hex(0x10141A), gradient: [hex(0x8EC5FF), hex(0xC4A1FF)]),
        // the rest softened into Classic blue's range (Nov 2026: "too strong"), light accents with dark text on them;
        // the ids stay, so a colour already picked becomes its softer one. Dinner keeps clear of breakfast's yellow and
        // lunch's green in the bar
        Palette(id: "plum", name: "Lavender", accent: hex(0xB4A5FF), hero: hex(0x17142B), heroLabel: hex(0xAFA4DC), track: hex(0x231E3F), dinner: hex(0xB4A5FF), onAccent: hex(0x10141A)),
        Palette(id: "ocean", name: "Periwinkle", accent: hex(0x93B2FF), hero: hex(0x0F1628), heroLabel: hex(0x9DB0DA), track: hex(0x1A2442), dinner: hex(0x93B2FF), onAccent: hex(0x10141A)),
        Palette(id: "teal", name: "Aqua", accent: hex(0x7FD4CD), hero: hex(0x0C1B1C), heroLabel: hex(0x8FC2BD), track: hex(0x163032), dinner: hex(0x93B2FF), onAccent: hex(0x10141A)),
        Palette(id: "forest", name: "Mint", accent: hex(0x94D8B0), hero: hex(0x0F1A15), heroLabel: hex(0x9BC2AC), track: hex(0x1A2C22), dinner: hex(0x8EC5FF), onAccent: hex(0x10141A)),
        Palette(id: "rust", name: "Peach", accent: hex(0xF5B78F), hero: hex(0x1F150F), heroLabel: hex(0xD7B19A), track: hex(0x33241A), dinner: hex(0xF5B78F), onAccent: hex(0x10141A)),
        Palette(id: "crimson", name: "Coral", accent: hex(0xF4A0A6), hero: hex(0x201112), heroLabel: hex(0xD6A3A7), track: hex(0x35191C), dinner: hex(0xF4A0A6), snacks: hex(0xB99CFF), onAccent: hex(0x10141A)),
        Palette(id: "gold", name: "Honey", accent: hex(0xEBCB7C), hero: hex(0x1D180C), heroLabel: hex(0xCDB683), track: hex(0x30280F), dinner: hex(0xF5B78F), onAccent: hex(0x10141A)),
        Palette(id: "berry", name: "Blossom", accent: hex(0xF2A6C9), hero: hex(0x1F1119), heroLabel: hex(0xD5A6BD), track: hex(0x341B29), dinner: hex(0xF2A6C9), snacks: hex(0xB99CFF), onAccent: hex(0x10141A))
    ]
    static let key = "theme"
    static func named(_ id: String) -> Palette { all.first { $0.id == id } ?? all[0] }
    /// Read through an observed object, so every screen showing a Theme colour redraws when it's changed.
    static var current: Palette { named(ThemeChoice.shared.id) }
}

/// The colour picked, kept on the phone. Observed: views that read Theme's colours follow a change straight away.
@Observable
final class ThemeChoice {
    static let shared = ThemeChoice()
    var id: String { didSet { UserDefaults.standard.set(id, forKey: Palette.key) } }
    private init() { id = UserDefaults.standard.string(forKey: Palette.key) ?? "classic" }
}

/// Dark (as the app has always been), light, or whichever the phone is set to; picked with the colour in Settings.
enum Appearance {
    static let key = "appearance"
    static let choices: [(id: String, name: String)] = [("dark", "Dark"), ("light", "Light"), ("system", "Match phone")]
    static func scheme(_ id: String) -> ColorScheme? { id == "light" ? .light : id == "system" ? nil : .dark }
}

/// The app's own text size (13 Dec, design/text-size-mockup.png: on the owner's mum's phone, with the iPhone's text turned
/// up, rows and buttons covered each other and some couldn't be reached, and the only switch was the iPhone's own, which
/// changes every app). Match phone follows the iPhone, up to the biggest size the screens are laid out for.
enum TextSize {
    static let key = "textSize"
    static let choices: [(id: String, name: String)] = [("system", "Match phone"), ("standard", "Standard"), ("large", "Large"), ("xlarge", "Extra large")]
    /// The biggest the app goes: Extra large.
    static let top = DynamicTypeSize.accessibility1
    static func name(_ id: String) -> String { choices.first { $0.id == id }?.name ?? "Match phone" }
    /// Puts the size on the phone's window scene, so sheets and covers get it too: a sheet takes its text size from the
    /// window, not from the view that opened it, and the add sheet and the Assistant stayed at the iPhone's size (the
    /// Mac's audit of 1.5.48, 13 Dec).
    @MainActor static func apply(_ id: String) {
        let phone = DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
        let want = size(id, phone: phone)
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            if want == phone { scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self) }
            else { scene.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(want) }
        }
    }
    /// How much more room a block of text and buttons needs at a size, against the standard one.
    static func room(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xLarge: return 1.08
        case .xxLarge: return 1.16
        case .xxxLarge: return 1.24
        default: return size > .xxxLarge ? 1.45 : 1
        }
    }
    static func size(_ id: String, phone: DynamicTypeSize) -> DynamicTypeSize {
        switch id {
        case "standard": return .large
        case "large": return .xxLarge
        case "xlarge": return top
        default: return min(phone, top)
        }
    }
}

/// A short sheet of a set height, taller as the text grows: at the standard height bigger text pushed a sheet's last
/// button under its bottom edge, out of reach (13 Dec).
struct SheetHeight: ViewModifier {
    let height: CGFloat
    @Environment(\.dynamicTypeSize) private var type
    func body(content: Content) -> some View { content.presentationDetents([.height(height * TextSize.room(type))]) }
}
extension View {
    func sheetHeight(_ height: CGFloat) -> some View { modifier(SheetHeight(height: height)) }
}

/// Puts the app's text size on everything inside (the root; sheets and covers take it from there).
struct TextSized: ViewModifier {
    @AppStorage(TextSize.key) private var choice = "system"
    @Environment(\.dynamicTypeSize) private var phone
    func body(content: Content) -> some View {
        content.dynamicTypeSize(TextSize.size(choice, phone: phone))
            .onAppear { TextSize.apply(choice) }
            .onChange(of: choice) { _, new in TextSize.apply(new) }
            // the iPhone's own size changed while the app was open
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in TextSize.apply(choice) }
    }
}

extension View {
    /// A tight row of buttons, numbers or chart labels that has no room to grow: its text stops at this size.
    func typeUpTo(_ top: DynamicTypeSize) -> some View { dynamicTypeSize(...top) }
}

/// The look from the prototype: near-black, one accent colour (yours to pick), rounded type.
enum Theme {
    static var accent: Color { Palette.current.accent }
    /// Text and icons on an accent-coloured button.
    static var onAccent: Color { Palette.current.onAccent }
    static let bg = Color(uiColor: uiBackground)
    static var hero: Color { Palette.current.hero }
    /// The Left to eat panel and the +: the Gradient theme's gradient, else the plain colours.
    static var heroFill: AnyShapeStyle { Palette.current.heroFill }
    static var accentFill: AnyShapeStyle { Palette.current.accentFill }
    static var heroLabel: Color { Palette.current.heroLabel }
    static var track: Color { Palette.current.track }
    // deeper in light mode, so they read on white
    static let warn = Palette.both(0xC27A12, 0xF2B55C)
    /// Walking, beside workouts but not one of them.
    static let walk = Palette.both(0x1F9A57, 0x5CD18F)
    /// Each meal's colour in the calorie bar.
    static func meal(_ meal: String) -> Color {
        switch meal {
        case "Breakfast": return Color(red: 0.98, green: 0.78, blue: 0.40)
        case "Lunch": return Color(red: 0.36, green: 0.82, blue: 0.62)
        case "Dinner": return Palette.current.dinner
        default: return Palette.current.snacks ?? Color(red: 0.93, green: 0.55, blue: 0.70)
        }
    }
    /// Near-black, or a soft grey-white in light mode. In a sheet (the system's "elevated" level) the dark one is the
    /// system's own sheet grey, so every sheet matches the ones that never set a background (Add food), 9 Dec; full
    /// screens and covers stay near-black.
    static let uiBackground = UIColor { (t: UITraitCollection) -> UIColor in
        if t.userInterfaceStyle == .light { return UIColor(red: 0.953, green: 0.961, blue: 0.976, alpha: 1) }
        return t.userInterfaceLevel == .elevated ? UIColor(red: 0.110, green: 0.110, blue: 0.118, alpha: 1) : UIColor(red: 0.027, green: 0.035, blue: 0.047, alpha: 1)
    }

    static func tone(_ name: String) -> (bg: Color, fg: Color) {
        switch toneKey(name) {
        case 0: return (Color(red: 0.16, green: 0.13, blue: 0.09), Color(red: 0.95, green: 0.78, blue: 0.47))
        case 1: return (Color(red: 0.08, green: 0.14, blue: 0.19), accent)
        case 2: return (Color(red: 0.14, green: 0.10, blue: 0.17), Color(red: 0.84, green: 0.64, blue: 0.94))
        default: return (Color(red: 0.11, green: 0.16, blue: 0.12), Color(red: 0.56, green: 0.86, blue: 0.67))
        }
    }
    private static func toneKey(_ name: String) -> Int { abs(name.lowercased().unicodeScalars.reduce(0) { $0 &+ Int($1.value) }) % 4 }

    /// An SF Symbol that fits the food, roughly.
    static func symbol(for name: String) -> String {
        let n = name.lowercased()
        let table: [(String, [String])] = [
            ("cup.and.saucer.fill", ["coffee", "flat white", "latte", "tea", "cappuccino"]),
            ("wineglass.fill", ["wine", "prosecco", "champagne"]),
            ("mug.fill", ["beer", "cider", "lager", "ale"]),
            ("birthday.cake.fill", ["cake", "brownie", "muffin", "cookie", "biscuit", "tim tam", "chocolate"]),
            ("carrot.fill", ["salad", "veg", "carrot", "broccoli", "spinach"]),
            ("fish.fill", ["salmon", "tuna", "fish", "prawn", "shrimp"]),
            ("frying.pan.fill", ["egg", "omelette", "bacon", "scrambled"]),
            ("leaf.fill", ["apple", "banana", "orange", "berries", "fruit", "grape"]),
            ("takeoutbag.and.cup.and.straw.fill", ["burger", "fries", "chips", "kebab", "takeaway", "pizza"]),
            ("fork.knife", ["pasta", "curry", "rice", "noodle", "chicken", "beef", "steak", "pad thai", "bowl", "wrap", "sandwich"])
        ]
        for (symbol, words) in table where words.contains(where: { n.contains($0) }) { return symbol }
        return "fork.knife"
    }
}

/// A round icon for a food line: a full-colour emoji of the food on a soft tint (a plain symbol if nothing fits).
struct FoodDot: View {
    let name: String
    var size: CGFloat = 34
    /// The food table entry it was matched to, if any ("Snack, corn chips"): its kind leads.
    var hint: String = ""
    var body: some View {
        let t = Theme.tone(name)
        Group {
            // the AI's pick for this name once it has one (FoodIcons), the word rules until then
            // A workout isn't a food: asked for by that name in seven places (story slide, feed card, profile grid,
            // Explore, the pickers), it matched nothing and got the plate every unknown food gets.
            if let e = name == "Workout" ? "🏋️" : FoodIcons.shared.icon(name, hint: hint) {
                // Microsoft's Fluent flat icon for it when we have one, else the phone's own emoji; no circle behind
                if let img = UIImage(named: FoodEmoji.asset(e)) { Image(uiImage: img).resizable().scaledToFit().padding(size * 0.06) }
                else { Text(e).font(.system(size: size * 0.78)) }
            } else {
                // nothing matched: a plate, so every food still has a picture
                if let img = UIImage(named: FoodEmoji.asset("🍽️")) { Image(uiImage: img).resizable().scaledToFit().padding(size * 0.06) }
                else {
                    Image(systemName: Theme.symbol(for: name)).font(.system(size: size * 0.45, weight: .semibold)).foregroundStyle(t.fg)
                        .frame(width: size, height: size).background(t.bg, in: Circle())
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Two side-by-side choices, the first filled: always the same height, words centred both ways, so when one label
/// wraps to two lines the other doesn't sit short beside it.
struct ButtonPair: View {
    let first: String, second: String
    var onFirst: () -> Void, onSecond: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Button(action: onFirst) { label(first) }.buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
            Button(action: onSecond) { label(second) }.buttonStyle(.bordered)
        }
        .buttonBorderShape(.roundedRectangle(radius: 12))
        .fixedSize(horizontal: false, vertical: true)
    }
    private func label(_ s: String) -> some View {
        Text(s).font(.subheadline.weight(.bold)).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 4)
    }
}

/// One of the bundled Fluent icons by its emoji (the phone's own emoji if it isn't bundled).
struct FluentIcon: View {
    let emoji: String
    var size: CGFloat = 28
    var body: some View {
        if let img = UIImage(named: FoodEmoji.asset(emoji)) {
            Image(uiImage: img).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Text(emoji).font(.system(size: size * 0.85)).frame(width: size, height: size)
        }
    }
}

/// Which emoji fits a food's name. More specific words come first ("chicken burger" is a burger, "egg fried rice" is rice).
enum FoodEmoji {
    private static let table: [(String, [String])] = [
        // drinks
        ("🧋", ["bubble tea", "boba"]), ("🥤", ["coke", "cola", "pepsi", "soft drink", "fanta", "sprite", "lemonade", "energy drink", "red bull", "monster", "smoothie", "milkshake", "shake"]),
        ("☕️", ["coffee", "flat white", "latte", "cappuccino", "espresso", "americano", "mocha", "macchiato", "long black"]), ("🧉", ["mate", "yerba mate"]), ("🫖", ["pot of tea", "teapot"]), ("🍵", ["matcha", "green tea", "tea", "chai", "teh tarik"]),
        ("🍻", ["beers", "round of beers", "jug of beer", "jug"]), ("🍺", ["beer", "lager", "ale", "cider", "stout", "pint"]), ("🍶", ["sake", "soju"]), ("🥂", ["champagne", "prosecco", "sparkling wine", "cava"]), ("🍾", ["bottle of champagne", "bottle of prosecco"]), ("🍷", ["wine", "rosé"]), ("🍹", ["pina colada", "piña colada", "mai tai", "daiquiri", "mojito", "tropical cocktail"]), ("🍸", ["cocktail", "martini", "margarita", "spritz", "gin", "vodka"]),
        ("🥃", ["whisky", "whiskey", "rum", "bourbon"]), ("🍼", ["formula", "baby bottle"]), ("🥛", ["milk", "lassi"]), ("🧃", ["juice"]), ("🧊", ["ice", "ice cubes"]), ("💧", ["water"]),
        // fast food and dishes
        ("🍕", ["pizza", "calzone", "lahmacun", "pide", "manakish", "manoushe"]), ("🍔", ["burger", "cheeseburger", "big mac", "whopper", "sloppy joe"]), ("🌭", ["hot dog", "hotdog", "sausage roll", "corn dog", "sausage sizzle", "snag", "bratwurst", "frankfurt"]), ("🍟", ["fries", "chips", "crisps", "potato chips", "corn chips", "wedges", "hash brown", "poutine", "loaded fries"]),
        ("🌮", ["taco", "quesadilla", "nachos", "tostada", "pupusa", "fajita"]), ("🌯", ["burrito", "wrap", "kebab", "gyro", "souvlaki", "shawarma", "chimichanga", "piadina", "doner", "döner"]), ("🧆", ["falafel"]), ("🥙", ["pita"]), ("🥪", ["sandwich", "sub", "toastie", "panini", "roll", "banh mi", "bánh mì", "cheesesteak", "croque monsieur", "arepa", "jaffle", "cubano"]),
        ("🥡", ["takeaway box", "takeout box", "chinese takeaway"]), ("🍥", ["fish cake", "narutomaki", "naruto", "kamaboko"]), ("🍣", ["sushi", "chirashi", "kaisendon", "poke don", "sashimi", "nigiri", "sushi roll", "hand roll", "kimbap"]), ("🍱", ["bento"]), ("🥟", ["dumpling", "gyoza", "dim sum", "bao", "wonton", "egg roll", "spring roll", "siu mai", "shumai", "har gow", "xiao long bao", "potsticker", "dim sim", "rice paper roll", "summer roll", "samosa", "momo", "pakora", "bhaji", "empanada", "pierogi", "mandu"]), ("🍜", ["ramen", "pho", "noodle", "laksa", "udon", "pad thai", "chow mein", "soba", "yakisoba", "lo mein", "dan dan", "hor fun", "char kway teow", "mee goreng", "hokkien mee", "pad see ew", "boat noodle", "khao soi", "bun bo hue", "bun cha", "japchae", "jjajangmyeon", "naengmyeon", "vermicelli"]),
        ("🍝", ["pasta", "spaghetti", "lasagne", "lasagna", "bolognese", "carbonara", "penne", "mac and cheese", "macaroni", "gnocchi", "ravioli", "linguine", "fettuccine", "tagliatelle", "rigatoni", "orecchiette", "pappardelle", "fusilli", "macaroni cheese"]),
        ("🍛", ["curry", "korma", "tikka", "butter chicken", "biryani", "dal", "dahl", "masala", "vindaloo", "saag", "paneer", "rogan josh", "jalfrezi", "madras", "chana", "aloo gobi", "palak", "massaman", "panang", "rendang", "bunny chow"]), ("🍙", ["onigiri", "rice ball"]), ("🍘", ["rice cracker", "senbei"]), ("🍚", ["rice", "risotto", "fried rice", "donburi", "gyudon", "katsudon", "oyakodon", "nasi lemak", "nasi goreng", "claypot rice", "bibimbap", "pulao", "pilau", "jollof", "couscous", "congee", "arancini", "com tam", "broken rice", "pad kra pao", "pad krapow", "khao pad"]), ("🌶️", ["chilli sauce", "chili sauce", "hot sauce", "sweet chilli", "sriracha", "tabasco", "jalapeno", "jalapeño", "peri peri", "chilli", "chili", "chillies"]), ("🥘", ["paella", "stew", "casserole", "chilli con carne", "chili con carne", "moussaka", "pastitsio", "bobotie"]),
        ("🫕", ["fondue"]), ("🍲", ["soup", "hot pot", "broth", "nabe", "sukiyaki", "shabu shabu", "tom yum", "tom kha", "jjigae", "tteokbokki", "sambar", "rasam", "bouillabaisse", "chowder", "gumbo", "pozole", "minestrone", "miso", "tagine", "feijoada", "goulash", "cassoulet", "ratatouille", "jambalaya"]), ("🥗", ["salad", "poke", "buddha bowl", "slaw", "som tam", "larb", "gado gado", "tabbouleh", "fattoush", "caesar", "kimchi"]), ("🥧", ["pie", "quiche", "pasty", "spanakopita", "pastel de nata"]), ("🫔", ["tamale", "enchilada"]),
        // meat, fish, eggs
        ("🍢", ["oden", "yakitori", "satay", "skewer", "skewers", "kushiyaki"]), ("🍗", ["thigh steak", "chicken", "wings", "drumstick", "nugget", "schnitzel", "turkey", "karaage", "tandoori", "shish tawook", "parma", "chicken parmigiana", "duck", "peking duck", "jerk chicken", "kung pao"]), ("🍖", ["ribs", "lamb shank", "drumstick lamb", "rack of lamb", "pork belly"]), ("🥩", ["steak", "beef", "wagyu", "tonkatsu", "lamb", "mince", "pork", "veal", "biltong", "jerky", "bulgogi", "galbi", "samgyeopsal", "char siu", "kofta", "brisket", "pulled pork", "suya", "lamb chop", "souvlaki plate"]), ("🥓", ["bacon", "ham", "prosciutto", "salami", "pepperoni"]),
        ("🐙", ["octopus", "takoyaki"]), ("🦑", ["squid", "calamari"]), ("🦪", ["oyster", "oysters"]), ("🦀", ["crab", "soft shell crab"]), ("🦞", ["lobster", "crayfish"]), ("🍤", ["prawn", "shrimp", "tempura"]), ("🐟", ["salmon", "tuna", "fish", "cod", "barramundi", "sardine", "mackerel", "kingfish", "ceviche"]), ("🦐", ["seafood"]), ("🍳", ["omelette", "fried egg", "scrambled", "frittata", "shakshuka", "full english", "fry up", "fry-up", "eggs benedict"]), ("🥚", ["egg"]),
        // bakery and breakfast
        ("🥞", ["pancake", "crepe", "pikelet", "okonomiyaki", "dosa", "uttapam", "injera", "roti canai", "blini"]), ("🧇", ["waffle"]), ("🥐", ["croissant", "pastry", "danish", "pain au"]), ("🥯", ["bagel"]), ("🫓", ["flatbread", "naan", "roti", "paratha", "chapati", "pita bread", "lavash", "piadina bread"]), ("🥖", ["baguette", "french stick"]), ("🍞", ["toast", "bread", "sourdough", "crumpet", "muffin english", "focaccia", "bruschetta", "brioche", "cornbread", "damper"]),
        ("🥣", ["cereal", "porridge", "oats", "oatmeal", "granola", "muesli", "weet-bix", "weetbix", "cornflakes", "grits", "polenta", "acai bowl", "açaí bowl"]),
        // sweets and snacks
        ("🍩", ["donut", "doughnut", "churros", "churro", "beignet"]), ("🧁", ["cupcake", "muffin", "scone", "madeleine"]), ("🍡", ["dango", "mochi"]), ("🍮", ["custard", "flan", "creme caramel", "crème caramel", "panna cotta", "pudding", "creme brulee", "crème brûlée"]), ("🥮", ["mooncake", "moon cake"]), ("🎂", ["birthday cake"]), ("🍰", ["cake", "cheesecake", "slice", "tart", "tiramisu", "pavlova", "lamington", "baklava", "kunafa", "knafeh", "cannoli", "eclair", "éclair", "trifle"]), ("🥠", ["fortune cookie"]), ("🍪", ["cookie", "biscuit", "tim tam", "oreo", "macaron", "anzac", "shortbread"]), ("🍫", ["chocolate", "brownie", "kitkat", "kit kat", "snickers", "mars", "twix", "freddo", "dairy milk"]),
        ("🍧", ["shaved ice", "bingsu", "granita", "snow cone"]), ("🍨", ["sorbet", "sherbet", "affogato"]), ("🍦", ["ice cream", "gelato", "sundae", "frozen yoghurt", "froyo"]), ("🍭", ["lollipop", "chupa chups"]), ("🍬", ["lolly", "lollies", "sweets", "candy", "gummy", "jelly"]), ("🍿", ["popcorn"]), ("🥨", ["pretzel"]),
        ("🌰", ["chestnut"]), ("🥜", ["peanut", "nuts", "almond", "cashew", "walnut", "trail mix", "peanut butter"]), ("🍯", ["honey"]), ("🧀", ["pizza cheese", "cheese", "brie", "cheddar", "feta", "halloumi"]),
        ("🫘", ["kidney beans", "black beans", "lentils", "chickpeas", "chickpea"]), ("🥫", ["baked beans", "beans"]), ("🍫", ["protein bar", "muesli bar", "bar"]), ("🥣", ["yoghurt", "yogurt", "skyr", "labneh"]), ("🧈", ["butter", "margarine"]), ("🫒", ["olive", "oil"]),
        ("🧂", ["salt"]), ("🫙", ["mayo", "mayonnaise", "aioli", "kewpie", "ketchup", "sauce", "dressing", "mustard", "relish", "pesto", "hummus", "houmous", "dip", "spread", "jam", "vegemite", "marmite", "nutella", "syrup", "tzatziki", "baba ganoush", "tahini", "raita", "chutney", "salsa"]),
        // fruit and veg
        ("🍌", ["banana"]), ("🍏", ["green apple", "granny smith"]), ("🍎", ["apple"]), ("🍊", ["orange", "mandarin"]), ("🍓", ["strawberr"]), ("🫐", ["blueberr", "berries", "berry"]), ("🍇", ["grape"]), ("🍈", ["melon", "rockmelon", "cantaloupe", "honeydew"]), ("🍉", ["watermelon"]), ("🍍", ["pineapple"]),
        ("🥭", ["mango"]), ("🍑", ["peach", "nectarine"]), ("🍐", ["pear"]), ("🥝", ["kiwi"]), ("🍒", ["cherr"]), ("🥑", ["avocado", "avo", "guacamole"]), ("🍅", ["tomato"]),
        ("🥬", ["bok choy", "pak choi", "lettuce", "cabbage", "kale", "spinach", "greens", "choy sum", "gai lan", "silverbeet"]), ("🫛", ["edamame", "peas", "snow peas", "sugar snap"]), ("🍆", ["eggplant", "aubergine", "brinjal", "baba ghanoush eggplant"]), ("🥦", ["broccoli", "veg", "vegetable", "zucchini", "beans green"]), ("🥕", ["carrot", "beetroot", "beet", "turnip", "radish", "daikon", "parsnip"]), ("🌽", ["corn", "elote"]), ("🥔", ["potato", "mash"]), ("🍠", ["sweet potato"]),
        ("🍄‍🟫", ["brown mushroom", "shiitake", "portobello", "shiitake mushroom", "portobello mushroom"]), ("🍄", ["mushroom"]), ("🥒", ["cucumber", "pickle", "bread and butter", "bread & butter"]), ("🫑", ["capsicum", "pepper"]), ("🧄", ["garlic"]), ("🫚", ["ginger", "pickled ginger", "gari"]), ("🧅", ["onion"]), ("🍋‍🟩", ["lime"]), ("🍋", ["lemon"]), ("🥥", ["coconut"]),
        // general
        ("🍽️", ["dinner", "lunch", "meal", "plate", "bowl"])
    ]

    /// Every icon a food can have, for the AI to choose from (FoodIcons).
    static let icons: [String] = { var seen = Set<String>(); return table.map(\.0).filter { seen.insert($0).inserted } }()

    /// The bundled icon's name for an emoji (Fluent Emoji, flat style, MIT licence; added by tools/fluent.py).
    static func asset(_ emoji: String) -> String {
        "food-" + emoji.unicodeScalars.filter { $0.value != 0xFE0F }.map { String($0.value, radix: 16) }.joined(separator: "-")
    }

    /// The food the name ends on, since that's the dish ("Beef and carrot curry" is a curry, "egg & cheese wrap" a wrap),
    /// once the extras are gone: brackets, "with …", "no oil", and words like sliced or peeled ("Coliban potato, peeled,
    /// boiled, no oil" is a potato, not oil). The longer phrase wins at the same place ("fried rice", "dairy milk").
    /// "No …" goes to the next comma ("no side sauces" took a chirashi set to a sauce jar), and "slices" after a food is
    /// how it's cut ("Biltong slices" was a cake; a caramel slice still is one).
    /// Whole words only, plurals too, so steak isn't tea, water isn't watermelon and pepper isn't pepperoni.
    static func `for`(_ name: String) -> String? {
        var n = name.lowercased()
        // The meat off the spit as a part of a plate ("Chicken gyros, grilled", "Lamb souvlaki meat") is the meat: gyros
        // alone means the wrap ("Chicken shawarma" is still one), and a plate's two meats were both drawn as wraps.
        if let m = n.range(of: #"^(chicken|lamb|beef|pork)\s+(gyros?|yiros|souvlaki|doner|döner|kebab|shawarma)(\s+meat\b|\s*,)"#, options: .regularExpression),
           n.range(of: #"\b(wrap|pita|pitta|roll|sandwich|burger|plate|platter|box|pack|bowl|salad|meal|combo|tapsi)\b"#, options: .regularExpression) == nil,
           let meat = last(in: String(n[m].split(separator: " ")[0])) { return meat }
        for (p, with) in [(#"\([^)]*\)"#, " "), (#"\s[—–]\s.*"#, ""), (#"\bwith\b.*"#, ""), (#"\+.*"#, ""), (#"\b(no|without)\b[^,]*"#, " "), (#"(?<=\w)\s+slices?\b"#, " "),
                          (#"\b(raw|cooked|sliced|peeled|boiled|fresh|dry|dried|ground|whole|skinless|shredded|grated|chopped|diced|ripe|unsweetened|plain|skimmed|roasted|toasted|grilled|steamed)\b"#, " ")] {
            n = n.replacingOccurrences(of: p, with: with, options: .regularExpression)
        }
        // a set, combo or platter is the dish it's named for, not the last thing that came with it ("Chirashi lunch set
        // … and 3 wagyu slices" is sushi, not a steak)
        if let r = n.range(of: #"\b(set|combo|platter)\b"#, options: .regularExpression), let head = last(in: String(n[..<r.lowerBound])) { return head }
        return last(in: n) ?? last(in: name.lowercased())
    }

    /// Words that are usually a flavour: they pick the icon only when nothing else in the name is a food ("Turtle chips
    /// matcha" was a cup of tea and "Sea salt & chardonnay wine vinegar crisps" a glass of wine; a strawberry is still one).
    static let flavours: Set<String> = ["matcha", "coffee", "chocolate", "vanilla", "strawberr", "mango", "coconut", "honey", "lemon", "lime",
                                        "orange", "banana", "ginger", "cherr", "peach", "apple", "blueberr", "berry", "wine", "salt", "cheese", "chilli", "chili",
                                        "sweet chilli", "garlic", "onion", "tomato", "pepper", "olive", "peanut butter"]

    private static func last(in n: String) -> String? {
        let ns = n as NSString
        var best: (e: String, end: Int, len: Int)?, food: (e: String, end: Int, len: Int)?
        for (e, words) in table where e != "🍽️" || best == nil {   // the plate (bowl, meal) only when nothing else is named; it's last
            for w in words {
                let esc = NSRegularExpression.escapedPattern(for: w)
                // "strawberr", "cherr": stems for berry and berries
                guard let rx = try? NSRegularExpression(pattern: w.hasSuffix("rr") ? "\\b\(esc)" : "\\b\(esc)(s|es)?\\b"),
                      let m = rx.matches(in: n, range: NSRange(location: 0, length: ns.length)).last else { continue }
                let end = m.range.location + m.range.length
                if best == nil || end > best!.end || (end == best!.end && m.range.length > best!.len) { best = (e, end, m.range.length) }
                if !flavours.contains(w), food == nil || end > food!.end || (end == food!.end && m.range.length > food!.len) { food = (e, end, m.range.length) }
            }
        }
        return (food ?? best)?.e
    }
}

/// Small uppercase labels above big numbers.
struct Eyebrow: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text.uppercased()).font(.caption.weight(.bold)).tracking(0.8).foregroundStyle(color)
    }
}

/// A pizza slice drawn to match the app's icons (SF Symbols has no pizza): crust, a line under it, and pepperoni cut out.
struct PizzaSlice: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        let top = r.minY + h * 0.24, left = r.minX + w * 0.06, right = r.maxX - w * 0.06, tip = CGPoint(x: r.midX, y: r.maxY)
        p.move(to: tip)
        p.addLine(to: CGPoint(x: left, y: top))
        p.addQuadCurve(to: CGPoint(x: right, y: top), control: CGPoint(x: r.midX, y: r.minY - h * 0.06))
        p.closeSubpath()
        // the line between crust and topping, cut out (even-odd fill)
        func side(_ y: CGFloat) -> CGFloat { (r.midX - left) * (r.maxY - y) / (r.maxY - top) }
        let y1 = top + h * 0.09, y2 = top + h * 0.15
        p.move(to: CGPoint(x: r.midX - side(y1) + w * 0.05, y: y1))
        p.addQuadCurve(to: CGPoint(x: r.midX + side(y1) - w * 0.05, y: y1), control: CGPoint(x: r.midX, y: y1 - h * 0.27))
        p.addLine(to: CGPoint(x: r.midX + side(y2) - w * 0.06, y: y2))
        p.addQuadCurve(to: CGPoint(x: r.midX - side(y2) + w * 0.06, y: y2), control: CGPoint(x: r.midX, y: y2 - h * 0.27))
        p.closeSubpath()
        for (x, y, d) in [(0.37, 0.50, 0.15), (0.60, 0.53, 0.13), (0.49, 0.71, 0.12)] as [(CGFloat, CGFloat, CGFloat)] {
            p.addEllipse(in: CGRect(x: r.minX + w * x - w * d / 2, y: r.minY + h * y - w * d / 2, width: w * d, height: w * d))
        }
        return p
    }
}

/// The app's logo mark, traced from the icon: a stadium ring cut by two slashes into a C and a D.
/// Measured on the 1199 px source (the mark spans 257...920 by 474...826), so it draws true at any size.
struct LogoMark: Shape {
    func path(in rect: CGRect) -> Path {
        let w0: CGFloat = 663, h0: CGFloat = 352, t: CGFloat = 89
        let s = min(rect.width / w0, rect.height / h0)
        let ox = rect.midX - w0 * s / 2, oy = rect.midY - h0 * s / 2
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + (x - 257) * s, y: oy + (y - 474) * s) }
        let outer = Path(roundedRect: CGRect(origin: p(257, 474), size: CGSize(width: w0 * s, height: h0 * s)), cornerRadius: h0 * s / 2)
        let inner = Path(roundedRect: CGRect(origin: p(257 + t, 474 + t), size: CGSize(width: (w0 - 2 * t) * s, height: (h0 - 2 * t) * s)),
                         cornerRadius: (h0 - 2 * t) * s / 2)
        // the slashes: parallel, 52 wide, the top one further right
        func slash(_ x: CGFloat, _ y: CGFloat, _ y1: CGFloat, _ y2: CGFloat) -> Path {
            let lx = { (yy: CGFloat) in x - 0.6 * (yy - y) }
            var g = Path()
            g.move(to: p(lx(y1), y1)); g.addLine(to: p(lx(y1) + 52, y1)); g.addLine(to: p(lx(y2) + 52, y2)); g.addLine(to: p(lx(y2), y2))
            g.closeSubpath()
            return g
        }
        return outer.subtracting(inner).subtracting(slash(597.5, 518, 440, 600)).subtracting(slash(527, 780, 700, 860))
    }
}

struct PizzaIcon: View {
    var size: CGFloat = 22
    var color: Color = Theme.warn
    var body: some View {
        PizzaSlice().fill(color, style: FillStyle(eoFill: true)).frame(width: size, height: size)
    }
}

/// Lifts the bottom of a screen clear of the keyboard by watching the keyboard itself, instead of SwiftUI's keyboard
/// safe area, which inside a sheet sometimes never updates (the chat box stayed under the keyboard) or never resets.
struct KeyboardLift: ViewModifier {
    @State private var keyboardTop: CGFloat?   // in screen points; nil when it's away

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let lift = keyboardTop.map { max(0, geo.frame(in: .global).maxY - $0) } ?? 0
            content.frame(width: geo.size.width, height: max(0, geo.size.height - lift), alignment: .top)
        }
        .ignoresSafeArea(.keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
            guard let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            let screen = UIScreen.main.bounds.height
            withAnimation(.snappy(duration: 0.25)) { keyboardTop = f.minY >= screen - 1 || f.height < 1 ? nil : f.minY }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(.snappy(duration: 0.25)) { keyboardTop = nil }
        }
    }
}

/// Watches the keyboard for a screen that places its own foot over it: where the keyboard's top is (screen points, nil
/// when it's away) and where the screen's own bottom is. The story's message box went by SwiftUI's keyboard safe area,
/// which in a full-screen cover sometimes isn't there: the box stayed under the keyboard until something made the
/// screen lay out again (a screenshot did, 9 Dec).
struct KeyboardWatch: ViewModifier {
    @Binding var top: CGFloat?
    @Binding var base: CGFloat

    func body(content: Content) -> some View {
        content
            // measured on the content itself, inside the ignore: outside it the frame is the one that stops at the
            // keyboard, so the bottom read as the keyboard's top and the lift came out nought (1.5.35)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { base = $0 }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
                guard let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                let screen = UIScreen.main.bounds.height
                withAnimation(.snappy(duration: 0.25)) { top = f.minY >= screen - 1 || f.height < 1 ? nil : f.minY }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(.snappy(duration: 0.25)) { top = nil }
            }
    }
}

/// For a list of boxes with a bar pinned over its foot. Locking the phone with the keyboard up could leave the
/// keyboard's safe area behind, squashing the whole list and stranding the bar mid-screen; so the list ignores the
/// keyboard and makes its own room: a bottom margin the keyboard's height, and the box being typed in scrolled clear.
struct KeyboardRoom: ViewModifier {
    var base: CGFloat
    @State private var height: CGFloat = 0
    @State private var field = Field()
    final class Field { weak var view: UITextField? }

    func body(content: Content) -> some View {
        GeometryReader { geo in
            content
                .contentMargins(.bottom, base + max(0, height - geo.safeAreaInsets.bottom), for: .scrollContent)
        }
        .ignoresSafeArea(.keyboard)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { n in
            guard let f = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            height = max(0, UIScreen.main.bounds.height - f.minY)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in height = 0 }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in reveal() }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            field.view = n.object as? UITextField
            if height > 0 { reveal() }
        }
        // put the keyboard away when the phone locks or the app goes behind, so nothing is left half-shown on return
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            height = 0
        }
    }

    /// Scrolls the box being typed in up until it clears the keyboard's top by a little, worked out from where the
    /// keyboard really is (scrollRectToVisible went by the list's own insets, and left the box half under it).
    private func reveal() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            guard let tf = field.view, tf.isFirstResponder, height > 0, let window = tf.window else { return }
            var v = tf.superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            guard let scroll = v as? UIScrollView else { return }
            let keyboardTop = window.bounds.height - height
            let over = tf.convert(tf.bounds, to: window).maxY + 16 - keyboardTop
            guard over > 0 else { return }
            let most = max(0, scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.height)
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: min(most, scroll.contentOffset.y + over)), animated: true)
        }
    }
}

extension View {
    func keyboardLift() -> some View { modifier(KeyboardLift()) }
    func keyboardRoom(_ base: CGFloat) -> some View { modifier(KeyboardRoom(base: base)) }

    /// Tapping into a box puts the cursor after the number, wherever the tap landed (the numbers sit on the right of
    /// a wide box, so a tap usually lands on the empty left and the cursor ended up in front of the digits).
    func cursorAtEnd() -> some View {
        onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) { n in
            guard let tf = n.object as? UITextField else { return }
            // after the tap has placed its own cursor
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                tf.selectedTextRange = tf.textRange(from: tf.endOfDocument, to: tf.endOfDocument)
            }
        }
    }

    /// Marks a screen that types: the Done bar itself comes from KeyboardDone, on every field in the app. (SwiftUI's
    /// keyboard toolbar went missing in sheets and on screens with more than one, so it's no longer used.)
    func keyboardDone() -> some View { self }
}

extension UIResponder {
    /// Whichever field has the keyboard, found by asking the first responder to name itself.
    @MainActor static weak var current: UIResponder?
    @objc func cdFindCurrent() { UIResponder.current = self }
}

/// A Done bar above every keyboard in the app: number keyboards have no return key, and this puts any keyboard away
/// (keeping what was typed). Fitted to each text field as it starts editing, so no screen can miss it.
@MainActor
enum KeyboardDone {
    static func install() {
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { n in
                let field = n.object
                MainActor.assumeIsolated { attach(field) }
            }
        }
        // and again as the keyboard comes up, in case SwiftUI put its own accessory back in between
        NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillShowNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                UIResponder.current = nil
                UIApplication.shared.sendAction(#selector(UIResponder.cdFindCurrent), to: nil, from: nil, for: nil)
                attach(UIResponder.current)
            }
        }
    }

    /// A chat box sitting right on the keyboard, with its own send button and tap-away: no bar between them.
    static var quiet = false

    private static let tag = 0xD0E   // marks our bar, so it's put on once

    /// Our bar off the field that has the keyboard, when it got one before its screen said it wants none.
    static func strip() {
        UIResponder.current = nil
        UIApplication.shared.sendAction(#selector(UIResponder.cdFindCurrent), to: nil, from: nil, for: nil)
        if let f = UIResponder.current as? UITextField, f.inputAccessoryView?.tag == tag { f.inputAccessoryView = nil; f.reloadInputViews() }
        else if let v = UIResponder.current as? UITextView, v.inputAccessoryView?.tag == tag { v.inputAccessoryView = nil; v.reloadInputViews() }
    }
    /// SwiftUI gives its text fields an (empty) accessory view of its own, so ours replaces whatever's there: nothing
    /// in the app uses SwiftUI's keyboard toolbar any more.
    private static func attach(_ field: Any?) {
        guard !quiet else { return }
        if let f = field as? UITextField, f.inputAccessoryView?.tag != tag { f.inputAccessoryView = bar(for: f); f.reloadInputViews() }
        else if let v = field as? UITextView, v.isEditable, v.inputAccessoryView?.tag != tag { v.inputAccessoryView = bar(for: v); v.reloadInputViews() }
    }

    private static func bar(for field: UIView) -> UIToolbar {
        let t = UIToolbar(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
        t.tag = tag
        // told which field it belongs to: the bar sits in the keyboard's window, outside the field's responder chain,
        // so an action sent up the chain from it never reached the field
        let done = UIBarButtonItem(title: "Done", primaryAction: UIAction { [weak field] _ in
            if let field, field.isFirstResponder { field.resignFirstResponder() }
            else { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
            // SwiftUI focus can hold on: the window gives it up too
            field?.window?.endEditing(true)
        })
        // plain on every colour: the same glass capsule with the word in the accent, never a filled one
        done.style = .plain
        done.tintColor = UIColor(Theme.accent)
        t.items = [UIBarButtonItem(systemItem: .flexibleSpace), done]
        t.sizeToFit()
        return t
    }
}

/// A light sweeping across something that's still loading. Still when Reduce Motion is on.
struct Shimmer: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var sweep = false
    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .white.opacity(0.09), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.6)
                        .offset(x: sweep ? g.size.width : -g.size.width * 0.6)
                }
                .allowsHitTesting(false).opacity(still ? 0 : 1)
            }
            .clipped()
            .onAppear { if !still { withAnimation(.linear(duration: 1.2).repeatForever(autoreverses: false)) { sweep = true } } }
            .accessibilityElement().accessibilityLabel("Loading")
    }
}
extension View { func shimmering() -> some View { modifier(Shimmer()) } }

/// Posts in a grid, on a profile and Explore: 3:4, three across, 2 pt apart, as Instagram has had them since 2025
/// (the owner, 5 Dec: "match the same size we'd see on our page like insta").
enum PostGrid {
    static let aspect: CGFloat = 3.0 / 4.0
}

/// The shapes of things on their way, shown where they'll be: nothing reads as empty while it's only loading.
enum Skeleton {
    static func bar(_ width: CGFloat, _ height: CGFloat = 12) -> some View {
        RoundedRectangle(cornerRadius: height / 2.5, style: .continuous).fill(Theme.track).frame(width: width, height: height)
    }
    /// A grid of tiles, three across: a profile's posts (PostGrid.aspect) or squares.
    static func grid(_ count: Int = 9, aspect: CGFloat = 1) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
            ForEach(0..<count, id: \.self) { _ in Rectangle().fill(Theme.track).aspectRatio(aspect, contentMode: .fit) }
        }
        .shimmering()
    }
    /// Rows of a round picture and two lines: people, chats.
    static func rows(_ count: Int = 6, picture: CGFloat = 44) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: 12) {
                    Circle().fill(Theme.track).frame(width: picture, height: picture)
                    VStack(alignment: .leading, spacing: 7) { bar(i % 2 == 0 ? 150 : 110, 13); bar(i % 2 == 0 ? 90 : 130, 10) }
                    Spacer(minLength: 0)
                }
            }
        }
        .shimmering()
    }
    /// Posts in the feed: who, the picture, a line under it. Each picture is a square the full width of the screen,
    /// measured: left to fit, two of them shared the height there was and came out half the width, at the left.
    static func posts(_ count: Int = 2) -> some View {
        GeometryReader { g in
            VStack(alignment: .leading, spacing: 22) {
                ForEach(0..<count, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            Circle().fill(Theme.track).frame(width: 38, height: 38)
                            VStack(alignment: .leading, spacing: 6) { bar(120, 12); bar(80, 10) }
                        }
                        .padding(.horizontal, 14)
                        Rectangle().fill(Theme.track).frame(width: g.size.width, height: g.size.width)
                        bar(190, 12).padding(.horizontal, 14)
                    }
                }
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
            .clipped()
        }
        .shimmering()
    }
}

extension View {
    /// Without the blur the system lays over the edges of a scrolling view (iOS 26 on): for full-screen pictures and
    /// video, which it only smears.
    @ViewBuilder func noScrollEdgeBlur() -> some View {
        if #available(iOS 26, *) { scrollEdgeEffectHidden(true, for: .all) } else { self }
    }
}

/// One line of text in so much width: when it's longer, it waits a moment, slides along to its end, waits, and comes
/// back, over and over, so all of it can be read where there's no room for it.
struct Marquee: View {
    let text: String
    var maxWidth: CGFloat
    @State private var full: CGFloat = 0
    @State private var along = false

    var body: some View {
        let over = max(0, full - maxWidth)
        Text(text).lineLimit(1).fixedSize()
            .background(GeometryReader { g in
                Color.clear.onAppear { full = g.size.width }.onChange(of: g.size.width) { _, w in full = w }
            })
            .offset(x: over > 1 && along ? -over : 0)
            .frame(width: full > 0 ? min(full, maxWidth) : nil, alignment: .leading)
            .clipped()
            .task(id: "\(text)|\(Int(over))") {
                along = false
                guard over > 1 else { return }
                let time = Double(over) / 28   // 28 points a second: slow enough to read
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.linear(duration: time)) { along = true }
                    try? await Task.sleep(for: .seconds(time + 1.6))
                    withAnimation(.easeOut(duration: 0.4)) { along = false }
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
            .accessibilityLabel(text)
    }
}
