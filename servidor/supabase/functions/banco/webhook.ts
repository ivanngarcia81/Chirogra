// Los avisos que manda Plaid (webhooks) a `/functions/v1/banco/webhook`, canvas 1.5 página 5:
// - ITEM · NEW_ACCOUNTS_AVAILABLE: el banco tiene una cuenta que aún no se compartió («Cuenta nueva» en Banca).
// - ITEM · ERROR (ITEM_LOGIN_REQUIRED), PENDING_EXPIRATION, PENDING_DISCONNECT: «pide volver a entrar», con aviso push.
// - ITEM · LOGIN_REPAIRED: se arregló (p. ej. desde otra app con Plaid).
// - TRANSACTIONS · SYNC_UPDATES_AVAILABLE: hay movimientos nuevos; aviso silencioso para que la app los traiga.
// - STATEMENTS · STATEMENTS_REFRESH_COMPLETE: Plaid terminó de sacar los extractos que se le pidieron (`extracto`).
//
// Cada webhook viene firmado por Plaid (`Plaid-Verification`, un JWT ES256 con el SHA-256 del cuerpo): se comprueba
// antes de hacer nada. Se contesta 200 siempre que la firma valga, para que Plaid no reintente.

import { decodeProtectedHeader, importJWK, jwtVerify } from "npm:jose@6.2.18";
import type postgres from "npm:postgres@3.4.9";
import { avisar, avisoMovimientos, avisoPideEntrar } from "./avisos.ts";
import { type Ambiente, PIDEN_ENTRAR, plaid } from "./plaid.ts";

type Sql = ReturnType<typeof postgres>;

const PROYECTO = "https://nybetiuxfzkbfoijssfo.supabase.co";
/// Adónde manda Plaid los avisos de los bancos conectados.
export const DIRECCION_WEBHOOK = `${PROYECTO}/functions/v1/banco/webhook`;
/// Entre dos avisos silenciosos de movimientos de la misma conexión (Plaid puede mandar varios seguidos).
const ENTRE_AVISOS_DE_MOVIMIENTOS_MIN = 60;

const llaves = new Map<string, CryptoKey | Uint8Array>();

const hex = (buffer: ArrayBuffer) => [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, "0")).join("");

function iguales(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

/// Comprueba la firma de Plaid del webhook (https://plaid.com/docs/api/webhooks/webhook-verification/).
export async function webhookAutentico(req: Request, crudo: string, ambiente: Ambiente): Promise<boolean> {
  const token = req.headers.get("plaid-verification") ?? "";
  if (!token) return false;
  try {
    const cabecera = decodeProtectedHeader(token);
    if (cabecera.alg !== "ES256" || typeof cabecera.kid !== "string") return false;
    let clave = llaves.get(cabecera.kid);
    if (!clave) {
      const r = await plaid(ambiente, "/webhook_verification_key/get", { key_id: cabecera.kid });
      if (!r.key || r.key.expired_at) return false;
      clave = await importJWK(r.key, "ES256");
      llaves.set(cabecera.kid, clave);
    }
    const { payload } = await jwtVerify(token, clave, { algorithms: ["ES256"], maxTokenAge: "5 min" });
    const huella = hex(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(crudo)));
    return typeof payload.request_body_sha256 === "string" && iguales(payload.request_body_sha256, huella);
  } catch (_) {
    return false;
  }
}

// deno-lint-ignore no-explicit-any
export async function recibirWebhook(sql: Sql, cuerpo: Record<string, any>) {
  const tipo = String(cuerpo.webhook_type ?? ""), codigo = String(cuerpo.webhook_code ?? "");
  const [c] = await sql`select * from banco.conexiones where item_id = ${String(cuerpo.item_id ?? "")}`;
  if (!c || c.estado === "desconectada") return;

  if (tipo === "STATEMENTS" && codigo === "STATEMENTS_REFRESH_COMPLETE") {
    const resultado = cuerpo.result === "SUCCESS" ? "SUCCESS" : "FAILURE";
    await sql`update banco.conexiones set extractos_resultado = ${resultado} where id = ${c.id}`;
    return;
  }

  if (tipo === "ITEM" && codigo === "NEW_ACCOUNTS_AVAILABLE") {
    await sql`update banco.conexiones set cuentas_nuevas = true where id = ${c.id}`;
    return;
  }

  const errorPlaid = String(cuerpo.error?.error_code ?? "");
  const pideEntrar = tipo === "ITEM" &&
    ((codigo === "ERROR" && PIDEN_ENTRAR.has(errorPlaid)) || codigo === "PENDING_EXPIRATION" || codigo === "PENDING_DISCONNECT");
  if (pideEntrar) {
    const nuevo = c.estado !== "pide_login";
    await sql`
      update banco.conexiones
         set estado = 'pide_login', error = ${errorPlaid || codigo},
             login_avisos = case when ${nuevo} then 1 else login_avisos end,
             login_avisado = case when ${nuevo} then now() else login_avisado end
       where id = ${c.id}`;
    if (nuevo) await avisar(sql, c.usuario, avisoPideEntrar(c));
    return;
  }

  if (tipo === "ITEM" && codigo === "LOGIN_REPAIRED") {
    await sql`update banco.conexiones set estado = 'activa', error = null, login_avisos = 0 where id = ${c.id}`;
    return;
  }

  if (tipo === "TRANSACTIONS" && codigo === "SYNC_UPDATES_AVAILABLE") {
    const [toca] = await sql`
      update banco.conexiones set movimientos_avisado = now()
       where id = ${c.id} and estado = 'activa'
         and (movimientos_avisado is null
              or movimientos_avisado < now() - make_interval(mins => ${ENTRE_AVISOS_DE_MOVIMIENTOS_MIN}))
      returning id`;
    if (toca) await avisar(sql, c.usuario, avisoMovimientos(c));
  }
}
