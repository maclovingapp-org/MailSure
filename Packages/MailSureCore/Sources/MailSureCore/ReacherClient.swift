import Foundation

/// Where the Reacher backend lives and how to reach it.
public struct ReacherServer: Sendable, Equatable, Codable {
    /// e.g. https://mailsure-ab12cd.fly.dev
    public var baseURL: URL
    /// Sent in the `x-reacher-secret` header (RCH__HEADER_SECRET on the server).
    public var secret: String

    public init(baseURL: URL, secret: String) {
        self.baseURL = baseURL
        self.secret = secret
    }
}

/// A SOCKS5 proxy Reacher should send its SMTP traffic through (for hosts that block port 25).
public struct ReacherProxy: Sendable, Equatable, Codable {
    public var host: String
    public var port: Int
    public var username: String?
    public var password: String?

    public init(host: String, port: Int, username: String? = nil, password: String? = nil) {
        self.host = host
        self.port = port
        self.username = username
        self.password = password
    }
}

/// Options sent with each check.
public struct ReacherOptions: Sendable, Equatable, Codable {
    public var fromEmail: String?
    public var helloName: String?
    public var proxy: ReacherProxy?

    public init(fromEmail: String? = nil, helloName: String? = nil, proxy: ReacherProxy? = nil) {
        self.fromEmail = fromEmail
        self.helloName = helloName
        self.proxy = proxy
    }
}

public enum ReacherError: Error, Equatable, LocalizedError {
    case unauthorized
    case http(Int, String)
    case badResponse(String)
    case unreachable(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized: "The Reacher server rejected the secret."
        case .http(let code, let text): "The Reacher server answered \(code)\(text.isEmpty ? "" : ": \(text)")."
        case .badResponse(let detail): "The Reacher server sent an answer MailSure couldn’t read (\(detail))."
        case .unreachable(let detail): "Couldn’t reach the Reacher server (\(detail))."
        }
    }
}

/// Talks to a self-hosted Reacher backend (reacherhq/backend).
public struct ReacherClient: Sendable {
    public var server: ReacherServer
    public var options: ReacherOptions
    var transport: HTTPTransport
    /// Reacher can spend a while on slow mail servers, and a stopped Fly machine needs a few seconds to wake.
    public var timeout: TimeInterval

    public init(server: ReacherServer, options: ReacherOptions = .init(), transport: HTTPTransport = URLSessionTransport(),
                timeout: TimeInterval = 90) {
        self.server = server
        self.options = options
        self.transport = transport
        self.timeout = timeout
    }

    /// Runs Reacher's check for one address. `/v1/check_email` first; `/v0` for older backends.
    public func check(_ email: String) async throws -> ReacherOutput {
        var body: [String: Any] = ["to_email": email]
        if let from = options.fromEmail, !from.isEmpty { body["from_email"] = from }
        if let hello = options.helloName, !hello.isEmpty { body["hello_name"] = hello }
        if let proxy = options.proxy {
            var p: [String: Any] = ["host": proxy.host, "port": proxy.port]
            if let u = proxy.username, !u.isEmpty { p["username"] = u }
            if let pw = proxy.password, !pw.isEmpty { p["password"] = pw }
            body["proxy"] = p
        }
        do {
            return try await post(path: "v1/check_email", body: body)
        } catch ReacherError.http(404, _) {
            return try await post(path: "v0/check_email", body: body)
        }
    }

    private func post(path: String, body: [String: Any]) async throws -> ReacherOutput {
        let url = server.baseURL.appending(path: path)
        let request = try URLRequest.json("POST", url, body: body, headers: ["x-reacher-secret": server.secret],
                                          timeout: timeout)
        let data: Data, response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch {
            throw ReacherError.unreachable(error.localizedDescription)
        }
        switch response.statusCode {
        case 200..<300: return try ReacherOutput.decode(data)
        case 401, 403: throw ReacherError.unauthorized
        default:
            let text = String(decoding: data.prefix(300), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw ReacherError.http(response.statusCode, text)
        }
    }
}

/// The parts of Reacher's CheckEmailOutput MailSure uses. `misc`, `mx` and `smtp` can each be an error object
/// (`{"type", "message"}`) instead of their details, so they are read leniently.
public struct ReacherOutput: Sendable, Equatable {
    public enum Reachable: String, Sendable { case safe, risky, invalid, unknown }

    public var isReachable: Reachable
    public var isValidSyntax: Bool?
    public var isDisposable: Bool?
    public var isRoleAccount: Bool?
    public var isB2C: Bool?
    public var acceptsMail: Bool?
    public var mxRecords: [String]
    public var canConnectSMTP: Bool?
    public var hasFullInbox: Bool?
    public var isCatchAll: Bool?
    public var isDeliverable: Bool?
    public var isDisabled: Bool?
    public var smtpError: String?
    public var mxError: String?
    public var method: String?

    static func decode(_ data: Data) throws -> ReacherOutput {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ReacherError.badResponse("not JSON")
        }
        guard let reachableText = root["is_reachable"] as? String,
              let reachable = Reachable(rawValue: reachableText) else {
            throw ReacherError.badResponse("no is_reachable")
        }
        let syntax = root["syntax"] as? [String: Any]
        let misc = root["misc"] as? [String: Any]
        let mx = root["mx"] as? [String: Any]
        let smtp = root["smtp"] as? [String: Any]
        let debug = root["debug"] as? [String: Any]
        let method = ((debug?["smtp"] as? [String: Any])?["verif_method"] as? [String: Any])?["type"] as? String

        return ReacherOutput(
            isReachable: reachable,
            isValidSyntax: syntax?["is_valid_syntax"] as? Bool,
            isDisposable: misc?["is_disposable"] as? Bool,
            isRoleAccount: misc?["is_role_account"] as? Bool,
            isB2C: misc?["is_b2c"] as? Bool,
            acceptsMail: mx?["accepts_mail"] as? Bool,
            mxRecords: mx?["records"] as? [String] ?? [],
            canConnectSMTP: smtp?["can_connect_smtp"] as? Bool,
            hasFullInbox: smtp?["has_full_inbox"] as? Bool,
            isCatchAll: smtp?["is_catch_all"] as? Bool,
            isDeliverable: smtp?["is_deliverable"] as? Bool,
            isDisabled: smtp?["is_disabled"] as? Bool,
            smtpError: errorText(smtp),
            mxError: errorText(mx),
            method: method
        )
    }

    private static func errorText(_ object: [String: Any]?) -> String? {
        guard let object, let type = object["type"] as? String else { return nil }
        let message = object["message"] as? String ?? ""
        return message.isEmpty ? type : "\(type): \(message)"
    }
}
