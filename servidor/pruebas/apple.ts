// Lo de Apple para las pruebas del servidor: compras firmadas como las de la App Store y llaves .p8 de mentira.
//
// - Las compras se firman con una cadena hecha aquí (raíz → intermedio → hoja, ES256), con las extensiones que Apple pone
//   en sus certificados. La función solo acepta la raíz de Apple, por su huella: sin más, estas compras NO valen (así
//   se prueba que una compra que no firmó Apple no da nada). Para probar lo que pasa con una compra buena,
//   `confiarEnLaRaizDePrueba()` hace que la huella de ESTA raíz salga como la de Apple: es la única trampa; la cadena,
//   las fechas, las extensiones y la firma se comprueban de verdad.
// - `llaveP8()`: una llave ES256 en PEM, como las que se bajan de App Store Connect (App Store, APNs, Iniciar sesión con
//   Apple), para que la función pueda firmar sus tokens.

import "npm:reflect-metadata@0.2.2";
import * as x509 from "npm:@peculiar/x509@3.1.0";
import { CompactSign } from "npm:jose@6.2.18";

x509.cryptoProvider.set(crypto);

const ALGORITMO = { name: "ECDSA", namedCurve: "P-256", hash: "SHA-256" };
const OID_HOJA = "1.2.840.113635.100.6.11.1";
const OID_INTERMEDIO = "1.2.840.113635.100.6.2.1";
const NULO = new Uint8Array([0x05, 0x00]);
/// La huella de «Apple Root CA - G3» (la misma que `_shared/apple.ts`).
const HUELLA_DE_APPLE = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179";
const DIA = 86_400_000;

const llaves = () => crypto.subtle.generateKey(ALGORITMO, true, ["sign", "verify"]) as Promise<CryptoKeyPair>;

type Cadena = { raiz: x509.X509Certificate; intermedio: x509.X509Certificate; hoja: x509.X509Certificate; firma: CryptoKey };

const ANTES = new Date(Date.now() - 400 * DIA), DESPUES = new Date(Date.now() + 400 * DIA);
const llavesRaiz = await llaves(), llavesIntermedio = await llaves();
const RAIZ = await x509.X509CertificateGenerator.createSelfSigned({
  serialNumber: "01", name: "CN=Raiz de prueba de Chirogra", notBefore: ANTES, notAfter: DESPUES,
  signingAlgorithm: ALGORITMO, keys: llavesRaiz, extensions: [new x509.BasicConstraintsExtension(true, 2, true)],
});
const INTERMEDIO = await x509.X509CertificateGenerator.create({
  serialNumber: "02", subject: "CN=Intermedio de prueba", issuer: RAIZ.subject, notBefore: ANTES, notAfter: DESPUES,
  signingAlgorithm: ALGORITMO, publicKey: llavesIntermedio.publicKey, signingKey: llavesRaiz.privateKey,
  extensions: [new x509.BasicConstraintsExtension(true, 0, true), new x509.Extension(OID_INTERMEDIO, false, NULO)],
});

/// La cadena raíz → intermedio → hoja, siempre con la misma raíz y el mismo intermedio. `cambios` hace una hoja mala:
/// sin la extensión de Apple, que venció hace tiempo, o firmada por otra llave que no es la del intermedio.
async function cadena(cambios: { sinExtension?: boolean; hojaVencida?: boolean; otroIntermedio?: boolean } = {}): Promise<Cadena> {
  const h = await llaves();
  const hoja = await x509.X509CertificateGenerator.create({
    serialNumber: "03", subject: "CN=Hoja de prueba", issuer: INTERMEDIO.subject,
    notBefore: ANTES, notAfter: cambios.hojaVencida ? new Date(Date.now() - 30 * DIA) : DESPUES,
    signingAlgorithm: ALGORITMO, publicKey: h.publicKey,
    signingKey: cambios.otroIntermedio ? (await llaves()).privateKey : llavesIntermedio.privateKey,
    extensions: cambios.sinExtension ? [] : [new x509.Extension(OID_HOJA, false, NULO)],
  });
  return { raiz: RAIZ, intermedio: INTERMEDIO, hoja, firma: h.privateKey };
}

