# Datos v7: esquema 7.0.0 (versión 1.5)

Rama `version-1.5` (5-dic-2026). El banco con Plaid ([PLAN-1.5.md](PLAN-1.5.md)).

## Esquema 7 (`SchemaV7.swift`)

Añade tres modelos, sin relaciones y con valor por defecto u opcional en todo: **`BankConnection`**, **`BankFeed`** y
**`BankStatementDocument`**. La migración 6 → 7 es ligera. Los demás modelos son los del 6 sin cambios: el 6 queda
congelado en `FrozenSchemaTests.hashesV6Added` (los tres que añadió; el resto, los del 5).

`Account` no cambia (tiene relaciones: cambiarla arrastraría otras clases) y `BankTransaction` tampoco: los movimientos
de Plaid son `sourceRaw = plaid` con `externalID = transaction_id`; el comercio va en `payee` y la descripción del banco
en `memo`.

### `BankConnection`: un banco conectado (un Item de Plaid)

| Propiedad | Para qué |
|---|---|
| `serverID` | Id de la conexión en el servidor (`banco.conexiones.id`) |
| `environment` | `production` o `sandbox` (pruebas de la app Debug): no se mezclan |
| `ownerID` | La cuenta de Chirogra que lo conectó. Un aparato con otra cuenta no lo toca (el servidor no se lo enseña, pero no está desconectado) |
| `institutionName`, `logo`, `colorHex` | El banco, su logo PNG y su color (de Plaid; sin logo, la inicial) |
| `statusRaw` | `BankConnectionStatus`: `active`, `needsLogin` (volver a entrar), `disconnected` |
| `lastErrorCode` | Último error de Plaid (`ITEM_LOGIN_REQUIRED`…) |
| `historyRaw` | `BankHistoryStatus`: `fetching`, `initial` (30 días), `complete` |
| `lastSyncAt`, `connectedAt` | Fechas |

### `BankFeed`: una cuenta del banco y adónde van sus movimientos

| Propiedad | Para qué |
|---|---|
| `connectionID` | `BankConnection.id` |
| `plaidAccountID`, `name`, `officialName`, `mask`, `plaidType`, `plaidSubtype`, `currency` | Lo que da Plaid (solo cheques, ahorro y tarjeta) |
| `accountID` | Cuenta de los libros (banco o tarjeta); `nil` = no se trae. Una cuenta de los libros recibe de una sola del banco |
| `importFrom` | Primer día que se trae: lo anterior ya está en los libros |
| `currentBalance`, `availableBalance`, `creditLimit`, `balanceAt` | Último saldo del banco, en centavos con el signo de Plaid (en la tarjeta, positivo = lo que se debe) |

### `BankStatementDocument`: el PDF de un extracto (segunda parte de la 1.5)

`accountID`, `feedID`, `plaidStatementID`, `periodStart`, `periodEnd`, `filename` y `data` (`.externalStorage`).

## Servicios (`Bookkeeper+BankFeeds.swift`)

- `addBankConnection(_:environment:ownerID:)`: guarda el banco recién conectado y sus cuentas, sin atar, con
  «Traer desde» = 1 de enero. Si ya estaba (llegó por iCloud), lo pone al día.
- `suggestedLedgerAccount(for:)`: cuenta de los libros del mismo tipo con los mismos últimos dígitos o el mismo nombre,
  que no reciba ya de otra. `suggestedImportStart(for:)`: el día siguiente al último movimiento importado a mano de esa
  cuenta, o el 1 de enero.
- `setBankFeed(_:account:importFrom:)`, `createLedgerAccount(for:)` («Chase Checking», banco o tarjeta, con sus 4 dígitos).
- `applyPlaidSync(_:to:)`: saldos, altas por el mismo camino que un extracto (`importStatementLines`, fuente `.plaid`: sin
  repetir y con las reglas), lo anterior a «Traer desde» y lo de cuentas sin atar se salta; corregidos y quitados por el
  banco solo si siguen por revisar.
- `updateBankConnection(_:from:)`, `markBankConnection`, `disconnectBankConnection` (lo traído se queda).
- `removeDuplicatePlaidTransactions()`: si dos aparatos trajeron lo mismo a la vez, se queda el revisado o el más antiguo.

Todo pasa por la bitácora (`BankConnection`, `BankFeed`), la copia de seguridad (`scripts/gen-backup.py`, 45 modelos) y
«Borrar todo». Pruebas en `PlaidSyncTests`, `FrozenSchemaTests`, `CloudKitSchemaTests` y `MigrationTests`.

## Antes de subir el primer build con el esquema 7

1. En el Mac con iCloud: `-qa.esquemaCloudKit 1` y que el usuario haga «Deploy Schema Changes…» a Producción.
2. Probar en Producción en sus aparatos que un banco conectado (y sus cuentas) sincroniza entre aparatos.
3. Las copias de la 1.5 llevan esquema 7.0.0: la 1.4 no las restaura (avisa de que son de una versión más nueva).
