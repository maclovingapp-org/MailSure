import Foundation

public enum MailError: Error, Equatable, LocalizedError {
    case unreachable(String, String)
    case closed
    case badAnswer(String)
    case signInFailed(String)
    case notSecure
    case rejected(String)
    /// The connection broke after the message was handed over, so it may or may not have gone out.
    case uncertain

    public var errorDescription: String? {
        switch self {
        case .unreachable(let host, let detail): "Couldn’t connect to \(host). \(detail)"
        case .closed: "The mail server closed the connection."
        case .badAnswer(let text): "The mail server gave an unexpected answer: \(text)"
        case .signInFailed(let text): "Your mail server didn’t accept the sign-in. Use an app password, not your normal password. \(text)"
        case .notSecure: "The mail server doesn’t offer an encrypted connection, so MailSure didn’t sign in."
        case .rejected(let text): "Your mail server didn’t send the email: \(text)"
        case .uncertain: "The connection dropped while sending, so the email may or may not have gone out. Look in your Sent folder before trying again."
        }
    }
}

/// A two-way connection to a mail server. A protocol so tests can answer without a network.
public protocol MailConnection: Sendable {
    /// The next bytes, at least one. Throws `MailError.closed` at the end.
    func read() async throws -> Data
    func write(_ data: Data) async throws
    /// Starts TLS, checking the server's certificate.
    func secure() async
    func close() async
}

public typealias MailConnector = @Sendable (MailServer) -> any MailConnection

final class StreamMailConnection: MailConnection {
    private let host: String
    private let session: URLSession
    private let task: URLSessionStreamTask

    init(_ server: MailServer) {
        host = server.host
        session = URLSession(configuration: .ephemeral)
        task = session.streamTask(withHostName: server.host, port: server.port)
        task.resume()
    }

    func read() async throws -> Data {
        do {
            let (data, atEnd) = try await task.readData(ofMinLength: 1, maxLength: 64 * 1024, timeout: 30)
            if let data, !data.isEmpty { return data }
            if atEnd { throw MailError.closed }
            throw MailError.closed
        } catch let error as MailError {
            throw error
        } catch {
            throw MailError.unreachable(host, error.localizedDescription)
        }
    }

    func write(_ data: Data) async throws {
        do { try await task.write(data, timeout: 30) } catch { throw MailError.unreachable(host, error.localizedDescription) }
    }

    func secure() async { task.startSecureConnection() }

    func close() async {
        task.cancel()
        session.invalidateAndCancel()
    }
}

/// Reads lines and counted bytes from a mail connection.
actor MailChannel {
    private static let lineLimit = 256 * 1024
    private let connection: any MailConnection
    private var buffer = Data()

    init(_ connection: any MailConnection) { self.connection = connection }

    /// The next line without its line ending.
    func readLine() async throws -> Data {
        while true {
            if let end = buffer.firstIndex(of: 0x0A) {
                var line = Data(buffer[buffer.startIndex..<end])
                buffer = Data(buffer[(end + 1)...])
                if line.last == 0x0D { line.removeLast() }
                return line
            }
            guard buffer.count < Self.lineLimit else { throw MailError.badAnswer("a line that never ends") }
            buffer.append(try await connection.read())
        }
    }

    func readBytes(_ count: Int) async throws -> Data {
        while buffer.count < count { buffer.append(try await connection.read()) }
        let bytes = Data(buffer.prefix(count))
        buffer = Data(buffer.dropFirst(count))
        return bytes
    }

    func send(_ line: String) async throws { try await connection.write(Data((line + "\r\n").utf8)) }
    func send(_ data: Data) async throws { try await connection.write(data) }

    /// Anything already received before TLS could have been slipped in by someone else, so it ends the session.
    func secure() async throws {
        guard buffer.isEmpty else { throw MailError.notSecure }
        await connection.secure()
    }

    func close() async { await connection.close() }
}

extension Data {
    /// Mail protocol text; bytes that aren't UTF-8 become replacement characters.
    var mailText: String { String(decoding: self, as: UTF8.self) }
}
