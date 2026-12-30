import Foundation

/// Lance le service à chaque ouverture de session.
enum Installer {
    private static let nom = "com.mleau.pulse"
    private static let agent = Reglages.maison.appending(path: "Library/LaunchAgents/\(nom).plist")
    private static let programme = Reglages.maison.appending(path: ".local/bin/pulse")
    private static let session = "gui/\(getuid())"

    static func installer() throws {
        _ = try Reglages.cleOuNouvelle()
        try copier()
        let reglages: [String: Any] = [
            "Label": nom, "ProgramArguments": [programme.path, "service"], "RunAtLoad": true,
            "KeepAlive": ["SuccessfulExit": false], "ThrottleInterval": 10, "ProcessType": "Background",
            "StandardErrorPath": Reglages.maison.appending(path: "Library/Logs/pulse.log").path,
        ]
        try FileManager.default.createDirectory(at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: reglages, format: .xml, options: 0).write(to: agent, options: .atomic)
        launchctl("bootout", "\(session)/\(nom)")
        // L'ancien service met un instant à s'arrêter.
        for _ in 0..<20 {
            if launchctl("bootstrap", session, agent.path) { return print("Installé : le service se lancera à chaque ouverture de session.") }
            usleep(250_000)
        }
        print("macOS a refusé de lancer le service. Pour voir l'erreur : launchctl bootstrap \(session) \(agent.path)")
        exit(1)
    }

    static func retirer() {
        launchctl("bootout", "\(session)/\(nom)")
        try? FileManager.default.removeItem(at: agent)
        print("Service retiré. « pulse run » lance toujours les commandes, sans affichage.")
    }

    /// Remplace le fichier d'un coup : une commande en cours garde l'ancien programme.
    private static func copier() throws {
        guard let moi = Bundle.main.executableURL?.resolvingSymlinksInPath(), moi != programme.resolvingSymlinksInPath() else { return }
        try FileManager.default.createDirectory(at: programme.deletingLastPathComponent(), withIntermediateDirectories: true)
        let nouveau = programme.appendingPathExtension("nouveau")
        try? FileManager.default.removeItem(at: nouveau)
        try FileManager.default.copyItem(at: moi, to: nouveau)
        guard rename(nouveau.path, programme.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    @discardableResult
    private static func launchctl(_ arguments: String...) -> Bool {
        let commande = Process()
        commande.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        commande.arguments = arguments
        commande.standardOutput = FileHandle.nullDevice
        commande.standardError = FileHandle.nullDevice
        guard (try? commande.run()) != nil else { return false }
        commande.waitUntilExit()
        return commande.terminationStatus == 0
    }
}
