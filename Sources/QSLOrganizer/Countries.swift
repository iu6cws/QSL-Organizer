import Foundation

/// Paese dal prefisso del nominativo. Usa cty.dat (se indicato) e poi una tabella interna.
final class PrefixDB {
    private var builtinMap: [String: String] = [:]
    private var ctyMap: [String: String] = [:]
    private var ctyExact: [String: String] = [:]
    private(set) var ctyLoaded = 0

    init() {
        for (name, list) in Self.builtin { for p in list { for x in Self.expand(p) { builtinMap[x] = name } } }
    }

    static func expand(_ s: String) -> [String] {
        let parts = s.split(separator: "-").map(String.init)
        guard parts.count == 2, parts[0].count == parts[1].count else { return [s] }
        let a = Array(parts[0]), b = Array(parts[1])
        let diff = (0..<a.count).filter { a[$0] != b[$0] }
        guard diff.count == 1, let i = diff.first, let x = a[i].asciiValue, let y = b[i].asciiValue, x <= y else { return [s] }
        return (x...y).map { c in var t = a; t[i] = Character(UnicodeScalar(c)); return String(t) }
    }

    func loadCty(path: String) {
        ctyMap = [:]; ctyExact = [:]; ctyLoaded = 0
        guard !path.isEmpty, let data = FileManager.default.contents(atPath: path) else { return }
        let txt = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        for rec in txt.components(separatedBy: ";") {
            let f = rec.components(separatedBy: ":")
            guard f.count >= 9 else { continue }
            let name = f[0].trimmed
            var list = f[8...].joined(separator: ":").components(separatedBy: ",")
            list.append(f[7])
            for raw in list {
                var p = raw.trimmed.replacingOccurrences(of: "*", with: "")
                if let r = p.firstIndex(where: { "([<{~".contains($0) }) { p = String(p[..<r]) }
                p = p.trimmed.uppercased()
                if p.isEmpty { continue }
                if p.hasPrefix("=") { ctyExact[String(p.dropFirst())] = name } else { ctyMap[p] = name }
            }
            ctyLoaded += 1
        }
    }

    func country(for call: String) -> String? {
        if let c = countryExact(call) { return c }
        // OCR: "D07EC" → "DO7EC" (lo 0 nel prefisso è spesso una O)
        let up = call.uppercased()
        let fixed = String(up.prefix(2)).replacingOccurrences(of: "0", with: "O") + up.dropFirst(2)
        return fixed != up ? countryExact(fixed) : nil
    }

    private func countryExact(_ call: String) -> String? {
        let full = call.uppercased().trimmed
        guard !full.isEmpty else { return nil }
        if let e = ctyExact[full] { return normalizeCountry(e) }
        var c = Parser.baseCall(full)
        let parts = full.split(separator: "/").map(String.init)
        if parts.count >= 2, parts[0] != c, parts[0].count <= 4 { c = parts[0] }   // EA8/IK6ABC
        for map in [ctyMap, builtinMap] where !map.isEmpty {
            for n in stride(from: min(c.count, 6), through: 1, by: -1) {
                if let v = map[String(c.prefix(n))] { return normalizeCountry(v) }
            }
        }
        return nil
    }

    static let aliases: [String: String] = [
        "UNITED STATES OF AMERICA": "United States", "USA": "United States", "U.S.A.": "United States",
        "FEDERAL REPUBLIC OF GERMANY": "Germany", "FED. REP. OF GERMANY": "Germany",
        "EUROPEAN RUSSIA": "Russia", "ASIATIC RUSSIA": "Russia",
        "REPUBLIC OF KOREA": "South Korea", "KOREA, REPUBLIC OF": "South Korea", "CZECHIA": "Czech Republic",
        "ITALIA": "Italy", "KALININGRAD": "Russia",
        "SLOVAK REPUBLIC": "Slovakia", "BOSNIA-HERZEGOVINA": "Bosnia-Herzegovina",
        "UNITED STATES": "United States", "CZECH REPUBLIC": "Czech Republic"
    ]

