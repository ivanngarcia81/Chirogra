// Llamadas a Plaid (adaptado de la función `banco` de Tamio, que ya está en producción).
//
// Dos juegos de llaves a la vez (lección de Tamio, que solo tenía uno y perdió las pruebas de sandbox al pasar a
// producción): cada conexión recuerda su ambiente y se llama con el secreto de ese ambiente.
//
// Secretos: PLAID_CLIENT_ID, PLAID_SECRET_PRODUCTION y PLAID_SECRET_SANDBOX (equipo «Chirogra» del panel de Plaid).
// PLAID_REDIRECT_URI (opcional): la vuelta de los bancos con OAuth en el iPhone y el iPad.

export type Ambiente = "sandbox" | "production";

/// Un error con un `codigo` estable: la app es bilingüe y traduce por el código.
export class Fallo extends Error {
  constructor(public codigo: string, mensaje: string, public estado = 400) {
    super(mensaje);
  }
}

/// Un error que contestó Plaid; `codigoPlaid` es el suyo (ITEM_LOGIN_REQUIRED…).
export class FalloPlaid extends Fallo {
  constructor(public codigoPlaid: string, mensaje: string, public solicitud: string) {
    super("plaid", mensaje, 502);
  }
}

/// Los errores de Plaid que se arreglan volviendo a entrar al banco (modo actualizar de Link).
export const PIDEN_ENTRAR = new Set(["ITEM_LOGIN_REQUIRED", "PENDING_EXPIRATION", "PENDING_DISCONNECT"]);

export function plaidEncendido(ambiente: Ambiente): boolean {
  return !!secreto(ambiente) && !!(Deno.env.get("PLAID_CLIENT_ID") ?? "").trim();
}

function secreto(ambiente: Ambiente): string {
  return (Deno.env.get(ambiente === "production" ? "PLAID_SECRET_PRODUCTION" : "PLAID_SECRET_SANDBOX") ?? "").trim();
}

// deno-lint-ignore no-explicit-any
export async function plaid(ambiente: Ambiente, ruta: string, cuerpo: Record<string, unknown>): Promise<any> {
  const r = await pedirAPlaid(ambiente, ruta, cuerpo);
  const datos = await r.json().catch(() => ({}));
  if (!r.ok) throw falloDe(r, datos);
  return datos;
}

/// Como `plaid`, para `/statements/download`: Plaid contesta el PDF tal cual (o un error en JSON).
export async function plaidPDF(ambiente: Ambiente, ruta: string, cuerpo: Record<string, unknown>): Promise<Uint8Array> {
  const r = await pedirAPlaid(ambiente, ruta, cuerpo);
  if (!r.ok) throw falloDe(r, await r.json().catch(() => ({})));
  return new Uint8Array(await r.arrayBuffer());
}

async function pedirAPlaid(ambiente: Ambiente, ruta: string, cuerpo: Record<string, unknown>): Promise<Response> {
  const id = (Deno.env.get("PLAID_CLIENT_ID") ?? "").trim();
  const clave = secreto(ambiente);
  if (!id || !clave) throw new Fallo("banco_apagado", `faltan las llaves de Plaid (${ambiente})`, 503);

  const base = ambiente === "production" ? "https://production.plaid.com" : "https://sandbox.plaid.com";
  try {
    return await fetch(base + ruta, {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "PLAID-CLIENT-ID": id,
        "PLAID-SECRET": clave,
        "Plaid-Version": "2020-09-14",
      },
      body: JSON.stringify(cuerpo),
    });
  } catch (e) {
    throw new Fallo("plaid_sin_conexion", `no se pudo hablar con Plaid: ${e}`, 502);
  }
}

// deno-lint-ignore no-explicit-any
function falloDe(r: Response, datos: any): FalloPlaid {
  return new FalloPlaid(
    datos?.error_code ?? `HTTP_${r.status}`,
    datos?.error_message ?? `Plaid contestó ${r.status}`,
    datos?.request_id ?? "",
  );
}

/// Dólares de Plaid (positivo = sale de la cuenta) → centavos de Chirogra (debe − haber: positivo = entra en el banco,
/// y en la tarjeta negativo = compra). Vale igual para cuentas de banco y tarjetas.
export function centavos(montoPlaid: number): number {
  return -Math.round(montoPlaid * 100) || 0; // `|| 0` quita el -0
}

