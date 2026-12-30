import CryptoKit
import Foundation
import Synchronization

/// This optional field is advertised on a live Monitor, never in discovery.
/// The random ID is scoped to a single task. A new job invalidates old taps.
public struct TaskAlertOffer: Codable, Equatable, Sendable {
    public let id: UUID
    public let following: Bool
    // Older peers omit the environment. Keep Monitor usable, but never send
    // a push token unless both ends explicitly agree on its destination.
    let production: Bool?
    public internal(set) var atCapacity: Bool?

    func isCurrent(for environment: Bool?, age: Duration) -> Bool {
        guard let environment, production == environment else { return false }
        return MonitorEvidence.isLive(age: age)
    }
}

public enum TaskAlerts {
    public static var production: Bool? {
        switch Bundle.main.object(forInfoDictionaryKey: "HorizonPushEnvironment") as? String {
        case "production": true
        case "development": false
        default: nil
        }
    }

    #if os(macOS)
        struct Subscription: Sendable {
            let peer: String
            let grant: UUID
            let token: Data
            let deadline: ContinuousClock.Instant
        }

        struct Audience: Sendable {
            // Do not promise more deliveries for a single event than the
            // service's four-per-minute budget. Other Macs may share it.
            static let limit = 4
            var task: UUID?
            var subscribers = [UUID: Subscription]()
            var expiry: Task<Void, Never>?

            mutating func start() {
                expiry?.cancel()
                self = Audience(task: UUID())
            }

            mutating func offer(_ grant: UUID, now: ContinuousClock.Instant = .now) -> TaskAlertOffer? {
                subscribers = subscribers.filter { $0.value.deadline > now }
                return task.map {
                    TaskAlertOffer(id: $0, following: subscribers[grant] != nil, production: TaskAlerts.production,
                                   atCapacity: subscribers[grant] == nil && subscribers.count >= Self.limit ? true : nil)
                }
            }

            mutating func change(
                task id: UUID, grant: UUID, peer: String, token: Data?, now: ContinuousClock.Instant = .now
            ) {
                guard id == task else { return }
                guard let token else {
                    subscribers[grant] = nil
                    return
                }
                subscribers = subscribers.filter { $0.value.deadline > now }
                guard (16...128).contains(token.count), subscribers[grant] != nil || subscribers.count < Self.limit else {
                    return
                }
                subscribers[grant] = Subscription(
                    peer: peer, grant: grant, token: token, deadline: now.advanced(by: .seconds(86400)))
            }

            mutating func consume(_ state: WatchedState, now: ContinuousClock.Instant = .now) -> [Subscription] {
                guard task != nil else { return [] }
                if state == .running || state == .appOpen { return [] }
                let audience = subscribers.values.filter { $0.deadline > now }
                expiry?.cancel()
                self = Audience(task: state == .waiting ? UUID() : nil)
                return state == .unknown ? [] : audience
            }
        }

        private static let audience = Mutex(Audience())
        public static var configured: Bool {
            production != nil && InternetDiscovery.configured && FallbackOffer.taskAlertsEnabled
        }

        static func allowed(_ grant: UUID) -> Bool {
            UserDefaults.standard.bool(forKey: "allowTaskAlerts")
                && UserDefaults.standard.bool(forKey: "shareTaskOutcome")
                && HealthSharing.monitoring(grant) && HealthSharing.permitted(grant, access: HostConsole.access)
        }

        static func offer(for grant: UUID) -> TaskAlertOffer? {
            guard production != nil, allowed(grant), let offer = audience.withLock({ $0.offer(grant) }),
                FallbackOffer.taskAlertsEnabled
            else { return nil }
            return offer
        }

        static func change(task: UUID, peer: String, grant: UUID, token: Data?, production: Bool?, live: Bool) {
            guard live, allowed(grant), configured,
                token == nil || (production != nil && production == Self.production)
            else { return }
            audience.withLock { list in
                guard list.task == task else { return }
                list.change(task: task, grant: grant, peer: peer, token: token)
                list.expiry?.cancel()
                list.expiry = expiration(for: list)
            }
        }

