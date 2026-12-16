import PhotosUI
import SwiftUI

/// On-device screenshot import: pick one or more screenshots of Apple *Settings › Subscriptions*
/// or a bank's recurring charges, review what Vision read on-device, and add selected items. It starts with the
/// guide to Apple's list (`ScreenshotGuide`), which picks up by itself when the person comes back from it.
struct ScreenshotImportView: View {
    var onFinished: (() -> Void)? = nil
    /// When provided (e.g. during first run), returns selected lines directly to the caller instead
    /// of committing immediately into `SubscriptionStore`.
    var onPickForTally: (([TallyLine]) -> Void)? = nil
    #if DEBUG
    /// A demo state to open on (`--demo-screenshot-import=…`): `results`, `bank` or `nothing`, and the rest
    /// `applyDemo` names (`bank-editing` opens a row's editor; `bank-edited` shows a row corrected).
    var demoState: String? = nil
    #endif

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var store = SubscriptionStore.shared
    @ObservedObject private var currencyManager = CurrencyManager.shared
    @ObservedObject private var payments = PaymentManager.shared

    @State private var pickerItems: [PhotosPickerItem] = []
    /// The guide's photo picker: screenshots only from step 3, any photo from "Choose any photo".
    @State private var showingPhotoPicker = false
    @State private var pickerFilter: PHPickerFilter = .screenshots
    @State private var trip = ScreenshotGuideTrip()
    @State private var phase: Phase = .ready
    @State private var detected: [ScreenshotParser.DetectedItem] = []
    @State private var selectedIDs: Set<String> = []
    @State private var editing: ScreenshotRowEditing?
    /// "Other charges" starts closed (2026-11-29): a line under the likely slip says how many were read, and opens them.
    @State private var showsOtherCharges = false
    @State private var outcome: TallyImporter.Outcome?
    @State private var scanNote: String?
    @State private var unreadable: ScreenshotImportSupport.UnreadablePage?
    @State private var paywallTrigger: ProFeature?
    @State private var showingManualAdd = false
    @State private var showingCamera = false
    @State private var cameraNotice: String?
    @State private var showingFreePicker = false
    @State private var pendingPaywallFromPicker = false
    @State private var isAdding = false
    @State private var scanTask: Task<Void, Never>?
    @State private var freeUsesCount = FreeTier.screenshotImportsUsed()
    @State private var usedFreeImportInSession = false
    #if DEBUG
    @State private var demoFreeLimitReached = false
    #endif

    private enum Phase {
        case ready
        case reading(count: Int)
        case review
        case nothingFound
    }

    private var canBatchImport: Bool { payments.isUnlocked(.batchScreenshotImport) }
    private var canScanScreenshot: Bool {
        #if DEBUG
        if demoState != nil { return canBatchImport || !demoFreeLimitReached }
        #endif
        return ProFeature.canUseScreenshotImport(usedCount: freeUsesCount, isPro: canBatchImport)
    }
    private var maxPhotos: Int { canBatchImport ? ScreenshotImportReadyView.proBatch : 1 }

    private var activeDetected: [ScreenshotParser.DetectedItem] { detected.filter { !$0.isCancelled } }

    private var inactiveDetected: [ScreenshotParser.DetectedItem] { detected.filter(\.isCancelled) }

    /// Rows that look like subscriptions, on the first slip; the rest under "Other charges".
    private var likelyDetected: [ScreenshotParser.DetectedItem] {
        activeDetected.filter(ScreenshotImportSupport.isLikely)
    }

    private var otherDetected: [ScreenshotParser.DetectedItem] {
        activeDetected.filter { !ScreenshotImportSupport.isLikely($0) }
    }

    /// What is sent to the list for the chosen rows.
    private var chosenLines: [TallyLine] {
        chosenItems.compactMap { ScreenshotImportSupport.tallyLine(for: $0, existing: onPickForTally == nil ? existingSubscription(for: $0) : nil) }
    }

