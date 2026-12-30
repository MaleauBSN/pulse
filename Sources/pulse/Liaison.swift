import Foundation
import PulseNoyau

/// La connexion d'une commande au service. Toute panne est silencieuse : la commande passe avant l'affichage.
struct Liaison {
    /// En millisecondes. Sur un Mac très chargé, une connexion locale peut dépasser 0,1 seconde.
    private static let patience: Int32 = 500
    private let prise: Int32

    /// `nil` si le service ne tourne pas ou ne répond pas à temps.
    init?() {
        prise = socket(AF_INET, SOCK_STREAM, 0)
        guard prise >= 0 else { return nil }
        // Le programme lancé ne doit pas hériter de la connexion, sinon elle resterait ouverte après nous.
        _ = fcntl(prise, F_SETFD, FD_CLOEXEC)
        var oui: Int32 = 1
        setsockopt(prise, SOL_SOCKET, SO_NOSIGPIPE, &oui, socklen_t(MemoryLayout<Int32>.size))
        guard connecter() else {
            close(prise)
            return nil
        }
    }

    private func connecter() -> Bool {
        var adresse = sockaddr_in()
        adresse.sin_family = sa_family_t(AF_INET)
        adresse.sin_port = Reglages.port.bigEndian
        adresse.sin_addr.s_addr = inet_addr("127.0.0.1")
        _ = fcntl(prise, F_SETFL, O_NONBLOCK)
        let resultat = withUnsafePointer(to: &adresse) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(prise, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        if resultat == 0 { return true }
        guard errno == EINPROGRESS else { return false }
        var attente = pollfd(fd: prise, events: Int16(POLLOUT), revents: 0)
        guard poll(&attente, 1, Self.patience) == 1 else { return false }
        var erreur: Int32 = 0
        var taille = socklen_t(MemoryLayout<Int32>.size)
        return getsockopt(prise, SOL_SOCKET, SO_ERROR, &erreur, &taille) == 0 && erreur == 0
    }

    /// Un message tient toujours dans la mémoire de la connexion : pas besoin d'attendre.
    func envoyer(_ demande: Demande) {
        let ligne = Protocole.ligne(demande)
        _ = ligne.withUnsafeBytes { send(prise, $0.baseAddress, $0.count, 0) }
    }

    /// La première ligne reçue, ou `nil` après une seconde.
    func lire() -> Data? {
        var recu = Data()
        var morceau = [UInt8](repeating: 0, count: Protocole.tailleMax)
        while recu.count <= 65536 {
            var attente = pollfd(fd: prise, events: Int16(POLLIN), revents: 0)
            guard poll(&attente, 1, 1000) == 1 else { return nil }
            let n = recv(prise, &morceau, morceau.count, 0)
            guard n > 0 else { return nil }
            recu.append(contentsOf: morceau[0..<n])
            if let fin = recu.firstIndex(of: 0x0A) { return recu[..<fin] }
        }
        return nil
    }
}
