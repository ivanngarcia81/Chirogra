// Iniciar sesión con Apple: al borrar la cuenta hay que revocar el permiso que la persona le dio a Chirogra (lo exige
// Apple a las apps que usan Iniciar sesión con Apple y dejan borrar la cuenta; «Revoke tokens» de Sign in with Apple
// REST API). Justo antes de borrar, la app le pide a Apple un código de autorización nuevo (la persona lo confirma con
// Face ID o su contraseña) y lo manda en `borrar-cuenta`; aquí se cambia por un token y se revoca. **No se guarda ningún
// token de Apple**: el código es de un solo uso y caduca a los 5 minutos.
//
// Secretos: APPLE_SIGNIN_KEY (el .p8 de una llave con «Sign in with Apple» del portal de desarrollador, entero) y
// APPLE_SIGNIN_KEY_ID. Sin ellos la cuenta se borra igual, sin revocar, y queda en los registros.

import { importPKCS8, SignJWT } from "npm:jose@6.2.18";
import { BUNDLE_ID } from "../_shared/apple.ts";

/// El equipo de Apple de Chirogra (el mismo de las firmas de la app).
const EQUIPO = "4N9XEU7F4P";
const APPLE = "https://appleid.apple.com";

export function revocarEncendido(): boolean {
  return ["APPLE_SIGNIN_KEY", "APPLE_SIGNIN_KEY_ID"].every((n) => !!(Deno.env.get(n) ?? "").trim());
}

/// El `client_secret` de Apple: un JWT firmado con la llave de Iniciar sesión con Apple.
async function secretoDelCliente(): Promise<string> {
  const p8 = (Deno.env.get("APPLE_SIGNIN_KEY") ?? "").trim();
  const pem = p8.includes("BEGIN PRIVATE KEY") ? p8 : `-----BEGIN PRIVATE KEY-----\n${p8}\n-----END PRIVATE KEY-----`;
  const clave = await importPKCS8(pem, "ES256");
  return await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: (Deno.env.get("APPLE_SIGNIN_KEY_ID") ?? "").trim() })
    .setIssuer(EQUIPO)
    .setIssuedAt()
    .setExpirationTime("5m")
    .setAudience(APPLE)
    .setSubject(BUNDLE_ID)
    .sign(clave);
}

async function pedir(ruta: string, datos: Record<string, string>): Promise<Response> {
  return await fetch(`${APPLE}${ruta}`, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(datos),
    signal: AbortSignal.timeout(10_000),
  });
}

/// El usuario de Apple (`sub`) del `id_token` que devuelve Apple. Viene directo de Apple por HTTPS.
function usuarioDeApple(idToken: unknown): string {
  if (typeof idToken !== "string") return "";
  try {
    const parte = idToken.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
    const datos = JSON.parse(atob(parte.padEnd(Math.ceil(parte.length / 4) * 4, "=")));
    return typeof datos.sub === "string" ? datos.sub : "";
  } catch (_) {
    return "";
  }
}

/// Revoca el permiso de Iniciar sesión con Apple con el código de autorización que la persona acaba de dar. Devuelve
/// si quedó revocado. No lanza nunca: si Apple no contesta o el código no vale, la cuenta se borra igual (la persona
/// pidió borrarla) y queda en los registros.
/// `esperado`: el usuario de Apple de la cuenta que se borra. Si el código es de otro Apple ID (el del aparato no es el
/// de la cuenta), no se revoca: sería quitarle el permiso a otra cuenta.
export async function revocarApple(codigo: string, esperado?: string): Promise<boolean> {
  if (!revocarEncendido()) {
    console.error("apple sin llave de Iniciar sesión con Apple: no se revoca");
    return false;
  }
  try {
    const secreto = await secretoDelCliente();
    const r = await pedir("/auth/token", {
      client_id: BUNDLE_ID,
      client_secret: secreto,
      code: codigo,
      grant_type: "authorization_code",
    });
    const datos = await r.json().catch(() => ({})) as {
      refresh_token?: string;
      access_token?: string;
      id_token?: string;
      error?: string;
    };
    if (!r.ok) {
      console.error("apple token", r.status, datos.error ?? "");
      return false;
    }
    if (esperado && usuarioDeApple(datos.id_token) !== esperado) {
      console.error("apple el código es de otro Apple ID: no se revoca");
      return false;
    }
    const [token, tipo] = datos.refresh_token
      ? [datos.refresh_token, "refresh_token"]
      : [datos.access_token ?? "", "access_token"];
    if (!token) {
      console.error("apple token sin token");
      return false;
    }
    const v = await pedir("/auth/revoke", {
      client_id: BUNDLE_ID,
      client_secret: secreto,
      token,
      token_type_hint: tipo,
    });
    if (!v.ok) {
      console.error("apple revocar", v.status, await v.text().catch(() => ""));
      return false;
    }
    return true;
  } catch (e) {
    console.error("apple", String(e));
    return false;
  }
}

/// Solo pruebas: comprueba la llave con Apple sin revocar nada. Manda un código inventado: si Apple acepta la llave,
/// contesta `invalid_grant` (el código no vale); si no la acepta, `invalid_client` (llave, Key ID o App ID mal).
export async function comprobarLlave(): Promise<{ llave: "bien" | "falta" | "ilegible" | "rechazada"; apple?: string }> {
  if (!revocarEncendido()) return { llave: "falta" };
  let secreto: string;
  try {
    secreto = await secretoDelCliente();
  } catch (e) {
    console.error("apple comprobar llave", String(e));
    return { llave: "ilegible" };
  }
  try {
    const r = await pedir("/auth/token", {
      client_id: BUNDLE_ID,
      client_secret: secreto,
      code: "prueba-de-chirogra",
      grant_type: "authorization_code",
    });
    const datos = await r.json().catch(() => ({})) as { error?: string };
    const apple = datos.error ?? String(r.status);
    return { llave: apple === "invalid_grant" ? "bien" : "rechazada", apple };
  } catch (e) {
    return { llave: "rechazada", apple: String(e) };
  }
}
