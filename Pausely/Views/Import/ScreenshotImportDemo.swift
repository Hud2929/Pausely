#if DEBUG
import CoreGraphics
import Foundation

/// The screenshot importer's demo states (`--demo-screenshot-import=…`). `bank` is what the real parser makes of a
/// bank's feed, so a capture of it shows what the parser returns and not rows made by hand.
enum ScreenshotImportDemo {

    /// Rows made by hand, as an Apple Subscriptions screenshot gives them (`results`; the UI tests read these).
    static func results(currency: String, now: Date = Date()) -> [ScreenshotParser.DetectedItem] {
        let cal = Calendar.billing
        let inFourteen = cal.date(byAdding: .day, value: 14, to: now)
        let inFive = cal.date(byAdding: .day, value: 5, to: now)
        let inNine = cal.date(byAdding: .day, value: 9, to: now)
        // At the money's own level (`DemoSubscriptions.priceLevel`): Paramount+ at ¥13 read as a mistake.
        func price(_ figure: String) -> Decimal? { Decimal(string: figure).map { $0 * DemoSubscriptions.priceLevel(in: currency) } }
        // Services the catalog knows, as the parser marks them (R20): they start ticked.
        let rows: [ScreenshotParser.DetectedItem] = [
            ScreenshotParser.DetectedItem(id: "paramount+", name: "Paramount+", category: "Entertainment",
                                          amount: price("12.99"), currency: currency,
                                          frequency: .monthly, renewalDate: inFourteen, trialEndsAt: nil, isCancelled: false,
                                          paymentMethod: "Apple"),
            ScreenshotParser.DetectedItem(id: "headspace", name: "Headspace", category: "Health & Fitness",
                                          amount: price("69.99"), currency: currency,
                                          frequency: .yearly, renewalDate: inFive, trialEndsAt: inFive, isCancelled: false,
                                          paymentMethod: "Apple"),
            ScreenshotParser.DetectedItem(id: "dropbox", name: "Dropbox", category: "Cloud Storage",
                                          amount: price("11.99"), currency: currency,
                                          frequency: .monthly, renewalDate: inNine, trialEndsAt: nil, isCancelled: false,
                                          paymentMethod: "Apple"),
            ScreenshotParser.DetectedItem(id: "hulu", name: "Hulu", category: "Entertainment",
                                          amount: price("18.99"), currency: currency,
                                          frequency: .monthly, renewalDate: nil, trialEndsAt: nil, isCancelled: true,
                                          paymentMethod: "Apple"),
        ]
        return rows.map { row in
            var known = row
            known.knownService = true
            return known
        }
    }

    /// What the parser reads from a bank's list of recurring payments (`recurring`): two services the catalog knows,
    /// ticked; a gym and a cloud drive it does not, listed unticked for the person to choose; and a water bill.
    static func recurring(currency: String, rates: CurrencyRates, now: Date = Date()) -> [ScreenshotParser.DetectedItem] {
        let cal = Calendar.billing
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = cal
        day.timeZone = cal.timeZone
        day.dateFormat = "d MMM"
        func next(_ count: Int) -> String { day.string(from: cal.date(byAdding: .day, value: count, to: now) ?? now) }
        func dollars(_ amount: String) -> String {
            "-" + MoneyFormat.string(Decimal(string: amount) ?? 0, "USD", locale: Locale(identifier: "en_US"))
        }
        let rows: [(name: String, amount: String, detail: String)] = [
            ("Netflix", "15.49", "Monthly · next \(next(4))"),
            ("Spotify", "11.99", "Monthly · next \(next(9))"),
            ("Lumen Fitness", "39.00", "Monthly · next \(next(15))"),
            ("Brightline Cloud", "2.99", "Monthly · next \(next(20))"),
            ("Northside Water", "48.20", "Monthly · next \(next(24))"),
        ]
        var y: CGFloat = 0.9
        var out: [ScreenshotParser.TextObservation] = [.init(text: "Recurring payments", boundingBox: CGRect(x: 0.05, y: y, width: 0.5, height: 0.02))]
        y -= 0.07
        for row in rows {
            out.append(.init(text: row.name, boundingBox: CGRect(x: 0.05, y: y, width: 0.45, height: 0.016)))
            out.append(.init(text: dollars(row.amount), boundingBox: CGRect(x: 0.75, y: y, width: 0.2, height: 0.016)))
            out.append(.init(text: row.detail, boundingBox: CGRect(x: 0.05, y: y - 0.024, width: 0.45, height: 0.013)))
            y -= 0.07
        }
        return ScreenshotParser.parse(pages: [out], defaultCurrency: currency, now: now, rates: rates)
    }

    /// What the parser reads from a US bank's feed (`bank`): the balance, dates over groups of rows, two known
    /// services, a gym charged a month apart twice, three shop purchases, a bill and a salary.
    static func bank(currency: String, rates: CurrencyRates, now: Date = Date()) -> [ScreenshotParser.DetectedItem] {
        ScreenshotParser.parse(pages: [bankFeed(now: now)], defaultCurrency: currency, now: now, rates: rates)
    }

