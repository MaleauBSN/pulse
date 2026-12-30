import Foundation
import Testing
@testable import PulseNoyau

@Suite("Titre")
struct TitreTests {
    @Test("Une seule ligne, sans caractère invisible", arguments: [
        ("Tests", "Tests"), ("  Tests\n\tunitaires ", "Tests unitaires"), ("a\u{1B}[31mb", "a [31mb"),
        ("\u{202E}abc\u{200B}", "abc"), ("", "Commande"), ("\n\u{200B}", "Commande"), ("Été 🚀", "Été 🚀"),
    ])
    func propre(texte: String, attendu: String) {
        #expect(Titre.propre(texte) == attendu)
    }

    @Test("Coupé à 40 lettres")
    func coupe() {
        #expect(Titre.propre(String(repeating: "a", count: 40)).count == 40)
        let long = Titre.propre(String(repeating: "a", count: 5000))
        #expect(long.count == 40 && long.hasSuffix("…"))
    }

    @Test("Les accents ne s'empilent pas")
    func accents() {
        #expect(Titre.propre("e" + String(repeating: "\u{0301}", count: 100)).unicodeScalars.count == 2)
    }
}

@Suite("Messages")
struct MessagesTests {
    @Test("Ce qui est écrit se relit", arguments: [
        Demande.debut(titre: "Tests \"été\"\n", cle: "abc"), .suivre(cle: "abc"), .fin(.code(3)), .fin(.signal(2)),
    ])
    func allerRetour(demande: Demande) {
        let ligne = Protocole.ligne(demande)
        #expect(ligne.last == 0x0A && ligne.dropLast().contains(0x0A) == false)
        #expect(Demande(ligne: ligne.dropLast()) == demande)
    }

