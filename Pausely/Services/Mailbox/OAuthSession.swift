import Foundation
import AuthenticationServices
import CryptoKit
import os
import UIKit

/// Sign-in with an OAuth provider (Google, Microsoft) as a public client: authorization code with PKCE
/// (S256) and a random `state` checked on return. Tokens are kept only in the Keychain.
enum OAuthSession {
    struct Provider {
        var authorizeURL: URL
        var tokenURL: URL
        var clientID: String
        var redirectURI: String
        var callbackScheme: String
        var scopes: [String]
        var extraAuthorizeParameters: [String: String] = [:]
        /// Microsoft wants the scope repeated on token requests; Google doesn't.
        var sendsScopeOnTokenRequest = false
        /// Microsoft's page can end without access for a reason that isn't the person's "no": a work or
        /// school account whose organization hasn't approved the app. Said as that, never as a silent stop.
        var refusalsCanBeAnOrganizations = false
    }

    struct Tokens: Codable, Equatable {
        var accessToken: String
        var refreshToken: String?
        var expiresAt: Date

        var isFresh: Bool { expiresAt.timeIntervalSinceNow > 90 }
    }

    // MARK: - Sign-in

    @MainActor
    static func signIn(_ provider: Provider) async throws -> Tokens {
        let verifier = randomURLSafe(bytes: 32)
        let state = randomURLSafe(bytes: 16)
        var components = URLComponents(url: provider.authorizeURL, resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "client_id", value: provider.clientID),
            URLQueryItem(name: "redirect_uri", value: provider.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: provider.scopes.joined(separator: " ")),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "code_challenge", value: challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256")
        ]
        items += provider.extraAuthorizeParameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        components?.queryItems = items
        guard let url = components?.url else { throw MailboxError.notConfigured(L10n.string("Couldn't open the sign-in page.")) }

        let callback = try await present(url: url, callbackScheme: provider.callbackScheme)
        let code = try Self.code(from: callback, state: state, provider: provider)

