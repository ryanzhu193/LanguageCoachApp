import Foundation

/// The line to the voice model. Tests use a stand-in, so a whole talk can run without a key or the internet.
protocol LiveSocket: AnyObject, Sendable {
    func send(_ message: Data) async throws
    /// Sends without waiting, for the stream of microphone sound.
    func post(_ message: Data)
    func receive() async throws -> Data
    func close()
    /// What a failure on this line means for the learner.
    func explain(_ error: Error) -> LiveError
}

final class GoogleLiveSocket: LiveSocket, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(key: String) {
        let address = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"
        var request = URLRequest(url: URL(string: address)!)
        request.timeoutInterval = 20
        // In a header rather than the address, so the key can't end up in a log of web addresses.
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        task = URLSession.shared.webSocketTask(with: request)
        task.maximumMessageSize = 16 * 1024 * 1024
        task.resume()
    }

    func send(_ message: Data) async throws {
        try await task.send(.string(String(decoding: message, as: UTF8.self)))
    }

    func post(_ message: Data) {
        task.send(.string(String(decoding: message, as: UTF8.self))) { _ in }
    }

    func receive() async throws -> Data {
        switch try await task.receive() {
        case .data(let data): return data
        case .string(let text): return Data(text.utf8)
        @unknown default: return Data()
        }
    }

    func close() { task.cancel(with: .normalClosure, reason: nil) }

    /// Google gives the cause as the reason for closing the socket, or as the HTTP status when it refuses outright.
    func explain(_ error: Error) -> LiveError {
        let reason = task.closeReason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        return LiveError.classify(reason: reason, status: status, didClose: task.closeCode != .invalid)
    }
}

extension LiveError {
    static func classify(reason: String, status: Int, didClose: Bool) -> LiveError {
        let text = reason.lowercased()
        if text.contains("api key") || text.contains("permission denied") || [401, 403].contains(status) { return .badKey }
        if text.contains("quota") || text.contains("exhausted") || text.contains("rate limit") || status == 429 { return .busy }
        if text.contains("not found") || text.contains("not supported") || status == 404 { return .noModel }
        return didClose ? .closed(reason) : .noConnection
    }
}
