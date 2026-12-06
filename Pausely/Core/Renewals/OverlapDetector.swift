import Foundation

/// Pure factual detector for overlapping active subscriptions that do the same everyday job
/// (consumer: video, music, AI, cloud storage, VPN, password managers, antivirus, home security,
/// gyms, meditation, news; business: CRM, accounting/payroll, email marketing, project management,
/// team chat/meetings, websites/e-commerce, design tools, cloud/hosting). Never lumps unrelated tools
/// in the same broad category, and respects per-item user dismissals.
enum OverlapDetector {

    enum Cluster: String, CaseIterable, Identifiable, Equatable {
        case videoStreaming
        case musicStreaming
        case aiAssistants
        case cloudStorage
        case fitness
        case meditation
        case newsReading
        case vpn
        case passwordManager
        case antivirus
        case homeSecurity
        case crm
        case accounting
        case emailMarketing
        case projectManagement
        case teamChat
        case websiteBuilder
        case designTools
        case cloudHosting

        var id: String { rawValue }

        var title: String {
            switch self {
            case .videoStreaming: return L10n.string("Video streaming")
            case .musicStreaming: return L10n.string("Music streaming")
            case .aiAssistants: return L10n.string("AI tools")
            case .cloudStorage: return L10n.string("Cloud storage")
            case .fitness: return L10n.string("Fitness & gyms")
            case .meditation: return L10n.string("Meditation & sleep")
            case .newsReading: return L10n.string("News & reading")
            case .vpn: return L10n.string("VPN")
            case .passwordManager: return L10n.string("Password managers")
            case .antivirus: return L10n.string("Antivirus")
            case .homeSecurity: return L10n.string("Home security")
            case .crm: return L10n.string("CRM & sales")
            case .accounting: return L10n.string("Accounting & payroll")
            case .emailMarketing: return L10n.string("Email marketing")
            case .projectManagement: return L10n.string("Project management")
            case .teamChat: return L10n.string("Team chat & meetings")
            case .websiteBuilder: return L10n.string("Websites & e-commerce")
            case .designTools: return L10n.string("Design tools")
            case .cloudHosting: return L10n.string("Cloud & hosting")
            }
        }
    }

    struct Group: Identifiable, Equatable {
        let cluster: Cluster
        let subscriptions: [Subscription]
        let monthlyTotal: Decimal
        let annualTotal: Decimal
        let isConverted: Bool
        var unconvertibleCount: Int = 0

        var id: String { cluster.id }
    }

    private static let videoNames: [String] = [
        "netflix", "hbo max", "hbomax", "disney", "hulu", "prime video", "apple tv", "paramount", "peacock",
        "crunchyroll", "espn", "discovery+", "discovery plus", "starz", "showtime", "mubi", "fubo",
        "sling", "youtube tv", "youtube premium", "britbox", "acorn tv", "shudder", "crave", "dazn", "amc+",
        "criterion", "philo", "hidive", "viki", "curiositystream"
    ]
    private static let exactVideoNames: Set<String> = ["max", "hbo"]

    private static let musicNames: [String] = [
        "spotify", "apple music", "youtube music", "tidal", "deezer", "amazon music",
        "soundcloud", "qobuz", "pandora", "napster"
    ]

    private static let aiNames: [String] = [
        "chatgpt", "openai", "claude", "perplexity", "gemini", "poe", "midjourney",
        "copilot", "cursor", "grok", "supergrok", "notion ai", "runwayml", "runway ml", "runway gen"
    ]
    private static let exactAINames: Set<String> = ["runway"]

    private static let cloudNames: [String] = [
        "icloud", "google one", "dropbox", "onedrive", "proton drive", "box.com", "box cloud", "box storage",
        "backblaze", "pcloud", "sync.com", "mega"
    ]
    private static let exactCloudNames: Set<String> = ["box"]

    private static let fitnessNames: [String] = [
        "peloton", "apple fitness", "strava", "fitbod", "centr", "freeletics",
        "whoop", "oura", "planet fitness", "equinox", "classpass", "anytime fitness",
        "la fitness", "24 hour fitness", "goodlife", "orangetheory", "crunch fitness", "gold's gym"
    ]

