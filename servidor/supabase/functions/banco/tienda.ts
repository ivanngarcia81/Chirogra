// La App Store Server API: antes de desconectar los bancos de alguien por pasar 30 días sin plan con banco, se
// pregunta a Apple cómo está de verdad su suscripción (puede haberse renovado sin que la app lo mandara todavía).
//
// Secretos: APPSTORE_KEY (el .p8 de una llave «In-App Purchase» de App Store Connect, entero), APPSTORE_KEY_ID y
// APPSTORE_ISSUER_ID. Sin ellos el barrido no desconecta a nadie.

import { importPKCS8, SignJWT } from "npm:jose@6.2.18";
import { BUNDLE_ID, productoConBanco, verificarJWS } from "../_shared/apple.ts";

export function tiendaEncendida(): boolean {
  return ["APPSTORE_KEY", "APPSTORE_KEY_ID", "APPSTORE_ISSUER_ID"].every((n) => !!(Deno.env.get(n) ?? "").trim());
}

async function tokenTienda(): Promise<string> {
  const p8 = (Deno.env.get("APPSTORE_KEY") ?? "").trim();
  const pem = p8.includes("BEGIN PRIVATE KEY") ? p8 : `-----BEGIN PRIVATE KEY-----\n${p8}\n-----END PRIVATE KEY-----`;
  const clave = await importPKCS8(pem, "ES256");
  return await new SignJWT({ bid: BUNDLE_ID })
    .setProtectedHeader({ alg: "ES256", kid: (Deno.env.get("APPSTORE_KEY_ID") ?? "").trim(), typ: "JWT" })
    .setIssuer((Deno.env.get("APPSTORE_ISSUER_ID") ?? "").trim())
    .setIssuedAt()
    .setExpirationTime("20m")
    .setAudience("appstoreconnect-v1")
    .sign(clave);
}

export type EstadoDeLaSuscripcion = {
  /// Vigente, en reintento de cobro o en periodo de gracia (aún no se desconecta).
  vigente: boolean;
  /// El plan de la última transacción trae el banco.
  conBanco: boolean;
  /// El producto de la última transacción (al bajar de plan, el nuevo desde que se renueva).
  producto: string;
  /// Cuándo vence (o venció) la última transacción, en milisegundos.
  vence: number;
};

/// Cómo está la suscripción de esta transacción original, o `null` si Apple no contesta (entonces no se hace nada).
export async function estadoDeLaSuscripcion(original: string, tienda: string): Promise<EstadoDeLaSuscripcion | null> {
  if (!tiendaEncendida() || !/^\d+$/.test(original)) return null;
  const servidor = tienda === "sandbox" ? "api.storekit-sandbox.itunes.apple.com" : "api.storekit.itunes.apple.com";
  try {
    const r = await fetch(`https://${servidor}/inApps/v1/subscriptions/${original}`, {
      headers: { authorization: `Bearer ${await tokenTienda()}` },
    });
    if (!r.ok) {
      console.error("tienda", r.status, await r.text().catch(() => ""));
      return null;
    }
    const datos = await r.json();
    let mejor: EstadoDeLaSuscripcion | null = null;
    // deno-lint-ignore no-explicit-any
    for (const grupo of (datos.data ?? []) as any[]) {
      // deno-lint-ignore no-explicit-any
      for (const ultima of (grupo.lastTransactions ?? []) as any[]) {
        const t = await verificarJWS(String(ultima.signedTransactionInfo ?? ""));
        const vence = typeof t.expiresDate === "number" ? t.expiresDate : 0;
        // 1 vigente, 3 reintento de cobro, 4 periodo de gracia; 2 vencida, 5 revocada.
        const producto = String(t.productId);
        const estado = { vigente: [1, 3, 4].includes(Number(ultima.status)), conBanco: productoConBanco(producto), producto, vence };
        if (!mejor || estado.vence > mejor.vence) mejor = estado;
      }
    }
    return mejor;
  } catch (e) {
    console.error("tienda", String(e));
    return null;
  }
}
