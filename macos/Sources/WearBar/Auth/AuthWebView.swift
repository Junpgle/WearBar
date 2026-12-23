import SwiftUI
import WebKit

/// Native WKWebView container that lets the user sign in to Huawei Training Camp
/// manually and captures only the required auth headers from a successful 200
/// `activityRecord:query` request. Never auto-fills passwords or logs secrets.
public struct AuthWindowView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var statusMessage: String = "请在下方页面登录华为账号并打开训练记录列表，系统将自动捕获有效凭证。"
    @State private var reloadTrigger = UUID()
    @State private var targetURL: URL?

    public init(store: HealthStore, config: AppConfig) {
        self.store = store
        self.config = config
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                TextField("华为运动健康 / Training Camp 页面地址", text: $urlText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { navigateToInput() }

                Button("前往") {
                    navigateToInput()
                }
                .keyboardShortcut(.return, modifiers: [])

                Button {
                    reloadTrigger = UUID()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("刷新页面")

                Button("导入已有 Keychain") {
                    if store.importLegacyCredentials() {
                        statusMessage = "已从 HuaweiTrainingCampMCP 导入凭证，正在刷新数据…"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            dismiss()
                        }
                    } else {
                        statusMessage = "未找到可用的 HuaweiTrainingCampMCP 钥匙串凭证。"
                    }
                }
            }
            .padding(10)
            .background(Color(nsColor: .windowBackgroundColor))

            HStack(spacing: 6) {
                Image(systemName: "lock.shield")
                    .foregroundStyle(.secondary)
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            HTCAuthWebViewRepresentable(
                initialURL: targetURL,
                reloadTrigger: reloadTrigger,
                onCredentialsCaptured: { headers, pageURL in
                    let creds = HTCAuthCredentials(headers: headers, pageURL: pageURL)
                    do {
                        try store.saveCredentials(creds)
                        if let pageURL {
                            config.authStartURL = pageURL
                        }
                        statusMessage = "已安全保存凭证至 macOS 钥匙串，正在同步健康数据…"
                        Task {
                            await store.refreshAll(andSync: true)
                            dismiss()
                        }
                    } catch {
                        statusMessage = "保存凭证失败：\(error.localizedDescription)"
                    }
                }
            )
        }
        .frame(minWidth: 920, minHeight: 680)
        .onAppear {
            let saved = store.savedPageURL ?? config.authStartURL
            urlText = saved
            targetURL = URL(string: saved)
        }
    }

    private func navigateToInput() {
        var trimmed = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "https://" + trimmed
            urlText = trimmed
        }
        if let url = URL(string: trimmed) {
            config.authStartURL = trimmed
            targetURL = url
            reloadTrigger = UUID()
        }
    }
}

struct HTCAuthWebViewRepresentable: NSViewRepresentable {
    let initialURL: URL?
    let reloadTrigger: UUID
    let onCredentialsCaptured: (_ headers: [String: String], _ pageURL: String?) -> Void