    /// What the parser reads from Apple's list of subscriptions (`apple`: no price on any row, as Apple may draw it;
    /// `apple-priced`: a price on each), with the usual prices filled where the price book has exactly one, as a scan
    /// does. Apple Music and Disney+ have one in the US; iCloud+ has several plans and waits for the person; Max expired.
    static func apple(priced: Bool, currency: String, rates: CurrencyRates, now: Date = Date()) -> [ScreenshotParser.DetectedItem] {
        let cal = Calendar.billing
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = cal
        day.timeZone = cal.timeZone
        day.dateFormat = "MMMM d, yyyy"
        func on(_ count: Int) -> String { day.string(from: cal.date(byAdding: .day, value: count, to: now) ?? now) }
        func dollars(_ amount: String) -> [String] {
            priced ? [MoneyFormat.string(Decimal(string: amount) ?? 0, "USD", locale: Locale(identifier: "en_US")) + "/month"] : []
        }
        let lines = ["Subscriptions", "ACTIVE"]
            + ["Apple Music", "Individual"] + dollars("10.99") + ["Renews \(on(12))"]
            + ["Disney+", "Disney+ (With Ads)"] + dollars("11.99") + ["Renews \(on(4))"]
            + ["iCloud+", "200 GB"] + dollars("2.99") + ["Renews \(on(20))"]
            + ["INACTIVE", "Max", "Ad-Free (Monthly)", "Expired \(on(-20))"]
        let read = ScreenshotParser.parse(lines: lines, defaultCurrency: currency, now: now, rates: rates)
        return ScreenshotImportSupport.withUsualPrices(read, region: PriceAdvice.deviceRegion, rates: rates, now: now)
    }

    /// A list that already holds two of the feed's services (`bank-listed`): Netflix at another price, so the row offers
    /// the change, and Spotify at the very same price, so there is nothing to add. Both have their renewal date.
    static func listed(matching items: [ScreenshotParser.DetectedItem], now: Date = Date()) -> [Subscription] {
        let renews = Calendar.billing.date(byAdding: .day, value: 12, to: now)
        return items.compactMap { item -> Subscription? in
            guard let amount = item.amount, item.name == "Netflix" || item.name == "Spotify" else { return nil }
            let listedAmount = item.name == "Netflix" ? amount - 2 : amount
            return Subscription(name: item.name, category: item.category, amount: listedAmount, currency: item.currency,
                                billingFrequency: .monthly, nextBillingDate: renews)
        }
    }

    /// The row `bank-editing` opens the editor on, and `bank-edited` shows corrected.
    static let correctedRow = "Corner Gym"

    /// The correction `bank-edited` makes: the gym named as the person knows it ("planet fitness", which the catalog
    /// writes as Planet Fitness), and its last charge a day ago rather than six.
    static func correction(of row: ScreenshotParser.DetectedItem, now: Date = Date()) -> ScreenshotRowEdit {
        var edit = ScreenshotRowEdit(row, now: now)
        edit.name = "planet fitness"
        edit.date = Calendar.billing.date(byAdding: .day, value: -1, to: now)
        return edit
    }

    /// The feed as Vision returns it: one box per run of text, names on the left, amounts against the right edge.
    static func bankFeed(now: Date) -> [ScreenshotParser.TextObservation] {
        let cal = Calendar.billing
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = cal
        day.timeZone = cal.timeZone
        day.dateFormat = "MMM d, yyyy"
        func daysAgo(_ count: Int) -> String { day.string(from: cal.date(byAdding: .day, value: -count, to: now) ?? now) }
        // Amounts as a US bank writes them, whatever the reader's own currency (a bare "$" is read as theirs).
        func dollars(_ amount: String, sign: String = "-") -> String {
            sign + MoneyFormat.string(Decimal(string: amount) ?? 0, "USD", locale: Locale(identifier: "en_US"))
        }
        let rows: [(left: String, right: String?, isGroup: Bool)] = [
            ("Checking ...4821", nil, false),
            ("Available balance", dollars("2340.11", sign: ""), false),
            ("Today", nil, true),
            ("NETFLIX.COM", dollars("15.49"), false),
            ("STARBUCKS STORE 04512", dollars("5.25"), false),
            (daysAgo(3), nil, true),
            ("SPOTIFY USA", dollars("11.99"), false),
            ("ACME INC PAYROLL", dollars("1850.00", sign: "+"), false),
            ("SHELL OIL 57442", dollars("48.20"), false),
            (daysAgo(6), nil, true),
            ("CORNER GYM", dollars("40.00"), false),
            ("HYDRO ONE", dollars("96.20"), false),
            ("TARGET 00012345", dollars("32.17"), false),
            (daysAgo(36), nil, true),
            ("CORNER GYM", dollars("40.00"), false),
        ]
        var y: CGFloat = 0.9
        var out: [ScreenshotParser.TextObservation] = []
        for row in rows {
            // A date sits close over the rows it heads, farther from the row above it.
            if row.isGroup { y -= 0.03 }
            out.append(.init(text: row.left, boundingBox: CGRect(x: 0.05, y: y, width: 0.5, height: 0.016)))
            if let right = row.right {
                out.append(.init(text: right, boundingBox: CGRect(x: 0.75, y: y, width: 0.2, height: 0.016)))
            }
            y -= row.isGroup ? 0.03 : 0.05
        }
        return out
    }
}
#endif
