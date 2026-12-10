// Función `asistente` (docs/PLAN-1.4.md §2): pasa la conversación de la app a Claude y le devuelve la respuesta.
//
// - No guarda la conversación ni nada de los libros: solo cuenta preguntas, vueltas y tokens (`asistente.uso`).
// - Las herramientas las ejecuta la app: cuando Claude pide una, la respuesta vuelve a la app con `parada: "tool_use"`
//   y la app manda la siguiente petición con los resultados. Cada petición es una vuelta.
// - Quién puede preguntar: la compra firmada por la App Store (`compra`, 100 preguntas al mes por suscripción) o, en
//   el uso libre, el `AppTransaction` firmado (`app`, 20 preguntas en total). Las pruebas de la app Debug mandan la
//   cabecera `x-chirogra-prueba` con el secreto `ASISTENTE_PRUEBA`.
//
// - Tope de gasto (revisión del 9-dic): además de preguntas y vueltas, lo gastado en Anthropic por clave y periodo
//   (`TOPE_DOLARES`), y en los mensajes solo los bloques que usa la app. Cada vuelta aparta primero lo más que puede
//   costar (con el intento del modelo de respaldo) y luego mira el tope, para que las vueltas a la vez se vean unas a
//   otras: lo gastado no pasa del tope más lo apartado por una vuelta.
//
// Petición (POST, JSON): { idioma, hoy, aparato, empresa, base, compra?, app?, mensajes, capacidades? }
// `capacidades`: lo que sabe enseñar la app (build 69): «borradores» (tarjetas de registrar con una frase) y
// «pantallas» (botón «Ir a…», más sales_tax y buscar_movimientos).
// Respuesta: { contenido, parada, preguntas: { usadas, limite } } o { error } con el código HTTP del caso. En el 429
// (`error: "limite"`), `motivo` dice qué tope fue: sin él, el de preguntas; «gasto», el de dólares; «vueltas», el de
// vueltas.

import Anthropic from "npm:@anthropic-ai/sdk@1.14.0";
import postgres from "npm:postgres@3.4.9";
import { permiso, type Permiso } from "../_shared/apple.ts";
import { BORRADORES, HERRAMIENTAS, PANTALLAS } from "./herramientas.ts";
import { contexto, guia, instrucciones } from "./prompt.ts";

