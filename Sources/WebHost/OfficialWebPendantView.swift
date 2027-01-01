import SwiftUI
import WebKit
import UIKit

/// Hosts the official Android AuboStudio (`web/dist`) frontend inside iOS `WKWebView`,
/// providing 1:1 identical official icons, layout, features, native iOS `auboJsBridge`
/// (LAN scanner, QR scanner, clipboard, TTS, file sharing, network monitor), and direct
/// LAN WebSocket (`ws://<ip>:9012` JSON-RPC + `ws://<ip>:9013` RTDE) real robot control.
struct OfficialWebPendantView: View {
    let onSwitchToOfflineSimulator: () -> Void

    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var hostController = WebPendantHostController()
    @StateObject private var lanScanner = LanRobotScanner()
    @State private var showToolsMenu: Bool = false
    @State private var showLanScannerSheet: Bool = false
    @State private var showQRScannerSheet: Bool = false
    @State private var pendingQRCallback: ((String) -> Void)?
    @AppStorage("aubo_official_web_zoom_scale") private var storedZoomScale: Double = UIDevice.current.userInterfaceIdiom == .pad ? 1.0 : 0.78

    private var zoomScale: CGFloat {
        CGFloat(storedZoomScale)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            AuboTheme.canvasBackground.ignoresSafeArea()

            if let url = hostController.loadedURL {
                OfficialWKWebViewRepresentable(
                    url: url,
                    zoomScale: zoomScale,
                    reloadTrigger: hostController.reloadCounter,
                    bridge: hostController.bridge,
                    pendingIPToFill: $hostController.pendingIPToFill
                )
                .ignoresSafeArea(edges: [.bottom])
            } else if let err = hostController.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(AuboTheme.brandOrange)
                    Text("官方前端资源未加载")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(AuboTheme.textPrimary)
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundColor(AuboTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    HStack(spacing: 10) {
                        Button("重试加载") {
                            hostController.startServer()
                        }
                        .buttonStyle(AuboSecondaryButtonStyle())
                        Button("进入离线 6 轴模拟器") {
                            onSwitchToOfflineSimulator()
                        }
                        .buttonStyle(AuboPrimaryCapsuleButtonStyle())
                    }
                }
                .padding(20)
                .auboCard(padding: 20)
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(AuboTheme.brandOrange)
                        .scaleEffect(1.2)
                    Text("正在启动 AUBO Studio 官方界面...")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AuboTheme.textPrimary)
                }
            }

            // Compact unobtrusive corner helper pill for LAN scan, iPhone zoom fit, reload, and offline simulator toggle
            floatingHelperOverlay
                .padding(.trailing, 10)
                .padding(.bottom, 8)
        }
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            wireBridgeCallbacks()
            hostController.startServer()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                UIApplication.shared.isIdleTimerDisabled = true
                hostController.ensureRunning()
            } else {
                // Safety: immediately release any held web jog buttons on phone call / swipe home / lock
                UIApplication.shared.isIdleTimerDisabled = false
                hostController.forceReleaseWebJogButtons()
            }
        }
        .sheet(isPresented: $showLanScannerSheet) {
            LanRobotScannerSheet(
                scanner: lanScanner,
                onSelectIP: { ip in
                    SavedControllerStore.shared.recordConnection(ip: ip, port: 9012, systemType: .arcs)
                    hostController.pendingIPToFill = ip
                },
                onScanQR: {
                    showLanScannerSheet = false
                    pendingQRCallback = { code in
                        if let extractedIP = Self.extractIP(from: code) {
                            hostController.pendingIPToFill = extractedIP
                        }
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        showQRScannerSheet = true
                    }
                }
            )
        }
        .sheet(isPresented: $showQRScannerSheet) {
            QRScannerSheet { scannedCode in
                if let cb = pendingQRCallback {
                    pendingQRCallback = nil
                    cb(scannedCode)
                } else if let extractedIP = Self.extractIP(from: scannedCode) {
                    hostController.pendingIPToFill = extractedIP
                }
            }
        }
    }

    private func wireBridgeCallbacks() {
        hostController.bridge.onOpenLanScanner = {
            showLanScannerSheet = true
        }
        hostController.bridge.onOpenQRScanner = { completion in
            pendingQRCallback = completion
            showQRScannerSheet = true
        }
        hostController.bridge.onReloadRequested = {
            hostController.reloadCounter += 1
        }
    }

    private static func extractIP(from text: String) -> String? {
        let pattern = #"(\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3})"#
        if let range = text.range(of: pattern, options: .regularExpression) {
            return String(text[range])
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var floatingHelperOverlay: some View {
        HStack(spacing: 6) {
            if showToolsMenu {
                HStack(spacing: 5) {
                    Button {
                        showToolsMenu = false
                        showLanScannerSheet = true
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "dot.radiowaves.left.and.right")
                                .font(.system(size: 10, weight: .bold))
                            Text("扫描控制柜")
                                .font(.system(size: 10, weight: .bold))
                        }
                        .foregroundColor(AuboTheme.brandOrange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(AuboTheme.softOrangeBg)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(AuboTheme.brandOrange.opacity(0.6), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    ForEach([0.65, 0.78, 0.90, 1.0] as [Double], id: \.self) { scale in
                        Button("\(Int(scale * 100))%") {
                            storedZoomScale = scale
                        }
                        .font(.system(size: 10, weight: abs(storedZoomScale - scale) < 0.01 ? .bold : .medium))
                        .foregroundColor(abs(storedZoomScale - scale) < 0.01 ? .white : AuboTheme.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .background(abs(storedZoomScale - scale) < 0.01 ? AuboTheme.brandOrange : AuboTheme.canvasBackground)
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }

                    Button {
                        hostController.reloadCounter += 1
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(AuboTheme.brandOrange)
                            .padding(5)
                            .background(AuboTheme.softOrangeBg)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Button("离线仿真") {
                        showToolsMenu = false
                        onSwitchToOfflineSimulator()
                    }
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AuboTheme.brandOrange)
                    .clipShape(Capsule())
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.white.opacity(0.95))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.16), radius: 6, x: 0, y: 2)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }

            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showToolsMenu.toggle()
                }
            } label: {
                Image(systemName: showToolsMenu ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(AuboTheme.brandOrange.opacity(showToolsMenu ? 0.95 : 0.72))
                    .clipShape(Circle())
                    .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("显示或隐藏控制柜扫描、缩放与离线仿真切换菜单")
        }
    }
}

@MainActor
final class WebPendantHostController: ObservableObject {
    @Published var loadedURL: URL?
    @Published var errorMessage: String?
    @Published var reloadCounter: Int = 0
    @Published var pendingIPToFill: String?

    let bridge = AuboIOSBridge()
    private var server: LocalWebServer?

    static var bundledWebDistURL: URL? {
        guard let resourceURL = Bundle.main.resourceURL else { return nil }
        let distURL = resourceURL.appendingPathComponent("web/dist", isDirectory: true)
        let indexURL = distURL.appendingPathComponent("index.html")
        return FileManager.default.fileExists(atPath: indexURL.path) ? distURL : nil
    }

    func startServer() {
        guard let distURL = Self.bundledWebDistURL else {
            errorMessage = "未在应用包内找到官方 web/dist 资源目录。您可以直接切换到内置离线 6 轴模拟器使用。"
            return
        }
        errorMessage = nil
        let webServer = LocalWebServer(rootDirectory: distURL, preferredPort: 18080)
        self.server = webServer
        webServer.start { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch result {
                case .success(let baseURL):
                    self.loadedURL = Self.buildLaunchURL(baseURL: baseURL)
                case .failure(let error):
                    self.errorMessage = "本地服务启动失败: \(error.localizedDescription)"
                }
            }
        }
    }

    func ensureRunning() {
        guard server != nil else {
            startServer()
            return
        }
        if server?.isRunning == false {
            startServer()
        }
    }

    /// Dispatches synthetic pointer/touch/mouse release events inside the WebView
    /// when iOS moves the app inactive/backgrounded so a held jog button stops immediately.
    func forceReleaseWebJogButtons() {
        let releaseJS = """
        (function() {
          try {
            var targets = [document.activeElement, document, window];
            ['touchend', 'touchcancel', 'pointerup', 'pointercancel', 'mouseup'].forEach(function(type) {
              targets.forEach(function(t) {
                if (t && typeof t.dispatchEvent === 'function') {
                  t.dispatchEvent(new Event(type, { bubbles: true, cancelable: true }));
                }
              });
            });
            window.dispatchEvent(new Event('blur'));
          } catch (e) {}
        })();
        """
        bridge.webView?.evaluateJavaScript(releaseJS, completionHandler: nil)
    }

    private static func buildLaunchURL(baseURL: URL) -> URL {
        // Configure official web frontend for pure JS SDK (direct WebSocket ws://<ip>:9012 & 9013)
        // with in-app IP input dialog and official orange theme.
        let configJSON = #"{"sdkType":"jsSdk","showIpDialog":["input","list"],"htmlSource":"webview","backendFailedDialogMode":"onlyH5","oem":{"isOemEnabled":false,"theme":"orangeTheme","language":"zh_CN"}}"#
        let encoded = configJSON.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        return URL(string: "\(baseURL.absoluteString)index.html?webConfig=\(encoded)") ?? baseURL
    }
}

