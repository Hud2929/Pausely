import XCTest
@testable import Pausely

/// A purchase at a shop, a café or a delivery app is never offered as a subscription, whatever the catalog
/// holds under the same name. The catalog grew in 1.0.8 to names that are also those of places people buy
/// one-off things ("Blue Bottle Coffee", and "Deliveroo Plus", whose plain name is every Deliveroo order):
/// from then on a coffee at Blue Bottle and a Deliveroo order read as known subscriptions and started ticked
/// (ScreenshotHoldoutTests D4, V1 and Y1, failing since 1.0.8). Each name here is read as a bank prints it, on
/// a feed of card payments beside one real subscription.
final class OneOffMerchantTests: XCTestCase {

    typealias Item = ScreenshotParser.DetectedItem

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    private var now: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12))! }

    /// Shops, cafés, restaurants, grocers and delivery apps whose name the catalog also holds, alone or with a plan
    /// word after it, as their card payments print. Each one sells one-off things, and its name alone on a bank's row
    /// is a purchase.
    static let oneOffMerchants = [
        "Deliveroo", "DELIVEROO", "Blue Bottle Coffee", "SQ *BLUE BOTTLE COFFEE", "Peet's Coffee", "PEETS COFFEE",
        "Stumptown Coffee", "Verve Coffee", "Counter Culture Coffee", "Nespresso", "Pret A Manger", "Panera Bread",
        "Barnes & Noble", "Best Buy", "Kroger", "Albertsons", "Omaha Steaks", "Goldbelly", "Sam's Club",
        "BJ's Wholesale Club", "Glovo", "Wolt", "Gopuff", "Shipt", "Kobo", "Tripadvisor", "Starbucks", "NAVER",
    ]

    /// A bank's feed: a heading, the purchase and Netflix, each with its day and kind under it.
    private func feed(_ merchant: String) -> StatementShot {
        StatementShot(inks: [StatementInk("Transactions", y: 120, size: 40, bold: true)]
            + row(merchant, "-$12.40", y: 240, under: "20 Nov · Card payment")
            + row("NETFLIX.COM", "-$15.49", y: 370, under: "19 Nov · Card payment"))
    }

    private func row(_ name: String, _ amount: String, y: CGFloat, under: String) -> [StatementInk] {
        [StatementInk(name, y: y, bold: true), StatementInk(amount, y: y, right: true),
         StatementInk(under, y: y + 46, size: 26, muted: true)]
    }

    private func parse(_ shot: StatementShot) -> [Item] {
        ScreenshotParser.parse(pages: [shot.observations], defaultCurrency: "USD", now: now, calendar: calendar)
    }

    func testAPurchaseAtAShopOrACafeIsNeverOfferedAsASubscription() {
        for merchant in Self.oneOffMerchants {
            let items = parse(feed(merchant))
            let described = StatementCorpus.describe(items, calendar: calendar)
            let purchase = items.first { $0.amount == Decimal(string: "12.40") }
            if let purchase {
                XCTAssertFalse(ScreenshotImportSupport.isLikely(purchase), "\(merchant) is a purchase: \(described)")
                XCTAssertFalse(ScreenshotImportSupport.startsTicked(purchase, existing: nil, keptForLater: false),
                               "\(merchant) must not start ticked: \(described)")
            }
            let netflix = items.first { $0.name == "Netflix" }
            XCTAssertNotNil(netflix, "the feed is read beside \(merchant): \(described)")
            XCTAssertTrue(netflix.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? false,
                          "Netflix beside \(merchant) still starts ticked: \(described)")
        }
    }

    /// The same names on a list of subscriptions are subscriptions: a coffee plan from a roaster, a delivery pass.
    func testOnAListOfSubscriptionsTheSameNamesAreSubscriptions() {
        let items = ScreenshotParser.parse(lines: [
            "Subscriptions", "ACTIVE",
            "Blue Bottle Coffee", "$24.00/month", "Renews Dec 4, 2026",
            "Deliveroo Plus", "$3.49/month", "Renews Dec 9, 2026",
            "Kobo Plus", "$7.99/month", "Renews Dec 12, 2026",
            "Wolt+", "$9.99/month", "Renews Dec 15, 2026",
        ], defaultCurrency: "USD", now: now, calendar: calendar)
        let described = StatementCorpus.describe(items, calendar: calendar)
        for name in ["Blue Bottle Coffee", "Deliveroo Plus", "Kobo Plus", "Wolt+"] {
            let item = items.first { $0.name == name }
            XCTAssertNotNil(item, "\(name) is read: \(described)")
            XCTAssertTrue(item.map(ScreenshotImportSupport.isLikely) ?? false, "\(name) is a subscription there: \(described)")
            XCTAssertTrue(item.map { ScreenshotImportSupport.startsTicked($0, existing: nil, keptForLater: false) } ?? false,
                          "\(name) starts ticked there: \(described)")
        }
    }
}
