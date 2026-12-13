import Foundation

/// Paese / Categoria / NOMINATIVO_AAAA-MM-GG_BANDA[_MODO].ext
enum Organizer {
    static func clean(_ s: String) -> String {
        s.trimmed.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
    }

    static func category(_ mode: String, _ s: AppSettings) -> String {
        let m = mode.uppercased()
        if m == "CW" { return s.cwFolder }
        if Modes.isPhone(m) { return s.phoneFolder }
        return s.digiFolder
    }

    static func baseName(_ it: QSLItem, _ s: AppSettings) -> String {
        if it.kind == .award {
            let d = DateUtil.string(it.date)
            return clean(it.awardName) + (d.isEmpty ? "" : "_\(d)")
        }
        var n = "\(clean(it.call.uppercased()))_\(DateUtil.string(it.date))_\(it.band)"
        if s.appendDigiMode && category(it.mode, s) == s.digiFolder { n += "_\(clean(it.mode.uppercased()))" }
        return n
    }

    /// Estensione vera (dal contenuto): ".php" con dentro un JPEG diventa ".jpg"
    static func realExt(_ url: URL) -> String {
        if let k = ImageSniffer.detect(url) {
            let e = url.pathExtension.lowercased()
            if k.ext == "jpg" && e == "jpeg" { return "jpeg" }
            if k.ext == "tif" && e == "tiff" { return "tiff" }
            return k.ext
        }
        return url.pathExtension.lowercased()
    }

    static func fileName(_ it: QSLItem) -> String {
        baseName(it, AppSettings.shared) + "." + realExt(it.url)
    }

    static func relativePath(_ it: QSLItem) -> String {
        let s = AppSettings.shared
        if it.kind == .award { return "\(clean(s.awardFolder))/\(fileName(it))" }
        return "\(clean(it.country))/\(category(it.mode, s))/\(fileName(it))"
    }

    /// Copia o sposta il file. Se esiste già un file identico non fa nulla.
    static func perform(_ it: QSLItem, settings s: AppSettings) throws -> URL {
        guard !s.destFolder.isEmpty else { throw AppError.msg(L.t("Cartella di destinazione non impostata", "Destination folder not set")) }
        let fm = FileManager.default
        let root = URL(fileURLWithPath: s.destFolder)
        let dir = it.kind == .award
            ? root.appendingPathComponent(clean(s.awardFolder), isDirectory: true)
            : root.appendingPathComponent(clean(it.country), isDirectory: true)
                  .appendingPathComponent(category(it.mode, s), isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = baseName(it, s), ext = realExt(it.url)
        let kind = ImageSniffer.detect(it.url)
        let dirty = (kind?.offset ?? 0) > 0
        var target = dir.appendingPathComponent(base + "." + ext)
        var n = 2
        while fm.fileExists(atPath: target.path) {
            if fm.contentsEqual(atPath: target.path, andPath: it.url.path) { return target }
            if dirty, let d = ImageSniffer.cleanData(it.url), let t = try? Data(contentsOf: target), d == t { return target }
            target = dir.appendingPathComponent("\(base)_\(n).\(ext)")     // es. retro della QSL
            n += 1
        }
        if dirty, let clean = ImageSniffer.cleanData(it.url) {
            // salva l'immagine ripulita (senza l'avviso PHP iniziale)
            try clean.write(to: target)
            if s.operation == .move { try fm.removeItem(at: it.url) }
        } else if s.operation == .move { try fm.moveItem(at: it.url, to: target) }
        else { try fm.copyItem(at: it.url, to: target) }
        return target
    }
}