private struct OfficialWKWebViewRepresentable: UIViewRepresentable {
    let url: URL
    let zoomScale: CGFloat
    let reloadTrigger: Int
    let bridge: AuboIOSBridge
    @Binding var pendingIPToFill: String?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        // Inject native iOS `window.auboJsBridge` at document start
        let bridgeScript = WKUserScript(
            source: AuboIOSBridge.bootstrapScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true
        )
        config.userContentController.addUserScript(bridgeScript)
        config.userContentController.add(bridge, name: AuboIOSBridge.handlerName)

        // Prevent iOS long-press text selection / callout menu from interrupting hold-to-jog buttons
        let touchFixJS = """
        (function() {
          var style = document.createElement('style');
          style.textContent = '* { -webkit-touch-callout: none !important; -webkit-user-select: none; } input, textarea, [contenteditable="true"] { -webkit-user-select: text !important; user-select: text !important; }';
          document.head.appendChild(style);
        })();
        """
        let script = WKUserScript(source: touchFixJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        config.userContentController.addUserScript(script)

        let webView = WKWebView(frame: .zero, configuration: config)
        bridge.webView = webView
        webView.uiDelegate = context.coordinator
        webView.navigationDelegate = context.coordinator
        webView.scrollView.bounces = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.isOpaque = true
        webView.backgroundColor = UIColor(red: 0.96, green: 0.96, blue: 0.96, alpha: 1.0)
        webView.pageZoom = zoomScale

        context.coordinator.lastLoadedURL = url
        context.coordinator.lastReloadTrigger = reloadTrigger
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if abs(webView.pageZoom - zoomScale) > 0.005 {
            webView.pageZoom = zoomScale
        }
        if context.coordinator.lastLoadedURL != url {
            context.coordinator.lastLoadedURL = url
            webView.load(URLRequest(url: url))
        } else if context.coordinator.lastReloadTrigger != reloadTrigger {
            context.coordinator.lastReloadTrigger = reloadTrigger
            webView.reload()
        }
        if let ip = pendingIPToFill {
            injectIPIntoWebView(ip: ip, webView: webView)
            DispatchQueue.main.async {
                pendingIPToFill = nil
            }
        }
    }

