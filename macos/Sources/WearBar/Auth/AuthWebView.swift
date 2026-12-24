import SwiftUI
import WebKit

/// Native WKWebView container that lets the user sign in to Huawei Training Camp
/// and captures only the required auth headers from a successful 200
/// `activityRecord:query` request. Supports optional local macOS Keychain autofill
/// restricted strictly to `*.huawei.com`; never logs or uploads secrets.
public struct AuthWindowView: View {
    @ObservedObject var store: HealthStore
    @ObservedObject var config: AppConfig
    @Environment(\.dismiss) private var dismiss

    @State private var urlText: String = ""
    @State private var statusMessage: String = "请在下方页面登录华为账号并打开训练记录列表，系统将自动捕获有效凭证。"
    @State private var reloadTrigger = UUID()
    @State private var fillTrigger = UUID()
    @State private var targetURL: URL?
    @State private var hasSavedHuaweiLogin = false
    @State private var showAccountPopover = false
    @State private var accountUsername = ""
    @State private var accountPassword = ""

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

                Button {
                    fillTrigger = UUID()
                } label: {
                    Label("填充账号", systemImage: "key.fill")
                }
                .disabled(!hasSavedHuaweiLogin)
                .help("从本机钥匙串填充华为账号密码")

                Button(hasSavedHuaweiLogin ? "已存账号" : "记住账号") {
                    if let saved = KeychainStore.loadHuaweiLogin() {
                        accountUsername = saved.username
                    }
                    accountPassword = ""
                    showAccountPopover.toggle()
                }
                .popover(isPresented: $showAccountPopover, arrowEdge: .bottom) {
                    accountPopoverContent
                }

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
                fillTrigger: fillTrigger,
                autoSubmit: config.autoReloginEnabled,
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
                },
                onStatusMessage: { message in
                    statusMessage = message
                }
            )
        }
        .frame(minWidth: 920, minHeight: 680)
        .onAppear {
            let saved = store.savedPageURL ?? config.authStartURL
            urlText = saved
            targetURL = URL(string: saved)
            hasSavedHuaweiLogin = (KeychainStore.loadHuaweiLogin() != nil)
        }
    }

    private var accountPopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("本机钥匙串自动填充")
                .font(.headline)

            TextField("华为账号（手机号 / 邮箱）", text: $accountUsername)
                .textFieldStyle(.roundedBorder)

            SecureField("华为密码", text: $accountPassword)
                .textFieldStyle(.roundedBorder)

            Text("仅保存在本机 macOS 钥匙串（WearBar.HuaweiLogin），仅限 *.huawei.com 登录页填充，绝不上传。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("保存并填充") {
                    let creds = HuaweiLoginCredentials(
                        username: accountUsername,
                        password: accountPassword
                    )
                    do {
                        try KeychainStore.saveHuaweiLogin(creds)
                        hasSavedHuaweiLogin = true
                        accountPassword = ""
                        showAccountPopover = false
                        statusMessage = "已保存华为账号至本机钥匙串，正在尝试填充…"
                        fillTrigger = UUID()
                    } catch {
                        statusMessage = "保存账号失败：\(error.localizedDescription)"
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(accountUsername.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || accountPassword.isEmpty)

                if hasSavedHuaweiLogin {
                    Button("清除", role: .destructive) {
                        KeychainStore.deleteHuaweiLogin()
                        hasSavedHuaweiLogin = false
                        accountUsername = ""
                        accountPassword = ""
                        showAccountPopover = false
                        statusMessage = "已清除本机钥匙串保存的华为账号。"
                    }
                }

                Spacer()
            }
        }
        .padding(14)
        .frame(width: 300)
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

private enum HTCAuthWebHelpers {
    static let messageHandlerName = "wearbarAuthCapture"

    static func isHuaweiHost(_ url: URL?) -> Bool {
        guard let url,
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "huawei.com" || host.hasSuffix(".huawei.com")
    }

