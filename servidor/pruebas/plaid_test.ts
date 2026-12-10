// Cuando Plaid falla (revisión externa del 10-dic, 3.ª captura: «pruebas de fallos de Plaid»): al sincronizar, al
// conectar y al desconectar. Que la app reciba un error que entiende, que el banco quede como debe y que no quede un
// banco cobrándose en Plaid sin que Chirogra lo tenga. Arnés en `base.ts` (con el secreto de las pruebas: sandbox).
import { assert, assertEquals } from "jsr:@std/assert@1";
import { conEntorno } from "./apple.ts";
import { contesta, limpiar, pedidosA, peticion, respuesta, respuestas, sql } from "./base.ts";

/// El usuario de las pruebas sin sesión (`quien.ts`).
const PRUEBA = "00000000-0000-4000-8000-00000000b0c0";

/// Un banco conectado de las pruebas, con su llave en el Vault y el cursor `cursor-0`.
async function banco(nombre = "ribera"): Promise<string> {
  const [s] = await sql`select vault.create_secret(${`acc-${nombre}`}, ${`plaid-${nombre}`}) as id`;
  const [c] = await sql`
    insert into banco.conexiones (usuario, ambiente, item_id, llave, institucion, cursor, webhook_puesto)
    values (${PRUEBA}, 'sandbox', ${`item-${nombre}`}, ${s.id}, 'Ribera Bank', 'cursor-0', true) returning id`;
  return c.id;
}

const conexion = async (id: string) => (await sql`select * from banco.conexiones where id = ${id}`)[0];
const errorDePlaid = (codigo: string, estado = 400) =>
  () => respuesta(estado, { error_code: codigo, error_message: `Plaid: ${codigo}`, request_id: `req-${codigo}` });

const CHEQUES = { account_id: "cta-cheques", name: "Cheques", mask: "4821", type: "depository", subtype: "checking",
  balances: { current: 1250.5, available: 1200, iso_currency_code: "USD" } };
const HIPOTECA = { account_id: "cta-hipoteca", name: "Hipoteca", mask: "0001", type: "loan", subtype: "mortgage", balances: {} };
const movimiento = (id: string, cambios: Record<string, unknown> = {}) =>
  ({ transaction_id: id, account_id: "cta-cheques", date: "2026-12-01", amount: 12.34, name: `Compra ${id}`, pending: false, ...cambios });

/// `/transactions/sync` contesta una sola página con estos movimientos.
function sincroniza(added: unknown[], cursor = "cursor-1") {
  respuestas.set("/transactions/sync", () => ({
    added, modified: [], removed: [], accounts: [CHEQUES, HIPOTECA], next_cursor: cursor, has_more: false,
    transactions_update_status: "HISTORICAL_UPDATE_COMPLETE",
  }));
}

Deno.test("Plaid: ITEM_LOGIN_REQUIRED al sincronizar deja el banco en «pide volver a entrar» y suelta el turno", async () => {
  await limpiar();
  const id = await banco();
  respuestas.set("/transactions/sync", errorDePlaid("ITEM_LOGIN_REQUIRED"));
  assertEquals(await contesta(peticion({ accion: "sincronizar", conexion: id })), [409, { error: "pide_login" }]);
  const c = await conexion(id);
  assertEquals([c.estado, c.error, c.login_avisos, c.turno, c.cursor], ["pide_login", "ITEM_LOGIN_REQUIRED", 1, null, "cursor-0"]);
  // Al volver a entrar, la siguiente vez sincroniza y el banco vuelve a estar activo.
  sincroniza([movimiento("t1")]);
  assertEquals((await peticion({ accion: "sincronizar", conexion: id })).status, 200);
  const arreglada = await conexion(id);
  assertEquals([arreglada.estado, arreglada.error, arreglada.login_avisos], ["activa", null, 0]);
});

Deno.test("Plaid: otro error al sincronizar da 502 con el código de Plaid, no avanza el cursor y suelta el turno", async () => {
  await limpiar();
  const id = await banco();
  respuestas.set("/transactions/sync", errorDePlaid("INSTITUTION_NOT_RESPONDING"));
  assertEquals(
    await contesta(peticion({ accion: "sincronizar", conexion: id })),
    [502, { error: "plaid", plaid: "INSTITUTION_NOT_RESPONDING", solicitud: "req-INSTITUTION_NOT_RESPONDING" }],
  );
  const c = await conexion(id);
  assertEquals([c.estado, c.error, c.turno, c.cursor, c.cursor_pendiente], ["activa", "INSTITUTION_NOT_RESPONDING", null, "cursor-0", null]);
  // Una respuesta sin JSON (un 500 de un proxy): el código es el estado HTTP.
  respuestas.set("/transactions/sync", () => new Response("<html>error</html>", { status: 500 }));
  assertEquals((await contesta(peticion({ accion: "sincronizar", conexion: id })))[1].plaid, "HTTP_500");
});

