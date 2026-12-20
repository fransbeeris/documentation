import SwiftUI
import UIKit
import WebKit

struct MessageView: View {
    let summary: MessageSummary
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var isMoving = false
    @State private var content: MessageBody?
    @State private var loadError: String?
    @State private var replyDraft: Draft?

    var body: some View {
        Group {
            if let content {
                if let plain = content.plain, !plain.trimmed.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            header
                            Divider()
                            Text(plain)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding()
                    }
                } else if let html = content.html {
                    VStack(alignment: .leading, spacing: 0) {
                        header.padding()
                        Divider()
                        HTMLView(html: html)
                    }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            header
                            Divider()
                            Text("(This message has no text content.)").foregroundStyle(.secondary)
                        }
                        .padding()
                    }
                }
            } else if let loadError {
                ContentUnavailableView("Couldn't Load Message", systemImage: "exclamationmark.triangle",
                                       description: Text(loadError))
            } else {
                ProgressView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .bottomBar) {
                if summary.mailbox != store.trashFolder?.path {
                    Button {
                        Task {
                            isMoving = true
                            if await store.moveToTrash(summary) { dismiss() }
                            isMoving = false
                        }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .disabled(isMoving)
                    .accessibilityLabel("Move to Trash")
                }
                Spacer()
                Button {
                    replyDraft = Draft.reply(to: summary, quoting: content?.quotable)
                } label: {
                    Image(systemName: "arrowshape.turn.up.left")
                }
                .accessibilityLabel("Reply")
            }
        }
        .sheet(item: $replyDraft) { draft in
            ComposeView(draft: draft)
        }
        .task {
            do {
                content = try await store.loadBody(for: summary)
            } catch {
                loadError = error.localizedDescription
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(summary.subject).font(.title3.bold())
            Text(summary.senderName).font(.headline)
            if summary.senderName != summary.senderAddress {
                Text(summary.senderAddress).font(.caption).foregroundStyle(.secondary)
            }
            if !summary.to.isEmpty {
                Text("To: \(summary.to)").font(.caption).foregroundStyle(.secondary)
            }
            if let date = summary.date {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Shows HTML-only mail. JavaScript is off; tapped links open in Safari.
struct HTMLView: UIViewRepresentable {
    let html: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        let viewport = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">"
        webView.loadHTMLString(viewport + html, baseURL: nil)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            if navigationAction.navigationType == .linkActivated, let url = navigationAction.request.url {
                _ = await UIApplication.shared.open(url)
                return .cancel
            }
            return .allow
        }
    }
}
