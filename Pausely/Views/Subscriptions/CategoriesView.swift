import SwiftUI

/// The categories the person made, each with how many subscriptions use it. One that nothing uses is
/// deleted with a tap; one in use stays, and the page says how many use it (the owner, 2026-12-06: "You
/// should allow delete if the category is not used. If it's used ... it won't delete until you remove them").
struct CategoriesView: View {
    /// Told which category was deleted, so a form whose choice it was can let it go.
    var onDeleted: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var customStore = CustomCategoryStore.shared
    @ObservedObject private var store = SubscriptionStore.shared
    /// The category last refused because subscriptions use it, and how many.
    @State private var refused: Refusal?

    private struct Refusal: Equatable {
        let name: String
        let count: Int
    }

    private var categories: [String] { customStore.allCustom(for: store.subscriptions) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 6) {
                        ScreenTitle(text: L10n.string("Your categories"))
                        Text("Categories you made. One that no subscription uses can be deleted.")
                            .font(.subheadline)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if categories.isEmpty {
                        Text("You haven't made a category of your own yet.")
                            .font(.body)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(categories.enumerated()), id: \.element) { index, name in
                                if index > 0 { Hairline() }
                                row(name)
                            }
                        }
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .readableScroll()
            .inkScreen()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Color.gold)
                        .accessibilityIdentifier("categoriesDoneButton")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ name: String) -> some View {
        let uses = CustomCategoryStore.useCount(of: name, in: store.subscriptions)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name)
                        .font(.body)
                        .foregroundStyle(Color.inkText)
                    Text(L10n.string("\(uses) subscriptions"))
                        .font(.footnote)
                        .foregroundStyle(Color.inkTextMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button { delete(name) } label: {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(Color.inkTextMuted)
                        .tapArea(.trailing)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: "\(L10n.string("Delete")) \(name)"))
                .accessibilityIdentifier("deleteCategory_\(name)")
            }
            if let refused, refused.name == name {
                ProblemLine(message: L10n.string("\(refused.count) subscriptions use this category. Move them to another category, then you can delete it."),
                            identifier: "categoryInUseProblem")
            }
        }
        .padding(.vertical, 10)
    }

    private func delete(_ name: String) {
        switch customStore.delete(name, usedBy: store.subscriptions) {
        case .deleted:
            Feel.selection()
            refused = nil
            onDeleted?(name)
        case .inUse(let count):
            withAnimation(Motion.unlessReduced(Motion.arrive)) { refused = Refusal(name: name, count: count) }
        case .builtIn:
            break
        }
    }
}
