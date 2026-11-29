import UIKit
import WebKit
import XCTest

/// A screen drawn as a web page (local HTML, inline CSS and SVG, system fonts, nothing fetched), the size of an iPhone
/// screen (402 × 874 points), rendered by WebKit inside the hosted tests and snapshotted at the screen's scale (3x).
@MainActor
enum WebShot {
    static let size = CGSize(width: 402, height: 874)

    /// Waits for the page to finish loading.
    private final class Loading: NSObject, WKNavigationDelegate {
        var finished: CheckedContinuation<Void, Error>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished?.resume(); finished = nil }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finished?.resume(throwing: error); finished = nil }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            finished?.resume(throwing: error); finished = nil
        }
    }

    /// The page as a picture: drawn in the host app's window (WebKit draws only what is on screen), then taken away.
    static func picture(of html: String) async throws -> UIImage {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first,
                                   "the hosted tests have a window")
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: CGRect(origin: .zero, size: size), configuration: configuration)
        webView.isOpaque = true
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        window.addSubview(webView)
        defer { webView.removeFromSuperview() }
        let loading = Loading()
        webView.navigationDelegate = loading
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loading.finished = continuation
            webView.loadHTMLString(html, baseURL: nil)
        }
        // Fonts and layout settle, then one more frame.
        _ = try? await webView.evaluateJavaScript("document.fonts.status")
        try await Task.sleep(nanoseconds: 400_000_000)
        let snapshot = WKSnapshotConfiguration()
        snapshot.rect = CGRect(origin: .zero, size: size)
        snapshot.afterScreenUpdates = true
        return try await webView.takeSnapshot(configuration: snapshot)
    }

    /// The picture as PNG at its full pixel size, saved to `PAUSELY_WEB_SHOTS/<name>.png` when the run names a folder.
    static func png(of html: String, saveAs name: String) async throws -> Data {
        let image = try await picture(of: html)
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let data = try XCTUnwrap(UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }.pngData())
        if let folder = ProcessInfo.processInfo.environment["PAUSELY_WEB_SHOTS"] {
            try data.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
        return data
    }
}
