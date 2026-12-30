import Foundation
import PulseNoyau

/// `pulse run` : lance un programme sans rien changer pour lui, et prévient le service.
enum Lancer {
    /// Les signaux que `pulse` peut se renvoyer. Un plantage n'en fait pas partie : macOS croirait que `pulse` a planté.
    private static let signauxRenvoyes: Set<Int32> = [SIGHUP, SIGINT, SIGTERM, SIGKILL, SIGPIPE]

    /// `position` est la place du programme dans les arguments reçus par `pulse`.
    static func run(titre: String?, position: Int) -> Never {
        // Les arguments d'origine, octet pour octet : les convertir en texte pourrait les modifier.
        let arguments = CommandLine.unsafeArgv + position
        let nom = String(cString: arguments[0]!)

        // Le programme reste dans notre groupe et hérite du terminal : Ctrl+C, Ctrl+Z et la saisie lui arrivent directement.
        var enfant: pid_t = 0
        let erreur = posix_spawnp(&enfant, arguments[0]!, nil, nil, arguments, environ)
        guard erreur == 0 else {
            let raison = erreur == ENOENT ? "commande introuvable" : String(cString: strerror(erreur))
            FileHandle.standardError.write(Data("pulse : \(nom) : \(raison)\n".utf8))
            exit(erreur == ENOENT ? 127 : 126)  // les codes habituels d'un shell
        }

        // Ctrl+C arrive aussi au programme : c'est à lui de décider, nous attendons sa fin.
        signal(SIGINT, SIG_IGN)
        signal(SIGQUIT, SIG_IGN)
        // Un arrêt demandé à `pulse` seul est transmis.
        let transmis = [SIGTERM, SIGHUP].map { numero in
            signal(numero, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: numero, queue: .global())
            source.setEventHandler { [enfant] in kill(enfant, numero) }
            source.activate()
            return source
        }

        // Après le lancement : le service ne peut donc jamais retarder la commande.
        let liaison = Reglages.cle().flatMap { cle in
            Liaison().map { liaison in
                liaison.envoyer(.debut(titre: titre ?? (nom as NSString).lastPathComponent, pid: enfant, cle: cle))
                return liaison
            }
        }

        let fin = attendre(enfant)
        transmis.forEach { $0.cancel() }
        liaison?.envoyer(.fin(fin))
        finir(comme: fin)
    }

    private static func attendre(_ enfant: pid_t) -> Fin {
        var statut: Int32 = 0
        while waitpid(enfant, &statut, 0) == -1 {
            guard errno == EINTR else { return .code(1) }
        }
        // Les 7 premiers bits donnent le signal, les 8 suivants le code.
        let numero = statut & 0x7F
        return numero == 0 ? .code((statut >> 8) & 0xFF) : .signal(numero)
    }

    /// Même fin que le programme, pour que le shell ne voie aucune différence.
    private static func finir(comme fin: Fin) -> Never {
        switch fin {
        case .code(let code): exit(code)
        case .signal(let numero):
            if signauxRenvoyes.contains(numero) {
                signal(numero, SIG_DFL)
                kill(getpid(), numero)
                usleep(100_000)
            }
            exit(128 + numero)
        }
    }
}
