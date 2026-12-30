import Foundation
import PulseNoyau

/// `pulse claude` : appelé par Claude Code à chaque étape, avec la description de l'étape en entrée.
/// N'écrit jamais rien et rend toujours 0 : Claude Code ne doit pas pouvoir en être gêné.
enum Claude {
    /// Le reste du message (demande, réponse, fichiers) n'est ni gardé ni envoyé.
    private struct Etape: Decodable {
        let hook_event_name: String
        let session_id: String
        let cwd: String?
        let agent_id: String?
        let notification_type: String?
        let session_title: String?
        let transcript_path: String?
    }

    static func prevenir() -> Never {
        let entree = FileHandle.standardInput.readDataToEndOfFile()
        if let etape = try? JSONDecoder().decode(Etape.self, from: entree), let moment = moment(etape),
           let cle = Reglages.cle(), let liaison = Liaison() {
            let environnement = ProcessInfo.processInfo.environment
            let dossier = ((etape.cwd ?? "") as NSString).lastPathComponent
            liaison.envoyer(.claude(moment, session: etape.session_id, titre: etape.session_title ?? etape.transcript_path.flatMap(nom) ?? (dossier.isEmpty ? "Claude" : "Claude · \(dossier)"),
                                    agent: etape.agent_id, pid: programme(),
                                    app: environnement["__CFBundleIdentifier"], conversation: environnement["CLAUDE_CODE_HOST_SESSION_ID"], cle: cle))
        }
        exit(0)
    }

    /// Le nom de la conversation. Claude Code le répète souvent dans son fichier : la fin suffit.
    /// Ce fichier n'a pas de format promis : sans nom trouvé, on garde celui du dossier.
    private static func nom(_ chemin: String) -> String? {
        struct Ligne: Decodable { let type: String; let customTitle: String?; let aiTitle: String? }
        guard let fichier = FileHandle(forReadingAtPath: chemin), let taille = try? fichier.seekToEnd() else { return nil }
        try? fichier.seek(toOffset: taille > 2_000_000 ? taille - 2_000_000 : 0)
        guard let texte = try? fichier.readToEnd() else { return nil }
        for (cle, valeur) in [("custom-title", \Ligne.customTitle), ("ai-title", \Ligne.aiTitle)] {
            guard let place = texte.range(of: Data("\"type\":\"\(cle)\"".utf8), options: .backwards) else { continue }
            let debut = texte[..<place.lowerBound].lastIndex(of: 0x0A).map { $0 + 1 } ?? texte.startIndex
            let fin = texte[place.upperBound...].firstIndex(of: 0x0A) ?? texte.endIndex
            if let ligne = try? JSONDecoder().decode(Ligne.self, from: texte[debut..<fin]), ligne.type == cle,
               let nom = ligne[keyPath: valeur], !nom.isEmpty { return nom }
        }
        return nil
    }

    private static func moment(_ etape: Etape) -> Moment? {
        switch etape.hook_event_name {
        case "UserPromptSubmit": .debut
        case "PermissionRequest": .attend
        // Selon la version et le mode, l'attente arrive par l'un ou par l'autre.
        case "Notification": ["permission_prompt", "agent_needs_input", "elicitation_dialog", "elicitation_url_dialog"].contains(etape.notification_type) ? .attend : nil
        case "PostToolBatch", "ElicitationResult": .reprend
        case "Stop": .fini
        case "StopFailure": .rate
        case "Interrupt": .interrompu
        case "SessionEnd": .fermee
        default: nil
        }
    }

    /// Claude Code lui-même, en sautant le shell qui nous a lancés.
    private static func programme() -> Int32 {
        var pid = getppid()
        for _ in 0..<4 {
            guard let infos = Processus(pid), ["sh", "bash", "zsh", "dash"].contains(infos.nom) else { break }
            pid = infos.parent
        }
        return pid
    }
}
