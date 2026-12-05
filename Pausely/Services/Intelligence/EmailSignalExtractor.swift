import Foundation

// MARK: - Raw Email
/// What the scanner hands over for ONE email. It lives in memory only for the duration of extraction.
struct RawEmail {
    var id: String
    var date: Date
    var from: String
    var subject: String
    var bodyText: String
    var bodyHTML: String?
    /// Lower-cased header name → value (first occurrence).
    var headers: [String: String]
    var labelIds: [String]
}

// MARK: - Ambiguity (on-device classifier hook)

enum ReceiptVerdict: Equatable {
    case recurring(BillingFrequency?)
    case oneTime
    case unsure
}

/// Optional on-device classifier for receipts the rules cannot decide (e.g. Apple's on-device language model).
@MainActor
protocol AmbiguousReceiptClassifier {
    func classify(merchantGuess: String?, subject: String, excerpt: String) async -> ReceiptVerdict
}

struct ExtractionResult: Sendable {
    var signal: ReceiptSignal
    /// Present only when the rules could not tell recurring from one-time. Trimmed text for the on-device classifier.
    var ambiguousExcerpt: String?
    var merchantGuess: String?
    var subject: String = ""
}

extension ReceiptSignal {
    func applying(_ verdict: ReceiptVerdict) -> ReceiptSignal {
        var copy = self
        switch verdict {
        case .recurring(let frequency):
            copy.renewalLanguage = true
            copy.oneTimeLanguage = false
            if let frequency { copy.cadenceHint = frequency }
        case .oneTime:
            copy.oneTimeLanguage = true
        case .unsure:
            break
        }
        return copy
    }
}

// MARK: - Header Intelligence

struct HeaderIntel: Equatable {
    var hasUnsubscribe: Bool
    var bulk: Bool
    /// Domain whose DKIM signature the receiving server verified. Reveals the real sender behind relay/ESP
    /// "From" addresses. Only the receiver's Authentication-Results is trusted, never a bare DKIM-Signature
    /// header, which anyone can write.
    var authenticatedDomain: String?
    /// The receiving server's verdicts, when it recorded them.
    var hasAuthenticationResults = false
    var dkimPassDomains: [String] = []
    var spfPassDomain: String?
    var dmarcFailed = false
    var dmarcPassed = false
    var dkimFailed = false
    var spfFailed = false

    static func analyze(headers: [String: String]) -> HeaderIntel {
        let unsubscribe = headers["list-unsubscribe"] != nil
        let precedence = (headers["precedence"] ?? "").lowercased()
        let bulk = precedence == "bulk" || precedence == "list" || precedence == "junk" || headers["list-id"] != nil

        var intel = HeaderIntel(hasUnsubscribe: unsubscribe, bulk: bulk, authenticatedDomain: nil)
        if let results = headers["authentication-results"] {
            intel.hasAuthenticationResults = true
            intel.dkimPassDomains = allMatches(in: results, pattern: "dkim=pass[^;]*?header\\.(?:d|i)=@?([A-Za-z0-9.\\-]+)")
                .map { MerchantCatalog.registrableDomain($0) }
            intel.authenticatedDomain = intel.dkimPassDomains.first
            intel.spfPassDomain = firstMatch(in: results, pattern: "spf=pass[^;]*?smtp\\.mailfrom=(?:[^@;\\s]*@)?([A-Za-z0-9.\\-]+)")
                .map { MerchantCatalog.registrableDomain($0) }
            intel.dmarcFailed = firstMatch(in: results, pattern: "(dmarc=fail)") != nil
            intel.dmarcPassed = firstMatch(in: results, pattern: "(dmarc=pass)") != nil
            intel.dkimFailed = firstMatch(in: results, pattern: "(dkim=fail)") != nil
            intel.spfFailed = firstMatch(in: results, pattern: "(spf=(?:soft)?fail)") != nil
        }
        return intel
    }