    @Test("Refusés", arguments: ["", "GET / HTTP/1.1", "{}", "[]", #"{"v":2,"type":"suivre"}"#, #"{"v":1,"type":"effacer"}"#, #"{"v":1,"type":"fin","code":99999999999}"#])
    func refuses(ligne: String) {
        #expect(Demande(ligne: Data(ligne.utf8)) == nil)
    }

    @Test("Une fin a un code ou un signal, pas les deux")
    func fin() {
        #expect(Demande.fin(.code(3)).commentFini == .code(3))
        #expect(Demande.fin(.signal(2)).commentFini == .signal(2))
        #expect(Demande(type: .fin).commentFini == nil)
        #expect(Demande(type: .fin, code: 0, signal: 2).commentFini == nil)
        #expect(Demande(type: .debut, code: 0).commentFini == nil)
    }

    @Test("La clé")
    func cle() {
        #expect(Protocole.memeCle("abc", "abc"))
        #expect(!Protocole.memeCle("abc", "abd") && !Protocole.memeCle("abc", "ab") && !Protocole.memeCle("", ""))
    }
}

@Suite("Registre")
struct RegistreTests {
    let t = ContinuousClock.now

    @Test("Une activité commence, dure, puis finit")
    func vie() {
        var r = Registre()
        #expect(r.vue(a: t) == Vue())
        let id = r.commencer("Tests", a: t)
        let enCours = Vue.Activite(id: id, titre: "Tests", etat: .enCours, secondes: 5)
        #expect(r.vue(a: t + .seconds(5)) == Vue(enCours: enCours, actives: [enCours]))
        r.noter(.fin(.code(1)), pour: id, a: t + .seconds(8))
        let change = r.noter(.coupure, pour: id, a: t + .seconds(9))  // la connexion se ferme après la fin
        #expect(!change)
        let finie = Vue.Activite(id: id, titre: "Tests", etat: .rate, secondes: 8, finieDepuis: 2)
        #expect(r.vue(a: t + .seconds(10)) == Vue(finie: finie, finies: [finie]))
    }

    @Test("La plus récente s'affiche, puis l'autre revient")
    func plusieurs() {
        var r = Registre()
        let serveur = r.commencer("Serveur", a: t), tests = r.commencer("Tests", a: t)
        #expect(r.vue(a: t).enCours?.id == tests)
        r.noter(.fin(.code(0)), pour: tests, a: t)
        #expect(r.vue(a: t).enCours?.id == serveur)
        #expect(r.vue(a: t).finie?.id == tests)
    }

    @Test("Relancer efface l'ancien résultat")
    func relancer() {
        var r = Registre()
        r.noter(.fin(.code(1)), pour: r.commencer("Tests", a: t), a: t)
        _ = r.commencer("Tests", a: t)
        #expect(r.vue(a: t).finie == nil)
    }

    @Test("Une commande automatique courte reste dans l'onglet")
    func autoCourte() {
        var r = Registre()
        let rate = r.commencer("Tests", a: t)
        r.noter(.fin(.code(1)), pour: rate, a: t)
        let id = r.commencer("git status", source: .commande(auto: true), a: t + .seconds(1))
        #expect(r.vue(a: t + .seconds(2)).actives.map(\.id) == [id])
        #expect(r.vue(a: t + .seconds(2)).enCours == nil)
        #expect(r.vue(a: t + .seconds(2)).finie?.id == rate)  // un échec n'est pas effacé par une petite commande
        #expect(r.vue(a: t + .seconds(4)).enCours?.id == id)
        #expect(r.vue(a: t + .seconds(4)).finie == nil)
        r.noter(.fin(.code(0)), pour: id, a: t + .seconds(2))
        #expect(r.vue(a: t + .seconds(9)).finie?.id == rate)
        #expect(r.vue(a: t + .seconds(9)).finies.map(\.id) == [id, rate])
    }

    @Test("Une commande en pause est oubliée")
    func pause() {
        var r = Registre()
        let id = r.commencer("vite", source: .commande(auto: true), a: t)
        #expect(r.oublier(id) && !r.oublier(id))
        #expect(r.vue(a: t).vide)
    }

    @Test("Les 20 dernières finies")
    func memoire() {
        var r = Registre()
        for _ in 1...25 { r.noter(.fin(.code(0)), pour: r.commencer("x", a: t), a: t) }
        #expect(r.vue(a: t).finies.map(\.id) == Array((6...25).reversed()))
    }

    @Test("Claude : une question se voit, une réponse courte non")
    func claude() {
        var r = Registre()
        func dire(_ m: Moment, _ s: Double, agent: String = "") -> Bool { r.claude(m, session: "s", titre: "Claude · pulse", agent: agent, a: t + .seconds(s)) }
        #expect(dire(.debut, 0))
        #expect(r.vue(a: t + .seconds(60)).enCours == nil && r.vue(a: t).actives.count == 1)
        #expect(dire(.attend, 1) && !dire(.attend, 2))  // la même question annoncée deux fois
        #expect(r.vue(a: t).enCours?.etat == .attend && r.vue(a: t).enCours?.attentes == 1)
        #expect(!dire(.reprend, 3, agent: "autre"))  // un autre agent ne répond pas à la place
        #expect(dire(.reprend, 3) && dire(.attend, 4))
        #expect(r.vue(a: t).enCours?.attentes == 2)
        #expect(dire(.fini, 9))
        #expect(r.vue(a: t + .seconds(9)).finie == nil && r.vue(a: t + .seconds(9)).finies.first?.etat == .reussi)
        #expect(dire(.debut, 20) && dire(.rate, 40))
        #expect(r.vue(a: t + .seconds(41)).finie?.etat == .rate)
        #expect(r.vue(a: t + .seconds(41)).finies.count == 1)  // une ligne par conversation
        #expect(dire(.debut, 50) && dire(.interrompu, 51) && !dire(.interrompu, 52) && !dire(.fermee, 53))
        #expect(dire(.debut, 60) && dire(.fermee, 61))
        #expect(r.vue(a: t).actives.isEmpty)
    }

    @Test("Le nom de la conversation arrive après le début")
    func nomClaude() {
        var r = Registre()
        _ = r.claude(.debut, session: "s", titre: "Claude · pulse", a: t)
        _ = r.claude(.fini, session: "s", titre: "Encoche", a: t + .seconds(20))
        #expect(r.vue(a: t + .seconds(20)).finie?.titre == "Encoche")
    }

    @Test("Une question passe avant un chrono plus récent")
    func questionAvant() {
        var r = Registre()
        _ = r.claude(.attend, session: "s", titre: "Claude", a: t)
        _ = r.commencer("Tests", a: t + .seconds(1))
        #expect(r.vue(a: t + .seconds(2)).enCours?.etat == .attend)
    }

    @Test("On ne relance que ce qui est fini")
    func relancable() {
        var r = Registre()
        let id = r.commencer("Tests", arretable: true, a: t)
        #expect(r.vue(a: t).actives[0].arretable == true && !r.relancable(true, id))
        r.noter(.fin(.code(0)), pour: id, a: t)
        #expect(r.relancable(true, id) && r.vue(a: t).finies[0].relancable == true && r.vue(a: t).finies[0].arretable == nil)
        #expect(r.relancable(false, id) && !r.relancable(false, id))
    }

    @Test("Une activité inconnue ne change rien")
    func inconnue() {
        var r = Registre()
        r.noter(.coupure, pour: 12, a: t)
        #expect(r.vue(a: t) == Vue())
    }
}
