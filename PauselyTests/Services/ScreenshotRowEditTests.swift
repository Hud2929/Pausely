import XCTest
@testable import Pausely

/// A1 (2026-11-29): every field of a review row can be corrected. A new name is matched against the catalog again and is
/// the name the list is checked against; a charge's day is never after today and a day to come never before it; a day can
/// be cleared or added; and no edit moves a row between the likely subscriptions and "Other charges".
/// A3: Shahid, Anghami, U-NEXT and ABEMA are in the catalog, read from their Arabic and Japanese spellings.
@MainActor
final class ScreenshotRowEditTests: XCTestCase {

    private typealias Item = ScreenshotParser.DetectedItem

    private let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/Toronto")!
        return cal
    }()

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// Monday 23 November 2026.
    private var now: Date { day(2026, 11, 23) }
    private let catalog = ScreenshotParser.serviceCatalog()

    private func row(_ name: String, amount: String? = "40.00", category: String = SubscriptionCategory.other.displayName,
                     renewal: Date? = nil, trialEnds: Date? = nil, seenOn: [Date] = [], doubt: ScreenshotParser.Doubt? = nil,
                     paymentMethod: String? = nil) -> Item {
        Item(id: name.lowercased(), name: name, category: category, amount: amount.flatMap { Decimal(string: $0) }, currency: "USD",
             frequency: .monthly, renewalDate: renewal, trialEndsAt: trialEnds, isCancelled: false, paymentMethod: paymentMethod,
             doubt: doubt, periodAssumed: true, seenOn: seenOn)
    }

    private func edited(_ item: Item, among rows: [Item]? = nil, _ change: (inout ScreenshotRowEdit) -> Void) -> Item {
        var edit = ScreenshotRowEdit(item, now: now, calendar: calendar)
        change(&edit)
        return edit.applied(to: item, among: rows ?? [item], catalog: catalog, now: now, calendar: calendar)
    }

    // MARK: - The name

    func testANewNameIsMatchedToTheCatalog() {
        let gym = row("Corner Gym", seenOn: [day(2026, 11, 17)])
        let out = edited(gym) { $0.name = "  planet   fitness " }
        XCTAssertEqual(out.name, "Planet Fitness", "the catalog's own name, so its logo and its cancel page")
        XCTAssertEqual(out.category, ScreenshotParser.resolveService("Planet Fitness", catalog: catalog).category, "as a scan files it")
        XCTAssertEqual(out.id, "planet fitness")
        XCTAssertEqual(out.amount, gym.amount)
        XCTAssertEqual(out.seenOn, gym.seenOn, "an untouched day stays as it was read")
    }

    func testAnUnknownNameIsKeptAsTypedAndTakesNoCategoryFromTheServiceItReplaces() {
        let netflix = row("Netflix", category: SubscriptionCategory.entertainment.displayName)
        let out = edited(netflix) { $0.name = " Tom's   Climbing Wall" }
        XCTAssertEqual(out.name, "Tom's Climbing Wall")
        XCTAssertEqual(out.category, SubscriptionCategory.other.displayName)
        let shop = row("Corner Store", category: SubscriptionCategory.food.displayName)
        XCTAssertEqual(edited(shop) { $0.name = "Corner Deli" }.category, shop.category, "an unknown name for an unknown one keeps it")
    }

    func testTheListIsCheckedUnderTheNewName() {
        let listed = [Subscription(name: "Planet Fitness", category: "Gym", amount: 40, currency: "USD", billingFrequency: .monthly,
                                   nextBillingDate: day(2026, 12, 17))]
        let gym = row("Corner Gym", seenOn: [day(2026, 11, 17)])
        XCTAssertNil(ScreenshotImportSupport.listed(gym, in: listed))
        let renamed = edited(gym) { $0.name = "planet fitness" }
        let existing = ScreenshotImportSupport.listed(renamed, in: listed)
        XCTAssertEqual(existing?.name, "Planet Fitness")
        XCTAssertFalse(ScreenshotImportSupport.startsTicked(renamed, existing: existing, keptForLater: false),
                       "the same price as the listed one adds nothing")
        let detail = ScreenshotImportSupport.detailLine(for: renamed, existing: existing, fillsDate: false, updatesPrice: false,
                                                        keptForLater: false)
        XCTAssertTrue(detail?.contains(L10n.string("Already on your list")) == true, detail ?? "")
    }

    func testARenamedRowTakesAnIdNoOtherRowHas() {
        let gym = row("Corner Gym"), other = row("Planet Fitness")
        let out = edited(gym, among: [gym, other]) { $0.name = "Planet Fitness" }
        XCTAssertEqual(out.name, "Planet Fitness")
        XCTAssertNotEqual(out.id, other.id)
        XCTAssertNotEqual(out.id, gym.id, "a later screenshot of the gym's old name comes in as a row of its own")
        XCTAssertEqual(edited(gym) { $0.name = "corner gym" }.id, gym.id, "the same name in other letters keeps its id")
    }

    // MARK: - The day

    func testAChargeIsNeverAfterTodayAndADayToComeNeverBeforeIt() {
        let charge = row("Corner Gym", seenOn: [day(2026, 11, 17)])
        XCTAssertEqual(ScreenshotRowEdit.day(of: charge, now: now, calendar: calendar), .charged)
        let moved = edited(charge) { $0.date = day(2026, 11, 30) }
        XCTAssertEqual(moved.seenOn, [day(2026, 11, 23)])
        XCTAssertEqual(moved.renewalDate, day(2026, 11, 23))

        let renewal = row("Hulu", renewal: day(2026, 12, 5), paymentMethod: "Apple")
        XCTAssertEqual(ScreenshotRowEdit.day(of: renewal, now: now, calendar: calendar), .due)
        let early = edited(renewal) { $0.date = day(2026, 11, 2) }
        XCTAssertEqual(early.renewalDate, day(2026, 11, 23))
        XCTAssertEqual(early.seenOn, [])

        let range = ScreenshotRowEdit.range(for: .charged, now: now, calendar: calendar)
        XCTAssertNil(range.earliest)
        XCTAssertEqual(range.latest.map { calendar.isDate($0, inSameDayAs: now) }, true)
        XCTAssertEqual(ScreenshotRowEdit.range(for: .due, now: now, calendar: calendar).earliest, calendar.startOfDay(for: now))
    }

    func testMovingTheLastChargeKeepsTheOnesBeforeIt() {
        let gym = row("Corner Gym", seenOn: [day(2026, 10, 18), day(2026, 11, 17)])
        let out = edited(gym) { $0.date = day(2026, 11, 20) }
        XCTAssertEqual(out.seenOn, [day(2026, 10, 18), day(2026, 11, 20)])
        XCTAssertEqual(edited(gym) { $0.date = day(2026, 10, 1) }.seenOn, [day(2026, 10, 1)], "none before it")
    }

    func testADayCanBeCleared() {
        let gym = edited(row("Corner Gym", renewal: day(2026, 11, 17), seenOn: [day(2026, 11, 17)])) { $0.date = nil }
        XCTAssertNil(gym.renewalDate)
        XCTAssertEqual(gym.seenOn, [])
        let trial = edited(row("Headspace", renewal: day(2026, 11, 28), trialEnds: day(2026, 11, 28), paymentMethod: "Apple")) { $0.date = nil }
        XCTAssertNil(trial.trialEndsAt)
        XCTAssertNil(trial.renewalDate)
    }

    func testADayCanBeAddedToAnUndatedRow() {
        let bank = row("Corner Gym")
        XCTAssertEqual(ScreenshotRowEdit.day(of: bank, now: now, calendar: calendar), .charged, "a bank's row is a charge")
        let charged = edited(bank) { $0.date = day(2026, 11, 20) }
        XCTAssertEqual(charged.seenOn, [day(2026, 11, 20)])
        XCTAssertEqual(charged.renewalDate, day(2026, 11, 20))

        let apple = row("Dropbox", paymentMethod: "Apple")
        XCTAssertEqual(ScreenshotRowEdit.day(of: apple, now: now, calendar: calendar), .due, "Apple's list names the renewal")
        let due = edited(apple) { $0.date = day(2026, 12, 9) }
        XCTAssertEqual(due.renewalDate, day(2026, 12, 9))
        XCTAssertEqual(due.seenOn, [])
    }

    func testATrialsDayIsTheDayItEnds() {
        let trial = row("Headspace", renewal: day(2026, 11, 28), trialEnds: day(2026, 11, 28), paymentMethod: "Apple")
        let out = edited(trial) { $0.date = day(2026, 12, 1) }
        XCTAssertEqual(out.trialEndsAt, day(2026, 12, 1))
        XCTAssertEqual(out.renewalDate, day(2026, 12, 1))
    }

    // MARK: - Price, how often, and what an edit never does

    func testATypedPriceIsTakenAndNothingTypedKeepsTheRows() {
        let gym = row("Corner Gym")
        XCTAssertEqual(edited(gym) { $0.amountText = "42.50" }.amount, Decimal(string: "42.50"))
        XCTAssertEqual(edited(gym) { $0.amountText = "" }.amount, gym.amount)
        let unpriced = row("Corner Gym", amount: nil)
        XCTAssertNil(edited(unpriced) { $0.name = "Gym" }.amount, "a row with no price keeps having none until one is typed")
    }

    /// R15: the editor shows the row's price as the field's value, not as a hint, and the price's currency can be corrected
    /// (Vision reads "£" as "€"): the corrected money is what goes to the list.
    func testThePriceIsTheFieldsValueAndItsCurrencyCanBeCorrected() {
        let misread = Item(id: "corner bakery", name: "Corner Bakery", category: SubscriptionCategory.other.displayName,
                           amount: Decimal(string: "3.40"), currency: "EUR", frequency: .monthly, renewalDate: nil, trialEndsAt: nil,
                           isCancelled: false, currencyAssumed: true)
        let edit = ScreenshotRowEdit(misread, now: now, calendar: calendar)
        XCTAssertEqual(edit.amountText, AmountText.text(for: Decimal(string: "3.40")!, currency: "EUR"))
        XCTAssertEqual(edit.applied(to: misread, among: [misread], catalog: catalog, now: now, calendar: calendar), misread,
                       "a price left as it was changes nothing, its currency still a guess")
        let pounds = edited(misread) { $0.currency = "GBP" }
        XCTAssertEqual(pounds.currency, "GBP")
        XCTAssertEqual(pounds.amount, Decimal(string: "3.40"))
        XCTAssertFalse(pounds.currencyAssumed)
        XCTAssertEqual(ScreenshotImportSupport.tallyLine(for: pounds, existing: nil)?.currency, "GBP", "what is added is in pounds")
    }

    func testOnlyANameAndAPriceThatReadsAsOneCanBeSaved() {
        var edit = ScreenshotRowEdit(row("Corner Gym"), now: now, calendar: calendar)
        XCTAssertTrue(edit.canSave)
        edit.name = "   "
        XCTAssertFalse(edit.canSave)
        edit.name = "Gym"
        edit.amountText = "abc"
        XCTAssertFalse(edit.canSave)
    }

    func testHowOftenIsTheirsOnceChanged() {
        let gym = row("Corner Gym", doubt: .everyFourWeeks)
        let same = edited(gym) { $0.name = "Gym" }
        XCTAssertTrue(same.periodAssumed, "untouched, the period is still Pausely's guess")
        let yearly = edited(gym) { $0.frequency = .yearly }
        XCTAssertEqual(yearly.frequency, .yearly)
        XCTAssertFalse(yearly.periodAssumed)
        XCTAssertNil(yearly.doubt, "no longer counted as every four weeks")
    }

    func testAnUntouchedEditChangesNothing() {
        let gym = row("Corner Gym", renewal: day(2026, 11, 17), seenOn: [day(2026, 10, 18), day(2026, 11, 17)])
        XCTAssertEqual(edited(gym) { _ in }, gym)
    }

    func testNoEditMovesARowBetweenTheSections() {
        let doubts: [ScreenshotParser.Doubt?] = [nil, .mayNotRepeat, .aBill, .everyFourWeeks, .everyTwoMonths]
        for doubt in doubts {
            let item = row("Shell Oil", seenOn: [day(2026, 11, 17)], doubt: doubt)
            let out = edited(item) {
                $0.name = "netflix"
                $0.frequency = .yearly
                $0.amountText = "15.49"
                $0.date = day(2026, 11, 20)
            }
            XCTAssertEqual(ScreenshotImportSupport.isLikely(out), ScreenshotImportSupport.isLikely(item), "\(String(describing: doubt))")
        }
    }

    // MARK: - A3 The four services from Arabic and Japanese banks

    func testTheFourServicesAreReadFromTheirOwnSpellings() {
        let spellings = ["ユーネクスト": "U-NEXT", "アベマ": "ABEMA", "شاهد": "Shahid", "أنغامي": "Anghami",
                         "U-NEXT": "U-NEXT", "ABEMA": "ABEMA", "SHAHID": "Shahid", "ANGHAMI": "Anghami"]
        for (spelling, name) in spellings {
            XCTAssertEqual(ScreenshotParser.resolveService(spelling, catalog: catalog).name, name, spelling)
            XCTAssertTrue(ScreenshotParser.resolveService(spelling, catalog: catalog).isKnown, spelling)
        }
        XCTAssertEqual(ScreenshotParser.serviceInRow("ﾕｰﾈｸｽﾄ 0120"), "U-NEXT", "half-width katakana, as Japanese banks print it")
        XCTAssertNil(ScreenshotParser.latinSpelling("مشاهدة"), "viewing is not Shahid: the word is only the service on its own")
        for person in ["SHAHID AHMED", "MD SHAHID HOSSAIN"] {
            XCTAssertNotEqual(ScreenshotParser.resolveBankRow(ScreenshotParser.titleCased(person), raw: person, catalog: catalog).name,
                              "Shahid", "\(person) is a person paid, not the service")
        }
        for name in ["Shahid", "Anghami", "U-NEXT", "ABEMA"] {
            XCTAssertNotNil(ServiceDomains.domain(for: name), "\(name) has a site to ask for its logo")
        }
    }
}