    /// The receiving server says the sender isn't who it claims: DMARC failed, or (with no DMARC verdict)
    /// DKIM or SPF failed and nothing passed for the From domain. Conservative on purpose: when the server
    /// recorded nothing, or passed DMARC, the message is not treated as forged.
    func isSpoofed(fromDomain: String) -> Bool {
        guard hasAuthenticationResults, !fromDomain.isEmpty else { return false }
        if dmarcFailed { return true }
        if dmarcPassed { return false }
        let from = MerchantCatalog.registrableDomain(fromDomain)
        let aligned = dkimPassDomains.contains(from) || spfPassDomain == from
        return !aligned && (dkimFailed || spfFailed)
    }

    private static func allMatches(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { match in
            guard match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: match.range(at: 1)).lowercased()
        }
    }

    private static func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: match.range(at: 1)).lowercased()
    }

    /// The domain to resolve the merchant from: the DKIM-authenticated one when the From domain is only a relay.
    static func effectiveDomain(from: String, authenticated: String?) -> String {
        guard let authenticated else { return from }
        let fromRegistrable = MerchantCatalog.registrableDomain(from)
        let isRelay = MerchantCatalog.relayDomains.contains(fromRegistrable) || MerchantCatalog.freeMailDomains.contains(fromRegistrable)
        let authIsRelay = MerchantCatalog.relayDomains.contains(authenticated) || MerchantCatalog.freeMailDomains.contains(authenticated)
        if isRelay && !authIsRelay { return authenticated }
        return from
    }
}

// MARK: - Platform Hints

enum PlatformHints {
    struct Hint: Equatable {
        var platform: String
        var merchant: String?
    }

    static func detect(fromDomain: String, subject: String, body: String) -> Hint? {
        let registrable = MerchantCatalog.registrableDomain(fromDomain)
        let subjectLower = subject.lowercased()
        let bodyLower = body.prefix(8_000).lowercased()

        if registrable == "stripe.com" {
            return Hint(platform: "stripe", merchant: merchantFromSubject(subject))
        }
        // Apple and Google come before the generic "receipt from" check: "Your receipt from Apple." is Apple's.
        if registrable == "apple.com" || fromDomain.hasSuffix("apple.com") {
            guard subjectLower.contains("receipt") || subjectLower.contains("subscription") || subjectLower.contains("invoice") else { return nil }
            return Hint(platform: "apple", merchant: appleItemName(from: body))
        }
        if registrable == "google.com" || registrable == "googleplay.com" {
            let isPlay = subjectLower.contains("subscription") || subjectLower.contains("google play") || subjectLower.contains("google one") || bodyLower.contains("google play")
            guard isPlay else { return nil }
            var name: String?
            if let match = subject.range(of: #"Your (.+?) subscription"#, options: .regularExpression) {
                name = String(subject[match]).replacingOccurrences(of: "Your ", with: "").replacingOccurrences(of: " subscription", with: "")
            } else if subjectLower.contains("google one") { name = "Google One" }
            return Hint(platform: "googleplay", merchant: name)
        }
        if registrable.hasPrefix("paypal.") {
            guard subjectLower.contains("subscription") || subjectLower.contains("recurring") || subjectLower.contains("automatic payment") else { return nil }
            return Hint(platform: "paypal", merchant: merchantFromSubject(subject) ?? paypalMerchant(from: body))
        }
        if registrable == "paddle.com" || registrable == "paddle.net" || bodyLower.contains("paddle.com") {
            return Hint(platform: "paddle", merchant: merchantFromSubject(subject))
        }
        if subjectLower.contains("receipt from") || subjectLower.contains("invoice from") {
            return Hint(platform: "stripe", merchant: merchantFromSubject(subject))
        }
        return nil
    }

