import XCTest
@testable import Pausely

/// The price book the app ships (`Resources/PriceBook.json`), held to the research it was made from
/// (`scripts/prices/research_2026-12-06.json`): every figure has its page and its day, every price a
/// second reader confirmed is in it, and nothing that reader found wrong or could not check is.
@MainActor
final class PriceBookTests: XCTestCase {

    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func json(_ relative: String) throws -> Any {
        let file = root.appendingPathComponent(relative)
        try XCTSkipUnless(FileManager.default.fileExists(atPath: file.path), "Sources aren't readable from this test run")
        return try JSONSerialization.jsonObject(with: Data(contentsOf: file))
    }

    /// Each market's research pairs: (batch, the research's name for the service, its country).
    private func shippedMarkets() throws -> [(service: String, market: [String: Any])] {
        let book = try XCTUnwrap(json("Pausely/Resources/PriceBook.json") as? [String: Any])
        let services = try XCTUnwrap(book["services"] as? [[String: Any]])
        return services.flatMap { service in
            ((service["markets"] as? [[String: Any]]) ?? []).map { (service["id"] as? String ?? "", $0) }
        }
    }

    func testTheAppShipsTheBook() throws {
        let book = PriceBook.shipped
        XCTAssertEqual(book.services.count, 64)
        XCTAssertEqual(book.services.reduce(0) { $0 + $1.markets.count }, 274)
        XCTAssertEqual(book.service(named: "  NETFLIX ")?.id, "netflix")
        XCTAssertEqual(book.service(named: "Apple TV+")?.id, "apple-tv")
        XCTAssertEqual(book.service(named: "HBO Max")?.id, "hbo-max")
        XCTAssertEqual(book.service(named: "티빙")?.id, "tving")
        XCTAssertNil(book.service(named: "Spotify Family"), "a plan's name is not the service's")
        XCTAssertNil(book.service(named: "Peloton"), "the bike's membership is not the app's plans")
    }

