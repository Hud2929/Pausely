import SwiftUI
import UIKit

/// The start of every screenshot import, wherever it is opened (2026-12-06; the owner: "guide users to the apple page
/// to take a screenshot because its hidden and people have a hard time finding that"). Three numbered steps, each with
/// a small drawing: open Apple's list of subscriptions (the documented link, and the way there in words for when the
/// link does not land there), take a screenshot (this device's buttons), come back and choose it. Step 1's button
/// leads until the person comes back from the trip (`ScreenshotGuideTrip`); then step 3's does. Under the steps, the
/// other ways in: any photo, or the camera, for a statement on paper or in a bank's app.
struct ScreenshotGuide: View {
    let canBatchImport: Bool
    /// Back from Apple's list: step 3 is the main button.
    let stepThreeLeads: Bool
    let onOpenAppleList: () -> Void
    let onChooseScreenshots: () -> Void
    let onChooseAnyPhoto: () -> Void
    let onTakePhoto: () -> Void
    let onSeeBatchPro: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// This device's buttons, read once the guide is on screen: read from the window while the view was being drawn,
    /// it forced a layout pass that lost the import screen's state (its demo states never applied, 2026-12-06).
    @State private var keys = ScreenshotKeys.sideAndVolumeUp

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Import from screenshots")
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)
            Text("Pausely reads your screenshot on this iPhone. The image is never uploaded.")
                .font(.subheadline)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)

            VStack(alignment: .leading, spacing: 0) {
                Hairline()
                step(1, L10n.string("Open your Apple subscriptions"), picture: AppleListSketch()) {
                    Button {
                        Feel.selection()
                        onOpenAppleList()
                    } label: { Text("Open Apple subscriptions") }
                        .buttonStyle(.ink(stepThreeLeads ? .quiet : .main))
                        .accessibilityIdentifier("openAppleSubscriptionsButton")
                    note(L10n.string("Or open Settings, tap your name, then Subscriptions."), muted: true)
                    note(L10n.string("This list shows what you pay for through Apple. For anything else, a screenshot of your bank or card statement works too."), muted: false)
                }
                Hairline()
                step(2, L10n.string("Take a screenshot"), picture: KeysSketch(keys: keys)) {
                    note(keys.instruction, muted: true)
                    note(L10n.string("If the list is long, scroll down and take another."), muted: true)
                }
                Hairline()
                step(3, L10n.string("Come back and choose it"), picture: PickSketch()) {
                    Button {
                        Feel.selection()
                        onChooseScreenshots()
                    } label: { Text(verbatim: canBatchImport ? L10n.string("Choose screenshots") : L10n.string("Choose a screenshot")) }
                        .buttonStyle(.ink(stepThreeLeads ? .main : .quiet))
                        .accessibilityIdentifier("chooseScreenshotsButton")
                }
                .id("guideStepThree")
                Hairline()
            }
            .padding(.top, 20)

            // A statement on paper, or one already in the photo library that is not a screenshot.
            VStack(alignment: .leading, spacing: 0) {
                otherWay(L10n.string("Choose any photo"), icon: "photo", id: "chooseAnyPhotoButton", action: onChooseAnyPhoto)
                Hairline()
                otherWay(L10n.string("Take a photo"), icon: "camera", id: "takePhotoButton", action: onTakePhoto)
                Hairline()
            }
            .padding(.top, 8)

            if !canBatchImport {
                ProOfferRow(title: L10n.string("Unlimited screenshot imports (up to \(ScreenshotImportReadyView.proBatch) at once)"),
                            detail: L10n.string("The free plan includes \(FreeTier.screenshotImportLimit) screenshot import."),
                            action: onSeeBatchPro)
                    .accessibilityIdentifier("batchScreenshotProRow")
                Hairline()
            }
        }
        .onAppear { keys = .current }
    }

    /// One numbered step: its number and title, what to do, and its drawing beside them (above them at the
    /// accessibility sizes, where beside them the words had a third of the width).
    private func step<Picture: View, Content: View>(_ number: Int, _ title: String, picture: Picture,
                                                    @ViewBuilder content: () -> Content) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let words = VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                // Digits of one width, so the three titles start in one column.
                Text(verbatim: L10n.number(number))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.inkTextMuted)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.headline)
                    .foregroundStyle(Color.inkText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: L10n.string("Step \(number): \(title)")))
                    .accessibilityAddTraits(.isHeader)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        return Group {
            if stacked {
                VStack(alignment: .leading, spacing: 12) {
                    picture.accessibilityHidden(true)
                    words
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    words
                    picture.accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, 18)
    }

    private func note(_ text: String, muted: Bool) -> some View {
        Text(verbatim: text)
            .font(muted ? .subheadline : .footnote)
            .foregroundStyle(muted ? Color.inkTextMuted : Color.inkTextFaint)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func otherWay(_ title: String, icon: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            Feel.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.body)
                    .foregroundStyle(Color.inkText)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .font(.body)
                    .foregroundStyle(Color.inkText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                RowChevron()
            }
            .frame(maxWidth: .infinity, minHeight: Layout.tapTarget)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }
}

