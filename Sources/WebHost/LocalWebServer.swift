import Foundation
import Network

/// Lightweight local HTTP/1.1 static file server powered by Apple's `Network` framework.
/// Serves bundled web frontend (`web/dist`) locally on port 18080 (only accepting requests
/// originating from this device's loopback or own Wi-Fi interface) so ES modules, WebGL,
/// in-page LAN subnet discovery (`window.location.hostname`), and `ws://<robot-ip>:9012`
/// WebSockets work smoothly without file:// CORS restrictions.
final class LocalWebServer {
    private let rootDirectory: URL
    private let preferredPort: UInt16
    private let queue = DispatchQueue(label: "com.local.aubopendant.localwebserver", qos: .userInitiated)
    private var listener: NWListener?

    private(set) var activePort: UInt16 = 0
    private(set) var isRunning: Bool = false

    init(rootDirectory: URL, preferredPort: UInt16 = 18080) {
        self.rootDirectory = rootDirectory.standardizedFileURL
        self.preferredPort = preferredPort
    }

    deinit {
        stop()
    }

    func start(completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.isRunning, self.activePort > 0, let url = self.preferredLaunchBaseURL {
                DispatchQueue.main.async { completion(.success(url)) }
                return
            }
            self.startListener(port: self.preferredPort, allowFallback: true, completion: completion)
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.listener?.cancel()
            self?.listener = nil
            self?.isRunning = false
            self?.activePort = 0
        }
    }

    /// Uses the device's active Wi-Fi IPv4 when available so the official frontend's built-in
    /// "IP List" scanner automatically targets the real LAN subnet instead of `127.0.0.x`.
    var preferredLaunchBaseURL: URL? {
        guard activePort > 0 else { return nil }
        let host = LocalNetworkInspector.currentWiFiIPv4() ?? "127.0.0.1"
        return URL(string: "http://\(host):\(activePort)/")
    }

    var loopbackBaseURL: URL? {
        guard activePort > 0 else { return nil }
        return URL(string: "http://127.0.0.1:\(activePort)/")
    }

    private func startListener(
        port: UInt16,
        allowFallback: Bool,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true

            let newListener: NWListener
            if port > 0, let nwPort = NWEndpoint.Port(rawValue: port) {
                newListener = try NWListener(using: params, on: nwPort)
            } else {
                newListener = try NWListener(using: params)
            }
            self.listener = newListener
            var didComplete = false

            newListener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    if let assigned = newListener.port?.rawValue, assigned > 0 {
                        self.activePort = assigned
                        self.isRunning = true
                        if !didComplete {
                            didComplete = true
                            if let url = self.preferredLaunchBaseURL {
                                DispatchQueue.main.async { completion(.success(url)) }
                            }
                        }
                    }
                case .failed(let error):
                    newListener.cancel()
                    self.isRunning = false
                    if !didComplete {
                        if allowFallback && port != 0 {
                            didComplete = true
                            self.startListener(port: 0, allowFallback: false, completion: completion)
                        } else {
                            didComplete = true
                            DispatchQueue.main.async { completion(.failure(error)) }
                        }
                    }
                case .cancelled:
                    self.isRunning = false
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection: connection)
            }

            newListener.start(queue: queue)
        } catch {
            if allowFallback && port != 0 {
                startListener(port: 0, allowFallback: false, completion: completion)
            } else {
                DispatchQueue.main.async { completion(.failure(error)) }
            }
        }
    }

    private func isLocalOrigin(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(host, _) = endpoint else { return true }
        let rawHost = "\(host)"
        if rawHost == "127.0.0.1" || rawHost == "::1" || rawHost.hasPrefix("127.") || rawHost.contains("::ffff:127.0.0.1") {
            return true
        }
        if let wifiIP = LocalNetworkInspector.currentWiFiIPv4(),
           rawHost == wifiIP || rawHost.contains(wifiIP) {
            return true
        }
        return false
    }

    private func handle(connection: NWConnection) {
        // Only serve this device's own WKWebView (reject external LAN clients)
        guard isLocalOrigin(connection.endpoint) else {
            connection.cancel()
            return
        }
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil || data == nil {
                connection.cancel()
                return
            }
            self.processRequest(data: data ?? Data(), on: connection)
        }
    }

    private func processRequest(data: Data, on connection: NWConnection) {
        guard let rawRequest = String(data: data, encoding: .utf8),
              let requestLine = rawRequest.components(separatedBy: "\r\n").first else {
            sendError(status: "400 Bad Request", on: connection)
            return
        }

        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendError(status: "400 Bad Request", on: connection)
            return
        }

        let method = String(parts[0]).uppercased()
        guard method == "GET" || method == "HEAD" else {
            sendError(status: "405 Method Not Allowed", on: connection)
            return
        }

        let rawTarget = String(parts[1])
        let pathOnly = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? "/"
        let decodedPath = pathOnly.removingPercentEncoding ?? pathOnly

        let relativePath: String
        if decodedPath == "/" || decodedPath.isEmpty {
            relativePath = "index.html"
        } else {
            relativePath = decodedPath.hasPrefix("/") ? String(decodedPath.dropFirst()) : decodedPath
        }

        let fileURL = rootDirectory.appendingPathComponent(relativePath).standardizedFileURL
        guard fileURL.path.hasPrefix(rootDirectory.path) else {
            sendError(status: "403 Forbidden", on: connection)
            return
        }

        var isDir: ObjCBool = false
        let resolvedURL: URL
        if FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir) {
            resolvedURL = isDir.boolValue ? fileURL.appendingPathComponent("index.html") : fileURL
        } else {
            if fileURL.pathExtension.isEmpty {
                resolvedURL = rootDirectory.appendingPathComponent("index.html")
            } else {
                sendError(status: "404 Not Found", on: connection)
                return
            }
        }

        guard let fileData = try? Data(contentsOf: resolvedURL) else {
            sendError(status: "404 Not Found", on: connection)
            return
        }

        let mimeType = Self.mimeType(for: resolvedURL.pathExtension.lowercased())
        let cacheHeader = (resolvedURL.lastPathComponent == "index.html" || resolvedURL.lastPathComponent == "config.js")
            ? "no-cache"
            : "public, max-age=3600"

        var header = "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: \(mimeType)\r\n"
        header += "Content-Length: \(fileData.count)\r\n"
        header += "Cache-Control: \(cacheHeader)\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Connection: close\r\n\r\n"

        var payload = Data(header.utf8)
        if method == "GET" {
            payload.append(fileData)
        }

        connection.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendError(status: String, on connection: NWConnection) {
        let body = Data(status.utf8)
        var header = "HTTP/1.1 \(status)\r\n"
        header += "Content-Type: text/plain; charset=utf-8\r\n"
        header += "Content-Length: \(body.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "application/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "wasm": return "application/wasm"
        default: return "application/octet-stream"
        }
    }
}