    /// Every figure the app can show has the page it was read from and the day.
    func testEveryShippedPriceHasItsPageAndItsDay() throws {
        for service in PriceBook.shipped.services {
            XCTAssertFalse(service.names.isEmpty, service.id)
            for market in service.markets {
                let label = "\(service.id) \(market.country)"
                XCTAssertEqual(URL(string: market.source)?.scheme, "https", label)
                XCTAssertFalse(market.sourceSite.isEmpty, label)
                XCTAssertNotNil(market.checkedDate, label)
                XCTAssertNotNil(market.checked.range(of: #"^2026-\d{2}-\d{2}$"#, options: .regularExpression), label)
                XCTAssertEqual(market.country.count, 2, label)
                XCTAssertTrue(CurrencyManager.shared.currencies.contains { $0.code == market.currency }, label)
                XCTAssertFalse(market.plans.isEmpty, label)
                XCTAssertTrue(market.plans.allSatisfy { $0.price > 0 && !$0.name.isEmpty }, label)
                if let standard = market.standard {
                    XCTAssertEqual(market.plans.filter { $0.name == standard }.count, 1, "\(label): the usual plan is one plan")
                }
                XCTAssertTrue(PriceAdvice.aboutOrder.contains(market.country), "\(label): a country an approximate price can name")
            }
        }
    }

    /// Every service-and-country pair the second reader confirmed is in the book, with the plans and
    /// prices as the research read them; nothing it found wrong or could not check is.
    func testTheBookIsTheConfirmedResearchAndNothingElse() throws {
        let batches = try XCTUnwrap(json("scripts/prices/research_2026-12-06.json") as? [[String: Any]])
        let shipped = try shippedMarkets()
        // (research service, country) → the market that carries it
        var carried: [String: [String: Any]] = [:]
        for (_, market) in shipped {
            for reading in (market["research"] as? [[String: String]]) ?? [] {
                carried[(reading["service"] ?? "") + "|" + (reading["country"] ?? "")] = market
            }
        }
        var confirmedCount = 0
        for batch in batches {
            let check = try XCTUnwrap(batch["verification"] as? [String: Any])
            let research = try XCTUnwrap(batch["research"] as? [String: Any])
            let services = try XCTUnwrap(research["services"] as? [[String: Any]])
            func pairs(_ list: String) -> [String] {
                ((check[list] as? [[String: Any]]) ?? []).map { ($0["service"] as? String ?? "") + "|" + ($0["country"] as? String ?? "") }
            }
            for pair in pairs("confirmed") {
                confirmedCount += 1
                let market = try XCTUnwrap(carried[pair], "confirmed but not shipped: \(pair)")
                // The plans shipped are the research's, figure for figure, as the reading they were taken
                // from wrote them (a second reading of the same prices, merged, may name them otherwise).
                let first = (market["research"] as? [[String: String]])?.first
                guard (first?["service"] ?? "") + "|" + (first?["country"] ?? "") == pair else { continue }
                let parts = pair.components(separatedBy: "|")
                let read = try XCTUnwrap(services.first { $0["service"] as? String == parts[0] }?["markets"] as? [[String: Any]])
                let readPlans = try XCTUnwrap(read.first { $0["country"] as? String == parts[1] }?["plans"] as? [[String: String]])
                let readSet = Set(readPlans.map { "\($0["plan"] ?? "")|\($0["price"] ?? "")|\($0["period"] ?? "")" })
                for plan in (market["plans"] as? [[String: String]]) ?? [] {
                    XCTAssertTrue(readSet.contains("\(plan["name"] ?? "")|\(plan["price"] ?? "")|\(plan["period"] ?? "")"),
                                  "\(pair): \(plan) is not as the research read it")
                }
            }
            for pair in pairs("wrong") + pairs("unverifiable") {
                XCTAssertNil(carried[pair], "shipped though the checker did not confirm it: \(pair)")
            }
        }
        XCTAssertEqual(confirmedCount, 275)
        XCTAssertEqual(carried.count, 275, "every confirmed pair, and only those, is carried by a market")

        // Disney+ in the US: the research listed bundle prices (wrong); the figure read by hand stays.
        let disney = try XCTUnwrap(PriceBook.shipped.service(named: "Disney+")?.markets.first { $0.country == "US" })
        XCTAssertEqual(disney.plans.map(\.price), [Decimal(string: "12.49")])
        XCTAssertEqual(disney.checked, "2026-11-11")
        XCTAssertEqual(shipped.filter { $0.market["hand"] as? Bool == true }.count, 1, "the one hand-read price kept")
    }

    /// Prices are never made from a share of a yearly bill, and a plan that charges every 4 weeks is not
    /// offered as a monthly one.
    func testNoPlanIsAShareOfAYearlyBillOrA4WeekOne() {
        for service in PriceBook.shipped.services {
            for market in service.markets {
                for plan in market.plans {
                    XCTAssertFalse(plan.name.contains("billed yearly, per month"), "\(service.id) \(plan.name)")
                    XCTAssertFalse(plan.name.contains("every 4 weeks"), "\(service.id) \(plan.name)")
                    XCTAssertFalse(plan.name.contains("(from)"), "\(service.id) \(plan.name)")
                }
            }
        }
        let office = PriceBook.shipped.service(named: "Microsoft 365")?.markets.first { $0.country == "US" }
        XCTAssertNil(office?.standard, "sold by the month and the year under one name: neither is filled in")
    }

    /// Each priced service can be reached: its first name is a catalog row or a first-run tile.
    func testEveryPricedServiceCanBeAdded() {
        let tiles = Set(TallyCatalog.services.map(\.name))
        let missing = PriceBook.shipped.services.compactMap { service -> String? in
            let reachable = service.names.contains { SubscriptionCatalogService.shared.entry(named: $0) != nil || tiles.contains($0) }
            return reachable ? nil : service.id
        }
        XCTAssertEqual(missing, [])
    }

    // MARK: - The first-run grid takes its prices from the book

    func testTheFirstRunGridIsPricedFromTheBook() throws {
        func tile(_ name: String) throws -> TallyService { try XCTUnwrap(TallyCatalog.services.first { $0.name == name }) }
        let now = try XCTUnwrap(PriceBook.shipped.services.first?.markets.first?.checkedDate)
        XCTAssertEqual(Tally.typicalAmount(try tile("Spotify"), payingIn: "USD", region: "US", now: now), Decimal(string: "12.99"))
        XCTAssertEqual(Tally.typicalAmount(try tile("Spotify"), payingIn: "KRW", region: "KR", now: now), 11990)
        XCTAssertEqual(Tally.typicalAmount(try tile("Disney+"), payingIn: "USD", region: "US", now: now), Decimal(string: "12.49"))
        XCTAssertNil(Tally.typicalAmount(try tile("Netflix"), payingIn: "USD", region: "US", now: now),
                     "three plans and none marked: the person picks")
        let office = try XCTUnwrap(Tally.typicalPlan(try tile("Apple TV"), payingIn: "KRW", region: "KR", now: now))
        XCTAssertEqual(office.amount, 6500)
        XCTAssertEqual(TallyCatalog.price(forServiceNamed: "apple tv+", payingIn: "cad", region: "CA", now: now), Decimal(string: "14.99"))
        XCTAssertNil(TallyCatalog.price(forServiceNamed: "Microsoft 365", payingIn: "USD", region: "US", now: now))
    }

    // MARK: - Plan names in the reader's language

    private func names(_ service: String, _ currency: String, _ language: String) throws -> [String] {
        let market = try XCTUnwrap(PriceBook.shipped.service(named: service)?.markets.first { $0.currency == currency },
                                   "\(service) \(currency)")
        return PriceAdvice.shownNames(market, language: language)
    }

    /// A reader of Korean who pays in won sees each plan under the service's own Korean name, with no
    /// English note in brackets; where a bracket said how a plan is paid, it says so in Korean. A reader
    /// of any other language sees the name as the research wrote it, Korean and English together.
    func testWonPlansAreNamedInKoreanForAKoreanReaderAndReadablyForAnyoneElse() throws {
        XCTAssertEqual(try names("Netflix", "KRW", "ko"), ["광고형 스탠다드", "스탠다드", "프리미엄"], "help.netflix.com/ko/node/24926/kr")
        XCTAssertEqual(try names("Netflix", "KRW", "en"), ["Standard with ads", "Standard", "Premium"])
        XCTAssertEqual(try names("Disney+", "KRW", "ko"), ["광고형 스탠다드", "스탠다드", "프리미엄", "프리미엄 연간"])
        XCTAssertEqual(try names("Disney+", "KRW", "en").first, "광고형 스탠다드 (Standard with ads)")
        XCTAssertEqual(try names("Disney+", "KRW", "de").first, "광고형 스탠다드 (Standard with ads)")
        XCTAssertEqual(try names("Laftel", "KRW", "ko"),
                       ["베이직 (웹사이트 결제)", "프리미엄 (웹사이트 결제)", "베이직 (Google 인앱 결제)", "베이직 (Apple 인앱 결제)"])
        XCTAssertEqual(try names("Spotify", "KRW", "ko"), ["Premium 개인", "Premium 베이직"], "spotify.com/kr-ko/premium")
        XCTAssertEqual(try names("Uber One", "KRW", "ko"), ["Uber One 월간 요금제", "Uber One 연간 요금제"])
        XCTAssertEqual(try names("Microsoft 365", "KRW", "ko"),
                       ["Microsoft 365 Personal (연간)", "Microsoft 365 Personal (월간)",
                        "Microsoft 365 Premium (연간)", "Microsoft 365 Premium (월간)"])

        let latinInBrackets = try NSRegularExpression(pattern: #"\(([^)]*)\)"#)
        var plans = 0, inKorean = 0
        for service in PriceBook.shipped.services {
            for market in service.markets where market.currency == "KRW" {
                for name in PriceAdvice.shownNames(market, language: "ko") {
                    plans += 1
                    if name.range(of: "[가-힣]", options: .regularExpression) != nil { inKorean += 1 }
                    for match in latinInBrackets.matches(in: name, range: NSRange(name.startIndex..., in: name)) {
                        guard let range = Range(match.range(at: 1), in: name) else { continue }
                        // A brand or a format keeps its own letters; no English word is left in a bracket.
                        let rest = ["App Store", "Google", "Apple", "FLAC"].reduce(String(name[range])) {
                            $0.replacingOccurrences(of: $1, with: "")
                        }
                        XCTAssertNil(rest.range(of: "[A-Za-z]", options: .regularExpression), "\(service.id): \(name)")
                    }
                }
            }
        }
        XCTAssertEqual(plans, 86)
        XCTAssertEqual(inKorean, 78, "the rest are names the services keep in English in Korea: Apple Arcade, Apple TV, iCloud+'s sizes, Game Pass")
    }

    /// Japanese readers get the same from the names the research already holds ("個人 (Individual)").
    func testYenPlansUseTheJapaneseTheResearchAlreadyHolds() throws {
        XCTAssertEqual(try names("Disney+", "JPY", "ja"), ["スタンダード", "プレミアム", "スタンダード 年額", "プレミアム 年額"])
        XCTAssertEqual(try names("Disney+", "JPY", "en").first, "スタンダード (Standard)")
        XCTAssertEqual(try names("PlayStation Plus", "JPY", "ja").prefix(3), ["エッセンシャル", "エクストラ", "プレミアム"])
    }

    /// No two plans of a service read alike, in the market's language or in English. Two plans that
    /// share a name (Microsoft 365 Personal, by the month and by the year) are told apart by how often
    /// each is charged.
    func testNoTwoPlansOfAServiceReadAlike() {
        for service in PriceBook.shipped.services {
            for market in service.markets {
                for language in Set(["en", market.language ?? "en"]) {
                    let shown = PriceAdvice.shownNames(market, language: language)
                    XCTAssertEqual(Set(shown).count, shown.count, "\(service.id) \(market.country) \(language): \(shown)")
                }
            }
        }
        let office = PriceBook.shipped.service(named: "Microsoft 365")?.markets.first { $0.country == "US" }
        XCTAssertEqual(office.map { PriceAdvice.shownNames($0, language: "en") }?.first,
                       "Microsoft 365 Personal (\(BillingFrequency.yearly.displayName))")
    }

    /// A name read on a service's own page in the market's language keeps that page and the day beside
    /// the prices, and names a plan the research read.
    func testEveryNameReadInTheMarketsLanguageHasItsPage() throws {
        let batches = try XCTUnwrap(json("scripts/prices/research_2026-12-06.json") as? [[String: Any]])
        var markets = 0
        for batch in batches {
            let services = (batch["research"] as? [String: Any])?["services"] as? [[String: Any]] ?? []
            for service in services {
                for market in (service["markets"] as? [[String: Any]]) ?? [] {
                    guard let names = market["local_names"] as? [String: String] else { continue }
                    markets += 1
                    let label = "\(service["service"] ?? "") \(market["country"] ?? "")"
                    let sources = try XCTUnwrap(market["local_names_sources"] as? [String], label)
                    XCTAssertFalse(sources.isEmpty, label)
                    XCTAssertTrue(sources.allSatisfy { URL(string: $0)?.scheme == "https" }, label)
                    XCTAssertEqual(market["local_names_checked"] as? String, "2026-12-06", label)
                    let read = Set(((market["plans"] as? [[String: String]]) ?? []).compactMap { $0["plan"] })
                    XCTAssertTrue(Set(names.keys).isSubset(of: read), label)
                }
            }
        }
        XCTAssertEqual(markets, 4, "Netflix, Spotify, Nintendo Switch Online and Uber One in Korea")
    }

    // MARK: - Korea in the catalog

    func testKoreanServicesAreInTheCatalogAndFoundByTheirKoreanNames() {
        let english = Locale(identifier: "en_US")
        let catalog = SubscriptionCatalogService.shared.catalog
        for (query, expected) in [("티빙", "TVING"), ("밀리", "Millie's Library"), ("쿠팡", "Coupang Wow"), ("멜론", "Melon"),
                                  ("배민", "Baemin Club"), ("tving", "TVING"), ("Talk Drawer", "Kakao Talk Cloud")] {
            XCTAssertEqual(SubscriptionBrowserView.filtered(catalog: catalog, category: nil, query: query, locale: english).first?.name,
                           expected, query)
        }
        XCTAssertEqual(SubscriptionCatalogService.shared.entry(named: "Millie's Library")?.category, .entertainment, "books, as Audible")
        XCTAssertNil(SubscriptionCatalogService.shared.entry(named: "Socar Passport"), "Socar ended Passport on 2025-08-11")
        XCTAssertNil(SubscriptionCatalogService.shared.entry(named: "Shinsegae Universe Club"), "it closes on 2026-12-31")
        XCTAssertNotNil(SubscriptionCatalogService.shared.entry(named: "Watcha"), "added with no price")
    }

    func testPopularShowsKoreanServicesInSouthKorea() {
        let korea = SubscriptionBrowserView.popularNames(region: "KR")
        XCTAssertTrue(korea.contains("TVING"))
        XCTAssertTrue(korea.contains("Coupang Wow"))
        XCTAssertFalse(SubscriptionBrowserView.popularNames(region: "US").contains("TVING"))
        XCTAssertEqual(SubscriptionBrowserView.popularNames(region: "kr"), korea)
        let missing = korea.filter { SubscriptionCatalogService.shared.entry(named: $0) == nil }
        XCTAssertEqual(missing, [], "every popular name is a row")
    }
}
