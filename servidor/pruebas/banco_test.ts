// Pruebas de la función `banco` (arnés en `base.ts`): el tope de bancos conectados y los bancos de más al bajar de plan.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { banco, limpiar, pedidos, peticion, respuestas, sql } from "./base.ts";

const X = "11111111-1111-4111-8111-111111111111";
const Y = "22222222-2222-4222-8222-222222222222";
/// El usuario de las pruebas sin sesión: el que ve `peticion` (sandbox).
const PRUEBA = "00000000-0000-4000-8000-00000000b0c0";
const CONTADOR = "com.chirogra.app.contador.mensual"; // 25 bancos
const BANCO = "com.chirogra.app.banco.mensual"; // 10 bancos
const DIA = 86_400_000;

/// Plaid contesta como al conectar un banco: cada `public_token` da su Item.
function plaidAlConectar() {
  respuestas.set("/item/public_token/exchange", (c) => ({ access_token: `acc-${c.public_token}`, item_id: `item-${c.public_token}` }));
  respuestas.set("/item/get", () => ({ item: { institution_id: "ins_1" } }));
  respuestas.set("/institutions/get_by_id", () => ({ institution: { name: "Ribera Bank" } }));
  respuestas.set("/accounts/get", () => ({ accounts: [] }));
}

async function plan(usuario: string, producto: string, ambiente = "sandbox", original = "2000001", venceEn = 20 * DIA) {
  await sql`
    insert into banco.planes (usuario, ambiente, producto, transaccion_original, vence, tienda)
    values (${usuario}, ${ambiente}, ${producto}, ${original}, ${new Date(Date.now() + venceEn)}, 'production')
    on conflict (usuario, ambiente) do update set producto = excluded.producto, vence = excluded.vence`;
}

/// `n` bancos conectados de `usuario`, del más viejo al más nuevo, cada uno con su llave en el Vault.
async function bancos(usuario: string, n: number, ambiente = "sandbox", desde = 0): Promise<string[]> {
  const ids: string[] = [];
  for (let i = desde; i < desde + n; i++) {
    const [s] = await sql`select vault.create_secret(${`acc-${usuario}-${i}`}, ${`plaid-${usuario}-${i}`}) as id`;
    const [c] = await sql`
      insert into banco.conexiones (usuario, ambiente, item_id, llave, institucion, creada)
      values (${usuario}, ${ambiente}, ${`item-${usuario}-${i}`}, ${s.id}, ${`Banco ${i}`}, ${new Date(Date.now() - (100 - i) * DIA)})
      returning id`;
    ids.push(c.id);
  }
  return ids;
}

async function barrido() {
  const [s] = await sql`select decrypted_secret from vault.decrypted_secrets where name = 'banco_barrido'`;
  const r = await peticion({}, "/banco/barrido", { "x-chirogra-barrido": s.decrypted_secret });
  assertEquals(r.status, 200);
  return await r.json();
}

const marcadas = async () =>
  (await sql`select id from banco.conexiones where de_mas_desde is not null order by creada`).map((c) => c.id);

// ── El tope de bancos conectados al conectar ─────────────────────────────────────────────────────────────────────────

// La carrera solo se prueba de verdad con un Postgres de verdad (`PRUEBAS_DB_URL`, como en GitHub Actions): PGlite atiende
// una consulta cada vez, así que sin el candado también pasaría. Con PGlite comprueba el resto (el recuento, el error y
// que el Item del que se para se quita en Plaid).
Deno.test("conectar: dos a la vez con la misma compra cerca del tope, solo entra uno y el otro se quita en Plaid", async () => {
  await limpiar();
  plaidAlConectar();
  await plan(X, BANCO, "production");
  await plan(Y, BANCO, "production");
  const compra = { original: "2000001", tienda: "production" };
  const topes = { bancos: 3, nuevos: 5, extractos: 3, prueba: false, claves: [], compra };
  const x = { usuario: X, ambiente: "production" as const, prueba: true };
  const y = { usuario: Y, ambiente: "production" as const, prueba: true };
  await banco.conectarCon(x, "x1", null, topes);
  await banco.conectarCon(x, "x2", null, topes);
  const r = await Promise.allSettled([banco.conectarCon(x, "x3", null, topes), banco.conectarCon(y, "y1", null, topes)]);
  assertEquals(r.filter((e) => e.status === "fulfilled").length, 1);
  const parada = r.find((e) => e.status === "rejected") as PromiseRejectedResult;
  assertEquals(parada.reason.codigo, "tope");
  assertEquals(await banco.contarConexiones(x, compra), 3);
  // El Item del que se paró se quita en Plaid y su llave no se queda en el Vault.
  assertEquals(pedidos.filter((p) => p.url.endsWith("/item/remove")).length, 1);
  const [{ n }] = await sql`select count(*)::int as n from vault.secrets where name like 'plaid-%'`;
  assertEquals(n, 3);
});

Deno.test("conectar: en la prueba gratis el tope es `limite_prueba`, y un banco desconectado no cuenta", async () => {
  await limpiar();
  plaidAlConectar();
  const z = { usuario: X, ambiente: "production" as const, prueba: true };
  const topes = { bancos: 1, nuevos: 3, extractos: 2, prueba: true, claves: [], compra: null };
  await banco.conectarCon(z, "z1", null, topes);
  await assertRejects(() => banco.conectarCon(z, "z2", null, topes), Error, "ya hay 1");
  await sql`update banco.conexiones set estado = 'desconectada' where item_id = 'item-z1'`;
  assertEquals((await banco.conectarCon(z, "z3", null, topes)).conexion.institucion, "Ribera Bank");
});

