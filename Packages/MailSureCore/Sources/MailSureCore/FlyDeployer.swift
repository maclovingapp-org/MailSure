import Foundation

/// A Reacher server MailSure created in the person's Fly.io account.
public struct FlyDeployment: Codable, Sendable, Equatable {
    public var appName: String
    public var orgSlug: String
    public var region: String
    public var machineID: String
    public var createdAt: Date

    public var url: URL { URL(string: "https://\(appName).fly.dev")! }

    public init(appName: String, orgSlug: String, region: String, machineID: String, createdAt: Date = Date()) {
        self.appName = appName
        self.orgSlug = orgSlug
        self.region = region
        self.machineID = machineID
        self.createdAt = createdAt
    }
}

public struct FlyOrganization: Sendable, Equatable, Hashable, Identifiable {
    public var slug: String
    public var name: String
    public var id: String { slug }
}

public enum FlyError: Error, Equatable, LocalizedError {
    case unauthorized
    case http(Int, String)
    case badResponse(String)
    case timedOut(String)

    public var errorDescription: String? {
        switch self {
        case .unauthorized: "Fly.io rejected the token. Create an organization token with “fly tokens create org” and paste all of it."
        case .http(let code, let text): "Fly.io answered \(code)\(text.isEmpty ? "" : ": \(text)")."
        case .badResponse(let detail): "Fly.io sent an answer MailSure couldn’t read (\(detail))."
        case .timedOut(let step): "Fly.io took too long to \(step)."
        }
    }
}

/// The steps of a deploy, for progress in the interface.
public enum FlyDeployStep: Int, Sendable, CaseIterable {
    case creatingApp, allocatingAddresses, startingMachine, waitingForReacher, done

    public var title: String {
        switch self {
        case .creatingApp: "Creating the Fly app"
        case .allocatingAddresses: "Giving it a public address"
        case .startingMachine: "Starting Reacher"
        case .waitingForReacher: "Waiting for Reacher to answer"
        case .done: "Ready"
        }
    }
}

/// Machine size and image for the Reacher server.
public struct FlyMachineSpec: Sendable, Equatable {
    public var image: String
    public var memoryMB: Int
    public var cpus: Int

    /// Reacher bundles headless Chrome for some providers, so it gets 1 GB.
    public static let standard = FlyMachineSpec(image: "registry-1.docker.io/reacherhq/backend:latest", memoryMB: 1024, cpus: 1)
}

/// Deploys and manages the Reacher backend through the Fly.io Machines API (api.machines.dev), using the
/// person's own Fly.io token. Never runs flyctl.
public struct FlyDeployer: Sendable {
    public static let machinesBase = URL(string: "https://api.machines.dev/v1/")!
    public static let graphQL = URL(string: "https://api.fly.io/graphql")!
    /// Reacher's HTTP port inside the container (RCH__HTTP_PORT).
    public static let internalPort = 8080

    var token: String
    var transport: HTTPTransport
    /// Delay between readiness polls; tests set it to zero.
    var pollInterval: Duration

    public init(token: String, transport: HTTPTransport = URLSessionTransport(), pollInterval: Duration = .seconds(3)) {
        self.token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        self.transport = transport
        self.pollInterval = pollInterval
    }

    /// Fly tokens from `fly tokens create` start with "FlyV1 " and go in the header as they are. A bare
    /// macaroon ("fm2_…") gets the prefix; anything else is a personal token and goes after "Bearer".
    var authorization: String {
        if token.hasPrefix("FlyV1 ") { return token }
        if token.hasPrefix("fm1_") || token.hasPrefix("fm2_") { return "FlyV1 \(token)" }
        return "Bearer \(token)"
    }

    // MARK: - Organizations

