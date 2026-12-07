import Foundation

/// When the next request to a rate-limited mail API may start, worked out from the clock it is given, so
/// it can be tested without waiting. Every request books its start here; a refusal for going too fast
/// holds back every new start (not only the refused request's) for the server's Retry-After or, without
/// one, a back-off that grows while nothing gets through. The steady pace slows by a quarter at each new
/// hold and creeps back as answers come.
///
/// Measured on a real Gmail inbox on 2026-12-05: every refusal was a 403 `rateLimitExceeded` naming
/// "Units per minute per user" (quota metric "Total Query Cost"), with no Retry-After, once a rolling
/// minute held about 300 header reads, or fewer when whole messages were among them. A per-minute quota,
/// not a limit on requests in flight. A refused
/// request waited on its own while the others kept starting, the pace crept back above the quota, and the
/// fourth refusal of any one request ended the whole search as "slow down" (after 155 s in the run measured).
/// Whole messages cost more of that quota than headers: header reads went 200 a minute for two and a half
/// minutes unrefused, while whole messages at about 190 a minute were refused within 40 seconds.
struct RequestPace {
    /// The steady gap between starts, and the widest it grows to after refusals.
    let fastestGap: TimeInterval
    let slowestGap: TimeInterval
    /// How long refusals may go on with nothing answered before the search gives up as throttled.
    let stallLimit: TimeInterval

    private(set) var gap: TimeInterval
    private(set) var nextStart = Date.distantPast
    private(set) var holdUntil = Date.distantPast
    /// When the refusals with no answer since began; nil while answers come.
    private(set) var refusedSince: Date?
    /// Holds begun with too few answers between them: each waits longer than the last.
    private(set) var holdsInARow = 0
    private var answeredSinceChange = 0
    #if DEBUG
    private(set) var holds = 0
    private(set) var heldSeconds: TimeInterval = 0
    #endif

    /// Answers in a row before the pace quickens a step, and before a hold no longer counts as "in a row".
    static let answersPerStep = 25

    init(fastestGap: TimeInterval, slowestGap: TimeInterval, stallLimit: TimeInterval) {
        self.fastestGap = fastestGap
        self.slowestGap = max(fastestGap, slowestGap)
        self.stallLimit = stallLimit
        gap = fastestGap
    }

    /// Requests a minute at the current pace.
    var perMinute: Double { 60 / gap }

    /// Books the next start: no sooner than the last booking's share of the pace, and never inside a hold.
    /// A request that spends more of the server's quota than most has a `cost` above 1 and leaves that
    /// many gaps before the next start.
    mutating func book(now: Date, cost: Double = 1) -> Date {
        let start = max(now, nextStart, holdUntil)
        nextStart = start.addingTimeInterval(gap * max(1, cost))
        return start
    }

    /// A hold began after this start was booked: the request waits it out and books again.
    func isHeld(at time: Date) -> Bool { time < holdUntil }

    /// Refusals have gone on for the stall limit with nothing answered.
    func hasStalled(now: Date) -> Bool {
        guard let refusedSince else { return false }
        return now.timeIntervalSince(refusedSince) >= stallLimit
    }

    /// An answer: the search is moving. After enough of them in a row the pace quickens a step.
    mutating func answered(now: Date) {
        refusedSince = nil
        answeredSinceChange += 1
        guard answeredSinceChange >= Self.answersPerStep else { return }
        answeredSinceChange = 0
        holdsInARow = 0
        gap = max(fastestGap, gap * 0.9)
    }

    /// A refusal for going too fast. Outside a hold it begins one, for `retryAfter` (the server's own,
    /// kept within 0 to 30 seconds) or the back-off, and slows the pace by a quarter. Inside one it was
    /// sent before the hold began: it waits with the rest, and only a longer Retry-After lengthens the hold.
    /// Returns how long the hold now lasts from `now`.
    @discardableResult
    mutating func refused(now: Date, retryAfter: TimeInterval?) -> TimeInterval {
        if refusedSince == nil { refusedSince = now }
        let asked = retryAfter.map { min(30, max(0, $0)) }
        if now < holdUntil {
            if let asked { holdUntil = max(holdUntil, now.addingTimeInterval(asked)) }
        } else {
            holdsInARow += 1
            let wait = asked ?? Self.backoff(holdsInARow)
            holdUntil = now.addingTimeInterval(wait)
            gap = min(slowestGap, gap / 0.75)
            answeredSinceChange = 0
            #if DEBUG
            holds += 1
            heldSeconds += wait
            #endif
        }
        nextStart = max(nextStart, holdUntil)
        return holdUntil.timeIntervalSince(now)
    }

    /// The hold with no Retry-After: 2, 4, 8, 16, then 30 seconds for holds in a row.
    static func backoff(_ holdsInARow: Int) -> TimeInterval {
        min(30, TimeInterval(1 << max(1, min(holdsInARow, 5))))
    }
}
