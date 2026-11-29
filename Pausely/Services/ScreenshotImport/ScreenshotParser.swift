import CoreGraphics
import Foundation

/// On-device parser for screenshots of Apple *Settings › Subscriptions* and bank/card recurring
/// charge lists. Pure value logic over Vision OCR bounding boxes so every edge case is unit tested
/// without needing images or simulators.
enum ScreenshotParser {

    /// One recognized text run from Vision (`VNRecognizedTextObservation`) in normalized image
    /// coordinates: origin at bottom-left (`y = 1.0` at top of screenshot, `y = 0.0` at bottom).
    struct TextObservation: Sendable, Equatable {
        let text: String
        let boundingBox: CGRect

        init(text: String, boundingBox: CGRect) {
            self.text = text
            self.boundingBox = boundingBox
        }
    }

    /// One subscription candidate read from one or more screenshots.
    struct DetectedItem: Identifiable, Equatable, Sendable {
        /// The row's own: a row the person renames on the review is given another (`ScreenshotRowEdit`).
        var id: String
        var name: String
        var category: String
        var amount: Decimal?
        var currency: String
        var frequency: BillingFrequency
        var renewalDate: Date?
        var trialEndsAt: Date?
        var isCancelled: Bool
        var paymentMethod: String? = nil
        /// Why the row may not be what it seems; such a row is shown but not ticked.
        var doubt: Doubt? = nil
        /// No billing period was read from the screenshot nor found in the days between its charges: monthly is a guess.
        var periodAssumed = false
        /// The amount had no currency of its own (a bare number, or a bare "$"): the reader's currency was taken.
        var currencyAssumed = false
        /// The days a bank's rows show this charge on, each once: how often it repeats is read from the gaps.
        var seenOn: [Date] = []
        /// True when the subscription is explicitly listed in a free trial.
        var isTrial: Bool { trialEndsAt != nil }

        func tallyLine() -> TallyLine? {
            guard let amount, amount > 0 else { return nil }
            return TallyLine(
                name: name,
                category: category,
                amount: amount,
                currency: currency,
                isConfirmed: true,
                frequency: frequency,
                anchor: renewalDate,
                trialEndsAt: trialEndsAt,
                paymentMethod: paymentMethod
            )
        }
    }

    /// Why a row read from a screenshot is not taken as a subscription without the person's tick.
    enum Doubt: Equatable, Sendable {
        /// Outside a list of subscriptions or recurring payments, a charge with nothing saying it repeats.
        case mayNotRepeat
        /// "Every 4 weeks" is thirteen charges a year, which no billing period here holds: kept as monthly.
        case everyFourWeeks
        /// "Every 2 months": no billing period holds it, so half the charge is counted each month.
        case everyTwoMonths
        /// Rent, insurance, energy: a recurring bill, not a subscription, so not ticked for the person.
        case aBill
    }

    /// One horizontal visual line formed by clustering spatially aligned OCR boxes.
    struct VisualLine: Equatable, Sendable {
        let text: String
        let parts: [TextObservation]
        let minY: CGFloat
        let maxY: CGFloat
        let midY: CGFloat
        let height: CGFloat
    }

    // MARK: - Public Entry Points

    /// The services a row's name is matched against: the built-in merchants and the app's catalog.
    static func serviceCatalog() -> MerchantCatalog {
        MerchantCatalog.builtin.extending(with: CatalogData.entries.map { ($0.name, $0.category.displayName, $0.cancellationURL) })
    }

    /// Parses multiple screenshots (e.g. a scrolled Apple Subscriptions list) and merges duplicates.
    static func parse(pages: [[TextObservation]],
                      defaultCurrency: String,
                      now: Date = Date(),
                      calendar: Calendar = .billing,
                      rates: CurrencyRates = .fallback) -> [DetectedItem] {
        let catalog = serviceCatalog()
        var merged: [DetectedItem] = []
        for page in pages {
            let items = parseSinglePage(page, catalog: catalog, defaultCurrency: defaultCurrency, now: now, calendar: calendar)
            for item in items {
                merge(item, into: &merged)
            }
        }
        return sortedItems(merged, defaultCurrency: defaultCurrency, rates: rates)
    }