    private func injectIPIntoWebView(ip: String, webView: WKWebView) {
        guard let literalData = try? JSONSerialization.data(withJSONObject: [ip]),
              let literalArray = String(data: literalData, encoding: .utf8) else { return }
        let js = """
        (function() {
          var ip = \(literalArray)[0];
          try { localStorage.setItem('lastConnectIp', ip); } catch (e) {}
          var inputs = document.querySelectorAll('input[type="text"], input:not([type])');
          for (var i = 0; i < inputs.length; i++) {
            var el = inputs[i];
            if (el.offsetParent !== null) {
              var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value').set;
              setter.call(el, ip);
              el.dispatchEvent(new Event('input', { bubbles: true }));
              el.dispatchEvent(new Event('change', { bubbles: true }));
              el.focus();
              break;
            }
          }
        })();
        """
        webView.evaluateJavaScript(js, completionHandler: nil)
    }

    final class Coordinator: NSObject, WKUIDelegate, WKNavigationDelegate {
        var lastLoadedURL: URL?
        var lastReloadTrigger: Int = 0

        func webView(
            _ webView: WKWebView,
            runJavaScriptAlertPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping () -> Void
        ) {
            presentAlert(title: "AUBO Studio", message: message) { alert in
                alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler() })
            } fallback: {
                completionHandler()
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptConfirmPanelWithMessage message: String,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (Bool) -> Void
        ) {
            presentAlert(title: "AUBO Studio", message: message) { alert in
                alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
                alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in completionHandler(true) })
            } fallback: {
                completionHandler(false)
            }
        }

        func webView(
            _ webView: WKWebView,
            runJavaScriptTextInputPanelWithPrompt prompt: String,
            defaultText: String?,
            initiatedByFrame frame: WKFrameInfo,
            completionHandler: @escaping (String?) -> Void
        ) {
            presentAlert(title: "AUBO Studio", message: prompt) { alert in
                alert.addTextField { tf in tf.text = defaultText }
                alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(nil) })
                alert.addAction(UIAlertAction(title: "确定", style: .default) { _ in
                    completionHandler(alert.textFields?.first?.text)
                })
            } fallback: {
                completionHandler(nil)
            }
        }

        private func presentAlert(
            title: String,
            message: String,
            configure: (UIAlertController) -> Void,
            fallback: () -> Void
        ) {
            let windowScene = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first(where: { $0.activationState == .foregroundActive })
                ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            guard let rootVC = windowScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
                fallback()
                return
            }
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            configure(alert)
            topVC.present(alert, animated: true)
        }
    }
}
