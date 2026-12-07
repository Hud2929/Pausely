import Foundation

/// The anonymous spending benchmark: what people who keep their list in a Pausely account pay a
/// month, as `public.spend_benchmark()` answers it (`supabase/APPLY_2026-12-06.sql`, Part 5).
///
/// The server works it out at most once a day from the lists people already sync, and answers only
/// once 50 accounts qualify: nine cut-off points (the 10th to the 90th percentile of monthly spend,
/// in whole US dollars), the head count rounded down to ten, and the day. Nothing about this person
/// is sent: their own total is worked out and compared here, on the iPhone.
struct SpendBenchmark: Codable, Equatable, Sendable {
    /// How many accounts it was worked out from, rounded down to ten. Never fewer than 50.
    let people: Int
    /// What people pay a month at the 10th, 20th … 90th percentile, in US dollars, lowest first.
    let cuts: [Decimal]
    /// The day it was worked out, as the server writes it (UTC): "2026-12-06".
    let asOf: String

    enum CodingKeys: String, CodingKey {
        case people, cuts
        case asOf = "as_of"
    }

    /// The fewest accounts the server compares against, and so the fewest this app shows.
    static let fewestPeople = 50
    /// The currency the cut-off points are in.
    static let currency = "USD"

    /// The server's answer, or nil when it has nothing to show (`{"people": 0}`) or the answer is not
    /// one the server gives: then nothing is shown, rather than something wrong.
    static func decode(_ data: Data) -> SpendBenchmark? {
        guard let answer = try? JSONDecoder().decode(SpendBenchmark.self, from: data), answer.isWhole else { return nil }
        return answer
    }

    /// An answer this app can show: 50 or more people counted in tens, nine cut-off points that are
    /// not below zero and run lowest first, and a real day.
    var isWhole: Bool {
        people >= Self.fewestPeople && people % 10 == 0 && cuts.count == 9
            && cuts.allSatisfy { $0 >= 0 } && zip(cuts, cuts.dropFirst()).allSatisfy { $0 <= $1 }
            && day != nil
    }

    /// Half of the people compared pay less than this a month and half pay more (the 50th
    /// percentile), in US dollars.
    var typicalMonthly: Decimal { cuts[4] }

    /// The day it was worked out, at noon on that day where the person is, so it reads as that day.
    /// Nil for text that is not a real day ("2026-02-30" would otherwise become March 2).
    var day: Date? {
        guard let noon = Calendar.billing.noon(onDayStamped: asOf), Calendar.billing.dayStamp(noon) == asOf else { return nil }
        return noon
    }

    /// The day to say it was worked out. The server dates it in UTC, and west of Greenwich a figure
    /// worked out this evening carries tomorrow's date there ("Worked out Dec 7" on the evening of
    /// Dec 6 in New York). It was worked out before now, so a date after today means today.
    func shownDay(now: Date, calendar: Calendar = .billing) -> Date? {
        guard let day else { return nil }
        return day > now && !calendar.isDate(day, inSameDayAs: now) ? now : day
    }

    /// What these subscriptions cost a month in US dollars, worked out the way the server works out
    /// each account: only those charging, each at its monthly cost, converted at `rates`. Nil when
    /// nothing charges or the total is zero (the server leaves such accounts out), and when one of
    /// them can't be converted (the server leaves that account out rather than guess, and so does this).
    static func monthlyTotal(of subscriptions: [Subscription], rates: CurrencyRates) -> Decimal? {
        var total = Decimal(0)
        for subscription in subscriptions.charging where subscription.monthlyCost != 0 {
            guard let converted = subscription.monthlyCost(in: currency, rates: rates) else { return nil }
            total += converted
        }
        return total > 0 ? total : nil
    }
}

/// Where a monthly total falls among the benchmark's nine cut-off points, as the section says it.
/// Each claim is the one the cut-off points can bear, and none of them is a judgement.
enum SpendStanding: Equatable, Sendable {
    /// Spends less each month than about `n` in 10 of the people compared (n is 6 to 9).
    case lessThan(Int)
    /// Within the middle two tenths: between the 40th and the 60th percentile.
    case middle
    /// Spends more each month than about `n` in 10 of them (n is 6 to 9).
    case moreThan(Int)

    /// Counted by the cut-off points `monthly` has reached: below the 10th percentile it is less than
    /// about 9 in 10 pay, and at the 90th or past it, more than about 9 in 10.
    static func of(_ monthly: Decimal, among cuts: [Decimal]) -> SpendStanding {
        let reached = cuts.filter { $0 <= monthly }.count
        switch reached {
        case ..<4: return .lessThan(9 - reached)
        case 4, 5: return .middle
        default: return .moreThan(reached)
        }
    }

    /// The sentence that says it.
    var sentence: String {
        switch self {
        case .lessThan(let tenths): return L10n.string("You spend less each month than about \(tenths) in 10 people using Pausely.")
        case .middle: return L10n.string("Your monthly spending is about in the middle for people using Pausely.")
        case .moreThan(let tenths): return L10n.string("You spend more each month than about \(tenths) in 10 people using Pausely.")
        }
    }
}

/// What Insights says about the person's month next to the benchmark.
struct SpendComparison: Equatable {
    let standing: SpendStanding
    /// "The typical person using Pausely spends about €58 a month.", in the person's own currency.
    /// Nil when there is no rate for it.
    let typical: String?
    /// How it was compared, from how many people, and on what day.
    let footnote: String

    /// Nil when there is nothing to compare: no benchmark, or nothing charging on the person's list.
    static func make(benchmark: SpendBenchmark?, subscriptions: [Subscription], currency: String,
                     rates: CurrencyRates, now: Date = Date()) -> SpendComparison? {
        guard let benchmark, benchmark.isWhole,
              let monthly = SpendBenchmark.monthlyTotal(of: subscriptions, rates: rates) else { return nil }
        let typical = rates.convert(benchmark.typicalMonthly, from: SpendBenchmark.currency, to: currency).map { amount in
            let text = MoneyFormat.string(amount, currency, locale: L10n.locale, wholeUnits: true)
            return L10n.string("The typical person using Pausely spends about \(text) a month.")
        }
        let people = L10n.string("\(benchmark.people)+ people")
        let day = benchmark.shownDay(now: now).map { L10n.day($0, now: now) } ?? benchmark.asOf
        let footnote = L10n.sentences([
            L10n.string("Compared on this iPhone with anonymous totals from \(people) who keep their list in a Pausely account."),
            L10n.string("Worked out \(day)."),
        ])
        return SpendComparison(standing: .of(monthly, among: benchmark.cuts), typical: typical, footnote: footnote)
    }
}
