import AppKit
import SwiftUI
import WebKit

struct MarkdownPreviewView: NSViewRepresentable {
    @ObservedObject var note: NoteModel

    func makeCoordinator() -> Coordinator { Coordinator(note: note) }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(context.coordinator, forURLScheme: "qtype-preview")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        guard let scriptURL = Bundle.main.url(forResource: "MarkdownPreview", withExtension: "js"),
              let script = try? String(contentsOf: scriptURL, encoding: .utf8), !script.isEmpty else {
            note.previewError = "Preview code is missing. Edit is still available. Rebuild QType."
            return view
        }
        context.coordinator.html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: qtype-preview:">
        <style>
        :root { color-scheme: light dark; font: 16px -apple-system, BlinkMacSystemFont, sans-serif; }
        body { margin: 0; padding: 12px; color: CanvasText; background: Canvas; line-height: 1.5; overflow-wrap: anywhere; }
        h1,h2,h3,h4,h5,h6 { line-height: 1.25; }
        pre,code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
        pre { overflow-x: auto; padding: 12px; background: color-mix(in srgb, CanvasText 7%, Canvas); border-radius: 6px; }
        code { background: color-mix(in srgb, CanvasText 7%, Canvas); }
        table { border-collapse: collapse; display: block; overflow-x: auto; }
        th,td { border: 1px solid color-mix(in srgb, CanvasText 25%, Canvas); padding: 5px 9px; }
        blockquote { border-left: 3px solid color-mix(in srgb, CanvasText 35%, Canvas); margin-left: 0; padding-left: 12px; }
        img { max-width: 100%; height: auto; }
        a { color: LinkText; }
        </style><script>\(script)</script></head><body><main id="content"></main></body></html>
        """
        context.coordinator.source = note.text
        view.load(URLRequest(url: Coordinator.pageURL))
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let folder = note.fileURL.deletingLastPathComponent()
        if context.coordinator.folderURL != folder {
            context.coordinator.folderURL = folder
            context.coordinator.source = note.text
            context.coordinator.ready = false
            view.load(URLRequest(url: Coordinator.pageURL))
            return
        }
        guard context.coordinator.source != note.text else { return }
        context.coordinator.source = note.text
        context.coordinator.render(in: view)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKURLSchemeHandler {
        static let pageURL = URL(string: "qtype-preview://note/index.html")!
        weak var note: NoteModel?
        var source = ""
        var html = ""
        var folderURL: URL
        var ready = false

        init(note: NoteModel) {
            self.note = note
            folderURL = note.fileURL.deletingLastPathComponent()
        }

        func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
            guard let url = task.request.url, url.scheme == "qtype-preview", url.host == "note" else {
                task.didFailWithError(URLError(.badURL))
                return
            }
            if url.path == "/index.html" {
                let data = Data(html.utf8)
                send(data, mime: "text/html", to: task, url: url)
                return
            }
            let relative = String(url.path.dropFirst())
            let candidate = NotePath.canonical(folderURL.appendingPathComponent(relative))
            let root = NotePath.canonical(folderURL).path + "/"
            let mime: String
            switch candidate.pathExtension.lowercased() {
            case "png": mime = "image/png"
            case "jpg", "jpeg": mime = "image/jpeg"
            case "gif": mime = "image/gif"
            case "webp": mime = "image/webp"
            case "svg": mime = "image/svg+xml"
            case "bmp": mime = "image/bmp"
            default:
                task.didFailWithError(URLError(.unsupportedURL))
                return
            }
            guard candidate.path.hasPrefix(root), let data = try? Data(contentsOf: candidate) else {
                note?.previewError = "A local image could not load. Check its path in Edit."
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            send(data, mime: mime, to: task, url: url)
        }

        func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}

        private func send(_ data: Data, mime: String, to task: any WKURLSchemeTask, url: URL) {
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count,
                                        textEncodingName: mime == "text/html" ? "utf-8" : nil))
            task.didReceive(data)
            task.didFinish()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            render(in: webView)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            note?.previewError = "Preview could not open: \(error.localizedDescription)"
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            note?.previewError = "Preview could not open: \(error.localizedDescription)"
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            note?.previewError = "Preview stopped. Select Edit, then Preview to try again."
        }

        func render(in webView: WKWebView) {
            guard ready, let data = try? JSONEncoder().encode(source),
                  let argument = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("document.getElementById('content').innerHTML = window.renderMarkdown(\(argument));") { [weak self] _, error in
                if let error { self?.note?.previewError = "Preview could not render: \(error.localizedDescription)" }
                else { self?.note?.previewError = nil }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url {
                if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { NSWorkspace.shared.open(url) }
                decisionHandler(.cancel)
            } else {
                decisionHandler(.allow)
            }
        }
    }
}
