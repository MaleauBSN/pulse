/// Les activités connues, en mémoire seulement. L'heure est donnée de l'extérieur, pour pouvoir tester.
public struct Registre: Sendable {
    public typealias Instant = ContinuousClock.Instant

    /// Une commande automatique plus courte n'apparaît pas dans l'encoche fermée.
    public static let delaiAuto = Duration.seconds(3)
    public static let memoire = 20

    private struct Activite {
        let id: Int
        let titre: String
        let auto: Bool
        let debut: Instant
        var etat = Etat.enCours
        var fin: Instant?

        func visibleFermee(a instant: Instant) -> Bool { !auto || debut.duration(to: fin ?? instant) >= Registre.delaiAuto }
    }

    private var actives: [Activite] = []
    private var finies: [Activite] = []  // la plus récente d'abord
    private var dernierId = 0

    public init() {}

    public mutating func commencer(_ titre: String, auto: Bool = false, a instant: Instant) -> Int {
        dernierId += 1
        actives.append(Activite(id: dernierId, titre: Titre.propre(titre), auto: auto, debut: instant))
        return dernierId
    }

    /// Faux, et sans effet, si l'activité est déjà finie ou inconnue.
    @discardableResult
    public mutating func noter(_ evenement: Evenement, pour id: Int, a instant: Instant) -> Bool {
        guard let place = actives.firstIndex(where: { $0.id == id }) else { return false }
        var activite = actives[place]
        activite.etat = activite.etat.apres(evenement)
        guard activite.etat != .enCours else { return false }
        activite.fin = instant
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

    public func vue(a instant: Instant) -> Vue {
        func ligne(_ a: Activite) -> Vue.Activite {
            Vue.Activite(id: a.id, titre: a.titre, etat: a.etat, secondes: a.debut.duration(to: a.fin ?? instant) / .seconds(1),
                         finieDepuis: a.fin.map { $0.duration(to: instant) / .seconds(1) })
        }
        let enCours = actives.last { $0.visibleFermee(a: instant) }
        // Lancer une autre commande efface l'ancien résultat.
        let finie = finies.first { $0.visibleFermee(a: instant) }.flatMap { f in (enCours?.id ?? 0) > f.id && enCours!.debut >= f.fin! ? nil : f }
        return Vue(enCours: enCours.map(ligne), finie: finie.map(ligne), actives: actives.reversed().map(ligne), finies: finies.map(ligne))
    }
}