const MODELO = "claude-opus-5-5";
const LIMITES = {
  suscripcion: { preguntas: 100, vueltas: 600 },
  libre: { preguntas: 20, vueltas: 120 },
  prueba: { preguntas: 1000, vueltas: 6000 },
} as const;
const MAX_MENSAJES = 60;
const MAX_BYTES = 200_000;
const MAX_TOKENS = 8000;
/// Tope de gasto en Anthropic, en dólares (revisión del 9-dic), además de las preguntas y las vueltas: lo que de verdad
/// cuesta cada cuenta. Con el uso normal no se llega: en noviembre cada pregunta costó $0.05–0.07, así que las 100 del
/// mes rondan $7 y las 20 del uso libre $1.4. Por mes en las suscripciones; en total en el libre.
const TOPE_DOLARES = { suscripcion: 12, libre: 3, prueba: 50 } as const;
/// Precio de `claude-opus-5-5` por millón de tokens (la caché de 5 minutos se escribe a 1.25 veces la entrada).
const PRECIO = { entrada: 4, cacheEscrita: 5, cacheLeida: 0.2, salida: 20 } as const;
/// Precio de los intentos de otro modelo: cada intento se cobra al precio del modelo que lo hizo, y la documentación no
/// dice a cuál pasa Opus 5.5 con `fallbacks: "default"`. Se cuenta al de Claude Opus 5 y 4.8, más alto que el de
/// Opus 5.5 y el de los Sonnet.
const PRECIO_RESPALDO = { entrada: 5, cacheEscrita: 6.25, cacheLeida: 0.5, salida: 25 } as const;
/// Lo que la API añade a la entrada aparte de lo que se le manda: las instrucciones para usar herramientas (286 tokens
/// en Opus 5.5 y hasta 675 en otros modelos, según la página de precios).
const ENTRADA_DE_LA_API = 1_000;
/// Lo que puede mandar la app en cada mensaje: el usuario escribe texto y devuelve resultados de herramientas (solo
/// texto dentro). Lo del asistente es lo que devolvió el modelo, tal cual, y puede traer tipos nuevos (`fallback` cuando
/// contesta el modelo de respaldo, por ejemplo), así que ahí se deja pasar cualquier tipo menos dos clases: lo que mete
/// contenido de fuera, que se cobra como entrada (imágenes, documentos, resultados de búsqueda, archivos), y lo de las
/// herramientas que corren en Anthropic (`server_tool_use`, `mcp_tool_use` y cualquier `…_tool_result`), que esta
/// función no ofrece al modelo. Tampoco puede haber nada de eso dentro de un bloque del asistente, a ninguna
/// profundidad, ni un objeto con `source` (de donde la API lee una imagen o un documento). La entrada de un `tool_use`
/// no se mira por dentro: es el JSON de nuestras herramientas, que la API no lee como contenido.
const BLOQUES_DEL_USUARIO = new Set(["text", "tool_result"]);
const PROHIBIDOS_AL_ASISTENTE = new Set([
  "image",
  "document",
  "search_result",
  "tool_result",
  "container_upload",
  "server_tool_use",
  "mcp_tool_use",
]);
const prohibidoAlAsistente = (tipo: string) => PROHIBIDOS_AL_ASISTENTE.has(tipo) || tipo.endsWith("_tool_result");
/// Lo más hondo que puede anidar la conversación. Lo que manda la app no pasa de 7 niveles (la lista de mensajes, el
/// mensaje, sus bloques, el bloque y la entrada de `preparar_factura` con sus líneas).
const MAX_PROFUNDIDAD = 32;
/// Lo más largo que se acepta en un texto escrito por la persona (una pregunta, con las notas de la app delante).
const MAX_TEXTO = 8_000;

const anthropic = new Anthropic(); // ANTHROPIC_API_KEY, de los secretos del proyecto.
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 3, prepare: false });

type Cuerpo = {
  idioma?: unknown;
  hoy?: unknown;
  aparato?: unknown;
  empresa?: unknown;
  base?: unknown;
  compra?: unknown;
  app?: unknown;
  mensajes?: unknown;
  capacidades?: unknown;
};

const json = (cuerpo: unknown, estado = 200) =>
  new Response(JSON.stringify(cuerpo), { status: estado, headers: { "Content-Type": "application/json" } });