    func normalizeCountry(_ s: String) -> String {
        let t = s.trimmed
        if let a = Self.aliases[t.uppercased()] { return a }
        if t == t.uppercased() { return t.lowercased().capitalized }   // ITALY -> Italy
        return t
    }

    static let builtin: [(String, [String])] = [
        ("Italy", ["I"]), ("Sardinia", ["IS0", "IM0"]), ("African Italy", ["IG9", "IH9"]),
        ("San Marino", ["T7"]), ("Vatican", ["HV"]), ("Malta", ["9H"]),
        ("United States", ["K", "W", "N", "AA-AK"]), ("Alaska", ["KL", "AL", "NL", "WL"]),
        ("Hawaii", ["KH6", "KH7", "AH6", "AH7", "NH6", "NH7", "WH6", "WH7"]),
        ("Puerto Rico", ["KP3", "KP4", "NP3", "NP4", "WP3", "WP4"]), ("US Virgin Islands", ["KP2", "NP2", "WP2"]),
        ("Guam", ["KH2", "AH2", "NH2", "WH2"]),
        ("Canada", ["VA-VG", "VO", "VY", "CF-CK", "CY", "XJ-XO"]), ("Mexico", ["XA-XI", "4A-4C", "6D-6J"]),
        ("Japan", ["JA-JS", "7J-7N", "8J-8N"]), ("Germany", ["DA-DR"]),
        ("Spain", ["EA-EH", "AM-AO"]), ("Balearic Islands", ["EA6-EH6"]), ("Canary Islands", ["EA8-EH8"]),
        ("Ceuta and Melilla", ["EA9-EH9"]), ("France", ["F", "TM", "TH"]), ("Corsica", ["TK"]),
        ("England", ["G", "M", "2E"]), ("Scotland", ["GM", "MM", "2M", "GS", "MS"]),
        ("Wales", ["GW", "MW", "2W", "GC", "MC"]), ("Northern Ireland", ["GI", "MI", "2I", "GN", "MN"]),
        ("Isle of Man", ["GD", "MD", "2D", "GT", "MT"]), ("Jersey", ["GJ", "MJ", "2J", "GH", "MH"]),
        ("Guernsey", ["GU", "MU", "2U", "GP", "MP"]), ("Ireland", ["EI", "EJ"]),
        ("Netherlands", ["PA-PI"]), ("Belgium", ["ON-OT"]), ("Luxembourg", ["LX"]),
        ("Switzerland", ["HB", "HE"]), ("Liechtenstein", ["HB0"]), ("Austria", ["OE"]),
        ("Portugal", ["CQ-CT"]), ("Azores", ["CU", "CQ8", "CR8", "CS8", "CT8"]), ("Madeira", ["CQ3", "CR3", "CS3", "CT3", "CQ9", "CR9"]),
        ("Greece", ["SV-SZ", "J4"]), ("Crete", ["SV9", "SW9", "SX9", "SY9", "SZ9", "J49"]),
        ("Poland", ["SN-SR", "3Z", "HF"]), ("Czech Republic", ["OK", "OL"]), ("Slovakia", ["OM"]), ("Hungary", ["HA", "HG"]),
        ("Romania", ["YO-YR"]), ("Bulgaria", ["LZ"]), ("Croatia", ["9A"]), ("Slovenia", ["S5"]), ("Serbia", ["YT", "YU"]),
        ("Bosnia-Herzegovina", ["E7"]), ("Montenegro", ["4O"]), ("North Macedonia", ["Z3"]), ("Albania", ["ZA"]), ("Kosovo", ["Z6"]),
        ("Denmark", ["OU-OW", "OZ", "5P", "5Q"]), ("Faroe Islands", ["OY"]), ("Greenland", ["OX"]),
        ("Norway", ["LA-LN"]), ("Svalbard", ["JW"]), ("Jan Mayen", ["JX"]), ("Sweden", ["SA-SM", "7S", "8S"]),
        ("Finland", ["OF-OI"]), ("Aland Islands", ["OH0", "OF0", "OG0", "OI0"]),
        ("Estonia", ["ES"]), ("Latvia", ["YL"]), ("Lithuania", ["LY"]),
        ("Ukraine", ["UR-UZ", "EM-EO"]), ("Belarus", ["EU-EW"]), ("Moldova", ["ER"]), ("Russia", ["R", "UA-UI"]),
        ("Turkey", ["TA-TC", "YM"]), ("Cyprus", ["5B", "C4", "H2", "P3"]), ("Iceland", ["TF"]), ("Israel", ["4X", "4Z"]),
        ("Monaco", ["3A"]), ("Andorra", ["C3"]), ("Gibraltar", ["ZB"]), ("Georgia", ["4L"]), ("Armenia", ["EK"]), ("Azerbaijan", ["4J", "4K"]),
        ("China", ["B", "3H-3U", "XS"]), ("Taiwan", ["BM-BQ", "BU-BX"]), ("Hong Kong", ["VR"]), ("Macao", ["XX9"]),
        ("South Korea", ["HL", "DS", "DT", "6K-6N"]), ("India", ["VU", "AT-AW", "8T-8Y"]), ("Indonesia", ["YB-YH", "7A-7I", "8A-8I"]),
        ("Philippines", ["DU-DZ", "4D-4I"]), ("Thailand", ["HS", "E2"]), ("Vietnam", ["3W", "XV"]), ("Malaysia", ["9M", "9W"]),
        ("Singapore", ["9V", "S6"]), ("Kazakhstan", ["UN-UQ"]), ("Uzbekistan", ["UJ-UM"]), ("Kyrgyzstan", ["EX"]),
        ("Tajikistan", ["EY"]), ("Turkmenistan", ["EZ"]), ("Saudi Arabia", ["HZ", "7Z", "8Z"]), ("United Arab Emirates", ["A6"]),
        ("Qatar", ["A7"]), ("Kuwait", ["9K"]), ("Oman", ["A4"]), ("Bahrain", ["A9"]), ("Jordan", ["JY"]), ("Lebanon", ["OD"]),
        ("Iran", ["EP", "EQ"]), ("Iraq", ["YI"]), ("Pakistan", ["AP-AS", "6P-6S"]), ("Sri Lanka", ["4S"]), ("Nepal", ["9N"]),
        ("Mongolia", ["JT-JV"]), ("Bangladesh", ["S2", "S3"]),
        ("Australia", ["VH-VN", "AX"]), ("New Zealand", ["ZL", "ZM"]), ("Fiji", ["3D2"]), ("New Caledonia", ["FK"]), ("French Polynesia", ["FO"]),
        ("South Africa", ["ZR-ZU"]), ("Egypt", ["SU", "6A", "6B"]), ("Morocco", ["CN", "5C-5G"]), ("Algeria", ["7R-7Y"]),
        ("Tunisia", ["3V", "TS"]), ("Libya", ["5A"]), ("Nigeria", ["5N", "5O"]), ("Kenya", ["5Y", "5Z"]), ("Namibia", ["V5"]),
        ("Cape Verde", ["D4"]), ("Senegal", ["6V", "6W"]), ("Ghana", ["9G"]), ("Ethiopia", ["ET"]), ("Tanzania", ["5H", "5I"]),
        ("Uganda", ["5X"]), ("Zimbabwe", ["Z2"]), ("Zambia", ["9I", "9J"]), ("Botswana", ["A2", "8O"]), ("Mauritius", ["3B8"]),
        ("Reunion", ["FR"]), ("Madagascar", ["5R", "5S", "6X"]),
        ("Brazil", ["PP-PY", "ZV-ZZ"]), ("Argentina", ["LO-LW", "AY", "AZ", "L2-L9"]), ("Chile", ["CA-CE", "3G", "XQ", "XR"]),
        ("Uruguay", ["CV-CX"]), ("Paraguay", ["ZP"]), ("Bolivia", ["CP"]), ("Peru", ["OA-OC", "4T"]), ("Ecuador", ["HC", "HD"]),
        ("Colombia", ["HJ", "HK", "5J", "5K"]), ("Venezuela", ["YV-YY", "4M"]),
        ("Cuba", ["CL", "CM", "CO", "T4"]), ("Dominican Republic", ["HI"]), ("Haiti", ["HH", "4V"]), ("Jamaica", ["6Y"]),
        ("Bahamas", ["C6"]), ("Barbados", ["8P"]), ("Trinidad and Tobago", ["9Y", "9Z"]), ("Costa Rica", ["TI", "TE"]),
        ("Panama", ["HO", "HP", "3E", "3F"]), ("Guatemala", ["TG", "TD"]), ("Honduras", ["HQ", "HR"]), ("El Salvador", ["YS", "HU"]),
        ("Nicaragua", ["YN", "H6", "H7"]), ("Aruba", ["P4"]), ("Curacao", ["PJ2"]), ("Bonaire", ["PJ4"]), ("Sint Maarten", ["PJ7"]),
        ("Martinique", ["FM"]), ("Guadeloupe", ["FG"]), ("Bermuda", ["VP9"]), ("Cayman Islands", ["ZF"]),
        ("Dominica", ["J7"]),
        ("Grenada", ["J3"]),
        ("St. Lucia", ["J6"]),
        ("St. Vincent", ["J8"]),
        ("Antigua and Barbuda", ["V2"]),
        ("St. Kitts and Nevis", ["V4"]),
        ("Belize", ["V3"]),
        ("Guyana", ["8R"]),
        ("Suriname", ["PZ"]),
        ("French Guiana", ["FY"]),
        ("Brunei", ["V8"]),
        ("Maldives", ["8Q"]),
        ("Seychelles", ["S7"]),
        ("Tonga", ["A3"]),
        ("Samoa", ["5W"]),
        ("Cook Islands", ["E5"]),
        ("Falkland Islands", ["VP8"]),
        ("Turks and Caicos", ["VP5"]),
        ("Mauritania", ["5T"]),
        ("Mali", ["TZ"]),
        ("Benin", ["TY"]),
        ("Togo", ["5V"]),
        ("Gambia", ["C5"]),
        ("Guinea", ["3X"]),
        ("Sierra Leone", ["9L"]),
        ("Liberia", ["A8", "D5", "EL", "5L", "5M", "6Z"]),
        ("Ivory Coast", ["TU"]),
        ("Cameroon", ["TJ"]),
        ("Angola", ["D2", "D3"]),
        ("Mozambique", ["C8", "C9"]),
        ("Rwanda", ["9X"]),
        ("Burundi", ["9U"]),
        ("Congo", ["TN"]),
        ("DR Congo", ["9O-9T"]),
        ("Sudan", ["ST"]),
        ("Djibouti", ["J2"]),
        ("Somalia", ["6O", "T5"]),
        ("Eritrea", ["E3"]),
        ("Yemen", ["7O"]),
        ("Syria", ["YK"]),
        ("Palestine", ["E4"]),
        ("Afghanistan", ["T6", "YA"]),
        ("Bhutan", ["A5"]),
        ("Myanmar", ["XY", "XZ"]),
        ("Cambodia", ["XU"]),
        ("Laos", ["XW"]),
        ("East Timor", ["4W"]),
        ("Papua New Guinea", ["P2"]),
        ("Solomon Islands", ["H4"]),
        ("Vanuatu", ["YJ"]),
        ("Kiribati", ["T3"]),
        ("Micronesia", ["V6"]),
        ("Marshall Islands", ["V7"]),
        ("Palau", ["T8"]),
        ("Nauru", ["C2"]),
        ("Tuvalu", ["T2"]),
        ("Wallis and Futuna", ["FW"]),
        ("Mayotte", ["FH"]),
        ("St. Pierre and Miquelon", ["FP"]),
        ("Saba and St. Eustatius", ["PJ5", "PJ6"])
    ]
}