    private static let meditationNames: [String] = [
        "calm", "headspace", "waking up", "ten percent happier", "insight timer", "better sleep", "bettersleep"
    ]

    private static let newsNames: [String] = [
        "new york times", "nytimes", "washington post", "wall street journal", "wsj", "the economist",
        "the atlantic", "new yorker", "the guardian", "bloomberg", "substack", "apple news", "wired"
    ]
    private static let exactNewsNames: Set<String> = ["medium", "medium membership"]

    private static let vpnNames: [String] = [
        "nordvpn", "expressvpn", "surfshark", "proton vpn", "protonvpn", "mullvad",
        "cyberghost", "private internet access", "pia vpn", "windscribe", "tunnelbear",
        "mozilla vpn", "ipvanish", "astrill", "vpn"
    ]

    private static let passwordManagerNames: [String] = [
        "1password", "bitwarden", "dashlane", "lastpass", "keeper", "nordpass",
        "proton pass", "roboform", "enpass", "password manager"
    ]

    private static let antivirusNames: [String] = [
        "norton", "malwarebytes", "mcafee", "bitdefender", "avast", "kaspersky", "eset", "antivirus"
    ]

    private static let homeSecurityNames: [String] = [
        "ring protect", "ring alarm", "simplisafe", "alarm.com", "vivint", "abode",
        "arlo secure", "nest aware", "brinks home", "cove security", "telus smarthome",
        "home security", "alarm monitoring", "alarm", "adt"
    ]
    private static let exactHomeSecurityNames: Set<String> = ["ring", "arlo"]

    private static let crmNames: [String] = [
        "salesforce", "hubspot", "pipedrive", "zoho crm", "freshsales", "highlevel",
        "copper crm", "attio", "close crm", "keap"
    ]

    private static let accountingNames: [String] = [
        "quickbooks", "freshbooks", "zoho books", "sage business", "gusto", "rippling",
        "paychex", "justworks", "xero", "deel", "adp"
    ]

    private static let emailMarketingNames: [String] = [
        "mailchimp", "klaviyo", "convertkit", "activecampaign", "beehiiv", "constant contact",
        "campaign monitor", "flodesk", "mailerlite", "omnisend", "brevo"
    ]

    private static let projectManagementNames: [String] = [
        "asana", "monday.com", "clickup", "trello", "basecamp", "smartsheet", "wrike", "jira", "linear"
    ]

    private static let teamChatNames: [String] = [
        "slack", "microsoft teams", "zoom", "webex", "ringcentral", "dialpad", "openphone"
    ]

    private static let websiteBuilderNames: [String] = [
        "shopify", "squarespace", "webflow", "bigcommerce", "wordpress.com", "kajabi", "wix", "framer"
    ]

    private static let designToolNames: [String] = [
        "figma", "adobe creative cloud", "canva", "sketch", "miro", "lucidchart"
    ]

    private static let cloudHostingNames: [String] = [
        "amazon web services", "google cloud", "microsoft azure", "digitalocean", "vercel",
        "netlify", "heroku", "render", "railway", "fly.io", "supabase", "hetzner", "vultr", "aws"
    ]

    /// Stable per-item exclusion key persisted by `OverlapDismissalStore`.
    static func exclusionKey(subscriptionId: UUID, cluster: Cluster) -> String {
        "\(cluster.rawValue)|\(subscriptionId.uuidString)"
    }

