import SwiftUI

/// The app's look: as the iPhone is set, light, or dark. Built like the Language page.
@MainActor
struct AppearanceSettingsView: View {
    @AppStorage(AppAppearance.key) private var selectedAppearance = AppAppearance.system.rawValue

    var body: some View {
        SettingsPage(title: "Appearance") {
            SettingsSection {
                ForEach(AppAppearance.allCases) { appearance in
                    ChoiceRow(title: appearance.title, isChosen: AppAppearance(stored: selectedAppearance) == appearance) {
                        #if DEBUG
                        // Before the change is saved, so the app redraws in the look picked, not the launch's. Picking
                        // what is saved already changes nothing saved, so that look is put on the scene here.
                        AppAppearance.chosenThisLaunch = true
                        if selectedAppearance == appearance.rawValue { SceneAppearance.apply(appearance) }
                        #endif
                        selectedAppearance = appearance.rawValue
                    }
                    .accessibilityIdentifier("appearance-\(appearance.rawValue)")
                }
            }
        }
        // The app's scenes follow from `ChosenAppearance`; the widgets draw the look as well, and are told.
        .onChange(of: selectedAppearance) { _, _ in WidgetDataStore.shared.appearanceDidChange() }
    }
}
