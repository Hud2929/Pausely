import AVFoundation
import PhotosUI
import SwiftUI
import UIKit

/// Camera sheet for taking a photo of a receipt, bill, or subscriptions screen on-device.
struct CameraCaptureView: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(onCapture: onCapture, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onCapture: (UIImage) -> Void
        let dismiss: DismissAction

        init(onCapture: @escaping (UIImage) -> Void, dismiss: DismissAction) {
            self.onCapture = onCapture
            self.dismiss = dismiss
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                onCapture(image)
            }
            dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            dismiss()
        }
    }
}

/// Checks camera availability and authorization before presenting `CameraCaptureView`.
enum CameraAccess {
    enum Outcome: Equatable {
        case ready
        case unavailable
        case denied
    }

    static var isAvailable: Bool {
        UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    static func request() async -> Outcome {
        guard isAvailable else { return .unavailable }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return .ready
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            return granted ? .ready : .denied
        case .denied, .restricted:
            return .denied
        @unknown default:
            return .denied
        }
    }
}

/// Compact camera icon button placed beside the secondary photo picker on review screens.
struct CameraIconButton: View {
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "camera")
                .font(.headline)
                .foregroundStyle(Color.gold)
                .frame(width: 54, height: 54)
                .background(Color.oliveShadow.opacity(0.45), in: RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous).stroke(Color.outline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityLabel(Text("Take a photo"))
        .accessibilityIdentifier("takePhotoButton")
    }
}

/// Reads a batch of picked photos in parallel (up to 3 concurrent Vision OCR jobs) while preserving page order.
enum ScreenshotBatchReader {
    static func read(_ items: [PhotosPickerItem]) async -> (pages: [[ScreenshotParser.TextObservation]], failed: Int) {
        var pagesByIndex: [Int: [ScreenshotParser.TextObservation]] = [:]
        var failedCount = 0
        let maxConcurrent = min(3, max(1, items.count))
        await withTaskGroup(of: (Int, Result<[ScreenshotParser.TextObservation], Error>).self) { group in
            var nextIndex = 0
            func enqueue() {
                guard nextIndex < items.count else { return }
                let idx = nextIndex
                let item = items[idx]
                nextIndex += 1
                group.addTask {
                    do {
                        try Task.checkCancellation()
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            return (idx, .failure(ScreenshotOCR.Failure.unreadableImage))
                        }
                        return (idx, .success(try await ScreenshotOCR.recognizeText(in: data)))
                    } catch {
                        return (idx, .failure(error))
                    }
                }
            }
            for _ in 0..<maxConcurrent { enqueue() }
            for await (idx, result) in group {
                switch result {
                case .success(let observations): pagesByIndex[idx] = observations
                case .failure(let error):
                    if !(error is CancellationError) { failedCount += 1 }
                }
                if !Task.isCancelled { enqueue() }
            }
        }
        return ((0..<items.count).compactMap { pagesByIndex[$0] }, failedCount)
    }
}
