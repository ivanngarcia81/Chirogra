// Función `banco` (docs/PLAN-1.5.md): los bancos conectados con Plaid, solo lectura.
//
// **El servidor no guarda movimientos.** Guarda la llave de Plaid (cifrada en el Vault) y el cursor de
// `/transactions/sync`. Al sincronizar le pide a Plaid lo nuevo y se lo pasa a la app, que lo escribe en los libros
// (iCloud); el cursor solo avanza cuando la app confirma que lo escribió. Mientras un aparato sincroniza tiene el
// TURNO de esa conexión y otro aparato recibe `ocupada` (los movimientos le llegarán por iCloud).
//
// Petición: POST JSON { accion, ... } con `Authorization: Bearer <sesión de Supabase>` (Iniciar sesión con Apple).
// Acciones:
//   conexiones                                     → { conexiones }
//   enlace       { idioma, empresa?, conexion?, navegador?, compra } → { link_token, url, expira }
//   conectar     { link_token, public_token, compra }                → { conexion, logo, color, cuentas }
//   terminar-navegador { link_token, compra }      → { listo, cancelada?, conexion?, logo?, color?, cuentas? }
//   conectar-prueba { empresa?, usuario_prueba? }  → como `conectar` (solo pruebas, sandbox)
//   sincronizar  { conexion, compra }              → { turno, altas, cambios, bajas, cuentas, historial }
//   confirmar    { conexion, turno }               → { sincronizada }
//   saldo        { conexion, compra }              → { cuentas }
//   desconectar  { conexion }                      → { ok }
//   borrar-cuenta                                  → { ok }
// Errores: { error: <código> } con el estado HTTP del caso; los de Plaid, { error: "plaid", plaid, solicitud }.

import postgres from "npm:postgres@3.4.9";
import {
  type Ambiente,
  CUENTAS_PERMITIDAS,
  cuentaParaLaApp,
  cuentaPermitida,
  datosDelBanco,
  Fallo,
  FalloPlaid,
  movimientoParaLaApp,
  PIDEN_ENTRAR,
  plaid,
  quitarItem,
} from "./plaid.ts";
import { type Quien, quienLlama, topeDelPlan, USUARIO_DE_PRUEBA } from "./quien.ts";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 3, prepare: false });

const MAX_BYTES = 20_000;
/// Lo que dura el turno de un aparato que sincroniza. Si se cae sin confirmar, el turno caduca y la siguiente
/// sincronización repite desde el cursor confirmado (la app salta lo que ya tiene).
const TURNO_MINUTOS = 3;
/// Historia que se pide a Plaid al conectar (no cuesta más). La app descarta lo anterior a «Traer desde» de cada cuenta.
const DIAS_DE_HISTORIA = 730;
/// El banco falso de sandbox para `conectar-prueba` (First Platypus Bank, sin OAuth).
const BANCO_DE_PRUEBA = "ins_109508";

const HISTORIAL = ["trayendo", "inicial", "completo"] as const;
type Historial = (typeof HISTORIAL)[number];
const HISTORIAL_DE_PLAID: Record<string, Historial> = {
  NOT_READY: "trayendo",
  INITIAL_UPDATE_COMPLETE: "inicial",
  HISTORICAL_UPDATE_COMPLETE: "completo",
};

type Cuerpo = Record<string, unknown>;
// deno-lint-ignore no-explicit-any
type Fila = Record<string, any>;

const json = (cuerpo: unknown, estado = 200) =>
  new Response(JSON.stringify(cuerpo), { status: estado, headers: { "Content-Type": "application/json" } });

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const uuid = (v: unknown): string | null => (typeof v === "string" && UUID.test(v) ? v.toLowerCase() : null);
const texto = (v: unknown, max = 500): string => (typeof v === "string" ? v.trim().slice(0, max) : "");

/// Lo que la app sabe de una conexión.
const conexionParaLaApp = (c: Fila) => ({
  id: c.id,
  empresa: c.empresa,
  institucion: c.institucion,
  estado: c.estado,
  error: c.error,
  historial: c.historial,
  creada: c.creada,
  sincronizada: c.sincronizada,
});

async function conexionDe(quien: Quien, id: unknown): Promise<Fila> {
  const conexion = uuid(id);
  if (!conexion) throw new Fallo("peticion", "falta la conexión");
  const [c] = await sql`
    select * from banco.conexiones
     where id = ${conexion} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente}`;
  if (!c) throw new Fallo("no_existe", "esa conexión no existe", 404);
  return c;
}

