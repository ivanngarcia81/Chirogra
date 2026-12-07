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
//   extracto     { conexion, cuenta, fecha, pedir?, compra } → { estado, pdf?, id?, mes?, anio?, publicado? }
//   desconectar  { conexion }                      → { ok }
//   borrar-cuenta { apple_codigo? }                → { ok, apple }   (`apple`: si se revocó Iniciar sesión con Apple)
//   reiniciar    { conexion, compra, cuentas_vistas? } → { ok }  (vuelve a traer todo: la app salta lo que ya tiene)
//   cuentas-vistas { conexion }                    → { ok }   (quita el aviso de cuentas nuevas sin volver a traer)
//   prueba-aviso { conexion, codigo }              → { ok }   (solo pruebas, sandbox: Plaid manda ese webhook)
//   prueba-apple                                   → { llave, apple? } (solo pruebas: ¿Apple acepta la llave?)
//   revision     { codigo }                        → { ok }   (revisión de Apple: esta cuenta pasa a bancos de prueba)
//   aparato      { token, apns, plataforma, idioma } → { ok }   (para las notificaciones push)
//   quitar-aparato { token }                       → { ok }
// `enlace` con `conexion` y `cuentas: true` abre Plaid para elegir otras cuentas del banco (cuentas nuevas); con
// `conexion` y `extractos: true`, para dar permiso de extractos a un banco conectado antes de ellos.
// `conexiones` trae también `cuentas_nuevas` de cada una, `plan_vence` (el último plan con banco visto) y
// `desconectadas` (las que se desconectaron por pasar 30 días sin plan, con su fecha).
// Sin sesión: `/banco/webhook` (los avisos de Plaid, firmados) y `/banco/barrido` (pg_cron, cada día, con su secreto).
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
  plaidPDF,
  quitarItem,
} from "./plaid.ts";
import { iguales, type Quien, planDe, quienLlama, USUARIO_DE_PRUEBA } from "./quien.ts";
import { avisar, avisoPideEntrar } from "./avisos.ts";
import { comprobarLlave, revocarApple } from "./apple-id.ts";
import { estadoDeLaSuscripcion, tiendaEncendida } from "./tienda.ts";
import { DIRECCION_WEBHOOK, recibirWebhook, webhookAutentico } from "./webhook.ts";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 3, prepare: false });

const MAX_BYTES = 20_000;
/// Lo que dura el turno de un aparato que sincroniza. Si se cae sin confirmar, el turno caduca y la siguiente
/// sincronización repite desde el cursor confirmado (la app salta lo que ya tiene).
const TURNO_MINUTOS = 3;
/// Historia que se pide a Plaid al conectar (no cuesta más). La app descarta lo anterior a «Traer desde» de cada cuenta.
const DIAS_DE_HISTORIA = 730;
/// Sin plan con banco, los bancos quedan en pausa y a los 30 días se desconectan (decisión del usuario del 6-dic).
const DIAS_SIN_PLAN = 30;
/// Las desconectadas por falta de plan se recuerdan este tiempo (la app dice «se desconectaron el 30 dic»).
const DIAS_DE_RECUERDO = 120;
/// El banco falso de sandbox para `conectar-prueba` (First Platypus Bank, sin OAuth).
const BANCO_DE_PRUEBA = "ins_109508";
/// Extractos (canvas 1.5, página 3): Plaid cobra cada extracto que saca del banco, así que se piden uno a uno, cuando la
/// persona lo pide al conciliar, con las fechas de publicación de unos días antes del cierre a unas semanas después.
const EXTRACTO_DIAS_ANTES = 3;
const EXTRACTO_DIAS_DESPUES = 21;
/// Lo que se espera a Plaid mientras saca un extracto (sin volver a pedirlo) antes de darlo por terminado.
const EXTRACTO_ESPERA_MIN = 10;
const DIA_MS = 86_400_000;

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
const FECHA = /^\d{4}-\d{2}-\d{2}$/;
/// «2026-11-30» de una fecha (en UTC) o de lo que devuelve Postgres para una columna `date`.
const diaDe = (v: unknown): string => (v instanceof Date ? v.toISOString().slice(0, 10) : String(v ?? "").slice(0, 10));

