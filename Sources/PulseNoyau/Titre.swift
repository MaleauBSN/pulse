/// Le seul texte choisi par un programme et montré dans l'encoche.
/// Une ligne courte, sans caractère invisible : il ne peut ni déborder ni changer le sens de lecture.
public enum Titre {
    public static let longueur = 40

    public static func propre(_ texte: String) -> String {
        var visibles = String.UnicodeScalarView()
        for lettre in texte.unicodeScalars.prefix(400) {
            switch lettre.properties.generalCategory {
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator: visibles.append(" ")
            case .format, .privateUse, .surrogate, .unassigned: continue
            // Les accents empilés dépasseraient de la ligne.
            case .nonspacingMark, .enclosingMark:
                if let avant = visibles.last, avant.properties.generalCategory != .nonspacingMark { visibles.append(lettre) }
            default: visibles.append(lettre)
            }
        }
        let ligne = String(visibles).split(separator: " ").joined(separator: " ")
        if ligne.isEmpty { return "Commande" }
        return ligne.count <= longueur ? ligne : ligne.prefix(longueur - 1) + "…"
    }
}
