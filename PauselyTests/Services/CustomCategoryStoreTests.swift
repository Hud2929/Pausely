import XCTest
@testable import Pausely

@MainActor
final class CustomCategoryStoreTests: XCTestCase {
    private let suiteName = "CustomCategoryStoreTests"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSavingCustomCategoriesRemembersDeduplicatesAndSortsAlphabetically() {
        let store = CustomCategoryStore(defaults: defaults)
        XCTAssertEqual(store.save("  Beauty & Care "), "Beauty & Care")
        XCTAssertEqual(store.save("Auto Club"), "Auto Club")
        XCTAssertEqual(store.save("auto club"), "auto club")
        XCTAssertNil(store.save("   "))

        XCTAssertEqual(store.categories, ["auto club", "Beauty & Care"])

        // Built-in match returns built-in display name without duplicating into custom list.
        XCTAssertEqual(store.save("music"), "Music")
        XCTAssertEqual(store.categories, ["auto club", "Beauty & Care"])

        let reloaded = CustomCategoryStore(defaults: defaults)
        XCTAssertEqual(reloaded.categories, ["auto club", "Beauty & Care"])

        reloaded.remove("AUTO CLUB")
        XCTAssertEqual(reloaded.categories, ["Beauty & Care"])

        reloaded.reset()
        XCTAssertEqual(reloaded.categories, [])
    }

    func testMergedCustomSurfacesSyncedSubscriptionCustomCategoriesWithoutBuiltIns() {
        let subs = [
            Subscription(name: "Netflix", category: "Entertainment", amount: 15, currency: "USD", billingFrequency: .monthly),
            Subscription(name: "Salon Club", category: "Hair & Beauty", amount: 40, currency: "USD", billingFrequency: .monthly),
            Subscription(name: "Misc", category: "Other", amount: 5, currency: "USD", billingFrequency: .monthly),
        ]
        let merged = CustomCategoryStore.mergedCustom(saved: ["Car Wash"], subscriptions: subs,
                                                      locale: Locale(identifier: "en_US"))
        XCTAssertEqual(merged, ["Car Wash", "Hair & Beauty"])
        XCTAssertFalse(CustomCategoryStore.builtInChoices.contains(.other))
    }
}