async function llaveDe(c: Fila): Promise<string> {
  if (!c.llave) throw new Fallo("no_existe", "la conexión no tiene llave", 404);
  const [s] = await sql`select decrypted_secret from vault.decrypted_secrets where id = ${c.llave}`;
  if (!s?.decrypted_secret) throw new Fallo("servidor", "no se encontró la llave en el Vault", 500);
  return s.decrypted_secret as string;
}

async function contarConexiones(quien: Quien): Promise<number> {
  const [{ n }] = await sql`
    select count(*)::int as n from banco.conexiones
     where usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and estado <> 'desconectada'`;
  return n;
}

async function cabeOtra(quien: Quien, compra: unknown) {
  const tope = await topeDelPlan(quien, compra);
  if (await contarConexiones(quien) >= tope) throw new Fallo("tope", `ya hay ${tope} bancos conectados`, 403);
}

// ===========================================================================
// Conectar
// ===========================================================================

async function enlace(quien: Quien, cuerpo: Cuerpo) {
  const peticion: Record<string, unknown> = {
    client_name: "Chirogra",
    language: cuerpo.idioma === "en" ? "en" : "es",
    country_codes: ["US"],
    user: { client_user_id: quien.usuario },
  };
  let reparar: string | null = null;
  if (cuerpo.conexion) {
    // Modo actualizar («volver a entrar al banco»): la llave, sin productos ni `account_filters` (Plaid los rechaza).
    await topeDelPlan(quien, cuerpo.compra);
    const c = await conexionDe(quien, cuerpo.conexion);
    peticion.access_token = await llaveDe(c);
    reparar = c.id;
  } else {
    await cabeOtra(quien, cuerpo.compra);
    peticion.products = ["transactions"];
    peticion.transactions = { days_requested: DIAS_DE_HISTORIA };
    peticion.account_filters = Object.fromEntries(
      Object.entries(CUENTAS_PERMITIDAS).map(([tipo, subtipos]) => [tipo, { account_subtypes: subtipos }]),
    );
  }
  if (cuerpo.navegador === true) {
    // El Mac: Plaid en el navegador (Hosted Link); la app pregunta con `terminar-navegador` hasta que acaba.
    peticion.hosted_link = { url_lifetime_seconds: 1800 };
  } else {
    const vuelta = (Deno.env.get("PLAID_REDIRECT_URI") ?? "").trim();
    if (vuelta) peticion.redirect_uri = vuelta;
  }

  const r = await plaid(quien.ambiente, "/link/token/create", peticion);
  await sql`delete from banco.enlaces where creado < now() - interval '2 hours'`;
  await sql`
    insert into banco.enlaces (link_token, usuario, ambiente, conexion, empresa)
    values (${r.link_token}, ${quien.usuario}, ${quien.ambiente}, ${reparar}, ${uuid(cuerpo.empresa)})`;
  return json({ link_token: r.link_token, url: r.hosted_link_url ?? null, expira: r.expiration });
}

/// Toma (y borra) la ventana de Plaid que abrió esta persona. Solo una petición puede terminarla.
async function tomarEnlace(quien: Quien, linkToken: unknown): Promise<Fila> {
  const token = texto(linkToken, 200);
  if (!token) throw new Fallo("peticion", "falta link_token");
  const [e] = await sql`
    delete from banco.enlaces where link_token = ${token} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente}
    returning *`;
  if (!e) throw new Fallo("no_existe", "esa ventana de Plaid no es de esta cuenta o ya terminó", 404);
  return e;
}

/// Lo común a todas las formas de conectar, desde el `public_token`. Si algo falla después del intercambio, se quita
/// el Item en Plaid: que no se cobre un banco que Chirogra no tiene.
async function conectarCon(quien: Quien, publicToken: string, empresa: string | null) {
  const amb: Ambiente = quien.ambiente;
  const { access_token, item_id } = await plaid(amb, "/item/public_token/exchange", { public_token: publicToken });
  let llave: string | null = null;
  let id: string | null = null;
  try {
    const { item } = await plaid(amb, "/item/get", { access_token });
    const banco = await datosDelBanco(amb, item?.institution_id);
    const [s] = await sql`select vault.create_secret(${access_token}, ${"plaid-" + item_id}) as id`;
    llave = s.id;
    const [c] = await sql`
      insert into banco.conexiones (usuario, empresa, ambiente, item_id, llave, institucion_id, institucion)
      values (${quien.usuario}, ${empresa}, ${amb}, ${item_id}, ${llave}, ${item?.institution_id ?? ""}, ${banco.nombre})
      returning *`;
    id = c.id;
    const { accounts } = await plaid(amb, "/accounts/get", { access_token });
    // deno-lint-ignore no-explicit-any
    const cuentas = (accounts ?? []).filter((a: any) => cuentaPermitida(a.type, a.subtype)).map(cuentaParaLaApp);
    return { conexion: conexionParaLaApp(c), logo: banco.logo, color: banco.color, cuentas };
  } catch (e) {
    await quitarItem(amb, access_token).catch(() => {});
    if (id) await sql`delete from banco.conexiones where id = ${id}`;
    if (llave) await sql`delete from vault.secrets where id = ${llave}`;
    throw e;
  }
}

