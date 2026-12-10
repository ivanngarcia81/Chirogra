// Lo de Apple (revisión externa del 10-dic, 3.ª captura: «pruebas de fallos de Apple»): las compras firmadas por la App
// Store, la App Store Server API del barrido, Iniciar sesión con Apple al borrar la cuenta. Compras y llaves de
// mentira en `apple.ts`; arnés en `base.ts`.
import { assert, assertEquals, assertRejects } from "jsr:@std/assert@1";
import { decodeJwt, decodeProtectedHeader } from "npm:jose@6.2.18";
import { permiso, planDelBanco, verificarJWS } from "../supabase/functions/_shared/apple.ts";
import { compra, conEntorno, confiarEnLaRaizDePrueba, firmar, HUELLA_DE_PRUEBA, idTokenDeApple, llaveP8 } from "./apple.ts";
import { contesta, limpiar, pedidos, pedidosA, peticion, peticionConSesion, respuesta, respuestas, sesion, sql } from "./base.ts";

const ANA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const BETO = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const DIA = 86_400_000;

/// Un banco conectado de `usuario` en `ambiente`, con su llave en el Vault.
async function banco(usuario: string, ambiente: "sandbox" | "production", nombre: string): Promise<string> {
  const [s] = await sql`select vault.create_secret(${`acc-${nombre}`}, ${`plaid-${nombre}`}) as id`;
  const [c] = await sql`
    insert into banco.conexiones (usuario, ambiente, item_id, llave, institucion, webhook_puesto)
    values (${usuario}, ${ambiente}, ${`item-${nombre}`}, ${s.id}, ${nombre}, true) returning id`;
  return c.id;
}

/// Plaid sincroniza sin nada nuevo.
function plaidSinNada() {
  respuestas.set("/transactions/sync", () => ({ added: [], modified: [], removed: [], accounts: [], next_cursor: "c", has_more: false }));
}

const ids = (r: Record<string, unknown>) => (r.conexiones as { id: string }[]).map((c) => c.id);

// ── La firma de la App Store ────────────────────────────────────────────────────────────────────────────────────────

Deno.test("compras: la cadena se comprueba entera (raíz, extensiones, quién firma a quién, fechas y la firma)", async () => {
  const buena = await firmar({ productId: "x" });
  assertEquals((await verificarJWS(buena, HUELLA_DE_PRUEBA)).productId, "x");
  // Sin la huella de esta raíz: la de Apple, que no es.
  await assertRejects(() => verificarJWS(buena), Error, "raiz");
  await assertRejects(async () => verificarJWS(await firmar({}, { cadena: { sinExtension: true } }), HUELLA_DE_PRUEBA), Error, "extensiones");
  await assertRejects(async () => verificarJWS(await firmar({}, { cadena: { otroIntermedio: true } }), HUELLA_DE_PRUEBA), Error, "cadena");
  await assertRejects(async () => verificarJWS(await firmar({}, { cadena: { hojaVencida: true } }), HUELLA_DE_PRUEBA), Error, "cadena");
  await assertRejects(async () => verificarJWS(await firmar({}, { soloHoja: true }), HUELLA_DE_PRUEBA), Error, "cabecera");
  // El contenido cambiado después de firmar.
  const [cabecera, , firma] = buena.split(".");
  const otro = btoa(JSON.stringify({ productId: "y", signedDate: Date.now() })).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  await assertRejects(() => verificarJWS(`${cabecera}.${otro}.${firma}`, HUELLA_DE_PRUEBA));
  await assertRejects(() => verificarJWS("no-es-un-jws", HUELLA_DE_PRUEBA));
});