const buena = await cadena();
const base64 = (bytes: ArrayBuffer) => btoa(String.fromCharCode(...new Uint8Array(bytes)));
const hex = (bytes: ArrayBuffer) => [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");

/// La huella de la raíz de las pruebas (para `verificarJWS(jws, huellaRaiz)`).
export const HUELLA_DE_PRUEBA = hex(await crypto.subtle.digest("SHA-256", buena.raiz.rawData));

/// Un JWS como los de StoreKit 2 con `contenido`. `cadena` cambia la cadena (ver arriba); `x5c`, cuántos certificados
/// lleva la cabecera.
export async function firmar(
  contenido: Record<string, unknown>,
  opciones: { cadena?: Parameters<typeof cadena>[0]; soloHoja?: boolean } = {},
): Promise<string> {
  const c = opciones.cadena ? await cadena(opciones.cadena) : buena;
  const x5c = [c.hoja, c.intermedio, c.raiz].map((cert) => base64(cert.rawData));
  return await new CompactSign(new TextEncoder().encode(JSON.stringify({ signedDate: Date.now(), ...contenido })))
    .setProtectedHeader({ alg: "ES256", x5c: opciones.soloHoja ? x5c.slice(0, 1) : x5c })
    .sign(c.firma);
}

/// Una transacción firmada de una suscripción de Chirogra: por omisión, «Chirogra + Bank» vigente 20 días más, de la
/// App Store de verdad. `cambios` cambia o añade campos (`expiresDate`, `revocationDate`, `environment`…).
export function compra(cambios: Record<string, unknown> = {}): Promise<string> {
  return firmar({
    bundleId: "com.chirogra.app",
    productId: "com.chirogra.app.banco.mensual",
    originalTransactionId: "7000001",
    transactionId: "7000009",
    expiresDate: Date.now() + 20 * DIA,
    environment: "Production",
    type: "Auto-Renewable Subscription",
    ...cambios,
  });
}

const digestDeVerdad = crypto.subtle.digest.bind(crypto.subtle);
const raizDePrueba = new Uint8Array(buena.raiz.rawData);
const deHex = (texto: string) => new Uint8Array(texto.match(/../g)!.map((b) => parseInt(b, 16)));
const iguales = (a: Uint8Array, b: Uint8Array) => a.length === b.length && a.every((x, i) => x === b[i]);

/// Con `true`, la huella de la raíz de las pruebas sale como la de Apple (solo esa: cualquier otra cosa se resume de
/// verdad). Con `false`, como antes.
export function confiarEnLaRaizDePrueba(si = true) {
  // deno-lint-ignore no-explicit-any
  (crypto.subtle as any).digest = !si ? digestDeVerdad : (algoritmo: AlgorithmIdentifier, datos: BufferSource) => {
    const nombre = typeof algoritmo === "string" ? algoritmo : algoritmo.name;
    const bytes = datos instanceof ArrayBuffer
      ? new Uint8Array(datos)
      : new Uint8Array(datos.buffer, datos.byteOffset, datos.byteLength);
    if (nombre.toUpperCase() === "SHA-256" && iguales(bytes, raizDePrueba)) {
      return Promise.resolve(deHex(HUELLA_DE_APPLE).buffer);
    }
    return digestDeVerdad(algoritmo, datos);
  };
}

/// Una llave ES256 en PEM (PKCS#8), como un .p8 de Apple.
export async function llaveP8(): Promise<string> {
  const par = await llaves();
  const der = await crypto.subtle.exportKey("pkcs8", par.privateKey);
  return `-----BEGIN PRIVATE KEY-----\n${base64(der)}\n-----END PRIVATE KEY-----`;
}

/// Pone estas variables de entorno mientras corre `hacer` y las deja como estaban.
export async function conEntorno<T>(variables: Record<string, string | null>, hacer: () => Promise<T>): Promise<T> {
  const antes = Object.fromEntries(Object.keys(variables).map((n) => [n, Deno.env.get(n) ?? null]));
  const poner = (v: Record<string, string | null>) => {
    for (const [n, valor] of Object.entries(v)) valor === null ? Deno.env.delete(n) : Deno.env.set(n, valor);
  };
  poner(variables);
  try {
    return await hacer();
  } finally {
    poner(antes);
  }
}

/// Un `id_token` de Apple sin firmar (la función solo lee su `sub`: le llega directo de Apple por HTTPS).
export function idTokenDeApple(sub: string): string {
  const parte = (o: unknown) => btoa(JSON.stringify(o)).replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  return `${parte({ alg: "RS256", kid: "apple" })}.${parte({ iss: "https://appleid.apple.com", sub })}.firma`;
}
