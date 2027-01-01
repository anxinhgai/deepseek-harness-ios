import Foundation

/// Streamable-HTTP transport for a remote server. Each NDJSON request line
/// written by the client becomes one HTTPS POST with
/// `Accept: application/json, text/event-stream`; a JSON response is delivered
/// directly and an SSE body is unwrapped into `data:` frames. This file is one
/// of the audited network boundaries (Core/Tools/MCP).
actor MCPHTTPTransport: MCPStdioTransport {
    private let server: MCPStdioServerConfiguration
    private let token: String?
    private let limits: MCPClientLimits
    private let session: URLSession
    private var onStdout: (@Sendable (Data) -> Void)?
    private var onStderr: (@Sendable (Data) -> Void)?
    private var onExit: (@Sendable (MCPTransportExit) -> Void)?
    private var sessionIDHeader: String?
    private var stopped = false
    private var nextFakePID: Int32 = 4_000_000

    init(
        server: MCPStdioServerConfiguration,
        token: String? = nil,
        limits: MCPClientLimits = MCPClientLimits()
    ) {
        self.server = server
        self.token = token
        self.limits = limits
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        configuration.waitsForConnectivity = true
        configuration.httpAdditionalHeaders = [
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
            "MCP-Protocol-Version": "2025-03-26"
        ]
        self.session = URLSession(configuration: configuration)
    }

    func start(
        onStdout: @escaping @Sendable (Data) -> Void,
        onStderr: @escaping @Sendable (Data) -> Void,
        onExit: @escaping @Sendable (MCPTransportExit) -> Void
    ) async throws -> Int32 {
        guard server.transport == .http, let url = server.url else {
            throw MCPClientError.invalidConfiguration("HTTP transport cần server.url")
        }
        guard let endpoint = URL(string: url) else {
            throw MCPClientError.invalidConfiguration("URL máy chủ không hợp lệ")
        }
        _ = endpoint
        self.onStdout = onStdout
        self.onStderr = onStderr
        self.onExit = onExit
        stopped = false
        nextFakePID += 1
        return nextFakePID
    }

    func write(_ data: Data) async throws {
        guard !stopped else {
            throw MCPClientError.transportEOF
        }
        guard let url = server.url, let endpoint = URL(string: url) else {
            throw MCPClientError.invalidConfiguration("URL máy chủ không hợp lệ")
        }
        guard data.count <= limits.maximumOutboundFrameBytes else {
            throw MCPClientError.frameTooLarge(maximumBytes: limits.maximumOutboundFrameBytes)
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let sessionIDHeader {
            request.setValue(sessionIDHeader, forHTTPHeaderField: "Mcp-Session-Id")
        }
        let (responseData, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse {
            if let value = http.value(forHTTPHeaderField: "Mcp-Session-Id"), !value.isEmpty {
                sessionIDHeader = value
            }
            switch http.statusCode {
            case 200, 201, 202:
                break
            case 401, 403:
                throw MCPClientError.unauthorized(server: server.serverName, tool: "http")
            case 404:
                // Streamable HTTP: 404 on a POST after session expiry means the
                // server forgot the session; surface EOF so the client can
                // re-initialize.
                deliverExit(code: 0, errorCode: 404)
                throw MCPClientError.transportEOF
            default:
                let body = String(data: responseData, encoding: .utf8) ?? ""
                throw MCPClientError.transportFailure("HTTP \(http.statusCode): \(String(body.prefix(300)))")
            }
        }
        guard !responseData.isEmpty else { return }
        let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        if contentType.contains("text/event-stream") {
            parseSSE(responseData)
        } else {
            onStdout?(responseData)
        }
    }

    func stop() async {
        stopped = true
        session.invalidateAndCancel()
    }

    private func parseSSE(_ data: Data) {
        guard let text = String(data: data, encoding: .utf8) else { return }
        var buffer = Data()
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("data:") {
                let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                let frame = Data("\(payload)\n".utf8)
                if frame.count <= limits.maximumInboundFrameBytes {
                    buffer.append(frame)
                }
            } else if line.isEmpty, !buffer.isEmpty {
                onStdout?(buffer)
                buffer = Data()
            }
        }
        if !buffer.isEmpty {
            onStdout?(buffer)
        }
    }

    private func deliverExit(code: Int, errorCode: Int) {
        let handler = onExit
        onExit = nil
        handler?(MCPTransportExit(exitCode: code, errorCode: errorCode))
    }
}
