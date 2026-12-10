// Quién puede llamar a la función `banco` (revisión externa del 10-dic, 3.ª captura: «pruebas de autenticación»): la
// sesión de Supabase Auth, el secreto de las pruebas, el del barrido, el código de la revisión de Apple y lo que llega
// mal formado. Arnés en `base.ts`.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { generateKeyPair } from "npm:jose@6.2.18";
import { conEntorno } from "./apple.ts";
import { contesta, limpiar, manejador, pedidos, pedidosA, peticion, peticionConSesion, PROYECTO, sesion, sql } from "./base.ts";

const ANA = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const BETO = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
/// El usuario de las pruebas sin sesión (`quien.ts`).
const PRUEBA = "00000000-0000-4000-8000-00000000b0c0";

/// Un banco conectado de `usuario` en `ambiente`, con su llave en el Vault.
async function banco(usuario: string, ambiente: "sandbox" | "production", nombre: string): Promise<string> {
  const [s] = await sql`select vault.create_secret(${`acc-${nombre}`}, ${`plaid-${nombre}`}) as id`;
  const [c] = await sql`
    insert into banco.conexiones (usuario, ambiente, item_id, llave, institucion)
    values (${usuario}, ${ambiente}, ${`item-${nombre}`}, ${s.id}, ${nombre}) returning id`;
  return c.id;
}

const ids = (r: Record<string, unknown>) => (r.conexiones as { id: string }[]).map((c) => c.id);

Deno.test("sesión: sin sesión ni secreto de pruebas, 401 `sin_sesion` y no se mira nada", async () => {
  await limpiar();
  await banco(ANA, "production", "Ribera");
  assertEquals(await contesta(peticionConSesion({ accion: "conexiones" }, null)), [401, { error: "sin_sesion" }]);
  assertEquals(pedidos.length, 0);
});

Deno.test("sesión: con la de Auth ve sus bancos de verdad, no los de prueba ni los de otra cuenta", async () => {
  await limpiar();
  const suyo = await banco(ANA, "production", "Ribera");
  await banco(ANA, "sandbox", "Platypus");
  await banco(BETO, "production", "Otro");
  const [estado, r] = await contesta(peticionConSesion({ accion: "conexiones" }, await sesion(ANA)));
  assertEquals(estado, 200);
  assertEquals(ids(r), [suyo]);
});

Deno.test("sesión: caducada, de otro proyecto, de otra audiencia, anónima, sin rol o mal firmada no entra", async () => {
  await limpiar();
  await banco(ANA, "production", "Ribera");
  const otra = await generateKeyPair("ES256");
  const b64 = (o: unknown) => btoa(JSON.stringify(o)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  const sinFirma = `${b64({ alg: "none", typ: "JWT" })}.${
    b64({ sub: ANA, role: "authenticated", aud: "authenticated", iss: `${PROYECTO}/auth/v1`, exp: Date.now() / 1000 + 3600 })
  }.`;
  const malas: [string, string][] = [
    ["caducada", await sesion(ANA, { caduca: Math.floor(Date.now() / 1000) - 60 })],
    ["de otro proyecto", await sesion(ANA, { emisor: "https://otro.supabase.co/auth/v1" })],
    ["de otra audiencia", await sesion(ANA, { audiencia: "anon" })],
    ["anónima", await sesion(ANA, { anonimo: true })],
    ["con el rol anon", await sesion(ANA, { rol: "anon" })],
    ["con el rol service_role", await sesion(ANA, { rol: "service_role" })],
    ["firmada con otra llave (mismo kid)", await sesion(ANA, {}, otra.privateKey)],
    ["firmada con otra llave (otro kid)", await sesion(ANA, { kid: "otra" }, otra.privateKey)],
    ["sin firma (alg none)", sinFirma],
    ["basura", "no-es-un-token"],
  ];
  for (const [cual, token] of malas) {
    assertEquals(await contesta(peticionConSesion({ accion: "conexiones" }, token)), [401, { error: "sin_sesion" }], cual);
  }
});

Deno.test("sesión: el secreto de las pruebas va siempre al sandbox; uno equivocado no vale", async () => {
  await limpiar();
  await banco(ANA, "production", "Ribera");
  const deAna = await banco(ANA, "sandbox", "Platypus");
  const deLasPruebas = await banco(PRUEBA, "sandbox", "Pruebas");
  const otro = await manejador(new Request("http://localhost/banco", {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-chirogra-prueba": "otro-secreto" },
    body: JSON.stringify({ accion: "conexiones" }),
  }));
  assertEquals(otro.status, 401);
  // Con el secreto y sin sesión: el usuario fijo de las pruebas. Con el secreto y una sesión: esa persona, en sandbox.
  assertEquals(ids((await contesta(peticion({ accion: "conexiones" })))[1]), [deLasPruebas]);
  const conSesion = await manejador(new Request("http://localhost/banco", {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-chirogra-prueba": "secreto-de-las-pruebas-del-servidor",
      Authorization: `Bearer ${await sesion(ANA)}` },
    body: JSON.stringify({ accion: "conexiones" }),
  }));
  assertEquals(ids(await conSesion.json()), [deAna]);
});