Deno.test("compras: el plan con banco solo con una compra de Apple, de Chirogra, vigente y sin reembolsar", async () => {
  assertEquals(await planDelBanco(await compra()), null); // la raíz de las pruebas no es la de Apple
  confiarEnLaRaizDePrueba();
  try {
    const plan = await planDelBanco(await compra());
    assertEquals([plan?.tope, plan?.tienda, plan?.prueba, plan?.original], [10, "production", false, "7000001"]);
    assertEquals((await planDelBanco(await compra({ productId: "com.chirogra.app.contador.mensual" })))?.tope, 25);
    assertEquals((await planDelBanco(await compra({ environment: "Sandbox" })))?.tienda, "sandbox");
    assertEquals((await planDelBanco(await compra({ offerDiscountType: "FREE_TRIAL" })))?.prueba, true);
    for (const [cual, cambios] of [
      ["sin el banco", { productId: "com.chirogra.app.mensual" }],
      ["vencida", { expiresDate: Date.now() - 1000 }],
      ["reembolsada", { revocationDate: Date.now() - DIA }],
      ["de otra app", { bundleId: "com.otra.app" }],
      ["sin fecha de vencimiento", { expiresDate: undefined }],
    ] as const) {
      assertEquals(await planDelBanco(await compra(cambios)), null, cual);
    }
    assertEquals(await planDelBanco(""), null);
    assertEquals(await planDelBanco(42), null);
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

Deno.test("asistente: la suscripción da sus preguntas; sin ella, la app auténtica da las del uso libre; lo demás, nada", async () => {
  confiarEnLaRaizDePrueba();
  try {
    assertEquals(await permiso(await compra({ productId: "com.chirogra.app.mensual" }), null), { clase: "suscripcion", clave: "sub:7000001" });
    const app = await firmar({ bundleId: "com.chirogra.app", appTransactionId: "app-1" });
    assertEquals(await permiso(await compra({ expiresDate: Date.now() - 1000 }), app), { clase: "libre", clave: "libre:app-1" });
    assertEquals(await permiso(null, await firmar({ bundleId: "com.otra.app", appTransactionId: "app-1" })), null);
    assertEquals(await permiso(null, await firmar({ bundleId: "com.chirogra.app" })), null);
    assertEquals(await permiso("basura", "basura"), null);
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
  assertEquals(await permiso(await compra(), await firmar({ bundleId: "com.chirogra.app", appTransactionId: "app-1" })), null);
});

// ── La compra en la función `banco` ─────────────────────────────────────────────────────────────────────────────────

Deno.test("banco: una compra que no firmó Apple no da el banco; una buena sí, y queda apuntado el plan", async () => {
  await limpiar();
  plaidSinNada();
  const suyo = await banco(ANA, "production", "Ribera");
  const ana = await sesion(ANA);
  const cuerpo = async () => ({ accion: "sincronizar", conexion: suyo, compra: await compra() });
  assertEquals(await contesta(peticionConSesion(await cuerpo(), ana)), [402, { error: "sin_plan" }]);
  assertEquals(pedidosA("/transactions/sync").length, 0);
  confiarEnLaRaizDePrueba();
  try {
    assertEquals((await peticionConSesion(await cuerpo(), ana)).status, 200);
    const [p] = await sql`select * from banco.planes where usuario = ${ANA}`;
    assertEquals([p.ambiente, p.producto, p.transaccion_original, p.tienda], ["production", "com.chirogra.app.banco.mensual", "7000001", "production"]);
    // Una compra reembolsada ya no vale.
    const reembolsada = await compra({ revocationDate: Date.now() - 1000 });
    await sql`update banco.conexiones set turno = null, turno_hasta = null`;
    assertEquals(await contesta(peticionConSesion({ accion: "sincronizar", conexion: suyo, compra: reembolsada }, ana)), [402, { error: "sin_plan" }]);
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

Deno.test("banco: una compra de TestFlight lleva a los bancos de prueba; no vale para los de verdad (salvo la lista) y la de la tienda devuelve", async () => {
  await limpiar();
  plaidSinNada();
  confiarEnLaRaizDePrueba();
  try {
    const deTestFlight = await compra({ environment: "Sandbox" });
    // Cuenta nueva: pasa a los bancos de prueba y lo recuerda en las llamadas sin compra.
    const ana = await sesion(ANA);
    const deAna = await banco(ANA, "sandbox", "Platypus");
    assertEquals((await peticionConSesion({ accion: "sincronizar", conexion: deAna, compra: deTestFlight }, ana)).status, 200);
    assertEquals(ids((await contesta(peticionConSesion({ accion: "conexiones" }, ana)))[1]), [deAna]);
    const [r] = await sql`select motivo from banco.revisores where usuario = ${ANA}`;
    assertEquals(r.motivo, "compra_de_prueba");
    // Con una compra de la App Store vuelve a los bancos de verdad.
    assertEquals((await peticionConSesion({ accion: "conexiones", compra: await compra() }, ana)).status, 200);
    assertEquals((await sql`select 1 from banco.revisores where usuario = ${ANA}`).length, 0);

    // Con un banco de verdad ya conectado: lo sigue viendo, pero la compra de prueba no deja usarlo.
    const beto = await sesion(BETO);
    const deBeto = await banco(BETO, "production", "Ribera");
    assertEquals(
      await contesta(peticionConSesion({ accion: "sincronizar", conexion: deBeto, compra: deTestFlight }, beto)),
      [402, { error: "sin_plan" }],
    );
    assertEquals(ids((await contesta(peticionConSesion({ accion: "conexiones", compra: deTestFlight }, beto)))[1]), [deBeto]);
    // Salvo las cuentas de la lista (el dueño probando con su banco).
    await sql`insert into banco.produccion_con_compra_de_prueba (usuario) values (${BETO})`;
    assertEquals((await peticionConSesion({ accion: "sincronizar", conexion: deBeto, compra: deTestFlight }, beto)).status, 200);
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

Deno.test("banco: en la prueba gratis del plan caben 2 bancos (`limite_prueba`); pagando, los del plan (`tope`)", async () => {
  await limpiar();
  confiarEnLaRaizDePrueba();
  try {
    const ana = await sesion(ANA);
    await banco(ANA, "production", "Uno");
    await banco(ANA, "production", "Dos");
    const conectar = async (cambios: Record<string, unknown>) =>
      await contesta(peticionConSesion({ accion: "conectar", link_token: "link-1", public_token: "public-1", compra: await compra(cambios) }, ana));
    assertEquals(await conectar({ offerDiscountType: "FREE_TRIAL" }), [403, { error: "limite_prueba" }]);
    for (let i = 3; i <= 10; i++) await banco(ANA, "production", `Banco ${i}`);
    assertEquals(await conectar({}), [403, { error: "tope" }]);
    assertEquals(pedidosA("/item/public_token/exchange").length, 0);
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

// ── La App Store Server API en el barrido (30 días sin plan) ─────────────────────────────────────────────────────────

const llavesDeLaTienda = async () => ({ APPSTORE_KEY: await llaveP8(), APPSTORE_KEY_ID: "TIENDA1234", APPSTORE_ISSUER_ID: "emisor-de-prueba" });

/// Ana: un banco de verdad y su plan, que venció hace `hace` días.
async function planVencido(hace: number, tienda = "production") {
  await sql`
    insert into banco.planes (usuario, ambiente, producto, transaccion_original, vence, tienda)
    values (${ANA}, 'production', 'com.chirogra.app.banco.mensual', '7000001', ${new Date(Date.now() - hace * DIA)}, ${tienda})`;
  return await banco(ANA, "production", "Ribera");
}

/// Lo que contesta la App Store de la suscripción 7000001: su último estado (1 vigente, 2 vencida…) y su transacción.
function tiendaContesta(estado: number, transaccion: Record<string, unknown>) {
  respuestas.set("/inApps/v1/subscriptions/7000001", async () => ({
    data: [{ subscriptionGroupIdentifier: "g", lastTransactions: [{ status: estado, signedTransactionInfo: await compra(transaccion) }] }],
  }));
}

async function barrido() {
  const [s] = await sql`select decrypted_secret from vault.decrypted_secrets where name = 'banco_barrido'`;
  return (await contesta(peticion({}, "/banco/barrido", { "x-chirogra-barrido": s.decrypted_secret })))[1];
}

const estadoDe = async (id: string) => (await sql`select estado, error, llave from banco.conexiones where id = ${id}`)[0];

Deno.test("App Store: si no contesta o falla, el barrido no desconecta a nadie; sin sus llaves, ni pregunta", async () => {
  await limpiar();
  const id = await planVencido(40);
  assertEquals((await barrido()).revisadas, 0);
  assertEquals(pedidosA("/inApps/v1/subscriptions/7000001").length, 0);
  await conEntorno(await llavesDeLaTienda(), async () => {
    respuestas.set("/inApps/v1/subscriptions/7000001", () => respuesta(500, { errorCode: 5000000 }));
    assertEquals([(await barrido()).revisadas, (await barrido()).desconectadas], [1, 0]);
    respuestas.set("/inApps/v1/subscriptions/7000001", () => {
      throw new TypeError("sin conexión");
    });
    assertEquals((await barrido()).desconectadas, 0);
    // Una respuesta con una transacción que no firmó Apple tampoco cuenta.
    tiendaContesta(2, { expiresDate: Date.now() - 40 * DIA });
    assertEquals((await barrido()).desconectadas, 0);
  });
  assertEquals((await estadoDe(id)).estado, "activa");
  assertEquals(pedidosA("/item/remove").length, 0);
});

Deno.test("App Store: renovada sin que la app lo mandara, se apunta el plan nuevo y no se desconecta", async () => {
  await limpiar();
  const id = await planVencido(40);
  confiarEnLaRaizDePrueba();
  try {
    await conEntorno(await llavesDeLaTienda(), async () => {
      const vence = Date.now() + 25 * DIA;
      tiendaContesta(1, { productId: "com.chirogra.app.contador.mensual", expiresDate: vence });
      assertEquals((await barrido()).desconectadas, 0);
      const [p] = await sql`select producto, vence from banco.planes where usuario = ${ANA}`;
      assertEquals([p.producto, new Date(p.vence).getTime()], ["com.chirogra.app.contador.mensual", vence]);
      // Cómo se le preguntó: a la tienda de la compra, con un token de la llave de la App Store.
      const [pedido] = pedidosA("/inApps/v1/subscriptions/7000001");
      assertEquals(new URL(pedido.url).host, "api.storekit.itunes.apple.com");
      const token = String(pedido.cabeceras.get("authorization")).replace("Bearer ", "");
      assertEquals(decodeProtectedHeader(token).kid, "TIENDA1234");
      const datos = decodeJwt(token);
      assertEquals([datos.iss, datos.aud, datos.bid], ["emisor-de-prueba", "appstoreconnect-v1", "com.chirogra.app"]);
    });
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
  assertEquals((await estadoDe(id)).estado, "activa");
});

Deno.test("App Store: vencida hace más de 30 días (o con un plan sin banco), se quita en Plaid; hace menos, se espera", async () => {
  await limpiar();
  confiarEnLaRaizDePrueba();
  try {
    await conEntorno(await llavesDeLaTienda(), async () => {
      // Venció en la App Store hace 10 días (la app la vio vencer hace 40): aún no.
      const id = await planVencido(40, "sandbox");
      tiendaContesta(2, { expiresDate: Date.now() - 10 * DIA });
      assertEquals((await barrido()).desconectadas, 0);
      assertEquals(new URL(pedidosA("/inApps/v1/subscriptions/7000001")[0].url).host, "api.storekit-sandbox.itunes.apple.com");
      // Bajó a un plan sin banco (vigente): cuenta desde que venció el de banco.
      tiendaContesta(1, { productId: "com.chirogra.app.mensual", expiresDate: Date.now() + 20 * DIA });
      assertEquals((await barrido()).desconectadas, 1);
      assertEquals(await estadoDe(id), { estado: "desconectada", error: "SIN_PLAN", llave: null });
      assertEquals(pedidosA("/item/remove").map((p) => p.cuerpo.access_token), ["acc-Ribera"]);
      // La app lo dice: «se desconectó el…».
      const r = (await contesta(peticionConSesion({ accion: "conexiones" }, await sesion(ANA))))[1];
      assertEquals((r.desconectadas as { id: string }[]).map((d) => d.id), [id]);
    });
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

Deno.test("App Store: si Plaid falla al quitar uno, el barrido sigue con los demás y lo vuelve a intentar mañana", async () => {
  await limpiar();
  confiarEnLaRaizDePrueba();
  try {
    await conEntorno(await llavesDeLaTienda(), async () => {
      const falla = await planVencido(40);
      const otro = await banco(ANA, "production", "Otro");
      respuestas.set("/item/remove", (c) => c.access_token === "acc-Ribera" ? respuesta(500, { error_code: "INTERNAL_SERVER_ERROR" }) : {});
      tiendaContesta(2, { expiresDate: Date.now() - 40 * DIA });
      assertEquals((await barrido()).desconectadas, 1);
      assertEquals((await estadoDe(falla)).estado, "activa");
      assertEquals((await estadoDe(otro)).estado, "desconectada");
    });
  } finally {
    confiarEnLaRaizDePrueba(false);
  }
});

// ── Borrar la cuenta e Iniciar sesión con Apple ─────────────────────────────────────────────────────────────────────

const llavesDeIniciarSesion = async () => ({ APPLE_SIGNIN_KEY: await llaveP8(), APPLE_SIGNIN_KEY_ID: "SIWA123456", SUPABASE_SERVICE_ROLE_KEY: "servicio-de-prueba" });

/// Ana con todo: bancos en los dos ambientes, una ventana de Plaid, un aparato, su plan, su marca de revisión, la lista,
/// su uso del mes (y el de su compra) y su identidad de Apple. Beto, un banco.
async function cuentaCompleta() {
  await banco(ANA, "production", "Ribera");
  await banco(ANA, "sandbox", "Platypus");
  await banco(BETO, "production", "DeBeto");
  await sql`insert into banco.enlaces (link_token, usuario, ambiente) values ('link-ana', ${ANA}, 'production')`;
  await sql`insert into banco.aparatos (token, usuario, apns, plataforma, idioma) values (${"c1".repeat(32)}, ${ANA}, 'production', 'ios', 'es')`;
  await sql`
    insert into banco.planes (usuario, ambiente, producto, transaccion_original, vence)
    values (${ANA}, 'production', 'com.chirogra.app.banco.mensual', '7000001', now() + interval '10 days')`;
  await sql`insert into banco.revisores (usuario) values (${ANA})`;
  await sql`insert into banco.produccion_con_compra_de_prueba (usuario) values (${ANA})`;
  await sql`insert into banco.uso (clave, accion, dia, n) values (${`usuario:${ANA}`}, 'conexion', current_date, 2), ('compra:production:7000001', 'conexion', current_date, 2)`;
  await sql`insert into auth.identities (user_id, provider, provider_id) values (${ANA}, 'apple', 'apple-ana')`;
}

const quedaDeAna = async () => {
  const [r] = await sql`
    select (select count(*) from banco.conexiones where usuario = ${ANA})::int as conexiones,
           (select count(*) from banco.enlaces where usuario = ${ANA})::int as enlaces,
           (select count(*) from banco.aparatos where usuario = ${ANA})::int as aparatos,
           (select count(*) from banco.planes where usuario = ${ANA})::int as planes,
           (select count(*) from banco.revisores where usuario = ${ANA})::int as revisores,
           (select count(*) from banco.produccion_con_compra_de_prueba where usuario = ${ANA})::int as lista,
           (select count(*) from banco.uso where clave = ${`usuario:${ANA}`})::int as uso`;
  return r;
};
const borrados = () => pedidosA(`/auth/v1/admin/users/${ANA}`).filter((p) => p.metodo === "DELETE");

Deno.test("borrar la cuenta: se revoca Iniciar sesión con Apple, se quitan sus bancos en Plaid y se borra todo lo suyo", async () => {
  await limpiar();
  await cuentaCompleta();
  respuestas.set("/auth/token", () => ({ access_token: "a", refresh_token: "refresco-de-ana", id_token: idTokenDeApple("apple-ana") }));
  await conEntorno(await llavesDeIniciarSesion(), async () => {
    const [estado, r] = await contesta(peticionConSesion({ accion: "borrar-cuenta", apple_codigo: "codigo-de-apple" }, await sesion(ANA)));
    assertEquals([estado, r], [200, { ok: true, apple: true }]);
  });
  const [token] = pedidosA("/auth/token");
  assertEquals([token.cuerpo.code, token.cuerpo.client_id, token.cuerpo.grant_type], ["codigo-de-apple", "com.chirogra.app", "authorization_code"]);
  const secreto = decodeJwt(String(token.cuerpo.client_secret));
  assertEquals([secreto.iss, secreto.sub, secreto.aud], ["4N9XEU7F4P", "com.chirogra.app", "https://appleid.apple.com"]);
  assertEquals(decodeProtectedHeader(String(token.cuerpo.client_secret)).kid, "SIWA123456");
  const [revocado] = pedidosA("/auth/revoke");
  assertEquals([revocado.cuerpo.token, revocado.cuerpo.token_type_hint], ["refresco-de-ana", "refresh_token"]);
  // Los dos bancos, cada uno en su ambiente de Plaid; el de Beto no.
  assertEquals(pedidosA("/item/remove").map((p) => [new URL(p.url).host, p.cuerpo.access_token]).sort(), [
    ["production.plaid.com", "acc-Ribera"], ["sandbox.plaid.com", "acc-Platypus"],
  ]);
  assertEquals(await quedaDeAna(), { conexiones: 0, enlaces: 0, aparatos: 0, planes: 0, revisores: 0, lista: 0, uso: 0 });
  const [{ n }] = await sql`select count(*)::int as n from banco.conexiones where usuario = ${BETO}`;
  assertEquals(n, 1);
  // Lo contado por la compra se queda (los topes son del plan, no de la cuenta).
  assertEquals((await sql`select n from banco.uso where clave = 'compra:production:7000001'`)[0].n, 2);
  const [borrado] = borrados();
  assertEquals(borrado.cabeceras.get("apikey"), "servicio-de-prueba");
});

Deno.test("borrar la cuenta: si Apple falla, el código es de otro Apple ID o faltan las llaves, se borra igual sin revocar", async () => {
  const casos: [string, () => unknown, boolean][] = [
    ["Apple no acepta el código", () => respuesta(400, { error: "invalid_grant" }), true],
    ["el código es de otro Apple ID", () => ({ refresh_token: "r", id_token: idTokenDeApple("apple-otro") }), true],
    ["Apple no contesta", () => {
      throw new TypeError("sin conexión");
    }, true],
    ["sin las llaves de Iniciar sesión con Apple", () => ({}), false],
  ];
  for (const [cual, contestaApple, conLlaves] of casos) {
    await limpiar();
    await cuentaCompleta();
    respuestas.set("/auth/token", contestaApple);
    const entorno = conLlaves ? await llavesDeIniciarSesion() : { APPLE_SIGNIN_KEY: null, SUPABASE_SERVICE_ROLE_KEY: "servicio-de-prueba" };
    await conEntorno(entorno, async () => {
      const r = await contesta(peticionConSesion({ accion: "borrar-cuenta", apple_codigo: "codigo" }, await sesion(ANA)));
      assertEquals(r, [200, { ok: true, apple: false }], cual);
    });
    assertEquals(pedidosA("/auth/revoke").length, 0, cual);
    assertEquals(pedidosA("/auth/token").length, conLlaves ? 1 : 0, cual);
    assertEquals(borrados().length, 1, cual);
    assertEquals((await quedaDeAna()).conexiones, 0, cual);
  }
});

Deno.test("borrar la cuenta: si Plaid no quita un banco, no se borra el usuario (que nadie se quede pagando sin dueño)", async () => {
  await limpiar();
  await cuentaCompleta();
  respuestas.set("/item/remove", (c) => c.access_token === "acc-Ribera" ? respuesta(500, { error_code: "INTERNAL_SERVER_ERROR" }) : {});
  await conEntorno({ SUPABASE_SERVICE_ROLE_KEY: "servicio-de-prueba" }, async () => {
    assertEquals((await contesta(peticionConSesion({ accion: "borrar-cuenta" }, await sesion(ANA))))[0], 502);
  });
  assertEquals(borrados().length, 0);
  assert((await quedaDeAna()).conexiones >= 1);
  // Al volver a intentarlo, con Plaid bien, termina.
  respuestas.delete("/item/remove");
  await conEntorno({ SUPABASE_SERVICE_ROLE_KEY: "servicio-de-prueba" }, async () => {
    assertEquals(await contesta(peticionConSesion({ accion: "borrar-cuenta" }, await sesion(ANA))), [200, { ok: true, apple: false }]);
  });
  assertEquals(borrados().length, 1);
});

Deno.test("borrar la cuenta: si Auth no borra el usuario, 500; si ya no estaba, vale", async () => {
  await limpiar();
  await cuentaCompleta();
  respuestas.set(`/auth/v1/admin/users/${ANA}`, () => respuesta(500, { msg: "error" }));
  assertEquals(await contesta(peticionConSesion({ accion: "borrar-cuenta" }, await sesion(ANA))), [500, { error: "servidor" }]);
  respuestas.set(`/auth/v1/admin/users/${ANA}`, () => respuesta(404, { msg: "User not found" }));
  assertEquals(await contesta(peticionConSesion({ accion: "borrar-cuenta" }, await sesion(ANA))), [200, { ok: true, apple: false }]);
  // Con el secreto de las pruebas (sin sesión) no se borra ningún usuario de Auth.
  const antes = pedidos.length;
  assertEquals((await peticion({ accion: "borrar-cuenta" })).status, 200);
  assertEquals(pedidos.slice(antes).filter((p) => p.url.includes("/auth/v1/admin/")).length, 0);
});