        // Only one sleeper per job, even if a phone changes its mind repeatedly.
        // The sleeper captures a deadline and a random job ID, never the token.
        private static func expiration(for list: Audience) -> Task<Void, Never>? {
            guard let id = list.task, let deadline = list.subscribers.values.map(\.deadline).min() else {
                return nil
            }
            return Task {
                do { try await ContinuousClock().sleep(until: deadline) } catch { return }
                audience.withLock { current in
                    guard !Task.isCancelled, current.task == id else { return }
                    current.subscribers = current.subscribers.filter { $0.value.deadline > .now }
                    current.expiry = expiration(for: current)
                }
            }
        }

        public static func begin() { audience.withLock { $0.start() } }
        public static func clear() {
            audience.withLock {
                $0.expiry?.cancel()
                $0 = Audience()
            }
        }
        static func remove(_ grant: UUID) { audience.withLock { $0.subscribers[grant] = nil } }

        public final class Pending: Sendable {
            private let recipients: Mutex<[Subscription]>

            init(recipients: [Subscription]) {
                self.recipients = Mutex(recipients)
            }

            // Claim before the first suspension. A duplicate callback, a
            // cancelled task or an ambiguous reply must never resend a batch.
            func claim() -> [Subscription] {
                recipients.withLock { current in
                    defer { current.removeAll() }
                    return current
                }
            }

            public func deliver() async -> Bool {
                let batch = claim()
                guard !batch.isEmpty, !Task.isCancelled else { return false }
                return await TaskAlerts.deliver(batch)
            }
        }

        public static func take(_ state: WatchedState) -> Pending? {
            let batch = audience.withLock { $0.consume(state) }
            return batch.isEmpty ? nil : Pending(recipients: batch)
        }

        private static func deliver(_ recipients: [Subscription]) async -> Bool {
            await dispatch(recipients, allowed: allowed, send: send)
        }

        // One slow provider response must not hold up another device. Limit
        // concurrency to one bounded audience and never replay partial sends.
        static func dispatch(
            _ recipients: [Subscription], allowed: @escaping @Sendable (UUID) -> Bool,
            send: @escaping @Sendable (Subscription) async -> Bool
        ) async -> Bool {
            guard recipients.count <= Audience.limit, !Task.isCancelled else { return false }
            return await withTaskGroup(of: Bool.self) { group in
                var attempted = Set<Data>()
                for item in recipients where item.deadline > .now && allowed(item.grant) {
                    guard attempted.insert(item.token).inserted else { continue }
                    group.addTask {
                        guard !Task.isCancelled, item.deadline > .now, allowed(item.grant) else { return false }
                        return await send(item)
                    }
                }
                var complete = !attempted.isEmpty
                for await result in group where !result { complete = false }
                return complete && !Task.isCancelled
            }
        }

        private static func send(_ item: Subscription) async -> Bool {
            guard configured,
                let (_, current) = try? PairSecret.restore(host: true, peer: item.peer),
                current.statusApproval == item.grant, current.remoteAccessOn,
                let environment = production, let signer = FallbackOffer.alertKey,
                let url = InternetDiscovery.privacyURL?.deletingLastPathComponent().appendingPathComponent(
                    "alert")
            else { return false }
            do {
                var body = Data([1, environment ? 1 : 0])
                body.put(UInt64(Date().timeIntervalSince1970))
                body.append(UUID().dataForAlert)
                body.append(item.token)
                let signature = try signer.signature(for: Data("Horizon/task-alert/1/".utf8) + body)
                var request = URLRequest(url: url, timeoutInterval: 8)
                request.httpMethod = "POST"
                request.httpBody = body
                request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                request.setValue(
                    signature.rawRepresentation.base64EncodedString(), forHTTPHeaderField: "X-HZ-Host")
                try FallbackOffer.attachRegistration(to: &request, signer: signer)
                guard request.value(forHTTPHeaderField: "X-HZ-Registration") != nil,
                    !Task.isCancelled, item.deadline > .now, allowed(item.grant)
                else { return false }
                let (bytes, response) = try await InternetDiscovery.serviceClient.bytes(for: request)
                defer { bytes.task.cancel() }
                return (response as? HTTPURLResponse)?.statusCode == 202
            } catch { return false }
        }
    #endif
}

#if os(macOS)
    extension UUID {
        fileprivate var dataForAlert: Data { withUnsafeBytes(of: uuid) { Data($0) } }
    }
#endif
