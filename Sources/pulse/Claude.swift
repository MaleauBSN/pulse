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
    }

    static func prevenir() -> Never {
        let entree = FileHandle.standardInput.readDataToEndOfFile()
        if let etape = try? JSONDecoder().decode(Etape.self, from: entree), let moment = moment(etape),
           let cle = Reglages.cle(), let liaison = Liaison() {
            let dossier = ((etape.cwd ?? "") as NSString).lastPathComponent
            liaison.envoyer(.claude(moment, session: etape.session_id, titre: dossier.isEmpty ? "Claude" : "Claude · \(dossier)",
                                    agent: etape.agent_id, pid: programme(), cle: cle))
        }
        exit(0)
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