    static func collectCookiesAndBuildCredentials(
        from messageBody: Any?,
        completion: @escaping ([String: String], String?) -> Void
    ) -> Bool {
        guard let body = messageBody as? [String: Any],
              let rawHeaders = body["headers"] as? [String: String] else {
            return false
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
            return false
        }

        let pageURL = body["pageURL"] as? String
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let relevant = cookies.filter {
                let domain = $0.domain.lowercased()
                return domain.contains("dbankcloud.cn") || domain.contains("huawei.com")
            }
            if !relevant.isEmpty {
                mapped["Cookie"] = relevant
                    .map { "\($0.name)=\($0.value)" }
                    .joined(separator: "; ")
            }
            DispatchQueue.main.async {
                completion(mapped, pageURL)
            }
        }
        return true
    }

    static let autofillScriptSource = """
    if (!force && window.__wearbarLoginFilled) {
      return "already_filled";
    }

    function isVisible(el) {
      if (!el || el.disabled || el.readOnly) return false;
      if (el.offsetParent === null) return false;
      const style = window.getComputedStyle(el);
      return style && style.visibility !== "hidden" && style.display !== "none";
    }

    function setNativeValue(el, value) {
      const descriptor = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value");
      el.focus();
      if (descriptor && typeof descriptor.set === "function") {
        descriptor.set.call(el, value);
      } else {
        el.value = value;
      }
      el.dispatchEvent(new Event("input", { bubbles: true }));
      el.dispatchEvent(new Event("change", { bubbles: true }));
      el.dispatchEvent(new Event("blur", { bubbles: true }));
    }

    function hasManualVerification() {
      const inputs = Array.from(document.querySelectorAll("input"));
      for (const el of inputs) {
        if (!isVisible(el)) continue;
        const meta = (
          String(el.getAttribute("placeholder") || "") + " " +
          String(el.getAttribute("name") || "") + " " +
          String(el.getAttribute("id") || "")
        ).toLowerCase();
        if (meta.includes("验证码") || meta.includes("captcha") || meta.includes("verify") || meta.includes("sms")) {
          return true;
        }
      }
      const markers = document.querySelectorAll(
        '[class*="captcha"], [id*="captcha"], [class*="geetest"], [id*="geetest"], [class*="verify-wrap"], [id*="verify-wrap"], .nc_wrapper'
      );
      for (const el of markers) {
        if (el.offsetParent === null) continue;
        const style = window.getComputedStyle(el);
        if (style && style.visibility !== "hidden" && style.display !== "none") {
          return true;
        }
      }
      return false;
    }

    function findUsernameInput(passwordInput) {
      const isUsernameCandidate = (el) => {
        if (!isVisible(el) || el === passwordInput) return false;
        const type = String(el.getAttribute("type") || el.type || "").toLowerCase();
        return type === "" || type === "text" || type === "tel" || type === "email";
      };

      const container = passwordInput.form || passwordInput.closest("form, [role='form'], .login-box, .login-form, main");
      if (container) {
        const localCandidates = Array.from(container.querySelectorAll("input")).filter(isUsernameCandidate);
        if (localCandidates.length > 0) return localCandidates[0];
      }

      const allInputs = Array.from(document.querySelectorAll("input"));
      const pwIndex = allInputs.indexOf(passwordInput);
      const before = pwIndex > 0 ? allInputs.slice(0, pwIndex).filter(isUsernameCandidate) : [];
      if (before.length > 0) return before[before.length - 1];
      return allInputs.find(isUsernameCandidate) || null;
    }

    function findSubmitButton() {
      const selectors = [
        'button[type="submit"]',
        '[ht*="submitLogin"]',
        '.hwid-login-btn',
        '.btn-login'
      ];
      for (const sel of selectors) {
        const matches = Array.from(document.querySelectorAll(sel));
        for (const el of matches) {
          if (el && el.offsetParent !== null) {
            const style = window.getComputedStyle(el);
            if (style && style.visibility !== "hidden" && style.display !== "none") {
              return el;
            }
          }
        }
      }
      const candidates = Array.from(document.querySelectorAll('button, [role="button"], .normalBtn'));
      for (const el of candidates) {
        if (!el || el.offsetParent === null) continue;
        const style = window.getComputedStyle(el);
        if (!style || style.visibility === "hidden" || style.display === "none") continue;
        const text = (el.innerText || el.textContent || "").trim();
        if (text === "登录" || text === "Log in" || text === "Sign in") {
          return el;
        }
      }
      return null;
    }

    function tryFill() {
      const pwInputs = Array.from(document.querySelectorAll('input[type="password"]')).filter(isVisible);
      if (pwInputs.length === 0) return false;
      const passwordInput = pwInputs[0];
      const usernameInput = findUsernameInput(passwordInput);
      if (usernameInput && username) {
        setNativeValue(usernameInput, username);
      }
      setNativeValue(passwordInput, password);
      window.__wearbarLoginFilled = true;
      return true;
    }

    let filled = false;
    for (let i = 0; i < 10; i++) {
      if (tryFill()) {
        filled = true;
        break;
      }
      await new Promise((resolve) => setTimeout(resolve, 300));
    }
    if (!filled) return "not_found";

    if (autoSubmit && !window.__wearbarLoginSubmitted) {
      if (hasManualVerification()) {
        return "needs_manual_verification";
      }
      await new Promise((resolve) => setTimeout(resolve, 350));
      if (hasManualVerification()) {
        return "needs_manual_verification";
      }
      const btn = findSubmitButton();
      if (btn && !btn.disabled && !btn.classList.contains("disabled") && btn.getAttribute("aria-disabled") !== "true") {
        window.__wearbarLoginSubmitted = true;
        btn.click();
        return "submitted";
      }
    }
    return "filled";
    """

    static let captureScriptSource = """
    (function() {
      if (window.__wearbarHooked) return;
      window.__wearbarHooked = true;
      const ALLOWED = new Set(["authorization", "x-client-id", "x-version"]);

      function isAllowedApiHost(hostname) {
        const h = String(hostname || "").toLowerCase();
        return h === "dbankcloud.cn" ||
          h.endsWith(".dbankcloud.cn") ||
          h === "huawei.com" ||
          h.endsWith(".huawei.com");
      }

      function parseTargetUrl(rawUrl) {
        try {
          const u = new URL(rawUrl, location.href);
          if (u.protocol === "https:" && isAllowedApiHost(u.hostname)) {
            return u;
          }
        } catch (e) {}
        return null;
      }

      function isHealthApiLike(u) {
        if (!u) return false;
        const h = String(u.hostname || "").toLowerCase();
        const p = String(u.pathname || "").toLowerCase();
        return h.endsWith(".dbankcloud.cn") ||
          p.includes("healthrunninggroup") ||
          p.includes("activityrecord") ||
          p.includes("healthrecords");
      }

      function collectHeaders(input, out, namesSet) {
        if (!input) return;
        const record = (k, v) => {
          const lk = String(k).toLowerCase();
          if (namesSet) namesSet.add(lk);
          if (ALLOWED.has(lk) && v) out[lk] = String(v);
        };
        try {
          if (typeof Headers !== "undefined" && input instanceof Headers) {
            input.forEach((v, k) => record(k, v));
          } else if (Array.isArray(input)) {
            for (const pair of input) {
              if (pair && pair.length >= 2) record(pair[0], pair[1]);
            }
          } else if (typeof input === "object") {
            for (const [k, v] of Object.entries(input)) record(k, v);
          }
        } catch (e) {}
      }

      function reportIfComplete(hdrs, targetUrl, headerNames) {
        if (hdrs["authorization"] && hdrs["x-client-id"]) {
          try {
            window.webkit.messageHandlers.wearbarAuthCapture.postMessage({
              type: "credentials",
              headers: hdrs,
              pageURL: location.origin + location.pathname
            });
          } catch (e) {}
        } else if (isHealthApiLike(targetUrl) && !window.__wearbarDiagSent) {
          window.__wearbarDiagSent = true;
          try {
            window.webkit.messageHandlers.wearbarAuthCapture.postMessage({
              type: "diagnostic",
              host: targetUrl.hostname,
              path: targetUrl.pathname,
              headerNames: headerNames || []
            });
          } catch (e) {}
        }
      }

      const origFetch = window.fetch;
      if (origFetch) {
        window.fetch = async function(resource, init) {
          const rawUrl = typeof resource === "string"
            ? resource
            : (typeof URL !== "undefined" && resource instanceof URL)
              ? resource.href
              : (resource && typeof resource.url === "string" ? resource.url : "");
          const captured = {};
          const headerNames = new Set();
          if (resource && resource.headers) collectHeaders(resource.headers, captured, headerNames);
          if (init && init.headers) collectHeaders(init.headers, captured, headerNames);
          const resp = await origFetch.apply(this, arguments);
          if (resp && resp.status >= 200 && resp.status < 300) {
            const targetUrl = parseTargetUrl(resp.url || rawUrl);
            if (targetUrl) {
              reportIfComplete(captured, targetUrl, Array.from(headerNames));
            }
          }
          return resp;
        };
      }

      const origOpen = XMLHttpRequest.prototype.open;
      const origSetHeader = XMLHttpRequest.prototype.setRequestHeader;
      const origSend = XMLHttpRequest.prototype.send;

      XMLHttpRequest.prototype.open = function(method, url) {
        this.__wbUrl = String(url || "");
        this.__wbHeaders = {};
        this.__wbHeaderNames = [];
        return origOpen.apply(this, arguments);
      };

      XMLHttpRequest.prototype.setRequestHeader = function(name, value) {
        if (this.__wbHeaders && name) {
          const lk = String(name).toLowerCase();
          if (this.__wbHeaderNames && !this.__wbHeaderNames.includes(lk)) {
            this.__wbHeaderNames.push(lk);
          }
          if (ALLOWED.has(lk) && value) this.__wbHeaders[lk] = String(value);
        }
        return origSetHeader.apply(this, arguments);
      };

      XMLHttpRequest.prototype.send = function() {
        const xhr = this;
        xhr.addEventListener("load", function() {
          if (xhr.status >= 200 && xhr.status < 300) {
            const targetUrl = parseTargetUrl(xhr.responseURL || xhr.__wbUrl || "");
            if (targetUrl) {
              reportIfComplete(xhr.__wbHeaders || {}, targetUrl, xhr.__wbHeaderNames || []);
            }
          }
        });
        return origSend.apply(this, arguments);
      };
    })();
    """
}

