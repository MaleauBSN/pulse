/// Comment un programme s'est terminé, d'après macOS.
public enum Fin: Equatable, Sendable {
    /// Il s'est arrêté seul, avec un code : 0 veut dire que tout va bien.
    case code(Int32)
    /// Un signal l'a arrêté : 2 pour Ctrl+C, 11 pour un plantage mémoire.
    case signal(Int32)
}

/// Ce que le service peut apprendre sur une activité.
public enum Evenement: Equatable, Sendable {
    case fin(Fin)
    /// La connexion s'est coupée avant l'annonce de la fin.
    case coupure
}

/// Une étape d'une conversation de Claude Code.
public enum Moment: String, Codable, Equatable, Sendable {
    case debut, attend, reprend, fini, rate, interrompu, fermee
}

/// Ce que l'encoche affiche.
public enum Etat: String, Codable, Equatable, Sendable {
    case enCours
    /// Claude Code a posé une question ou demande une autorisation.
    case attend
    case reussi
    case rate
    case interrompu
    case perdu

    /// Les signaux qui veulent dire « quelqu'un a demandé l'arrêt » :
    /// 1 terminal fermé, 2 Ctrl+C, 3 Ctrl+\, 15 arrêt demandé par `kill`.
    static let signauxArret: Set<Int32> = [1, 2, 3, 15]

    /// L'état après un événement.
    ///
    /// 1. Une activité finie ne change plus.
    /// 2. Une coupure donne `perdu`.
    /// 3. Le code 0 donne `reussi`, un autre code donne `rate`.
    /// 4. Un signal de `signauxArret` donne `interrompu`, un autre signal donne `rate`.
    /// 5. Certains programmes attrapent Ctrl+C puis rendent 128 + le signal, donc 130.
    ///    Ces codes donnent aussi `interrompu`.
    public func apres(_ evenement: Evenement) -> Etat {
        guard self == .enCours || self == .attend else { return self }
        switch evenement {
        case .coupure: return .perdu
        case .fin(.code(0)): return .reussi
        case .fin(.code(let code)): return Self.signauxArret.contains(code - 128) ? .interrompu : .rate
        case .fin(.signal(let signal)): return Self.signauxArret.contains(signal) ? .interrompu : .rate
        }
    }
}
