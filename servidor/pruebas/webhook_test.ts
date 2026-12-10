// Los avisos de Plaid (webhooks) y las notificaciones push (revisión externa del 10-dic, 3.ª captura: «pruebas de
// webhooks»): la firma de Plaid se comprueba antes de hacer nada, y cada aviso cambia el banco y avisa como debe.
// Arnés en `base.ts`.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { exportJWK, generateKeyPair, SignJWT } from "npm:jose@6.2.18";
import { conEntorno, llaveP8 } from "./apple.ts";
import { contesta, limpiar, manejador, pedidosA, respuesta, respuestas, sql } from "./base.ts";

const ANA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const APARATO = "a1".repeat(32);

// La llave con que Plaid firma sus avisos. Cada prueba que necesita que se pida la llave usa un `kid` nuevo: la función
// guarda las llaves que ya pidió.
const PLAID = await generateKeyPair("ES256", { extractable: true });
const publica = async (kid: string, cambios: Record<string, unknown> = {}) =>
  ({ ...(await exportJWK(PLAID.publicKey)), kid, alg: "ES256", use: "sig", created_at: 1_700_000_000, expired_at: null, ...cambios });

/// Plaid contesta su llave pública a estos `kid` (con `cambios`); a otros, que no existe.
function llavesDePlaid(llaves: Record<string, Record<string, unknown>>) {
  respuestas.set("/webhook_verification_key/get", async (c) => {
    const kid = String(c.key_id);
    if (!(kid in llaves)) return respuesta(400, { error_code: "INVALID_WEBHOOK_VERIFICATION_KEY_ID", request_id: "r" });
    return { key: await publica(kid, llaves[kid]), request_id: "r" };
  });
}

const hex = (b: ArrayBuffer) => [...new Uint8Array(b)].map((x) => x.toString(16).padStart(2, "0")).join("");
const sha256 = async (texto: string) => hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(texto)));

/// La cabecera `Plaid-Verification` de `crudo`, como la firma Plaid.
async function firmaDe(
  crudo: string,
  { kid = "plaid-1", llave = PLAID.privateKey as CryptoKey | Uint8Array, alg = "ES256", hace = 0, de = crudo } = {},
) {
  return await new SignJWT({ request_body_sha256: await sha256(de) })
    .setProtectedHeader({ alg, kid, typ: "JWT" })
    .setIssuedAt(Math.floor(Date.now() / 1000) - hace)
    .sign(llave);
}

/// Manda el aviso a la función, firmado (o con `firma`; `null`, sin firma).
async function aviso(cuerpo: Record<string, unknown>, firma?: string | null, kid = "plaid-1") {
  const crudo = JSON.stringify({ environment: "production", ...cuerpo });
  const cabecera = firma === undefined ? await firmaDe(crudo, { kid }) : firma;
  return await contesta(manejador(new Request("http://localhost/banco/webhook", {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(cabecera === null ? {} : { "Plaid-Verification": cabecera }) },
    body: crudo,
  })));
}

/// Un banco conectado de Ana (Ribera Bank) y su iPhone en español, para los avisos push.
async function bancoDeAna(item = "item-ribera", institucion = "Ribera Bank"): Promise<string> {
  const [c] = await sql`
    insert into banco.conexiones (usuario, ambiente, item_id, institucion)
    values (${ANA}, 'production', ${item}, ${institucion}) returning id`;
  await sql`
    insert into banco.aparatos (token, usuario, apns, plataforma, idioma) values (${APARATO}, ${ANA}, 'production', 'ios', 'es')
    on conflict (token) do nothing`;
  return c.id;
}

const conexion = async (id: string) => (await sql`select * from banco.conexiones where id = ${id}`)[0];
const pushes = () => pedidosA(`/3/device/${APARATO}`);
const conAPNs = async <T>(hacer: () => Promise<T>) => conEntorno({ APNS_KEY: await llaveP8(), APNS_KEY_ID: "APNSPRUEBA" }, hacer);