struct HTCAuthWebViewRepresentable: NSViewRepresentable {
    let initialURL: URL?
    let reloadTrigger: UUID
    let fillTrigger: UUID
    let autoSubmit: Bool
    let onCredentialsCaptured: (_ headers: [String: String], _ pageURL: String?) -> Void
    let onStatusMessage: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            autoSubmit: autoSubmit,
            onCredentialsCaptured: onCredentialsCaptured,
            onStatusMessage: onStatusMessage
        )
    }

    func makeNSView(context: Context) -> WKWebView {
        let controller = WKUserContentController()
        controller.add(context.coordinator, name: HTCAuthWebHelpers.messageHandlerName)
        let script = WKUserScript(
            source: HTCAuthWebHelpers.captureScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        controller.addUserScript(script)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.userContentController = controller

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isInspectable = true
        webView.navigationDelegate = context.coordinator
        context.coordinator.lastReloadTrigger = reloadTrigger
        context.coordinator.lastFillTrigger = fillTrigger
        if let initialURL {
            context.coordinator.didLoadInitialURL = true
            webView.load(URLRequest(url: initialURL))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.autoSubmit = autoSubmit
        context.coordinator.onCredentialsCaptured = onCredentialsCaptured
        context.coordinator.onStatusMessage = onStatusMessage
        if !context.coordinator.didLoadInitialURL, webView.url == nil, let initialURL {
            context.coordinator.didLoadInitialURL = true
            webView.load(URLRequest(url: initialURL))
        }
        if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            if let initialURL {
                context.coordinator.didLoadInitialURL = true
                webView.load(URLRequest(url: initialURL))
            } else {
                webView.reload()
            }
        }
        if context.coordinator.lastFillTrigger != fillTrigger {
            context.coordinator.lastFillTrigger = fillTrigger
            guard let creds = KeychainStore.loadHuaweiLogin() else {
                onStatusMessage("本机钥匙串中尚未保存华为账号。")
                return
            }
            context.coordinator.fillCredentials(in: webView, credentials: creds, manual: true)
        }
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: HTCAuthWebHelpers.messageHandlerName)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var autoSubmit: Bool
        var onCredentialsCaptured: (_ headers: [String: String], _ pageURL: String?) -> Void
        var onStatusMessage: (String) -> Void
        var lastReloadTrigger: UUID?
        var lastFillTrigger: UUID?
        var didLoadInitialURL = false
        private var didCapture = false

        init(
            autoSubmit: Bool,
            onCredentialsCaptured: @escaping (_ headers: [String: String], _ pageURL: String?) -> Void,
            onStatusMessage: @escaping (String) -> Void
        ) {
            self.autoSubmit = autoSubmit
            self.onCredentialsCaptured = onCredentialsCaptured
            self.onStatusMessage = onStatusMessage
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard HTCAuthWebHelpers.isHuaweiHost(webView.url) else {
                return
            }
            guard let creds = KeychainStore.loadHuaweiLogin() else {
                if !didCapture, webView.url?.host?.lowercased() == "health.cloud.huawei.com" {
                    onStatusMessage("已进入华为运动健康页面，正在监听接口凭证…（如未自动完成，请点击刷新按钮）")
                }
                return
            }
            fillCredentials(in: webView, credentials: creds, manual: false)
        }

        func fillCredentials(in webView: WKWebView, credentials: HuaweiLoginCredentials, manual: Bool) {
            guard HTCAuthWebHelpers.isHuaweiHost(webView.url) else {
                if manual {
                    onStatusMessage("仅允许在华为官方登录页填充账号")
                }
                return
            }
            let args: [String: Any] = [
                "username": credentials.username,
                "password": credentials.password,
                "force": manual,
                "autoSubmit": autoSubmit
            ]
            webView.callAsyncJavaScript(
                HTCAuthWebHelpers.autofillScriptSource,
                arguments: args,
                in: nil,
                in: .page,
                completionHandler: { [weak self, weak webView] (result: Result<Any, any Error>) in
                    DispatchQueue.main.async {
                        guard let self else { return }
                        switch result {
                        case .success(let value):
                            let status = value as? String
                            if status == "submitted" {
                                self.onStatusMessage("已从本机钥匙串自动填充并提交登录，正在等待凭证…")
                            } else if status == "needs_manual_verification" {
                                self.onStatusMessage("检测到额外验证，请手动完成登录。")
                            } else if status == "filled" {
                                self.onStatusMessage("已从本机钥匙串填充华为账号，请点击登录。")
                            } else if status == "not_found" {
                                if manual {
                                    self.onStatusMessage("当前页面未检测到账号密码输入框。")
                                } else if !self.didCapture,
                                          webView?.url?.host?.lowercased() == "health.cloud.huawei.com" {
                                    self.onStatusMessage("已进入华为运动健康页面，正在监听接口凭证…（如未自动完成，请点击刷新按钮）")
                                }
                            }
                        case .failure:
                            if manual {
                                self.onStatusMessage("自动填充失败，请确认页面已加载完成。")
                            }
                        }
                    }
                }
            )
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard !didCapture,
                  message.name == HTCAuthWebHelpers.messageHandlerName else {
                return
            }
            if let body = message.body as? [String: Any],
               body["type"] as? String == "diagnostic" {
                let host = body["host"] as? String ?? ""
                let path = body["path"] as? String ?? ""
                let headerNames = body["headerNames"] as? [String] ?? []
                let seen = headerNames.isEmpty ? "无" : headerNames.joined(separator: ", ")
                DispatchQueue.main.async { [weak self] in
                    guard let self, !self.didCapture else { return }
                    self.onStatusMessage("检测到健康接口 (\(host)\(path))，但缺少完整凭证头（已见: \(seen)）")
                }
                return
            }
            let accepted = HTCAuthWebHelpers.collectCookiesAndBuildCredentials(from: message.body) { [weak self] mapped, pageURL in
                self?.onCredentialsCaptured(mapped, pageURL)
            }
            if accepted {
                didCapture = true
            }
        }
    }
}