    /// Classifies an active subscription into a functional overlap cluster, or nil if it doesn't belong to one.
    static func cluster(for subscription: Subscription) -> Cluster? {
        guard !subscription.isPausely else { return nil }
        let lower = subscription.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let words = lower.split { !$0.isLetter && !$0.isNumber && $0 != "+" }.map(String.init)

        func matches(_ list: [String], exact: Set<String> = []) -> Bool {
            if exact.contains(lower) { return true }
            return list.contains { known in
                if known.contains(" ") || known.count >= 6 { return lower.contains(known) }
                return words.contains { $0 == known || $0 == known + "+" }
            }
        }

        if matches(musicNames) { return .musicStreaming }
        if matches(aiNames, exact: exactAINames) { return .aiAssistants }
        if matches(cloudNames, exact: exactCloudNames) { return .cloudStorage }
        if matches(videoNames, exact: exactVideoNames) || PausePlanSchedule.isStreamingService(named: subscription.name) { return .videoStreaming }
        if matches(homeSecurityNames, exact: exactHomeSecurityNames) { return .homeSecurity }
        if matches(vpnNames) { return .vpn }
        if matches(passwordManagerNames) { return .passwordManager }
        if matches(antivirusNames) { return .antivirus }
        if matches(newsNames, exact: exactNewsNames) { return .newsReading }
        if matches(meditationNames) { return .meditation }
        if matches(fitnessNames) { return .fitness }
        if matches(crmNames) { return .crm }
        if matches(accountingNames) { return .accounting }
        if matches(emailMarketingNames) { return .emailMarketing }
        if matches(projectManagementNames) { return .projectManagement }
        if matches(teamChatNames) { return .teamChat }
        if matches(websiteBuilderNames) { return .websiteBuilder }
        if matches(designToolNames) { return .designTools }
        if matches(cloudHostingNames) { return .cloudHosting }

        // Only fall back on narrow categories whose services genuinely do the same job.
        // Broad categories like Business, Security, or Health & Fitness are never lumped blindly.
        switch SubscriptionCategory.matching(subscription.category) {
        case .music: return .musicStreaming
        case .aiTools: return .aiAssistants
        case .cloudStorage: return .cloudStorage
        case .gym: return .fitness
        case .news: return .newsReading
        default: return nil
        }
    }

    /// Returns every cluster where 2 or more non-excluded active subscriptions are currently charging,
    /// sorted by highest combined monthly cost first (deterministic tie-break by cluster identifier).
    static func groups(in subscriptions: [Subscription],
                       currency: String,
                       rates: CurrencyRates,
                       excluded: Set<String> = []) -> [Group] {
        var buckets: [Cluster: [Subscription]] = [:]
        for sub in subscriptions.charging {
            guard let kind = cluster(for: sub) else { continue }
            guard !excluded.contains(exclusionKey(subscriptionId: sub.id, cluster: kind)) else { continue }
            buckets[kind, default: []].append(sub)
        }

        let display = MoneyFormat.normalizedCode(currency)
        return buckets.compactMap { cluster, members -> Group? in
            guard members.count >= 2 else { return nil }
            let ordered = members.sorted { lhs, rhs in
                let l = rates.convert(lhs.monthlyCost, from: lhs.currency, to: currency) ?? 0
                let r = rates.convert(rhs.monthlyCost, from: rhs.currency, to: currency) ?? 0
                if l != r { return l > r }
                return SubscriptionGroups.areInAlphabeticalOrder(lhs.name, rhs.name,
                                                                 tieBreaker: lhs.id.uuidString, rhs.id.uuidString)
            }
            let monthly = ordered.monthlyTotal(in: currency, rates: rates)
            let yearly = ordered.annualTotal(in: currency, rates: rates)
            let isConverted = ordered.contains {
                MoneyFormat.normalizedCode($0.currency) != display
                    && rates.convert($0.monthlyCost, from: $0.currency, to: currency) != nil
            }
            let unconvertible = ordered.filter { rates.convert($0.monthlyCost, from: $0.currency, to: currency) == nil }.count
            return Group(
                cluster: cluster,
                subscriptions: ordered,
                monthlyTotal: monthly,
                annualTotal: yearly,
                isConverted: isConverted,
                unconvertibleCount: unconvertible
            )
        }
        .sorted {
            if $0.monthlyTotal != $1.monthlyTotal { return $0.monthlyTotal > $1.monthlyTotal }
            return $0.cluster.rawValue < $1.cluster.rawValue
        }
    }
}
