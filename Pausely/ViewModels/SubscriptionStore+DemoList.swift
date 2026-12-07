#if DEBUG
import Foundation

/// The demo list (`--fresh-demo-data` and the screens opened on their own), apart from the store so the
/// store stays one file a reader can hold.
extension SubscriptionStore {
    static func makeDemoSubscriptions() -> [Subscription] {
        let cal = Calendar.billing
        let now = Date()
        func d(_ offset: Int) -> Date? { cal.date(byAdding: .day, value: offset, to: now) }
        return [
            Subscription(name: "Netflix", category: "Entertainment", amount: 15.99, billingFrequency: .monthly, nextBillingDate: d(5), status: .active),
            Subscription(name: "Spotify", category: "Music", amount: 10.99, billingFrequency: .monthly, nextBillingDate: d(12), status: .active),
            Subscription(name: "ChatGPT Plus", category: "AI & Creativity", amount: 20.00, billingFrequency: .monthly, nextBillingDate: d(18), status: .active),
            Subscription(name: "Apple One", category: "Productivity", amount: 32.95, billingFrequency: .monthly, nextBillingDate: d(2), status: .active),
            Subscription(name: "YouTube Premium", category: "Entertainment", amount: 13.99, billingFrequency: .monthly, nextBillingDate: d(24), status: .active),
            Subscription(name: "Notion", category: "Productivity", amount: 10.00, billingFrequency: .monthly, nextBillingDate: d(8), status: .active),
            Subscription(name: "Peloton", category: "Health & Fitness", amount: 44.00, billingFrequency: .monthly, nextBillingDate: d(15), status: .active),
        ]
    }
}
#endif