    private static let messageHandlerName = "wearbarAuthCapture"
    private static let captureScriptSource = """
    (function() {
      if (window.__wearbarHooked) return;
      window.__wearbarHooked = true;
      const TARGET_HOST = "hihealthbase-drcn.things.dbankcloud.cn";
      const TARGET_PATH = "/healthrunninggroup/v1/activityRecord:query";
      const ALLOWED = new Set(["authorization", "x-client-id", "x-version"]);

      function isTarget(rawUrl) {
        try {
          const u = new URL(rawUrl, location.href);
          return u.protocol === "https:" && u.hostname === TARGET_HOST && u.pathname === TARGET_PATH;
        } catch (e) {
          return false;
        }
      }

      function normalizeHeaders(input) {
        const out = {};
        if (!input) return out;
        try {
          if (typeof Headers !== "undefined" && input instanceof Headers) {
            input.forEach((v, k) => {
              const lk = String(k).toLowerCase();
              if (ALLOWED.has(lk) && v) out[lk] = String(v);
            });
          } else if (Array.isArray(input)) {
            for (const pair of input) {
              if (pair && pair.length >= 2) {
                const lk = String(pair[0]).toLowerCase();
                if (ALLOWED.has(lk) && pair[1]) out[lk] = String(pair[1]);
              }
            }
          } else if (typeof input === "object") {
            for (const [k, v] of Object.entries(input)) {
              const lk = String(k).toLowerCase();
              if (ALLOWED.has(lk) && v) out[lk] = String(v);
            }
          }
        } catch (e) {}
        return out;
      }

      function reportIfComplete(hdrs) {
        if (hdrs["authorization"] && hdrs["x-client-id"]) {
          try {
            window.webkit.messageHandlers.wearbarAuthCapture.postMessage({
              headers: hdrs,
              pageURL: location.origin + location.pathname
            });
          } catch (e) {}
        }
      }

      const origFetch = window.fetch;
      if (origFetch) {
        window.fetch = async function(resource, init) {
          const rawUrl = typeof resource === "string" ? resource : (resource && resource.url) || "";
          let captured = {};
          if (isTarget(rawUrl)) {
            if (resource && resource.headers) Object.assign(captured, normalizeHeaders(resource.headers));
            if (init && init.headers) Object.assign(captured, normalizeHeaders(init.headers));
          }
          const resp = await origFetch.apply(this, arguments);
          if (resp && resp.status === 200 && isTarget(resp.url || rawUrl)) {
            reportIfComplete(captured);
          }
          return resp;
        };
      }

      const origOpen = XMLHttpRequest.prototype.open;
      const origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      const origSend = XMLHttpRequest.prototype.send;

      XMLHttpRequest.prototype.open = function(method, url) {
        this.__wbUrl = url;
        this.__wbHeaders = {};
        return origOpen.apply(this, arguments);
      };

      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        if (this.__wbHeaders && name) {
          const lk = String(name).toLowerCase();
          if (ALLOWED.has(lk) && value) this.__wbHeaders[lk] = String(value);
        }
        return origSetHeader.apply(this, arguments);
      };

      XMLHttpRequest.prototype.send = function() {
        const xhr = this;
        if (isTarget(xhr.__wbUrl || "")) {
          xhr.addEventListener("load", function() {
            if (xhr.status === 200) {
              reportIfComplete(xhr.__wbHeaders || {});
            }
          });
        }
        return origSend.apply(this, arguments);
      };
    })();
    """

    func makeCoordinator() -> Coordinator {
        Coordinator(onCredentialsCaptured: onCredentialsCaptured)
    }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: Self.messageHandlerName)
        let script = WKUserScript(
            source: Self.captureScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        controller.addUserScript(script)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.lastReloadTrigger = reloadTrigger
        if let initialURL {
            webView.load(URLRequest(url: initialURL))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onCredentialsCaptured = onCredentialsCaptured
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            if let initialURL {
                webView.load(URLRequest(url: initialURL))
            } else {
                webView.reload()
            }
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: messageHandlerName)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        var onCredentialsCaptured: (_ headers: [String: String], _ pageURL: String?) -> Void
        var lastReloadTrigger: UUID?
        private var didCapture = false

        init(onCredentialsCaptured: @escaping (_ headers: [String: String], _ pageURL: String?) -> Void) {
            self.onCredentialsCaptured = onCredentialsCaptured
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard !didCapture,
                  message.name == HTCAuthWebViewRepresentable.messageHandlerName,
                  let body = message.body as? [String: Any],
                  let rawHeaders = body["headers"] as? [String: String] else {
                return
            }

            var mapped: [String: String] = [:]
            if let auth = rawHeaders["authorization"], !auth.isEmpty {
                mapped["Authorization"] = auth
            }
            if let clientID = rawHeaders["x-client-id"], !clientID.isEmpty {
                mapped["x-client-id"] = clientID
            }
            if let version = rawHeaders["x-version"], !version.isEmpty {
                mapped["x-version"] = version
            }
            guard mapped["Authorization"] != nil, mapped["x-client-id"] != nil else {
                return
            }

            let pageURL = body["pageURL"] as? String
            didCapture = true

            // Collect persistent cookies for dbankcloud.cn asynchronously.
            WKWebsiteDataStore.default().httpCookieStore.getAllCookies { [weak self] cookies in
                let relevant = cookies.filter {
                    let domain = $0.domain.lowercased()
                    return domain.contains("dbankcloud.cn") || domain.contains("huawei.com")
                }
                if !relevant.isEmpty {
                    let cookieHeader = relevant
                        .map { "\($0.name)=\($0.value)" }
                        .joined(separator: "; ")
                    mapped["Cookie"] = cookieHeader
                }
                DispatchQueue.main.async {
                    self?.onCredentialsCaptured(mapped, pageURL)
                }
            }
        }
    }
}
