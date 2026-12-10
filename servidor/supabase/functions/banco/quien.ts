// Quién llama a la función `banco` (docs/PLAN-1.5.md, «Quién puede»).
//
// - La sesión de Supabase Auth (Iniciar sesión con Apple) en `Authorization: Bearer …`. Se comprueba aquí con las
//   llaves públicas del proyecto (ES256), sin preguntar a Auth en cada llamada.
// - Para conectar, sincronizar y pedir saldos, además, la compra firmada vigente de un plan con banco (`compra`).
// - Las pruebas de la app Debug y de `curl` mandan `x-chirogra-prueba` con el secreto BANCO_PRUEBA: trabajan siempre en
//   SANDBOX, sin compra, con la persona de la sesión o, sin sesión, con un usuario fijo de pruebas.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@6.2.18";
import { type PlanDelBanco, planDelBanco } from "../_shared/apple.ts";
import { type Ambiente, Fallo } from "./plaid.ts";

const PROYECTO = "https://nybetiuxfzkbfoijssfo.supabase.co";
const LLAVES = createRemoteJWKSet(new URL(`${PROYECTO}/auth/v1/.well-known/jwks.json`));

/// El usuario de las pruebas sin sesión (no existe en `auth.users`).
export const USUARIO_DE_PRUEBA = "00000000-0000-4000-8000-00000000b0c0";
/// Tope de bancos en las pruebas.
const TOPE_DE_PRUEBA = 10;

export type Quien = {
  usuario: string;
  ambiente: Ambiente;
  prueba: boolean;
};

/// Comparación en tiempo constante para el secreto de las pruebas (y el código de la revisión de Apple).
export function iguales(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a), y = new TextEncoder().encode(b);
  if (x.length !== y.length) return false;
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

async function usuarioDeLaSesion(req: Request): Promise<string | null> {
  const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "").trim();
  if (!token) return null;
  try {
    const { payload } = await jwtVerify(token, LLAVES, { issuer: `${PROYECTO}/auth/v1`, audience: "authenticated" });
    if (payload.role !== "authenticated" || payload.is_anonymous === true || typeof payload.sub !== "string") return null;
    return payload.sub;
  } catch (_) {
    return null;
  }
}

export async function quienLlama(req: Request): Promise<Quien> {
  const sesion = await usuarioDeLaSesion(req);
  const prueba = req.headers.get("x-chirogra-prueba");
  const secreto = (Deno.env.get("BANCO_PRUEBA") ?? "").trim();
  if (prueba && secreto && iguales(prueba, secreto)) {
    return { usuario: sesion ?? USUARIO_DE_PRUEBA, ambiente: "sandbox", prueba: true };
  }
  if (!sesion) throw new Fallo("sin_sesion", "falta la sesión de Chirogra", 401);
  return { usuario: sesion, ambiente: "production", prueba: false };
}

/// El plan con banco de quien llama (`null` en las pruebas, que no lo necesitan) y cuántos bancos admite el plan (en la
/// prueba gratis, `topesDelPlan` de `index.ts` pone los de la prueba); lanza `sin_plan` si su compra no trae el banco.
export async function planDe(quien: Quien, compra: unknown): Promise<{ tope: number; plan: PlanDelBanco | null }> {
  if (quien.prueba) return { tope: TOPE_DE_PRUEBA, plan: null };
  const plan = await planDelBanco(compra);
  if (!plan) throw new Fallo("sin_plan", "hace falta el plan con banco vigente", 402);
  return { tope: plan.tope, plan };
}
