import ChirograCore
import ChirograData
import Foundation
import SwiftData
import Testing
@testable import ChirograUI

/// Revisión 3 (9-dic), el asistente en la app: el corte por gasto, el rechazo que atascaba la conversación, la pregunta
/// demasiado larga, la cantidad infinita de un borrador y la pregunta que seguía al cerrar o al cambiar de empresa.
/// Sin red: el servidor es `FakeServer`.
@MainActor
@Suite("Asistente: revisión 3")
struct AssistantRev3Tests {
    let container: ModelContainer
    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ChirograStore.makeContainer(inMemory: true)
        _ = try Bookkeeper(context: container.mainContext, actor: "Pruebas")
            .setUpCompany(legalName: "Asistente LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
    }

    // MARK: Servidor falso

    /// Contesta lo que se le pone en `replies`, en orden; con `holds`, espera a que la prueba la suelte (`release`).
    @MainActor
    final class FakeServer {
        var replies: [Result<AssistantReply, Error>] = []
        var requests: [AssistantServer.Request] = []
        var holds = false
        private var waiting: CheckedContinuation<Void, Never>?

        var transport: AssistantTransport {
            AssistantTransport(proofs: { (nil, nil) }, send: { [self] request in
                requests.append(request)
                if holds { await withCheckedContinuation { waiting = $0 } }
                return try replies.removeFirst().get()
            })
        }

        var isWaiting: Bool { waiting != nil }

        func release() {
            waiting?.resume()
            waiting = nil
        }
    }

    static func text(_ text: String) -> JSONValue { .object(["type": .string("text"), "text": .string(text)]) }
    static let thinking: JSONValue = .object(["type": .string("thinking"), "thinking": .string(""), "signature": .string("x")])
    static func toolUse(_ name: String, _ input: JSONValue = .object([:])) -> JSONValue {
        .object(["type": .string("tool_use"), "id": .string("toolu_\(name)"), "name": .string(name), "input": input])
    }
    static func reply(_ blocks: [JSONValue], stop: String) -> Result<AssistantReply, Error> {
        .success(AssistantReply(contenido: blocks, parada: stop, error: nil, clase: nil))
    }

    func makeState(_ server: FakeServer) -> AssistantState {
        let state = AssistantState()
        state.transport = server.transport
        return state
    }

    /// Hasta que la pregunta termina (o la prueba la deja esperando en el servidor).
    func settle(_ state: AssistantState, _ server: FakeServer) async {
        // Primero deja correr lo que esté en cola (una tarea vieja que se acaba de soltar), y luego espera a la actual.
        for _ in 0..<20 { await Task.yield() }
        for _ in 0..<2_000 where state.isWorking && !server.isWaiting { await Task.yield() }
    }

    func texts(_ state: AssistantState) -> [String] {
        state.messages.compactMap { if case .text(let text) = $0.content { text } else { nil } }
    }

    func roles(_ request: AssistantServer.Request) -> [String] { request.mensajes.compactMap { $0["role"]?.string } }

    // MARK: 1. El corte por gasto

    @Test("429 con «motivo: gasto»: el tope de gasto, no las preguntas; sin «motivo», las preguntas como antes")
    func spendingLimit() throws {
        func error(_ status: Int, _ body: String) -> AssistantServerError? {
            do { _ = try AssistantServer.reply(status: status, data: Data(body.utf8)); return nil } catch {
                return error as? AssistantServerError
            }
        }
        #expect(error(429, #"{"error":"limite","motivo":"gasto","clase":"suscripcion","preguntas":{"usadas":100,"limite":100}}"#)
                == .spendingLimit(freeUse: false))
        #expect(error(429, #"{"error":"limite","motivo":"gasto","clase":"libre"}"#) == .spendingLimit(freeUse: true))
        #expect(error(429, #"{"error":"limite","motivo":"gasto","clase":"prueba"}"#) == .spendingLimit(freeUse: false))
        #expect(error(429, #"{"error":"limite","clase":"suscripcion"}"#) == .limit(freeUse: false))
        #expect(error(429, #"{"error":"limite","clase":"libre"}"#) == .limit(freeUse: true))
        #expect(error(429, "") == .limit(freeUse: false))
        #expect(error(400, #"{"error":"peticion"}"#) == .rejected)
        #expect(error(413, #"{"error":"demasiado_largo"}"#) == .rejected)
        #expect(error(403, "{}") == .noSubscription)
        #expect(error(503, "{}") == .busy)
        #expect(error(502, "{}") == .server)
        #expect(error(200, "{}") == .server)
        #expect(try AssistantServer.reply(status: 200, data: Data(#"{"contenido":[],"parada":"end_turn"}"#.utf8)).parada == "end_turn")

