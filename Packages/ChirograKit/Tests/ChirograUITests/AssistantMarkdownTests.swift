import Testing
@testable import ChirograUI

/// Las respuestas del asistente con listas: «- » y «1.» se dibujan como listas, no tal cual (visto el 30-nov).
@MainActor @Suite("Markdown del asistente")
struct AssistantMarkdownTests {
    typealias Item = AssistantMarkdown.Item

    @Test("Párrafo, viñetas y otro párrafo")
    func vinetas() {
        let text = "Este mes gastaste más en:\n\n- **Materiales:** $1,200\n- Renta: $900\n\n¿Quieres ver el reporte?"
        #expect(AssistantMarkdown.blocks(text) == [
            .paragraph("Este mes gastaste más en:"),
            .list([Item(marker: "•", text: "**Materiales:** $1,200", level: 0), Item(marker: "•", text: "Renta: $900", level: 0)]),
            .paragraph("¿Quieres ver el reporte?"),
        ])
    }

    @Test("Lista numerada pegada al párrafo, con su número y una sublista")
    func numerada() {
        let text = "Para registrar un cobro:\n1. Abre la factura.\n2) Toca «Registrar cobro».\n   - Elige la cuenta.\n10. Guarda."
        #expect(AssistantMarkdown.blocks(text) == [
            .paragraph("Para registrar un cobro:"),
            .list([Item(marker: "1.", text: "Abre la factura.", level: 0),
                   Item(marker: "2.", text: "Toca «Registrar cobro».", level: 0),
                   Item(marker: "•", text: "Elige la cuenta.", level: 1),
                   Item(marker: "10.", text: "Guarda.", level: 0)]),
        ])
    }

    @Test("Lo que no es lista sigue como texto: negritas al principio, cifras y años")
    func noEsLista() {
        #expect(AssistantMarkdown.blocks("**Total:** $5,471\n2026 fue un buen año.\n$1,200.50 en renta") == [
            .paragraph("**Total:** $5,471\n2026 fue un buen año.\n$1,200.50 en renta"),
        ])
    }

    @Test("Títulos y continuación de un punto con sangría")
    func titulos() {
        #expect(AssistantMarkdown.blocks("## Resumen\n- Ingresos: $8,117\n  del 1 al 30 de noviembre") == [
            .heading("Resumen"),
            .list([Item(marker: "•", text: "Ingresos: $8,117\ndel 1 al 30 de noviembre", level: 0)]),
        ])
    }
}

/// La burbuja del iPhone se esconde al bajar y vuelve al subir o cerca de arriba (decisión del usuario del 5-dic).
@Suite("Burbuja al desplazar")
struct AssistantBubbleScrollTests {
    @Test("Bajando se esconde, subiendo vuelve, arriba siempre está")
    func direccion() {
        #expect(AssistantBubbleScroll.scrolledAway(old: 100, new: 140, current: false))
        #expect(!AssistantBubbleScroll.scrolledAway(old: 300, new: 260, current: true))
        #expect(!AssistantBubbleScroll.scrolledAway(old: 60, new: 20, current: true))
        #expect(!AssistantBubbleScroll.scrolledAway(old: 0, new: 10, current: false))
    }

    @Test("Los saltos pequeños no cambian nada")
    func saltos() {
        #expect(AssistantBubbleScroll.scrolledAway(old: 200, new: 197, current: true))
        #expect(!AssistantBubbleScroll.scrolledAway(old: 200, new: 204, current: false))
    }
}