// ── Bancos de más al bajar de plan (revisión externa del 10-dic, 2) ─────────────────────────────────────────────────

Deno.test("bajar de plan: los conectados más recientemente que pasan del tope se marcan y la app sabe cuándo se van", async () => {
  await limpiar();
  await plan(PRUEBA, CONTADOR);
  const ids = await bancos(PRUEBA, 12);
  assertEquals((await barrido()).de_mas_avisadas, 0); // con el de contadores caben los 12
  await plan(PRUEBA, BANCO);
  assertEquals((await barrido()).de_mas_avisadas, 2);
  assertEquals(await marcadas(), ids.slice(10));
  assertEquals((await barrido()).de_mas_avisadas, 0); // el aviso, una vez

  const r = await (await peticion({ accion: "conexiones" })).json();
  assertEquals(r.de_mas.tope, 10);
  assertEquals(r.de_mas.conexiones, ids.slice(10));
  const faltan = (new Date(r.de_mas.el).getTime() - Date.now()) / DIA;
  assert(faltan > 29.9 && faltan <= 30, `se desconectan en ${faltan} días`);
  assertEquals(r.conexiones.length, 12);
});

Deno.test("bajar de plan: si desconecta otros o vuelve a subir de plan, los que caben se desmarcan", async () => {
  await limpiar();
  await plan(PRUEBA, BANCO);
  const ids = await bancos(PRUEBA, 12);
  await barrido();
  await sql`update banco.conexiones set estado = 'desconectada' where id = ${ids[0]}`;
  await banco.revisarDeMas();
  assertEquals(await marcadas(), [ids[11]]);
  await plan(PRUEBA, CONTADOR);
  const r = await (await peticion({ accion: "conexiones" })).json();
  assertEquals(r.de_mas, null);
  assertEquals(await marcadas(), []);
});

Deno.test("bajar de plan: a los 30 días el barrido los quita en Plaid y la app los ve aparte de los de «sin plan»", async () => {
  await limpiar();
  await plan(PRUEBA, BANCO);
  const ids = await bancos(PRUEBA, 11);
  await barrido();
  await sql`update banco.conexiones set de_mas_desde = now() - interval '29 days'`;
  assertEquals((await barrido()).de_mas_quitadas, 0);
  await sql`update banco.conexiones set de_mas_desde = now() - interval '31 days' where de_mas_desde is not null`;
  const hecho = await barrido();
  assertEquals(hecho.de_mas_quitadas, 1);
  assertEquals(hecho.desconectadas, 0);
  const quitados = pedidos.filter((p) => p.url.endsWith("/item/remove")).map((p) => p.cuerpo.access_token);
  assertEquals(quitados, [`acc-${PRUEBA}-10`]);
  const [c] = await sql`select * from banco.conexiones where id = ${ids[10]}`;
  assertEquals([c.estado, c.error, c.llave, c.de_mas_desde], ["desconectada", "TOPE_DEL_PLAN", null, null]);

  const r = await (await peticion({ accion: "conexiones" })).json();
  assertEquals(r.conexiones.length, 10);
  assertEquals(r.de_mas, null);
  assertEquals(r.quitadas_por_tope.map((q: { id: string }) => q.id), [ids[10]]);
  assertEquals(r.desconectadas, []); // las apps de antes no dicen «30 días sin plan»
});

Deno.test("bajar de plan: el tope es de la compra, sumando las cuentas que la comparten; otra compra no se toca", async () => {
  await limpiar();
  await plan(X, BANCO, "production", "3000001");
  await plan(Y, BANCO, "production", "3000001");
  await plan(PRUEBA, BANCO, "production", "4000001");
  const x = await bancos(X, 6, "production");
  const y = await bancos(Y, 6, "production", 6);
  await bancos(PRUEBA, 10, "production", 20);
  await barrido();
  assertEquals(await marcadas(), y.slice(4));
  assertEquals(x.length, 6);
});

Deno.test("bajar de plan: con el plan vencido no se marca nada (de eso se ocupan los 30 días sin plan)", async () => {
  await limpiar();
  await plan(PRUEBA, BANCO, "sandbox", "2000001", -2 * DIA);
  await bancos(PRUEBA, 12);
  assertEquals((await barrido()).de_mas_avisadas, 0);
  assertEquals(await marcadas(), []);
});

Deno.test("bajar de plan: el aviso push dice cuántos admite el plan, cuántos tiene y cuándo, en los dos idiomas", async () => {
  const { avisoDeMas } = await import("../supabase/functions/banco/avisos.ts");
  const el = new Date("2027-01-09T15:00:00Z");
  assertEquals(avisoDeMas(10, 12, el)("es").texto,
    "Tu plan admite 10 bancos y tienes 12. Los 2 conectados más recientemente se desconectan el 9 ene; antes puedes desconectar tú los que no uses.");
  assertEquals(avisoDeMas(10, 11, el)("en").texto,
    "Your plan includes 10 banks and you have 11. The most recently connected one will be disconnected on Jan 9; before then you can disconnect the ones you don't use.");
});