Deno.test("webhook: sin firma, de otra llave, de otro cuerpo, vieja, con otro algoritmo o con una llave vencida, 401 y nada cambia", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {}, "plaid-vencida": { expired_at: 1_700_000_100 } });
  const id = await bancoDeAna();
  const cuerpo = { webhook_type: "ITEM", webhook_code: "NEW_ACCOUNTS_AVAILABLE", item_id: "item-ribera" };
  const crudo = JSON.stringify({ environment: "production", ...cuerpo });
  const otra = await generateKeyPair("ES256");
  const malas: [string, string | null][] = [
    ["sin firma", null],
    ["basura", "no-es-un-jwt"],
    ["de otra llave con el mismo kid", await firmaDe(crudo, { llave: otra.privateKey })],
    ["de otro cuerpo", await firmaDe(crudo, { de: crudo.replace("ribera", "otro") })],
    ["de hace 6 minutos", await firmaDe(crudo, { hace: 6 * 60 })],
    ["HS256", await firmaDe(crudo, { alg: "HS256", llave: new TextEncoder().encode("x".repeat(32)) })],
    ["de un kid que Plaid no tiene", await firmaDe(crudo, { kid: "plaid-inventada" })],
    ["de una llave vencida", await firmaDe(crudo, { kid: "plaid-vencida" })],
  ];
  for (const [cual, firma] of malas) assertEquals(await aviso(cuerpo, firma), [401, { error: "firma" }], cual);
  assertEquals((await conexion(id)).cuentas_nuevas, false);
  assertEquals(await aviso(cuerpo), [200, { ok: true }]);
  assertEquals((await conexion(id)).cuentas_nuevas, true);
});

Deno.test("webhook: la llave de un aviso de sandbox se pide a sandbox, y la de producción a producción", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-sandbox": {}, "plaid-produccion": {} });
  await bancoDeAna();
  const cuerpo = { webhook_type: "ITEM", webhook_code: "NEW_ACCOUNTS_AVAILABLE", item_id: "item-ribera" };
  assertEquals((await aviso({ ...cuerpo, environment: "sandbox" }, undefined, "plaid-sandbox"))[0], 200);
  assertEquals((await aviso(cuerpo, undefined, "plaid-produccion"))[0], 200);
  assertEquals(pedidosA("/webhook_verification_key/get").map((p) => new URL(p.url).host), ["sandbox.plaid.com", "production.plaid.com"]);
});

Deno.test("webhook: «pide volver a entrar» cambia el banco y avisa una vez, en el idioma del aparato; LOGIN_REPAIRED lo arregla", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {} });
  const id = await bancoDeAna();
  await conAPNs(async () => {
    const error = { webhook_type: "ITEM", webhook_code: "ERROR", item_id: "item-ribera", error: { error_code: "ITEM_LOGIN_REQUIRED" } };
    assertEquals(await aviso(error), [200, { ok: true }]);
    const c = await conexion(id);
    assertEquals([c.estado, c.error, c.login_avisos], ["pide_login", "ITEM_LOGIN_REQUIRED", 1]);
    assertEquals(pushes().length, 1);
    const [push] = pushes();
    assertEquals(new URL(push.url).host, "api.push.apple.com");
    assertEquals(push.cabeceras.get("apns-push-type"), "alert");
    assertEquals(push.cabeceras.get("apns-topic"), "com.chirogra.app");
    assert(push.cabeceras.get("authorization")?.startsWith("bearer "));
    // deno-lint-ignore no-explicit-any
    assertEquals((push.cuerpo.aps as any).alert.body, "Ribera Bank pide volver a entrar. Hasta entonces no llegan movimientos nuevos.");
    assertEquals([push.cuerpo.chirogra, push.cuerpo.conexion], ["banco-entrar", id]);
    // Plaid lo repite: no se vuelve a avisar (los recordatorios van con el barrido).
    assertEquals((await aviso(error))[0], 200);
    assertEquals(pushes().length, 1);

    assertEquals((await aviso({ webhook_type: "ITEM", webhook_code: "LOGIN_REPAIRED", item_id: "item-ribera" }))[0], 200);
    const arreglada = await conexion(id);
    assertEquals([arreglada.estado, arreglada.error, arreglada.login_avisos], ["activa", null, 0]);
  });
});

Deno.test("webhook: PENDING_EXPIRATION y PENDING_DISCONNECT también piden entrar; otro error de Plaid no toca el banco", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {} });
  const vence = await bancoDeAna("item-vence");
  const desconecta = await bancoDeAna("item-desconecta");
  const caido = await bancoDeAna("item-caido");
  await aviso({ webhook_type: "ITEM", webhook_code: "PENDING_EXPIRATION", item_id: "item-vence" });
  await aviso({ webhook_type: "ITEM", webhook_code: "PENDING_DISCONNECT", item_id: "item-desconecta" });
  await aviso({ webhook_type: "ITEM", webhook_code: "ERROR", item_id: "item-caido", error: { error_code: "INSTITUTION_DOWN" } });
  assertEquals([(await conexion(vence)).estado, (await conexion(vence)).error], ["pide_login", "PENDING_EXPIRATION"]);
  assertEquals((await conexion(desconecta)).estado, "pide_login");
  assertEquals([(await conexion(caido)).estado, (await conexion(caido)).error], ["activa", null]);
  // Sin llaves de APNs no sale ningún aviso, pero el banco cambia igual.
  assertEquals(pushes().length, 0);
});