/// iPhone y iPad: LinkKit devolvió el `public_token` de la ventana que abrió esta persona.
async function conectar(quien: Quien, cuerpo: Cuerpo) {
  const publicToken = texto(cuerpo.public_token, 200);
  if (!publicToken) throw new Fallo("peticion", "falta public_token");
  await cabeOtra(quien, cuerpo.compra);
  const e = await tomarEnlace(quien, cuerpo.link_token);
  if (e.conexion) throw new Fallo("peticion", "esa ventana era para volver a entrar al banco");
  return json(await conectarCon(quien, publicToken, e.empresa));
}

/// El Mac pregunta cada pocos segundos cómo va la ventana de Plaid que abrió en el navegador.
async function terminarNavegador(quien: Quien, cuerpo: Cuerpo) {
  const token = texto(cuerpo.link_token, 200);
  const [e] = await sql`
    select * from banco.enlaces where link_token = ${token} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente}`;
  if (!e) throw new Fallo("no_existe", "esa ventana de Plaid no es de esta cuenta o ya terminó", 404);

  const r = await plaid(quien.ambiente, "/link/token/get", { link_token: token });
  // deno-lint-ignore no-explicit-any
  const sesiones = (r.link_sessions ?? []) as any[];
  const terminada = sesiones.some((s) => s.finished_at);
  const bien = sesiones.some((s) => s.on_success);
  const publicToken = sesiones
    .flatMap((s) => [...(s.results?.item_add_results ?? []).map((x: { public_token?: string }) => x.public_token),
      s.on_success?.public_token])
    .find((x) => typeof x === "string" && x);

  if (!terminada && !publicToken) return json({ listo: false });
  await tomarEnlace(quien, token);
  if (e.conexion) {
    // Volver a entrar: no hay nada que intercambiar; la app sincroniza al terminar.
    return json({ listo: true, cancelada: !bien, conexion: e.conexion });
  }
  if (!publicToken) return json({ listo: true, cancelada: true });
  await cabeOtra(quien, cuerpo.compra);
  return json({ listo: true, ...(await conectarCon(quien, publicToken, e.empresa)) });
}

/// Solo pruebas (sandbox): conecta un banco falso sin abrir la ventana de Plaid.
async function conectarPrueba(quien: Quien, cuerpo: Cuerpo) {
  if (!quien.prueba || quien.ambiente !== "sandbox") throw new Fallo("solo_pruebas", "solo en las pruebas", 403);
  await cabeOtra(quien, null);
  const { public_token } = await plaid("sandbox", "/sandbox/public_token/create", {
    institution_id: BANCO_DE_PRUEBA,
    initial_products: ["transactions"],
    options: {
      override_username: texto(cuerpo.usuario_prueba, 60) || "user_transactions_dynamic",
      override_password: "pass_good",
      transactions: { days_requested: DIAS_DE_HISTORIA },
    },
  });
  return json(await conectarCon(quien, public_token, uuid(cuerpo.empresa)));
}

// ===========================================================================
// Sincronizar
// ===========================================================================

/// Todo lo que cambió desde el cursor. Si el banco cambia algo mientras se pagina, Plaid contesta
/// TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION y hay que empezar otra vez desde el cursor inicial.
async function traerCambios(amb: Ambiente, accessToken: string, cursorInicial: string) {
  for (let intento = 1; ; intento++) {
    // deno-lint-ignore no-explicit-any
    const altas: any[] = [], cambios: any[] = [], bajas: string[] = [];
    // deno-lint-ignore no-explicit-any
    let cuentas: any[] = [];
    let cursor = cursorInicial;
    let estado = "";
    try {
      for (let hayMas = true; hayMas;) {
        const r = await plaid(amb, "/transactions/sync", {
          access_token: accessToken,
          ...(cursor ? { cursor } : {}),
          count: 500,
          options: { include_original_description: true },
        });
        altas.push(...(r.added ?? []));
        cambios.push(...(r.modified ?? []));
        bajas.push(...(r.removed ?? []).map((x: { transaction_id: string }) => x.transaction_id));
        if (r.accounts?.length) cuentas = r.accounts;
        estado = r.transactions_update_status ?? estado;
        cursor = r.next_cursor ?? cursor;
        hayMas = !!r.has_more;
      }
      return { altas, cambios, bajas, cuentas, cursor, estado };
    } catch (e) {
      if (e instanceof FalloPlaid && e.codigoPlaid === "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION" && intento < 3) {
        continue;
      }
      throw e;
    }
  }
}