    /// "Your receipt from Notion" → "Notion". "Invoice from Brightline CRM #1234" → "Brightline CRM".
    static func merchantFromSubject(_ subject: String) -> String? {
        let patterns = [
            #"(?:receipt|invoice|statement)\s+from\s+([A-Za-z0-9][A-Za-z0-9\s\-\.&']*?)(?:\s+#|\s+\(|\.\s|\.$|,|$)"#,
            // Stripe's own wording: "Your Acme receipt [#1217-3050]".
            #"^your\s+([A-Za-z0-9][A-Za-z0-9\s\-\.&']{1,40}?)\s+(?:receipt|invoice)\b"#,
            #"(?:payment|automatic payment|payment sent)\s+to\s+([A-Za-z0-9][A-Za-z0-9\s\-\.&']*?)(?:\s+#|\s+\(|\.\s|\.$|,|$)"#,
            #"^([A-Za-z0-9][A-Za-z0-9\s]{1,30}?)[\s\-–:]+(?:subscription|invoice|receipt|billing|renewal)"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: subject, range: NSRange(subject.startIndex..., in: subject)),
                  let range = Range(match.range(at: 1), in: subject) else { continue }
            let name = String(subject[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if name.count >= 2 { return name }
        }
        return nil
    }

    static func appleItemName(from body: String) -> String? {
        let pattern = #"([A-Za-z][A-Za-z0-9\s\-\+\.]{2,40})\s*\n\s*[A-Z]{0,2}[\$€£]\s?[\d.,]+"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let range = Range(match.range(at: 1), in: body) else { return nil }
        return String(body[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func paypalMerchant(from body: String) -> String? {
        let pattern = #"(?:automatic payment to|subscription to|payment to)\s+([A-Za-z0-9][A-Za-z0-9\s\-\.]{1,40}?)(?:\s+has been|\s+was|\s+for|\.|\n)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: body, range: NSRange(body.startIndex..., in: body)),
              let range = Range(match.range(at: 1), in: body) else { return nil }
        return String(body[range]).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Triage (metadata first)

/// Decides from cheap metadata (headers, snippet, labels) whether an email deserves a full read.
/// Deliberately permissive: skipping a real receipt is worse than reading an extra email.
enum EmailTriage {
    private static let billingWords = [
        "receipt", "invoice", "payment", "paid", "billed", "billing", "charged", "charge", "renew", "subscription",
        "membership", "trial", "price", "cancel", "order", "statement", "your plan", "confirmation", "total",
        "amount", "due", "refund", "thanks for", "thank you for", "welcome to", "plan", "upgrade", "expires"
    ]

    static func shouldReadBody(from: String, subject: String, snippet: String, labelIds: [String],
                               catalog: MerchantCatalog = .builtin) -> Bool {
        let text = (subject + " " + snippet).lowercased()
        // The words the search asks for, in every language it asks in: with English words only, an Arabic
        // receipt from a sender not in the catalog was found and then never opened (Shahid, 2026-11-22).
        let hasBillingWords = billingWords.contains { text.contains($0) }
            || InboxSearchPlan.subjectWords.contains { text.contains($0.lowercased()) }
        if hasBillingWords { return true }
        if labelIds.contains("CATEGORY_PURCHASES") { return true }
        let sender = EmailSignalExtractor.parseSender(from)
        if catalog.isKnownDomain(sender.domain) && !labelIds.contains("CATEGORY_PROMOTIONS") { return true }
        return false
    }
}

// MARK: - HTML → text

enum HTMLText {
    /// Caps raw HTML before regex stripping so a multi-megabyte spam email cannot stall extraction.
    private static let maxInputCharacters = 512_000

    /// Converts HTML to readable plain text, keeping line structure so line-oriented patterns still work.
    static func plain(_ html: String) -> String {
        var text = html.count > maxInputCharacters ? String(html.prefix(maxInputCharacters)) : html
        for tag in ["script", "style", "head"] {
            if let regex = try? NSRegularExpression(pattern: "<\(tag)[^>]*>.*?</\(tag)>",
                                                    options: [.caseInsensitive, .dotMatchesLineSeparators]) {
                let range = NSRange(location: 0, length: (text as NSString).length)
                text = regex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
            }
        }
        text = text.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</(p|div|tr|li|h[1-6]|table|section)>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "</t[dh]>", with: "  ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        text = decodeEntities(text)
        let lines = text.components(separatedBy: .newlines).map {
            $0.replacingOccurrences(of: "[ \\t\\x{00A0}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        }
        return lines.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    static func decodeEntities(_ string: String) -> String {
        var s = string
        let named = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&apos;": "'",
                     "&euro;": "€", "&pound;": "£", "&yen;": "¥", "&cent;": "¢", "&ndash;": "–", "&mdash;": "—"]
        for (entity, value) in named { s = s.replacingOccurrences(of: entity, with: value) }
        // Numeric entities: &#8364; and &#x20AC;
        if let regex = try? NSRegularExpression(pattern: "&#(x?[0-9A-Fa-f]+);") {
            let ns = s as NSString
            var result = ""
            var last = 0
            for match in regex.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                result += ns.substring(with: NSRange(location: last, length: match.range.location - last))
                let code = ns.substring(with: match.range(at: 1))
                let value = code.lowercased().hasPrefix("x") ? UInt32(code.dropFirst(), radix: 16) : UInt32(code)
                if let value, let scalar = Unicode.Scalar(value) { result.unicodeScalars.append(scalar) }
                last = match.range.location + match.range.length
            }
            result += ns.substring(from: last)
            s = result
        }
        return s
    }
}

// MARK: - Extractor

/// Reduces ONE email to a compact `ReceiptSignal`. Pure and deterministic: the same input always gives the same output,
/// which is what makes the whole detection pipeline testable without touching a real mailbox.
enum EmailSignalExtractor {

    struct RawBatchItem: Sendable {
        let id: String
        let raw: Data
        let receivedDate: Date?
        let labelIds: [String]
    }

    /// Parses and extracts a fetched batch of raw MIME messages off the main actor in parallel,
    /// returning results in the exact original order of `items`.
    nonisolated static func extractBatch(_ items: [RawBatchItem], catalog: MerchantCatalog) async -> [[ExtractionResult]] {
        guard !items.isEmpty else { return [] }
        if items.count == 1, let first = items.first {
            let parsed = await Task.detached(priority: .userInitiated) {
                guard let email = MIMEParser.parse(first.raw, id: first.id, receivedDate: first.receivedDate, labelIds: first.labelIds) else {
                    return [ExtractionResult]()
                }
                return extractAll(email, catalog: catalog)
            }.value
            return [parsed]
        }
        return await Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: (Int, [ExtractionResult]).self) { group in
                for (index, item) in items.enumerated() {
                    group.addTask {
                        guard let email = MIMEParser.parse(item.raw, id: item.id, receivedDate: item.receivedDate, labelIds: item.labelIds) else {
                            return (index, [])
                        }
                        return (index, extractAll(email, catalog: catalog))
                    }
                }
                var ordered = Array(repeating: [ExtractionResult](), count: items.count)
                for await (index, results) in group {
                    ordered[index] = results
                }
                return ordered
            }
        }.value
    }

    /// Every fact an email holds. Almost always one; an App Store receipt lists each subscription with
    /// its own price and renewal line, and yields one per subscription (and none for one-off purchases).
    static func extractAll(_ email: RawEmail, catalog: MerchantCatalog = .builtin) -> [ExtractionResult] {
        let sender = parseSender(email.from)
        let text = email.bodyText.isEmpty ? HTMLText.plain(email.bodyHTML ?? "") : email.bodyText
        // A family member's copy says what was bought with their account; the organiser's copy is the bill.
        if AppleReceipt.isApple(sender.domain), AppleReceipt.isFamilyNotice(text) { return [] }
        guard AppleReceipt.isAppleBilling(fromDomain: sender.domain, subject: email.subject) else {
            return [extract(email, catalog: catalog)].compactMap { $0 }
        }
        guard let items = AppleReceipt.items(in: text) else {
            // Not a layout this reader knows: fall back to reading it as one receipt.
            return [extract(email, catalog: catalog)].compactMap { $0 }
        }
        let intel = HeaderIntel.analyze(headers: email.headers)
        let spoofed = intel.isSpoofed(fromDomain: sender.domain)
        return items.filter(\.renews).enumerated().map { index, item in
            let signal = ReceiptSignal(
                id: index == 0 ? email.id : "\(email.id)#\(index)", date: email.date, senderDomain: sender.domain,
                senderName: sender.name, merchantHint: item.title, platform: "apple", kind: .charge, amount: item.amount,
                currency: item.currency, cadenceHint: item.frequency, trialDays: nil, renewalLanguage: true,
                oneTimeLanguage: false, promotional: false, markup: nil, hasUnsubscribe: intel.hasUnsubscribe,
                bulkMail: intel.bulk, spoofSuspected: spoofed ? true : nil)
            return ExtractionResult(signal: signal, ambiguousExcerpt: nil, merchantGuess: item.title, subject: email.subject)
        }
    }

    static func extract(_ email: RawEmail, catalog: MerchantCatalog = .builtin) -> ExtractionResult? {
        let sender = parseSender(email.from)
        let intel = HeaderIntel.analyze(headers: email.headers)
        let domain = HeaderIntel.effectiveDomain(from: sender.domain, authenticated: intel.authenticatedDomain)
        let labelPromo = email.labelIds.contains("CATEGORY_PROMOTIONS")

        let text = email.bodyText.isEmpty ? HTMLText.plain(email.bodyHTML ?? "") : email.bodyText
        let analysis = ReceiptTextAnalyzer.analyze(subject: email.subject, body: text, promotional: labelPromo)
        let markup = email.bodyHTML.flatMap { StructuredReceiptParser.parse(html: $0) }
        let platform = PlatformHints.detect(fromDomain: sender.domain, subject: email.subject, body: text)

        // Merge evidence. Product names (Amazon *Prime*, *DashPass*) beat generic seller names.
        let hint = analysis.productHint ?? markup?.merchant ?? platform?.merchant
        let amount = markup?.amount ?? analysis.money?.amount
        // A bare "$" takes the dollar the email names elsewhere, or its sender's country (DollarHint).
        let currency = markup?.currency ?? analysis.money?.currency
            ?? (amount != nil ? DollarHint.currency(text: email.subject + "\n" + text, senderDomain: sender.domain) : nil)
        let cadence = markup?.cadence ?? analysis.frequency

        var flags = analysis.flags
        if let markup {
            if markup.kind == .subscription {
                flags.renewal = true
                flags.oneTime = false
            } else if markup.kind.isOneTime && analysis.productHint == nil {
                flags.oneTime = true
                flags.renewal = false
            }
        }

        // A receipt wrongly filed under Promotions must not be discarded when the markup proves it is a receipt.
        let markupProvesReceipt = markup != nil && markup?.kind != .parcel
        // Most inboxes have no "Promotions" label. Mail with an unsubscribe header that neither calls itself a
        // receipt nor says an amount was charged is an offer, whatever prices it quotes. (In a measured real
        // mailbox, most mail carried that header and no billing mail did.)
        let bulkOffer = intel.hasUnsubscribe && !analysis.chargeEvidence
            && !ReceiptTextAnalyzer.subjectSaysReceipt(email.subject)
        let promotional = (labelPromo || flags.marketing || bulkOffer) && !markupProvesReceipt

        var kind = ReceiptTextAnalyzer.classify(flags: flags, hasAmount: amount != nil)
        if markupProvesReceipt, amount != nil, !flags.cancelled, !flags.refund { kind = .charge }

        // Keep only emails that say something useful: a charge or a lifecycle event.
        let lifecycle: Set<EmailKind> = [.trialStarted, .trialEnding, .priceChange, .cancellation, .paymentFailed]
        guard amount != nil || lifecycle.contains(kind) else { return nil }

        // A "Netflix receipt" that Netflix didn't send must never become proof of a subscription.
        let claimsKnownMerchant = catalog.isKnownDomain(sender.domain)
        let spoofed = claimsKnownMerchant && intel.isSpoofed(fromDomain: sender.domain)

        let signal = ReceiptSignal(
            id: email.id, date: email.date, senderDomain: domain, senderName: sender.name, merchantHint: hint,
            platform: platform?.platform ?? "direct", kind: kind, amount: amount, currency: currency,
            cadenceHint: cadence, trialDays: analysis.trialDays, renewalLanguage: flags.renewal,
            oneTimeLanguage: flags.oneTime, promotional: promotional,
            markup: markup?.kind, hasUnsubscribe: intel.hasUnsubscribe, bulkMail: intel.bulk,
            spoofSuspected: spoofed ? true : nil, nextAmount: analysis.nextAmount, introAmount: analysis.introAmount)

        // Ambiguous: a charge from a merchant we do not know, with no recurring or one-time language at all.
        var excerpt: String?
        let knownMerchant = hint != nil || catalog.isKnownDomain(domain)
        if kind == .charge, !flags.renewal, !flags.oneTime, !promotional, markup == nil, !knownMerchant, amount != nil {
            excerpt = String(text.prefix(1_400))
        }
        return ExtractionResult(signal: signal, ambiguousExcerpt: excerpt, merchantGuess: hint ?? sender.name, subject: email.subject)
    }

    // MARK: Sender parsing

    static func parseSender(_ header: String) -> (name: String, domain: String) {
        var name = header
        var address = header
        if let open = header.firstIndex(of: "<"), let close = header.firstIndex(of: ">"), open < close {
            name = String(header[..<open]).trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
            address = String(header[header.index(after: open)..<close])
        } else if header.contains("@") {
            name = ""
        }
        let domain = address.split(separator: "@").last.map { String($0).lowercased().trimmingCharacters(in: .whitespaces) } ?? ""
        return (name, domain)
    }
}

/// Which dollar a receipt means when its amount says only "$". Taken as the reader's own currency, US
/// receipts showed as Canadian dollars in Canada and as riyals in Saudi Arabia (the rating of 2026-11-22).
enum DollarHint {
    private static let codes = ["USD", "CAD", "AUD", "NZD", "SGD", "HKD"]
    private static let marks: [(String, String)] = [("US$", "USD"), ("CA$", "CAD"), ("C$", "CAD"), ("A$", "AUD"),
                                                    ("AU$", "AUD"), ("NZ$", "NZD"), ("S$", "SGD"), ("HK$", "HKD")]
    private static let countries: [(String, String)] = [(".ca", "CAD"), (".au", "AUD"), (".nz", "NZD"),
                                                         (".sg", "SGD"), (".hk", "HKD")]

    /// The one dollar currency the email names anywhere ("USD", "US$", "CAD"), else the one its sender's
    /// country domain implies; nil when neither says.
    static func currency(text: String, senderDomain: String) -> String? {
        var named = Set<String>()
        for code in codes where text.range(of: "\\b\(code)\\b", options: .regularExpression) != nil { named.insert(code) }
        // "US$" holds "S$" (Singapore): a mark counts only where no other capital comes before it.
        for (mark, code) in marks
        where text.range(of: "(?<![A-Z])" + NSRegularExpression.escapedPattern(for: mark), options: .regularExpression) != nil {
            named.insert(code)
        }
        if named.count == 1 { return named.first }
        let domain = senderDomain.lowercased()
        return countries.first { domain.hasSuffix($0.0) }?.1
    }

    /// The dollar a receipt that never says which is taken as: the reader's, when it is a dollar; US
    /// dollars otherwise, so "$" never becomes riyals or euros.
    static func assumed(readerCurrency: String) -> String {
        let code = MoneyFormat.normalizedCode(readerCurrency)
        return codes.contains(code) ? code : "USD"
    }
}
