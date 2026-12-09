import SwiftUI

/// The first run, step 2: the tally. First and main, reading Apple's list of subscriptions from a screenshot (the owner,
/// 2026-12-06: "give the main option to choose my screenshot"); under it, the services to tap. The slip at the bottom
/// adds it up.
struct TallyStep: View {
    @Binding var tally: Tally
    let onBack: () -> Void
    let onReveal: () -> Void
    let onSkip: () -> Void

    @State private var asking: TallyService?
    @State private var showingScreenshotImport = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private var services: [TallyService] { TallyCatalog.services(payingIn: tally.currency) }
    /// Tiles three or four across; one service to a row at accessibility text sizes, where a name
    /// no longer fits in a third of the screen.
    private var columns: [GridItem] {
        typeSize.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.adaptive(minimum: 96, maximum: 160), spacing: 10)]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    FirstRunBackButton(action: onBack)

                    Text("Now add what you pay for.")
                        .font(.question(.title2))
                        .foregroundStyle(Color.inkText)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 8)
                        .accessibilityAddTraits(.isHeader)

                    screenshotWay
                        .padding(.top, 16)

                    Text("Or tap them")
                        .font(.headline)
                        .foregroundStyle(Color.inkText)
                        .padding(.top, 24)
                        .accessibilityAddTraits(.isHeader)
                    if !Self.listComesStraightAfterTheHeading(largeText: typeSize.isAccessibilitySize) {
                        addedAfterwards
                            .padding(.top, 4)
                    }

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(services) { service in
                            ServiceTile(service: service, isOn: tally.contains(service),
                                        price: tally.lines.first { $0.name == service.name }
                                            .map { MoneyFormat.string($0.amount, $0.currency, locale: L10n.locale) }) {
                                let adding = !tally.contains(service)
                                // No one price to put on the slip in this currency: ask what they pay,
                                // with the plans the price book has, if any, to tap.
                                if adding, Tally.typicalPlan(service, payingIn: tally.currency) == nil {
                                    asking = service
                                    return
                                }
                                withAnimation(Motion.unlessReduced(Motion.touch)) { tally.toggle(service) }
                                if adding { Feel.tick() } else { Feel.selection() }
                            }
                        }
                    }
                    .padding(.top, 14)
                    .padding(.bottom, 24)

                    // Said where the question comes up: at the end of the list, by someone who did
                    // not find theirs.
                    if Self.listComesStraightAfterTheHeading(largeText: typeSize.isAccessibilitySize) {
                        addedAfterwards
                            .padding(.bottom, 24)
                    }
                }
                .padding(.horizontal, Layout.margin)
                .padding(.top, 8)
            }
            .readableScroll()

            slipBar
        }
        .sheet(item: $asking) { service in
            PriceSheet(name: service.name, placeholder: nil, currency: tally.currency,
                       suggestion: PriceAdvice.suggestion(forServiceNamed: service.name, currency: tally.currency,
                                                          region: PriceAdvice.deviceRegion,
                                                          rates: CurrencyManager.shared.ratesTable)) { answer in
                withAnimation(Motion.unlessReduced(Motion.touch)) {
                    // A plan picked is what they pay; an approximate price left as it was is still typical.
                    tally.toggle(service, amount: answer.amount, frequency: answer.frequency, confirmed: !answer.isApproximate)
                }
                Feel.tick()
            }
        }
        .sheet(isPresented: $showingScreenshotImport) {
            // What was read lands on the slip, and the person stays here: Apple's list holds only what Apple bills,
            // so the services paid by card are tapped next.
            ScreenshotImportView(onPickForTally: { lines in
                if !lines.isEmpty { UserDefaults.standard.set(true, forKey: ImportInvite.importedKey) }
                withAnimation(Motion.unlessReduced(Motion.touch)) { tally.mergeDetected(lines) }
            })
        }
    }

    /// The first way, and the main button while the slip is empty: the guide to Apple's list of subscriptions, a
    /// screenshot of it, and what was read put on the slip.
    private var screenshotWay: some View {
        VStack(alignment: .leading, spacing: 0) {
            Hairline()
            VStack(alignment: .leading, spacing: 8) {
                Text("Read them from a screenshot")
                    .font(.headline)
                    .foregroundStyle(Color.inkText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("Your iPhone lists what you pay for through Apple. A screenshot of that list fills in your slip, read on this iPhone.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Feel.selection()
                    showingScreenshotImport = true
                } label: { Text("Use a screenshot") }
                    .buttonStyle(.ink(tally.lines.isEmpty ? .main : .quiet))
                    .accessibilityIdentifier("firstRunScreenshotImportButton")
                    .padding(.top, 6)
            }
            .padding(.vertical, 16)
            Hairline()
        }
    }

    private var addedAfterwards: some View {
        Text("Anything missing can be added afterwards.")
            .font(.subheadline)
            .foregroundStyle(Color.inkTextMuted)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Whether the services come straight after their heading ("Or tap them"), with "Anything missing can be added
    /// afterwards." at the end of the list. At the accessibility text sizes, yes: that sentence
    /// took three lines between the heading and the first service. The screenshot comes first at every size.
    nonisolated static func listComesStraightAfterTheHeading(largeText: Bool) -> Bool { largeText }

    /// Whether the slip at the bottom edge holds only the way on. At the accessibility text sizes,
    /// yes: with its count ("On your slip", then the number, on three lines) and a button of two
    /// lines it met the heading, and no service was left on screen to tap. Each service tapped
    /// shows its own tick and its price (`ServiceTile`).
    nonisolated static func slipHoldsOnlyTheWayOn(largeText: Bool) -> Bool { largeText }

    /// The slip, feeding out of the bottom of the screen: the last line printed, and the way on.
    private var slipBar: some View {
        let onlyTheWayOn = Self.slipHoldsOnlyTheWayOn(largeText: typeSize.isAccessibilitySize)
        return VStack(alignment: .leading, spacing: 12) {
            if let last = tally.lines.last {
                if !onlyTheWayOn {
                    ProofLine(label: last.name, value: MoneyFormat.string(last.amount, last.currency, locale: L10n.locale))
                        .id(last.name)
                        .transition(.asymmetric(insertion: .arriving(.offset(y: 8)), removal: .opacity))
                    ProofLine(label: L10n.string("On your slip"), value: L10n.number(tally.lines.count), emphasised: true)
                }
                Button(action: onReveal) { Text("Show me the total") }
                    .buttonStyle(.ink(.onPaper))
                    .accessibilityIdentifier("showTotalButton")
            } else {
                if !onlyTheWayOn {
                    Text("Your slip is empty. Use a screenshot or tap what you pay for.")
                        .font(.proof(.subheadline))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Button(action: onSkip) {
                    Text("None of these")
                        .font(.subheadline.weight(.semibold))
                        .underline()
                        .tapArea()
                }
                .accessibilityIdentifier("noneOfTheseButton")
            }
        }
        // What `PaperSlip` gives what it holds: the slip's print, for the words and for anything tinted.
        .foregroundStyle(Color.paperInk)
        .tint(Color.paperInk)
        .padding(.horizontal, Layout.margin)
        .padding(.top, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Color.paper
                .clipShape(SlipShape(tornTop: true, tornBottom: false))
                .ignoresSafeArea(edges: .bottom)
        )
    }
}

private struct ServiceTile: View {
    let service: TallyService
    let isOn: Bool
    /// What it stands at on the slip, once tapped.
    var price: String?
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// The tick's disc grows with its glyph: at the largest text size the glyph was twice the
    /// width of a fixed disc and hung over the tile's corner.
    @ScaledMetric(relativeTo: .caption2) private var tickSize: CGFloat = 20

    var body: some View {
        Button(action: action) {
            Group {
                if typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 2) {
                        // A name is not hyphenated: where its longest word is wider than the
                        // tile it is drawn smaller ("Crunchy-roll" and "PlaySta-tion Plus" were
                        // what the largest text size showed, 2026-11-17).
                        Text(verbatim: service.name)
                            .wholeWords(service.name, font: .body.weight(.medium), measuredIn: .body, weight: .medium)
                            .foregroundStyle(Color.inkText)
                            .multilineTextAlignment(.leading)
                        // What the tap put on the slip. The slip at the foot of the screen shows
                        // only the way on at these sizes, so the price is said here.
                        if isOn, let price {
                            Text(verbatim: price)
                                .font(.proof(.subheadline))
                                .foregroundStyle(Color.inkTextMuted)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, tickSize + 8)
                } else {
                    VStack(spacing: 8) {
                        ServiceLogoView(name: service.name, category: service.category.rawValue, size: 40)
                        Text(verbatim: service.name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.inkText)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, typeSize.isAccessibilitySize ? 14 : 6)
            .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? Layout.tapTarget : 104)
            .background(isOn ? Color.inkLifted : Color.clear,
                        in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
                    .stroke(isOn ? Color.paper : Color.line, lineWidth: isOn ? 1.5 : 1)
            }
            .overlay(alignment: .topTrailing) {
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color.paperInk)
                        .frame(width: tickSize, height: tickSize)
                        .background(Color.paper, in: Circle())
                        .padding(8)
                        .transition(.arriving(.scale))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: service.name))
        // The price a tap puts on the slip is drawn at the foot of the screen; VoiceOver hears it here.
        .accessibilityValue(Text(verbatim: price ?? ""))
        .accessibilityAddTraits(isOn ? [.isSelected] : [])
    }
}