/// Comparación en tiempo constante para el secreto de las pruebas.
function iguales(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  if (x.length !== y.length) return false;
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

/// Si un valor de JSON anida más de `max` objetos o listas. Sin recursión, para que un anidamiento enorme se rechace
/// sin desbordar la pila.
function anidaMasDe(valor: unknown, max: number): boolean {
  const pendientes: Array<[unknown, number]> = [[valor, 0]];
  while (pendientes.length > 0) {
    const [v, nivel] = pendientes.pop()!;
    if (v === null || typeof v !== "object") continue;
    if (nivel >= max) return true;
    for (const hijo of Object.values(v)) pendientes.push([hijo, nivel + 1]);
  }
  return false;
}

/// Un bloque del asistente que se puede devolver a la API: ni él ni nada de lo que lleva dentro, a cualquier
/// profundidad, es de un tipo prohibido o trae `source`; la entrada de un `tool_use` no se mira (ver
/// `PROHIBIDOS_AL_ASISTENTE`). Sin recursión.
function bloqueDelAsistenteValido(bloque: Record<string, unknown>): boolean {
  const pendientes: unknown[] = [bloque];
  while (pendientes.length > 0) {
    const v = pendientes.pop();
    if (v === null || typeof v !== "object") continue;
    if (!Array.isArray(v)) {
      const { type } = v as { type?: unknown };
      if (typeof type === "string" && prohibidoAlAsistente(type)) return false;
      if (Object.hasOwn(v, "source")) return false;
    }
    for (const [clave, hijo] of Object.entries(v)) {
      if (v === bloque && bloque.type === "tool_use" && clave === "input") continue;
      pendientes.push(hijo);
    }
  }
  return true;
}

/// La conversación tiene la forma que espera la API: empieza y acaba en el usuario y alterna. Solo con los bloques que
/// usa la app (nada de imágenes ni documentos), sin anidar más de `MAX_PROFUNDIDAD` niveles y con los textos del
/// usuario de un largo razonable.
function mensajesValidos(m: unknown): m is Anthropic.Beta.BetaMessageParam[] {
  if (!Array.isArray(m) || m.length === 0 || m.length > MAX_MENSAJES || m.length % 2 === 0) return false;
  if (anidaMasDe(m, MAX_PROFUNDIDAD)) return false;
  return m.every((x, i) => {
    if (!x || typeof x !== "object") return false;
    const delUsuario = i % 2 === 0;
    const { role, content } = x as { role?: unknown; content?: unknown };
    if (role !== (delUsuario ? "user" : "assistant")) return false;
    if (typeof content === "string") return !delUsuario || content.length <= MAX_TEXTO;
    if (!Array.isArray(content) || content.length === 0) return false;
    return content.every((b) => {
      if (!b || typeof b !== "object") return false;
      const { type, text, content: dentro } = b as { type?: unknown; text?: unknown; content?: unknown };
      if (typeof type !== "string") return false;
      if (!delUsuario) return bloqueDelAsistenteValido(b as Record<string, unknown>);
      if (!BLOQUES_DEL_USUARIO.has(type)) return false;
      if (type === "text") return typeof text === "string" && text.length <= MAX_TEXTO;
      // tool_result: un texto o bloques de texto (nada de imágenes ni documentos por URL).
      return dentro === undefined || typeof dentro === "string" ||
        (Array.isArray(dentro) && dentro.every((d) => d && typeof d === "object" && (d as { type?: unknown }).type === "text"));
    });
  });
}

type Tokens = { entrada: number; escritos: number; leidos: number; salida: number };
type Precio = { entrada: number; cacheEscrita: number; cacheLeida: number; salida: number };
const SIN_TOKENS: Tokens = { entrada: 0, escritos: 0, leidos: 0, salida: 0 };

/// Lo que cuestan unos tokens de Opus 5.5 en Anthropic, en dólares.
const dolares = (t: Tokens) =>
  (t.entrada * PRECIO.entrada + t.escritos * PRECIO.cacheEscrita + t.leidos * PRECIO.cacheLeida +
    t.salida * PRECIO.salida) / 1e6;

/// Unos tokens de un modelo con precio `p`, pasados a los tokens de Opus 5.5 que cuestan lo mismo: `asistente.uso`
/// guarda así, en las mismas columnas, también lo que costó el modelo de respaldo.
const enOpus = (t: Tokens, p: Precio): Tokens => ({
  entrada: t.entrada * p.entrada / PRECIO.entrada,
  escritos: t.escritos * p.cacheEscrita / PRECIO.cacheEscrita,
  leidos: t.leidos * p.cacheLeida / PRECIO.cacheLeida,
  salida: t.salida * p.salida / PRECIO.salida,
});

const sumar = (a: Tokens, b: Tokens): Tokens => ({
  entrada: a.entrada + b.entrada,
  escritos: a.escritos + b.escritos,
  leidos: a.leidos + b.leidos,
  salida: a.salida + b.salida,
});

/// Lo más que puede costar una vuelta, en tokens de Opus 5.5. Con `fallbacks: "default"` se cobran hasta dos intentos:
/// el de Opus 5.5, también si se niega a mitad de respuesta, y el del modelo de respaldo. Cada uno lee toda la petición
/// y escribe hasta `max_tokens`. La entrada va a un token por byte de UTF-8 del JSON de la petición (un token no es
/// menos de un byte, y el JSON lleva además claves, comillas y escapes) más `ENTRADA_DE_LA_API`, y toda a precio de
/// escribir la caché, lo más caro de la entrada.
function reservaPara(peticion: unknown): Tokens {
  const entrada = new TextEncoder().encode(JSON.stringify(peticion)).length + ENTRADA_DE_LA_API;
  const intento: Tokens = { entrada: 0, escritos: entrada, leidos: 0, salida: MAX_TOKENS };
  const t = sumar(enOpus(intento, PRECIO), enOpus(intento, PRECIO_RESPALDO));
  return { entrada: 0, escritos: Math.ceil(t.escritos), leidos: 0, salida: Math.ceil(t.salida) };
}

/// Aparta los tokens que puede costar una vuelta y devuelve lo gastado con esta clave en el periodo, en dólares, ya con
/// esa reserva y con las de las vueltas en curso. Es una sola sentencia que crea la fila si no está, suma y lee
/// (`asistente.sumar_tokens` solo actualiza una fila que ya exista): de dos vueltas a la vez, la que suma después ve
/// la reserva de la otra. Los tokens vuelven como `float8` y la cuenta se hace aquí: en SQL, los precios con decimales
/// chocaban con las columnas `bigint`.
async function reservar(clave: string, periodo: string, t: Tokens): Promise<number> {
  const [fila] = await sql`
    insert into asistente.uso as u (clave, periodo, tokens_entrada, tokens_cache_escritos, tokens_cache_leidos,
                                    tokens_salida)
    values (${clave}, ${periodo}, ${Math.round(t.entrada)}, ${Math.round(t.escritos)}, ${Math.round(t.leidos)},
            ${Math.round(t.salida)})
    on conflict (clave, periodo) do update
       set tokens_entrada = u.tokens_entrada + excluded.tokens_entrada,
           tokens_cache_escritos = u.tokens_cache_escritos + excluded.tokens_cache_escritos,
           tokens_cache_leidos = u.tokens_cache_leidos + excluded.tokens_cache_leidos,
           tokens_salida = u.tokens_salida + excluded.tokens_salida,
           actualizado = now()
    returning u.tokens_entrada::float8 as entrada, u.tokens_cache_escritos::float8 as escritos,
              u.tokens_cache_leidos::float8 as leidos, u.tokens_salida::float8 as salida`;
  return dolares({
    entrada: Number(fila.entrada),
    escritos: Number(fila.escritos),
    leidos: Number(fila.leidos),
    salida: Number(fila.salida),
  });
}

/// Suma (o resta) tokens a una fila que ya existe: el cambio de la reserva por lo que costó de verdad.
async function sumarTokens(clave: string, periodo: string, t: Tokens) {
  await sql`select asistente.sumar_tokens(${clave}, ${periodo}, ${Math.round(t.entrada)}, ${Math.round(t.escritos)}, ${
    Math.round(t.leidos)
  }, ${Math.round(t.salida)})`;
}

/// Lo que costó una respuesta, en tokens de Opus 5.5. Con el modelo de respaldo, `usage.iterations` trae cada intento
/// (también el que se negó y se cobra), cada uno con su modelo; el `usage` de arriba solo cuenta el que contestó.
function tokensDe(respuesta: Anthropic.Beta.BetaMessage): Tokens {
  type Intento = {
    model?: string | null;
    input_tokens?: number | null;
    cache_creation_input_tokens?: number | null;
    cache_read_input_tokens?: number | null;
    output_tokens?: number | null;
  };
  const { usage } = respuesta;
  const intentos: Intento[] = usage.iterations?.length ? usage.iterations : [usage];
  return intentos.reduce((total, i) => {
    const modelo = i.model ?? respuesta.model;
    return sumar(
      total,
      enOpus({
        entrada: Number(i.input_tokens) || 0,
        escritos: Number(i.cache_creation_input_tokens) || 0,
        leidos: Number(i.cache_read_input_tokens) || 0,
        salida: Number(i.output_tokens) || 0,
      }, modelo.startsWith(MODELO) ? PRECIO : PRECIO_RESPALDO),
    );
  }, SIN_TOKENS);
}

/// Una pregunta nueva: el último mensaje del usuario es texto, no los resultados de una herramienta.
function esPreguntaNueva(m: Anthropic.Beta.BetaMessageParam[]): boolean {
  const ultimo = m.at(-1)?.content;
  if (ultimo === undefined || typeof ultimo === "string") return true;
  return !ultimo.some((b) => b.type === "tool_result");
}

const texto = (v: unknown, max: number, porOmision = "") =>
  typeof v === "string" ? v.slice(0, max) : porOmision;

/// Pide la respuesta a Claude.
async function llamar(peticion: Anthropic.Beta.MessageCreateParamsNonStreaming): Promise<Anthropic.Beta.BetaMessage> {
  try {
    return await anthropic.beta.messages.create(peticion);
  } catch (error) {
    // El razonamiento de las vueltas anteriores va atado a lo que había antes (`system`, herramientas): si cambió a
    // mitad de conversación (la fecha a medianoche, la base contable, el idioma), Opus 5.5 puede rechazarla con 400.
    // Se vuelve a pedir una vez, dejando caer ese razonamiento, como dice la documentación de Anthropic («preserved
    // thinking»). El texto es la única forma de reconocer este error.
    if (!(error instanceof Anthropic.BadRequestError) || !error.message.includes("bound to a different conversation")) {
      throw error;
    }
    console.log("razonamiento de antes de un cambio: se pide otra vez sin él");
    return await anthropic.beta.messages.create({
      ...peticion,
      betas: [...(peticion.betas ?? []), "thinking-binding-controls-2026-08-01"],
      thinking: { type: "adaptive", block_binding: { prefix_mismatch_behavior: "drop_block" } },
    } as Anthropic.Beta.MessageCreateParamsNonStreaming);
  }
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "metodo" }, 405);
  const crudo = await req.text();
  if (crudo.length > MAX_BYTES) return json({ error: "demasiado_largo" }, 413);
  let cuerpo: Cuerpo;
  try {
    cuerpo = JSON.parse(crudo);
  } catch (_) {
    return json({ error: "peticion" }, 400);
  }
  if (!cuerpo || typeof cuerpo !== "object" || Array.isArray(cuerpo)) return json({ error: "peticion" }, 400);
  if (!mensajesValidos(cuerpo.mensajes)) return json({ error: "peticion" }, 400);
  const mensajes = cuerpo.mensajes;

  // Quién pregunta.
  let quien: Permiso | { clase: "prueba"; clave: string } | null = null;
  const prueba = req.headers.get("x-chirogra-prueba");
  const secreto = Deno.env.get("ASISTENTE_PRUEBA");
  if (prueba && secreto && iguales(prueba, secreto)) {
    quien = { clase: "prueba", clave: "prueba" };
  } else {
    quien = await permiso(cuerpo.compra, cuerpo.app);
  }
  if (!quien) return json({ error: "suscripcion" }, 403);

  const limite = LIMITES[quien.clase];
  const periodo = quien.clase === "libre" ? "total" : new Date().toISOString().slice(0, 7);
  const idioma = cuerpo.idioma === "en" ? "en" : "es";
  const capacidades = Array.isArray(cuerpo.capacidades) ? cuerpo.capacidades : [];
  const borradores = capacidades.includes("borradores");
  const pantallas = capacidades.includes("pantallas");
  const peticion = {
    model: MODELO,
    max_tokens: MAX_TOKENS,
    betas: ["server-side-fallback-2026-07-01"],
    fallbacks: "default",
    output_config: { effort: "low" },
    tools: [...HERRAMIENTAS, ...(pantallas ? PANTALLAS : []), ...(borradores ? BORRADORES : [])],
    system: [
      { type: "text", text: instrucciones(borradores, pantallas) },
      { type: "text", text: await guia(idioma), cache_control: { type: "ephemeral" } },
      {
        type: "text",
        text: contexto({
          hoy: texto(cuerpo.hoy, 10, new Date().toISOString().slice(0, 10)),
          idioma,
          aparato: texto(cuerpo.aparato, 20, "iPhone"),
          empresa: texto(cuerpo.empresa, 120),
          base: cuerpo.base === "cash" ? "cash" : "accrual",
        }),
      },
    ],
    // La conversación también, para las vueltas siguientes de la misma pregunta.
    cache_control: { type: "ephemeral" },
    messages: mensajes,
  } satisfies Anthropic.Beta.MessageCreateParamsNonStreaming;

  // Aparta lo más que puede costar esta vuelta (`reservaPara`) y, en el mismo paso, lee lo gastado: así las vueltas a
  // la vez se ven unas a otras en el tope de gasto. Desde aquí, cualquier salida cambia lo apartado por lo de verdad
  // (`finally`): 0 si no se llamó al modelo o falló.
  const reserva = reservaPara(peticion);
  const conReserva = await reservar(quien.clave, periodo, reserva);
  let real = SIN_TOKENS;
  try {
    // El tope mira lo gastado y lo apartado por las otras vueltas, sin esta. Cada vuelta que pasa lo vio por debajo
    // del tope y no cuesta más de lo que apartó, así que lo gastado no pasa del tope más lo apartado por una vuelta.
    if (conReserva - dolares(reserva) >= TOPE_DOLARES[quien.clase]) {
      console.log("tope de gasto", quien.clase);
      // `motivo: "gasto"`: la app nueva lo explica como el uso máximo del mes; la vieja, como el límite de preguntas.
      return json({
        error: "limite",
        motivo: "gasto",
        clase: quien.clase,
        preguntas: { usadas: limite.preguntas, limite: limite.preguntas },
      }, 429);
    }

    // Cuenta la vuelta (y la pregunta, si es nueva), si cabe en los límites.
    const pregunta = esPreguntaNueva(mensajes);
    const [uso] = await sql`
      select * from asistente.contar(${quien.clave}, ${periodo}, ${pregunta}, ${limite.preguntas}, ${limite.vueltas})`;
    const preguntas = { usadas: uso.usadas as number, limite: limite.preguntas };
    if (!uso.permitido) {
      // `motivo: "vueltas"` cuando lo que no cabe son las vueltas y no la pregunta. El de preguntas va sin `motivo`,
      // como siempre (la app de antes lo entiende así), también si se llegó a los dos a la vez.
      const porPreguntas = pregunta && preguntas.usadas >= limite.preguntas;
      if (!porPreguntas && (uso.vueltas_usadas as number) >= limite.vueltas) {
        console.log("tope de vueltas", quien.clase);
        return json({ error: "limite", motivo: "vueltas", clase: quien.clase, preguntas }, 429);
      }
      return json({ error: "limite", clase: quien.clase, preguntas }, 429);
    }

    let respuesta: Anthropic.Beta.BetaMessage;
    try {
      respuesta = await llamar(peticion);
    } catch (error) {
      if (error instanceof Anthropic.RateLimitError) return json({ error: "ocupado" }, 503);
      if (error instanceof Anthropic.BadRequestError) {
        console.error("peticion rechazada", error.message);
        return json({ error: "peticion" }, 400);
      }
      console.error("fallo del modelo", error instanceof Anthropic.APIError ? error.status : "", String(error));
      return json({ error: "servidor" }, 502);
    }
    real = tokensDe(respuesta);
    return json({ contenido: respuesta.content, parada: respuesta.stop_reason, preguntas });
  } finally {
    try {
      await sumarTokens(quien.clave, periodo, {
        entrada: real.entrada - reserva.entrada,
        escritos: real.escritos - reserva.escritos,
        leidos: real.leidos - reserva.leidos,
        salida: real.salida - reserva.salida,
      });
    } catch (e) {
      console.error("no se pudo sumar el uso", String(e));
    }
  }
});
