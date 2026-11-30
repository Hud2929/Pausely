//
//  DeepLinkManager.swift
//  Pausely
//
//  Where a link into the app goes: account links from email, and a subscription's own screen.
//

import Foundation
import os.log

enum DeepLinkRoute {
    case authConfirm
    case authResetPassword
    case subscriptionManage(id: UUID)
    case subscriptionVerdict(id: UUID)
    case savingsReceipt
    case pausePlan
    case checkIn
    case unknown
}

@MainActor
final class DeepLinkManager {
    static let shared = DeepLinkManager()

    private var authDeepLinkTask: Task<Void, Never>?
    private var lastAuthURL: (url: URL, at: Date)?

    private init() {}

    /// Where a link goes. Only `pausely://` links are the app's: account links from its emails and
    /// links to a subscription from its own widgets. In `pausely://auth/confirm` the first part ("auth")
    /// is the URL's host, not its path, so routing uses `routeSegments`.
    func handle(_ url: URL) -> DeepLinkRoute {
        guard url.scheme?.lowercased() == "pausely" else { return .unknown }

        // The link itself is never logged: account links carry sign-in tokens and an email address.
        let parts = url.routeSegments

        switch parts.first?.lowercased() {
        case "auth":
            // pausely://auth/reset-password; confirm and callback links go to the same handler
            return parts.dropFirst().first?.lowercased() == "reset-password" ? .authResetPassword : .authConfirm
        case "subscription" where parts.dropFirst().first?.lowercased() == "manage":
            // pausely://subscription/manage?id=UUID
            if let idString = url.queryParameters?["id"], let id = UUID(uuidString: idString) {
                return .subscriptionManage(id: id)
            }
            return .unknown
        case "verdict":
            // pausely://verdict?id=UUID — opens Keep/Cancel decision directly from imminent widget charges.
            if let idString = url.queryParameters?["id"], let id = UUID(uuidString: idString) {
                return .subscriptionVerdict(id: id)
            }
            return .unknown
        case "receipt":
            return .savingsReceipt
        case "pause-plan":
            return .pausePlan
        case "checkin":
            return .checkIn
        default:
            return .unknown
        }
    }

    func process(_ url: URL) {
        let route = handle(url)

        switch route {
        case .authConfirm, .authResetPassword:
            let now = Date()
            if let last = lastAuthURL, last.url == url, now.timeIntervalSince(last.at) < 2 {
                return
            }
            lastAuthURL = (url, now)
            authDeepLinkTask?.cancel()
            authDeepLinkTask = Task {
                _ = await AuthManager.shared.handleDeepLink(url)
            }

        case .subscriptionManage(let id):
            VerdictCenter.shared.showSubscription(id)

        case .subscriptionVerdict(let id):
            VerdictCenter.shared.open(subscriptionId: id)

        case .savingsReceipt:
            VerdictCenter.shared.openSavingsReceipt()

        case .pausePlan:
            VerdictCenter.shared.openPausePlan()

        case .checkIn:
            VerdictCenter.shared.openCheckIn()

        case .unknown:
            os_log("A link the app has no screen for was opened (scheme %{public}@)", log: .default, type: .info, url.scheme ?? "none")
        }
    }
}

// MARK: - URL Query Parameters Helper

extension URL {
    /// The meaningful parts of one of the app's links: ["auth", "confirm"] for `pausely://auth/confirm`,
    /// where "auth" is the URL's host and "confirm" its path.
    var routeSegments: [String] {
        let path = pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let host, !host.isEmpty else { return path }
        return [host] + path
    }

    var queryParameters: [String: String]? {
        guard let components = URLComponents(url: self, resolvingAgainstBaseURL: true),
              let queryItems = components.queryItems else {
            return nil
        }
        return queryItems.reduce(into: [:]) { result, item in
            result[item.name] = item.value
        }
    }
}