/// Al conectar, los extractos se piden con un rango de un solo día (hoy): Plaid cobra al conectar los que encuentra en
/// el rango, y así queda el permiso para pedirlos después sin traer ninguno todavía.
const extractosAlConectar = () => {
  const hoy = diaDe(new Date());
  return { start_date: hoy, end_date: hoy };
};

function base64(bytes: Uint8Array): string {
  let texto = "";
  for (let i = 0; i < bytes.length; i += 0x8000) texto += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(texto);
}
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
  cuentas_nuevas: !!c.cuentas_nuevas,
});

/// Cuántos bancos puede tener conectados quien llama (lanza `sin_plan` sin un plan con banco). Apunta el plan visto:
/// el barrido de cada día sabe así desde cuándo no lo tiene.
async function topeDelPlan(quien: Quien, compra: unknown): Promise<number> {
  const { tope, plan } = await planDe(quien, compra);
  if (plan) {
    const vence = new Date(plan.vence);
    await sql`
      insert into banco.planes as p (usuario, ambiente, producto, transaccion_original, vence, tienda)
      values (${quien.usuario}, ${quien.ambiente}, ${plan.producto}, ${plan.original}, ${vence}, ${plan.tienda})
      on conflict (usuario, ambiente) do update
        set producto = excluded.producto, transaccion_original = excluded.transaccion_original,
            vence = greatest(p.vence, excluded.vence), tienda = excluded.tienda, visto = now()
        where p.vence < excluded.vence or p.producto <> excluded.producto`;
  }
  return tope;
}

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
    // Con `cuentas`, para elegir otras cuentas del banco (las nuevas o las que no se compartieron al conectar).
    await topeDelPlan(quien, cuerpo.compra);
    const c = await conexionDe(quien, cuerpo.conexion);
    peticion.access_token = await llaveDe(c);
    if (cuerpo.cuentas === true) peticion.update = { account_selection_enabled: true };
    if (cuerpo.extractos === true) {
      // Permiso de extractos para un banco conectado antes de ellos (Plaid: modo actualizar con `products`).
      peticion.products = ["statements"];
      peticion.statements = extractosAlConectar();
    }
    reparar = c.id;
  } else {
    peticion.webhook = DIRECCION_WEBHOOK;
    await cabeOtra(quien, cuerpo.compra);
    peticion.products = ["transactions"];
    // Los extractos, si el banco los da (los que no, siguen saliendo en la ventana de Plaid).
    peticion.required_if_supported_products = ["statements"];
    peticion.statements = extractosAlConectar();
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

  // deno-lint-ignore no-explicit-any
  let r: any;
  try {
    r = await plaid(quien.ambiente, "/link/token/create", peticion);
  } catch (e) {
    // Si Plaid no acepta los extractos (el equipo aún no los tiene en este ambiente), se conecta sin ellos: que nunca
    // dejen a nadie sin poder conectar su banco.
    if (!(e instanceof FalloPlaid) || !peticion.required_if_supported_products) throw e;
    console.error("enlace sin extractos", e.codigoPlaid, e.message);
    delete peticion.required_if_supported_products;
    delete peticion.statements;
    r = await plaid(quien.ambiente, "/link/token/create", peticion);
  }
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
      insert into banco.conexiones (usuario, empresa, ambiente, item_id, llave, institucion_id, institucion, webhook_puesto)
      values (${quien.usuario}, ${empresa}, ${amb}, ${item_id}, ${llave}, ${item?.institution_id ?? ""}, ${banco.nombre},
              ${item?.webhook === DIRECCION_WEBHOOK})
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
  // Con `extractos: false`, como un banco conectado antes de los extractos (para probar «Dar permiso»).
  const conExtractos = cuerpo.extractos !== false;
  const { public_token } = await plaid("sandbox", "/sandbox/public_token/create", {
    institution_id: BANCO_DE_PRUEBA,
    initial_products: conExtractos ? ["transactions", "statements"] : ["transactions"],
    options: {
      override_username: texto(cuerpo.usuario_prueba, 60) || "user_transactions_dynamic",
      override_password: "pass_good",
      transactions: { days_requested: DIAS_DE_HISTORIA },
      ...(conExtractos ? { statements: extractosAlConectar() } : {}),
      webhook: DIRECCION_WEBHOOK,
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

/// Apunta el error de Plaid en la conexión; si se arregla volviendo a entrar, la deja en `pide_login`. Lo vio la
/// persona en la app: cuenta como el primer aviso (los recordatorios push salen a los 3 y a los 7 días).
async function anotarError(id: string, e: unknown) {
  if (!(e instanceof FalloPlaid)) return;
  const pideEntrar = PIDEN_ENTRAR.has(e.codigoPlaid);
  await sql`
    update banco.conexiones
       set error = ${e.codigoPlaid},
           login_avisos = case when ${pideEntrar} and estado <> 'pide_login' then 1 else login_avisos end,
           login_avisado = case when ${pideEntrar} and estado <> 'pide_login' then now() else login_avisado end,
           estado = case when ${pideEntrar} then 'pide_login' else estado end
     where id = ${id}`;
  if (pideEntrar) throw new Fallo("pide_login", e.message, 409);
}

/// Los Items conectados antes de los webhooks: se les pone la dirección la primera vez que se sincronizan.
async function ponerWebhook(c: Fila, llave: string) {
  if (c.webhook_puesto) return;
  try {
    await plaid(c.ambiente, "/item/webhook/update", { access_token: llave, webhook: DIRECCION_WEBHOOK });
    await sql`update banco.conexiones set webhook_puesto = true where id = ${c.id}`;
  } catch (e) {
    console.error("webhook", String(e));
  }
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
    const llave = await llaveDe(c);
    await ponerWebhook(c, llave);
    const r = await traerCambios(quien.ambiente, llave, c.cursor);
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
         set cursor_pendiente = ${r.cursor}, estado = 'activa', error = null, historial = ${avanza}, login_avisos = 0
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

/// El extracto en PDF de una cuenta (canvas 1.5, página 3, «Extractos»): el que el banco publicó cerca de `fecha`, el
/// cierre del extracto que se concilia. Primero se mira si Plaid ya lo tiene (otra cuenta del mismo banco pudo
/// traerlo); si no, con `pedir` se le pide (`/statements/refresh`, cobra por cada extracto que encuentra) y la app vuelve
/// a preguntar sin `pedir` hasta que esté. Contesta { estado }:
///   `listo`       con `pdf` (base64), `id`, `mes`, `anio` y `publicado`;
///   `pidiendo`    Plaid lo está sacando del banco: preguntar otra vez en unos segundos;
///   `no_esta`     Plaid terminó y no está (el banco aún no lo publica);
///   `fallo`       Plaid no pudo sacarlo;
///   `sin_permiso` el banco los da, pero se conectó antes de los extractos: dar permiso en la ventana de Plaid;
///   `no_da`       el banco no entrega extractos.
async function extracto(quien: Quien, cuerpo: Cuerpo) {
  await topeDelPlan(quien, cuerpo.compra);
  const c = await conexionDe(quien, cuerpo.conexion);
  const cuenta = texto(cuerpo.cuenta, 200);
  const fecha = texto(cuerpo.fecha, 10);
  const cierre = Date.parse(fecha + "T00:00:00Z");
  if (!cuenta || !FECHA.test(fecha) || isNaN(cierre)) throw new Fallo("peticion", "faltan la cuenta o la fecha");
  const desde = diaDe(new Date(cierre - EXTRACTO_DIAS_ANTES * DIA_MS));
  const hasta = diaDe(new Date(Math.min(cierre + EXTRACTO_DIAS_DESPUES * DIA_MS, Date.now())));
  const amb = quien.ambiente;
  const llave = await llaveDe(c);
  try {
    const { item } = await plaid(amb, "/item/get", { access_token: llave });
    const tiene = [...(item?.products ?? []), ...(item?.billed_products ?? [])].includes("statements");
    if (!tiene) {
      return json({ estado: (item?.available_products ?? []).includes("statements") ? "sin_permiso" : "no_da" });
    }

    const hallado = await buscarExtracto(amb, llave, cuenta, fecha, desde, hasta);
    if (hallado) {
      const pdf = await plaidPDF(amb, "/statements/download", { access_token: llave, statement_id: hallado.statement_id });
      return json({
        estado: "listo",
        id: String(hallado.statement_id),
        mes: typeof hallado.month === "number" ? hallado.month : null,
        anio: typeof hallado.year === "number" ? hallado.year : null,
        publicado: typeof hallado.date_posted === "string" ? hallado.date_posted : null,
        pdf: base64(pdf),
      });
    }
    // El cierre aún no llega (o fue hoy): no hay nada que pedir.
    if (hasta < desde) return json({ estado: "no_esta" });

    const cubre = !!c.extractos_pedido && diaDe(c.extractos_desde) <= desde && diaDe(c.extractos_hasta) >= hasta;
    const esperando = cubre && c.extractos_resultado === null &&
      Date.now() - new Date(c.extractos_pedido).getTime() < EXTRACTO_ESPERA_MIN * 60_000;
    if (esperando) return json({ estado: "pidiendo" });
    if (cuerpo.pedir !== true) return json({ estado: cubre && c.extractos_resultado === "FAILURE" ? "fallo" : "no_esta" });

    await plaid(amb, "/statements/refresh", { access_token: llave, start_date: desde, end_date: hasta });
    await sql`
      update banco.conexiones
         set extractos_pedido = now(), extractos_desde = ${desde}, extractos_hasta = ${hasta}, extractos_resultado = null
       where id = ${c.id}`;
    return json({ estado: "pidiendo" });
  } catch (e) {
    if (e instanceof FalloPlaid && e.codigoPlaid === "PRODUCTS_NOT_SUPPORTED") return json({ estado: "no_da" });
    if (e instanceof FalloPlaid && ["PRODUCT_NOT_ENABLED", "ADDITIONAL_CONSENT_REQUIRED"].includes(e.codigoPlaid)) {
      return json({ estado: "sin_permiso" });
    }
    await anotarError(c.id, e);
    throw e;
  }
}

/// El extracto de la cuenta publicado entre `desde` y `hasta` más cerca del cierre (sin fecha de publicación, el del
/// mismo mes y año).
async function buscarExtracto(amb: Ambiente, llave: string, cuenta: string, fecha: string, desde: string, hasta: string) {
  const r = await plaid(amb, "/statements/list", { access_token: llave });
  const [anio, mes] = fecha.split("-").map(Number);
  // deno-lint-ignore no-explicit-any
  const todos = ((r.accounts ?? []).find((a: any) => a.account_id === cuenta)?.statements ?? []) as any[];
  const publicado = (s: { date_posted?: unknown }) => (typeof s.date_posted === "string" ? s.date_posted : null);
  const cerca = todos.filter((s) => {
    const dia = publicado(s);
    return dia ? dia >= desde && dia <= hasta : s.year === anio && s.month === mes;
  });
  const distancia = (s: { date_posted?: unknown }) => {
    const dia = publicado(s);
    return dia ? Math.abs(Date.parse(dia) - Date.parse(fecha)) : 0;
  };
  return cerca.sort((a, b) => distancia(a) - distancia(b))[0] ?? null;
}

/// Vuelve a traer todo desde el principio (el cursor a cero): al traer una cuenta que antes no se traía, al elegir
/// cuentas nuevas o al poner «Traer desde» más atrás. La app salta lo que ya tiene. Suelta el turno: si otro aparato
/// estaba sincronizando, su confirmación ya no mueve el cursor. Con `cuentas_vistas`, se quita el aviso de cuentas nuevas.
async function reiniciar(quien: Quien, cuerpo: Cuerpo) {
  await topeDelPlan(quien, cuerpo.compra);
  const c = await conexionDe(quien, cuerpo.conexion);
  await sql`
    update banco.conexiones
       set cursor = '', cursor_pendiente = null, turno = null, turno_hasta = null,
           cuentas_nuevas = case when ${cuerpo.cuentas_vistas === true} then false else cuentas_nuevas end
     where id = ${c.id}`;
  return json({ ok: true });
}

/// Se eligieron las cuentas nuevas sin traer ninguna: se quita el aviso sin volver a traer nada.
async function cuentasVistas(quien: Quien, cuerpo: Cuerpo) {
  const c = await conexionDe(quien, cuerpo.conexion);
  await sql`update banco.conexiones set cuentas_nuevas = false where id = ${c.id}`;
  return json({ ok: true });
}

const AVISOS_DE_PRUEBA = new Set(["NEW_ACCOUNTS_AVAILABLE", "SYNC_UPDATES_AVAILABLE", "LOGIN_REPAIRED", "ERROR"]);

/// Solo pruebas (sandbox): que Plaid mande un aviso (webhook) de este banco, como si pasara de verdad.
async function pruebaAviso(quien: Quien, cuerpo: Cuerpo) {
  if (!quien.prueba || quien.ambiente !== "sandbox") throw new Fallo("solo_pruebas", "solo en las pruebas", 403);
  const codigo = texto(cuerpo.codigo, 60);
  if (!AVISOS_DE_PRUEBA.has(codigo)) throw new Fallo("peticion", "aviso desconocido");
  const c = await conexionDe(quien, cuerpo.conexion);
  const llave = await llaveDe(c);
  await ponerWebhook(c, llave);
  if (codigo === "ERROR") {
    // «Pide volver a entrar»: Plaid pone el banco en ITEM_LOGIN_REQUIRED y manda el aviso él mismo.
    await plaid("sandbox", "/sandbox/item/reset_login", { access_token: llave });
    return json({ ok: true });
  }
  const peticion: Record<string, unknown> = { access_token: llave, webhook_code: codigo };
  if (codigo === "SYNC_UPDATES_AVAILABLE") peticion.webhook_type = "TRANSACTIONS";
  await plaid("sandbox", "/sandbox/item/fire_webhook", peticion);
  return json({ ok: true });
}

const TOKEN_APARATO = /^[0-9a-f]{32,200}$/i;

/// El aparato para las notificaciones push. Si el token era de otra persona (otro Apple ID en el mismo aparato), pasa a
/// esta.
async function aparato(quien: Quien, cuerpo: Cuerpo) {
  const token = texto(cuerpo.token, 200).toLowerCase();
  if (!TOKEN_APARATO.test(token)) throw new Fallo("peticion", "token de aparato no válido");
  const apns = cuerpo.apns === "sandbox" ? "sandbox" : "production";
  const plataforma = cuerpo.plataforma === "macos" ? "macos" : "ios";
  const idioma = cuerpo.idioma === "en" ? "en" : "es";
  await sql`
    insert into banco.aparatos (token, usuario, apns, plataforma, idioma)
    values (${token}, ${quien.usuario}, ${apns}, ${plataforma}, ${idioma})
    on conflict (token) do update
      set usuario = excluded.usuario, apns = excluded.apns, plataforma = excluded.plataforma,
          idioma = excluded.idioma, actualizado = now()`;
  return json({ ok: true });
}

async function quitarAparato(quien: Quien, cuerpo: Cuerpo) {
  const token = texto(cuerpo.token, 200).toLowerCase();
  await sql`delete from banco.aparatos where token = ${token} and usuario = ${quien.usuario}`;
  return json({ ok: true });
}

async function conexiones(quien: Quien) {
  const filas = await sql`
    select * from banco.conexiones
     where usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and estado <> 'desconectada'
     order by creada`;
  const [plan] = await sql`select vence from banco.planes where usuario = ${quien.usuario} and ambiente = ${quien.ambiente}`;
  const sinPlan = await sql`
    select id, institucion, desconectada_el from banco.conexiones
     where usuario = ${quien.usuario} and ambiente = ${quien.ambiente} and estado = 'desconectada'
       and desconectada_el is not null
     order by desconectada_el desc`;
  return json({
    conexiones: filas.map(conexionParaLaApp),
    plan_vence: plan?.vence ?? null,
    desconectadas: sinPlan.map((c) => ({ id: c.id, institucion: c.institucion, desconectada_el: c.desconectada_el })),
  });
}

// ===========================================================================
// El barrido de cada día (pg_cron): recordatorios y los 30 días sin plan
// ===========================================================================

async function secretoDelBarrido(): Promise<string> {
  const [s] = await sql`select decrypted_secret from vault.decrypted_secrets where name = 'banco_barrido'`;
  return (s?.decrypted_secret as string | undefined) ?? "";
}

async function barrido() {
  const hecho = { recordatorios: 0, desconectadas: 0, revisadas: 0 };

  // «Pide volver a entrar» sin arreglar: recordatorio a los 3 días y otro a los 7; nunca más.
  const pendientes = await sql`
    select * from banco.conexiones
     where estado = 'pide_login'
       and ((login_avisos = 1 and login_avisado < now() - interval '3 days')
         or (login_avisos = 2 and login_avisado < now() - interval '4 days'))`;
  for (const c of pendientes) {
    await sql`update banco.conexiones set login_avisos = login_avisos + 1, login_avisado = now() where id = ${c.id}`;
    if (await avisar(sql, c.usuario, avisoPideEntrar(c))) hecho.recordatorios++;
  }

  // 30 días sin plan con banco: se quitan en Plaid (dejan de cobrarse). Antes se pregunta a la App Store: la
  // suscripción pudo renovarse sin que la app lo mandara. Sin la llave de la App Store no se desconecta a nadie.
  if (tiendaEncendida()) {
    const vencidos = await sql`
      select p.* from banco.planes p
       where p.vence < now()
         and exists (select 1 from banco.conexiones c
                      where c.usuario = p.usuario and c.ambiente = p.ambiente and c.estado <> 'desconectada')`;
    for (const p of vencidos) {
      hecho.revisadas++;
      const estado = await estadoDeLaSuscripcion(p.transaccion_original, p.tienda);
      if (!estado) continue;
      if (estado.vigente && estado.conBanco) {
        await sql`update banco.planes set vence = ${new Date(estado.vence)}, visto = now() where usuario = ${p.usuario} and ambiente = ${p.ambiente}`;
        continue;
      }
      const sinBancoDesde = Math.max(new Date(p.vence).getTime(), estado.conBanco ? estado.vence : 0);
      if (Date.now() - sinBancoDesde < DIAS_SIN_PLAN * 86_400_000) continue;
      const filas = await sql`
        select * from banco.conexiones where usuario = ${p.usuario} and ambiente = ${p.ambiente} and estado <> 'desconectada'`;
      for (const c of filas) {
        try {
          if (c.llave) {
            await quitarItem(c.ambiente, await llaveDe(c));
            await sql`delete from vault.secrets where id = ${c.llave}`;
          }
          await sql`
            update banco.conexiones
               set estado = 'desconectada', llave = null, error = 'SIN_PLAN', desconectada_el = now(),
                   turno = null, turno_hasta = null, cursor_pendiente = null
             where id = ${c.id}`;
          hecho.desconectadas++;
        } catch (e) {
          console.error("barrido", c.id, String(e));
        }
      }
    }
  }
  await sql`
    delete from banco.conexiones
     where estado = 'desconectada' and desconectada_el < now() - make_interval(days => ${DIAS_DE_RECUERDO})`;
  console.log("barrido", JSON.stringify(hecho));
  return json(hecho);
}

// ===========================================================================
// Revisión de Apple: bancos de prueba para la cuenta del revisor
// ===========================================================================

/// En Producción de Plaid no hay bancos de prueba. El revisor de Apple escribe en «Conecta tu banco» el código de las
/// notas para Apple (secreto REVISION_CODIGO) y su cuenta pasa al sandbox de Plaid: First Platypus Bank,
/// `user_good` / `pass_good`. Le sigue pidiendo el plan con banco, como a cualquiera. Las demás cuentas no cambian.
async function enRevision(quien: Quien): Promise<Quien> {
  if (quien.prueba || !UUID.test(quien.usuario)) return quien;
  const [r] = await sql`select 1 as si from banco.revisores where usuario = ${quien.usuario}`;
  return r ? { ...quien, ambiente: "sandbox" } : quien;
}

async function revision(quien: Quien, cuerpo: Cuerpo) {
  if (quien.prueba) throw new Fallo("solo_cuentas", "las pruebas ya van con bancos de prueba", 403);
  const esperado = (Deno.env.get("REVISION_CODIGO") ?? "").trim().toLowerCase();
  const dado = texto(cuerpo.codigo, 100).toLowerCase();
  if (!esperado) console.error("revision sin REVISION_CODIGO");
  if (!esperado || !dado || !iguales(dado, esperado)) throw new Fallo("codigo", "ese código de prueba no vale", 403);
  if (quien.ambiente === "sandbox") return json({ ok: true });
  // Con bancos de verdad conectados dejarían de verse (y Plaid los seguiría cobrando): solo para una cuenta sin ellos.
  const [{ n }] = await sql`
    select count(*)::int as n from banco.conexiones
     where usuario = ${quien.usuario} and ambiente = 'production' and estado <> 'desconectada'`;
  if (n > 0) throw new Fallo("con_bancos", "esta cuenta ya tiene bancos de verdad conectados", 409);
  await sql`insert into banco.revisores (usuario) values (${quien.usuario}) on conflict do nothing`;
  console.log("revision: una cuenta pasa a bancos de prueba");
  return json({ ok: true });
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
/// Con `apple_codigo` (el código que Apple le acaba de dar a la app), revoca antes el permiso de Iniciar sesión con
/// Apple (`apple-id.ts`); si Apple falla, la cuenta se borra igual.
async function borrarCuenta(quien: Quien, cuerpo: Cuerpo) {
  const codigo = typeof cuerpo.apple_codigo === "string" ? cuerpo.apple_codigo.trim().slice(0, 1000) : "";
  let apple = false;
  if (codigo && UUID.test(quien.usuario)) {
    const [identidad] = await sql`
      select provider_id from auth.identities where user_id = ${quien.usuario} and provider = 'apple' limit 1`;
    apple = await revocarApple(codigo, identidad?.provider_id ?? undefined);
  }
  const filas = await sql`select * from banco.conexiones where usuario = ${quien.usuario}`;
  for (const c of filas) await quitarConexion(c);
  await sql`delete from banco.enlaces where usuario = ${quien.usuario}`;
  await sql`delete from banco.aparatos where usuario = ${quien.usuario}`;
  await sql`delete from banco.planes where usuario = ${quien.usuario}`;
  await sql`delete from banco.revisores where usuario = ${quien.usuario}`;
  if (UUID.test(quien.usuario) && quien.usuario !== USUARIO_DE_PRUEBA) {
    const servicio = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const r = await fetch(`https://nybetiuxfzkbfoijssfo.supabase.co/auth/v1/admin/users/${quien.usuario}`, {
      method: "DELETE",
      headers: { apikey: servicio, Authorization: `Bearer ${servicio}` },
    });
    if (!r.ok && r.status !== 404) throw new Fallo("servidor", `no se pudo borrar el usuario (${r.status})`, 500);
  }
  return json({ ok: true, apple });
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

  const ruta = new URL(req.url).pathname;
  if (ruta.endsWith("/webhook")) {
    // Los avisos de Plaid: sin sesión, pero firmados por Plaid.
    const ambiente = cuerpo.environment === "sandbox" ? "sandbox" : "production";
    if (!(await webhookAutentico(req, crudo, ambiente))) return json({ error: "firma" }, 401);
    try {
      await recibirWebhook(sql, cuerpo);
    } catch (e) {
      console.error("webhook", String(e));
    }
    return json({ ok: true });
  }
  if (ruta.endsWith("/barrido")) {
    const secreto = await secretoDelBarrido();
    const dado = req.headers.get("x-chirogra-barrido") ?? "";
    let distinto = secreto.length === 0 || dado.length !== secreto.length ? 1 : 0;
    for (let i = 0; i < Math.min(dado.length, secreto.length); i++) distinto |= dado.charCodeAt(i) ^ secreto.charCodeAt(i);
    if (distinto) return json({ error: "sin_sesion" }, 401);
    try {
      return await barrido();
    } catch (e) {
      console.error("barrido", String(e));
      return json({ error: "servidor" }, 500);
    }
  }

  try {
    const quien = await enRevision(await quienLlama(req));
    switch (cuerpo.accion) {
      case "conexiones":
        return await conexiones(quien);
      case "reiniciar":
        return await reiniciar(quien, cuerpo);
      case "cuentas-vistas":
        return await cuentasVistas(quien, cuerpo);
      case "prueba-aviso":
        return await pruebaAviso(quien, cuerpo);
      case "revision":
        return await revision(quien, cuerpo);
      case "prueba-apple":
        if (!quien.prueba) throw new Fallo("solo_pruebas", "solo en las pruebas", 403);
        return json(await comprobarLlave());
      case "aparato":
        return await aparato(quien, cuerpo);
      case "quitar-aparato":
        return await quitarAparato(quien, cuerpo);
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
      case "extracto":
        return await extracto(quien, cuerpo);
      case "desconectar":
        return await desconectar(quien, cuerpo);
      case "borrar-cuenta":
        return await borrarCuenta(quien, cuerpo);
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
