import Foundation
import Security

// MARK: - Portachiavi (chiave QRZ e password LoTW)

enum Keychain {
    static let service = "it.iu6cws.qslorganizer"
    static let account = "credentials"          // UNA sola voce per tutte le credenziali = una sola richiesta
    private static var cache: [String: String]? = nil

    private static func loadAll() -> [String: String] {
        if let c = cache { return c }
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service,
                                  kSecAttrAccount: account, kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]
        var out: AnyObject?
        var dict: [String: String] = [:]
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
           let j = try? JSONDecoder().decode([String: String].self, from: d) { dict = j }
        cache = dict
        return dict
    }

    private static func saveAll(_ dict: [String: String]) {
        cache = dict
        let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
        guard let data = try? JSONEncoder().encode(dict) else { return }
        let upd: [CFString: Any] = [kSecValueData: data]
        if SecItemUpdate(base as CFDictionary, upd as CFDictionary) == errSecItemNotFound {
            var add = base
            add[kSecValueData] = data
            add[kSecAttrLabel] = "QSL Organizer – QRZ / LoTW / eQSL"
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func get(_ key: String) -> String { loadAll()[key] ?? "" }

    static func set(_ value: String, _ key: String) {
        var d = loadAll()
        if d[key] == value { return }
        d[key] = value.isEmpty ? nil : value
        saveAll(d)
    }
}

// MARK: - Cache dei download (evita di riscaricare tutto a ogni avvio)

enum LogCache {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QSLOrganizer", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static func url(_ name: String) -> URL { dir.appendingPathComponent(name + ".adi") }

    static func fresh(_ name: String, maxAge: TimeInterval = 24 * 3600) -> Data? {
        let u = url(name)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: u.path),
              let mod = attrs[.modificationDate] as? Date, Date().timeIntervalSince(mod) < maxAge else { return nil }
        return try? Data(contentsOf: u)
    }
    static func save(_ data: Data, _ name: String) { try? data.write(to: url(name)) }
    static func age(_ name: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url(name).path))?[.modificationDate] as? Date
    }
}

private func formBody(_ params: [(String, String)]) -> Data { Data(strictQuery(params).utf8) }

/// Query string con codifica rigorosa (solo lettere, numeri e -._~ restano in chiaro):
/// evita problemi con password che contengono + & # % ; = spazi ecc.
func strictQuery(_ params: [(String, String)]) -> String {
    var allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    allowed.insert(charactersIn: "-._~")
    return params.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }
        .joined(separator: "&")
}

/// Testo leggibile di una pagina HTML di errore (per capire cosa risponde il server)
func htmlSnippet(_ html: String, max: Int = 160) -> String {
    var t = html.replacingOccurrences(of: "(?s)<script.*?</script>|<style.*?</style>", with: " ", options: .regularExpression)
    t = t.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
    t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmed
    return String(t.prefix(max))
}

// MARK: - QRZ.com Logbook API

enum QRZReader {
    static func load(key: String, force: Bool) async throws -> [LogQSO] {
        let k = key.trimmed
        guard !k.isEmpty else { throw AppError.msg(L.t("Chiave API QRZ mancante", "QRZ API key missing")) }
        if !force, let cached = LogCache.fresh("qrz") { return ADIFReader.parse(cached).compactMap(ADIFReader.toQSO) }

        var all: [[String: String]] = []
        var after = 0
        let pageSize = 500
        for _ in 0..<400 {                                   // max 200.000 QSO
            var req = URLRequest(url: URL(string: "https://logbook.qrz.com/api")!)
            req.httpMethod = "POST"
            req.timeoutInterval = 90
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("QSLOrganizer/1.0 (IU6CWS)", forHTTPHeaderField: "User-Agent")
            req.httpBody = formBody([("KEY", k), ("ACTION", "FETCH"), ("OPTION", "MAX:\(pageSize),AFTERLOGID:\(after)")])
            let (data, _) = try await URLSession.shared.data(for: req)
            let body = String(decoding: data, as: UTF8.self)

            // Campi prima di "ADIF=" (l'ADIF può contenere '&')
            let head: String, adifPart: String
            if let r = body.range(of: "ADIF=") { head = String(body[..<r.lowerBound]); adifPart = String(body[r.upperBound...]) }
            else { head = body; adifPart = "" }
            var fields: [String: String] = [:]
            for kv in head.split(separator: "&") {
                let p = kv.split(separator: "=", maxSplits: 1).map(String.init)
                if p.count == 2 { fields[p[0].uppercased()] = p[1].removingPercentEncoding ?? p[1] }
            }
            if fields["RESULT"] != "OK" {
                let reason = fields["REASON"] ?? ""
                if all.isEmpty && !reason.lowercased().contains("no log") && !reason.lowercased().contains("not found") {
                    throw AppError.msg("QRZ: " + (reason.isEmpty ? L.t("risposta non valida", "invalid response") : reason))
                }
                break
            }
            var adif = adifPart
            if adif.contains("%3C") || adif.contains("%3c") { adif = adif.removingPercentEncoding ?? adif }
            adif = adif.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                       .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&amp;", with: "&")
            let recs = ADIFReader.parse(Data(adif.utf8))
            all += recs
            let maxID = recs.compactMap { Int($0["APP_QRZLOG_LOGID"] ?? "") }.max()
                ?? (fields["LOGIDS"] ?? "").split(separator: ",").compactMap { Int($0) }.max()
            guard recs.count >= pageSize, let m = maxID, m > after else { break }
            after = m
        }
        LogCache.save(Data(toADIF(all).utf8), "qrz")
        return all.compactMap(ADIFReader.toQSO)
    }
}

