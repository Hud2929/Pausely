import Foundation

/// Which company's cancellation help belongs to a subscription, going by its name.
///
/// Showing another company's steps, link and phone number is worse than showing none. So a name
/// matches a service only when it is that service: its name or one of its other names, written any
/// way ("Disney+", "disney plus", "DisneyPlus"), optionally followed by nothing but plan words
/// ("Netflix Premium", "Spotify Family (yearly)", "iCloud+ 200GB"). A name that merely contains or
/// resembles a service's name ("Loom" inside "Bloomberg") matches nothing, and the screen falls
/// back to a plain search.
struct ServiceMatcher {
    /// Every way of writing a service's name, squeezed to letters and digits → the service.
    private let byKey: [String: SubscriptionService]

    init(services: [SubscriptionService]) {
        var byKey: [String: SubscriptionService] = [:]
        // A service's own name always wins over another service's alias for the same words.
        for service in services {
            for name in [service.name, service.id] {
                let key = Self.words(name).joined()
                if !key.isEmpty, byKey[key] == nil { byKey[key] = service }
            }
        }
        for service in services {
            for alias in service.aliases {
                let key = Self.words(alias).joined()
                if !key.isEmpty, byKey[key] == nil { byKey[key] = service }
            }
        }
        self.byKey = byKey
    }

    func service(for name: String) -> SubscriptionService? {
        let words = Self.words(name)
        if let exact = byKey[words.joined()] { return exact }
        // The service's name, then only words that describe a plan. The longest name wins, so
        // "Apple Music Student" is Apple Music and never a shorter "Apple".
        for count in stride(from: words.count - 1, to: 0, by: -1) {
            guard let service = byKey[words.prefix(count).joined()] else { continue }
            if words.dropFirst(count).allSatisfy(Self.describesAPlan) { return service }
        }
        return nil
    }

    /// Lowercased words of letters and digits. "+" reads as "plus" and "&" as "and", accents are
    /// dropped, and everything else separates words.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "+", with: " plus ")
            .replacingOccurrences(of: "&", with: " and ")
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map(String.init)
    }

    /// Words that name a plan, a billing period or a size, never a different product. Words like
    /// "business" and "team" are left out on purpose: those plans are often cancelled somewhere else,
    /// so a service lists them among its other names only when its page covers them.
    static func describesAPlan(_ word: String) -> Bool {
        planWords.contains(word) || word.range(of: #"^\d+(gb|tb|k|p)?$"#, options: .regularExpression) != nil
    }

    static let planWords: Set<String> = [
        "premium", "plus", "pro", "professional", "basic", "standard", "essential", "essentials", "starter",
        "advanced", "lite", "unlimited", "ultimate", "ultra", "max", "extra", "classic", "preferred", "priority",
        "hd", "uhd", "digital",
        "individual", "personal", "family", "families", "duo", "student", "students", "person", "people",
        "monthly", "month", "annual", "annually", "yearly", "year",
        "plan", "subscription", "membership", "member", "tier", "trial",
        "ads", "ad", "with", "without", "no", "free", "supported",
        // "iCloud+ 2 TB", and the plans as the services write them in the app's other languages.
        "gb", "tb", "familie", "familia", "famille", "familiar", "estandar", "basico", "mit", "werbung", "con", "anuncios", "avec", "pub"
    ]
}

/// What Pausely can offer someone who wants to cancel a subscription, most exact first.
struct CancelHelp: Equatable {
    enum Kind: Equatable {
        /// Billed by Apple: cancelled in Settings, by the same steps for every Apple subscription.
        case appleSubscription
        /// Billed through Google Play: cancelled in Google Play Payments & subscriptions.
        case googlePlay
        /// A video subscription added to Prime Video: cancelled among Prime Video's subscriptions.
        case amazonChannel
        /// Anything else Amazon bills for (an app, a VPN, a membership): in Your Memberships & Subscriptions.
        case amazon
        /// Billed by Roku: cancelled on Roku's site.
        case roku
        /// Billed by the service itself, and Pausely has its guide: the exact page and the exact steps.
        case guide
        /// Nothing known: a web search for how to cancel it, said to be one.
        case search
    }

    let kind: Kind
    let link: URL?
    var guide: CancelGuide?

    private static let matcher = ServiceMatcher(services: ServiceDatabase.services)

    /// The service a subscription with this name belongs to, or nil. Exact names only (see `ServiceMatcher`).
    static func service(named name: String) -> SubscriptionService? {
        matcher.service(for: name)
    }

