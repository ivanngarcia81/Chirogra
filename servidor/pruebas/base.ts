// Las pruebas del servidor (revisión externa del 10-dic, 3): la función `banco` tal cual, contra un Postgres con las
// migraciones del repo, sin Plaid, sin la App Store y sin APNs de verdad.
//
// - Postgres: `PRUEBAS_DB_URL` si lo hay (en GitHub Actions, un `postgres:17` de servicio, con conexiones a la vez de
//   verdad) o, si no, PGlite (Postgres en WebAssembly, sin instalar nada; una conexión cada vez). `deno test` carga
//   cada archivo de pruebas aparte (y este con él): cada uno tiene su base nueva. Con `PRUEBAS_DB_URL`, una base
//   `pruebas_…` nueva en ese servidor (hace falta poder crear bases; no se borra al acabar).
// - Lo de Supabase que un Postgres normal no tiene (`vault`, `pg_cron`, `pg_net`, `auth`, los roles) se simula aquí
//   (`PRELUDIO`); las migraciones se aplican en orden, saltando solo los `create extension` de `pg_cron` y `pg_net`.
// - `fetch` no sale a internet: cada prueba dice qué contestan Plaid, Apple o APNs (`respuestas`, por ruta; una respuesta
//   puede ser un `Response` con su estado, o lanzar para simular que no hay conexión) y se apunta qué se pidió
//   (`pedidos`).
// - La sesión de Supabase Auth (Iniciar sesión con Apple): las llaves públicas del proyecto (`/auth/v1/.well-known/
//   jwks.json`) son las de una llave de aquí, y `sesion()` firma un token como los de Auth.
// - `Deno.serve` no abre ningún puerto: se guarda el manejador (`manejador`) para llamarlo con un `Request`.
//
// Correrlas: `cd servidor && deno test -A pruebas/` (Deno 2). Ver `servidor/README.md`.

import postgres from "npm:postgres@3.4.9";
import { exportJWK, generateKeyPair, SignJWT } from "npm:jose@6.2.18";

const RAIZ = new URL("../supabase/", import.meta.url);

/// El secreto de las pruebas de la app Debug (`x-chirogra-prueba`), solo de aquí.
export const SECRETO_DE_PRUEBA = "secreto-de-las-pruebas-del-servidor";

const PRELUDIO = `
do $$ begin create role anon; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated; exception when duplicate_object then null; end $$;
do $$ begin create role service_role; exception when duplicate_object then null; end $$;

create schema if not exists extensions;
create or replace function extensions.gen_random_bytes(n int) returns bytea language sql as $f$
  select decode(string_agg(md5(random()::text), ''), 'hex') from generate_series(1, (n + 15) / 16)
$f$;

create schema if not exists auth;
create table if not exists auth.users (id uuid primary key);
create table if not exists auth.identities (user_id uuid, provider text, provider_id text);

create schema if not exists vault;
create table if not exists vault.secrets (
  id uuid primary key default gen_random_uuid(), name text unique, description text not null default '',
  secret text not null);
create or replace view vault.decrypted_secrets as select id, name, description, secret as decrypted_secret from vault.secrets;
create or replace function vault.create_secret(new_secret text, new_name text default null, new_description text default '')
  returns uuid language sql as $f$
  insert into vault.secrets (secret, name, description) values (new_secret, new_name, new_description) returning id
$f$;

create schema if not exists cron;
create or replace function cron.schedule(nombre text, cuando text, orden text) returns bigint language sql as $f$ select 1::bigint $f$;
create schema if not exists net;
`;

/// Las migraciones del repo, en orden, sin los `create extension` que solo hay en Supabase.
async function migraciones(): Promise<string[]> {
  const carpeta = new URL("migrations/", RAIZ);
  const nombres = [...Deno.readDirSync(carpeta)].map((e) => e.name).filter((n) => n.endsWith(".sql")).sort();
  return await Promise.all(nombres.map(async (n) => {
    const texto = await Deno.readTextFile(new URL(n, carpeta));
    return texto.replace(/^create extension if not exists (pg_net|pg_cron)\b.*$/gim, "-- (prueba) sin $1");
  }));
}

