import ChirograCore
import ChirograData
import Foundation
import SwiftData
import Testing
@testable import ChirograUI

/// Revisión externa (3), punto 7: el servidor acepta 60 mensajes y 200.000 bytes por petición. Una conversación con
/// herramientas llegaba a 60 en unas 15 preguntas y desde ahí todas fallaban («empieza una conversación nueva»). Ahora
/// la app quita las preguntas más antiguas (`AssistantState.window`). Sin red: el servidor es el falso de
/// `AssistantRev3Tests`.
@MainActor
@Suite("Asistente: conversaciones largas")
struct AssistantWindowTests {
    typealias Rev3 = AssistantRev3Tests

    static func user(_ content: JSONValue) -> JSONValue { .object(["role": .string("user"), "content": content]) }
    static func assistant(_ blocks: [JSONValue]) -> JSONValue { .object(["role": .string("assistant"), "content": .array(blocks)]) }
    static func toolResult(_ id: String, _ text: String) -> JSONValue {
        .array([.object(["type": .string("tool_result"), "tool_use_id": .string(id), "content": .string(text)])])
    }

    /// `count` preguntas con una herramienta cada una (pregunta, pide la herramienta, su resultado, respuesta) y una
    /// pregunta más al final, sin contestar.
    static func conversation(questions count: Int, result: String = "{\"total\":0}") -> [JSONValue] {
        (0..<count).flatMap { i in
            [user(.string("Pregunta \(i)")),
             assistant([Rev3.thinking, .object(["type": .string("tool_use"), "id": .string("toolu_\(i)"), "name": .string("por_cobrar"),
                                                "input": .object([:])])]),
             user(toolResult("toolu_\(i)", result)),
             assistant([.object(["type": .string("text"), "text": .string("Respuesta \(i)")])])]
        } + [user(.string("Pregunta final"))]
    }

    static func bytes(_ messages: [JSONValue]) throws -> Int { try JSONEncoder().encode(messages).count }

    /// Bien formada para la API: empieza y acaba en el usuario, alterna, y empieza con una pregunta (no con el resultado
    /// de una herramienta cuya petición se quitó).
    static func expectWellFormed(_ kept: [JSONValue], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(kept.count % 2 == 1, sourceLocation: sourceLocation)
        #expect(kept.indices.allSatisfy { kept[$0]["role"]?.string == ($0 % 2 == 0 ? "user" : "assistant") }, sourceLocation: sourceLocation)
        guard case .array(let blocks)? = kept.first?["content"] else { Issue.record("sin bloques", sourceLocation: sourceLocation); return }
        #expect(!blocks.contains { $0["type"]?.string == "tool_result" }, sourceLocation: sourceLocation)
        #expect(blocks.first?["text"]?.string == AssistantState.noteText(AssistantState.trimmedNote), sourceLocation: sourceLocation)
    }

    @Test("Mientras cabe, la conversación va entera y sin tocar")
    func fitsUntouched() {
        let short = Self.conversation(questions: 14)   // 57 mensajes
        #expect(AssistantState.window(short) == short)
    }

    @Test("Más de 59 mensajes: se quitan las preguntas más antiguas hasta la mitad y se avisa a Claude")
    func tooManyMessages() throws {
        let long = Self.conversation(questions: 25)    // 101 mensajes
        let kept = AssistantState.window(long)
        #expect(kept.count <= AssistantState.maxSentMessages / 2)
        #expect(kept.count >= AssistantState.maxSentMessages / 2 - 4)   // se corta lo justo, por preguntas enteras
        Self.expectWellFormed(kept)
        // Lo demás, tal cual: la cola de la conversación, con la pregunta en curso al final.
        #expect(Array(kept.dropFirst()) == Array(long.suffix(kept.count - 1)))
        #expect(kept.last == long.last)
        guard case .array(let first)? = kept.first?["content"] else { return }
        #expect(first.last?["text"]?.string == long[long.count - kept.count]["content"]?.string)
    }

    @Test("Más de 150.000 bytes (resultados grandes): se recorta por tamaño aunque haya pocos mensajes")
    func tooManyBytes() throws {
        let big = Self.conversation(questions: 8, result: String(repeating: "x", count: 30_000))   // 33 mensajes
        #expect(try Self.bytes(big) > AssistantState.maxSentBytes)
        let kept = AssistantState.window(big)
        #expect(try Self.bytes(kept) <= AssistantState.maxSentBytes / 2)
        #expect(kept.count < big.count)
        Self.expectWellFormed(kept)
    }

    @Test("Si ni la pregunta en curso cabe, se deja como está (el servidor dirá que no, como antes)")
    func currentQuestionTooBig() {
        // Una sola pregunta con dos resultados enormes, en curso.
        let huge = [Self.user(.string("Pregunta")),
                    Self.assistant([.object(["type": .string("tool_use"), "id": .string("a"), "name": .string("por_cobrar"), "input": .object([:])])]),
                    Self.user(Self.toolResult("a", String(repeating: "x", count: 160_000)))]
        #expect(AssistantState.window(huge) == huge)
    }

    @Test("Veinte preguntas con herramienta seguidas: ninguna petición pasa de 59 mensajes y todas se contestan")
    func longConversationKeepsGoing() async throws {
        let container = try ChirograStore.makeContainer(inMemory: true)
        _ = try Bookkeeper(context: container.mainContext, actor: "Pruebas")
            .setUpCompany(legalName: "Asistente LLC", entityType: .llc, state: "TX", locale: Locale(identifier: "es_US"))
        let server = Rev3.FakeServer()
        let state = AssistantState()
        state.transport = server.transport
        for i in 0..<20 {
            server.replies = [Rev3.reply([Rev3.thinking, Rev3.toolUse("por_cobrar")], stop: "tool_use"),
                              Rev3.reply([Rev3.text("Respuesta \(i)")], stop: "end_turn")]
            state.ask("Pregunta \(i)", context: container.mainContext, basis: .accrual)
            for _ in 0..<2_000 where state.isWorking { await Task.yield() }
        }
        #expect(server.requests.count == 40)
        #expect(server.requests.allSatisfy { $0.mensajes.count <= AssistantState.maxSentMessages })
        // Sin el recorte, la última petición llevaría 20 × 4 − 1 = 79 mensajes.
        #expect(server.requests.contains { $0.mensajes.first?["content"]?.string == nil })
        let texts = state.messages.compactMap { if case .text(let text) = $0.content { text } else { nil } }
        #expect(texts.last == "Respuesta 19")
        #expect(!texts.contains(AssistantState.explain(AssistantServerError.rejected)))
    }
}
