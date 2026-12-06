// Notificaciones push a los aparatos de una persona (APNs), canvas 1.5 página 5.5:
// - «Ribera Bank pide volver a entrar»: se ve (una vez al pedirlo; recordatorio a los 3 y a los 7 días).
// - «Hay movimientos nuevos»: silenciosa. Despierta la app, que trae lo nuevo y, si no está a la vista, avisa ella
//   misma «Llegaron 38 movimientos de Ribera Bank a «Por revisar»» (como mucho una al día por banco).
//
// Secretos: APNS_KEY (el .p8 de una llave APNs del portal de desarrollador, entero) y APNS_KEY_ID. Sin ellos no se
// manda nada (la app sigue igual, sin avisos fuera de ella).

import { importPKCS8, SignJWT } from "npm:jose@6.2.18";
import type postgres from "npm:postgres@3.4.9";

const EQUIPO = "4N9XEU7F4P";
const TEMA = "com.chirogra.app";

type Sql = ReturnType<typeof postgres>;

export function avisosEncendidos(): boolean {
  return !!(Deno.env.get("APNS_KEY") ?? "").trim() && !!(Deno.env.get("APNS_KEY_ID") ?? "").trim();
}

let firma: { jwt: string; hecha: number } | null = null;

/// El token de APNs (vale una hora; Apple pide no renovarlo más de una vez cada 20 minutos).
async function tokenAPNs(): Promise<string | null> {
  if (!avisosEncendidos()) return null;
  if (firma && Date.now() - firma.hecha < 40 * 60 * 1000) return firma.jwt;
  const p8 = (Deno.env.get("APNS_KEY") ?? "").trim();
  const pem = p8.includes("BEGIN PRIVATE KEY") ? p8 : `-----BEGIN PRIVATE KEY-----\n${p8}\n-----END PRIVATE KEY-----`;
  const clave = await importPKCS8(pem, "ES256");
  const jwt = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: (Deno.env.get("APNS_KEY_ID") ?? "").trim() })
    .setIssuer(EQUIPO)
    .setIssuedAt()
    .sign(clave);
  firma = { jwt, hecha: Date.now() };
  return jwt;
}

export type Aviso = {
  /// El texto que se ve; sin él, el aviso es silencioso (`content-available`).
  texto?: string;
  /// Lo que lee la app al tocarlo o al despertar (empresa, conexión…).
  datos: Record<string, string>;
  /// Un aviso nuevo del mismo grupo sustituye al anterior en el centro de notificaciones.
  grupo?: string;
};

/// Manda el aviso a todos los aparatos de la persona, cada uno en su idioma. Devuelve a cuántos llegó.
export async function avisar(sql: Sql, usuario: string, hacer: (idioma: "es" | "en") => Aviso): Promise<number> {
  const jwt = await tokenAPNs();
  if (!jwt) return 0;
  const aparatos = await sql`select * from banco.aparatos where usuario = ${usuario}`;
  let llegaron = 0;
  for (const a of aparatos) {
    const aviso = hacer(a.idioma === "en" ? "en" : "es");
    const silencioso = !aviso.texto;
    const cuerpo = silencioso
      ? { aps: { "content-available": 1 }, ...aviso.datos }
      : { aps: { alert: { body: aviso.texto }, sound: "default" }, ...aviso.datos };
    const servidor = a.apns === "sandbox" ? "api.sandbox.push.apple.com" : "api.push.apple.com";
    try {
      const r = await fetch(`https://${servidor}/3/device/${a.token}`, {
        method: "POST",
        headers: {
          authorization: `bearer ${jwt}`,
          "apns-topic": TEMA,
          "apns-push-type": silencioso ? "background" : "alert",
          "apns-priority": silencioso ? "5" : "10",
          ...(aviso.grupo ? { "apns-collapse-id": aviso.grupo.slice(0, 64) } : {}),
        },
        body: JSON.stringify(cuerpo),
      });
      if (r.ok) {
        llegaron++;
        continue;
      }
      const motivo = (await r.json().catch(() => ({}))).reason ?? "";
      // El aparato ya no existe para esta app (la borró, o el token es de otro entorno): se olvida.
      if (r.status === 410 || ["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered"].includes(motivo)) {
        await sql`delete from banco.aparatos where token = ${a.token}`;
      } else {
        console.error("apns", r.status, motivo);
      }
    } catch (e) {
      console.error("apns", String(e));
    }
  }
  return llegaron;
}

/// «Ribera Bank pide volver a entrar. Hasta entonces no llegan movimientos nuevos.»
// deno-lint-ignore no-explicit-any
export function avisoPideEntrar(c: Record<string, any>) {
  return (idioma: "es" | "en"): Aviso => {
    const banco = String(c.institucion || (idioma === "en" ? "Your bank" : "Tu banco"));
    return {
      texto: idioma === "en"
        ? `${banco} needs you to sign in again. Until then, no new transactions will arrive.`
        : `${banco} pide volver a entrar. Hasta entonces no llegan movimientos nuevos.`,
      datos: { chirogra: "banco-entrar", conexion: String(c.id), empresa: String(c.empresa ?? "") },
      grupo: `entrar-${c.id}`,
    };
  };
}

/// Silencioso: hay movimientos nuevos en esta conexión; la app los trae y avisa ella si hace falta.
// deno-lint-ignore no-explicit-any
export function avisoMovimientos(c: Record<string, any>) {
  return (_: "es" | "en"): Aviso => ({
    datos: { chirogra: "banco-movimientos", conexion: String(c.id), empresa: String(c.empresa ?? "") },
  });
}
