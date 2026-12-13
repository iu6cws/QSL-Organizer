import Foundation
import CoreGraphics

struct OCRLine { var text: String; var height: CGFloat }

struct ParsedInfo {
    var calls: [String] = []
    var dates: [Date] = []
    var bands: [String] = []
    var modes: [String] = []
    var time: (Int, Int)? = nil
    var words: [String] = []
    var weakDates: [Date] = []    // date ricostruite da caselle separate (G / M / A): usate solo per confermare col log      // parole grandi lette sulla QSL (per riconoscere nominativi letti male)
}

enum Parser {
    static let callRegex = try! NSRegularExpression(pattern:
        "^(?:[A-Z0-9]{1,3}/)?(?:[A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z])[0-9]{1,4}[A-Z]{1,4}(?:/[A-Z0-9]{1,4})?$")
    static let locatorRegex = try! NSRegularExpression(pattern: "^[A-R]{2}[0-9]{2}[A-X]{2}(?:[0-9]{2})?$")

    /// parola sulla QSL -> modo (in ordine di priorità)
    static let modeWords: [(String, String)] = [
        ("FT8", "FT8"), ("FT-8", "FT8"), ("PT8", "FT8"), ("FTB", "FT8"), ("F18", "FT8"), ("FI8", "FT8"),
        ("PT4", "FT4"), ("F14", "FT4"), ("FI4", "FT4"), ("FT4", "FT4"), ("FT-4", "FT4"), ("JT65", "JT65"), ("JT9", "JT9"),
        ("Q65", "Q65"), ("MSK144", "MSK144"), ("FST4", "FST4"), ("JS8", "JS8"), ("RTTY", "RTTY"),
        ("PSK31", "PSK31"), ("BPSK31", "PSK31"), ("PSK63", "PSK63"), ("PSK", "PSK"), ("OLIVIA", "OLIVIA"),
        ("SSTV", "SSTV"), ("MFSK", "MFSK"), ("HELL", "HELL"), ("CW", "CW"), ("A1A", "CW"),
        ("SSB", "SSB"), ("USB", "SSB"), ("LSB", "SSB"), ("J3E", "SSB"), ("PHONE", "SSB"), ("FONIA", "SSB"),
        ("FM", "FM"), ("AM", "AM")
    ]
    static let months: [String: Int] = [
        "JAN": 1, "FEB": 2, "MAR": 3, "APR": 4, "MAY": 5, "JUN": 6, "JUL": 7, "AUG": 8, "SEP": 9, "OCT": 10,
        "NOV": 11, "DEC": 12, "GEN": 1, "MAG": 5, "GIU": 6, "LUG": 7, "AGO": 8, "SET": 9, "OTT": 10, "DIC": 12,
        "ENE": 1, "ABR": 4, "MAI": 5, "OKT": 10, "DEZ": 12, "FEV": 2, "AVR": 4
    ]