    // Amazon's own pages, by the country a person shops in: a subscription is held by that country's Amazon.
    // The addresses and the steps are Amazon's help pages' (read 2026-12-23); each address was asked for, and
    // the one used before (gp/video/settings/channels) is not found in Canada, France and six more.
    static let amazonMemberships: [String: String] = [
        "US": "https://www.amazon.com/yourmembershipsandsubscriptions",
        "CA": "https://www.amazon.ca/yourmembershipsandsubscriptions",
        "GB": "https://www.amazon.co.uk/yourmembershipsandsubscriptions",
        "IE": "https://www.amazon.ie/yourmembershipsandsubscriptions",
        "DE": "https://www.amazon.de/yourmembershipsandsubscriptions",
        "AT": "https://www.amazon.de/yourmembershipsandsubscriptions",
        "FR": "https://www.amazon.fr/yourmembershipsandsubscriptions",
        "ES": "https://www.amazon.es/yourmembershipsandsubscriptions",
        "IT": "https://www.amazon.it/yourmembershipsandsubscriptions",
        "NL": "https://www.amazon.nl/yourmembershipsandsubscriptions",
        "BE": "https://www.amazon.com.be/yourmembershipsandsubscriptions",
        "SE": "https://www.amazon.se/yourmembershipsandsubscriptions",
        "PL": "https://www.amazon.pl/yourmembershipsandsubscriptions",
        "AU": "https://www.amazon.com.au/yourmembershipsandsubscriptions",
        "JP": "https://www.amazon.co.jp/yourmembershipsandsubscriptions",
        "MX": "https://www.amazon.com.mx/yourmembershipsandsubscriptions",
        "BR": "https://www.amazon.com.br/yourmembershipsandsubscriptions",
        "IN": "https://www.amazon.in/yourmembershipsandsubscriptions",
        "SA": "https://www.amazon.sa/yourmembershipsandsubscriptions",
        "AE": "https://www.amazon.ae/yourmembershipsandsubscriptions",
        "EG": "https://www.amazon.eg/yourmembershipsandsubscriptions"
    ]
    /// Where Prime Video add-ons are cancelled. Everywhere else it is Prime Video's own settings.
    static let primeVideoSubscriptions: [String: String] = [
        "US": "https://www.amazon.com/myac",
        "GB": "https://www.amazon.co.uk/myac",
        "DE": "https://www.amazon.de/myac",
        "AT": "https://www.amazon.de/myac",
        "JP": "https://www.amazon.co.jp/myac"
    ]
    static let primeVideoElsewhere = "https://www.primevideo.com/settings"

    static func amazonLink(video: Bool, region: String? = Locale.current.region?.identifier) -> URL? {
        let region = region ?? "US"
        return URL(string: video ? primeVideoSubscriptions[region] ?? primeVideoElsewhere
                                 : amazonMemberships[region] ?? "https://www.amazon.com/yourmembershipsandsubscriptions")
    }

    /// Roku's page for a person's subscriptions, and its own steps (support.roku.com/article/manage-or-cancel-subscriptions,
    /// read 2026-12-25). Disney+, Hulu, ESPN and Sling are cancelled with them even when Roku bills: their guides don't list it.
    static let rokuSubscriptions = URL(string: "https://my.roku.com/subscriptions")

    static func rokuSteps(name: String) -> [String] {
        let steps: [(CancelGuide.Step.Action, String)] = [(.signIn, "my.roku.com/subscriptions"), (.open, "My subscriptions"), (.pick, name), (.tap, "Turn off auto-renew")]
        return steps.map { CancelGuide.Step(action: $0.0, target: $0.1).sentence }
    }

    /// Amazon's own steps, for something Amazon bills for.
    static func amazonSteps(video: Bool, name: String) -> [String] {
        let steps: [(CancelGuide.Step.Action, String)] = video
            ? [(.signIn, "Amazon"), (.open, "Subscriptions"), (.pick, name), (.tap, "Cancel")]
            : [(.signIn, "Amazon"), (.open, "Your Memberships & Subscriptions"), (.pick, name), (.tap, "Manage Subscription"), (.tap, "Cancel Subscription")]
        return steps.map { CancelGuide.Step(action: $0.0, target: $0.1).sentence }
    }

    /// Google Play's subscriptions page.
    static let googlePlaySubscriptions = URL(string: "https://play.google.com/store/account/subscriptions")

    private static let appleBillerNames: Set<String> = [
        "apple", "app store", "app store billing", "apple subscriptions",
        "apple billing", "apple id", "itunes", "itunes store"
    ]
    private static let amazonBillerNames: Set<String> = ["amazon", "prime video", "amazon prime video", "amazon channels"]
    private static let amazonFirstPartyIDs: Set<String> = ["amazonprime", "amazonprimevideo", "amazonmusic", "aws"]
    private static let googlePlayBillerNames: Set<String> = ["google play", "googleplay", "google play store"]

