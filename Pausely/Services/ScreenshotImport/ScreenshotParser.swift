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

    /// One horizontal visual line formed by clustering spatially aligned OCR boxes.
    struct VisualLine: Equatable, Sendable {
        let text: String
        let parts: [TextObservation]
        let minY: CGFloat
        let maxY: CGFloat
        let midY: CGFloat
        let height: CGFloat
    }

    // MARK: - Page Parsing

    private enum SectionState { case unknown, active, inactive }

    /// One page read, after `parse(pages:)` (ScreenshotPageLayout) chose the catalog.
    static func parseSinglePage(_ observations: [TextObservation],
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
            // R15: a sentence is never a row (E2), and a look-alike of the reader's money mark is the reader's (E3).
            // R17: a link or a button beside a row ("Lower for me ›") is no word of it.
            // R20: a budget's progress under a row ("$309 left of $400") stays as its words, to mark that row a budget's line.
            let read = withLookAlikeMarks(observations.compactMap { run -> TextObservation? in
                guard !isLinkText(run.text) else { return nil }
                guard isSentence(run.text) else { return run }
                return budgetProgressWords(run.text).map { TextObservation(text: $0, boundingBox: run.boundingBox) }
            }, reader: defaultCurrency)
            if read != observations {
                observations = read
                lines = clusterLines(observations)
            }
            // R18: a tab bar at the foot of the page ends it: what shows under its labels is cut off or behind the bar
            // (the phone read a row's half-hidden text there as a name with a price).
            if let bar = footTabBar(lines) {
                observations = observations.filter { $0.boundingBox.midY >= bar.minY }
                lines = clusterLines(observations)
            }
            let laidOut = withCardsSideBySide(observations, lines: lines)
            if laidOut != observations {
                observations = laidOut
                lines = clusterLines(observations)
            }
            reading.slashOrder = slashOrder(of: lines.map(\.text), now: now, calendar: calendar)
            reading.marksMisread = marksMisread(observations.map(\.text), reader: defaultCurrency)
            reading.paymentCodes = carriesPaymentCodes(lines.map(\.text), now: now, calendar: calendar)
            // Where the list starts and which way the rows' marks read, counted on the lines that can be rows (`pageRows`).
            reading.billsList = isBillsList(lines, now: now, calendar: calendar)
            let rows = pageRows(lines, now: now, calendar: calendar, billsList: reading.billsList)
            reading.listTop = rows.listTop
            reading.towns = rows.towns
            reading.unmarkedIsMoneyIn = unmarkedIsMoneyIn(rows.marks)
            reading.minusIsMoneyIn = !reading.unmarkedIsMoneyIn && !printsBalancesUnderRows(lines) && minusIsMoneyIn(rows.marks)
            reading.amountHeight = rows.height
            reading.plusMarksMoneyIn = rows.marks.contains(.into) && rows.marks.contains(MoneyMark.none) && !rows.marks.contains(.out)
            reading.scripts = scripts(of: observations)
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
        /// A list whose rows all repeat: Apple's, one under a recurring heading, or a list of bills (R17).
        let listRepeats = context.listRepeats || page.billsList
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
        /// R16 (d): which day's header the group date is (a new one for each header), and the rows each header dates.
        var groupSerial = 0
        /// A day's header or a list's heading is over the rows that follow.
        var groupOpen = false
        /// R17: the line of the account's number last read; a card that starts on the line under it is the account's own.
        var accountLine: Int?
        /// R20: under a heading of one-time payments, until a heading of recurring ones.
        var oneTimeSection = false
        var groupRows: [Int: [String]] = [:]
        var rowEvidence: Set<String> = []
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
            /// A line under it says the money came in ("Match as refund of Dec 23", R15 E5).
            var moneyIn = false
            /// R16 (d), evidence on the row itself: its amount marked as money out, a time under it, or the bank filing it as a
            /// subscription.
            var markedOut = false
            /// R17: the row is an account's (its name and balance under the account's number), or a share of a whole ("11%").
            var isAccount = false
            var isShare = false
            var timed = false
            var filedAsSubscription = false
            /// R19 (d): the row repeats by more than how often it says: its list, the bank's kind for it, a renewal.
            var repeatsFiled = false
            /// R19: the line under its name files it as a bill ("Miete", "KFZ-Versicherung", "Strom").
            var billKind = false
            /// R20: the catalog knows its name; its state says it never happened; it is a one-time payment.
            var known = false
            var failed = false
            var oneTime = false
        }

        /// A line of how often and when ("Monthly · next 19 Dec 2026") that heads the row under it.
        struct HeadingDetail {
            var frequency: BillingFrequency?
            var date: Date?
            var repeats: Bool
            var everyFourWeeks: Bool
            var everyTwoMonths: Bool
            var filed = false
        }
        var heading: HeadingDetail?
        func applyHeading(to card: inout PendingCard) {
            guard let detail = heading else { return }
            heading = nil
            if card.frequency == nil, let frequency = detail.frequency { card.frequency = frequency }
            if card.renewalDate == nil { card.renewalDate = detail.date }
            if detail.repeats { card.repeats = true }
            if detail.filed { card.repeatsFiled = true }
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
            if kind.repeats { card.repeats = true; card.repeatsFiled = true }
            if let day, card.renewalDate == nil {
                card.renewalDate = day
                card.chargeDate = day
            }
            card.lastMinY = line.minY
            current = card
            return true
        }

        func flushCurrent() {
            guard var card = current else { return }
            current = nil
            guard card.amount != nil || card.renewalDate != nil || card.trialEndsAt != nil || card.isCancelled else { return }
            card.name = withoutTrailingState(card.name)
            if !context.isApple, card.failed { return }
            // R15: on a bank's page a row's name looks like a name (E4), and money coming in is never a row (E5).
            if !context.isApple, page.bank, card.isAccount || card.isShare || isOwnCard(card.name) { return }
            if !context.isApple, page.bank, !looksLikeAName(card.name, scripts: page.scripts, payments: page.paymentCodes) || card.moneyIn
                || isMoneyIn(name: card.name, sublines: []) { return }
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
            // R19 (d): on a bank's page a name the catalog does not know repeats only on a list of recurring payments, filed
            // so by the bank, or renewing; how often alone ("Monthly", "Par mois") is not enough.
            let repeatsHere = card.repeats && !card.oneTime && (context.isApple || card.repeatsFiled)
            var item = DetectedItem(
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
                doubt: isBill(card.name, repeats: card.repeats) || card.billKind ? .aBill
                    : !(repeatsHere || card.trialEndsAt != nil) ? .mayNotRepeat
                    : card.everyTwoMonths ? .everyTwoMonths
                    : card.everyFourWeeks ? .everyFourWeeks : nil,
                periodAssumed: card.frequency == nil && !card.everyFourWeeks && !card.everyTwoMonths,
                currencyAssumed: card.amount != nil && card.currencyAssumed,
                // A day after today is a charge still to come ("Nächste Abbuchung 02.12.2026"), never one that was seen.
                seenOn: charged.flatMap { $0 < endOfToday ? [$0] : nil } ?? []
            )
            item.knownService = card.known
            // A list of bills keeps due days and past days in sections of their own: no order holds across them (R19).
            if !context.isApple, !upcoming, !page.billsList, let renewal {
                datedRows.append((item.id, renewal, card.renewalDate == nil || card.dayFromDayLine))
            }
            if !context.isApple {
                // Its own day or the day of the header right over it, a time, a mark of money out, the bank filing it as a
                // subscription. How often it says it comes is not evidence (R19 b).
                let own = card.renewalDate != nil || groupDay != nil || card.trialEndsAt != nil || card.markedOut || card.timed
                    || card.filedAsSubscription
                if own { rowEvidence.insert(item.id) }
                // Every priced row under a list's heading or a day's header is a sibling, whatever its own evidence.
                if groupOpen, card.amount != nil { groupRows[groupSerial, default: []].append(item.id) }
            }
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
            var card = PendingCard(name: resolved.name, category: resolved.category, amount: charge.amount, currency: charge.currency,
                                   frequency: nil, renewalDate: date, trialEndsAt: nil, isCancelled: false,
                                   paymentMethod: cleaned.paymentMethod ?? context.paymentMethod, lastMinY: line.minY,
                                   repeats: resolved.isSubscription || bank.repeats, currencyAssumed: charge.currencyAssumed, chargeDate: date)
            card.repeatsFiled = card.repeats
            card.known = resolved.isKnown
            return card
        }

        for (index, line) in lines.enumerated() {
            let text = line.text
            let lower = text.lowercased()
            let next = index + 1 < lines.count ? lines[index + 1] : nil
            // G9: a bank's rows start where its list starts; nothing above it is a row or gives a date.
            if let top = page.listTop, line.midY > top + 0.0001 { continue }
            // R20: a title or navigation bar ("<  Subscriptions  Add") is no row; a state that says the payment never
            // happened ("Expired", "Declined") keeps the row it is on or under out; a one-time payment never repeats.
            if isNavigationBar(line) { flushCurrent(); continue }
            // A section's heading ("Cancelled", "Abgelaufen", "期限切れ", "ملغاة" over the rows under it) is no state of the
            // row above it: it sits nearer the line under it, as a list's heading does (`listHeading` below).
            if !context.isApple, saysItNeverHappened(text), var card = current, card.lastMinY - line.maxY <= 0.085,
               !(isInactiveHeader(lower) && (next.map { line.minY - $0.maxY } ?? .greatestFiniteMagnitude) + 0.006 < card.lastMinY - line.maxY) {
                card.failed = true
                current = card
            }
            if !context.isApple, isOneTime(text), statementMoneyFigures(in: text).isEmpty, text.split(separator: " ").count <= 4 {
                if var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.04 { card.oneTime = true; current = card } else {
                    flushCurrent()
                    oneTimeSection = true
                }
                continue
            }
            if !context.isApple, oneTimeSection, namesRecurringList(text) { oneTimeSection = false }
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
                groupSerial += 1
                groupOpen = true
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
            if isListTotal(text) || isTabBar(line) || !context.isApple && (isSummaryLine(text) || isButtonRow(line)) {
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
            // A span of days is a summary's period (R16): it heads no rows and dates none; so does a chart's axis (R19 a).
            if !context.isApple, isPeriodLine(line, now: now, calendar: calendar) {
                flushCurrent()
                heading = nil
                groupDate = nil
                groupOpen = false
                continue
            }
            // A date alone heads the rows under it, or is the date of the priced row just above it.
            if !context.isApple, let day = dayOnlyLine(text, now: now, calendar: calendar, ahead: upcoming) {
                let below = next.map { line.minY - $0.maxY } ?? .greatestFiniteMagnitude
                let above = current.map { $0.lastMinY - line.maxY } ?? .greatestFiniteMagnitude
                // Under a day's header, a day set apart below a row heads the next rows; it is never that row's own day (R15).
                // Tight under the row it is the row's own (a feed's day under its amount, a day beside a pill).
                // On a list of bills a row may have no price: the day under it is still its own (R17).
                if var card = current, card.amount != nil || page.billsList, card.renewalDate == nil, groupDate == nil || above <= 0.012,
                   above <= 0.085, !(below + 0.006 < above) {
                    card.renewalDate = day
                    card.chargeDate = day
                    card.dayFromDayLine = true
                    card.lastMinY = line.minY
                    current = card
                } else {
                    flushCurrent()
                    heading = nil
                    groupDate = day
                    groupSerial += 1
                    groupOpen = true
                }
                continue
            }
            // R17: right under an account's number, its holder and its balance ("Jan Hofer  -1.356,25 €"): never a row.
            if !context.isApple, isAccountNumber(text) || isCardNumber(text) || isAccountLine(text) && statementMoneyFigures(in: text).isEmpty {
                flushCurrent()
                accountLine = index
                continue
            }
            // A share of a whole under a row ("11%"): that row is a category's or a holding's total.
            if !context.isApple, isShareLine(text) || isBudgetProgress(text), var card = current, card.lastMinY - line.maxY <= 0.085 {
                card.isShare = true
                card.lastMinY = line.minY
                current = card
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
                    if let day { groupDate = day; groupSerial += 1; groupOpen = true }
                    continue
                }
            }
            // Under a bank's row, where it was and when ("Los Gatos, CA", "09:14 · Subscription"): never a new item.
            if !context.isApple, price == nil, isPlaceLine(text) || startsWithTimeOfDay(text) {
                if var card = current, card.lastMinY - line.maxY <= 0.085 {
                    card.lastMinY = line.minY
                    // The bank files the row as a subscription ("17:00 Subscriptions"): a repeat mark (R15).
                    if filesAsSubscription(text) { card.repeats = true; card.filedAsSubscription = true; card.repeatsFiled = true }
                    if startsWithTimeOfDay(text) { card.timed = true }
                    if isMoneyIn(name: "", sublines: [text]) { card.moneyIn = true }
                    current = card
                }
                continue
            }
            if !context.isApple, price == nil, attachKind(text, line) { continue }
            // R19: the line under a row's name filing it as a bill ("Miete", "KFZ-Versicherung", "Strom"): a bill, not a row.
            if !context.isApple, price == nil, var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.04,
               isBill(text), text.split(separator: " ").count <= 3, !text.contains(where: \.isNumber) {
                card.billKind = true
                card.lastMinY = line.minY
                current = card
                continue
            }
            // R20: a tag tight under a row's name that is no name of its own ("SONSTIGES", a category): the row's, and the
            // row keeps reading what comes under it ("JÄHRLICH").
            if !context.isApple, price == nil, var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.04,
               !text.contains(where: \.isNumber), extractFrequency(in: lower) == nil, !saysItNeverHappened(text), !isOneTime(text),
               !looksLikeAName(text, scripts: page.scripts) {
                card.lastMinY = line.minY
                current = card
                continue
            }
            // Under a priced row, a day and what it was ("Nov 19 · Automatic Payment", "in 3 days · Monthly", "Mar 14 · Yearly"):
            // the row's date and how often it comes, never a row of its own.
            if !context.isApple, price == nil, var card = current, card.amount != nil, card.lastMinY - line.maxY <= 0.085,
               let day = datedDetail(text, now: now, calendar: calendar, ahead: upcoming) ?? daysFromNow(text, now: now, calendar: calendar)
                ?? (isRowDetail(text) && (page.billsList || !isAccountDate(text)) ? extractDateInfo(in: lower, now: now, calendar: calendar).date : nil) {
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
            // A count in brackets ("Gesamter Kontostand (3/3)", one page of three) is never a day.
            let dateInfo = extractDateInfo(in: text.replacingOccurrences(of: #"\(\s*\d{1,2}\s*/\s*\d{1,2}\s*\)"#, with: " ",
                                                                         options: .regularExpression), now: now, calendar: calendar)
            // R16 (b): a day's word is a repeat mark when it names a renewal or a trial ("Renews Dec 19"), or on Apple's list;
            // a bill's "due Jun 19" on a bank's page is not one.
            let renews = dateInfo.hasKeyword && (context.isApple || namesARenewal(lower))
            /// R16 (d): the amount carries its own mark of money out, or the page marks money in with "+" and leaves charges bare.
            let markedOut = price.map { !isUnmarked(text, at: $0.range) } ?? false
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
                // R20 (c): a date with a label of its own is the account's, unless the page lists bills.
                let rowDate = !context.isApple && !page.billsList && isAccountDate(text) ? nil : row.date ?? dateInfo.date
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
                    repeats: listRepeats || resolved.isSubscription || freq != nil || fourWeeks || twoMonths || renews || row.repeats,
                    everyFourWeeks: fourWeeks,
                    everyTwoMonths: twoMonths,
                    currencyAssumed: price.currencyAssumed,
                    chargeDate: context.isApple || dateInfo.hasKeyword ? nil : rowDate
                )
                // A page that marks money in with "+" and leaves its charges bare: a bare amount on a row's own line is a charge.
                card.markedOut = markedOut || page.plusMarksMoneyIn
                card.isAccount = accountLine == index - 1
                card.repeatsFiled = listRepeats || renews || row.repeats || resolved.isSubscription
                card.known = resolved.isKnown
                card.failed = !context.isApple && saysItNeverHappened(text)
                card.oneTime = oneTimeSection || isOneTime(text)
                if !context.isApple, isAccountLine(text) { card.isAccount = true }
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
                                            repeats: freq != nil || fourWeeks || twoMonths || renews,
                                            everyFourWeeks: fourWeeks, everyTwoMonths: twoMonths, filed: renews)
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
                    card.markedOut = markedOut
                }
                if let freq, (price != nil || card.frequency == nil) { card.frequency = freq; card.repeats = true }
                if fourWeeks { card.everyFourWeeks = true; card.repeats = true }
                if twoMonths { card.everyTwoMonths = true; card.repeats = true }
                if renews { card.repeats = true; card.repeatsFiled = true }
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
                              inSubscriptionList: listRepeats, cardAlreadyHasPrice: card.amount != nil,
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
                        repeats: listRepeats || resolved.isSubscription || freq != nil || fourWeeks || twoMonths || renews
                            || bank?.repeats == true,
                        everyFourWeeks: fourWeeks,
                        everyTwoMonths: twoMonths,
                        currencyAssumed: price?.currencyAssumed ?? false,
                        chargeDate: bank == nil || dateInfo.hasKeyword ? nil : dateInfo.date
                    )
                    card.markedOut = markedOut
                    card.isAccount = accountLine == index - 1
                    card.repeatsFiled = listRepeats || renews || bank?.repeats == true || resolved.isSubscription
                    card.known = resolved.isKnown
                    card.oneTime = oneTimeSection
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
        if !context.isApple, page.bank, !items.isEmpty {
            items = withEvidence(items, lines: lines, subscriptions: context.listRepeats, bills: page.billsList, statement: isStatement,
                                 own: rowEvidence, groups: Array(groupRows.values), catalog: catalog)
        }
        return items
    }
}
