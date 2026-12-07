# Datos v8: esquema 8.0.0 (versión 1.5)

Rama `version-1.5` (6-dic-2026). Los logos de los comercios en los movimientos del banco (decisión del usuario del
6-dic: «Sí, en la 1.5»; encargo de diseño en [DISEÑO-1.5.md](DISEÑO-1.5.md), «Tercera entrega»).

## Esquema 8 (`SchemaV8.swift`)

`BankTransaction` gana dos propiedades de texto con valor por defecto (cadena vacía). La migración 7 → 8 es ligera.
Los demás modelos son los del 7 sin cambios: el 7 queda congelado en `FrozenSchemaTests.hashesV7Added` (los tres que
añadió; el resto, los del 6). `BankTransaction` no tiene relaciones, así que ningún otro modelo cambia de clase (como en
el 5, que también lo sustituyó).

| Propiedad | Para qué |
|---|---|
| `merchantLogoURL` | Dirección `https` del logo del comercio que da Plaid (PNG de 100×100 en sus servidores). Vacía si Plaid no reconoce el comercio |
| `merchantCategory` | Categoría de Plaid (`personal_finance_category.primary`: `FOOD_AND_DRINK`, `GENERAL_MERCHANDISE`, `TRANSPORTATION`, `TRANSFER_OUT`, `BANK_FEES`…), para el icono de los que no traen logo |

Los importados de un archivo (CSV u OFX) y los que llegaron antes del esquema 8 las tienen vacías.

## De dónde salen

- **Servidor** (`banco/plaid.ts`, `movimientoParaLaApp`): `logo` = `logo_url` del movimiento o, si no trae, el primero de
  sus `counterparties` que tenga (solo `https`); `categoria` = `personal_finance_category.primary`. Una app anterior no
  los lee.
- **App** (`PlaidTransaction` en `PlaidSync.swift`): `logoURL` y `category` son opcionales (el servidor de antes no los
  manda). `statementLine` solo deja pasar un logo `https` con host. `importStatementLines` los guarda al crear el
  movimiento y `applyPlaidSync` los pone al día en los corregidos que siguen por revisar.

Todo pasa por la copia de seguridad (`scripts/gen-backup.py`; una copia del 7 se restaura con los dos campos vacíos).
Pruebas en `PlaidSyncTests` («El logo y la categoría del comercio…»), `FrozenSchemaTests`, `CloudKitSchemaTests` y
`MigrationTests` («Un almacén del esquema 7 se migra al 8…»).

## La interfaz (7-dic)

Según el canvas del usuario, página «6 · Logos de los comercios»: `ChirograUI/Banking/MerchantLogo.swift` (placa con
el logo o el icono de la categoría, `MerchantGlyph`, `MerchantLogoStore`). Detalle en PLAN-1.5 «Dónde va (7-dic,
madrugada)».

## Los que llegaron antes (7-dic, «Rellenar los logos»; `0ba67da`, build 81)

Los movimientos de Plaid traídos antes del esquema 8 no tienen logo ni categoría. Al sincronizar (`syncAll`), si un banco
tiene alguno así (`plaidTransactionsLackingMerchantInfo`) y este aparato aún no lo hizo, se le vuelve a pedir todo el
historial (`reiniciar`, como «Volver a traer») en vez de solo lo nuevo. `importStatementLines` salta los que ya están,
pero a los de Plaid sin logo ni categoría les pone los que traen ahora, estén como estén (por revisar, registrados o
excluidos); nada más cambia. Una sola vez por banco y aparato (`banca.logosRellenados` en UserDefaults). El servidor no
cambia. Prueba: `PlaidSyncTests` «Lo traído antes del esquema 8…». Visto en una copia de «Chirogra Banco iPhone»: 171
movimientos de antes, todos con categoría y 145 con logo.

## Antes de subir el primer build con el esquema 8

1. ~~En el Mac con iCloud: `-qa.esquemaCloudKit 1` y que el usuario haga «Deploy Schema Changes…» a Producción.~~
   **Hecho el 7-dic** (creado en Development por mí, desplegado a Producción por él).
2. ~~Desplegar la función `banco` con el logo y la categoría (con permiso del usuario).~~ **Hecho el 7-dic** (v17).
3. Las copias llevan esquema 8.0.0: los builds 75 a 79 (esquema 7) no las restauran (avisan de que son de una versión
   más nueva).