// MARK: - LoTW (ARRL Logbook of the World)

enum LoTWReader {
    static func load(user: String, password: String, force: Bool) async throws -> [LogQSO] {
        let u = user.trimmed, p = password.trimmingCharacters(in: .newlines)
        guard !u.isEmpty, !p.isEmpty else { throw AppError.msg(L.t("Utente o password LoTW mancanti", "LoTW user or password missing")) }
        if !force, let cached = LogCache.fresh("lotw") { return ADIFReader.parse(cached).compactMap(ADIFReader.toQSO) }

        let query = strictQuery([("login", u), ("password", p), ("qso_query", "1"), ("qso_qsl", "no"),
                                 ("qso_qsldetail", "yes"), ("qso_startdate", "1945-01-01")])
        let url = URL(string: "https://lotw.arrl.org/lotwuser/lotwreport.adi?" + query)!
        var req = URLRequest(url: url)
        req.timeoutInterval = 900                               // LoTW può essere molto lento con log grandi
        req.setValue("QSLOrganizer/1.0 (IU6CWS)", forHTTPHeaderField: "User-Agent")
        var data = Data(), text = ""
        for attempt in 0..<5 {
            (data, _) = try await URLSession.shared.data(for: req)
            text = String(decoding: data, as: UTF8.self)
            // "Page Request Limit": LoTW sta ancora servendo una richiesta precedente → aspetta e riprova
            guard text.range(of: "Page Request Limit", options: .caseInsensitive) != nil, attempt < 4 else { break }
            try await Task.sleep(nanoseconds: UInt64(45 + attempt * 30) * 1_000_000_000)
        }
        guard text.range(of: "<eoh>", options: .caseInsensitive) != nil else {
            if text.range(of: "password incorrect", options: .caseInsensitive) != nil {
                throw AppError.msg(L.t("LoTW risponde: utente/password errati. Usa utente e password del sito lotw.arrl.org (non quelli di TQSL); l'utente è di solito il nominativo.",
                                       "LoTW says: username/password incorrect. Use the lotw.arrl.org website login (not TQSL); the username is usually the callsign."))
            }
            throw AppError.msg("LoTW: " + htmlSnippet(text))
        }
        LogCache.save(data, "lotw")
        return ADIFReader.parse(data).compactMap(ADIFReader.toQSO)
    }
}

// MARK: - eQSL.cc (inbox: QSL elettroniche ricevute)

enum EQSLReader {
    static func load(user: String, password: String, nickname: String, force: Bool) async throws -> [LogQSO] {
        let u = user.trimmed
        guard !u.isEmpty, !password.isEmpty else { throw AppError.msg(L.t("Utente o password eQSL mancanti", "eQSL user or password missing")) }
        if !force, let cached = LogCache.fresh("eqsl") { return ADIFReader.parse(cached).compactMap(ADIFReader.toQSO) }

        var params = [("UserName", u), ("Password", password.trimmingCharacters(in: .newlines)), ("RcvdSince", "190001010000")]
        if !nickname.trimmed.isEmpty { params.append(("QTHNickname", nickname.trimmed)) }
        let url = URL(string: "https://www.eqsl.cc/qslcard/DownloadInBox.cfm?" + strictQuery(params))!
        var req = URLRequest(url: url)
        req.timeoutInterval = 180
        req.setValue("QSLOrganizer/1.0 (IU6CWS)", forHTTPHeaderField: "User-Agent")
        let (page, _) = try await URLSession.shared.data(for: req)
        let html = String(decoding: page, as: UTF8.self)

        // La pagina contiene il link al file .adi generato
        let re = try NSRegularExpression(pattern: "downloadedfiles/([A-Za-z0-9_\\-]+\\.adi)", options: .caseInsensitive)
        guard let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let r = Range(m.range(at: 1), in: html) else {
            if html.range(of: "no log entries", options: .caseInsensitive) != nil
                || html.range(of: "You have no", options: .caseInsensitive) != nil { return [] }
            throw AppError.msg("eQSL: " + htmlSnippet(html))
        }
        var fileReq = URLRequest(url: URL(string: "https://www.eqsl.cc/downloadedfiles/" + String(html[r]))!)
        fileReq.timeoutInterval = 180
        let (data, _) = try await URLSession.shared.data(for: fileReq)
        LogCache.save(data, "eqsl")
        return ADIFReader.parse(data).compactMap(ADIFReader.toQSO)
    }
}

/// Rigenera un ADIF dai record (per la cache QRZ)
func toADIF(_ recs: [[String: String]]) -> String {
    var s = "QSL Organizer cache\n<EOH>\n"
    for r in recs {
        for (k, v) in r { s += "<\(k):\(v.utf8.count)>\(v) " }
        s += "<EOR>\n"
    }
    return s
}

/// Unisce più log togliendo i QSO doppi (stesso nominativo, banda e modo entro 2 minuti)
func mergeLogs(_ sources: [[LogQSO]]) -> [LogQSO] {
    var out: [LogQSO] = []
    var index: [String: [Int]] = [:]
    for src in sources {
        for q in src {
            let key = "\(Parser.baseCall(q.call))|\(q.band)|\(Modes.isPhone(q.mode) ? "SSB" : q.mode)"
            if let idxs = index[key], let j = idxs.first(where: { abs(out[$0].date.timeIntervalSince(q.date)) <= 120 }) {
                if out[j].country.isEmpty && !q.country.isEmpty { out[j].country = q.country }
                continue
            }
            index[key, default: []].append(out.count)
            out.append(q)
        }
    }
    return out
}