    /// Convenience helper for parsing plain top-to-bottom OCR lines (useful in tests and fallback paths).
    static func parse(lines: [String],
                      defaultCurrency: String,
                      now: Date = Date(),
                      calendar: Calendar = .billing,
                      rates: CurrencyRates = .fallback) -> [DetectedItem] {
        let count = max(lines.count, 1)
        let step = min(0.042, 0.85 / CGFloat(count))
        let observations = lines.enumerated().map { idx, text in
            let y = 0.92 - CGFloat(idx) * step
            return TextObservation(text: text, boundingBox: CGRect(x: 0.08, y: max(0.02, y), width: 0.84, height: min(0.024, step * 0.65)))
        }
        return parse(pages: [observations], defaultCurrency: defaultCurrency, now: now, calendar: calendar, rates: rates)
    }

    static func sortedItems(_ items: [DetectedItem], defaultCurrency: String, rates: CurrencyRates = .fallback) -> [DetectedItem] {
        items.sorted { lhs, rhs in
            if lhs.isCancelled != rhs.isCancelled { return !lhs.isCancelled }
            let lRaw = (lhs.amount ?? 0) * ProvenSubscription.periodsPerYear(lhs.frequency)
            let rRaw = (rhs.amount ?? 0) * ProvenSubscription.periodsPerYear(rhs.frequency)
            let lCost = rates.convert(lRaw, from: lhs.currency, to: defaultCurrency) ?? 0
            let rCost = rates.convert(rRaw, from: rhs.currency, to: defaultCurrency) ?? 0
            if lCost != rCost { return lCost > rCost }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    // MARK: - Page Parsing

    private enum SectionState { case unknown, active, inactive }

    private static func detectPageContext(lines: [VisualLine]) -> (isApple: Bool, listRepeats: Bool, paymentMethod: String?) {
        let lowered = lines.map { $0.text.lowercased().trimmingCharacters(in: .whitespaces) }
        let hasNonApple = lowered.contains { text in
            nonAppleSourceMarkers.contains { text.contains($0) }
        }
        let hasGooglePlay = lowered.contains { $0.contains("google play") || $0.contains("play store") }
        let hasExplicitApple = lowered.contains { appleExplicitMarkers.contains($0) }
        let hasSubHeader = lowered.contains {
            ["subscriptions", "abos", "abonnements", "suscripciones", "サブスクリプション", "الاشتراكات"].contains($0)
        }
        let hasActiveOrInactive = lowered.contains { isActiveHeader($0) || isInactiveHeader($0) }
        let isApple = !hasNonApple && (hasExplicitApple || (hasSubHeader && hasActiveOrInactive) || hasSubHeader)
        let listRepeats = isApple || hasGooglePlay || hasActiveOrInactive
            || lowered.contains { recurringListHeaders.contains($0) }
        let method: String? = hasGooglePlay ? "Google Play" : (isApple ? "Apple" : nil)
        return (isApple, listRepeats, method)
    }

    private static func parseSinglePage(_ observations: [TextObservation],
                                        catalog: MerchantCatalog,
                                        defaultCurrency: String,
                                        now: Date,
                                        calendar: Calendar) -> [DetectedItem] {
        var observations = observations.map { TextObservation(text: withMiddleDots($0.text), boundingBox: $0.boundingBox) }
        var lines = clusterLines(observations)
        // A bank's page says how to read it: whether "02/11/2026" is February or November, whether Vision could read the
        // mark in front of its amounts, whether its rows carry payment codes, whether an unmarked amount is money in.
        var reading = PageReading()
        if !detectPageContext(lines: lines).isApple {
            reading.bank = true
            reading.slashOrder = slashOrder(of: lines.map(\.text), now: now, calendar: calendar)
            reading.marksMisread = marksMisread(observations.map(\.text), reader: defaultCurrency)
            reading.paymentCodes = carriesPaymentCodes(lines.map(\.text), now: now, calendar: calendar)
            // Where the list starts and which way the rows' marks read, counted on the lines that can be rows (`pageRows`).
            let rows = pageRows(lines, now: now, calendar: calendar)
            reading.listTop = rows.listTop
            reading.towns = rows.towns
            reading.unmarkedIsMoneyIn = unmarkedIsMoneyIn(rows.marks)
            reading.minusIsMoneyIn = !reading.unmarkedIsMoneyIn && !printsBalancesUnderRows(lines) && minusIsMoneyIn(rows.marks)
            reading.amountHeight = rows.height
            observations = withoutLogoMarks(observations)
            if reading.marksMisread {
                observations = observations.map { TextObservation(text: readingStrayMarks($0.text, as: defaultCurrency), boundingBox: $0.boundingBox) }
            }
            lines = clusterLines(observations)
        } else {
            // A subscription list's logos carry letters too ("N" beside "Netflix"): never a word of a name.
            observations = withoutLogoMarks(observations)
            lines = clusterLines(observations)
        }
        return ScreenshotParser.$page.withValue(reading) {
            readPage(lines, catalog: catalog, defaultCurrency: defaultCurrency, now: now, calendar: calendar)
        }
    }

    private static func readPage(_ lines: [VisualLine], catalog: MerchantCatalog, defaultCurrency: String,
                                 now: Date, calendar: Calendar) -> [DetectedItem] {
        var section: SectionState = .unknown
        let context = detectPageContext(lines: lines)
        let isSingleSubScreen = isSingleSubscriptionScreen(lines)
        var items: [DetectedItem] = []
        // A statement's table is read by its columns; a statement without a header, by the shape of its rows; any other
        // bank's list, by its amounts (R1, `assembleFeed`).
        var lines = lines
        let table = context.isApple ? nil : statementTable(in: lines)
        var statementLines: [Int: StatementLine] = context.isApple ? [:]
            : table.map { readStatementTable($0, lines: lines, defaultCurrency: defaultCurrency, now: now, calendar: calendar) }
            ?? readStatementRows(lines, defaultCurrency: defaultCurrency, now: now, calendar: calendar)
        let isStatement = table != nil || statementLines.values.contains { if case .charge = $0 { return true } else { return false } }
        if !context.isApple, !isStatement,
           let rows = assembleFeed(lines, defaultCurrency: defaultCurrency, now: now, calendar: calendar) {
            lines = rows
            statementLines = [:]
        }
        let balancesUnderRows = !context.isApple && printsBalancesUnderRows(lines)
        /// The date over a group of a bank's rows ("Nov 19, 2026", "Yesterday"): every row under it without its own.
        var groupDate: Date?
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        var lastStatementDate: Date?

        struct PendingCard {
            var name: String
            var category: String
            var amount: Decimal?
            var currency: String
            var frequency: BillingFrequency?
            var renewalDate: Date?
            var trialEndsAt: Date?
            var sawTrial: Bool = false
            var isCancelled: Bool
            var paymentMethod: String?
            var lastMinY: CGFloat
            /// Known to repeat: a subscription service, a list of them, or a line saying how often.
            var repeats: Bool
            var everyFourWeeks = false
            var everyTwoMonths = false
            var currencyAssumed = false
            /// The day of the charge itself (a bank row's date), not a renewal still to come.
            var chargeDate: Date?
            /// Its day came from a line that is only a day (S1: such a day may be a header's given to the wrong row).
            var dayFromDayLine = false
        }

        /// A line of how often and when ("Monthly · next 19 Dec 2026") that heads the row under it.
        struct HeadingDetail {
            var frequency: BillingFrequency?
            var date: Date?
            var repeats: Bool
            var everyFourWeeks: Bool
            var everyTwoMonths: Bool
        }
        var heading: HeadingDetail?
        func applyHeading(to card: inout PendingCard) {
            guard let detail = heading else { return }
            heading = nil
            if card.frequency == nil, let frequency = detail.frequency { card.frequency = frequency }
            if card.renewalDate == nil { card.renewalDate = detail.date }
            if detail.repeats { card.repeats = true }
            if detail.everyFourWeeks { card.everyFourWeeks = true }
            if detail.everyTwoMonths { card.everyTwoMonths = true }
        }

        var current: PendingCard?
        /// S1: each dated row in screen order, and whether its day came from a day's line rather than the row's own words.
        var datedRows: [(id: String, day: Date, fromDayLine: Bool)] = []
        /// Under "Upcoming" (`ListHeading.upcoming`): renewals still to come, never charges that were seen.
        var upcoming = false
        /// Under a priced row, the bank's kind of payment, with or without its day ("Lastschrift · 20.11.", "Direct Debit"):
        /// the row's day, and a kind that repeats makes the row repeat. Never a row of its own.
        func attachKind(_ text: String, _ line: VisualLine) -> Bool {
            guard var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.085 else { return false }
            let kind = bankName(text, now: now, calendar: calendar, catalog: catalog)
            // What is left once the bank's words are off may be the day alone ("20.11."), or nothing ("VIS", "DD").
            let day = kind.date ?? (kind.text.isEmpty ? nil : dayOnlyLine(kind.text, now: now, calendar: calendar, ahead: upcoming))
            let codeOnly = kind.text.allSatisfy { !$0.isLetter && !$0.isNumber } && text.contains(where: \.isLetter)
            guard !kind.text.contains(where: \.isLetter), kind.repeats || day != nil || codeOnly else { return false }
            if kind.repeats { card.repeats = true }
            if let day, card.renewalDate == nil {
                card.renewalDate = day
                card.chargeDate = day
            }
            card.lastMinY = line.minY
            current = card
            return true
        }

        func flushCurrent() {
            guard let card = current else { return }
            current = nil
            guard card.amount != nil || card.renewalDate != nil || card.trialEndsAt != nil || card.isCancelled else { return }
            // A group's date is a priced row's date; it never keeps a line with no price of its own.
            let groupDay = card.renewalDate == nil && card.amount != nil ? groupDate : nil
            var renewal = card.renewalDate ?? groupDay, charged = card.chargeDate ?? groupDay
            // Under "Upcoming", a day is a renewal still to come: one read as this year's but gone is next year's.
            if upcoming {
                charged = nil
                if let day = renewal, day < calendar.startOfDay(for: now), let next = calendar.date(byAdding: .year, value: 1, to: day),
                   next >= calendar.startOfDay(for: now) { renewal = next }
            }
            let normalizedCat = SubscriptionCategory.matching(card.category).displayName
            let item = DetectedItem(
                id: card.name.lowercased(),
                name: card.name,
                category: normalizedCat,
                amount: card.everyTwoMonths ? card.amount.map { AmountText.rounded($0 / 2, currency: card.currency) } : card.amount,
                currency: card.currency,
                frequency: card.frequency ?? .monthly,
                renewalDate: renewal,
                trialEndsAt: card.trialEndsAt,
                isCancelled: card.isCancelled,
                paymentMethod: card.paymentMethod ?? context.paymentMethod,
                doubt: isBill(card.name, repeats: card.repeats) ? .aBill
                    : !(card.repeats || card.trialEndsAt != nil) ? .mayNotRepeat
                    : card.everyTwoMonths ? .everyTwoMonths
                    : card.everyFourWeeks ? .everyFourWeeks : nil,
                periodAssumed: card.frequency == nil && !card.everyFourWeeks && !card.everyTwoMonths,
                currencyAssumed: card.amount != nil && card.currencyAssumed,
                // A day after today is a charge still to come ("Nächste Abbuchung 02.12.2026"), never one that was seen.
                seenOn: charged.flatMap { $0 < endOfToday ? [$0] : nil } ?? []
            )
            if !context.isApple, !upcoming, let renewal { datedRows.append((item.id, renewal, card.renewalDate == nil || card.dayFromDayLine)) }
            merge(item, into: &items)
        }

        /// A statement row taken as a charge, as a card: its name from inside the bank's words.
        func statementCard(_ charge: StatementCharge, line: VisualLine) -> PendingCard? {
            let lower = charge.text.lowercased()
            guard !isIncomeOrTransfer(lower) else { return nil }
            let bank = bankName(charge.text, now: now, calendar: calendar, catalog: catalog)
            guard let cleaned = cleanCandidateServiceName(bank.text), !startsWithDateOrBillingKeyword(cleaned.name.lowercased(), bankRow: true) else { return nil }
            let resolved = resolveBankRow(cleaned.name, raw: charge.text, repeats: bank.repeats, catalog: catalog)
            guard resolved.isKnown || isPlausibleTitle(cleaned.name, bankRow: true), table != nil || !page.unmarkedIsMoneyIn else { return nil }
            let date = bank.date ?? lastStatementDate
            lastStatementDate = date
            return PendingCard(name: resolved.name, category: resolved.category, amount: charge.amount, currency: charge.currency,
                               frequency: nil, renewalDate: date, trialEndsAt: nil, isCancelled: false,
                               paymentMethod: cleaned.paymentMethod ?? context.paymentMethod, lastMinY: line.minY,
                               repeats: resolved.isSubscription || bank.repeats, currencyAssumed: charge.currencyAssumed, chargeDate: date)
        }

        for (index, line) in lines.enumerated() {
            let text = line.text
            let lower = text.lowercased()
            let next = index + 1 < lines.count ? lines[index + 1] : nil
            // G9: a bank's rows start where its list starts; nothing above it is a row or gives a date.
            if let top = page.listTop, line.midY > top + 0.0001 { continue }
            // The list's heading, or its rows' state ("Posted"; "Upcoming", renewals to come), unless it is the state of
            // the row just above ("Pending" under it).
            if !context.isApple, let kind = listHeading(line) {
                let below = next.map { line.minY - $0.maxY } ?? .greatestFiniteMagnitude
                if kind != .list, var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.085,
                   !(below + 0.006 < card.lastMinY - line.maxY) {
                    card.lastMinY = line.minY
                    current = card
                    continue
                }
                flushCurrent()
                heading = nil
                groupDate = nil
                upcoming = kind == .upcoming
                continue
            }

            // Stop before alternative plan options / cancel footer on an Edit Subscription screen.
            if isSingleSubScreen, isEditScreenCutoff(lower) {
                flushCurrent()
                break
            }

            // Section headers ("ACTIVE", "INACTIVE", "EXPIRED")
            if isActiveHeader(lower) {
                flushCurrent()
                heading = nil
                groupDate = nil
                section = .active
                continue
            }
            if isInactiveHeader(lower) {
                flushCurrent()
                heading = nil
                groupDate = nil
                section = .inactive
                continue
            }
            // A statement's header, and every line of a statement read by its columns or its shape.
            // The account's own figures above its list ("Minimum Payment Due $35.00", "Payment Due Date Dec 15").
            if isListTotal(text) || isTabBar(line) || !context.isApple && isSummaryLine(text) {
                flushCurrent()
                heading = nil
                continue
            }
            if index == table?.headerIndex {
                flushCurrent()
                heading = nil
                groupDate = nil
                continue
            }
            if let statementLine = statementLines[index] {
                flushCurrent()
                if case .charge(let charge) = statementLine { current = statementCard(charge, line: line) }
                continue
            }
            // A date alone heads the rows under it, or is the date of the priced row just above it.
            if !context.isApple, let day = dayOnlyLine(text, now: now, calendar: calendar, ahead: upcoming) {
                let below = next.map { line.minY - $0.maxY } ?? .greatestFiniteMagnitude
                let above = current.map { $0.lastMinY - line.maxY } ?? .greatestFiniteMagnitude
                if var card = current, card.amount != nil, card.renewalDate == nil, above <= 0.085, !(below + 0.006 < above) {
                    card.renewalDate = day
                    card.chargeDate = day
                    card.dayFromDayLine = true
                    card.lastMinY = line.minY
                    current = card
                } else {
                    flushCurrent()
                    heading = nil
                    groupDate = day
                }
                continue
            }
            if isChromeNoise(text, lower: lower) { continue }
            if isRowLabel(lower), context.isApple || isLabelOnly(text, lower: lower) {
                if !context.isApple { _ = attachKind(text, line) }
                continue
            }

            let priceAndFreq = extractPriceAndFrequency(in: text, defaultCurrency: defaultCurrency, bankRow: !context.isApple)
            let price = priceAndFreq.price
            if !context.isApple, let price {
                // A figure drawn half again as tall as the rows' is the account's balance.
                // Measured on the figure's own run: an amount centred against a name and its subline spreads its line, not itself.
                let large = page.amountHeight.map { usual in
                    line.parts.contains { $0.boundingBox.height > usual * 1.5 && !statementMoneyFigures(in: $0.text).isEmpty }
                } == true
                // A day over its rows with the day's total beside it ("Today  -£16.98"): the group's date, never a row.
                let day = dayOnlyLine(withoutAmount(text, price), now: now, calendar: calendar, ahead: upcoming)
                if large || day != nil {
                    flushCurrent()
                    heading = nil
                    if let day { groupDate = day }
                    continue
                }
            }
            // Under a bank's row, where it was and when ("Los Gatos, CA", "09:14 · Subscription"): never a new item.
            if !context.isApple, price == nil, isPlaceLine(text) || startsWithTimeOfDay(text) {
                if var card = current, card.lastMinY - line.maxY <= 0.085 {
                    card.lastMinY = line.minY
                    current = card
                }
                continue
            }
            if !context.isApple, price == nil, attachKind(text, line) { continue }
            // Under a priced row, a day and what it was ("Nov 19 · Automatic Payment", "in 3 days · Monthly", "Mar 14 · Yearly"):
            // the row's date and how often it comes, never a row of its own.
            if !context.isApple, price == nil, var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.085,
               let day = datedDetail(text, now: now, calendar: calendar, ahead: upcoming) ?? daysFromNow(text, now: now, calendar: calendar) {
                if card.renewalDate == nil {
                    card.renewalDate = day
                    card.chargeDate = day
                }
                if card.frequency == nil, let freq = extractFrequency(in: lower) {
                    card.frequency = freq
                    card.repeats = true
                }
                card.lastMinY = line.minY
                current = card
                continue
            }
            let fourWeeks = isEveryFourWeeks(lower)
            let twoMonths = isEveryTwoMonths(lower)
            let freq = (fourWeeks || twoMonths) ? nil : (priceAndFreq.frequency ?? extractFrequency(in: lower))
            let dateInfo = extractDateInfo(in: text, now: now, calendar: calendar)
            let isTrialLine = containsTrialWord(lower)
            let isFutureTrialExpiry = isTrialLine && !containsPastExpiryWord(lower)
            let isExpiredLine = !isFutureTrialExpiry && containsExpiryWord(lower)

            if price != nil, isIncomeOrTransfer(lower, inAppleSubscriptions: context.isApple) {
                flushCurrent()
                heading = nil
                continue
            }

            // 1. Single-line bank/card, RTL, or compact row containing BOTH a name AND a price.
            if let price, let row = extractRowNameAndDate(from: line, price: price, catalog: catalog, now: now, calendar: calendar,
                                                          bankRow: !context.isApple) {
                flushCurrent()
                if !context.isApple, isMoneyInByMarks(text, at: price.range) { heading = nil; continue }
                let resolved = context.isApple ? resolveService(row.name, catalog: catalog) : resolveBankRow(row.name, raw: withoutAmount(text, price), repeats: row.repeats, catalog: catalog)
                let cancelled = section == .inactive || isExpiredLine
                let rowDate = row.date ?? dateInfo.date
                var card = PendingCard(
                    name: resolved.name,
                    category: resolved.category,
                    amount: price.amount,
                    currency: price.currency,
                    frequency: freq,
                    renewalDate: rowDate,
                    trialEndsAt: isTrialLine ? rowDate : nil,
                    sawTrial: isTrialLine,
                    isCancelled: cancelled,
                    paymentMethod: row.paymentMethod ?? context.paymentMethod,
                    lastMinY: line.minY,
                    repeats: context.listRepeats || resolved.isSubscription || freq != nil || fourWeeks || twoMonths || dateInfo.hasKeyword
                        || row.repeats,
                    everyFourWeeks: fourWeeks,
                    everyTwoMonths: twoMonths,
                    currencyAssumed: price.currencyAssumed,
                    chargeDate: context.isApple || dateInfo.hasKeyword ? nil : rowDate
                )
                applyHeading(to: &card)
                current = card
                continue
            }

            // 2a. A line of how often and when that sits closer to the row under it than to the row above heads
            // the row under it. Never steal an Apple card's trailing "Renews…"/"Expires…"/"Free Trial" line.
            let isPeriodOrDate = price == nil && (freq != nil || fourWeeks || twoMonths || dateInfo.date != nil)
            let isTrailingCardDetail = context.isApple && (dateInfo.hasKeyword || isExpiredLine || isTrialLine)
            if isPeriodOrDate, !isTrailingCardDetail, let next {
                let below = line.minY - next.maxY
                let above = current.map { $0.lastMinY - line.maxY } ?? .greatestFiniteMagnitude
                if below + 0.006 < above {
                    heading = HeadingDetail(frequency: freq, date: isExpiredLine ? nil : dateInfo.date,
                                            repeats: freq != nil || fourWeeks || twoMonths || dateInfo.hasKeyword,
                                            everyFourWeeks: fourWeeks, everyTwoMonths: twoMonths)
                    continue
                }
            }

            // 2. Detail line (price-only, renewal-date-only, trial-only, or expiry-only) attaches to open card.
            let isDetailOnly = price != nil || dateInfo.hasKeyword || isExpiredLine || isTrialLine || freq != nil || fourWeeks || twoMonths
            if isDetailOnly, var card = current, (card.lastMinY - line.maxY) <= 0.085 {
                // On a bank's page a price line fills the row above only when it is that row's price: not a line
                // with a name of its own, a running balance, or a balance with its label under it.
                if let price, card.amount == nil, !context.isApple,
                   priceLineNamesSomethingElse(text, price: price) || (balancesUnderRows && isFigureOnly(text))
                    || isLabelledABalance(line, by: next) {
                    flushCurrent()
                    continue
                }
                if let price, card.amount == nil {
                    card.amount = price.amount
                    card.currency = price.currency
                    card.currencyAssumed = price.currencyAssumed
                }
                if let freq, (price != nil || card.frequency == nil) { card.frequency = freq; card.repeats = true }
                if fourWeeks { card.everyFourWeeks = true; card.repeats = true }
                if twoMonths { card.everyTwoMonths = true; card.repeats = true }
                if dateInfo.hasKeyword { card.repeats = true }
                if isTrialLine { card.sawTrial = true }
                if let date = dateInfo.date {
                    if isTrialLine || (card.sawTrial && card.trialEndsAt == nil && !isExpiredLine) {
                        card.trialEndsAt = date
                        if card.renewalDate == nil { card.renewalDate = date }
                    } else if !isExpiredLine {
                        card.renewalDate = date
                        if !context.isApple, !dateInfo.hasKeyword { card.chargeDate = date }
                    }
                }
                if isExpiredLine { card.isCancelled = true }
                card.lastMinY = line.minY
                current = card
                continue
            }

            // 3. Plan subtitle for the currently open card (e.g. "Standard Plan", "200 GB", "All-Access", "Forfait Essentiel").
            // Also accepts explicit plan subtitles sitting directly below a single-line "Name  Price" header row.
            if var card = current,
               price == nil,
               (card.lastMinY - line.maxY) <= 0.048,
               card.renewalDate == nil,
               isPlanSubtitle(text, forService: card.name, nextLine: next, defaultCurrency: defaultCurrency,
                              inSubscriptionList: context.listRepeats, cardAlreadyHasPrice: card.amount != nil,
                              now: now, calendar: calendar, catalog: catalog) {
                if let freq { card.frequency = freq }
                let plan = text.trimmingCharacters(in: .whitespaces)
                if !plan.contains(" "), let entry = CatalogData.entries.first(where: {
                    $0.name.caseInsensitiveCompare("\(card.name) \(plan)") == .orderedSame }) {
                    card.name = entry.name
                }
                card.lastMinY = line.minY
                current = card
                continue
            }

            // 4. Otherwise, if this line looks like a service name, start a new card. On a bank's page a balance or
            // income line never does ("Opening balance 4,326.14"), and the name comes from inside the bank's words.
            if !context.isApple, isIncomeOrTransfer(lower) {
                flushCurrent()
                continue
            }
            let bank = context.isApple ? nil : bankName(text, now: now, calendar: calendar, catalog: catalog)
            if let cleaned = cleanCandidateServiceName(bank?.text ?? text) {
                let resolved = bank == nil ? resolveService(cleaned.name, catalog: catalog) : resolveBankRow(cleaned.name, raw: withoutAmount(text, price), repeats: bank?.repeats == true, catalog: catalog)
                if resolved.isKnown || isPlausibleTitle(cleaned.name) {
                    flushCurrent()
                    var card = PendingCard(
                        name: resolved.name,
                        category: resolved.category,
                        amount: price?.amount,
                        currency: price?.currency ?? defaultCurrency,
                        frequency: freq,
                        renewalDate: dateInfo.date,
                        trialEndsAt: isTrialLine ? dateInfo.date : nil,
                        sawTrial: isTrialLine,
                        isCancelled: section == .inactive || isExpiredLine,
                        paymentMethod: cleaned.paymentMethod ?? context.paymentMethod,
                        lastMinY: line.minY,
                        repeats: context.listRepeats || resolved.isSubscription || freq != nil || fourWeeks || twoMonths || dateInfo.hasKeyword
                            || bank?.repeats == true,
                        everyFourWeeks: fourWeeks,
                        everyTwoMonths: twoMonths,
                        currencyAssumed: price?.currencyAssumed ?? false,
                        chargeDate: bank == nil || dateInfo.hasKeyword ? nil : dateInfo.date
                    )
                    applyHeading(to: &card)
                    current = card
                }
            }
        }

        flushCurrent()
        // S1: a bank's list runs newest first or oldest first. Dated rows in an order that is neither mean a day's line was
        // given to the wrong rows: every day that came from one is dropped, and those rows show no day. Never on a list of
        // renewals still to come.
        if isImpossibleOrder(datedRows.map(\.day)) {
            for row in datedRows where row.fromDayLine {
                guard let index = items.firstIndex(where: { $0.id == row.id }) else { continue }
                items[index].renewalDate = nil
                items[index].seenOn.removeAll { calendar.isDate($0, inSameDayAs: row.day) }
            }
        }
        return items
    }

    /// Days in an order no list keeps: rising somewhere and falling somewhere.
    static func isImpossibleOrder(_ days: [Date]) -> Bool {
        let pairs = zip(days, days.dropFirst())
        return pairs.contains { $0 < $1 } && pairs.contains { $0 > $1 }
    }
}
