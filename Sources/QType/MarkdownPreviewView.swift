import AppKit
import SwiftUI
import WebKit

struct MarkdownPreviewView: NSViewRepresentable {
    @ObservedObject var note: NoteModel

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        let script = (Bundle.main.url(forResource: "MarkdownPreview", withExtension: "js")
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? ""
        let html = """
        <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: file:">
        <style>
        :root { color-scheme: light dark; font: 16px -apple-system, BlinkMacSystemFont, sans-serif; }
        body { margin: 0; padding: 12px; color: CanvasText; background: Canvas; line-height: 1.5; overflow-wrap: anywhere; }
        h1,h2,h3,h4,h5,h6 { line-height: 1.25; }
        pre,code { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; }
        pre { overflow-x: auto; padding: 12px; background: color-mix(in srgb, CanvasText 7%, Canvas); border-radius: 6px; }
        code { background: color-mix(in srgb, CanvasText 7%, Canvas); }
        pre code { background: none; }
        table { border-collapse: collapse; display: block; overflow-x: auto; }
        th,td { border: 1px solid color-mix(in srgb, CanvasText 25%, Canvas); padding: 5px 9px; }
        blockquote { border-left: 3px solid color-mix(in srgb, CanvasText 35%, Canvas); margin-left: 0; padding-left: 12px; }
        img { max-width: 100%; height: auto; }
        a { color: LinkText; }
        </style><script>\(script)</script></head><body><main id="content"></main></body></html>
        """
        context.coordinator.source = note.text
        context.coordinator.baseURL = note.fileURL.deletingLastPathComponent()
        context.coordinator.html = html
        view.loadHTMLString(html, baseURL: context.coordinator.baseURL)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        let baseURL = note.fileURL.deletingLastPathComponent()
        if context.coordinator.baseURL != baseURL {
            context.coordinator.baseURL = baseURL
            context.coordinator.source = note.text
            context.coordinator.ready = false
            view.loadHTMLString(context.coordinator.html, baseURL: baseURL)
            return
        }
        guard context.coordinator.source != note.text else { return }
        context.coordinator.source = note.text
        context.coordinator.render(in: view)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var source = ""
        var html = ""
        var baseURL: URL?
        var ready = false

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            ready = true
            render(in: webView)
        }

        func render(in webView: WKWebView) {
            guard ready, let data = try? JSONEncoder().encode(source),
                  let argument = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("document.getElementById('content').innerHTML = window.renderMarkdown(\(argument));")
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
