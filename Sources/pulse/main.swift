import Foundation
import PulseNoyau

let aide = """
    pulse run "Tests" -- npm test   lance une commande et la montre dans l'encoche
    pulse run -- npm test           pareil, avec le nom du programme comme titre
    pulse etat                      liste les commandes en cours et les dernières finies
    pulse installer                 lance le service maintenant et à chaque ouverture de session
    pulse retirer                   arrête le service et ne le lance plus
    pulse shell                     donne le code à charger dans zsh pour suivre chaque commande
    pulse claude                    appelé par Claude Code, pour montrer quand il a fini ou attend
    pulse service                   lance le service dans ce terminal
    """

func refuser(_ message: String) -> Never {
    FileHandle.standardError.write(Data("pulse : \(message)\n\n\(aide)\n".utf8))
    exit(2)
}

func montrerEtat() {
    guard let cle = Reglages.cle(), let liaison = Liaison() else {
        print("Le service ne tourne pas. Pour le lancer : pulse installer")
        exit(1)
    }
    liaison.envoyer(.suivre(cle: cle))
    guard let ligne = liaison.lire(), let vue = try? JSONDecoder().decode(Vue.self, from: ligne) else {
        print("Le service ne répond pas comme prévu.")
        exit(1)
    }
    let mots: [Etat: String] = [.enCours: "en cours", .attend: "attend une réponse", .reussi: "réussi", .rate: "raté", .interrompu: "interrompu", .perdu: "perdu"]
    for activite in vue.actives + vue.finies {
        let s = Int(activite.secondes.rounded())
        print("\(activite.titre) : \(mots[activite.etat]!), \(s / 60):\(String(format: "%02d", s % 60))")
    }
    if vue.vide { print("Aucune activité.") }
}

let arguments = CommandLine.arguments
switch arguments.dropFirst().first {
case "run":
    guard let separateur = arguments.firstIndex(of: "--"), separateur <= 3, separateur + 1 < arguments.count else {
        refuser("il faut écrire : pulse run \"Titre\" -- commande")
    }
    Lancer.run(titre: separateur == 3 ? arguments[2] : nil, position: separateur + 1)
case "etat" where arguments.count == 2:
    montrerEtat()
case "shell" where arguments.count == 2:
    print(Shell.code)
case "touche" where arguments.count == 2:
    Shell.touche()
case "claude" where arguments.count == 2:
    Claude.prevenir()
case "service" where arguments.count == 2:
    do {
        try Service(port: Reglages.port, cle: Reglages.cleOuNouvelle()).servir()
    } catch {
        FileHandle.standardError.write(Data("pulse : \(error.localizedDescription)\n".utf8))
        exit(1)
    }
case "installer" where arguments.count == 2:
    do { try Installer.installer() } catch {
        FileHandle.standardError.write(Data("pulse : \(error.localizedDescription)\n".utf8))
        exit(1)
    }
case "retirer" where arguments.count == 2:
    Installer.retirer()
case nil, "-h", "--help", "aide":
    print(aide)
default:
    refuser("commande inconnue")
}
