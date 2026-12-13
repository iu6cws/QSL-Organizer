import Foundation

enum L {
    static func t(_ it: String, _ en: String) -> String {
        UserDefaults.standard.bool(forKey: "english") ? en : it
    }
}

enum AppError: LocalizedError {
    case msg(String)
    var errorDescription: String? { if case .msg(let m) = self { return m }; return nil }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

enum DateUtil {
    static let utc = TimeZone(identifier: "UTC")!
    static let ymd: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = utc; d.dateFormat = "yyyy-MM-dd"
        return d
    }()
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = utc; return c }

    static func string(_ d: Date?) -> String { d.map { ymd.string(from: $0) } ?? "" }
    static let ymdhm: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = utc; d.dateFormat = "yyyy-MM-dd HH:mm"
        return d
    }()
    static let hm: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier: "en_US_POSIX"); d.timeZone = utc; d.dateFormat = "HH:mm"
        return d
    }()

    static func withTime(_ day: Date, _ h: Int, _ m: Int) -> Date? {
        var c = calendar.dateComponents([.year, .month, .day], from: day)
        c.hour = h; c.minute = m
        return calendar.date(from: c)
    }

    static func make(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) -> Date? {
        guard (1950...2100).contains(y), (1...12).contains(m), (1...31).contains(d) else { return nil }
        var c = DateComponents(); c.year = y; c.month = m; c.day = d; c.hour = hour
        guard let date = calendar.date(from: c), calendar.component(.day, from: date) == d else { return nil }
        return date
    }

    /// "2026-12-10", "2026/12/10", "20261210"
    static func parseYMD(_ s: String) -> Date? {
        let t = s.trimmed
        if t.count == 8, let v = Int(t) { return make(v / 10000, (v / 100) % 100, v % 100) }
        let p = t.split(whereSeparator: { $0 == "-" || $0 == "/" || $0 == "." }).compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return make(p[0], p[1], p[2])
    }

    static func daysBetween(_ a: Date, _ b: Date) -> Double { abs(a.timeIntervalSince(b)) / 86400 }

    /// Valori data/ora letti da database (epoch, reference date, testo)
    static func fromAny(_ v: Any?) -> Date? {
        if let d = v as? Double { return fromNumber(d) }
        guard let s = (v as? String)?.trimmed, !s.isEmpty else { return nil }
        if let d = Double(s), !s.contains("-") { 
            if s.count == 8, let x = Int(s) { return make(x / 10000, (x / 100) % 100, x % 100) }
            return fromNumber(d)
        }
        let clean = s.replacingOccurrences(of: "T", with: " ")
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.timeZone = utc
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        if clean.count >= 19, let d = df.date(from: String(clean.prefix(19))) { return d }
        df.dateFormat = "yyyy-MM-dd HH:mm"
        if clean.count >= 16, let d = df.date(from: String(clean.prefix(16))) { return d }
        df.dateFormat = "yyyy-MM-dd"
        if clean.count >= 10, let d = df.date(from: String(clean.prefix(10))) { return d }
        return nil
    }

    private static func fromNumber(_ v: Double) -> Date? {
        var x = v
        if x > 1e12 { x /= 1000 }                         // millisecondi
        if x >= 9.5e8 { return Date(timeIntervalSince1970: x) }          // epoch Unix
        if x > 1e8 { return Date(timeIntervalSinceReferenceDate: x) }    // epoch Apple (2001)
        return nil
    }
}

func editDistance(_ a: String, _ b: String) -> Int {
    let x = Array(a), y = Array(b)
    if x.isEmpty { return y.count }; if y.isEmpty { return x.count }
    var prev = Array(0...y.count), cur = [Int](repeating: 0, count: y.count + 1)
    for i in 1...x.count {
        cur[0] = i
        for j in 1...y.count {
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
        }
        swap(&prev, &cur)
    }
    return prev[y.count]
}

enum Bands {
    static let all = ["2190m", "630m", "160m", "80m", "60m", "40m", "30m", "20m", "17m", "15m", "12m", "10m",
                      "6m", "4m", "2m", "1.25m", "70cm", "23cm", "13cm", "3cm"]
    static let ranges: [(Double, Double, String)] = [
        (0.1357, 0.1378, "2190m"), (0.472, 0.479, "630m"), (1.8, 2.0, "160m"), (3.5, 4.0, "80m"),
        (5.06, 5.45, "60m"), (7.0, 7.3, "40m"), (10.1, 10.15, "30m"), (14.0, 14.35, "20m"),
        (18.068, 18.168, "17m"), (21.0, 21.45, "15m"), (24.89, 24.99, "12m"), (28.0, 29.7, "10m"),
        (50.0, 54.0, "6m"), (70.0, 71.0, "4m"), (144.0, 148.0, "2m"), (222.0, 225.0, "1.25m"),
        (420.0, 450.0, "70cm"), (1240.0, 1300.0, "23cm"), (2300.0, 2450.0, "13cm"), (10000.0, 10500.0, "3cm")
    ]
    static func band(forMHz f: Double) -> String? {
        if let b = ranges.first(where: { f >= $0.0 && f <= $0.1 }) { return b.2 }
        if f > 1000, let b = ranges.first(where: { f / 1000 >= $0.0 && f / 1000 <= $0.1 }) { return b.2 }   // kHz
        return nil
    }
    static func normalize(_ raw: String) -> String? {
        var s = raw.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
        for suf in ["meters", "meter", "metri", "mtrs", "mtr", "mt"] where s.hasSuffix(suf) {
            s = String(s.dropLast(suf.count)) + "m"; break
        }
        if all.contains(s) { return s }
        if let f = Double(s) { return band(forMHz: f) }
        return nil
    }
    static func fromLog(bandText: String, freq: Double?) -> String {
        if let b = normalize(bandText) { return b }
        if let f = freq, f > 0 { return band(forMHz: f > 1_000_000 ? f / 1_000_000 : f) ?? "" }
        return ""
    }
}

enum Modes {
    static let phone: Set<String> = ["SSB", "USB", "LSB", "AM", "FM", "PHONE", "DV", "C4FM", "DSTAR", "DMR", "DIGITALVOICE"]
    static let common = ["SSB", "CW", "FT8", "FT4", "RTTY", "PSK31", "JT65", "Q65", "MSK144", "JS8", "SSTV", "FM", "AM"]
    static func isPhone(_ m: String) -> Bool { phone.contains(m.uppercased()) }
    static func normalize(_ mode: String, sub: String = "") -> String {
        let m = mode.uppercased().trimmed, s = sub.uppercased().trimmed
        if m == "USB" || m == "LSB" { return "SSB" }
        if !s.isEmpty && ["MFSK", "PSK", "DIGITAL", "DATA", "DIGI"].contains(m) { return s }
        return m
    }
}
