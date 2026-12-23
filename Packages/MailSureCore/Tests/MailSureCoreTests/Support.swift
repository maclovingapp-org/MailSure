import Foundation
import Synchronization
@testable import MailSureCore

/// Answers HTTP requests from a closure and records every request it saw.
final class MockTransport: HTTPTransport {
    typealias Handler = @Sendable (URLRequest) throws -> (Int, Data)
    private let handler: Handler
    private let log = Mutex<[URLRequest]>([])

    init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    var requests: [URLRequest] { log.withLock { $0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        log.withLock { $0.append(request) }
        let (status, data) = try handler(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (data, response)
    }
}

func json(_ object: Any) -> Data {
    try! JSONSerialization.data(withJSONObject: object)
}

func body(of request: URLRequest) -> [String: Any] {
    guard let data = request.httpBody else { return [:] }
    return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

/// A Reacher answer in the shape of the v0.11 OpenAPI CheckEmailOutput.
func reacherAnswer(
    reachable: String, disposable: Bool = false, role: Bool = false, acceptsMail: Bool = true,
    records: [String] = ["alt1.gmail-smtp-in.l.google.com."], canConnect: Bool = true, full: Bool = false,
    catchAll: Bool = false, deliverable: Bool = true, disabled: Bool = false, validSyntax: Bool = true,
    smtpError: [String: String]? = nil
) -> Data {
    let smtp: Any = smtpError ?? [
        "can_connect_smtp": canConnect, "has_full_inbox": full, "is_catch_all": catchAll,
        "is_deliverable": deliverable, "is_disabled": disabled,
    ]
    return json([
        "input": "someone@example.com",
        "is_reachable": reachable,
        "misc": ["is_disposable": disposable, "is_role_account": role, "is_b2c": true],
        "mx": ["accepts_mail": acceptsMail, "records": records],
        "smtp": smtp,
        "syntax": ["domain": "example.com", "is_valid_syntax": validSyntax, "username": "someone"],
        "debug": ["smtp": ["verif_method": ["type": "Smtp"]]],
    ])
}

let testServer = ReacherServer(baseURL: URL(string: "https://reacher.test")!, secret: "s3cret")
