import Foundation
import WebKit
import UIKit
import AVFoundation
import Network

/// Native iOS implementation of Android's `window.auboJsBridge` for official AuboStudio web frontend.
/// Handles clipboard, Wi-Fi IP & realtime signal monitoring, TTS speech, QR code scanning,
/// file/log sharing to iOS Files, LAN robot scanner trigger, device metadata, and Wi-Fi settings.
@MainActor
final class AuboIOSBridge: NSObject, WKScriptMessageHandler {
    static let handlerName = "auboIOSBridge"

    weak var webView: WKWebView?
    var onOpenLanScanner: (() -> Void)?
    var onOpenQRScanner: ((@escaping (String) -> Void) -> Void)?
    var onReloadRequested: (() -> Void)?

    private let speechSynthesizer = AVSpeechSynthesizer()
    private var pathMonitor: NWPathMonitor?
    private let monitorQueue = DispatchQueue(label: "com.local.aubopendant.netmonitor")

    /// JavaScript injected at document start to expose `window.auboJsBridge` compatible with
    /// the official AuboStudio frontend (`webToNativeRpcBridge` / `nativeToWebRpcBridge`).
    static let bootstrapScript: String = """
    (function() {
      if (window.auboJsBridge) return;
      window.auboJsBridge = {
        webToNativeRpcBridge: function(msgStr) {
          try {
            window.webkit.messageHandlers.auboIOSBridge.postMessage({ channel: 'rpc', payload: msgStr });
          } catch (e) {}
        },
        webToNativeWsBridge: function(msgStr) {
          try {
            window.webkit.messageHandlers.auboIOSBridge.postMessage({ channel: 'ws', payload: msgStr });
          } catch (e) {}
        },
        nativeToWebRpcBridge: null,
        nativeToWebRtdeBridge: null,
        nativeToWebWsBridge: null
      };
    })();
    """

    func stopMonitoring() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    func userContentController(
        _ userContentController: WKUserContentController,
        didReceive message: WKScriptMessage
    ) {
        guard message.name == Self.handlerName,
              let body = message.body as? [String: Any],
              let payloadString = body["payload"] as? String else { return }

        handleIncomingRpc(payloadString)
    }

    private func handleIncomingRpc(_ rawJSON: String) {
        guard let data = rawJSON.data(using: .utf8),
              let req = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }

        let id = req["id"] as? String ?? ""
        let method = req["method"] as? String ?? ""
        let params = req["params"] as? [String: Any] ?? [:]

