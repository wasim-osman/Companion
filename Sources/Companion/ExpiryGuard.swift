import Foundation

// Time-limited beta gate. The app stops working after `expiry`.
// "Secured" against clock roll-back: it remembers the latest date it has ever
// seen (and seeds a trusted time from the network when online), then uses the
// MAX of {system clock, last-seen, network time} — so setting the clock back
// can never extend the beta, only bring expiry sooner.
enum ExpiryGuard {
    static let expiry: Date = {
        var c = DateComponents()
        c.year = 2026; c.month = 10; c.day = 1
        return Calendar(identifier: .gregorian).date(from: c) ?? .distantFuture
    }()

    static let expiryText = "October 1, 2026"
    private static let seenKey = "beta.maxSeenDate"

    // Highest date observed so far (persisted), advanced monotonically.
    private static func advance(_ candidate: Date) {
        let stored = UserDefaults.standard.object(forKey: seenKey) as? Date ?? .distantPast
        if candidate > stored { UserDefaults.standard.set(candidate, forKey: seenKey) }
    }

    static func effectiveNow() -> Date {
        advance(Date())
        let stored = UserDefaults.standard.object(forKey: seenKey) as? Date ?? .distantPast
        return max(Date(), stored)
    }

    static var isExpired: Bool { effectiveNow() >= expiry }

    static var daysRemaining: Int {
        max(0, Calendar.current.dateComponents([.day], from: effectiveNow(), to: expiry).day ?? 0)
    }

    // Seeds a trusted time from an HTTPS Date header (best-effort, offline-safe),
    // so a back-dated clock on a fresh machine is still caught.
    static func seedFromNetwork() async {
        var req = URLRequest(url: URL(string: "https://www.apple.com")!)
        req.httpMethod = "HEAD"
        req.timeoutInterval = 5
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse,
              let dateStr = http.value(forHTTPHeaderField: "Date") else { return }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "GMT")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let networkDate = fmt.date(from: dateStr) { advance(networkDate) }
    }
}