    @MainActor
    static func find(for subscription: Subscription, region: String? = Locale.current.region?.identifier) -> CancelHelp {
        let guide = CancelGuideBook.shipped.guide(named: subscription.name)?.inCountry(region)
        // Store-billed subscriptions must be cancelled through the store that bills them (T11),
        // even when the app itself has its own cancellation page.
        if let billedBy = subscription.paymentMethod?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !billedBy.isEmpty {
            if appleBillerNames.contains(billedBy) {
                return CancelHelp(kind: .appleSubscription, link: applesSubscriptions)
            }
            if amazonBillerNames.contains(billedBy) {
                // Amazon's own first-party services (Prime, Prime Video, Amazon Music, Kindle, Audible, AWS)
                // have their own direct management pages and must not be hijacked to Prime Video Channels.
                let matchedID = service(named: subscription.name)?.id
                let lowerName = subscription.name.lowercased()
                let isFirstParty = (matchedID.map { amazonFirstPartyIDs.contains($0) } ?? false)
                    || lowerName.contains("amazon") || lowerName.contains("kindle") || lowerName.contains("audible")
                if !isFirstParty {
                    let video = billedBy != "amazon" || isVideo(subscription)
                    return CancelHelp(kind: video ? .amazonChannel : .amazon, link: amazonLink(video: video, region: region))
                }
                // "Amazon Kids+": Amazon's own, with no guide of its own.
                if guide == nil { return CancelHelp(kind: .amazon, link: amazonLink(video: false, region: region)) }
            }
            if googlePlayBillerNames.contains(billedBy) {
                return CancelHelp(kind: .googlePlay, link: googlePlaySubscriptions)
            }
            // A guide that doesn't list Roku is one Roku sends people back to: it can't cancel that one.
            if billedBy == "roku", guide == nil || guide?.billers.contains("Roku") == true {
                return CancelHelp(kind: .roku, link: rokuSubscriptions)
            }
        }
        if let guide {
            // Apple's own services, and apps sold nowhere but in the App Store.
            if guide.isSoldOnlyInStores { return CancelHelp(kind: .appleSubscription, link: applesSubscriptions) }
            // Google's own (Play Pass): cancelled among the Google Play subscriptions, by steps of its own.
            if guide.link == googlePlaySubscriptions { return CancelHelp(kind: .googlePlay, link: guide.link, guide: guide) }
            return CancelHelp(kind: .guide, link: guide.link, guide: guide)
        }
        return CancelHelp(kind: .search, link: searchURL(for: subscription.name))
    }

    /// Where to reopen/resubscribe to a paused service: Apple's Subscriptions screen for Apple-billed
    /// plans, the full store subscription screen for Google Play / Amazon Channels, or the service's
    /// clean origin homepage (`https://<host>`) for web services (never a `/cancel*` path or Google search).
    @MainActor
    static func resubscribeLink(for subscription: Subscription, region: String? = Locale.current.region?.identifier) -> (url: URL, openInSystem: Bool)? {
        let help = find(for: subscription, region: region)
        switch help.kind {
        case .appleSubscription:
            guard let url = help.link ?? applesSubscriptions else { return nil }
            return (url, true)
        case .googlePlay:
            guard let url = help.link ?? googlePlaySubscriptions else { return nil }
            return (url, false)
        case .amazonChannel, .amazon, .roku:
            return help.link.map { ($0, false) }
        case .guide:
            // The service's own site, from the catalog: a guide's link can be a help centre or a page about cancelling.
            if let own = help.guide.flatMap({ guide in guide.region.flatMap { guide.sites[$0] } }), let there = URL(string: "https://\(own)") { return (there, false) }
            guard let site = siteLink(named: subscription.name) ?? help.guide.flatMap({ siteLink(named: $0.name) }) ?? help.link,
                  var components = URLComponents(url: site, resolvingAgainstBaseURL: false),
                  let host = components.host, !host.isEmpty else { return nil }
            components.scheme = "https"
            components.path = ""
            components.query = nil
            components.fragment = nil
            guard let root = components.url else { return nil }
            return (root, false)
        case .search:
            return nil
        }
    }

    /// Whether Amazon would sell it inside Prime Video: a film, series or sports service.
    @MainActor
    private static func isVideo(_ subscription: Subscription) -> Bool {
        if let entry = SubscriptionCatalogService.shared.entry(named: subscription.name) { return [.entertainment, .sports].contains(entry.category) }
        return ["entertainment", "sports", "streaming"].contains((subscription.category ?? "").lowercased())
    }

    @MainActor
    static func isBilledOnlyByApple(_ name: String) -> Bool {
        service(named: name)?.isBilledByApple == true
            || isApples(SubscriptionCatalogService.shared.entry(named: name)?.cancellationURL ?? "")
    }

    @MainActor
    private static func siteLink(named name: String) -> URL? {
        (SubscriptionCatalogService.shared.entry(named: name)?.cancellationURL ?? service(named: name)?.cancelURL).flatMap(URL.init(string:))
    }

    /// Apple's own page for a person's subscriptions. iOS opens it in Settings.
    static let applesSubscriptions = URL(string: "https://apps.apple.com/account/subscriptions")

    static func isApples(_ address: String) -> Bool {
        URL(string: address)?.host == "apps.apple.com"
    }

    static func searchURL(for name: String) -> URL? {
        var search = URLComponents(string: "https://www.google.com/search")
        search?.queryItems = [URLQueryItem(name: "q", value: "cancel \(name) subscription")]
        return search?.url
    }
}
