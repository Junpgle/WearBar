import SwiftUI
import WebKit

/// Visible sheet hosting CDT-server's official `/turnstile?action=login` widget so the user
/// can complete human verification directly. Never automates or bypasses verification.
struct CDTTurnstileSheet: View {
    let baseURL: String
    let onToken: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Label("人机验证", systemImage: "checkmark.shield")
                    .font(.headline)
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(.borderless)
            }

            Text("请在下方完成 CDT-server 登录所需的人机验证，完成后会自动继续登录。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let url = turnstileURL {
                CDTTurnstileWebView(url: url) { token in
                    onToken(token)
                    dismiss()
                }
                .frame(minWidth: 340, minHeight: 140)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Text("CDT-server 地址无效")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(18)
        .frame(width: 400, height: 260)
    }

    private var turnstileURL: URL? {
        guard let base = CloudSyncClient.normalizeBaseURL(baseURL) else { return nil }
        var components = URLComponents(url: base.appendingPathComponent("turnstile"), resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "theme", value: colorScheme == .dark ? "dark" : "light"),
            URLQueryItem(name: "action", value: "login")
        ]
        return components?.url
    }
}

private struct CDTTurnstileWebView: NSViewRepresentable {
    let url: URL
    let onToken: (String) -> Void

    private static let channelName = "TurnstileChannel"

    func makeCoordinator() -> Coordinator {
        Coordinator(onToken: onToken)
    }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: Self.channelName)

        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.websiteDataStore = .default()

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onToken = onToken
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: channelName)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var onToken: (String) -> Void
        private var didDeliver = false

        init(onToken: @escaping (String) -> Void) {
            self.onToken = onToken
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard !didDeliver,
                  message.name == CDTTurnstileWebView.channelName,
                  let raw = message.body as? String,
                  let data = raw.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["type"] as? String) == "success",
                  let token = json["token"] as? String,
                  !token.isEmpty else {
                return
            }
            didDeliver = true
            DispatchQueue.main.async {
                self.onToken(token)
            }
        }
    }
}