/// Centavos de un saldo, con el signo que le da Plaid (en la tarjeta, positivo = lo que se debe), o `null`.
export function centavosSaldo(saldo: number | null | undefined): number | null {
  return typeof saldo === "number" ? Math.round(saldo * 100) : null;
}

/// Las cuentas que sirven a un negocio pequeño: cheques, ahorro y tarjeta de crédito. Un banco trae también préstamos,
/// hipotecas, 401k…: se filtra en la ventana de Plaid (`account_filters`, solo al conectar) y otra vez al recibir.
export const CUENTAS_PERMITIDAS: Record<string, string[]> = {
  depository: ["checking", "savings"],
  credit: ["credit card"],
};

export function cuentaPermitida(tipo: unknown, subtipo: unknown): boolean {
  return CUENTAS_PERMITIDAS[String(tipo ?? "")]?.includes(String(subtipo ?? "")) ?? false;
}

/// Lo que la app necesita de una cuenta de Plaid.
// deno-lint-ignore no-explicit-any
export function cuentaParaLaApp(a: any) {
  return {
    id: String(a.account_id),
    nombre: String(a.name ?? ""),
    oficial: String(a.official_name ?? ""),
    mascara: String(a.mask ?? ""),
    tipo: String(a.type ?? ""),
    subtipo: String(a.subtype ?? ""),
    moneda: String(a.balances?.iso_currency_code ?? a.balances?.unofficial_currency_code ?? "USD"),
    saldo: centavosSaldo(a.balances?.current),
    disponible: centavosSaldo(a.balances?.available),
    limite: centavosSaldo(a.balances?.limit),
  };
}

/// Lo que la app necesita de un movimiento de Plaid (ya asentado). Desde el esquema 8 de la app, también el logo del
/// comercio y su categoría (`personal_finance_category.primary`: FOOD_AND_DRINK…); una app anterior no los lee.
// deno-lint-ignore no-explicit-any
export function movimientoParaLaApp(t: any) {
  return {
    id: String(t.transaction_id),
    cuenta: String(t.account_id),
    fecha: String(t.date),
    monto: centavos(Number(t.amount)),
    moneda: String(t.iso_currency_code ?? t.unofficial_currency_code ?? "USD"),
    nombre: String(t.name ?? ""),
    original: String(t.original_description ?? ""),
    comercio: String(t.merchant_name ?? ""),
    cheque: String(t.check_number ?? ""),
    logo: logoDelComercio(t),
    categoria: String(t.personal_finance_category?.primary ?? "").slice(0, 60),
  };
}

/// El logo del comercio (PNG de 100×100 en los servidores de Plaid): el del movimiento o, si no trae, el del primero de
/// los que participan (`counterparties`) que tenga. Solo direcciones https; vacío si no hay.
// deno-lint-ignore no-explicit-any
export function logoDelComercio(t: any): string {
  // deno-lint-ignore no-explicit-any
  const otros = Array.isArray(t.counterparties) ? t.counterparties.map((c: any) => c?.logo_url) : [];
  for (const url of [t.logo_url, ...otros]) {
    if (typeof url === "string" && url.startsWith("https://") && url.length <= 500) return url;
  }
  return "";
}

/// El nombre, el logo (PNG en base64, no de todos los bancos; sin él la app pone la inicial) y el color del banco.
export async function datosDelBanco(ambiente: Ambiente, institucion: string | null | undefined) {
  const vacio = { nombre: "", logo: "", color: "" };
  if (!institucion) return vacio;
  try {
    const r = await plaid(ambiente, "/institutions/get_by_id", {
      institution_id: institucion,
      country_codes: ["US"],
      options: { include_optional_metadata: true },
    });
    return {
      nombre: String(r.institution?.name ?? ""),
      logo: String(r.institution?.logo ?? ""),
      color: String(r.institution?.primary_color ?? ""),
    };
  } catch (_) {
    return vacio;
  }
}

/// Quita un Item en Plaid (deja de cobrarse). Si Plaid ya no lo tiene, se da por quitado.
export async function quitarItem(ambiente: Ambiente, accessToken: string): Promise<void> {
  try {
    await plaid(ambiente, "/item/remove", { access_token: accessToken });
  } catch (e) {
    if (e instanceof FalloPlaid && ["ITEM_NOT_FOUND", "INVALID_ACCESS_TOKEN"].includes(e.codigoPlaid)) return;
    throw e;
  }
}