async function arrancarPostgres(): Promise<string> {
  const dada = Deno.env.get("PRUEBAS_DB_URL");
  if (dada) {
    const nombre = `pruebas_${crypto.randomUUID().replaceAll("-", "")}`;
    const admin = postgres(dada, { max: 1, onnotice: () => {} });
    await admin.unsafe(`create database ${nombre}`);
    await admin.end();
    const nueva = new URL(dada);
    nueva.pathname = `/${nombre}`;
    return nueva.toString();
  }
  const { PGlite } = await import("npm:@electric-sql/pglite@0.6.3");
  const { PGLiteSocketServer } = await import("npm:@electric-sql/pglite-socket@0.3.3");
  const db = await PGlite.create();
  const puerto = 54_000 + Math.floor(Math.random() * 1_000);
  await new PGLiteSocketServer({ db, port: puerto, host: "127.0.0.1", maxConnections: 10 }).start();
  return `postgres://postgres@127.0.0.1:${puerto}/postgres`;
}

// ── fetch ────────────────────────────────────────────────────────────────────────────────────────────────────────────

export type Pedido = { url: string; metodo: string; cabeceras: Headers; cuerpo: Record<string, unknown> };
/// Lo que se le pidió a fuera (Plaid, APNs, la App Store, Apple, Auth) desde la última `limpiar()`.
export const pedidos: Pedido[] = [];
/// Qué contesta cada ruta (`/item/remove`, `/auth/token`…): lo que devuelve va como JSON con 200, salvo un `Response`,
/// que va tal cual (con su estado). Si lanza, `fetch` falla como sin conexión. Sin respuesta, 200 con `{}`.
export const respuestas = new Map<string, (cuerpo: Record<string, unknown>, pedido: Pedido) => unknown>();
/// Lo que se pidió a las rutas que terminan así.
export const pedidosA = (fin: string) => pedidos.filter((p) => new URL(p.url).pathname.endsWith(fin));

/// Una respuesta con su estado, para `respuestas` (los errores de Plaid y de Apple).
export const respuesta = (estado: number, cuerpo: unknown = {}) =>
  new Response(JSON.stringify(cuerpo), { status: estado, headers: { "Content-Type": "application/json" } });

// La llave de Auth del proyecto simulado: sus llaves públicas se contestan siempre (también tras `limpiar()`).
const LLAVE_DE_AUTH = await generateKeyPair("ES256", { extractable: true });
const JWKS_DE_AUTH = { keys: [{ ...(await exportJWK(LLAVE_DE_AUTH.publicKey)), kid: "auth-de-prueba", alg: "ES256", use: "sig" }] };
export const PROYECTO = "https://nybetiuxfzkbfoijssfo.supabase.co";

globalThis.fetch = (async (entrada: string | URL | Request, init?: RequestInit) => {
  const url = entrada instanceof Request ? entrada.url : String(entrada);
  let cuerpo: Record<string, unknown> = {};
  if (init?.body instanceof URLSearchParams) cuerpo = Object.fromEntries(init.body);
  else {
    try {
      cuerpo = init?.body ? JSON.parse(String(init.body)) : {};
    } catch (_) { /* no era JSON */ }
  }
  const ruta = new URL(url).pathname;
  if (ruta === "/auth/v1/.well-known/jwks.json") return respuesta(200, JWKS_DE_AUTH);
  const pedido = { url, metodo: init?.method ?? "GET", cabeceras: new Headers(init?.headers), cuerpo };
  pedidos.push(pedido);
  const hacer = respuestas.get(ruta);
  const dada = hacer ? await hacer(cuerpo, pedido) : {};
  return dada instanceof Response ? dada : respuesta(200, dada);
}) as typeof fetch;

