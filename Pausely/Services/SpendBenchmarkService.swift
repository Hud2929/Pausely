import Foundation
import os.log

/// Asks the server for the anonymous spending benchmark (`public.spend_benchmark()`), at most once a
/// day, and keeps the last answer on this iPhone (`SpendBenchmark`).
///
/// The question is asked with the project's public key alone, in an ephemeral session: no account
/// token, no cookie, no cache, nothing about the person or their list, so the answer cannot be tied to
/// anyone. No answer is no card: offline, the function not on the server yet (404), or fewer than 50
/// accounts to compare with. Nothing is asked again in a loop; the next look at Insights asks again.
@MainActor
final class SpendBenchmarkService: ObservableObject {
    static let shared: SpendBenchmarkService = {
        #if DEBUG
        // `--demo-benchmark`: a made-up distribution for the UI test and screen captures. Never in an
        // App Store capture run, which shows no made-up figures about other people.
        if LaunchFlag.isSet("--demo-benchmark") && !LaunchFlag.screenshots.isSet {
            return SpendBenchmarkService(showing: .sample(now: Date()))
        }
        #endif
        return SpendBenchmarkService()
    }()

    /// What came back from one question.
    enum Reply: Equatable {
        /// A benchmark to show (200 with 50 or more people). It is kept.
        case benchmark(SpendBenchmark)
        /// Nothing to show: `{"people": 0}`, an answer of another shape, or a 404 (the function is not
        /// on the server yet). What was kept is let go.
        case nothingToShow
        /// The server answered with an error. Today's question has been asked; what was kept stays.
        case serverError
        /// No answer at all (offline, timed out). Nothing was asked; what was kept stays.
        case offline
    }

    /// The benchmark to show, or nil.
    @Published private(set) var benchmark: SpendBenchmark?

    /// The day's one question.
    static let askEvery: TimeInterval = 24 * 60 * 60
    private static let keptKey = "spend_benchmark_kept"
    private static let askedKey = "spend_benchmark_asked_at"

    private let defaults: UserDefaults
    private let canAsk: Bool
    private let ask: @MainActor () async -> Reply
    private var isAsking = false

    init(defaults: UserDefaults = .standard, canAsk: Bool = SpendBenchmarkService.asksTheServer,
         ask: @escaping @MainActor () async -> Reply = { await SpendBenchmarkService.askTheServer() }) {
        self.defaults = defaults
        self.canAsk = canAsk
        self.ask = ask
        benchmark = defaults.data(forKey: Self.keptKey).flatMap(SpendBenchmark.decode)
    }

    /// Shows `benchmark` and never asks (the DEBUG sample).
    private init(showing benchmark: SpendBenchmark) {
        defaults = UserDefaults(suiteName: "spend_benchmark_sample") ?? .standard
        canAsk = false
        ask = { .offline }
        self.benchmark = benchmark
    }

    /// The release app asks; tests, UI tests and demo launches never do, so nothing reaches the live
    /// project from them.
    static var asksTheServer: Bool {
        FeatureFlags.spendBenchmarkEnabled && !LaunchFlag.isDemoLaunch && !LaunchFlag.uiTesting.isSet
            && NSClassFromString("XCTestCase") == nil
    }

    /// Asks when a day has passed since the last question the server answered (or the clock was set
    /// back past it). One question per call, never a loop.
    func refreshIfDue(now: Date = Date()) async {
        guard canAsk, !isAsking else { return }
        if let asked = defaults.object(forKey: Self.askedKey) as? Date,
           asked <= now, now.timeIntervalSince(asked) < Self.askEvery { return }
        isAsking = true
        defer { isAsking = false }
        switch await ask() {
        case .benchmark(let answer):
            benchmark = answer
            defaults.set(try? JSONEncoder().encode(answer), forKey: Self.keptKey)
            defaults.set(now, forKey: Self.askedKey)
        case .nothingToShow:
            benchmark = nil
            defaults.removeObject(forKey: Self.keptKey)
            defaults.set(now, forKey: Self.askedKey)
        case .serverError:
            defaults.set(now, forKey: Self.askedKey)
        case .offline:
            break
        }
    }

    // MARK: - The question

    /// What an answer from the server means.
    nonisolated static func reply(status: Int, body: Data) -> Reply {
        switch status {
        case 200: return SpendBenchmark.decode(body).map(Reply.benchmark) ?? .nothingToShow
        case 404: return .nothingToShow
        default: return .serverError
        }
    }

    /// `POST <project>/rest/v1/rpc/spend_benchmark` with the public key as both the key and the bearer:
    /// the request runs as a signed-out visitor, whoever is signed in on this iPhone. A POST, because
    /// working the figures out writes the day's snapshot; a GET would only read what is held.
    nonisolated static func request(project: URL, publicKey: String) -> URLRequest {
        var request = URLRequest(url: project.appendingPathComponent("rest/v1/rpc/spend_benchmark"))
        request.httpMethod = "POST"
        request.setValue(publicKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(publicKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = Data("{}".utf8)
        request.httpShouldHandleCookies = false
        return request
    }

    /// No cookie, no cache, no credential kept between questions.
    nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 20
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    nonisolated static func askTheServer() async -> Reply {
        let key = EnvironmentConfig.supabaseAnonKey
        guard let project = URL(string: EnvironmentConfig.supabaseURL), project.scheme == "https", !key.isEmpty else { return .offline }
        do {
            let (body, response) = try await session.safeData(for: request(project: project, publicKey: key))
            guard let http = response as? HTTPURLResponse else { return .offline }
            return reply(status: http.statusCode, body: body)
        } catch {
            os_log("SpendBenchmark: no answer (%{public}@)", log: .default, type: .info, String(describing: type(of: error)))
            return .offline
        }
    }
}

#if DEBUG
extension SpendBenchmark {
    /// A made-up distribution for `--demo-benchmark` (UI tests and screen captures), dated today.
    static func sample(now: Date) -> SpendBenchmark {
        let day = now.formatted(Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day())
        return SpendBenchmark(people: 120, cuts: [18, 29, 41, 53, 66, 81, 99, 124, 168], asOf: day)
    }
}
#endif
