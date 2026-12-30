import Foundation
import Network
import PulseNoyau

/// `pulse service` : reçoit les activités et les envoie à l'encoche.
/// Tout se passe sur une seule file, donc jamais deux choses en même temps.
final class Service: @unchecked Sendable {
    private static let connexionsMax = 256
    private static let delaiCle: TimeInterval = 3

    private enum Role { case inconnu, commande(id: Int, Suivi), terminee(id: Int), encoche }
    private struct Suivi { let auto, relance: Bool; let pid: pid_t?; var arretDemande = false }
    private final class Client {
        let connexion: NWConnection
        var role = Role.inconnu
        var recu = Data()
        init(_ connexion: NWConnection) { self.connexion = connexion }
    }

    private let file = DispatchQueue(label: "pulse.service")
    private let cle: String
    private let ecoute: NWListener
    /// Un numéro jamais réutilisé : l'adresse d'un objet, elle, peut resservir et viser un autre client.
    private var clients: [Int: Client] = [:]
    private var dernierClient = 0
    private var registre = Registre()
    /// Prévient si Claude Code est tué sans avoir pu dire au revoir.
    private var gardes: [String: (pid: pid_t, source: any DispatchSourceProcess)] = [:]

    init(port: UInt16, cle: String) throws {
        self.cle = cle
        let reglages = NWParameters.tcp
        // Seulement ce Mac : rien n'est joignable depuis le réseau.
        reglages.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        reglages.allowLocalEndpointReuse = true
        ecoute = try NWListener(using: reglages)
    }

    func servir() -> Never {
        ecoute.stateUpdateHandler = { etat in
            if case .failed(let erreur) = etat {
                FileHandle.standardError.write(Data("pulse : le service ne peut pas écouter : \(erreur)\n".utf8))
                exit(1)
            }
        }
        ecoute.newConnectionHandler = { [self] in accueillir($0) }
        ecoute.start(queue: file)
        dispatchMain()
    }

    private func accueillir(_ connexion: NWConnection) {
        guard clients.count < Self.connexionsMax else { return connexion.cancel() }
        let client = Client(connexion)
        dernierClient += 1
        let id = dernierClient
        clients[id] = client
        connexion.stateUpdateHandler = { [self] etat in
            if case .failed = etat { fermer(id) }
        }
        connexion.start(queue: file)
        lire(id)
        file.asyncAfter(deadline: .now() + Self.delaiCle) { [self] in
            if case .inconnu? = clients[id]?.role { fermer(id) }
        }
    }

    private func lire(_ id: Int) {
        clients[id]?.connexion.receive(minimumIncompleteLength: 1, maximumLength: Protocole.tailleMax) { [self] morceau, _, fini, erreur in
            guard let client = clients[id] else { return }
            client.recu.append(morceau ?? Data())
            while let fin = client.recu.firstIndex(of: 0x0A) {
                let ligne = Data(client.recu[..<fin])
                client.recu = Data(client.recu[(fin + 1)...])
                guard ligne.count <= Protocole.tailleMax, let demande = Demande(ligne: ligne), traiter(demande, de: client) else { return fermer(id) }
            }
            if fini || erreur != nil || client.recu.count > Protocole.tailleMax { return fermer(id) }
            lire(id)
        }
    }

