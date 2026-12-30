import Foundation

/// Une ligne de JSON par message. La première ligne d'une connexion porte la clé.
public enum Protocole {
    public static let version = 1
    /// Une ligne plus longue ferme la connexion.
    public static let tailleMax = 4096

    public static func ligne(_ message: some Encodable) -> Data {
        // Ces types simples s'encodent toujours.
        (try! JSONEncoder().encode(message)) + Data([0x0A])
    }

    /// Compare sans s'arrêter à la première différence : la durée ne dit rien sur la clé.
    public static func memeCle(_ a: String, _ b: String) -> Bool {
        let (a, b) = (Array(a.utf8), Array(b.utf8))
        guard a.count == b.count, !a.isEmpty else { return false }
        return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}

/// Ce qu'on envoie au service.
public struct Demande: Codable, Equatable, Sendable {
    public enum Genre: String, Codable, Sendable { case debut, fin, oubli, suivre, claude, arreter, relancer }

    public var v = Protocole.version
    public var type: Genre
    public var cle: String?
    public var titre: String?
    /// Commande tapée dans le terminal, sans `pulse run` : l'encoche fermée la montre seulement si elle dure.
    public var auto: Bool?
    /// Le terminal garde la commande en mémoire et peut la relancer. Elle n'est jamais envoyée ici.
    public var relance: Bool?
    /// Le programme suivi, ou le terminal qui l'a lancé si `auto`. Sert à l'arrêter.
    public var pid: Int32?
    public var code: Int32?
    public var signal: Int32?
    /// Pour `arreter` et `relancer` : l'activité visée.
    public var id: Int?
    /// Pour `claude`.
    public var moment: Moment?
    public var session: String?
    public var agent: String?
    /// L'app où se trouve la conversation, et son numéro dans l'app Claude : pour l'ouvrir d'un clic.
    public var app: String?
    public var conversation: String?

    public static func debut(titre: String, pid: Int32? = nil, cle: String) -> Demande {
        var demande = Demande(type: .debut, cle: cle, titre: titre)
        demande.pid = pid
        return demande
    }
    public static func claude(_ moment: Moment, session: String, titre: String, agent: String?, pid: Int32, app: String?, conversation: String?, cle: String) -> Demande {
        var demande = Demande(type: .claude, cle: cle, titre: titre)
        (demande.moment, demande.session, demande.agent, demande.pid) = (moment, session, agent, pid)
        (demande.app, demande.conversation) = (app, conversation)
        return demande
    }
    public static let relancer = Demande(type: .relancer)
    public static func suivre(cle: String) -> Demande { Demande(type: .suivre, cle: cle) }
    public static func fin(_ fin: Fin) -> Demande {
        switch fin {
        case .code(let code): Demande(type: .fin, code: code)
        case .signal(let signal): Demande(type: .fin, signal: signal)
        }
    }

    /// `nil` si la ligne n'est pas un message de cette version.
    public init?(ligne: Data) {
        guard let lu = try? JSONDecoder().decode(Demande.self, from: ligne), lu.v == Protocole.version else { return nil }
        self = lu
    }

    init(type: Genre, cle: String? = nil, titre: String? = nil, code: Int32? = nil, signal: Int32? = nil) {
        (self.type, self.cle, self.titre, self.code, self.signal) = (type, cle, titre, code, signal)
    }

    /// Une fin annonce un code ou un signal, pas les deux.
    public var commentFini: Fin? {
        switch (type, code, signal) {
        case (.fin, let code?, nil): .code(code)
        case (.fin, nil, let signal?): .signal(signal)
        default: nil
        }
    }
}

/// Ce que le service envoie à l'encoche, à la connexion puis à chaque changement.
public struct Vue: Codable, Equatable, Sendable {
    public struct Activite: Codable, Equatable, Sendable {
        public var id: Int
        public var titre: String
        public var etat: Etat
        /// Durée jusqu'à maintenant, ou jusqu'à la fin.
        public var secondes: Double
        /// Temps passé depuis la fin.
        public var finieDepuis: Double?
        /// Une conversation de Claude Code, pas une commande.
        public var claude: Bool?
        public var app: String?
        public var conversation: String?
        /// Combien de fois Claude a attendu une réponse : une nouvelle question se voit même si l'ancienne a été vue.
        public var attentes: Int?
        public var arretable: Bool?
        public var relancable: Bool?
    }

    public var v = Protocole.version
    /// Pour l'encoche fermée : la plus récente de celles qui tournent.
    public var enCours: Activite?
    /// Pour l'encoche fermée : la dernière finie, si rien n'a commencé depuis.
    public var finie: Activite?
    /// Pour l'onglet : tout ce qui tourne, puis les dernières finies, les plus récentes d'abord.
    public var actives: [Activite] = []
    public var finies: [Activite] = []

    public var vide: Bool { actives.isEmpty && finies.isEmpty }
}