/// Un token de sesión de Supabase Auth para `usuario`, como los de Iniciar sesión con Apple. `cambios` cambia lo que
/// lleva (otro emisor, otra audiencia, anónimo, caducado…); `llave`, con qué se firma.
export async function sesion(
  usuario: string,
  cambios: { emisor?: string; audiencia?: string; rol?: string; anonimo?: boolean; caduca?: string | number; kid?: string } = {},
  llave: CryptoKey = LLAVE_DE_AUTH.privateKey,
): Promise<string> {
  return await new SignJWT({ role: cambios.rol ?? "authenticated", is_anonymous: cambios.anonimo ?? false })
    .setProtectedHeader({ alg: "ES256", kid: cambios.kid ?? "auth-de-prueba", typ: "JWT" })
    .setSubject(usuario)
    .setIssuer(cambios.emisor ?? `${PROYECTO}/auth/v1`)
    .setAudience(cambios.audiencia ?? "authenticated")
    .setIssuedAt()
    .setExpirationTime(cambios.caduca ?? "1h")
    .sign(llave);
}

// ── La función ───────────────────────────────────────────────────────────────────────────────────────────────────────

export let manejador: (req: Request) => Promise<Response> = () => Promise.reject(new Error("sin función"));
(Deno as unknown as { serve: unknown }).serve = (h: (req: Request) => Promise<Response>) => {
  manejador = h;
  return { finished: Promise.resolve(), shutdown: async () => {}, ref() {}, unref() {} };
};

const url = await arrancarPostgres();
/// Para preparar y mirar la base desde las pruebas.
export const sql = postgres(url, { max: 1, prepare: false, onnotice: () => {} });
await sql.unsafe(PRELUDIO).simple();
for (const migracion of await migraciones()) await sql.unsafe(migracion).simple();

Deno.env.set("SUPABASE_DB_URL", url);
Deno.env.set("BANCO_PRUEBA", SECRETO_DE_PRUEBA);
Deno.env.set("PLAID_CLIENT_ID", "cliente-de-prueba");
Deno.env.set("PLAID_SECRET_SANDBOX", "secreto-de-prueba");
Deno.env.set("PLAID_SECRET_PRODUCTION", "secreto-de-prueba");

/// La función `banco` (lo que exporta para las pruebas).
export const banco = await import("../supabase/functions/banco/index.ts");

/// Deja la base y lo pedido como al empezar (las migraciones se quedan).
export async function limpiar() {
  await sql`truncate banco.conexiones, banco.planes, banco.uso, banco.aparatos, banco.enlaces, banco.revisores,
    banco.produccion_con_compra_de_prueba, auth.identities`;
  await sql`delete from vault.secrets where name is distinct from 'banco_barrido'`;
  pedidos.length = 0;
  respuestas.clear();
}

/// Una petición a la función como la de la app Debug (sin sesión, con el secreto de las pruebas: sandbox).
export function peticion(cuerpo: Record<string, unknown>, ruta = "/banco", cabeceras: Record<string, string> = {}) {
  return manejador(new Request(`http://localhost${ruta}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "x-chirogra-prueba": SECRETO_DE_PRUEBA, ...cabeceras },
    body: JSON.stringify(cuerpo),
  }));
}

/// Una petición como la de la app publicada: con la sesión de `token` (o sin ninguna) y sin el secreto de las pruebas.
export function peticionConSesion(cuerpo: Record<string, unknown>, token: string | null, ruta = "/banco") {
  return manejador(new Request(`http://localhost${ruta}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: JSON.stringify(cuerpo),
  }));
}

/// El código y el cuerpo de una respuesta de la función.
export async function contesta(r: Response | Promise<Response>): Promise<[number, Record<string, unknown>]> {
  const hecha = await r;
  return [hecha.status, await hecha.json()];
}