    /// Faux si la demande n'est pas permise : la connexion se ferme sans réponse.
    private func traiter(_ demande: Demande, de client: Client) -> Bool {
        switch (client.role, demande.type) {
        case (.inconnu, .debut):
            guard Protocole.memeCle(demande.cle ?? "", cle) else { return false }
            let auto = demande.auto ?? false
            let pid = demande.pid.flatMap { $0 > 1 ? $0 : nil }
            let activite = registre.commencer(demande.titre ?? "", source: .commande(auto: auto), arretable: pid != nil, a: .now)
            client.role = .commande(id: activite, Suivi(auto: auto, relance: demande.relance ?? false, pid: pid))
            prevenir()
            if auto {
                // Le moment où l'encoche fermée peut la montrer.
                file.asyncAfter(deadline: .now() + (Registre.delaiAuto / .seconds(1)) + 0.02) { [self] in prevenir() }
            }
        case (.inconnu, .suivre):
            guard Protocole.memeCle(demande.cle ?? "", cle) else { return false }
            client.role = .encoche
            envoyer(Protocole.ligne(registre.vue(a: .now)), a: client)
        case (.commande(let activite, let suivi), .fin):
            guard let fin = demande.commentFini else { return false }
            guard registre.noter(.fin(fin), pour: activite, a: .now) else { return false }
            client.role = .terminee(id: activite)
            if suivi.relance { registre.relancable(true, activite) }
            prevenir()
        case (.commande(let activite, _), .oubli):
            if registre.oublier(activite) { prevenir() }
            return false
        case (.terminee, .oubli):
            return false
        case (.inconnu, .claude):
            guard Protocole.memeCle(demande.cle ?? "", cle), let moment = demande.moment, let session = demande.session else { return false }
            if registre.claude(moment, session: session, titre: demande.titre ?? "Claude", agent: demande.agent ?? "",
                               app: demande.app, conversation: demande.conversation, a: .now) { prevenir() }
            garder(session, pid: demande.pid)
            return false  // un message par connexion
        case (.encoche, .arreter):
            for autre in clients.values {
                if case .commande(demande.id, var suivi) = autre.role, let id = demande.id {
                    arreter(suivi)
                    suivi.arretDemande = true
                    autre.role = .commande(id: id, suivi)
                }
            }
        case (.encoche, .relancer):
            for autre in clients.values {
                if case .terminee(demande.id) = autre.role, let id = demande.id, registre.relancable(false, id) {
                    envoyer(Protocole.ligne(Demande.relancer), a: autre)
                    prevenir()
                }
            }
        default:
            return false
        }
        return true
    }

    /// La même chose que Ctrl+C. Au deuxième essai, un arrêt plus ferme, que le programme peut encore préparer.
    private func arreter(_ suivi: Suivi) {
        guard let pid = suivi.pid, let programme = Processus(pid) else { return }
        let signal = suivi.arretDemande ? SIGTERM : SIGINT
        if suivi.auto {
            // `pid` est le terminal : on vise ce qui tourne au premier plan dedans.
            if programme.premierPlan > 1 { kill(-programme.premierPlan, signal) }
        } else if signal == SIGINT, programme.groupe > 1, programme.premierPlan == programme.groupe {
            kill(-programme.groupe, signal)
        } else {
            kill(pid, signal)
        }
    }

    private func garder(_ session: String, pid: pid_t?) {
        guard registre.active(session: session) != nil, let pid, pid > 1 else {
            gardes.removeValue(forKey: session)?.source.cancel()
            return
        }
        guard gardes[session]?.pid != pid else { return }
        gardes[session]?.source.cancel()
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: file)
        source.setEventHandler { [self] in
            gardes.removeValue(forKey: session)?.source.cancel()
            if let id = registre.active(session: session), registre.noter(.coupure, pour: id, a: .now) { prevenir() }
        }
        gardes[session] = (pid, source)
        source.activate()
    }

    private func fermer(_ id: Int) {
        guard let client = clients.removeValue(forKey: id) else { return }
        client.connexion.cancel()
        switch client.role {
        case .commande(let activite, _):
            // Rien à dire si la fin était déjà connue.
            if registre.noter(.coupure, pour: activite, a: .now) { prevenir() }
        case .terminee(let activite):
            if registre.relancable(false, activite) { prevenir() }
        default: break
        }
    }

    private func prevenir() {
        let ligne = Protocole.ligne(registre.vue(a: .now))
        for client in clients.values {
            if case .encoche = client.role { envoyer(ligne, a: client) }
        }
    }

    private func envoyer(_ ligne: Data, a client: Client) {
        client.connexion.send(content: ligne, completion: .contentProcessed { _ in })
    }
}