Deno.test("webhook: movimientos nuevos despiertan la app en silencio, como mucho una vez por hora y solo si el banco está activo", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {} });
  const id = await bancoDeAna();
  const nuevos = { webhook_type: "TRANSACTIONS", webhook_code: "SYNC_UPDATES_AVAILABLE", item_id: "item-ribera" };
  await conAPNs(async () => {
    await aviso(nuevos);
    await aviso(nuevos);
    assertEquals(pushes().length, 1);
    const [push] = pushes();
    assertEquals(push.cabeceras.get("apns-push-type"), "background");
    assertEquals(push.cuerpo.aps, { "content-available": 1 });
    assertEquals(push.cuerpo.chirogra, "banco-movimientos");
    await sql`update banco.conexiones set movimientos_avisado = now() - interval '61 minutes' where id = ${id}`;
    await aviso(nuevos);
    assertEquals(pushes().length, 2);
    await sql`update banco.conexiones set estado = 'pide_login', movimientos_avisado = null where id = ${id}`;
    await aviso(nuevos);
    assertEquals(pushes().length, 2);
  });
});

Deno.test("webhook: extractos listos o fallidos; un banco que no existe o ya se desconectó no cambia", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {} });
  const id = await bancoDeAna();
  const listos = { webhook_type: "STATEMENTS", webhook_code: "STATEMENTS_REFRESH_COMPLETE", item_id: "item-ribera" };
  await aviso({ ...listos, result: "SUCCESS" });
  assertEquals((await conexion(id)).extractos_resultado, "SUCCESS");
  await aviso({ ...listos, result: "ALGO_NUEVO" });
  assertEquals((await conexion(id)).extractos_resultado, "FAILURE");

  assertEquals(await aviso({ webhook_type: "ITEM", webhook_code: "NEW_ACCOUNTS_AVAILABLE", item_id: "item-de-nadie" }), [200, { ok: true }]);
  await sql`update banco.conexiones set estado = 'desconectada' where id = ${id}`;
  await aviso({ webhook_type: "ITEM", webhook_code: "NEW_ACCOUNTS_AVAILABLE", item_id: "item-ribera" });
  assertEquals((await conexion(id)).cuentas_nuevas, false);
});

Deno.test("APNs: un aparato que Apple ya no conoce se olvida; si falla otra cosa, se queda; cada uno en su entorno e idioma", async () => {
  await limpiar();
  llavesDePlaid({ "plaid-1": {} });
  await bancoDeAna();
  const [olvidado, malo, caido, sinRed, sandbox] = ["b1", "b2", "b3", "b4", "b5"].map((x) => x.repeat(32));
  for (const [token, apns, idioma] of [[olvidado, "production", "es"], [malo, "production", "es"], [caido, "production", "es"],
    [sinRed, "production", "es"], [sandbox, "sandbox", "en"]]) {
    await sql`insert into banco.aparatos (token, usuario, apns, plataforma, idioma) values (${token}, ${ANA}, ${apns}, 'ios', ${idioma})`;
  }
  respuestas.set(`/3/device/${olvidado}`, () => respuesta(410, { reason: "Unregistered" }));
  respuestas.set(`/3/device/${malo}`, () => respuesta(400, { reason: "BadDeviceToken" }));
  respuestas.set(`/3/device/${caido}`, () => respuesta(500, { reason: "InternalServerError" }));
  respuestas.set(`/3/device/${sinRed}`, () => {
    throw new TypeError("sin conexión");
  });
  await conAPNs(async () => {
    const error = { webhook_type: "ITEM", webhook_code: "ERROR", item_id: "item-ribera", error: { error_code: "ITEM_LOGIN_REQUIRED" } };
    assertEquals(await aviso(error), [200, { ok: true }]);
  });
  const quedan = (await sql`select token from banco.aparatos order by token`).map((a) => a.token);
  assertEquals(quedan, [APARATO, caido, sinRed, sandbox]);
  const alSandbox = pedidosA(`/3/device/${sandbox}`)[0];
  assertEquals(new URL(alSandbox.url).host, "api.sandbox.push.apple.com");
  // deno-lint-ignore no-explicit-any
  assertEquals((alSandbox.cuerpo.aps as any).alert.body, "Ribera Bank needs you to sign in again. Until then, no new transactions will arrive.");
});
