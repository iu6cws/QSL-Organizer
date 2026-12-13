import Foundation
import AppKit
import Vision
import PDFKit
import ImageIO

/// Cache delle anteprime: niente ricaricamenti (e niente sfarfallio) quando la vista si ridisegna
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, NSImage>()
    init() { cache.countLimit = 400 }
    func get(_ url: URL, _ size: Int) -> NSImage? { cache.object(forKey: "\(size)|\(url.path)" as NSString) }
    func set(_ img: NSImage, _ url: URL, _ size: Int) { cache.setObject(img, forKey: "\(size)|\(url.path)" as NSString) }
}

/// Riconosce il tipo vero di un file dal contenuto (non dall'estensione) e trova dove inizia
/// l'immagine: alcuni siti salvano QSL con estensione .php o con un avviso PHP prima del JPEG.
enum ImageSniffer {
    struct Kind { let ext: String; let offset: Int }
    private static let sigs: [([UInt8], String)] = [
        ([0xFF, 0xD8, 0xFF], "jpg"), ([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A], "png"),
        ([0x25, 0x50, 0x44, 0x46, 0x2D], "pdf"), ([0x47, 0x49, 0x46, 0x38], "gif"),
        ([0x49, 0x49, 0x2A, 0x00], "tif"), ([0x4D, 0x4D, 0x00, 0x2A], "tif"), ([0x42, 0x4D], "bmp")
    ]
    private static var cache: [String: Kind?] = [:]
    private static let lock = NSLock()

    static func detect(_ url: URL) -> Kind? {
        lock.lock(); if let c = cache[url.path] { lock.unlock(); return c }; lock.unlock()
        var result: Kind? = nil
        if let h = try? FileHandle(forReadingFrom: url) {
            let head = [UInt8](h.readData(ofLength: 65536)); try? h.close()
            if head.count > 12 {
                // WEBP / HEIC all'inizio
                if head[0..<4] == [0x52, 0x49, 0x46, 0x46] && head[8..<12] == [0x57, 0x45, 0x42, 0x50] { result = Kind(ext: "webp", offset: 0) }
                else if head[4..<8] == [0x66, 0x74, 0x79, 0x70] { result = Kind(ext: "heic", offset: 0) }
                else {
                    var best: (Int, String)? = nil
                    for (sig, ext) in sigs {
                        if let i = find(sig, in: head), best == nil || i < best!.0 {
                            if ext == "bmp" && i != 0 { continue }          // "BM" capita per caso nel testo
                            best = (i, ext)
                        }
                    }
                    if let b = best { result = Kind(ext: b.1, offset: b.0) }
                }
            }
        }
        lock.lock(); cache[url.path] = result; lock.unlock()
        return result
    }

    private static func find(_ sig: [UInt8], in d: [UInt8]) -> Int? {
        guard d.count >= sig.count else { return nil }
        var i = 0
        while i <= d.count - sig.count {
            if d[i] == sig[0] && Array(d[i..<(i + sig.count)]) == sig { return i }
            i += 1
        }
        return nil
    }

    /// Dati puliti dell'immagine (senza eventuale "spazzatura" iniziale)
    static func cleanData(_ url: URL) -> Data? {
        guard let k = detect(url), let d = try? Data(contentsOf: url) else { return nil }
        return k.offset > 0 ? d.subdata(in: k.offset..<d.count) : d
    }
}

enum OCREngine {
    static let extensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp", "pdf"]

    static func images(for url: URL, maxPixel: CGFloat) -> [CGImage] {
        let kind = ImageSniffer.detect(url)
        let isPDF = kind?.ext == "pdf" || (kind == nil && url.pathExtension.lowercased() == "pdf")
        if isPDF {
            let doc: PDFDocument?
            if let k = kind, k.offset > 0, let d = ImageSniffer.cleanData(url) { doc = PDFDocument(data: d) } else { doc = PDFDocument(url: url) }
            guard let doc else { return [] }
            var out: [CGImage] = []
            for i in 0..<min(doc.pageCount, 2) {            // fronte e retro
                guard let page = doc.page(at: i) else { continue }
                let b = page.bounds(for: .mediaBox)
                let sc = maxPixel / max(b.width, b.height, 1)
                let ns = page.thumbnail(of: CGSize(width: b.width * sc, height: b.height * sc), for: .mediaBox)
                var r = CGRect(origin: .zero, size: ns.size)
                if let cg = ns.cgImage(forProposedRect: &r, context: nil, hints: nil) { out.append(cg) }
            }
            return out
        }
        let src: CGImageSource?
        if let k = kind, k.offset > 0, let d = ImageSniffer.cleanData(url) { src = CGImageSourceCreateWithData(d as CFData, nil) }
        else { src = CGImageSourceCreateWithURL(url as CFURL, nil) }
        guard let src else { return [] }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true
        ]
        if let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) { return [cg] }
        return []
    }

    static func run(_ cg: CGImage, _ orientation: CGImagePropertyOrientation) throws -> [OCRLine] {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = false
        req.recognitionLanguages = ["en-US", "it-IT", "de-DE", "fr-FR", "es-ES"]
        let handler = VNImageRequestHandler(cgImage: cg, orientation: orientation, options: [:])
        try handler.perform([req])
        return (req.results ?? []).compactMap { o in
            guard let c = o.topCandidates(1).first else { return nil }
            return OCRLine(text: c.string, height: o.boundingBox.height)
        }
    }

    /// Legge il testo; se non trova un nominativo prova a ruotare la QSL
    static func recognize(url: URL, own: String) throws -> [OCRLine] {
        let imgs = images(for: url, maxPixel: 3000)
        guard !imgs.isEmpty else { throw AppError.msg(L.t("Impossibile leggere il file", "Cannot read file")) }
        var all: [OCRLine] = []
        for cg in imgs {
            var best: [OCRLine] = []
            for o in [CGImagePropertyOrientation.up, .right, .left, .down] {
                let lines = try run(cg, o)
                if o == .up { best = lines }
                if !Parser.callCandidates(lines, own: own).isEmpty { best = lines; break }
            }
            all += best
        }
        return all
    }

    static func previewImage(_ url: URL, maxPixel: Int = 1400) -> NSImage? {
        if let c = ImageCache.shared.get(url, maxPixel) { return c }
        guard let img = images(for: url, maxPixel: CGFloat(maxPixel)).first.map({ NSImage(cgImage: $0, size: .zero) }) else { return nil }
        ImageCache.shared.set(img, url, maxPixel)
        return img
    }
}