    private var chosenItems: [ScreenshotParser.DetectedItem] {
        activeDetected.filter { item in
            guard selectedIDs.contains(item.id), let amount = item.amount, amount > 0 else { return false }
            if onPickForTally == nil, let existing = existingSubscription(for: item) {
                return ScreenshotImportSupport.canFillDate(existing: existing, item: item)
                    || ScreenshotImportSupport.canUpdatePrice(existing: existing, item: item)
            }
            return true
        }
    }

    var body: some View {
        ActionScreen {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    LeaveButton("Close") { dismiss() }
                        .accessibilityIdentifier("screenshotImportClose")
                    Spacer()
                }

                if let outcome {
                    ScreenshotImportOutcomeView(result: outcome)
                } else {
                    switch phase {
                    case .ready:
                        if canScanScreenshot {
                            ScreenshotGuide(canBatchImport: canBatchImport, stepThreeLeads: trip.stepThreeLeads,
                                            onOpenAppleList: openAppleList,
                                            onChooseScreenshots: { choosePhotos(.screenshots) },
                                            onChooseAnyPhoto: { choosePhotos(.images) },
                                            onTakePhoto: openCamera,
                                            onSeeBatchPro: { paywallTrigger = .batchScreenshotImport })
                        } else {
                            ScreenshotImportReadyView()
                        }
                    case .reading(let count):
                        ScreenshotReadingView(count: count)
                    case .review:
                        reviewContent
                    case .nothingFound:
                        ScreenshotNothingFoundView(note: scanNote, unreadable: unreadable)
                    }
                }
            }
            .padding(.horizontal, Layout.margin)
            .padding(.top, 8)
            .padding(.bottom, 24)
        } actions: {
            actionButtons
                .padding(.horizontal, Layout.margin)
                .padding(.top, 12)
                .padding(.bottom, 12)
        }
        // The outcome is a new page that starts at its title: at the largest text it opened scrolled to its
        // end, its heading out of sight (the reach rating of 2026-11-23).
        .id(outcome == nil ? "choosing" : "outcome")
        .inkScreen()
        .presentationSizing(.page)
        .onChange(of: pickerItems) { _, items in
            guard !items.isEmpty else { return }
            scanTask?.cancel()
            scanTask = Task { await process(items) }
        }
        .photosPicker(isPresented: $showingPhotoPicker, selection: $pickerItems, maxSelectionCount: maxPhotos,
                      matching: pickerFilter)
        // Back from Apple's list: step 3 leads, and the picker opens by itself the first time.
        .onChange(of: scenePhase) { _, scene in
            switch scene {
            case .background: trip.wentAway(at: Date())
            case .active:
                guard trip.cameBack(at: Date()), case .ready = phase, outcome == nil, canScanScreenshot else { return }
                choosePhotos(.screenshots)
            default: break
            }
        }
        .onDisappear {
            scanTask?.cancel()
            scanTask = nil
        }
        .onAppear {
            freeUsesCount = FreeTier.screenshotImportsUsed()
            #if DEBUG
            if let demoState, detected.isEmpty { applyDemo(demoState) }
            #endif
        }
        .sheet(item: $editing) { editing in
            ScreenshotRowEditor(item: editing.item, focusesAmount: editing.focusesAmount) { edit in
                save(edit, for: editing.item.id, ticks: editing.ticksOnSave)
            }
        }
        .sheet(item: $paywallTrigger) { trigger in
            StoreKitUpgradeView(context: ScreenshotImportSupport.paywallContext(
                trigger: trigger, chosenItems: chosenItems, existingCharging: store.subscriptions.charging,
                outcome: outcome, displayCurrency: currencyManager.selectedCurrency, rates: currencyManager.rates,
                screenshotLimitReached: !canScanScreenshot
            )) {
                if trigger == .unlimitedSubscriptions {
                    if let current = outcome {
                        outcome = ScreenshotImportSupport.promotedOutcome(current)
                    } else if !chosenItems.isEmpty {
                        let lines = chosenLines
                        Task { await commitImport(lines: lines, preferredNames: []) }
                    }
                }
            }
        }
        .sheet(isPresented: $showingManualAdd) { AddSubscriptionView() }
        .sheet(isPresented: $showingCamera) {
            CameraCaptureView { image in
                scanTask?.cancel()
                scanTask = Task { await processCapturedPhoto(image) }
            }
            .ignoresSafeArea()
        }
        .alert(Text("Camera unavailable"), isPresented: Binding(get: { cameraNotice != nil }, set: { if !$0 { cameraNotice = nil } })) {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }
            }
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: cameraNotice ?? "")
        }
        .sheet(isPresented: $showingFreePicker, onDismiss: {
            if pendingPaywallFromPicker {
                pendingPaywallFromPicker = false
                paywallTrigger = .unlimitedSubscriptions
            }
        }) { freePickerSheet }
    }

    // MARK: - Review

    private var reviewContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: ScreenshotImportSupport.reviewTitle(likelyCount: likelyDetected.count,
                                                               tickedCount: likelyDetected.filter { selectedIDs.contains($0.id) }.count))
                .font(.question(.title))
                .foregroundStyle(Color.inkText)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
                .accessibilityAddTraits(.isHeader)

            if !likelyDetected.isEmpty || showsOtherCharges && !otherDetected.isEmpty {
                Text("Tap a row to select or unselect it. Tap the pencil to correct its name, price, currency or date.")
                    .font(.subheadline)
                    .foregroundStyle(Color.inkTextMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }

            if let scanNote {
                Text(verbatim: scanNote)
                    .font(.footnote)
                    .foregroundStyle(Color.decide)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }

            if !likelyDetected.isEmpty {
                rowSlip(likelyDetected, inOtherCharges: false)
                    .padding(.top, 20)
            }

            // Shop purchases and bills read from a bank's screen: shown, never ticked for the person, and never
            // counted in the title (a statement of three subscriptions and seventeen purchases said "Found 20").
            // Closed to begin with, even when no row looks like a subscription: one quiet line says how many were read.
            if !otherDetected.isEmpty {
                OtherChargesToggle(count: otherDetected.count, isOpen: $showsOtherCharges)
                    .padding(.top, likelyDetected.isEmpty ? 12 : 16)
                if showsOtherCharges {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Other charges")
                            .font(.headline)
                            .foregroundStyle(Color.inkText)
                            .padding(.top, 8)
                            .accessibilityAddTraits(.isHeader)
                        Text("Not counted as subscriptions. Tick any you want to track.")
                            .font(.footnote)
                            .foregroundStyle(Color.inkTextMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        rowSlip(otherDetected, inOtherCharges: true)
                            .padding(.top, 4)
                    }
                    .transition(.opacity)
                }
            }

            if !inactiveDetected.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Expired or cancelled")
                        .font(.headline)
                        .foregroundStyle(Color.inkText)
                        .padding(.top, 24)
                        .accessibilityAddTraits(.isHeader)
                    Text("Left out of your active list automatically.")
                        .font(.footnote)
                        .foregroundStyle(Color.inkTextMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(Array(inactiveDetected.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { Hairline() }
                        ScreenshotInactiveRow(item: item)
                    }
                }
            }

            if !canBatchImport {
                ProOfferRow(title: L10n.string("Unlimited screenshot imports (up to \(ScreenshotImportReadyView.proBatch) at once)"),
                            titleFont: .subheadline.weight(.medium)) { paywallTrigger = .batchScreenshotImport }
                    .accessibilityIdentifier("reviewBatchProButton")
                    .padding(.top, 16)
            }
        }
    }

    private func rowSlip(_ items: [ScreenshotParser.DetectedItem], inOtherCharges: Bool) -> some View {
        PaperSlip(tornTop: true, tornBottom: true) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Perforation().padding(.vertical, 8) }
                    detectedRow(item, inOtherCharges: inOtherCharges)
                }
            }
        }
    }

    private func detectedRow(_ item: ScreenshotParser.DetectedItem, inOtherCharges: Bool) -> some View {
        ScreenshotReviewRow(item: item, existing: onPickForTally == nil ? existingSubscription(for: item) : nil,
                            keptForLater: isKeptForLater(item), inOtherCharges: inOtherCharges,
                            isOn: selectedIDs.contains(item.id), rates: currencyManager.rates,
                            onToggle: { toggle(item.id) }, onEdit: { editing = $0 })
    }

    // MARK: - Actions

    @ViewBuilder
    private var actionButtons: some View {
        if let outcome {
            // Done is the main button, Pro the second: the end of an import pushed "Track all with Pro" as
            // the main action, where Find in Email makes Done the main one (the rating of 2026-11-23).
            VStack(spacing: 10) {
                Button {
                    if let onFinished { onFinished() } else { dismiss() }
                } label: {
                    Text("Done")
                }
                .buttonStyle(.ink)
                .accessibilityIdentifier("screenshotDoneButton")
                if !outcome.waiting.isEmpty, !payments.isUnlocked(.unlimitedSubscriptions) {
                    Button { paywallTrigger = .unlimitedSubscriptions } label: { Text("Track all with Pro") }
                        .buttonStyle(.ink(.quiet))
                }
            }
        } else {
            switch phase {
            case .ready:
                // The guide holds its own buttons. Past the free import: the way to Pro, and the way back.
                if !canScanScreenshot {
                    VStack(spacing: 10) {
                        unlockPro
                        wayBack
                    }
                }
            case .reading:
                EmptyView()
            case .review:
                let scanTitle = canBatchImport ? L10n.string("Read more screenshots") : L10n.string("Read another screenshot")
                VStack(spacing: 10) {
                    // With no row that looks like a subscription, the add button waits until a charge is ticked.
                    if !activeDetected.isEmpty, !likelyDetected.isEmpty || !chosenItems.isEmpty {
                        Button {
                            handleAddTapped()
                        } label: {
                            Text(verbatim: reviewPrimaryTitle)
                        }
                        .buttonStyle(.ink)
                        .disabled(chosenItems.isEmpty || isAdding)
                        .accessibilityIdentifier("confirmScreenshotImportButton")

                        if canScanScreenshot {
                            HStack(spacing: 10) {
                                PhotosPicker(selection: $pickerItems, maxSelectionCount: maxPhotos, matching: .images) {
                                    Text(verbatim: scanTitle)
                                }
                                .buttonStyle(.ink(.quiet))
                                .disabled(isAdding)
                                CameraIconButton(disabled: isAdding) { openCamera() }
                            }
                        } else {
                            readMoreWithPro(main: false)
                        }
                    } else if canScanScreenshot {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: maxPhotos, matching: .images) {
                            Text(verbatim: scanTitle)
                        }
                        .buttonStyle(.ink)
                        .disabled(isAdding)
                    } else {
                        readMoreWithPro(main: true)
                    }
                }
            case .nothingFound:
                VStack(spacing: 10) {
                    if canScanScreenshot {
                        PhotosPicker(selection: $pickerItems, maxSelectionCount: maxPhotos, matching: .images) {
                            Text("Try another screenshot")
                        }
                        .buttonStyle(.ink)
                        Button { openCamera() } label: {
                            Label("Take a photo", systemImage: "camera")
                        }
                        .buttonStyle(.ink(.quiet))
                        .accessibilityIdentifier("takePhotoButton")
                    } else {
                        unlockPro
                    }
                    wayBack
                }
            }
        }
    }

    /// Past the free import, the way to Pro.
    private var unlockPro: some View {
        Button { paywallTrigger = .batchScreenshotImport } label: { Text("Unlock with Pausely Pro") }
            .buttonStyle(.ink)
            .accessibilityIdentifier("unlockScreenshotProButton")
    }

    private func readMoreWithPro(main: Bool) -> some View {
        Button { paywallTrigger = .batchScreenshotImport } label: { Text("Read more with Pro") }
            .buttonStyle(.ink(main ? .main : .quiet))
            .disabled(isAdding)
            .accessibilityIdentifier("readMoreScreenshotsProButton")
    }

    /// Back to the slip in the first run; elsewhere, a subscription by hand.
    @ViewBuilder private var wayBack: some View {
        if onPickForTally != nil {
            Button { dismiss() } label: { Text("Back to list") }.buttonStyle(.ink(.quiet))
        } else {
            Button { showingManualAdd = true } label: { Text("Add your own") }.buttonStyle(.ink(.quiet))
        }
    }

    // MARK: - Helpers

    private func existingSubscription(for item: ScreenshotParser.DetectedItem) -> Subscription? {
        ScreenshotImportSupport.listed(item, in: store.subscriptions)
    }

    /// Kept for later from an earlier add: known already, so not chosen again (its price was overwritten by each
    /// import, the rating of 2026-11-23).
    private func isKeptForLater(_ item: ScreenshotParser.DetectedItem) -> Bool {
        TallyImporter.waitingLines().contains { ServiceName.same($0.name, item.name) }
    }

    private func toggle(_ id: String) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
            Feel.selection()
        } else {
            selectedIDs.insert(id)
            Feel.tick()
        }
    }

    /// The person's correction, made to the row it was opened on. A ticked row stays ticked under its new name; a row with
    /// no price is ticked only when the tap that opened the editor was a tick asked for (`ticks`).
    private func save(_ edit: ScreenshotRowEdit, for id: String, ticks: Bool) {
        guard let index = detected.firstIndex(where: { $0.id == id }) else { return }
        let before = detected[index]
        let after = edit.applied(to: before, among: detected, catalog: ScreenshotParser.serviceCatalog())
        detected[index] = after
        if selectedIDs.remove(before.id) != nil || (ticks && before.amount == nil && after.amount != nil) {
            selectedIDs.insert(after.id)
        }
    }

    /// Ticks the rows that start ticked (`ScreenshotImportSupport.startsTicked`), the one rule for scans and demos alike.
    private func tickWhatStartsTicked(_ items: [ScreenshotParser.DetectedItem]) {
        for item in items where ScreenshotImportSupport.startsTicked(
            item, existing: onPickForTally == nil ? existingSubscription(for: item) : nil, keptForLater: isKeptForLater(item)) {
            selectedIDs.insert(item.id)
        }
    }

    private var reviewPrimaryTitle: String {
        ScreenshotImportSupport.reviewPrimaryTitle(
            isAdding: isAdding, isForTally: onPickForTally != nil,
            chosen: chosenItems, existingFor: existingSubscription(for:)
        )
    }

    private func recordFreeImportUse() {
        guard !canBatchImport, !usedFreeImportInSession else { return }
        usedFreeImportInSession = true
        #if DEBUG
        if demoState != nil {
            demoFreeLimitReached = true
            return
        }
        #endif
        FreeTier.recordScreenshotImportUse()
        freeUsesCount = FreeTier.screenshotImportsUsed()
    }

    private func process(_ items: [PhotosPickerItem]) async {
        guard canScanScreenshot else {
            pickerItems = []
            paywallTrigger = .batchScreenshotImport
            return
        }
        phase = .reading(count: items.count)
        scanNote = nil
        unreadable = nil
        let batch = await ScreenshotBatchReader.read(items)
        if Task.isCancelled { return }
        pickerItems = []
        finishOCR(pages: batch.pages, attemptedCount: items.count, failedCount: batch.failed)
    }

    private func openCamera() {
        guard canScanScreenshot else {
            paywallTrigger = .batchScreenshotImport
            return
        }
        Task {
            switch await CameraAccess.request() {
            case .ready: showingCamera = true
            case .denied: cameraNotice = L10n.string("Camera access is off. Allow Pausely in Settings to take a photo.")
            case .unavailable: cameraNotice = L10n.string("Camera isn't available on this device.")
            }
        }
    }

    /// Step 1: Apple's list, by the one link Apple documents for it. The trip starts before the system answers, so a
    /// departure that comes first still counts; a link the system cannot open ends it, and the words under the button
    /// remain the way there.
    private func openAppleList() {
        guard let url = CancelHelp.applesSubscriptions else { return }
        trip.openedLink(at: Date())
        openURL(url) { accepted in
            if !accepted { trip.linkFailed() }
        }
    }

    private func choosePhotos(_ filter: PHPickerFilter) {
        guard canScanScreenshot else {
            paywallTrigger = .batchScreenshotImport
            return
        }
        pickerFilter = filter
        showingPhotoPicker = true
    }

    private func processCapturedPhoto(_ image: UIImage) async {
        guard canScanScreenshot else {
            paywallTrigger = .batchScreenshotImport
            return
        }
        phase = .reading(count: 1)
        scanNote = nil
        unreadable = nil
        do {
            let observations = try await ScreenshotOCR.recognizeText(in: image)
            if Task.isCancelled { return }
            finishOCR(pages: [observations], attemptedCount: 1, failedCount: 0)
        } catch {
            if Task.isCancelled { return }
            finishOCR(pages: [], attemptedCount: 1, failedCount: 1)
        }
    }

    private func finishOCR(pages: [[ScreenshotParser.TextObservation]], attemptedCount: Int, failedCount: Int) {
        let currency = currencyManager.selectedCurrency
        let parsed = ScreenshotParser.parse(pages: pages, defaultCurrency: currency, rates: currencyManager.rates)
        let failureNote = ScreenshotImportSupport.unreadableNote(failed: failedCount)

        if parsed.isEmpty {
            if detected.isEmpty {
                unreadable = ScreenshotImportSupport.unreadablePage(failed: failedCount, total: attemptedCount)
                scanNote = unreadable == nil ? failureNote : nil
                phase = .nothingFound
            } else {
                scanNote = failureNote ?? (attemptedCount == 1
                    ? L10n.string("No more subscriptions found in that screenshot.")
                    : L10n.string("No more subscriptions found in those screenshots."))
                phase = .review
            }
            return
        }

        // Reading is free: the free import is used only when something is added (`ScreenshotImportSupport.usesFreeImport`).
        // A row Apple's list shows without a price gets the usual one, when the price book has exactly one.
        let merged = ScreenshotImportSupport.merged(parsed, into: detected, currency: currency, region: PriceAdvice.deviceRegion,
                                                    rates: currencyManager.rates)
        let nothingNew = !detected.isEmpty && ScreenshotImportSupport.addsNothing(before: detected, after: merged.rows)
        detected = merged.rows
        tickWhatStartsTicked(merged.rows.filter { merged.added.contains($0.id) })
        scanNote = failureNote ?? (nothingNew ? ScreenshotImportSupport.nothingNewNote(images: attemptedCount) : nil)
        phase = .review
        Feel.landed()
    }

    private func handleAddTapped() {
        let lines = chosenLines
        guard !lines.isEmpty else { return }
        if let onPickForTally {
            // Every line sent lands on the slip: the import added something.
            recordFreeImportUse()
            Feel.landed()
            onPickForTally(lines)
            dismiss()
            return
        }
        let room = FreeTier.room(in: store.subscriptions)
        let newCount = lines.filter { line in !store.subscriptions.charging.contains { ServiceName.same($0.name, line.name) } }.count
        // Some held since Pro ended (FreePlanWatch): new ones wait too, as a swap deletes what it swaps out.
        if !payments.isUnlocked(.unlimitedSubscriptions), newCount > room, store.onHold.isEmpty {
            showingFreePicker = true
            return
        }
        Task { await commitImport(lines: lines, preferredNames: []) }
    }

    private var freePickerSheet: some View {
        FreeLimitPickerSheet(importing: chosenLines, listed: store.subscriptions, waiting: TallyImporter.waitingLines(),
                             displayCurrency: currencyManager.selectedCurrency, rates: currencyManager.rates,
                             onSaveSwap: { chosen in Task { await commitSwapImport(lines: chosenLines, chosenActiveNames: chosen) } },
                             onSaveAdd: { chosen in Task { await commitImport(lines: chosenLines, preferredNames: chosen) } },
                             onSeePro: { pendingPaywallFromPicker = true })
            // As Home and the list present it: on iPad a form sheet was shorter than seven rows and its two buttons.
            .presentationSizing(.page)
    }

    private func commitSwapImport(lines: [TallyLine], chosenActiveNames: Set<String>) async {
        // Pro came back, or some are held now: nothing is swapped out.
        guard !payments.isUnlocked(.unlimitedSubscriptions), store.onHold.isEmpty else { return await commitImport(lines: lines, preferredNames: []) }
        isAdding = true
        defer { isAdding = false }
        let beforeNames = Set(store.subscriptions.charging.map { $0.name.lowercased() })
        let initial = await TallyImporter.add(lines, into: store, payments: payments, updatePriceChanges: true)
        await TallyImporter.applyChoice(selectedNames: chosenActiveNames, into: store, payments: payments)
        let afterActive = store.subscriptions.charging
        let added = afterActive.filter { !beforeNames.contains($0.name.lowercased()) }.map(\.name)
        let waiting = TallyImporter.waitingLines().map(\.name)
        let result = TallyImporter.Outcome(added: added, waiting: waiting, alreadyListed: initial.alreadyListed,
                                           datesFilled: initial.datesFilled, pricesUpdated: initial.pricesUpdated)
        if ScreenshotImportSupport.usesFreeImport(result) { recordFreeImportUse() }
        ScreenshotImportOffer.recordUse(added: result.added.count)
        Feel.landed()
        withAnimation(Motion.unlessReduced(Motion.arrive)) {
            outcome = result
        }
    }

    private func commitImport(lines: [TallyLine], preferredNames: Set<String>) async {
        isAdding = true
        defer { isAdding = false }
        let result = await TallyImporter.add(lines, into: store, payments: payments,
                                             preferredNames: preferredNames, updatePriceChanges: true)
        if ScreenshotImportSupport.usesFreeImport(result) { recordFreeImportUse() }
        ScreenshotImportOffer.recordUse(added: result.added.count)
        Feel.landed()
        withAnimation(Motion.unlessReduced(Motion.arrive)) {
            outcome = result
        }
    }

    #if DEBUG
    /// Opens on a demo state, ticked by the same rule as a scan (`ScreenshotImportDemo` holds the rows).
    private func applyDemo(_ state: String) {
        let currency = currencyManager.selectedCurrency
        switch state {
        case "limit":
            demoFreeLimitReached = true
            phase = .ready
        case "results-limit":
            demoFreeLimitReached = true
            detected = ScreenshotImportDemo.results(currency: currency)
        case "reading":
            phase = .reading(count: 1)
        case "nothing", "unreadable":
            unreadable = state == "unreadable" ? ScreenshotImportSupport.unreadablePage(failed: 1, total: 1) : nil
            phase = .nothingFound
        case "results":
            detected = ScreenshotImportDemo.results(currency: currency)
        case "recurring":
            detected = ScreenshotImportDemo.recurring(currency: currency, rates: currencyManager.rates)
        case "apple", "apple-priced":
            detected = ScreenshotImportDemo.apple(priced: state == "apple-priced", currency: currency, rates: currencyManager.rates)
        case "bank", "bank-unreadable", "bank-listed", "bank-nothing-new", "bank-editing", "bank-edited", "bank-others":
            detected = ScreenshotImportDemo.bank(currency: currency, rates: currencyManager.rates)
            showsOtherCharges = state == "bank-others"
            if state == "bank-listed" { store.subscriptions = ScreenshotImportDemo.listed(matching: detected) }
            if state == "bank-unreadable" { scanNote = ScreenshotImportSupport.unreadableNote(failed: 1) }
            if state == "bank-nothing-new" { scanNote = ScreenshotImportSupport.nothingNewNote(images: 1) }
        case "others-only":
            // A feed in which no row looks like a subscription: the other charges, closed.
            detected = ScreenshotImportDemo.bank(currency: currency, rates: currencyManager.rates).filter { !ScreenshotImportSupport.isLikely($0) }
        default:
            break
        }
        guard !detected.isEmpty else { return }
        tickWhatStartsTicked(detected)
        phase = .review
        // The editor open on the gym's row, or the review once the gym's name and day were corrected.
        guard let row = detected.first(where: { $0.name == ScreenshotImportDemo.correctedRow }) else { return }
        if state == "bank-editing" { editing = ScreenshotRowEditing(item: row) }
        if state == "bank-edited" { save(ScreenshotImportDemo.correction(of: row), for: row.id, ticks: false) }
    }
    #endif
}
