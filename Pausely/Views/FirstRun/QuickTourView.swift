import SwiftUI

/// The quick tour (`QuickTour`): one page at a time, a gold mark, a title of a few words and a sentence or two
/// in large type. "Continue" or a swipe moves on, the back arrow goes back, "Skip" leaves from any page, and the
/// last page ends with "Get started". The progress is drawn as the setup questions draw theirs.
struct QuickTourView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var page = 0
    @AccessibilityFocusState private var titleFocused: Bool
    @ScaledMetric(relativeTo: .title) private var markSize: CGFloat = 76

    private let pages = QuickTour.pages

    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        ActionScreen {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                progressBar.padding(.top, 14)
                pageView(pages[page])
                    .id(page)
                    .transition(.opacity)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Layout.margin)
            .padding(.top, 8)
            .contentShape(Rectangle())
            .gesture(swipe)
        } actions: {
            Button {
                if isLast { finish() } else { move(by: 1) }
            } label: {
                if isLast { Text("Get started") } else { Text("Continue") }
            }
            .buttonStyle(.ink)
            .accessibilityIdentifier(isLast ? "quickTourDone" : "quickTourNext")
            .padding(.horizontal, Layout.margin)
            .padding(.vertical, 12)
        }
        .inkScreen()
    }

    private var topBar: some View {
        HStack {
            if page > 0 {
                FirstRunBackButton { move(by: -1) }
                    .accessibilityIdentifier("quickTourBack")
            }
            Spacer()
            if !isLast {
                LeaveButton("Skip") { finish() }
                    .accessibilityIdentifier("quickTourSkip")
            }
        }
    }

    private var progressBar: some View {
        HStack(spacing: 6) {
            ForEach(pages) { item in
                RoundedRectangle(cornerRadius: Layout.markRadius, style: .continuous)
                    .fill(item.id <= page ? Color.gold : Color.oliveShadow)
                    .frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }

    private func pageView(_ item: QuickTour.Page) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(systemName: item.symbol)
                .font(.title.weight(.semibold))
                .foregroundStyle(Color.gold)
                .frame(width: markSize, height: markSize)
                .background(Color.inkRaised, in: Circle())
                .overlay { Circle().stroke(Color.oliveShadow, lineWidth: 1) }
                .padding(.top, 36)
                .accessibilityHidden(true)

            Text(verbatim: item.title)
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 28)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("quickTourTitle")

            Text(verbatim: item.body)
                .font(.title3)
                .foregroundStyle(Color.inkTextMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .accessibilityIdentifier("quickTourBody")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A swipe toward the start of the line moves on and one toward its end goes back, as pages turn in
    /// the language the app is in (in Arabic the next page comes in from the left).
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 30)
            .onEnded { value in
                let width = value.translation.width
                guard abs(width) > abs(value.translation.height), abs(width) > 50 else { return }
                let forward = layoutDirection == .rightToLeft ? width > 0 : width < 0
                move(by: forward ? 1 : -1)
            }
    }

    private func move(by step: Int) {
        let next = page + step
        guard pages.indices.contains(next) else { return }
        Feel.selection()
        withAnimation(Motion.unlessReduced(Motion.arrive)) { page = next }
        titleFocused = true
    }

    private func finish() {
        Feel.tick()
        dismiss()
    }
}

#Preview {
    QuickTourView()
}
