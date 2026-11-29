import Foundation

/// The services a bank's row names, as the catalog knows them (G1 and the guards on it, G5 to G8): a service named anywhere
/// in the row, only with what banks add after it, under the names Japanese and Arabic banks print, with short capitals kept,
/// and never a shop's purchase made under a name the catalog shares with an ordinary word.
extension ScreenshotParser {
    // MARK: - A known service named anywhere in a bank's row

    /// One way of writing a service the catalog knows: its words in order, whether its name has a "+" (which the row
    /// must then show, as "+" or "plus"), and what to call it.
    private struct ServiceWords { let words: [String]; let plus: Bool; let name: String }

    /// A plan's tier after a service's name ("ChatGPT Plus", "Spotify Premium"): the name without it is the same service.
    /// Not "membership" or "subscription": "Costco Membership" without it is a shop.
    private static let tierWords: Set<String> = ["pro", "plus", "premium", "basic", "standard", "family", "individual", "student",
                                                 "duo", "ultra", "max", "personal", "team", "starter"]

    /// A row or a name as it is matched: half-width katakana as full-width, no accents, lower case.
    private static func folded(_ text: String) -> String {
        text.precomposedStringWithCompatibilityMapping.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// The words of a folded row or name: runs of letters and digits, and each "+" on its own, with where each ends.
    private static func tokens(_ folded: String) -> [(word: String, end: String.Index)] {
        var out: [(word: String, end: String.Index)] = [], word = ""
        for index in folded.indices {
            let character = folded[index]
            if character.isLetter || character.isNumber { word.append(character); continue }
            if !word.isEmpty { out.append((word, index)); word = "" }
            if character == "+" { out.append(("+", folded.index(after: index))) }
        }
        if !word.isEmpty { out.append((word, folded.endIndex)) }
        return out
    }

    static func runs(_ text: String) -> [String] { tokens(folded(text)).map(\.word) }

    /// What a bank adds after a service's name: a plan or tier, a company's form, "com" (G5).
    private static let wordsBanksAdd: Set<String> = [
        "premium", "plus", "pro", "family", "student", "basic", "standard", "annual", "yearly", "monthly", "membership",
        "subscription", "subscr", "abo", "abonnement", "suscripcion", "mitgliedschaft", "individual", "duo", "personal", "team",
        "starter", "ultra", "max", "plan", "vip", "ads", "with",
        "inc", "llc", "ltd", "limited", "gmbh", "ab", "bv", "sa", "sas", "sl", "srl", "pty", "plc", "co", "corp", "international",
        "intl", "com", "dr", "cr", "db",
        // What the product is, as a bank prints it after the name ("TIDAL MUSIC", "PEACOCK TV").
        "music", "tv", "video", "app", "streaming", "digital", "online",
    ]

    /// Whether everything after a service's name in a row is what banks add there (G5): a plan or a company's form, a
    /// country or a region code with up to three words of its town before it, or a reference ("P1A2B3", "ADBL.CO/PYMT",
    /// "netflix@icici"). Anything else, and the service's name is a word in another business's ("PANDORA JEWELRY 0412").
    private static func onlyWhatBanksAdd(_ rest: Substring) -> Bool {
        let isReference = { (word: String) in word.contains(where: { $0.isNumber || "./@*#+".contains($0) }) }
        let words = rest.split(whereSeparator: \.isWhitespace).map(String.init)
            .map { (word: $0, plain: $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols))) }
            .filter { !$0.plain.isEmpty }
        // The town before a region code at the end: a plain word, not a reference ("/mo" is per month, not Missouri), and
        // not a company's form ("PIZZA CO" is a company, not Colorado).
        let regionLast = words.last.map { !isReference($0.word) && regionCodes.contains($0.plain.uppercased()) && !wordsBanksAdd.contains($0.plain) } == true
        let town = regionLast ? min(2, words.count - 1) : 0
        for (index, word) in words.enumerated() {
            if isReference(word.word) || wordsBanksAdd.contains(word.plain) || countries.contains(word.plain) { continue }
            if regionCodes.contains(word.plain.uppercased()), index == words.count - 1 { continue }
            if index < words.count - 1, index >= words.count - 1 - town { continue }
            return false
        }
        return true
    }

    /// The catalog's one-word names that are also an ordinary word, or the name of a shop or a brand that sells one-off
    /// things (G8), decided one by one from the catalog's 248 one-word names. For these, a town or a store's number in
    /// the row means a shop, unless something in it says subscription (`sharedNameMeansTheService`).
    static let sharedNames: [String] = [
        "Abode", "Audible", "Beacons", "Box", "Brilliant", "Bumble", "CLEAR", "Calm", "Carvana", "Coda", "Copilot", "Costco",
        "Crave", "Cursor", "Drip", "Dropout", "Ecobee", "Factor", "Ghost", "Greenhouse", "Hallow", "Hinge", "Hopper",
        "Hostelworld", "Jump", "Keeper", "Keeps", "Lattice", "Lemonade", "Lever", "Lime", "Linear", "Loom", "Max", "Medium",
        "Molekule", "Nebula", "Notion", "Oura", "Pandora", "Peacock", "Peloton", "Pi", "Prodigy", "Progressive", "Remote",
        "Rover", "Runway", "Sanctuary", "Sentry", "Shortcut", "Sketch", "Slack", "Thistle", "Tidal", "Tinder", "Twitch",
        "Visible", "Warp", "Whistle", "Whoop", "Wired", "Zoom",
    ]
    private static let sharedNameSet = Set(sharedNames.map { $0.lowercased() })

    /// What says a row is a subscription: a repeat word, a tier or plan word.
    private static let subscriptionWords: Set<String> = tierWords.union([
        "annual", "yearly", "monthly", "membership", "subscription", "subscr", "abo", "abonnement", "suscripcion", "mitgliedschaft",
        "plan", "vip", "recurring", "autopay",
    ])

    /// Whether a row that names a shared name (`sharedNames`) means the service (G8). Not when the row carries a shop's
    /// signs, a town in front of a region code or a bare store number ("PANDORA 1234 NEW YORK NY", "PANDORA JEWELRY NY"),
    /// and nothing that says subscription: a repeat or tier word, the bank's direct-debit or recurring words (`repeats`), a
    /// dotted address right after the name ("MEDIUM.COM"), or a billing prefix's star ("APL*PANDORA").
    static func sharedNameMeansTheService(_ service: String, raw: String, repeats: Bool) -> Bool {
        let name = service.lowercased()
        guard let shared = sharedNameSet.first(where: { name == $0 || name.hasPrefix($0 + " ") }) else { return true }
        let words = raw.split(whereSeparator: \.isWhitespace).map(String.init)
        let plain = words.map { $0.trimmingCharacters(in: .punctuationCharacters) }.filter { !$0.isEmpty }
        let town = plain.count >= 3 && plain.last.map { $0 == $0.uppercased() && regionCodes.contains($0) } == true
        let storeNumber = words.contains { $0.range(of: #"^#?\d{3,}$"#, options: .regularExpression) != nil }
        guard town || storeNumber else { return true }
        if repeats || runs(raw).contains(where: subscriptionWords.contains) { return true }
        if folded(raw).contains(shared + ".") { return true }
        return raw.range(of: #"^(?:APL|GOOGLE|PAYPAL|SQ|SP|TST|STRIPE|PP)\s*\*"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The names Japanese and Arabic banks print for the services people pay for most, each pointing at a service the
    /// catalog has (G6), longest first.
    private static let otherSpellings: [(spelling: String, name: String)] = [
        ("ニンテンドースイッチオンライン", "Nintendo Switch Online"), ("プレイステーションプラス", "PlayStation Plus"),
        ("ユーチューブプレミアム", "YouTube Premium"), ("キンドルアンリミテッド", "Kindle Unlimited"), ("アップルミュージック", "Apple Music"),
        ("ネットフリックス", "Netflix"), ("アマゾンプライム", "Amazon Prime"), ("ディズニープラス", "Disney+"), ("スポティファイ", "Spotify"),
        ("ユーネクスト", "U-NEXT"), ("オーディブル", "Audible"), ("ダゾーン", "DAZN"), ("フールー", "Hulu"), ("アベマ", "ABEMA"),
        ("アドビ", "Adobe"),
        ("يوتيوب بريميوم", "YouTube Premium"), ("أمازون برايم", "Amazon Prime"), ("ديزني بلس", "Disney+"), ("أبل ميوزك", "Apple Music"),
        ("نتفليكس", "Netflix"), ("سبوتيفاي", "Spotify"), ("أنغامي", "Anghami"), ("شاهد", "Shahid"),
    ]

    /// Spellings that are also everyday words inside longer ones ("شاهد", to watch, is in "مشاهدة", viewing): the service's
    /// name only as a word of its own.
    private static let wholeWordSpellings: Set<String> = ["شاهد"]

    /// A row or a name with any of those spellings in it written the catalog's way ("ﾈｯﾄﾌﾘｯｸｽ" is Netflix); nil when it has none.
    static func latinSpelling(_ text: String) -> String? {
        // Most names are plain ASCII, with nothing to rewrite: they are not normalized at all.
        guard text.unicodeScalars.contains(where: { !$0.isASCII }) else { return nil }
        var out = text.precomposedStringWithCompatibilityMapping, changed = false
        for entry in otherSpellings where out.contains(entry.spelling) {
            if wholeWordSpellings.contains(entry.spelling) {
                let word = #"(?<!\p{L})"# + NSRegularExpression.escapedPattern(for: entry.spelling) + #"(?!\p{L})"#
                guard out.range(of: word, options: .regularExpression) != nil else { continue }
                out = out.replacingOccurrences(of: word, with: " \(entry.name) ", options: .regularExpression)
            } else {
                out = out.replacingOccurrences(of: entry.spelling, with: " \(entry.name) ")
            }
            changed = true
        }
        return changed ? out.split(whereSeparator: \.isWhitespace).joined(separator: " ") : nil
    }

    /// Short words a bank writes in capitals, which keep them when its descriptor is put in title case (G7).
    private static let shortCapitals = ["TV", "UK", "US", "USA", "EU", "UAE", "VIP", "ATM", "HBO", "BBC", "ITV", "ESPN", "DAZN", "AMC",
                                        "NBA", "NFL", "NHL", "MLB", "UFC", "VPN", "AI", "NYT", "WSJ", "GB", "TB", "PC"]

    private static let shortCapitalWords = try? NSRegularExpression(
        pattern: "(?<![A-Za-z])(?:" + shortCapitals.joined(separator: "|") + ")(?![A-Za-z])", options: .caseInsensitive)

    static func keepingCapitals(_ name: String) -> String {
        guard let regex = shortCapitalWords else { return name }
        let ns = NSMutableString(string: name)
        for match in regex.matches(in: name, range: NSRange(location: 0, length: ns.length)).reversed() {
            ns.replaceCharacters(in: match.range, with: ns.substring(with: match.range).uppercased())
        }
        return ns as String
    }

    // MARK: - A bank's descriptor made a name (N1 to N3)

    /// N1: the apostrophe a bank loses: a lone "S" after a word of two letters or more is that word's "'s" ("TRADER JOE S").
    /// Never an "S" that starts the name, nor one after a single letter ("M S").
    private static let lostApostrophe = try? NSRegularExpression(pattern: #"(?<=\p{L}\p{L})\s+([Ss])(?=\s|$)"#)

    static func withPossessives(_ name: String) -> String {
        guard name.contains(" S") || name.contains(" s"), let regex = lostApostrophe else { return name }
        let ns = NSMutableString(string: name)
        for match in regex.matches(in: name, range: NSRange(location: 0, length: ns.length)).reversed() {
            ns.replaceCharacters(in: match.range, with: "'" + ns.substring(with: match.range(at: 1)))
        }
        return ns as String
    }

    /// N3: a company's legal form at the end of a name, with or without its dots ("ORANGE SA", "ACME PTY LTD", "Heinz B.V."):
    /// never the last word left, and never when the catalog's own name ends in it.
    private static let legalForms: Set<String> = [
        "inc", "llc", "llp", "lp", "ltd", "limited", "corp", "corporation", "co", "gmbh", "mbh", "ag", "kg", "se", "nv", "bv", "sa",
        "sas", "sarl", "sl", "srl", "spa", "ab", "oy", "oyj", "as", "asa", "aps", "pty", "plc", "pte", "bhd", "kk"]
    private static func formKey(_ word: Substring) -> String {
        word.filter { $0 != "." && $0 != "," }.lowercased()
    }
    private static let catalogNamesWithAForm: Set<String> = Set(
        (MerchantCatalog.builtin.profiles.map(\.displayName) + CatalogData.entries.map(\.name)).filter { name in
            let words = name.split(separator: " ")
            return words.count >= 2 && words.last.map { legalForms.contains(formKey($0)) } == true
        }.map { $0.lowercased() })

    static func withoutLegalForm(_ name: String) -> String {
        guard let space = name.lastIndex(of: " "), legalForms.contains(formKey(name[name.index(after: space)...])) else { return name }
        var words = name.split(separator: " ")
        while words.count >= 2, let last = words.last, legalForms.contains(formKey(last)),
              !catalogNamesWithAForm.contains(words.joined(separator: " ").lowercased()) {
            words.removeLast()
            // "& Co.": the "&" goes with it.
            while words.count >= 2, let tail = words.last, tail.allSatisfy({ "&,+".contains($0) }) { words.removeLast() }
        }
        return words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: ", "))
    }

    /// N2 and G7: a descriptor in capitals put into title case. A word with no vowel keeps its capitals ("SNCF", "KFC",
    /// "BMW"), as do the short capitals a bank writes ("HBO"); words with a vowel are title-cased, "Mc" keeps the capital
    /// after it ("McDonald's"), and an apostrophe's "s" stays small. Not capitals: the words where "y" is the vowel, titles,
    /// and the abbreviations a bank shortens words to ("WHOLEFDS MKT" is "Wholefds Mkt").
    private static let wordsWithY: Set<String> = [
        "gym", "gyms", "sky", "fly", "dry", "by", "my", "spy", "try", "cry", "fry", "shy", "sly", "why", "wry", "lynx", "myth", "hymn",
        "rhythm", "synth", "crypt", "nymph", "sync", "psych", "mr", "mrs", "ms", "dr", "st", "jr", "sr",
        "mkt", "mkts", "pmt", "pmts", "pymt", "pymts", "svc", "svcs", "intl", "dept", "govt", "blvd", "hwy", "ctr", "mgmt", "mtg", "pkg"]

    static func titleCased(_ name: String) -> String {
        let titled = name.components(separatedBy: " ").map { word -> String in
            let folded = word.folding(options: .diacriticInsensitive, locale: nil).lowercased()
            let noVowel = word.count >= 2 && word.allSatisfy(\.isLetter) && !folded.contains(where: { "aeiou".contains($0) })
            return noVowel && !wordsWithY.contains(folded) ? word : word.capitalized
        }.joined(separator: " ")
        var kept = keepingCapitals(titled)
        if kept.contains("'S") { kept = kept.replacingOccurrences(of: #"'S(?!\p{L})"#, with: "'s", options: .regularExpression) }
        var characters = Array(kept)
        for index in characters.indices.dropLast(2) where characters[index] == "M" && characters[index + 1] == "c"
            && characters[index + 2].isLowercase && (index == 0 || !characters[index - 1].isLetter) {
            characters[index + 2] = Character(characters[index + 2].uppercased())
        }
        return String(characters)
    }

    /// The catalog's subscription services by the first word of each way of writing them, built once: every name whole,
    /// and without the tier after it, as `ServiceName.same` treats them ("ChatGPT Plus" is also "ChatGPT"). Left out:
    /// shops that also sell one-off things (`.mixedCommerce`, and a shop's membership named by the shop alone, "Costco":
    /// its name is on every receipt there), and a single word shorter than five letters, which is a service only when it
    /// is the whole name, as `resolveService` already reads it ("MAX MUSTERMANN" is not Max).
    private static let servicesByFirstWord: [String: [ServiceWords]] = {
        let catalog = MerchantCatalog.builtin.extending(with: CatalogData.entries.map { ($0.name, $0.category.displayName, $0.cancellationURL) })
        let shops = Set(catalog.profiles.filter { $0.kind == .mixedCommerce }.map { runs($0.displayName).joined(separator: " ") })
        var index: [String: [ServiceWords]] = [:], seen: Set<String> = []
        for profile in catalog.profiles where profile.kind != .mixedCommerce {
            let plus = profile.displayName.contains("+")
            let whole = runs(profile.displayName).filter { $0 != "+" }
            if whole.count == 1, !plus, SubscriptionCategory.matching(profile.category) == .shopping { continue }
            var core = whole
            while core.count > 1, let last = core.last, tierWords.contains(last) { core.removeLast() }
            for words in [whole, core] {
                guard let first = words.first, !(words.count == 1 && first.count < 5),
                      plus || !shops.contains(words.joined(separator: " ")),
                      seen.insert(words.joined(separator: " ") + (plus ? "+" : "")).inserted else { continue }
                let name = words == whole ? profile.displayName : spelled(words.joined(separator: " "), as: profile.displayName)
                index[first, default: []].append(ServiceWords(words: words, plus: plus, name: name))
            }
        }
        return index
    }()

    /// The catalog's subscription service named inside a bank's row ("Dd Netflix", "UPI/NETFLIX COM/netflix@icici",
    /// "OPENAI *CHATGPT SUBSCR"): all the words of one of its names next to each other in the row, in order. The longest
    /// name wins. A name written with "+" needs "+" or "plus" after it ("DISNEY PLUS" is Disney+, "WALMART SUPERCENTER"
    /// is not Walmart+).
    static func serviceInRow(_ raw: String, repeats: Bool = false) -> String? {
        let text = folded(latinSpelling(raw) ?? raw)
        let found = tokens(text), words = found.map(\.word)
        var best: ServiceWords?
        for (start, token) in words.enumerated() {
            for candidate in servicesByFirstWord[token] ?? [] where candidate.name.count > (best?.name.count ?? 0) {
                guard start + candidate.words.count <= words.count,
                      Array(words[start..<(start + candidate.words.count)]) == candidate.words else { continue }
                var last = start + candidate.words.count - 1
                if candidate.plus {
                    guard last + 1 < words.count, words[last + 1] == "+" || words[last + 1] == "plus" else { continue }
                    last += 1
                }
                // What stands in front of the name is the bank's; what follows it must be only what banks add (G5).
                guard onlyWhatBanksAdd(text[found[last].end...]), sharedNameMeansTheService(candidate.name, raw: raw, repeats: repeats) else { continue }
                best = candidate
            }
        }
        return best?.name
    }

    /// A row's words without its amount, for `serviceInRow`: the amount is not a word a bank adds after a name.
    static func withoutAmount(_ text: String, _ price: PriceMatch?) -> String {
        guard let price else { return text }
        return (text as NSString).replacingCharacters(in: NSUnionRange(price.earliestRange, price.latestRange), with: " ")
    }

    /// A bank row's service: its cleaned name as `resolveService` reads it, or, when that is not a service the catalog
    /// knows, the subscription service named anywhere in the row's own words. Never called on money in.
    static func resolveBankRow(_ name: String, raw: String, repeats: Bool = false, catalog: MerchantCatalog)
        -> (name: String, category: String, isKnown: Bool, isSubscription: Bool) {
        let resolved = resolveService(name, catalog: catalog)
        // A shared name with a shop's signs is the shop's: an other charge under the row's own name (G8).
        if resolved.isKnown, !sharedNameMeansTheService(resolved.name, raw: raw, repeats: repeats) {
            return (name, SubscriptionCategory.other.displayName, false, false)
        }
        guard !resolved.isKnown, let service = serviceInRow(raw, repeats: repeats) else { return resolved }
        let found = resolveService(service, catalog: catalog)
        return found.isKnown ? found : resolved
    }
}