Deno.test("sesión: con otra cuenta no se toca la conexión de nadie", async () => {
  await limpiar();
  const deBeto = await banco(BETO, "production", "Otro");
  const ana = await sesion(ANA);
  assertEquals(await contesta(peticionConSesion({ accion: "desconectar", conexion: deBeto }, ana)), [200, { ok: true }]);
  assertEquals(await contesta(peticionConSesion({ accion: "cuentas-vistas", conexion: deBeto }, ana)), [404, { error: "no_existe" }]);
  assertEquals(
    await contesta(peticionConSesion({ accion: "confirmar", conexion: deBeto, turno: crypto.randomUUID() }, ana)),
    [409, { error: "turno_vencido" }],
  );
  // Tampoco con el secreto de las pruebas (otro usuario y otro ambiente).
  assertEquals((await contesta(peticion({ accion: "desconectar", conexion: deBeto })))[0], 200);
  assertEquals(pedidosA("/item/remove").length, 0);
  const [{ n }] = await sql`select count(*)::int as n from banco.conexiones where id = ${deBeto}`;
  assertEquals(n, 1);
});

Deno.test("sesión: las acciones de las pruebas no valen con una sesión de verdad", async () => {
  await limpiar();
  const ana = await sesion(ANA);
  for (const accion of ["conectar-prueba", "prueba-aviso", "prueba-apple"]) {
    assertEquals(await contesta(peticionConSesion({ accion }, ana)), [403, { error: "solo_pruebas" }], accion);
  }
  assertEquals(pedidos.length, 0);
});

Deno.test("sesión: sin plan con banco no se abre Plaid, no se conecta, no se sincroniza ni se piden extractos", async () => {
  await limpiar();
  const suyo = await banco(ANA, "production", "Ribera");
  const ana = await sesion(ANA);
  const acciones = [
    { accion: "enlace", idioma: "es" },
    { accion: "conectar", link_token: "link-x", public_token: "public-x" },
    { accion: "sincronizar", conexion: suyo },
    { accion: "reiniciar", conexion: suyo },
    { accion: "extracto", conexion: suyo, cuenta: "c1", fecha: "2026-11-30", pedir: true },
    { accion: "sincronizar", conexion: suyo, compra: "no-es-una-compra" },
  ];
  for (const cuerpo of acciones) {
    assertEquals(await contesta(peticionConSesion(cuerpo, ana)), [402, { error: "sin_plan" }], JSON.stringify(cuerpo));
  }
  assertEquals(pedidos.length, 0);
});