    static func has(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    static func normalizeToken(_ t: String) -> String {
        let s = t.uppercased().replacingOccurrences(of: "Ø", with: "0").replacingOccurrences(of: "∅", with: "0")
        return s.trimmingCharacters(in: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "/")).inverted)
    }

    /// IK6ABC/P -> IK6ABC, EA8/IK6ABC -> IK6ABC
    static func baseCall(_ c: String) -> String {
        let parts = c.uppercased().split(separator: "/").map(String.init)
        guard parts.count > 1 else { return c.uppercased() }
        return parts.filter { $0.rangeOfCharacter(from: .decimalDigits) != nil && $0.rangeOfCharacter(from: .letters) != nil }
            .max(by: { $0.count < $1.count }) ?? c.uppercased()
    }

    static func isCall(_ s: String, own: String) -> Bool {
        guard s.count >= 3, s.count <= 14, has(callRegex, s), !has(locatorRegex, s) else { return false }
        if !own.isEmpty && baseCall(s) == baseCall(own) { return false }
        if modeWords.contains(where: { $0.0 == s }) { return false }
        return true
    }

    static func tokens(_ line: String) -> [String] {
        // "www.PC2K.nl" → "www PC2K nl" (ma "14.074" resta intero)
        let line = line.replacingOccurrences(of: "(?<!\\d)\\.|\\.(?!\\d)", with: " ", options: .regularExpression)
        return line.split(whereSeparator: { " \t,;:|".contains($0) }).map { normalizeToken(String($0)) }.filter { !$0.isEmpty }
    }

    /// Nominativi trovati, ordinati per "peso" (testo più grande = più probabile)
    static func callCandidates(_ lines: [OCRLine], own: String) -> [String] {
        var score: [String: CGFloat] = [:]
        for line in lines {
            let toks = tokens(line.text)
            for (i, t) in toks.enumerated() {
                if isCall(t, own: own) {
                    score[t, default: 0] += line.height + 0.01
                } else if i + 1 < toks.count, t.count <= 3, t.rangeOfCharacter(from: .decimalDigits) != nil,
                          toks[i + 1].count <= 4, toks[i + 1].allSatisfy({ $0.isLetter }), !has(locatorRegex, t) {
                    let j = t + toks[i + 1]       // es. "IK6 ABC"
                    if isCall(j, own: own) && !isCall(toks[i + 1], own: own) {
                        score[j, default: 0] += (line.height + 0.01) * 0.5
                    }
                }
            }
        }
        return score.sorted { $0.value > $1.value }.map { $0.key }
    }

    /// Tutte le "parole" alfanumeriche (3-10 caratteri) con l'altezza del testo: servono a
    /// ritrovare nel log nominativi letti male dall'OCR (F4NGC letto "FANGC", N1SK letto "NISK")
    static func looseTokens(_ lines: [OCRLine]) -> [(String, CGFloat, Bool)] {
        var out: [(String, CGFloat, Bool)] = []
        for line in lines {
            let toks = tokens(line.text)
            for (i, t) in toks.enumerated() where t.count >= 3 && t.count <= 10 {
                let afterDE = i > 0 && (toks[i - 1] == "DE" || toks[i - 1] == "FROM")
                out.append((t, line.height, afterDE))
                // "N1SK/P" → anche "N1SK"
                if t.contains("/") { for p in t.split(separator: "/") where p.count >= 3 { out.append((String(p), line.height, afterDE)) } }
            }
        }
        return out
    }

    static func year(_ s: String) -> Int? {
        guard var y = Int(s) else { return nil }
        if s.count == 2 {
            y += 2000
            if y > Calendar.current.component(.year, from: Date()) + 1 { y -= 100 }
        }
        return y
    }

    static func dates(in text: String) -> [Date] {
        var T = fixDigits(text.uppercased().replacingOccurrences(of: "Ø", with: "0"))
        // "2018 -03-07", "07 / 03 / 2018" → spazi attorno ai separatori tolti
        T = T.replacingOccurrences(of: "(?<=\\d)[ \\t]*([-./])[ \\t]*(?=\\d)", with: "$1", options: .regularExpression)
        var out: [Date] = []
        func each(_ pattern: String, _ f: ([String]) -> Date?) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            for m in re.matches(in: T, range: NSRange(T.startIndex..., in: T)) {
                var g: [String] = []
                for k in 1..<m.numberOfRanges {
                    if let r = Range(m.range(at: k), in: T) { g.append(String(T[r])) } else { g.append("") }
                }
                if let d = f(g) { out.append(d) }
            }
        }
        // 2026-12-10
        each("(?<!\\d)(\\d{4})[-./](\\d{1,2})[-./](\\d{1,2})(?!\\d)") { g in
            DateUtil.make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0)
        }
        // 2026-12-07152 (data seguita da cifre dell'ora lette male)
        each("(?<!\\d)((?:19|20)\\d{2})[-./](\\d{2})[-./](\\d{2})") { g in
            DateUtil.make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0)
        }
        // 2026-12-1219:18 (data attaccata all'ora) e "2026 12 03" (colonne Anno Mese Giorno)
        each("(?<!\\d)((?:19|20)\\d{2})[-./](\\d{2})[-./](\\d{2})(?=\\d{1,2}:)") { g in
            DateUtil.make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0)
        }
        each("(?<![\\d.,])((?:19|20)\\d{2})\\s+(\\d{1,2})\\s+(\\d{1,2})(?![\\d.,])") { g in
            DateUtil.make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0)
        }
        // 10/12/2026 (europeo), 12/10/2026 se il secondo numero > 12 (USA)
        each("(?<![\\d.,]|\\d[-./])(\\d{1,2})[-./ ](\\d{1,2})[-./ ](\\d{4}|\\d{2})(?![\\d.,:])") { g in
            guard let a = Int(g[0]), let b = Int(g[1]), let y = year(g[2]) else { return nil }
            if b > 12 && a <= 12 { return DateUtil.make(y, a, b) }
            return DateUtil.make(y, b, a)
        }
        // 10 DEC 2026, 10-Dec-26, 28 de Febrero de 2025, 20th August 2025
        each("(?<![A-Z\\d])(\\d{1,2})(?:ST|ND|RD|TH)?(?:\\s+(?:DE|DEL|DI|OF)\\s+|[- ./]?)([A-Z]{3})[A-Z]*(?:\\s+(?:DE|DEL|DI|OF)\\s+|[- ./,]*)(\\d{4}|\\d{2})(?!\\d)") { g in
            guard let d = Int(g[0]), let m = months[g[1]], let y = year(g[2]) else { return nil }
            return DateUtil.make(y, m, d)
        }
        // DEC 10, 2026 · August 14-20, 2025 · August 20th, 2025
        each("(?<![A-Z])([A-Z]{3})[A-Z]*\\.?[ ]+(\\d{1,2})(?:ST|ND|RD|TH)?(?:\\s?-\\s?\\d{1,2})?,?[ ]+(\\d{4})(?!\\d)") { g in
            guard let m = months[g[0]], let d = Int(g[1]), let y = Int(g[2]) else { return nil }
            return DateUtil.make(y, m, d)
        }
        // 20261210
        each("(?<!\\d)((?:19|20)\\d{2})(\\d{2})(\\d{2})(?!\\d)") { g in
            DateUtil.make(Int(g[0]) ?? 0, Int(g[1]) ?? 0, Int(g[2]) ?? 0)
        }
        let limit = Date().addingTimeInterval(2 * 86400)
        var seen = Set<String>()
        return out.filter { $0 <= limit && seen.insert(DateUtil.string($0)).inserted }
    }

    /// Ora del QSO (UTC): "1432 UTC", "14:32z", "14:32"
    static func time(in text: String) -> (Int, Int)? {
        let T = text.uppercased()
        for p in ["\\d{4}[-./]\\d{2}[-./]\\d{2}[ T]?([01]\\d|2[0-3]):?([0-5]\\d)",
                  "(?<![\\d.,])([01]\\d|2[0-3])[:.H]?([0-5]\\d)\\s?(?:UTC|GMT|UT|Z)(?![A-Z])",
                  "(?<![\\d.,:])([01]?\\d|2[0-3]):([0-5]\\d)(?::[0-5]\\d)?(?![\\d:])"] {
            guard let re = try? NSRegularExpression(pattern: p),
                  let m = re.firstMatch(in: T, range: NSRange(T.startIndex..., in: T)),
                  let r1 = Range(m.range(at: 1), in: T), let r2 = Range(m.range(at: 2), in: T),
                  let h = Int(T[r1]), let mi = Int(T[r2]) else { continue }
            return (h, mi)
        }
        return nil
    }

    /// "I4.074" → "14.074", "7O74" → "7074" (lettere lette al posto di cifre)
    static func fixDigits(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "(?<![A-Z0-9])[IL](?=\\d)", with: "1", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<=\\d)[O](?=[\\d.,])", with: "0", options: .regularExpression)
        t = t.replacingOccurrences(of: "(?<=[\\d.,])[O](?=\\d)", with: "0", options: .regularExpression)
        return t
    }

    /// Date in caselle separate: "08" "12" "18" su righe diverse (D M Y, Y M D o M D Y)
    static func weakDates(_ lines: [OCRLine]) -> [Date] {
        let nums = lines.compactMap { l -> String? in
            let t = l.text.trimmed
            return t.range(of: "^\\d{1,4}$", options: .regularExpression) != nil ? t : nil
        }
        guard nums.count >= 3 else { return [] }
        let limit = Date().addingTimeInterval(2 * 86400)
        var out: [Date] = []
        for i in 0...(nums.count - 3) {
            let a = nums[i], b = nums[i + 1], c = nums[i + 2]
            guard let ai = Int(a), let bi = Int(b), let ci = Int(c) else { continue }
            var cands: [Date?] = []
            if let y = year(c), c.count == 2 || c.count == 4 {
                cands.append(DateUtil.make(y, bi, ai))     // D M Y
                cands.append(DateUtil.make(y, ai, bi))     // M D Y
            }
            if let y = year(a), a.count == 2 || a.count == 4 { cands.append(DateUtil.make(y, bi, ci)) }   // Y M D
            for case let d? in cands where d <= limit && !out.contains(d) { out.append(d) }
            _ = ci
        }
        return out
    }

    static func bands(in text: String) -> [String] {
        let T = fixDigits(text.uppercased())
        var out: [String] = []
        func scan(_ pattern: String, _ f: ([String]) -> String?) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            for m in re.matches(in: T, range: NSRange(T.startIndex..., in: T)) {
                var g: [String] = []
                for k in 1..<m.numberOfRanges {
                    if let r = Range(m.range(at: k), in: T) { g.append(String(T[r])) } else { g.append("") }
                }
                if let b = f(g), !out.contains(b) { out.append(b) }
            }
        }
        // 20m, 20 M, 70CM, 40 MTRS
        scan("(?<![\\d.,A-Z])(\\d{1,4}(?:[.,]\\d{1,2})?)\\s?(METERS|METER|METRI|MTRS|MTR|MT|CM|M)(?![A-Z])") { g in
            Bands.normalize(g[0] + (g[1] == "CM" ? "cm" : "m"))
        }
        // 14.074 MHz, 7074 kHz
        scan("(?<![\\d.,])(\\d{1,5}[.,]\\d{1,6})(?![\\d.,])\\s?(MHZ|KHZ)?") { g in
            guard let v = Double(g[0].replacingOccurrences(of: ",", with: ".")) else { return nil }
            return Bands.band(forMHz: g[1] == "KHZ" ? v / 1000 : v)
        }
        scan("(?<![\\d.,])(\\d{3,6})\\s?(KHZ|MHZ)") { g in
            guard let v = Double(g[0]) else { return nil }
            return Bands.band(forMHz: g[1] == "KHZ" ? v / 1000 : v)
        }
        return out
    }

    static func modes(in lines: [OCRLine]) -> [String] {
        var set = Set<String>()
        for l in lines {
            for t in tokens(l.text) { for p in t.split(separator: "/") { set.insert(String(p)) } }
        }
        var out: [String] = []
        for (w, m) in modeWords where set.contains(w) && !out.contains(m) { out.append(m) }
        return out
    }

    static let awardWords: Set<String> = ["AWARD", "AWARDS", "DIPLOMA", "DIPLOME", "DIPLOM", "CERTIFICATE", "CERTIFICATO",
                                          "CERTIFICADO", "CERTIFICAT", "URKUNDE", "ATTESTATO", "TROPHY", "TROFEO", "PLAQUE",
                                          "BRONZE", "SILVER", "GOLD", "PLATINUM", "ENDORSEMENT", "CERTIFY", "CERTIFIES",
                                          "PRESENTED", "AWARDED", "CONGRATULATIONS", "DIPLOMI", "PREMIO"]
    static let qslWords: Set<String> = ["QSL", "QSO", "TNX", "PSE", "CONFIRMING", "RST", "UTC", "RIG", "ANT"]

    /// true se il documento sembra un diploma e non una QSL
    static func isAward(_ lines: [OCRLine], own: String = "") -> Bool {
        let maxH = lines.map(\.height).max() ?? 0
        var keyword = false, keywordTall = false, qsl = 0, ownBig = false
        let ownBase = own.isEmpty ? "" : baseCall(own)
        for l in lines {
            let toks = Set(tokens(l.text))
            if !ownBase.isEmpty && l.height >= maxH * 0.75 && toks.contains(where: { baseCall($0) == ownBase }) { ownBig = true }
            if !toks.isDisjoint(with: awardWords) {
                keyword = true
                if l.height >= maxH * 0.5 { keywordTall = true }
            }
            qsl += toks.intersection(qslWords).count
        }
        // Sul diploma il nominativo più grande è il mio; sulla QSL è quello del corrispondente
        return keywordTall || (keyword && qsl < 2) || (ownBig && qsl < 2)
    }

    static let genericAwardWords: Set<String> = ["CERTIFICATE", "CERTIFICATO", "DIPLOMA", "DIPLOME", "AWARD", "OF", "THE",
        "RECOGNITION", "ACHIEVEMENT", "THIS", "IS", "TO", "CERTIFY", "PRESENTED", "IN", "AND", "FOR", "URKUNDE", "ATTESTATO"]
    static let keepUpper: Set<String> = ["ARI", "ORARI", "DX", "DXCC", "IOTA", "QRP", "CQ", "ARRL", "RSGB", "DARC", "URE", "REF",
        "ITU", "IARU", "WAE", "WAC", "WAS", "WAZ", "WPX", "SOTA", "POTA", "WFF", "HF", "VHF", "UHF", "FT8", "FT4", "CW", "SSB",
        "RTTY", "DIG", "EU", "USA", "UK", "QSO", "QSL", "AGCW", "EPC", "EUDXF", "WAIP", "DCI", "IIA", "WWFF", "SKCC", "FOC"]

    static func niceCase(_ s: String) -> String {
        guard s == s.uppercased(), s.count > 6 else { return s }
        let roman = try! NSRegularExpression(pattern: "^(?=[IVXLC]+$)C{0,3}(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$")
        return s.split(separator: " ").map { w -> String in
            let t = String(w)
            if keepUpper.contains(t) || has(roman, t) || t.rangeOfCharacter(from: .decimalDigits) != nil { return t }
            return t.lowercased().capitalized
        }.joined(separator: " ")
    }

    /// Nome del diploma: la riga con "Award/Diploma…" più un nome proprio, altrimenti la più grande
    static func awardName(_ lines: [OCRLine], own: String) -> String {
        let ownBase = own.isEmpty ? "" : baseCall(own)
        let useful = lines.filter { l in
            let t = l.text.trimmed
            guard t.count >= 3, t.count <= 70, t.rangeOfCharacter(from: .letters) != nil else { return false }
            let toks = tokens(t)
            if !ownBase.isEmpty && toks.contains(where: { baseCall($0) == ownBase }) && toks.count <= 2 { return false }
            return true
        }
        guard let maxH = useful.map(\.height).max() else { return "" }
        func specific(_ l: OCRLine) -> Bool {
            tokens(l.text).contains { !genericAwardWords.contains($0) && $0.count >= 3 && $0.rangeOfCharacter(from: .letters) != nil }
        }
        func keyword(_ l: OCRLine) -> Bool { !Set(tokens(l.text)).isDisjoint(with: awardWords) }
        let byHeight = useful.sorted { $0.height > $1.height }
        let pick = byHeight.first { keyword($0) && specific($0) && $0.height >= maxH * 0.25 }
            ?? byHeight.first { specific($0) && $0.height >= maxH * 0.6 }
            ?? byHeight.first
        var name = (pick?.text ?? "")
            .components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: " ")
            .split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        if name.count > 60 { name = String(name.prefix(60)).trimmed }
        return niceCase(name)
    }

    static func parse(_ lines: [OCRLine], own: String) -> ParsedInfo {
        let text = lines.map(\.text).joined(separator: "\n")
        let maxH = lines.map(\.height).max() ?? 0
        let ownBase = own.isEmpty ? "" : baseCall(own)
        var words: [String] = []
        for (w, h, afterDE) in looseTokens(lines) where (h >= maxH * 0.45 || afterDE) && w.count >= 3 && w.count <= 8
            && w.rangeOfCharacter(from: .letters) != nil && baseCall(w) != ownBase && !words.contains(w) {
            words.append(w)
        }
        return ParsedInfo(calls: callCandidates(lines, own: own), dates: dates(in: text),
                          bands: bands(in: text), modes: modes(in: lines), time: time(in: text), words: words,
                          weakDates: weakDates(lines))
    }
}