        var form = [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": provider.redirectURI,
            "client_id": provider.clientID,
            "code_verifier": verifier
        ]
        if provider.sendsScopeOnTokenRequest { form["scope"] = provider.scopes.joined(separator: " ") }
        return try await tokenRequest(provider.tokenURL, form: form, previousRefresh: nil)
    }

    /// The sign-in code the page sent back, or what its refusal means. Nothing is stored before this passes,
    /// so a cancelled or refused sign-in leaves nothing connected.
    static func code(from callback: URL, state: String, provider: Provider) throws -> String {
        let query = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first(where: { $0.name == name })?.value }
        if let error = value("error") {
            throw refusal(error, description: value("error_description"), subcode: value("error_subcode"),
                          fromOrganizations: provider.refusalsCanBeAnOrganizations)
        }
        guard value("state") == state else {
            throw MailboxError.insecure(L10n.string("The sign-in response didn't match this request, so Pausely ignored it."))
        }
        guard let code = value("code") else { throw MailboxError.authFailed(L10n.string("No sign-in code came back.")) }
        return code
    }

    /// Microsoft's codes for an organization that hasn't let the app in: consent not given (65001), an
    /// administrator's approval needed (90094, and 90095 where it can be asked for), the person not
    /// assigned to the app (50105), and a conditional-access rule (53003).
    static let organizationRefusals = ["AADSTS65001", "AADSTS90094", "AADSTS90095", "AADSTS50105", "AADSTS53003"]

    /// "access_denied" is Google's cancel button, and Microsoft's way back without access (declined, or a
    /// work account's "Need admin approval" page left): the second is said, with the other ways in. Microsoft's own
    /// Cancel button comes back as "access_denied" with `error_subcode=cancel`: a stop, like closing the sheet, and
    /// never told as an organization's refusal.
    static func refusal(_ error: String, description: String?, subcode: String? = nil, fromOrganizations: Bool) -> MailboxError {
        let detail = (description ?? "").uppercased()
        if error == "consent_required" || organizationRefusals.contains(where: detail.contains) { return .notApproved }
        if error == "access_denied" { return fromOrganizations && subcode != "cancel" ? .notApproved : .cancelled }
        return .authFailed(L10n.string("Sign-in didn't finish (\(error))."))
    }

    static func refresh(_ provider: Provider, refreshToken: String) async throws -> Tokens {
        var form = ["grant_type": "refresh_token", "refresh_token": refreshToken, "client_id": provider.clientID]
        if provider.sendsScopeOnTokenRequest { form["scope"] = provider.scopes.joined(separator: " ") }
        return try await tokenRequest(provider.tokenURL, form: form, previousRefresh: refreshToken)
    }

    private static func tokenRequest(_ url: URL, form: [String: String], previousRefresh: String?) async throws -> Tokens {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(formEncode(form).utf8)
        let (data, response) = try await MailboxHTTP.session.safeData(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        struct Payload: Decodable {
            let access_token: String?
            let refresh_token: String?
            let expires_in: Double?
            let error: String?
            let error_description: String?
        }
        let payload = try? JSONDecoder().decode(Payload.self, from: data)
        guard status == 200, let access = payload?.access_token else {
            let detail = (payload?.error_description ?? "").uppercased()
            if organizationRefusals.contains(where: detail.contains) { throw MailboxError.notApproved }
            if payload?.error == "invalid_grant" { throw MailboxError.authExpired }
            throw MailboxError.authFailed(L10n.string("Sign-in couldn't be completed (\(payload?.error ?? "HTTP \(status)"))."))
        }
        return Tokens(accessToken: access,
                      refreshToken: payload?.refresh_token ?? previousRefresh,
                      expiresAt: Date().addingTimeInterval(payload?.expires_in ?? 3_000))
    }

    // MARK: - Token storage

    @discardableResult
    static func store(_ tokens: Tokens, for accountID: String) -> Bool {
        var saved = false
        if let data = try? JSONEncoder().encode(tokens), let text = String(data: data, encoding: .utf8) {
            saved = MailboxAccountStore.setSecret(text, .accessToken, for: accountID)
        }
        if let refresh = tokens.refreshToken {
            saved = MailboxAccountStore.setSecret(refresh, .refreshToken, for: accountID) && saved
        }
        return saved
    }

    static func load(for accountID: String) -> Tokens? {
        guard let text = MailboxAccountStore.secret(.accessToken, for: accountID),
              var tokens = try? JSONDecoder().decode(Tokens.self, from: Data(text.utf8)) else { return nil }
        if tokens.refreshToken == nil { tokens.refreshToken = MailboxAccountStore.secret(.refreshToken, for: accountID) }
        return tokens
    }

    /// A usable access token, refreshed when it's about to expire.
    static func validAccessToken(_ provider: Provider, accountID: String) async throws -> String {
        guard let tokens = load(for: accountID) else { throw MailboxError.authExpired }
        if tokens.isFresh { return tokens.accessToken }
        guard let refresh = tokens.refreshToken else { throw MailboxError.authExpired }
        let renewed = try await self.refresh(provider, refreshToken: refresh)
        store(renewed, for: accountID)
        return renewed.accessToken
    }

    static func forceRefresh(_ provider: Provider, accountID: String) async throws -> String {
        guard let refresh = load(for: accountID)?.refreshToken else { throw MailboxError.authExpired }
        let renewed = try await self.refresh(provider, refreshToken: refresh)
        store(renewed, for: accountID)
        return renewed.accessToken
    }

    // MARK: - Helpers

    static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.sorted { $0.key < $1.key }.map { key, value in
            "\(key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)"
        }.joined(separator: "&")
    }

    static func randomURLSafe(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) != errSecSuccess {
            var rng = SystemRandomNumberGenerator()
            for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255, using: &rng) }
        }
        return base64URL(Data(bytes))
    }

    static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decodeBase64URL(_ text: String) -> Data? {
        var base64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        return Data(base64Encoded: base64)
    }

    @MainActor
    private static func present(url: URL, callbackScheme: String) async throws -> URL {
        #if DEBUG
        // `--demo-signin=cancel|refused`: the two ways a sign-in page comes back without access (closed, or
        // left without consent), for UI tests and captures. No test opens a real sign-in page.
        if let demo = LaunchFlag.value(of: "--demo-signin") {
            if demo == "refused" { return URL(string: "\(callbackScheme)://auth?error=access_denied")! }
            throw MailboxError.cancelled
        }
        #endif
        let holder = SessionHolder()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let once = ResumeOnce()
                let anchor = PresentationAnchor()
                let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                    holder.clear()
                    _ = anchor
                    guard once.claim() else { return }
                    if let error {
                        let cancelled = (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue
                        continuation.resume(throwing: cancelled ? MailboxError.cancelled : MailboxError.authFailed(error.localizedDescription))
                    } else if let callback {
                        continuation.resume(returning: callback)
                    } else {
                        continuation.resume(throwing: MailboxError.authFailed(L10n.string("No response from the sign-in page.")))
                    }
                }
                holder.session = session
                session.presentationContextProvider = anchor
                session.prefersEphemeralWebBrowserSession = false
                if !session.start() {
                    holder.clear()
                    if once.claim() {
                        continuation.resume(throwing: MailboxError.authFailed(L10n.string("Couldn't open the sign-in page.")))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in holder.cancel() }
        }
    }

    @MainActor
    private final class SessionHolder {
        var session: ASWebAuthenticationSession?
        func cancel() { session?.cancel(); session = nil }
        func clear() { session = nil }
    }

    private final class PresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let active = scenes.first { $0.activationState == .foregroundActive }
                ?? scenes.first { $0.activationState == .foregroundInactive }
                ?? scenes.first
            return active?.windows.first { $0.isKeyWindow }
                ?? active?.windows.first
                ?? ASPresentationAnchor()
        }
    }
}