Deno.test("barrido: sin su secreto, con otro o con el de las pruebas, 401; con el suyo, 200", async () => {
  await limpiar();
  assertEquals((await peticion({}, "/banco/barrido")).status, 401);
  assertEquals((await peticion({}, "/banco/barrido", { "x-chirogra-barrido": "otro" })).status, 401);
  const [s] = await sql`select decrypted_secret from vault.decrypted_secrets where name = 'banco_barrido'`;
  assert(s.decrypted_secret.length >= 32, "el secreto del barrido es largo");
  assertEquals((await peticion({}, "/banco/barrido", { "x-chirogra-barrido": s.decrypted_secret.slice(0, -1) })).status, 401);
  assertEquals((await peticion({}, "/banco/barrido", { "x-chirogra-barrido": s.decrypted_secret })).status, 200);
});

Deno.test("entradas: otro método, un cuerpo enorme, JSON roto, una lista o una acción desconocida", async () => {
  await limpiar();
  const crudo = (cuerpo: string, metodo = "POST") =>
    manejador(new Request("http://localhost/banco", {
      method: metodo,
      headers: { "Content-Type": "application/json", "x-chirogra-prueba": "secreto-de-las-pruebas-del-servidor" },
      body: metodo === "GET" ? undefined : cuerpo,
    }));
  assertEquals(await contesta(crudo("", "GET")), [405, { error: "metodo" }]);
  assertEquals(await contesta(crudo(JSON.stringify({ accion: "conexiones", relleno: "x".repeat(20_001) }))), [413, { error: "demasiado_largo" }]);
  assertEquals(await contesta(crudo("{")), [400, { error: "peticion" }]);
  assertEquals(await contesta(crudo("[1]")), [400, { error: "peticion" }]);
  assertEquals(await contesta(crudo("null")), [400, { error: "peticion" }]);
  assertEquals(await contesta(crudo(JSON.stringify({ accion: "borrar-todo" }))), [400, { error: "accion" }]);
  assertEquals(await contesta(crudo(JSON.stringify({ accion: "desconectar", conexion: "no-es-un-uuid" }))), [400, { error: "peticion" }]);
});

Deno.test("revisión de Apple: solo el código bueno pasa la cuenta a los bancos de prueba, y sin bancos de verdad", async () => {
  await limpiar();
  const ana = await sesion(ANA);
  const deAna = await banco(ANA, "sandbox", "Platypus");
  // Sin el código puesto en el servidor no vale ninguno.
  await conEntorno({ REVISION_CODIGO: null }, async () => {
    assertEquals(await contesta(peticionConSesion({ accion: "revision", codigo: "" }, ana)), [403, { error: "codigo" }]);
  });
  await conEntorno({ REVISION_CODIGO: "codigo-de-las-pruebas" }, async () => {
    assertEquals(await contesta(peticionConSesion({ accion: "revision", codigo: "otro" }, ana)), [403, { error: "codigo" }]);
    assertEquals(await contesta(peticionConSesion({ accion: "revision", codigo: "" }, ana)), [403, { error: "codigo" }]);
    assertEquals(ids((await contesta(peticionConSesion({ accion: "conexiones" }, ana)))[1]), []);
    // Sin distinguir mayúsculas: el revisor lo copia de las notas.
    assertEquals(await contesta(peticionConSesion({ accion: "revision", codigo: " CODIGO-DE-LAS-PRUEBAS " }, ana)), [200, { ok: true }]);
    assertEquals(ids((await contesta(peticionConSesion({ accion: "conexiones" }, ana)))[1]), [deAna]);
    // Con bancos de verdad conectados no se cambia (dejarían de verse y Plaid los seguiría cobrando).
    const beto = await sesion(BETO);
    await banco(BETO, "production", "Otro");
    assertEquals(await contesta(peticionConSesion({ accion: "revision", codigo: "codigo-de-las-pruebas" }, beto)), [409, { error: "con_bancos" }]);
    // Con el secreto de las pruebas no hace falta (ya es sandbox).
    assertEquals(await contesta(peticion({ accion: "revision", codigo: "codigo-de-las-pruebas" })), [403, { error: "solo_cuentas" }]);
  });
});