Deno.test("Plaid: sin conexión, 502 `plaid_sin_conexion`; sin sus llaves, 503 `banco_apagado`; en los dos se suelta el turno", async () => {
  await limpiar();
  const id = await banco();
  respuestas.set("/transactions/sync", () => {
    throw new TypeError("error sending request: connection reset");
  });
  assertEquals(await contesta(peticion({ accion: "sincronizar", conexion: id })), [502, { error: "plaid_sin_conexion" }]);
  assertEquals((await conexion(id)).turno, null);
  await conEntorno({ PLAID_SECRET_SANDBOX: null }, async () => {
    assertEquals(await contesta(peticion({ accion: "sincronizar", conexion: id })), [503, { error: "banco_apagado" }]);
  });
  assertEquals((await conexion(id)).turno, null);
});

Deno.test("Plaid: si el banco cambia algo mientras se pagina, se empieza otra vez desde el cursor sin repetir movimientos", async () => {
  await limpiar();
  const id = await banco();
  let vueltas = 0;
  respuestas.set("/transactions/sync", (c) => {
    if (c.cursor === "cursor-0") {
      vueltas++;
      return { added: [movimiento("t1")], modified: [], removed: [], accounts: [CHEQUES], next_cursor: "cursor-a", has_more: true };
    }
    if (vueltas === 1) return errorDePlaid("TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION")();
    return { added: [movimiento("t2")], modified: [], removed: [], accounts: [CHEQUES], next_cursor: "cursor-b", has_more: false };
  });
  const [estado, r] = await contesta(peticion({ accion: "sincronizar", conexion: id }));
  assertEquals(estado, 200);
  assertEquals((r.altas as { id: string }[]).map((t) => t.id), ["t1", "t2"]);
  assertEquals(vueltas, 2);
  assertEquals((await conexion(id)).cursor_pendiente, "cursor-b");

  // Si sigue cambiando, a la tercera se rinde y lo dice.
  await sql`update banco.conexiones set turno = null, turno_hasta = null where id = ${id}`;
  respuestas.set("/transactions/sync", errorDePlaid("TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION"));
  const [estado2, r2] = await contesta(peticion({ accion: "sincronizar", conexion: id }));
  assertEquals([estado2, r2.plaid], [502, "TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION"]);
  assertEquals(pedidosA("/transactions/sync").filter((p) => p.cuerpo.cursor === "cursor-0").length, 2 + 3);
});

Deno.test("sincronizar: sin lo pendiente ni las cuentas que no sirven; el cursor avanza al confirmar; otro aparato espera", async () => {
  await limpiar();
  const id = await banco();
  sincroniza([movimiento("t1"), movimiento("t2", { pending: true }), movimiento("t3", { account_id: "cta-hipoteca" })]);
  const [estado, r] = await contesta(peticion({ accion: "sincronizar", conexion: id }));
  assertEquals(estado, 200);
  // deno-lint-ignore no-explicit-any
  const altas = r.altas as any[];
  assertEquals(altas.map((t) => [t.id, t.monto, t.cuenta]), [["t1", -1234, "cta-cheques"]]);
  // deno-lint-ignore no-explicit-any
  assertEquals((r.cuentas as any[]).map((c) => [c.id, c.saldo, c.disponible]), [["cta-cheques", 125050, 120000]]);
  assertEquals(r.historial, "completo");
  assertEquals(await contesta(peticion({ accion: "sincronizar", conexion: id })), [409, { error: "ocupada" }]);
  assertEquals((await conexion(id)).cursor, "cursor-0");
  assertEquals(
    await contesta(peticion({ accion: "confirmar", conexion: id, turno: crypto.randomUUID() })),
    [409, { error: "turno_vencido" }],
  );
  assertEquals((await peticion({ accion: "confirmar", conexion: id, turno: r.turno })).status, 200);
  const c = await conexion(id);
  assertEquals([c.cursor, c.cursor_pendiente, c.turno], ["cursor-1", null, null]);
  // Un turno que caducó (el aparato se cayó) deja sincronizar a otro, desde el cursor confirmado.
  sincroniza([], "cursor-2");
  await peticion({ accion: "sincronizar", conexion: id });
  await sql`update banco.conexiones set turno_hasta = now() - interval '1 minute' where id = ${id}`;
  assertEquals((await peticion({ accion: "sincronizar", conexion: id })).status, 200);
  assertEquals(pedidosA("/transactions/sync").at(-1)?.cuerpo.cursor, "cursor-1");
});

