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

    /// A category the person made is deleted only when no subscription uses it, cancelled ones included;
    /// in use, nothing is deleted and the answer says how many use it (the owner, 2026-12-06: "allow
    /// delete if the category is not used ... it won't delete until you remove them").
    func testACategoryIsDeletedOnlyWhenNothingUsesIt() {
        let store = CustomCategoryStore(defaults: defaults)
        store.save("Car Care")
        store.save("Gym Stuff")
        let subs = [
            Subscription(name: "Wash Club", category: "car care", amount: 20, currency: "USD", billingFrequency: .monthly),
            Subscription(name: "Detailing", category: "Car Care", amount: 30, currency: "USD", billingFrequency: .monthly, status: .cancelled),
            Subscription(name: "Oil Change", category: " Car Care ", amount: 9, currency: "USD", billingFrequency: .yearly, status: .trial),
            Subscription(name: "Netflix", category: "Entertainment", amount: 15, currency: "USD", billingFrequency: .monthly),
        ]
        XCTAssertEqual(CustomCategoryStore.useCount(of: "CAR CARE", in: subs), 3, "any case, any state")
        XCTAssertEqual(CustomCategoryStore.useCount(of: "Gym Stuff", in: subs), 0)

        XCTAssertEqual(store.delete("Car Care", usedBy: subs), .inUse(3))
        XCTAssertEqual(store.categories, ["Car Care", "Gym Stuff"], "nothing is deleted while it is in use")
        XCTAssertEqual(store.delete("gym stuff", usedBy: subs), .deleted)
        XCTAssertEqual(store.categories, ["Car Care"])
        XCTAssertEqual(CustomCategoryStore(defaults: defaults).categories, ["Car Care"], "and it stays deleted")
        XCTAssertEqual(store.delete("Music", usedBy: []), .builtIn, "a category the app comes with is not deleted")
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