        let month = AssistantState.explain(AssistantServerError.spendingLimit(freeUse: false))
        #expect(month.contains("uso máximo") && !month.contains("100") && !month.contains("día 1"))
        let free = AssistantState.explain(AssistantServerError.spendingLimit(freeUse: true))
        #expect(free.contains("prueba") && !free.contains("20 preguntas"))
        // Las preguntas del mes: sin prometer una cifra ni un día (el servidor corta también por gasto y por vueltas, y su
        // mes va en hora UTC).
        let questions = AssistantState.explain(AssistantServerError.limit(freeUse: false))
        #expect(questions.contains("máximo de preguntas") && !questions.contains("100") && !questions.contains("día 1"))
        #expect(AssistantState.explain(AssistantServerError.limit(freeUse: true)).contains("hasta 100 preguntas"))
    }

    @Test("429 con «motivo: vueltas» (o uno que no se conoce): el uso máximo, no las preguntas")
    func otherLimitReasons() throws {
        func error(_ body: String) -> AssistantServerError? {
            do { _ = try AssistantServer.reply(status: 429, data: Data(body.utf8)); return nil } catch {
                return error as? AssistantServerError
            }
        }
        #expect(error(#"{"error":"limite","motivo":"vueltas","clase":"suscripcion","preguntas":{"usadas":40,"limite":100}}"#)
                == .spendingLimit(freeUse: false))
        #expect(error(#"{"error":"limite","motivo":"vueltas","clase":"libre"}"#) == .spendingLimit(freeUse: true))
        #expect(error(#"{"error":"limite","motivo":"otro","clase":"suscripcion"}"#) == .spendingLimit(freeUse: false))
        #expect(error(#"{"error":"limite","motivo":null,"clase":"libre"}"#) == .limit(freeUse: true))
    }

    // MARK: 2. Rechazos y paradas que no se conocen

    @Test("Un rechazo sin texto no se guarda: se quita la pregunta y la siguiente va bien formada")
    func refusalDoesNotStick() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([], stop: "refusal"), Self.reply([Self.text("Hola")], stop: "end_turn")]
        let state = makeState(server)

        state.ask("¿Algo raro?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(!state.isWorking)
        #expect(texts(state).last == "No puedo ayudarte con esa pregunta. Prueba a preguntarlo de otra forma.")

        state.ask("¿Cuánto gané?", context: context, basis: .accrual)
        await settle(state, server)
        // Sin la pregunta rechazada ni un turno del asistente vacío (la API lo rechaza y todo fallaba después).
        #expect(server.requests.count == 2)
        #expect(roles(server.requests[1]) == ["user"])
        #expect(server.requests[1].mensajes[0]["content"]?.string == "¿Cuánto gané?")
        #expect(texts(state).last == "Hola")
    }

    @Test("Un rechazo con texto a medias tampoco se guarda ni se enseña")
    func refusalWithPartialText() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.text("Claro, para eso pri")], stop: "refusal")]
        let state = makeState(server)
        state.ask("¿Algo raro?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(!texts(state).contains("Claro, para eso pri"))
        #expect(texts(state).last == "No puedo ayudarte con esa pregunta. Prueba a preguntarlo de otra forma.")
    }

    @Test("Respuesta final con un tool_use sin resultado (max_tokens): se enseña el texto y no se guarda el tool_use")
    func danglingToolUse() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.thinking, Self.text("Te debo una parte"), Self.toolUse("por_cobrar")], stop: "max_tokens"),
                          Self.reply([Self.text("Listo")], stop: "end_turn")]
        let state = makeState(server)
        state.ask("¿Quién me debe?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(texts(state).last == "Te debo una parte")

        state.ask("¿Y luego?", context: context, basis: .accrual)
        await settle(state, server)
        let kept = server.requests[1].mensajes
        #expect(roles(server.requests[1]) == ["user", "assistant", "user"])
        guard case .array(let blocks)? = kept[1]["content"] else { Issue.record("sin bloques"); return }
        #expect(blocks.map { $0["type"]?.string } == ["thinking", "text"])
    }

    @Test("Una parada que no se conoce y sin texto: se trata como un fallo y no queda nada en la conversación")
    func unknownStopWithoutText() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.thinking], stop: "pause_turn"), Self.reply([Self.text("Bien")], stop: "end_turn")]
        let state = makeState(server)
        state.ask("¿Hola?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(texts(state).last == "No pude contestar ahora. Prueba otra vez en un momento.")
        state.ask("¿Otra?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(roles(server.requests[1]) == ["user"])
    }

    @Test("Una vuelta con herramienta sigue igual: el resultado vuelve y la respuesta final se guarda")
    func toolRoundStillWorks() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.thinking, Self.toolUse("saldos_cuentas")], stop: "tool_use"),
                          Self.reply([Self.text("Tienes $0.00")], stop: "end_turn")]
        let state = makeState(server)
        state.ask("¿Cuánto tengo?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(roles(server.requests[1]) == ["user", "assistant", "user"])
        guard case .array(let results)? = server.requests[1].mensajes[2]["content"] else { Issue.record("sin resultados"); return }
        #expect(results.first?["type"]?.string == "tool_result")
        #expect(texts(state).last == "Tienes $0.00")
    }

    // MARK: 3. Pregunta demasiado larga

    @Test("Más de 8.000 caracteres (UTF-16, como el servidor): no se manda y se explica")
    func tooLong() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.text("Ok")], stop: "end_turn")]
        let state = makeState(server)

        #expect(AssistantState.tooLongWarning(String(repeating: "a", count: 8_000)) == nil)
        #expect(AssistantState.tooLongWarning("  " + String(repeating: "a", count: 8_000) + "\n") == nil)
        #expect(AssistantState.tooLongWarning(String(repeating: "a", count: 8_001)) != nil)
        // 4.001 caracteres, pero 8.002 unidades UTF-16: el servidor (JavaScript) lo cuenta así.
        #expect(AssistantState.tooLongWarning(String(repeating: "😀", count: 4_001)) != nil)

        state.ask(String(repeating: "a", count: 8_001), context: context, basis: .accrual)
        await settle(state, server)
        #expect(server.requests.isEmpty)
        #expect(!state.isWorking)
        #expect(state.messages.count == 1)
        #expect(texts(state).first?.contains("demasiado largo") == true)

        state.ask(String(repeating: "a", count: 8_000), context: context, basis: .accrual)
        await settle(state, server)
        #expect(server.requests.count == 1)
    }

    @Test("Las notas de la app van en su bloque y recortadas: una nota larga no atasca las preguntas")
    func notesAreClipped() {
        #expect(AssistantState.noteText("Guardó el gasto.") == "[Nota de la app] Guardó el gasto.")
        let long = AssistantState.noteText(String(repeating: "😀", count: 5_000))
        #expect(long.utf16.count <= 2_000)
        #expect(long.hasPrefix("[Nota de la app] ") && long.hasSuffix("…"))
    }

    // MARK: 4. Cantidades del borrador

    func prepareInvoice(_ line: [String: JSONValue]) throws -> (AssistantDraft?, [String: Any]) {
        let (draft, json) = try #require(AssistantDrafts.prepare("preparar_factura", input: .object([
            "lineas": .array([.object(line)])]), context: context, now: Date()))
        return (draft, try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]))
    }

    @Test("Cantidades infinitas, sin número o enormes: sin tarjeta y con el motivo para Claude",
          arguments: ["1e400", "inf", "-inf", "nan", "1000001", "1e300"])
    func badQuantity(_ quantity: String) throws {
        let (draft, result) = try prepareInvoice(["descripcion": .string("Diseño"), "cantidad": .string(quantity), "precio": .number(60)])
        #expect(draft == nil)
        #expect((result["error"] as? String)?.contains("cantidad") == true)
    }

    @Test("Cantidades razonables siguen igual; 0 o menos cuentan como 1")
    func goodQuantity() throws {
        let (three, _) = try prepareInvoice(["descripcion": .string("Diseño"), "cantidad": .string("3"), "precio": .number(60)])
        guard case .invoice(let input)? = three?.payload else { Issue.record("sin borrador"); return }
        #expect(input.lines.first?.amount == 18_000)
        let (zero, _) = try prepareInvoice(["descripcion": .string("Diseño"), "cantidad": .number(0), "precio": .number(60)])
        guard case .invoice(let zeroInput)? = zero?.payload else { Issue.record("sin borrador"); return }
        #expect(zeroInput.lines.first?.quantity == 1)
        let (million, _) = try prepareInvoice(["descripcion": .string("Tornillos"), "cantidad": .number(1_000_000), "precio": .number(0.01)])
        #expect(million != nil)
    }

    @Test("Precio × cantidad, o la suma de las líneas, por encima del tope: sin tarjeta")
    func amountOverLimit() throws {
        // $10,000 millones × 1.000 = $10 billones, por encima de los $100,000 millones del tope.
        let (big, result) = try prepareInvoice(["descripcion": .string("Obra"), "cantidad": .number(1_000), "precio": .number(1e10)])
        #expect(big == nil)
        #expect((result["error"] as? String)?.contains("máximo") == true)

        let (draft, json) = try #require(AssistantDrafts.prepare("preparar_factura", input: .object(["lineas": .array([
            .object(["descripcion": .string("A"), "precio": .number(6e10)]),
            .object(["descripcion": .string("B"), "precio": .number(6e10)]),
        ])]), context: context, now: Date()))
        #expect(draft == nil)
        #expect(json.contains("suma"))
    }

    @Test("«minutos» de una cita: infinito o enorme ya no cierra la app; lo normal sigue igual",
          arguments: ["1e400", "inf", "1e30", "-1e30", "20000"])
    func badMinutes(_ minutes: String) throws {
        let (draft, json) = try #require(AssistantDrafts.prepare("preparar_cita", input: .object([
            "titulo": .string("Visita"), "inicio": .string("2026-12-10 10:00"), "minutos": .string(minutes)]),
            context: context, now: Date()))
        #expect(draft == nil)
        #expect(json.contains("duración"))
    }

    @Test("Una cita de 90 minutos sigue saliendo")
    func goodMinutes() throws {
        let (draft, _) = try #require(AssistantDrafts.prepare("preparar_cita", input: .object([
            "titulo": .string("Visita"), "inicio": .string("2026-12-10 10:00"), "minutos": .number(90)]),
            context: context, now: Date()))
        guard case .appointment(let input)? = draft?.payload else { Issue.record("sin borrador"); return }
        #expect(input.durationMinutes == 90)
    }

    // MARK: 5. La pregunta en curso se deja

    @Test("«Conversación nueva» con una pregunta en curso: la deja y lo que llegue después no se mete")
    func resetWhileWorking() async throws {
        let server = FakeServer()
        server.holds = true
        server.replies = [Self.reply([Self.text("Tarde")], stop: "end_turn"), Self.reply([Self.text("Nueva")], stop: "end_turn")]
        let state = makeState(server)
        state.ask("¿Primera?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(state.isWorking && server.isWaiting)

        state.reset()
        #expect(!state.isWorking)
        #expect(state.messages.isEmpty)

        // Una pregunta nueva antes de que vuelva la vieja: la vieja no le quita «trabajando» ni mete su respuesta.
        server.release()
        await settle(state, server)
        state.ask("¿Segunda?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(state.isWorking)
        server.release()
        await settle(state, server)
        #expect(!state.isWorking)
        #expect(texts(state) == ["¿Segunda?", "Nueva"])
        #expect(roles(server.requests[1]) == ["user"])
    }

    @Test("Cerrar el asistente deja la pregunta: se dice, y la conversación vuelve a como estaba")
    func closeCancels() async throws {
        let server = FakeServer()
        server.holds = true
        server.replies = [Self.reply([Self.text("Tarde")], stop: "end_turn"), Self.reply([Self.text("Ahora sí")], stop: "end_turn")]
        let state = makeState(server)
        state.isOpen = true
        state.ask("¿Primera?", context: context, basis: .accrual)
        await settle(state, server)

        state.isOpen = false
        #expect(!state.isWorking)
        #expect(texts(state).last == "La pregunta se canceló al cerrar el asistente. Puedes hacerla otra vez.")
        server.release()
        await settle(state, server)
        #expect(!texts(state).contains("Tarde"))

        state.isOpen = true
        state.ask("¿Otra vez?", context: context, basis: .accrual)
        await settle(state, server)
        server.release()
        await settle(state, server)
        #expect(roles(server.requests[1]) == ["user"])
        #expect(texts(state).last == "Ahora sí")
    }

    @Test("Otra empresa (u otra copia de los libros): la conversación empieza de nuevo y la pregunta se deja")
    func companyChange() async throws {
        let server = FakeServer()
        server.replies = [Self.reply([Self.text("De A")], stop: "end_turn"), Self.reply([Self.text("Tarde")], stop: "end_turn")]
        let state = makeState(server)
        state.useBooks("A#0")
        state.ask("¿Cuánto gané?", context: context, basis: .accrual)
        await settle(state, server)
        #expect(texts(state) == ["¿Cuánto gané?", "De A"])
        state.useBooks("A#0")
        #expect(state.messages.count == 2)

        server.holds = true
        state.ask("¿Y ahora?", context: context, basis: .accrual)
        await settle(state, server)
        state.useBooks("B#0")
        #expect(!state.isWorking)
        #expect(state.messages.isEmpty)
        server.release()
        await settle(state, server)
        #expect(state.messages.isEmpty)

        // Una copia restaurada (otra generación) con la pregunta recién hecha: tampoco llega a mandarse.
        state.ask("¿Algo?", context: context, basis: .accrual)
        #expect(state.isWorking)
        state.useBooks("B#1")
        #expect(!state.isWorking && state.messages.isEmpty)
        await settle(state, server)
        #expect(state.messages.isEmpty)
        #expect(server.requests.count == 2)
    }

    // MARK: 6. El permiso con el texto de la 1.5

    @Test("Quien aceptó el permiso de la 1.4 lo ve otra vez con el texto de ahora; aceptarlo se guarda en la clave nueva")
    func consentAskedAgain() {
        let defaults = UserDefaults.standard
        let oldKey = "assistant.consent"
        let keys = [oldKey, AssistantState.consentKey]
        let before = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, before) { defaults.set(value, forKey: key) } }

        #expect(AssistantState.consentKey != oldKey)
        defaults.set(true, forKey: oldKey)
        defaults.removeObject(forKey: AssistantState.consentKey)
        let state = AssistantState()
        #expect(!state.consented)

        state.consented = true
        #expect(defaults.bool(forKey: AssistantState.consentKey))
        #expect(AssistantState().consented)
    }
}

/// La prueba de la revisión 2 (`Rev2AssistantQuantityTests`), al revés: el mismo proceso ahora termina bien. En su
/// propio proceso, para que un fallo no tumbe las demás pruebas.
@Suite("Asistente: revisión 3, cantidad infinita")
struct AssistantRev3ExitTests {
    @Test("«cantidad»: \"1e400\" ya no cierra la app", .timeLimit(.minutes(1)))
    func infiniteQuantityExitTest() async {
        await #expect(processExitsWith: .success) {
            try await MainActor.run {
                let container = try ChirograStore.makeContainer(inMemory: true)
                _ = try Bookkeeper(context: container.mainContext, actor: "Pruebas")
                    .setUpCompany(legalName: "Asistente LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
                _ = AssistantDrafts.prepare("preparar_factura", input: .object([
                    "lineas": .array([.object(["descripcion": .string("Diseño"), "cantidad": .string("1e400"), "precio": .number(60)])]),
                ]), context: container.mainContext, now: Date())
            }
        }
    }
}
