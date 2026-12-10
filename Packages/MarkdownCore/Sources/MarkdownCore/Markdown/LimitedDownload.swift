import Foundation

/// Downloads that stop as soon as they pass a size limit, so a hostile or mistaken URL can't
/// make the app buffer an unbounded response.
public enum LimitedDownload {
    /// Thrown when a download is bigger than its limit.
    public struct TooLarge: LocalizedError {
        /// The limit, in bytes.
        public let limit: Int
        /// Creates the error for a limit of `limit` bytes.
        public init(limit: Int) { self.limit = limit }
        public var errorDescription: String? {
            "This file is larger than \(ByteCountFormatter.string(fromByteCount: Int64(limit), countStyle: .file))."
        }
    }

    /// The response body, or `TooLarge` once it passes `maxBytes`. HTTP status codes aren't checked here.
    public static func data(for request: URLRequest, maxBytes: Int,
                            session: URLSession = .shared) async throws -> (Data, URLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        if response.expectedContentLength > Int64(maxBytes) { throw TooLarge(limit: maxBytes) }
        var data = Data()
        if response.expectedContentLength > 0 { data.reserveCapacity(Int(response.expectedContentLength)) }
        var chunk: [UInt8] = []
        chunk.reserveCapacity(64 * 1024)
        for try await byte in bytes {
            chunk.append(byte)
            if chunk.count == 64 * 1024 {
                data.append(contentsOf: chunk)
                chunk.removeAll(keepingCapacity: true)
                if data.count > maxBytes { throw TooLarge(limit: maxBytes) }
            }
        }
        data.append(contentsOf: chunk)
        if data.count > maxBytes { throw TooLarge(limit: maxBytes) }
        return (data, response)
    }
}