    /// The organizations the token can use, via Fly's GraphQL API (the Machines API has no list).
    public func organizations() async throws -> [FlyOrganization] {
        let query = ["query": "query { organizations { nodes { slug name } } }"]
        let request = try URLRequest.json("POST", Self.graphQL, body: query, headers: ["Authorization": authorization])
        let data = try await send(request)
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw FlyError.badResponse("not JSON") }
        if let errors = root["errors"] as? [[String: Any]], !errors.isEmpty {
            let message = errors.compactMap { $0["message"] as? String }.joined(separator: "; ")
            if message.lowercased().contains("unauthorized") || message.lowercased().contains("not authorized") { throw FlyError.unauthorized }
            throw FlyError.badResponse(message)
        }
        let nodes = ((root["data"] as? [String: Any])?["organizations"] as? [String: Any])?["nodes"] as? [[String: Any]] ?? []
        return nodes.compactMap { node in
            guard let slug = node["slug"] as? String else { return nil }
            return FlyOrganization(slug: slug, name: node["name"] as? String ?? slug)
        }
    }

    // MARK: - Deploy

    /// Creates an app, gives it public addresses, starts Reacher and waits until it answers.
    public func deploy(orgSlug: String, region: String, secret: String, spec: FlyMachineSpec = .standard,
                       progress: @Sendable (FlyDeployStep) -> Void = { _ in }) async throws -> FlyDeployment {
        progress(.creatingApp)
        let appName = try await createApp(orgSlug: orgSlug)
        do {
            progress(.allocatingAddresses)
            try await allocateIP(appName, type: "shared_v4")
            try await allocateIP(appName, type: "v6")

            progress(.startingMachine)
            let machineID = try await createMachine(appName, region: region, secret: secret, spec: spec)
            try await waitForMachine(appName, machineID: machineID)

            progress(.waitingForReacher)
            let deployment = FlyDeployment(appName: appName, orgSlug: orgSlug, region: region, machineID: machineID)
            try await waitForReacher(ReacherServer(baseURL: deployment.url, secret: secret))
            progress(.done)
            return deployment
        } catch {
            // Don't leave a half-made app (and its bill) behind.
            try? await deleteApp(appName)
            throw error
        }
    }

    func createApp(orgSlug: String) async throws -> String {
        for _ in 0..<4 {
            let name = Self.randomAppName()
            let request = try URLRequest.json("POST", Self.machinesBase.appending(path: "apps"),
                                              body: ["name": name, "org_slug": orgSlug], headers: ["Authorization": authorization])
            do {
                _ = try await send(request)
                return name
            } catch FlyError.http(422, _) {
                continue // name taken; try another
            }
        }
        throw FlyError.badResponse("couldn’t find a free app name")
    }

    func allocateIP(_ app: String, type: String) async throws {
        let url = Self.machinesBase.appending(path: "apps/\(app)/ip_assignments")
        let request = try URLRequest.json("POST", url, body: ["type": type], headers: ["Authorization": authorization])
        _ = try await send(request)
    }

    func createMachine(_ app: String, region: String, secret: String, spec: FlyMachineSpec) async throws -> String {
        let config: [String: Any] = [
            "image": spec.image,
            "env": [
                "RCH__HTTP_HOST": "0.0.0.0",
                "RCH__HTTP_PORT": String(Self.internalPort),
                "RCH__HEADER_SECRET": secret,
                "RCH__WORKER__ENABLE": "false",
            ],
            "guest": ["cpu_kind": "shared", "cpus": spec.cpus, "memory_mb": spec.memoryMB],
            "restart": ["policy": "on-failure"],
            "services": [[
                "protocol": "tcp",
                "internal_port": Self.internalPort,
                "autostart": true,
                "autostop": "stop",
                "min_machines_running": 0,
                "ports": [
                    ["port": 443, "handlers": ["tls", "http"]],
                    ["port": 80, "handlers": ["http"], "force_https": true],
                ],
            ]],
            "metadata": ["created_by": "mailsure"],
        ]
        let body: [String: Any] = ["name": "reacher", "region": region, "config": config]
        let url = Self.machinesBase.appending(path: "apps/\(app)/machines")
        let request = try URLRequest.json("POST", url, body: body, headers: ["Authorization": authorization], timeout: 60)
        let data = try await send(request)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let id = object["id"] as? String else {
            throw FlyError.badResponse("no machine id")
        }
        return id
    }

    func waitForMachine(_ app: String, machineID: String) async throws {
        var components = URLComponents(url: Self.machinesBase.appending(path: "apps/\(app)/machines/\(machineID)/wait"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "state", value: "started"), URLQueryItem(name: "timeout", value: "60")]
        for _ in 0..<3 {
            let request = try URLRequest.json("GET", components.url!, headers: ["Authorization": authorization], timeout: 70)
            do {
                _ = try await send(request)
                return
            } catch FlyError.http(408, _) {
                continue
            }
        }
        throw FlyError.timedOut("start the machine")
    }

    /// Polls a quick Reacher check (example.com never accepts mail, so no SMTP is involved) until it answers.
    func waitForReacher(_ server: ReacherServer, attempts: Int = 60) async throws {
        let client = ReacherClient(server: server, transport: transport, timeout: 20)
        for _ in 0..<attempts {
            do {
                _ = try await client.check("mailsure-ready@example.com")
                return
            } catch ReacherError.unauthorized {
                throw ReacherError.unauthorized
            } catch {
                try await Task.sleep(for: pollInterval)
            }
        }
        throw FlyError.timedOut("start Reacher")
    }

    // MARK: - Manage

    /// The machine's state ("started", "stopped", "suspended", …), or nil if the app is gone.
    public func machineState(_ deployment: FlyDeployment) async throws -> String? {
        let url = Self.machinesBase.appending(path: "apps/\(deployment.appName)/machines/\(deployment.machineID)")
        let request = try URLRequest.json("GET", url, headers: ["Authorization": authorization])
        do {
            let data = try await send(request)
            return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["state"] as? String
        } catch FlyError.http(404, _) {
            return nil
        }
    }

    public func stopMachine(_ deployment: FlyDeployment) async throws {
        let url = Self.machinesBase.appending(path: "apps/\(deployment.appName)/machines/\(deployment.machineID)/stop")
        _ = try await send(try URLRequest.json("POST", url, headers: ["Authorization": authorization]))
    }

    /// Deletes the app and everything in it. Fly stops billing for it.
    public func deleteApp(_ name: String) async throws {
        var components = URLComponents(url: Self.machinesBase.appending(path: "apps/\(name)"), resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "force", value: "true")]
        do {
            _ = try await send(try URLRequest.json("DELETE", components.url!, headers: ["Authorization": authorization]))
        } catch FlyError.http(404, _) {
            // Already gone.
        }
    }

    // MARK: - Helpers

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300: return data
        case 401, 403: throw FlyError.unauthorized
        default:
            var text = String(decoding: data.prefix(400), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let error = object["error"] as? String {
                text = error
            }
            throw FlyError.http(response.statusCode, text)
        }
    }

    static func randomAppName() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return "mailsure-" + String((0..<10).map { _ in alphabet.randomElement()! })
    }

    /// A long random secret for RCH__HEADER_SECRET.
    public static func makeSecret() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// Fly regions offered in Settings (a short list of the main ones).
    public static let regions: [(code: String, name: String)] = [
        ("iad", "Ashburn, Virginia (US)"), ("ord", "Chicago (US)"), ("dfw", "Dallas (US)"), ("lax", "Los Angeles (US)"),
        ("sjc", "San Jose (US)"), ("yyz", "Toronto (Canada)"), ("lhr", "London (UK)"), ("ams", "Amsterdam (Netherlands)"),
        ("fra", "Frankfurt (Germany)"), ("cdg", "Paris (France)"), ("arn", "Stockholm (Sweden)"), ("sin", "Singapore"),
        ("nrt", "Tokyo (Japan)"), ("syd", "Sydney (Australia)"), ("bom", "Mumbai (India)"), ("gru", "São Paulo (Brazil)"),
        ("jnb", "Johannesburg (South Africa)"),
    ]
}

/// Checks whether the server can actually talk to mail servers: asks Reacher about a made-up Gmail address,
/// which needs a real SMTP conversation with Google on port 25.
public enum SMTPSelfTest {
    public enum Outcome: Sendable, Equatable {
        case works
        case port25Blocked(String?)
        case failed(String)
    }

    public static func run(_ client: ReacherClient) async -> Outcome {
        let probe = "mailsure-selftest-\(UUID().uuidString.prefix(8).lowercased())@gmail.com"
        do {
            let output = try await client.check(probe)
            if output.canConnectSMTP == true || output.isReachable == .invalid { return .works }
            return .port25Blocked(output.smtpError)
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