extension ScreenshotKeys {
    /// This device: without a Home button its window keeps room at the bottom for the home indicator.
    @MainActor static var current: ScreenshotKeys {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        return on(hasHomeButton: (window?.safeAreaInsets.bottom ?? 0) == 0, isPad: UIDevice.current.userInterfaceIdiom == .pad)
    }
}

// MARK: - The drawings
//
// Drawn here, in the app's own ink: no Apple artwork and no real screenshot. The list is mirrored for right-to-left
// reading, as the iPhone mirrors its own; the buttons are not (a phone's buttons do not move sides).

/// A phone showing a list: a title, and rows of an icon, a name and a line under it.
private struct AppleListSketch: View {
    var body: some View {
        PhoneOutline {
            VStack(alignment: .leading, spacing: 8) {
                Capsule().fill(Color.inkTextMuted).frame(width: 30, height: 5)
                    .padding(.bottom, 2)
                ForEach(0..<4, id: \.self) { row in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: Layout.markRadius / 2, style: .continuous)
                            .fill(row == 0 ? Color.inkText : Color.inkTextFaint)
                            .frame(width: 11, height: 11)
                        VStack(alignment: .leading, spacing: 2) {
                            Capsule().fill(Color.inkTextMuted).frame(width: 26, height: 3)
                            Capsule().fill(Color.inkTextFaint).frame(width: 18, height: 3)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 8)
            .padding(.top, 12)
        }
    }
}

/// The device's buttons, the two to press together filled.
private struct KeysSketch: View {
    let keys: ScreenshotKeys

    var body: some View {
        let isPad = keys == .topAndVolumeUp || keys == .topAndHome
        PhoneOutline(homeButton: keys.usesHomeButton, homePressed: keys.usesHomeButton) {
            Color.clear
        }
        .overlay(alignment: .topTrailing) {
            // The side button, on the right of the phone; an iPad's top button sits on its top edge.
            if isPad {
                key(pressed: true).frame(width: 16, height: 4).offset(x: -10, y: -3)
            } else {
                key(pressed: true).frame(width: 4, height: 18).offset(x: 3, y: 26)
            }
        }
        .overlay(alignment: .topLeading) {
            if isPad {
                VStack(spacing: 4) {
                    key(pressed: !keys.usesHomeButton).frame(width: 4, height: 12)
                    key(pressed: false).frame(width: 4, height: 12)
                }
                .offset(x: 61, y: 18)
            } else {
                VStack(spacing: 4) {
                    key(pressed: !keys.usesHomeButton).frame(width: 4, height: 12)
                    key(pressed: false).frame(width: 4, height: 12)
                }
                .offset(x: -3, y: 22)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func key(pressed: Bool) -> some View {
        Capsule().fill(pressed ? Color.inkText : Color.inkTextFaint)
    }
}

/// A grid of photos, one of them chosen.
private struct PickSketch: View {
    var body: some View {
        PhoneOutline {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(14), spacing: 4), count: 3), spacing: 4) {
                ForEach(0..<9, id: \.self) { index in
                    RoundedRectangle(cornerRadius: Layout.markRadius / 3, style: .continuous)
                        .fill(index == 4 ? Color.inkText : Color.inkLifted)
                        .frame(width: 14, height: 18)
                        .overlay(alignment: .bottomTrailing) {
                            if index == 4 {
                                Image(systemName: "checkmark.circle.fill")
                                    .resizable()
                                    .symbolRenderingMode(.palette)
                                    .foregroundStyle(Color.ink, Color.inkText)
                                    .frame(width: 10, height: 10)
                                    .offset(x: 3, y: 3)
                            }
                        }
                }
            }
            .padding(.top, 14)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// A phone's outline, at the drawings' one size, with what it shows inside.
private struct PhoneOutline<Screen: View>: View {
    var homeButton = false
    var homePressed = false
    @ViewBuilder let screen: () -> Screen

    /// A phone with a Home button has squarer corners than one without.
    private var radius: CGFloat { homeButton ? Layout.tileRadius - 1 : Layout.tileRadius + 3 }

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.inkRaised)
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Color.inkTextFaint, lineWidth: 1.5)
            }
            .overlay { screen().padding(.bottom, homeButton ? 14 : 0) }
            .overlay(alignment: .bottom) {
                if homeButton {
                    Circle()
                        .fill(homePressed ? Color.inkText : Color.clear)
                        .overlay { Circle().stroke(Color.inkTextFaint, lineWidth: 1) }
                        .frame(width: 10, height: 10)
                        .padding(.bottom, 6)
                }
            }
            .frame(width: 64, height: 108)
    }
}
