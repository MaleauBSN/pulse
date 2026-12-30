import Testing
@testable import PulseNoyau

@Suite("Règles d'état")
struct EtatTests {
    @Test("1. Une activité finie ne change plus", arguments: [Etat.reussi, .rate, .interrompu, .perdu])
    func finie(etat: Etat) {
        #expect(etat.apres(.coupure) == etat)
        #expect(etat.apres(.fin(.code(0))) == etat)
        #expect(etat.apres(.fin(.code(1))) == etat)
    }

    @Test("2. Une coupure donne perdu")
    func coupure() {
        #expect(Etat.enCours.apres(.coupure) == .perdu)
    }

    @Test("3. Le code 0 donne réussi")
    func reussite() {
        #expect(Etat.enCours.apres(.fin(.code(0))) == .reussi)
    }

    @Test("3. Un autre code donne raté", arguments: [Int32(1), 2, 15, 126, 127, 128, 255])
    func echec(code: Int32) {
        #expect(Etat.enCours.apres(.fin(.code(code))) == .rate)
    }

    @Test("4. Un arrêt demandé donne interrompu", arguments: [Int32(1), 2, 3, 15])
    func arret(signal: Int32) {
        #expect(Etat.enCours.apres(.fin(.signal(signal))) == .interrompu)
    }

    @Test("4. Un plantage donne raté", arguments: [Int32(6), 9, 11])
    func plantage(signal: Int32) {
        #expect(Etat.enCours.apres(.fin(.signal(signal))) == .rate)
    }

    @Test("5. 128 + un signal d'arrêt donne interrompu", arguments: [Int32(129), 130, 131, 143])
    func codeDArret(code: Int32) {
        #expect(Etat.enCours.apres(.fin(.code(code))) == .interrompu)
    }

    @Test("5. 128 + un autre signal donne raté", arguments: [Int32(134), 137, 139])
    func codeDePlantage(code: Int32) {
        #expect(Etat.enCours.apres(.fin(.code(code))) == .rate)
    }
}
