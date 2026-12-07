import SwiftUI

/// Category row replacing the generic "Other" option with "Create your own" that saves and remembers
/// custom categories for the user across `AddSubscriptionView` and `SubscriptionEditView`.
struct CategoryPickerRow: View {
    @Binding var selectedCategory: String
    /// When true, starts with the custom category creation box open (or shows "Create your own" label).
    var onPick: (() -> Void)? = nil

    @ObservedObject private var customStore = CustomCategoryStore.shared
    @ObservedObject private var subscriptionStore = SubscriptionStore.shared
    @State private var isCreatingCustom = false
    @State private var isManaging = false
    @State private var draftCustomName = ""
    @FocusState private var customFieldFocused: Bool

    private var customChoices: [String] {
        customStore.allCustom(for: subscriptionStore.subscriptions)
    }

    private var displaySelection: String {
        if isCreatingCustom { return L10n.string("Create your own") }
        let trimmed = selectedCategory.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.caseInsensitiveCompare(SubscriptionCategory.other.displayName) == .orderedSame
            || trimmed.caseInsensitiveCompare(SubscriptionCategory.other.rawValue) == .orderedSame {
            return L10n.string("Create your own")
        }
        return SubscriptionCategory.localizedLabel(for: trimmed)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AdaptiveRow(alignment: .center) {
                Text("Category")
                    .font(.body)
                    .foregroundStyle(Color.inkText)
                    .accessibilityHidden(true)
            } value: {
                Menu {
                    Button {
                        Feel.selection()
                        onPick?()
                        isCreatingCustom = true
                        draftCustomName = ""
                        customFieldFocused = true
                    } label: {
                        Label("Create your own", systemImage: "plus")
                    }

                    if !customChoices.isEmpty {
                        Section("Your categories") {
                            ForEach(customChoices, id: \.self) { custom in
                                Button {
                                    Feel.selection()
                                    onPick?()
                                    isCreatingCustom = false
                                    selectedCategory = custom
                                } label: {
                                    if !isCreatingCustom && selectedCategory.caseInsensitiveCompare(custom) == .orderedSame {
                                        Label(custom, systemImage: "checkmark")
                                    } else {
                                        Text(verbatim: custom)
                                    }
                                }
                            }
                            Button {
                                Feel.selection()
                                onPick?()
                                isManaging = true
                            } label: {
                                Label("Manage categories", systemImage: "slider.horizontal.3")
                            }
                        }
                    }

                    Section("Categories") {
                        ForEach(CustomCategoryStore.builtInChoices, id: \.self) { cat in
                            Button {
                                Feel.selection()
                                onPick?()
                                isCreatingCustom = false
                                selectedCategory = cat.displayName
                            } label: {
                                if !isCreatingCustom && SubscriptionCategory.label(for: selectedCategory).caseInsensitiveCompare(cat.displayName) == .orderedSame {
                                    Label(cat.localizedName, systemImage: "checkmark")
                                } else {
                                    Text(verbatim: cat.localizedName)
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text(verbatim: displaySelection)
                            .font(.body)
                            .foregroundStyle(isCreatingCustom || selectedCategory.isEmpty ? Color.gold : Color.inkTextMuted)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.gold)
                    }
                    .tapArea(.trailing)
                }
                .accessibilityLabel(Text(verbatim: "\(L10n.string("Category")), \(displaySelection)"))
                .accessibilityIdentifier("categoryPickerButton")
            }
            .frame(minHeight: 54)

            if isCreatingCustom {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your category name")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.gold)
                    HStack(spacing: 8) {
                        InkTextField(placeholder: "", text: $draftCustomName, autocapitalization: .words)
                            .focused($customFieldFocused)
                            .submitLabel(.done)
                            .onSubmit { commitCustomCategory() }
                            .onChange(of: draftCustomName) { _, next in
                                guard isCreatingCustom else { return }
                                let trimmed = next.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !trimmed.isEmpty { selectedCategory = trimmed }
                            }
                            .accessibilityLabel(Text("Your category name"))
                            .accessibilityIdentifier("customCategoryField")

                        Button {
                            commitCustomCategory()
                        } label: {
                            Text("Save")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(trimmedDraft.isEmpty ? Color.inkTextMuted : Color.ink)
                                .padding(.horizontal, 16)
                                .frame(minWidth: Layout.tapTarget, minHeight: 52)
                                .background(trimmedDraft.isEmpty ? Color.inkLifted : Color.gold,
                                            in: RoundedRectangle(cornerRadius: Layout.tileRadius, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(trimmedDraft.isEmpty)
                        .accessibilityIdentifier("saveCustomCategoryButton")
                    }
                    Text("Saved just for you and remembered next time.")
                        .font(.footnote)
                        .foregroundStyle(Color.inkTextFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, 10)
            }
        }
        .sheet(isPresented: $isManaging) {
            CategoriesView(onDeleted: { deleted in
                // The form's choice was the category just deleted: it is let go of, not kept as a name
                // that no longer exists.
                if selectedCategory.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(deleted) == .orderedSame {
                    selectedCategory = ""
                }
            })
        }
    }

    private var trimmedDraft: String {
        draftCustomName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func commitCustomCategory() {
        guard let saved = customStore.save(draftCustomName) else { return }
        // The keyboard is let go of before its field leaves the screen. Taken away with the keyboard
        // still on it, the form never settled: a test waited a minute on every step after it (2026-12-06).
        Keyboard.putAway()
        Feel.tick()
        selectedCategory = saved
        draftCustomName = ""
        isCreatingCustom = false
        customFieldFocused = false
    }
}
