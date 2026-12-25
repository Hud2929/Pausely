//
//  SubscriptionCatalogService.swift
//  Pausely
//
//  Lookups into the built-in catalog of services people subscribe to (`CatalogData`).
//

import Foundation

@MainActor
final class SubscriptionCatalogService: ObservableObject {
    static let shared = SubscriptionCatalogService()

    /// Every service in the catalog, one row per name. Built in: there from the first moment,
    /// without a network.
    /// Sorted when a screen first lists it, not at launch: the lookups below don't need the order.
    private(set) lazy var catalog: [CatalogEntry] = {
        let locale = L10n.locale
        return CatalogData.entries.sorted {
            SubscriptionGroups.areInAlphabeticalOrder($0.name, $1.name, tieBreaker: $0.id, $1.id, locale: locale)
        }
    }()
    private let entryByName: [String: CatalogEntry]
    /// Another service's second name that differs from a row's own name only in its capitals: "Flo" is
    /// Flo Premium, "FLO" the music service.
    private let entryByCapitals: [String: CatalogEntry]

    private init() {
        let byName = Dictionary(CatalogData.entries.map { (Self.key($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        entryByName = byName
        entryByCapitals = Dictionary(CatalogData.otherNames.flatMap { owner, names in
            names.compactMap { name in
                guard let row = byName[Self.key(name)], row.name != name, row.name != owner, let entry = byName[Self.key(owner)] else { return nil }
                return (name, entry)
            }
        }, uniquingKeysWith: { first, _ in first })
    }

    private static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// The catalog entry with this name, in any case unless the capitals tell two services apart.
    func entry(named name: String) -> CatalogEntry? {
        entryByCapitals[name.trimmingCharacters(in: .whitespaces)] ?? entryByName[Self.key(name)]
    }
}