/// Apunta el error de Plaid en la conexión; si se arregla volviendo a entrar, la deja en `pide_login`.
async function anotarError(id: string, e: unknown) {
  if (!(e instanceof FalloPlaid)) return;
  const pideEntrar = PIDEN_ENTRAR.has(e.codigoPlaid);
  await sql`
    update banco.conexiones
       set error = ${e.codigoPlaid}, estado = case when ${pideEntrar} then 'pide_login' else estado end
     where id = ${id}`;
  if (pideEntrar) throw new Fallo("pide_login", e.message, 409);
}

async function sincronizar(quien: Quien, cuerpo: Cuerpo) {
  await topeDelPlan(quien, cuerpo.compra);
  const id = uuid(cuerpo.conexion);
  if (!id) throw new Fallo("peticion", "falta la conexión");

  const [c] = await sql`
    update banco.conexiones
       set turno = gen_random_uuid(), turno_hasta = now() + make_interval(mins => ${TURNO_MINUTOS}), cursor_pendiente = null
     where id = ${id} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and estado <> 'desconectada'
       and (turno_hasta is null or turno_hasta < now())
    returning *`;
  if (!c) {
    await conexionDe(quien, id); // 404 si no existe
    throw new Fallo("ocupada", "otro aparato está trayendo los movimientos", 409);
  }

  try {
    const r = await traerCambios(quien.ambiente, await llaveDe(c), c.cursor);
    const permitidas = new Set(
      r.cuentas.filter((a) => cuentaPermitida(a.type, a.subtype)).map((a) => String(a.account_id)),
    );
    // Solo lo asentado y de las cuentas que sirven. Lo pendiente llega como alta con otro id cuando se asienta.
    // Si Plaid no mandó cuentas (no debería), no se filtra por cuenta: la app solo escribe en las que tiene atadas.
    // deno-lint-ignore no-explicit-any
    const sirve = (t: any) => !t.pending && (permitidas.size === 0 || permitidas.has(String(t.account_id)));
    const historial = HISTORIAL_DE_PLAID[r.estado] ?? null;
    const avanza = historial && HISTORIAL.indexOf(historial) > HISTORIAL.indexOf(c.historial) ? historial : c.historial;
    await sql`
      update banco.conexiones
         set cursor_pendiente = ${r.cursor}, estado = 'activa', error = null, historial = ${avanza}
       where id = ${c.id} and turno = ${c.turno}`;
    return json({
      turno: c.turno,
      altas: r.altas.filter(sirve).map(movimientoParaLaApp),
      cambios: r.cambios.filter(sirve).map(movimientoParaLaApp),
      bajas: r.bajas,
      cuentas: r.cuentas.filter((a) => cuentaPermitida(a.type, a.subtype)).map(cuentaParaLaApp),
      historial: avanza,
    });
  } catch (e) {
    await sql`update banco.conexiones set turno = null, turno_hasta = null, cursor_pendiente = null where id = ${c.id}`;
    await anotarError(c.id, e);
    throw e;
  }
}

/// La app escribió lo recibido en los libros: el cursor avanza y se suelta el turno. Vale aunque el turno haya
/// caducado, mientras otro aparato no lo haya tomado.
async function confirmar(quien: Quien, cuerpo: Cuerpo) {
  const id = uuid(cuerpo.conexion), turno = uuid(cuerpo.turno);
  if (!id || !turno) throw new Fallo("peticion", "faltan la conexión o el turno");
  const [c] = await sql`
    update banco.conexiones
       set cursor = cursor_pendiente, cursor_pendiente = null, turno = null, turno_hasta = null, sincronizada = now()
     where id = ${id} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and turno = ${turno}
       and cursor_pendiente is not null
    returning sincronizada`;
  if (!c) throw new Fallo("turno_vencido", "otro aparato sincronizó mientras tanto", 409);
  return json({ sincronizada: c.sincronizada });
}

