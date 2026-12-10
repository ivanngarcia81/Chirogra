import Foundation
import Testing
@testable import ChirograUI

/// Revisión externa del 10-dic (2): al bajar a un plan con menos bancos, el servidor dice en `conexiones` cuáles pasan del
/// tope y cuándo se desconectan (`de_mas`), y cuáles ya se desconectaron por eso (`quitadas_por_tope`), aparte de los
/// 30 días sin plan (`desconectadas`), que las apps de antes leen como «sin plan».
@MainActor
@Suite("Banco: bancos de más al bajar de plan")
struct BankOverLimitTests {
    @Test("La respuesta del servidor nuevo trae los de más y los quitados por el tope, aparte de los de «sin plan»")
    func newServer() throws {
        let json = """
        {"conexiones": [], "plan_vence": "2027-01-09T15:00:00.000Z",
         "desconectadas": [{"id": "a", "institucion": "Ribera Bank", "desconectada_el": "2026-12-01T15:00:00.000Z"}],
         "de_mas": {"tope": 10, "conexiones": ["k", "l"], "el": "2027-01-09T15:00:00.123Z"},
         "quitadas_por_tope": [{"id": "m", "institucion": "Banco 12", "desconectada_el": "2026-12-09T15:00:00.000Z"}]}
        """
        let snapshot = try BankServer.snapshot(from: Data(json.utf8))
        let over = try #require(snapshot.overLimit)
        #expect(over.cap == 10)
        #expect(over.connections == ["k", "l"])
        let date = try #require(ISO8601DateFormatter().date(from: "2027-01-09T15:00:00Z"))
        #expect(abs(over.date.timeIntervalSince(date) - 0.123) < 0.001)   // con milésimas, como `JSON.stringify`
        #expect(Array(snapshot.planDisconnected.keys) == ["a"])
        #expect(Array(snapshot.overLimitDisconnected.keys) == ["m"])
    }

    @Test("Con un servidor de antes (sin `de_mas` ni `quitadas_por_tope`), todo sigue como antes")
    func oldServer() throws {
        let json = #"{"conexiones": [], "plan_vence": null, "desconectadas": []}"#
        let snapshot = try BankServer.snapshot(from: Data(json.utf8))
        #expect(snapshot.overLimit == nil)
        #expect(snapshot.overLimitDisconnected.isEmpty)
        #expect(snapshot.planExpires == nil)
    }
}