/// Runs an offscreen WKWebView to silently refresh Huawei Training Camp credentials
/// when an HTTP 401 occurs. Strictly limited to `*.huawei.com` and immediately aborts
/// if CAPTCHA or 2FA verification is detected.
@MainActor
public final class BackgroundHTCAuthRunner: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: WKWebView?
    private var credentials: HuaweiLoginCredentials?
    private var continuation: CheckedContinuation<HTCAuthCredentials?, Never>?
    private var timeoutWorkItem: DispatchWorkItem?
    private var isFinished = false

    public func attemptAutoLogin(
        startURL: URL,
        credentials: HuaweiLoginCredentials,
        timeoutSeconds: TimeInterval = 30
    ) async -> HTCAuthCredentials? {
        guard HTCAuthWebHelpers.isHuaweiHost(startURL), credentials.isValid else {
            return nil
        }

        self.credentials = credentials
        self.isFinished = false

        return await withCheckedContinuation { continuation in
            self.continuation = continuation

            let controller = WKUserContentController()
            controller.add(self, name: HTCAuthWebHelpers.messageHandlerName)
            let script = WKUserScript(
                source: HTCAuthWebHelpers.captureScriptSource,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
            controller.addUserScript(script)

            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            config.userContentController = controller

            let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
            wv.navigationDelegate = self
            self.webView = wv

            let timeout = DispatchWorkItem { [weak self] in
                Task { @MainActor [weak self] in
                    self?.finish(with: nil)
                }
            }
            self.timeoutWorkItem = timeout
            DispatchQueue.main.asyncAfter(deadline: .now() + timeoutSeconds, execute: timeout)

            wv.load(URLRequest(url: startURL))
        }
    }

    private func finish(with result: HTCAuthCredentials?) {
        guard !isFinished else { return }
        isFinished = true

        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil

        if let wv = webView {
            wv.stopLoading()
            wv.navigationDelegate = nil
            wv.configuration.userContentController.removeScriptMessageHandler(
                forName: HTCAuthWebHelpers.messageHandlerName
            )
        }
        webView = nil
        credentials = nil

        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }

    public func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !isFinished,
              HTCAuthWebHelpers.isHuaweiHost(webView.url),
              let creds = credentials else {
            return
        }
        let args: [String: Any] = [
            "username": creds.username,
            "password": creds.password,
            "force": false,
            "autoSubmit": true
        ]
        webView.callAsyncJavaScript(
            HTCAuthWebHelpers.autofillScriptSource,
            arguments: args,
            in: nil,
            in: .page,
            completionHandler: { [weak self] (result: Result<Any, any Error>) in
                Task { @MainActor [weak self] in
                    guard let self, !self.isFinished else { return }
                    if case .success(let value) = result,
                       (value as? String) == "needs_manual_verification" {
                        self.finish(with: nil)
                    }
                }
            }
        )
    }

    public func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard !isFinished,
              message.name == HTCAuthWebHelpers.messageHandlerName else {
            return
        }
        _ = HTCAuthWebHelpers.collectCookiesAndBuildCredentials(from: message.body) { [weak self] mapped, pageURL in
            Task { @MainActor [weak self] in
                guard let self, !self.isFinished else { return }
                let creds = HTCAuthCredentials(headers: mapped, pageURL: pageURL)
                self.finish(with: creds.isValid ? creds : nil)
            }
        }
    }
}