Deno.test("Plaid: si falla al poner la dirección de los avisos, se sincroniza igual y se intenta la próxima vez", async () => {
  await limpiar();
  const id = await banco();
  await sql`update banco.conexiones set webhook_puesto = false where id = ${id}`;
  respuestas.set("/item/webhook/update", errorDePlaid("INTERNAL_SERVER_ERROR", 500));
  sincroniza([movimiento("t1")]);
  assertEquals((await peticion({ accion: "sincronizar", conexion: id })).status, 200);
  assertEquals((await conexion(id)).webhook_puesto, false);
  assertEquals(pedidosA("/item/webhook/update")[0].cuerpo.webhook, "https://nybetiuxfzkbfoijssfo.supabase.co/functions/v1/banco/webhook");
});

Deno.test("desconectar: si Plaid ya no tiene el banco se da por quitado; si Plaid falla, el banco y su llave se quedan", async () => {
  await limpiar();
  const ya = await banco("ya-quitado");
  const falla = await banco("falla");
  const llaves = async () => (await sql`select name from vault.secrets where name like 'plaid-%' order by name`).map((s) => s.name);
  respuestas.set("/item/remove", (c) => c.access_token === "acc-ya-quitado" ? errorDePlaid("ITEM_NOT_FOUND")() : errorDePlaid("INTERNAL_SERVER_ERROR", 500)());
  assertEquals(await contesta(peticion({ accion: "desconectar", conexion: ya })), [200, { ok: true }]);
  assertEquals(await conexion(ya), undefined);
  assertEquals(await llaves(), ["plaid-falla"]);
  // Si se borrara igual, Plaid lo seguiría cobrando sin que nadie pudiera quitarlo: se queda para volver a intentarlo.
  assertEquals((await contesta(peticion({ accion: "desconectar", conexion: falla })))[0], 502);
  assert(await conexion(falla));
  assertEquals(await llaves(), ["plaid-falla"]);
});

Deno.test("conectar: si algo falla después del canje, el banco se quita en Plaid y no queda nada; si falla el canje, no hay qué quitar", async () => {
  await limpiar();
  respuestas.set("/sandbox/public_token/create", () => ({ public_token: "public-1" }));
  respuestas.set("/item/public_token/exchange", () => ({ access_token: "acc-nuevo", item_id: "item-nuevo" }));
  respuestas.set("/institutions/get_by_id", () => ({ institution: { name: "Ribera Bank" } }));
  const nada = async () => {
    const [{ c }] = await sql`select count(*)::int as c from banco.conexiones`;
    const [{ s }] = await sql`select count(*)::int as s from vault.secrets where name like 'plaid-%'`;
    return [c, s];
  };
  for (const [falla, estado] of [["/item/get", 502], ["/accounts/get", 502]] as const) {
    respuestas.set("/item/get", () => ({ item: { institution_id: "ins_1" } }));
    respuestas.set("/accounts/get", () => ({ accounts: [CHEQUES] }));
    respuestas.set(falla, errorDePlaid("INTERNAL_SERVER_ERROR", 500));
    const antes = pedidosA("/item/remove").length;
    assertEquals((await contesta(peticion({ accion: "conectar-prueba" })))[0], estado, falla);
    const quitados = pedidosA("/item/remove").slice(antes);
    assertEquals(quitados.map((p) => p.cuerpo.access_token), ["acc-nuevo"], falla);
    assertEquals(await nada(), [0, 0], falla);
  }
  respuestas.set("/item/public_token/exchange", errorDePlaid("INVALID_PUBLIC_TOKEN"));
  const antes = pedidosA("/item/remove").length;
  assertEquals((await contesta(peticion({ accion: "conectar-prueba" })))[1].plaid, "INVALID_PUBLIC_TOKEN");
  assertEquals(pedidosA("/item/remove").length, antes);
  assertEquals(await nada(), [0, 0]);
});
