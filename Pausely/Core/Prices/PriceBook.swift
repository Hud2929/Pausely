import Foundation

// MARK: - The price book
//
// What services cost, by country: every plan a service's own page listed, the plan the page marked as
// the usual one when it marked one, the page and the day it was read. It is a file in the app
// (`Resources/PriceBook.json`), made by `scripts/prices/build_price_book.py` from the research beside
// that script, which a second reader checked page by page. Only what that reader confirmed is in it.
// A refresh is a change to that file, not to code. `PriceAdvice` decides what the add forms offer.

struct PriceBook: Decodable {
    /// How often a plan is charged. Pages state a month or a year; nothing else is in the book.
    enum Period: String, Decodable {
        case month, year

        var frequency: BillingFrequency { self == .year ? .yearly : .monthly }
    }

    struct Plan: Decodable, Equatable {
        /// As the research wrote it ("Standard with ads", "스탠다드 (Standard)"): shown to every reader whose
        /// language is not the market's.
        let name: String
        /// The name a reader of the market's language sees ("광고형 스탠다드", "베이직 (Apple 인앱 결제)"); nil when
        /// it is `name`.
        let local: String?
        let price: Decimal
        let period: Period

        private enum CodingKeys: String, CodingKey { case name, local, price, period }

        init(name: String, price: Decimal, period: Period, local: String? = nil) {
            self.name = name
            self.local = local
            self.price = price
            self.period = period
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = try c.decode(String.self, forKey: .name)
            local = try c.decodeIfPresent(String.self, forKey: .local)
            // Prices are kept as text ("8.99") so no binary fraction creeps in.
            let text = try c.decode(String.self, forKey: .price)
            guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value > 0 else {
                throw DecodingError.dataCorruptedError(forKey: .price, in: c, debugDescription: "price \(text)")
            }
            price = value
            period = try c.decode(Period.self, forKey: .period)
        }
    }

    /// One country's prices for a service, in the currency that country is charged.
    struct Market: Decodable, Equatable {
        /// ISO 3166 region ("US", "KR").
        let country: String
        /// ISO 4217 ("USD", "KRW"). Not always the country's own: Notion charges Canada in US dollars.
        let currency: String
        /// The page the prices were read from.
        let source: String
        /// The day they were read, "2026-12-06".
        let checked: String
        /// The plan the page marked as the usual one, by name; nil when it marked none.
        let standard: String?
        let plans: [Plan]

        var standardPlan: Plan? { standard.flatMap { name in plans.first { $0.name == name } } }

        /// The language its plans' local names are in ("ko" for Korea); nil where the page is in English.
        var language: String? { PriceBook.marketLanguages[country] }

        /// The site, as a person would say it: "help.netflix.com".
        var sourceSite: String {
            let host = URL(string: source)?.host ?? source
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }

        /// The day the prices were read, at noon UTC so it is the same day everywhere.
        var checkedDate: Date? { PriceBook.day(checked) }
    }

    struct Service: Decodable, Equatable {
        let id: String
        /// What it is called: the catalog's name first, then other names people use for it.
        let names: [String]
        let markets: [Market]
    }

    let services: [Service]

    /// The language a country's pages are read in, for the countries the book reads that are not English.
    static let marketLanguages = ["KR": "ko", "JP": "ja", "MX": "es", "ES": "es", "DE": "de", "FR": "fr"]

    /// "2026-12-06" as a day, at noon UTC. The cancel guides keep their days the same way.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private enum CodingKeys: String, CodingKey { case services }

    init(services: [Service]) {
        self.services = services
        index = Self.index(services)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        services = try c.decode([Service].self, forKey: .services)
        index = Self.index(services)
    }

    private let index: [String: Int]

    private static func index(_ services: [Service]) -> [String: Int] {
        var index: [String: Int] = [:]
        for (position, service) in services.enumerated() {
            for name in service.names where index[key(name)] == nil { index[key(name)] = position }
        }
        return index
    }

    /// A name as it is looked up: any case, any width, spaces trimmed and single.
    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }

    /// The service called `name`, by any of its names, any case. A plan's name is not the service's:
    /// "Spotify Family" finds nothing, because Spotify Premium Individual's price is not its price.
    func service(named name: String) -> Service? {
        index[Self.key(name)].map { services[$0] }
    }

    /// The book the app ships. Empty if the file is missing or unreadable, which a test rules out.
    static let shipped: PriceBook = {
        guard let url = Bundle.main.url(forResource: "PriceBook", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let book = try? JSONDecoder().decode(PriceBook.self, from: data) else { return PriceBook(services: []) }
        return book
    }()
}
