import Foundation

/// How politely a bulk run goes.
public struct BulkPacing: Sendable, Equatable, Codable {
    /// Checks in flight at once.
    public var concurrency: Int
    /// Minimum time between two checks of the same domain, so one mail server doesn't see a burst.
    public var perDomainInterval: Duration

    public init(concurrency: Int = 4, perDomainInterval: Duration = .seconds(2)) {
        self.concurrency = max(1, concurrency)
        self.perDomainInterval = perDomainInterval
    }
}

/// Runs a list of addresses through a check function, a few at a time, spacing out checks per domain.
/// Results arrive in completion order with their index in the input.
public actor BulkRunner {
    public typealias Check = @Sendable (String) async -> VerificationResult

    private let pacing: BulkPacing
    private let check: Check
    private var nextAllowed: [String: ContinuousClock.Instant] = [:]
    private let clock = ContinuousClock()

    public init(pacing: BulkPacing, check: @escaping Check) {
        self.pacing = pacing
        self.check = check
    }

    /// Checks every address. Cancel the surrounding task to stop; finished results stay delivered.
    public func run(_ inputs: [String], onResult: @escaping @Sendable (Int, VerificationResult) async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            var index = 0
            var running = 0
            while index < inputs.count {
                if Task.isCancelled { break }
                if running >= pacing.concurrency {
                    await group.next()
                    running -= 1
                }
                let position = index
                let input = inputs[position]
                let wait = reserveSlot(for: Self.domain(of: input))
                group.addTask { [check] in
                    if wait > .zero { try? await Task.sleep(for: wait) }
                    if Task.isCancelled { return }
                    let result = await check(input)
                    // Stopping interrupts the check, whose answer then says nothing about the address.
                    if Task.isCancelled { return }
                    await onResult(position, result)
                }
                running += 1
                index += 1
            }
            await group.waitForAll()
        }
    }

    /// Books the next free time for a domain and returns how long this check must wait for it.
    private func reserveSlot(for domain: String?) -> Duration {
        guard let domain, pacing.perDomainInterval > .zero else { return .zero }
        let now = clock.now
        let start = max(now, nextAllowed[domain] ?? now)
        nextAllowed[domain] = start + pacing.perDomainInterval
        return start - now
    }

    static func domain(of input: String) -> String? {
        EmailSyntax.parse(input)?.domain
    }
}
