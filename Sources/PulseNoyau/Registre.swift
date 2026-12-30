/// Les activités connues, en mémoire seulement. L'heure est donnée de l'extérieur, pour pouvoir tester.
public struct Registre: Sendable {
    public typealias Instant = ContinuousClock.Instant

    /// Une commande automatique plus courte n'apparaît pas dans l'encoche fermée.
    public static let delaiAuto = Duration.seconds(3)
    /// Une réponse de Claude plus courte non plus : je suis sans doute encore devant.
    public static let delaiClaude = Duration.seconds(10)
    public static let memoire = 20

    public enum Source: Equatable, Sendable {
        case commande(auto: Bool)
        /// Une conversation de Claude Code.
        case claude(session: String)
    }

    private struct Activite {
        let id: Int
        var titre: String
        let source: Source
        let debut: Instant
        var etat = Etat.enCours
        var fin: Instant?
        /// Ceux qui attendent une réponse dans cette conversation : Claude ("") ou un de ses agents.
        var enAttente: Set<String> = []
        var attentes = 0
        var app: String?
        var conversation: String?
        var arretable = false
        var relancable = false

        func visibleFermee(a instant: Instant) -> Bool {
            let duree = debut.duration(to: fin ?? instant)
            switch source {
            case .commande(let auto): return !auto || duree >= Registre.delaiAuto
            case .claude: return etat == .attend || (fin != nil && duree >= Registre.delaiClaude)
            }
        }
    }

    private var actives: [Activite] = []
    private var finies: [Activite] = []  // la plus récente d'abord
    private var dernierId = 0

    public init() {}

    public mutating func commencer(_ titre: String, source: Source = .commande(auto: false), arretable: Bool = false, a instant: Instant) -> Int {
        dernierId += 1
        actives.append(Activite(id: dernierId, titre: Titre.propre(titre), source: source, debut: instant, arretable: arretable))
        return dernierId
    }

    /// Faux, et sans effet, si l'activité est déjà finie ou inconnue.
    @discardableResult
    public mutating func noter(_ evenement: Evenement, pour id: Int, a instant: Instant) -> Bool {
        guard let place = actives.firstIndex(where: { $0.id == id }) else { return false }
        var activite = actives[place]
        activite.etat = activite.etat.apres(evenement)
        guard activite.fin == nil, activite.etat != .enCours, activite.etat != .attend else { return false }
        activite.fin = instant
        activite.arretable = false
        actives.remove(at: place)
        finies.insert(activite, at: 0)
        if finies.count > Self.memoire { finies.removeLast() }
        return true
    }

    /// Une commande mise en pause n'a pas de résultat : elle disparaît.
    @discardableResult
    public mutating func oublier(_ id: Int) -> Bool {
        guard let place = actives.firstIndex(where: { $0.id == id }) else { return false }
        actives.remove(at: place)
        return true
    }

    /// Vrai tant que le terminal qui a lancé la commande peut la relancer.
    @discardableResult
    public mutating func relancable(_ oui: Bool, _ id: Int) -> Bool {
        guard let place = finies.firstIndex(where: { $0.id == id }), finies[place].relancable != oui else { return false }
        finies[place].relancable = oui
        return true
    }

    // MARK: - Claude Code

    public func active(session: String) -> Int? { actives.last { $0.source == .claude(session: session) }?.id }

    /// Ce que Claude Code vient de dire. Faux si rien ne change.
    public mutating func claude(_ moment: Moment, session: String, titre: String, agent: String = "", app: String? = nil, conversation: String? = nil, a instant: Instant) -> Bool {
        let source = Source.claude(session: session)
        var id = active(session: session)
        // Claude donne un nom à la conversation après le premier message.
        if let place = actives.firstIndex(where: { $0.id == id }) { actives[place].titre = Titre.propre(titre) }
        switch moment {
        case .debut, .attend, .reprend:
            let nouveau = id == nil
            if moment == .debut, let ancien = id {
                // Un message envoyé pendant que Claude travaille ne remet pas le chrono à zéro.
                return reprendre(ancien, agent: nil)
            }
            if id == nil {
                // Une seule ligne par conversation.
                finies.removeAll { $0.source == source }
                id = commencer(titre, source: source, a: instant)
            }
            let place = actives.firstIndex { $0.id == id }!
            (actives[place].app, actives[place].conversation) = (app, conversation)
            guard moment == .attend else { return reprendre(id!, agent: agent) || nouveau }
            guard actives[place].enAttente.insert(agent).inserted else { return nouveau }
            actives[place].etat = .attend
            actives[place].attentes += 1
            return true
        case .fini, .rate, .interrompu:
            guard let id else { return false }
            let fin: Fin = moment == .fini ? .code(0) : moment == .rate ? .code(1) : .signal(2)
            return noter(.fin(fin), pour: id, a: instant)
        case .fermee:
            return id.map { oublier($0) } ?? false
        }
    }

    private mutating func reprendre(_ id: Int, agent: String?) -> Bool {
        guard let place = actives.firstIndex(where: { $0.id == id }), actives[place].etat == .attend else { return false }
        if let agent { actives[place].enAttente.remove(agent) } else { actives[place].enAttente = [] }
        guard actives[place].enAttente.isEmpty else { return false }
        actives[place].etat = .enCours
        return true
    }

    // MARK: - Ce que voit l'encoche

    public func vue(a instant: Instant) -> Vue {
        func ligne(_ a: Activite) -> Vue.Activite {
            var claude: Bool?
            if case .claude = a.source { claude = true }
            return Vue.Activite(id: a.id, titre: a.titre, etat: a.etat, secondes: a.debut.duration(to: a.fin ?? instant) / .seconds(1),
                                finieDepuis: a.fin.map { $0.duration(to: instant) / .seconds(1) }, claude: claude, app: a.app, conversation: a.conversation,
                                attentes: a.attentes > 0 ? a.attentes : nil, arretable: a.arretable ? true : nil, relancable: a.relancable ? true : nil)
        }
        // Une question posée passe avant un chrono.
        let enCours = actives.last { $0.etat == .attend } ?? actives.last { $0.visibleFermee(a: instant) }
        // Lancer une autre commande efface l'ancien résultat.
        let finie = finies.first { $0.visibleFermee(a: instant) }.flatMap { f in enCours.map { $0.debut >= f.fin! && $0.id > f.id } == true ? nil : f }
        return Vue(enCours: enCours.map(ligne), finie: finie.map(ligne), actives: actives.reversed().map(ligne), finies: finies.map(ligne))
    }
}