// MARK: - HTTP with retries

enum MailboxHTTP {
    /// The one session every request to a mail service goes through: sign-in tokens, the mail that is read (subjects,
    /// senders, whole messages) and revoking. Ephemeral, with no URL cache and every answer loaded afresh, so none of it
    /// is written to disk: Pausely keeps a few facts from each receipt, "never the email itself" (`InboxPrivacyNote`).
    /// `URLSession.shared` keeps answers in a cache on disk. Tests set one with stand-ins for the mail services in its
    /// place (`MailboxHTTP.useStandIns`, in PauselyTests).
    static var session: URLSession {
        get { current.withLock { $0 } }
        set { current.withLock { $0 = newValue } }
    }

    static func configuration(standIns: [AnyClass] = []) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.protocolClasses = standIns + (configuration.protocolClasses ?? [])
        return configuration
    }

    private static let current = OSAllocatedUnfairLock(initialState: URLSession(configuration: configuration()))

    #if DEBUG
    /// DEBUG: what the servers answered during a scan, for the real-inbox test reports: how many
    /// requests, how many were refused for going too fast, and the seconds spent waiting them out.
    struct Diagnostics {
        var requests = 0, rateLimited = 0, throttled = 0, waited: TimeInterval = 0
        /// Requests given up on as throttled (the scan then stops with "asked Pausely to slow down").
        var gaveUp = 0
        /// What the refusals said (Google names the limit it applies), and how many each.
        var refusals: [String: Int] = [:]
        /// Requests sent and refused in each half minute from the first, to see where a scan's time goes.
        var started: Date?
        var sentPerHalfMinute: [Int: Int] = [:]
        var refusedPerHalfMinute: [Int: Int] = [:]

        mutating func noteSent() {
            requests += 1
            let first = started ?? Date()
            started = first
            sentPerHalfMinute[Int(Date().timeIntervalSince(first) / 30), default: 0] += 1
        }

        mutating func noteRefused(_ body: Data, status: Int = 0, retryAfter: String? = nil) {
            if let first = started { refusedPerHalfMinute[Int(Date().timeIntervalSince(first) / 30), default: 0] += 1 }
            struct Envelope: Decodable {
                struct Failure: Decodable {
                    struct Detail: Decodable { let reason: String? }
                    let message: String?
                    let errors: [Detail]?
                }
                let error: Failure?
            }
            let failure = (try? JSONDecoder().decode(Envelope.self, from: body))?.error
            let message = failure?.message ?? "no message"
            let reason = failure?.errors?.compactMap(\.reason).first ?? "no reason"
            refusals["HTTP \(status) \(reason): \(message.prefix(200))", default: 0] += 1
            retryAfterHeaders[retryAfter ?? "none", default: 0] += 1
        }

        /// The Retry-After each refusal carried ("none" when it had none), and how many each.
        var retryAfterHeaders: [String: Int] = [:]

        /// A provider that paces itself (Gmail): the holds every request waited out, and its slowest pace.
        var holds = 0, heldSeconds: TimeInterval = 0
        var slowestPerMinute: Double?

        mutating func notePace(holds: Int, heldSeconds: TimeInterval, perMinute: Double) {
            self.holds = holds
            self.heldSeconds = heldSeconds
            slowestPerMinute = min(slowestPerMinute ?? perMinute, perMinute)
        }

        /// The lines a scan's end logs: totals, what Google said (it names the limit), and the half minutes.
        /// Counts and the servers' own wording only: never an address, a sender or a subject.
        func report() -> [String] {
            var lines = ["requests \(requests), refused for speed \(rateLimited), throttled \(throttled), given up \(gaveUp), waited \(Int(waited)) s"]
            for (message, count) in refusals.sorted(by: { $0.value > $1.value }) { lines.append("refused \(count)x: \(message)") }
            if let slowestPerMinute {
                lines.append("holds \(holds) (\(Int(heldSeconds)) s in all), slowest pace \(Int(slowestPerMinute)) a minute")
            }
            if !retryAfterHeaders.isEmpty {
                lines.append("Retry-After: " + retryAfterHeaders.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))
            }
            let halves = (sentPerHalfMinute.keys.max() ?? -1)
            // Ten half minutes a line: a long line is cut short in the system log.
            for first in stride(from: 0, through: max(halves, -1), by: 10) {
                lines.append("per half minute, answered/refused: " + (first...min(halves, first + 9)).map {
                    "\($0 * 30)s \(sentPerHalfMinute[$0] ?? 0)/\(refusedPerHalfMinute[$0] ?? 0)"
                }.joined(separator: " · "))
            }
            return lines
        }
    }
    @MainActor static var diagnostics = Diagnostics()
    #endif

    /// A server's Retry-After in seconds, kept between 0 and 30; nil when there is none or it is not a
    /// number (a date is not seconds). A negative or non-numeric header must never reach a sleep, where it
    /// would crash.
    static func retryAfterSeconds(_ header: String?) -> TimeInterval? {
        guard let header, let asked = TimeInterval(header.trimmingCharacters(in: .whitespaces)), asked.isFinite else {
            return nil
        }
        return min(30, max(0, asked))
    }

    /// How long to wait before retrying a throttled request: what the server asked for, kept between
    /// zero and 30 seconds. With no usable `Retry-After`, 4 then 8 then 16 seconds.
    static func retryDelay(retryAfter header: String?, attempt: Int) -> TimeInterval {
        retryAfterSeconds(header) ?? min(30, TimeInterval(2 << max(0, min(attempt, 4))))
    }

    /// Whether an error body is a rate limit rather than a refusal: Google's `usageLimits` reasons
    /// (`userRateLimitExceeded`, `rateLimitExceeded`, "too many concurrent requests") or `RESOURCE_EXHAUSTED`.
    /// A 403 that is anything else (access removed, scope missing) still means signing in again.
    static func isRateLimit(_ body: Data) -> Bool {
        struct Envelope: Decodable {
            struct Failure: Decodable {
                struct Detail: Decodable { let reason: String?; let domain: String? }
                let status: String?
                let message: String?
                let errors: [Detail]?
            }
            let error: Failure?
        }
        guard let failure = (try? JSONDecoder().decode(Envelope.self, from: body))?.error else { return false }
        if failure.status == "RESOURCE_EXHAUSTED" { return true }
        if let details = failure.errors, details.contains(where: {
            $0.domain == "usageLimits" || ($0.reason ?? "").localizedCaseInsensitiveContains("ratelimit")
        }) { return true }
        return (failure.message ?? "").localizedCaseInsensitiveContains("too many concurrent requests")
    }

    /// Backing off a rate limit: what the server asked for, else 1, 2, then 4 seconds. Shorter than
    /// `retryDelay`, because a busy inbox answers many requests this way and the scan waits for each.
    static func rateLimitDelay(retryAfter header: String?, attempt: Int) -> TimeInterval {
        retryAfterSeconds(header) ?? TimeInterval(1 << max(0, min(attempt - 1, 3)))
    }

    /// Sends a request with a bearer token. Retries once after refreshing on 401, and waits out 429/503
    /// and rate-limit 403s (Retry-After, at most 30 seconds, up to three times).
    ///
    /// A caller that paces itself passes `rateLimited` instead: each refusal for going too fast goes to it
    /// with the server's Retry-After (nil when there is none) and the request is sent again once it returns.
    /// It has no count of its own there: one request refused three times while the others got through
    /// ended a whole real Gmail search as "slow down" (2026-12-05). The caller knows whether the search is
    /// still moving and throws `.throttled` when it isn't. A 503 is a server's trouble rather than a pace, so
    /// it is still given up after five, as a server error that skips that one message.
    /// Called by the providers, on the main actor like them; the waiting is on the network.
    @MainActor
    static func data(_ request: URLRequest, token: () async throws -> String, refresh: () async throws -> String,
                     rateLimited: ((_ retryAfter: TimeInterval?) async throws -> Void)? = nil) async throws -> Data {
        var current = try await token()
        var refreshed = false
        var throttles = 0
        var unavailable = 0
        while true {
            try Task.checkCancellation()
            var authorized = request
            authorized.setValue("Bearer \(current)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.safeData(for: authorized)
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            let retryAfter = http?.value(forHTTPHeaderField: "Retry-After")
            #if DEBUG
            diagnostics.noteSent()
            #endif
            // Gmail says "too many requests" with a 403 (rateLimitExceeded). Read as "sign in again", it
            // cost a real inbox two thirds of its emails: 966 of 1,500 dropped on 2026-11-18.
            let tooFast = status == 429 || status == 503 || (status == 403 && isRateLimit(data))
            if tooFast, let rateLimited {
                if status == 503 {
                    guard unavailable < 5 else { throw MailboxError.server("HTTP 503") }
                    unavailable += 1
                }
                #if DEBUG
                if status == 403 { diagnostics.rateLimited += 1 } else { diagnostics.throttled += 1 }
                diagnostics.noteRefused(data, status: status, retryAfter: retryAfter)
                #endif
                try await rateLimited(retryAfterSeconds(retryAfter))
                continue
            }
            switch status {
            case 200...299:
                return data
            case 401 where !refreshed:
                refreshed = true
                current = try await refresh()
            case 403 where tooFast && throttles < 3:
                throttles += 1
                let wait = rateLimitDelay(retryAfter: retryAfter, attempt: throttles)
                #if DEBUG
                diagnostics.rateLimited += 1; diagnostics.waited += wait
                diagnostics.noteRefused(data, status: status, retryAfter: retryAfter)
                #endif
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            case 403 where tooFast:
                #if DEBUG
                diagnostics.gaveUp += 1
                diagnostics.noteRefused(data, status: status, retryAfter: retryAfter)
                #endif
                throw MailboxError.throttled(retryAfter: 60)
            case 401, 403:
                throw MailboxError.authExpired
            case 404, 410:
                throw MailboxError.notFound
            case 429 where throttles < 3, 503 where throttles < 3:  // `where` binds per pattern in Swift
                throttles += 1
                let wait = retryDelay(retryAfter: retryAfter, attempt: throttles)
                #if DEBUG
                diagnostics.throttled += 1; diagnostics.waited += wait
                diagnostics.noteRefused(data, status: status, retryAfter: retryAfter)
                #endif
                try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            case 429, 503:
                #if DEBUG
                diagnostics.gaveUp += 1
                diagnostics.noteRefused(data, status: status, retryAfter: retryAfter)
                #endif
                throw MailboxError.throttled(retryAfter: 60)
            default:
                throw MailboxError.server("HTTP \(status)")
            }
        }
    }
}