/// El saldo al momento ($0.10 por llamada en Plaid): solo cuando la persona lo pide al conciliar.
async function saldo(quien: Quien, cuerpo: Cuerpo) {
  await topeDelPlan(quien, cuerpo.compra);
  const c = await conexionDe(quien, cuerpo.conexion);
  try {
    const { accounts } = await plaid(quien.ambiente, "/accounts/balance/get", { access_token: await llaveDe(c) });
    // deno-lint-ignore no-explicit-any
    return json({ cuentas: (accounts ?? []).filter((a: any) => cuentaPermitida(a.type, a.subtype)).map(cuentaParaLaApp) });
  } catch (e) {
    await anotarError(c.id, e);
    throw e;
  }
}

// ===========================================================================
// Desconectar y borrar la cuenta
// ===========================================================================

/// Quita el banco en Plaid (deja de cobrarse), borra su llave y la conexión. Lo traído se queda en los libros.
async function quitarConexion(c: Fila) {
  if (c.llave) {
    await quitarItem(c.ambiente, await llaveDe(c));
    await sql`delete from vault.secrets where id = ${c.llave}`;
  }
  await sql`delete from banco.conexiones where id = ${c.id}`;
}

async function desconectar(quien: Quien, cuerpo: Cuerpo) {
  const id = uuid(cuerpo.conexion);
  if (!id) throw new Fallo("peticion", "falta la conexión");
  const [c] = await sql`
    select * from banco.conexiones where id = ${id} and usuario = ${quien.usuario} and ambiente = ${quien.ambiente}`;
  if (c) await quitarConexion(c);
  return json({ ok: true });
}

/// Borra todo lo de esta persona: sus bancos (también en Plaid, de los dos ambientes) y su usuario de Chirogra. Si
/// Plaid no contesta, para antes de borrar al usuario: que no queden bancos cobrándose sin dueño.
async function borrarCuenta(quien: Quien) {
  const filas = await sql`select * from banco.conexiones where usuario = ${quien.usuario}`;
  for (const c of filas) await quitarConexion(c);
  await sql`delete from banco.enlaces where usuario = ${quien.usuario}`;
  if (UUID.test(quien.usuario) && quien.usuario !== USUARIO_DE_PRUEBA) {
    const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const r = await fetch(`https://nybetiuxfzkbfoijssfo.supabase.co/auth/v1/admin/users/${quien.usuario}`, {
      method: "DELETE",
      headers: { apikey: servicio, Authorization: `Bearer ${servicio}` },
    });
    if (!r.ok && r.status !== 404) throw new Fallo("servidor", `no se pudo borrar el usuario (${r.status})`, 500);
  }
  return json({ ok: true });
}

// ===========================================================================

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "metodo" }, 405);
  const crudo = await req.text();
  if (crudo.length > MAX_BYTES) return json({ error: "demasiado_largo" }, 413);
  let cuerpo: Cuerpo;
  try {
    const leido = JSON.parse(crudo);
    if (!leido || typeof leido !== "object" || Array.isArray(leido)) throw new Error();
    cuerpo = leido;
  } catch (_) {
    return json({ error: "peticion" }, 400);
  }

  try {
    const quien = await quienLlama(req);
    switch (cuerpo.accion) {
      case "conexiones": {
        const filas = await sql`
          select * from banco.conexiones
           where usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and estado <> 'desconectada'
           order by creada`;
        return json({ conexiones: filas.map(conexionParaLaApp) });
      }
      case "enlace":
        return await enlace(quien, cuerpo);
      case "conectar":
        return await conectar(quien, cuerpo);
      case "terminar-navegador":
        return await terminarNavegador(quien, cuerpo);
      case "conectar-prueba":
        return await conectarPrueba(quien, cuerpo);
      case "sincronizar":
        return await sincronizar(quien, cuerpo);
      case "confirmar":
        return await confirmar(quien, cuerpo);
      case "saldo":
        return await saldo(quien, cuerpo);
      case "desconectar":
        return await desconectar(quien, cuerpo);
      case "borrar-cuenta":
        return await borrarCuenta(quien);
      default:
        return json({ error: "accion" }, 400);
    }
  } catch (e) {
    if (e instanceof FalloPlaid) {
      console.error("plaid", e.codigoPlaid, e.solicitud, e.message);
      return json({ error: "plaid", plaid: e.codigoPlaid, solicitud: e.solicitud }, 502);
    }
    if (e instanceof Fallo) {
      if (e.estado >= 500) console.error(e.codigo, e.message);
      return json({ error: e.codigo }, e.estado);
    }
    console.error("fallo", String(e));
    return json({ error: "servidor" }, 500);
  }
});