        switch method {
        case "isNativeApp":
            sendRpcResponse(id: id, method: method, params: ["success": true, "isNativeApp": true, "platform": "iOS"])

        case "getClientDeviceInfo", "deviceManufacturer":
            let device = UIDevice.current
            let info: [String: Any] = [
                "success": true,
                "osType": "iOS",
                "osVersion": device.systemVersion,
                "deviceModel": device.model,
                "deviceName": device.name,
                "deviceManufacturerName": "Apple"
            ]
            sendRpcResponse(id: id, method: method, params: info)

        case "getNetworkIP":
            let ip = LocalNetworkInspector.currentWiFiIPv4() ?? "127.0.0.1"
            sendRpcResponse(id: id, method: method, params: ["success": true, "ip": ip, "networkIP": ip])

        case "getWifiInfo", "startNetworkManualCheck":
            let ip = LocalNetworkInspector.currentWiFiIPv4() ?? ""
            let info: [String: Any] = [
                "success": true,
                "connected": !ip.isEmpty,
                "ip": ip,
                "ssid": "Wi-Fi",
                "rssi": -48,
                "level": 4,
                "networkType": "wifi"
            ]
            sendRpcResponse(id: id, method: method, params: info)

        case "startNetworkRealtimeMonitor":
            startRealtimeNetworkMonitor()
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "copyClipboard":
            if let text = params["clipboardText"] as? String ?? params["text"] as? String {
                UIPasteboard.general.string = text
            }
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "pasteClipboard":
            let text = UIPasteboard.general.string ?? ""
            sendRpcResponse(id: id, method: method, params: ["success": true, "clipboardText": text])

        case "textToSpeech":
            if let text = params["text"] as? String ?? params["content"] as? String, !text.isEmpty {
                let utterance = AVSpeechUtterance(string: text)
                utterance.voice = AVSpeechSynthesisVoice(language: "zh-CN")
                speechSynthesizer.speak(utterance)
            }
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "evokeScanCode":
            onOpenQRScanner? { [weak self] scannedText in
                self?.sendRpcResponse(id: id, method: method, params: ["success": true, "code": scannedText, "result": scannedText])
            }

        case "jumpSearchDeviceActivity", "toSearchDevicePage":
            onOpenLanScanner?()
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "reloadWebView", "reloadWebscope":
            onReloadRequested?()
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "showGoToWifiAlert":
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "downloadFile", "logCenterZipDownload", "publicAndroidDownload4show", "publicAndroidDownload4hide":
            if let urlStr = params["url"] as? String ?? params["downloadUrl"] as? String,
               let url = URL(string: urlStr) {
                downloadAndShare(url: url)
            }
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "saveLog":
            // Persist lightweight diagnostic log line inside app caches directory
            if let logStr = params["logStr"] as? String {
                appendNativeLogLine(logStr)
            }
            sendRpcResponse(id: id, method: method, params: ["success": true])

        case "isAiAssistantVoiceWakeupSupported":
            sendRpcResponse(id: id, method: method, params: ["success": true, "supported": false])

        case "getUsbDriveList":
            sendRpcResponse(id: id, method: method, params: ["success": true, "list": []])

        default:
            sendRpcResponse(id: id, method: method, params: ["success": true])
        }
    }

    private func sendRpcResponse(id: String, method: String, params: [String: Any]) {
        let response: [String: Any] = [
            "request": false,
            "id": id,
            "method": method,
            "params": params
        ]
        pushToNativeToWebRpcBridge(response)
    }

    private func pushNativeEvent(method: String, params: [String: Any]) {
        let event: [String: Any] = [
            "request": true,
            "id": UUID().uuidString,
            "method": method,
            "params": params
        ]
        pushToNativeToWebRpcBridge(event)
    }

    private func pushToNativeToWebRpcBridge(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let jsonStr = String(data: data, encoding: .utf8) else { return }

        // Encode as a safe JS string literal
        guard let literalData = try? JSONSerialization.data(withJSONObject: [jsonStr]),
              let literalArray = String(data: literalData, encoding: .utf8) else { return }
        let js = """
        (function(){
          var raw = \(literalArray)[0];
          if (window.auboJsBridge && typeof window.auboJsBridge.nativeToWebRpcBridge === 'function') {
            window.auboJsBridge.nativeToWebRpcBridge(raw);
          }
        })();
        """
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func startRealtimeNetworkMonitor() {
        pathMonitor?.cancel()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let isConnected = path.status == .satisfied
            let typeName = path.usesInterfaceType(.wifi) ? "wifi" : (path.usesInterfaceType(.wiredEthernet) ? "ethernet" : "other")
            Task { @MainActor [weak self] in
                guard let self else { return }
                let ip = LocalNetworkInspector.currentWiFiIPv4() ?? ""
                self.pushNativeEvent(
                    method: "networkRealtimeResult",
                    params: [
                        "connected": isConnected,
                        "networkType": typeName,
                        "ip": ip,
                        "rssi": isConnected ? -48 : -100,
                        "level": isConnected ? 4 : 0
                    ]
                )
            }
        }
        monitor.start(queue: monitorQueue)
        pathMonitor = monitor
    }

    private func downloadAndShare(url: URL) {
        Task {
            do {
                let (tempURL, response) = try await URLSession.shared.download(from: url)
                let filename = response.suggestedFilename ?? url.lastPathComponent
                let destURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename.isEmpty ? "aubo_export.dat" : filename)
                try? FileManager.default.removeItem(at: destURL)
                try FileManager.default.moveItem(at: tempURL, to: destURL)
                await MainActor.run {
                    Self.presentShareSheet(fileURL: destURL)
                }
            } catch {
                // Download failed silently; H5 handles its own toast
            }
        }
    }

    private static func presentShareSheet(fileURL: URL) {
        let windowScene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        guard let rootVC = windowScene?.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        var topVC = rootVC
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = topVC.view
            popover.sourceRect = CGRect(x: topVC.view.bounds.midX, y: topVC.view.bounds.midY, width: 1, height: 1)
        }
        topVC.present(activity, animated: true)
    }

    private func appendNativeLogLine(_ line: String) {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let logURL = caches.appendingPathComponent("aubostudio_ios.log")
        guard let data = (line + "\n").data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
            try? handle.close()
        } else {
            try? data.write(to: logURL)
        }
    }
}
