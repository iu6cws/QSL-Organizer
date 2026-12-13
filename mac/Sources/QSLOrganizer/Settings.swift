import Foundation
import SwiftUI

enum LogSource: String, CaseIterable, Identifiable { case none, macLoggerDX, adif; var id: String { rawValue } }
enum FileOperation: String, CaseIterable, Identifiable { case copy, move; var id: String { rawValue } }

final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private static var d: UserDefaults { .standard }

    @Published var sourceFolder: String { didSet { Self.d.set(sourceFolder, forKey: "sourceFolder") } }
    @Published var destFolder: String { didSet { Self.d.set(destFolder, forKey: "destFolder") } }
    @Published var ownCall: String { didSet { Self.d.set(ownCall, forKey: "ownCall") } }
    @Published var logSource: LogSource { didSet { Self.d.set(logSource.rawValue, forKey: "logSource") } }
    @Published var mldxPath: String { didSet { Self.d.set(mldxPath, forKey: "mldxPath") } }
    @Published var adifPath: String { didSet { Self.d.set(adifPath, forKey: "adifPath") } }
    @Published var ctyPath: String { didSet { Self.d.set(ctyPath, forKey: "ctyPath") } }
    @Published var operation: FileOperation { didSet { Self.d.set(operation.rawValue, forKey: "operation") } }
    @Published var phoneFolder: String { didSet { Self.d.set(phoneFolder, forKey: "phoneFolder") } }
    @Published var cwFolder: String { didSet { Self.d.set(cwFolder, forKey: "cwFolder") } }
    @Published var digiFolder: String { didSet { Self.d.set(digiFolder, forKey: "digiFolder") } }
    @Published var awardFolder: String { didSet { Self.d.set(awardFolder, forKey: "awardFolder") } }
    @Published var dupMinutes: Int { didSet { Self.d.set(dupMinutes, forKey: "dupMinutes") } }
    @Published var useMLDX: Bool { didSet { Self.d.set(useMLDX, forKey: "useMLDX") } }
    @Published var useADIF: Bool { didSet { Self.d.set(useADIF, forKey: "useADIF") } }
    @Published var useQRZ: Bool { didSet { Self.d.set(useQRZ, forKey: "useQRZ") } }
    @Published var useLoTW: Bool { didSet { Self.d.set(useLoTW, forKey: "useLoTW") } }
    @Published var useEQSL: Bool { didSet { Self.d.set(useEQSL, forKey: "useEQSL") } }
    @Published var eqslUser: String { didSet { Self.d.set(eqslUser, forKey: "eqslUser") } }
    @Published var eqslNickname: String { didSet { Self.d.set(eqslNickname, forKey: "eqslNickname") } }
    @Published var eqslPassword: String { didSet { Keychain.set(eqslPassword, "eqsl-password") } }
    @Published var lotwUser: String { didSet { Self.d.set(lotwUser, forKey: "lotwUser") } }
    @Published var qrzKey: String { didSet { Keychain.set(qrzKey, "qrz-api-key") } }
    @Published var lotwPassword: String { didSet { Keychain.set(lotwPassword, "lotw-password") } }
    @Published var autoDeleteExisting: Bool { didSet { Self.d.set(autoDeleteExisting, forKey: "autoDeleteExisting") } }
    @Published var appendDigiMode: Bool { didSet { Self.d.set(appendDigiMode, forKey: "appendDigiMode") } }
    @Published var english: Bool { didSet { Self.d.set(english, forKey: "english") } }

    init() {
        let d = UserDefaults.standard
        sourceFolder = d.string(forKey: "sourceFolder") ?? ""
        destFolder = d.string(forKey: "destFolder") ?? ""
        ownCall = d.string(forKey: "ownCall") ?? "IU6CWS"
        logSource = LogSource(rawValue: d.string(forKey: "logSource") ?? "") ?? .macLoggerDX
        mldxPath = d.string(forKey: "mldxPath") ?? ""
        adifPath = d.string(forKey: "adifPath") ?? ""
        ctyPath = d.string(forKey: "ctyPath") ?? ""
        operation = FileOperation(rawValue: d.string(forKey: "operation") ?? "") ?? .copy
        phoneFolder = d.string(forKey: "phoneFolder") ?? "SSB"
        cwFolder = d.string(forKey: "cwFolder") ?? "CW"
        digiFolder = d.string(forKey: "digiFolder") ?? "Digi"
        awardFolder = d.string(forKey: "awardFolder") ?? "Diplomi"
        dupMinutes = d.object(forKey: "dupMinutes") as? Int ?? 1
        let old = LogSource(rawValue: d.string(forKey: "logSource") ?? "") ?? .macLoggerDX
        useMLDX = d.object(forKey: "useMLDX") as? Bool ?? (old == .macLoggerDX)
        useADIF = d.object(forKey: "useADIF") as? Bool ?? (old == .adif)
        useQRZ = d.bool(forKey: "useQRZ")
        useLoTW = d.bool(forKey: "useLoTW")
        lotwUser = d.string(forKey: "lotwUser") ?? "IU6CWS"
        useEQSL = d.bool(forKey: "useEQSL")
        eqslUser = d.string(forKey: "eqslUser") ?? "IU6CWS"
        eqslNickname = d.string(forKey: "eqslNickname") ?? ""
        eqslPassword = Keychain.get("eqsl-password")
        qrzKey = Keychain.get("qrz-api-key")
        lotwPassword = Keychain.get("lotw-password")
        autoDeleteExisting = d.object(forKey: "autoDeleteExisting") as? Bool ?? true
        appendDigiMode = d.object(forKey: "appendDigiMode") as? Bool ?? true
        english = d.bool(forKey: "english")
    }
}
