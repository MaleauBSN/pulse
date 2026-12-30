import Foundation

/// Où se trouvent le service et sa clé. Les variables servent aux essais, pour ne pas gêner le vrai service.
enum Reglages {
    private static let variables = ProcessInfo.processInfo.environment
    static let maison = FileManager.default.homeDirectoryForCurrentUser
    static let port = variables["PULSE_PORT"].flatMap(UInt16.init) ?? 47614
    static let dossier = variables["PULSE_DOSSIER"].map { URL(fileURLWithPath: $0) } ?? maison.appending(path: ".config/pulse")
    static var fichierCle: URL { dossier.appending(path: "cle") }

    static func cle() -> String? {
        guard let lue = try? String(contentsOf: fichierCle, encoding: .utf8) else { return nil }
        let cle = lue.trimmingCharacters(in: .whitespacesAndNewlines)
        return cle.isEmpty ? nil : cle
    }

    /// Crée la clé au premier lancement du service, lisible par moi seul.
    static func cleOuNouvelle() throws -> String {
        if let cle = cle() { return cle }
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var hasard = SystemRandomNumberGenerator()
        let nouvelle = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &hasard) }).base64EncodedString()
        let fichier = open(fichierCle.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fichier >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        try FileHandle(fileDescriptor: fichier, closeOnDealloc: true).write(contentsOf: Data(nouvelle.utf8))
        return nouvelle
    }
}
