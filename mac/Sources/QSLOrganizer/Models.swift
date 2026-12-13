import Foundation

struct LogQSO: Identifiable, Hashable {
    let id = UUID()
    var call: String
    var date: Date
    var band: String
    var mode: String
    var country: String
}

struct DupGroup: Identifiable {
    let id = UUID()
    var itemIDs: [UUID]
    var keep: UUID
    var identical: Bool
}

enum ItemKind: String { case qsl, award }

enum ItemStatus: Equatable { case pending, analyzing, analyzed, ready, incomplete, done, error }

struct QSLItem: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    var kind: ItemKind = .qsl
    var awardName = ""
    var call = ""
    var country = ""
    var date: Date? = nil
    var hasTime = false          // true se date contiene anche l'ora del QSO
    var band = ""
    var mode = ""
    var ocrText = ""
    var callCandidates: [String] = []
    var logMatches: [LogQSO] = []
    var fromLog = false
    // Confronto QSL (OCR) ↔ Log
    var ocrCall = ""
    var ocrDate: Date? = nil
    var ocrTime = ""
    var ocrBand = ""
    var ocrMode = ""
    var logQSO: LogQSO? = nil
    var status: ItemStatus = .pending
    var message = ""

    var isComplete: Bool {
        if kind == .award { return !awardName.trimmed.isEmpty }
        return !call.isEmpty && date != nil && !band.isEmpty && !mode.isEmpty && !country.isEmpty
    }
    var displayStatus: ItemStatus { status == .analyzed ? (isComplete ? .ready : .incomplete) : status }
}
