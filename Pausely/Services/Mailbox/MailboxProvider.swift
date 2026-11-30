import Foundation

/// A message in a provider's own terms (Gmail id, Graph id, or IMAP folder + UID).
struct MessageRef: Hashable, Codable, Sendable {
    let id: String
    var folder: String? = nil
}

/// What triage needs to decide whether a message is worth reading in full.
struct MessageSummary: Sendable {
    let ref: MessageRef
    var from: String
    var subject: String
    var snippet: String = ""
    var labelIds: [String] = []
    var receivedDate: Date?
    var messageID: String?
}

/// One inbox, reached one way (Gmail API, Microsoft Graph or IMAP). Every provider is read-only.
/// The scanner drives it: open → candidates → summaries → rawMessage for the few worth reading → close.
/// Providers live on the main actor, like the scanner that drives them: their work is waiting on the
/// network, and it means a provider's own state is only ever touched from one place.
@MainActor
protocol MailboxProvider: AnyObject {
    var account: MailboxAccount { get }
    /// Signs in or refreshes tokens, and for IMAP opens a TLS connection.
    func open() async throws
    /// The messages worth considering: every search pass on a first scan, only mail since `cursor` later.
    func candidates(plan: InboxSearchPlan, cursor: String?) async throws -> (refs: [MessageRef], cursor: String?)
    /// Sender, subject and date, without reading bodies.
    func summaries(_ refs: [MessageRef]) async throws -> [MessageSummary]
    /// The whole message as raw MIME, for `MIMEParser`.
    func rawMessage(_ ref: MessageRef) async throws -> Data?
    func close() async
    /// Signs out at the provider where possible (revokes tokens).
    func revoke() async
    /// How many whole messages may be read at once. One for IMAP, whose single connection answers in
    /// turn; more for the web APIs, which pace themselves.
    var parallelReads: Int { get }
    func rawMessages(_ refs: [MessageRef]) async throws -> [MessageRef: Data]
}

extension MailboxProvider {
    var parallelReads: Int { 1 }

    /// Several whole messages; individual unreadable messages are skipped, while auth expiry, throttling,
    /// cancellation, or a complete batch failure are propagated so the scan never finishes silently empty.
    func rawMessages(_ refs: [MessageRef]) async throws -> [MessageRef: Data] {
        var out: [MessageRef: Data] = [:]
        var lastError: Error?
        for ref in refs {
            try Task.checkCancellation()
            do {
                if let raw = try await rawMessage(ref) { out[ref] = raw }
            } catch MailboxError.authExpired {
                throw MailboxError.authExpired
            } catch MailboxError.throttled(let retry) {
                throw MailboxError.throttled(retryAfter: retry)
            } catch MailboxError.cancelled {
                throw MailboxError.cancelled
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        if out.isEmpty, !refs.isEmpty, let lastError { throw lastError }
        return out
    }
}

enum MailboxError: LocalizedError, Equatable {
    case notConfigured(String)
    case authFailed(String)
    case authExpired
    case network(String)
    case server(String)
    case throttled(retryAfter: TimeInterval)
    case insecure(String)
    /// The provider says the item (or a sync position) no longer exists.
    case notFound
    case cancelled
    /// Microsoft gave no access: a work or school account its organization hasn't let Pausely read, or
    /// access declined on Microsoft's page. Nothing was connected (`OAuthSession.refusal`).
    case notApproved

    var errorDescription: String? {
        switch self {
        case .notConfigured(let detail): return detail
        case .authFailed(let detail): return detail
        case .authExpired: return L10n.string("Your sign-in expired. Reconnect this inbox.")
        case .network(let detail): return L10n.string("Couldn't reach the mail server. \(detail)")
        case .server(let detail): return L10n.string("The mail server said: \(detail)")
        case .throttled: return L10n.string("The mail server asked Pausely to slow down. Try again in a few minutes.")
        case .insecure(let detail): return detail
        case .notFound: return L10n.string("Not found.")
        case .cancelled: return L10n.string("Stopped.")
        case .notApproved:
            return L10n.string("Microsoft didn't give Pausely access to this mailbox, so nothing was connected. A work or school account may need its organization's approval first: its IT administrator can give it. Until then, you can import from screenshots or add subscriptions by hand.")
        }
    }
}

// MARK: - What every scan looks for

/// The search passes every provider runs (see INBOX_PLAN.md, "the strict regimen"), in provider-neutral
/// form. Each provider turns them into its own query language.
struct InboxSearchPlan {
    /// Only mail received on or after this date.
    var since: Date
    /// Senders of known subscriptions (pass 3).
    var billerDomains: [String]
    /// Platforms that bill on behalf of others (pass 4).
    var platformDomains: [String]
    /// Receipt, renewal, trial, price-change, cancellation and failed-payment wording (pass 5).
    var subjectTerms: [String]
    /// Upper bound on messages considered per inbox, newest first.
    var maxCandidates = InboxSearchPlan.standardLimit
    /// How many possible receipts one search looks at in each inbox, newest first.
    static let standardLimit = 1_500

    static let platforms = [
        "apple.com", "email.apple.com", "google.com", "googleplay.com", "paypal.com", "stripe.com", "paddle.com",
        "paddle.net", "chargebee.com", "recurly.com", "shopify.com", "amazon.com", "amazon.ca", "amazon.co.uk",
        "amazon.de", "amazon.fr", "amazon.es", "amazon.co.jp", "microsoft.com", "patreon.com", "substack.com",
        "fastspring.com", "gumroad.com", "lemonsqueezy.com", "2checkout.com", "zuora.com"
    ]

    /// Subject words in English, French, Spanish, German, Japanese, Arabic, Italian and Portuguese.
    static let subjectWords = [
        // English
        "receipt", "invoice", "subscription", "renewal", "renews", "membership", "your plan", "free trial",
        "trial ends", "price change", "price increase", "payment received", "payment failed", "billing",
        "auto-renew", "cancelled", "canceled",
        // French
        "reçu", "facture", "abonnement", "renouvellement", "essai gratuit",
        // Spanish
        "recibo", "factura", "suscripción", "renovación", "prueba gratuita",
        // German
        "Rechnung", "Quittung", "Abonnement", "Verlängerung", "Probeabo", "Kündigung",
        // Japanese
        "領収書", "請求書", "サブスクリプション", "定期購入", "更新", "無料体験",
        // Arabic
        "إيصال", "فاتورة", "اشتراك", "تجديد",
        // Italian
        "ricevuta", "fattura", "abbonamento", "rinnovo",
        // Portuguese
        "assinatura", "renovação", "fatura"
    ]

    static func standard(catalog: MerchantCatalog, since: Date) -> InboxSearchPlan {
        let platformSet = Set(platforms)
        var seen = Set<String>()
        let billers = catalog.profiles.flatMap(\.domains).filter { domain in
            !platformSet.contains(domain) && seen.insert(domain).inserted
        }
        return InboxSearchPlan(since: since, billerDomains: billers, platformDomains: platforms, subjectTerms: subjectWords)
    }

    /// Splits a list into chunks of at most `size`, for providers that limit query length.
    static func batches<T>(_ items: [T], size: Int) -> [[T]] {
        stride(from: 0, to: items.count, by: max(1, size)).map { Array(items[$0..<min($0 + size, items.count)]) }
    }
}
