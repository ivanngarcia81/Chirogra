# Plan de la 1.5: el banco con Plaid (5-dic-2026)

Rama `version-1.5` (desde `version-1.4` en `a84976c`). Sustituye, para el banco, a [PLAN-2.0.md](PLAN-2.0.md) §1, §5 y
§6: lo que aquí cambia respecto a ese plan está marcado. Stripe, nómina y el contador dentro siguen en la 2.0.

## Dónde va (11-dic): «Traer desde» adelantado quita los «Por revisar» de antes (commit `3cd7760`, EMPUJADO en `version-1.5`; sin build)

Él sigue probando el 87 y hace las tareas de App Store Connect esta noche. Decidió dos cosas de «Esperan su decisión»:
- **Permiso del asistente:** se queda como está (`assistant.consent.2`: se vuelve a pedir a todos con el texto nuevo).
- **«Traer desde» adelantado (ofrecido el 8-dic):** «quítalo». Hecho en `setBankFeed`, así que vale en el iPhone, el
  iPad y el Mac (`BankFeedChoices` y la tabla del Mac pasan por ahí). Si la cuenta es la misma y la fecha nueva es
  posterior, `droppingBankLines` borra lo de este banco (Plaid, llegado desde que existe el `BankFeed`, como en
  `droppingOverlap`) que sigue por revisar antes de la fecha nueva, y también sus «Saltados por repetidos» de esos
  días. Lo revisado, lo excluido, lo de un archivo y lo de otro banco se quedan. Cambiar de cuenta o «No traer» no
  borra nada. Si la fecha vuelve atrás, la pantalla ya pedía otra vez el historial (`refetchRequests`) y lo quitado
  vuelve a entrar. Apunte en la bitácora (`dropBefore`, texto nuevo con su inglés en el catálogo). Sin aviso en la
  pantalla, porque eso sería diseño suyo; se puede añadir si lo pide.
- Pruebas: `TraerDesdeTests.swift` (4, en la suite «Banco con Plaid»). Las comprobé rompiendo el código: sin el
  borrado fallan dos, y sin el filtro de «este banco» falla la de otro banco. `scripts/verificar.sh` en verde.
- Recomendé dejarlo para la 1.5.1 y enviar esta noche el 87 que él está probando; dijo «Si, commitealo y empújalo».
  Entra antes, en un build 88, solo si al probar el 87 sale algo que obligue a hacerlo. `main` sigue en `e0c4c50`.

## Dónde va (10-dic, después 5): revisión externa, 3.ª captura: la 2 medida y las tres «Media» (5, 6, 7) HECHAS (commit `12fa363`, EMPUJADAS) y BUILD 87 SUBIDO iOS y Mac

Con su «Si», la 2 (la lentitud al registrar) y después las tres de prioridad media de «Lo que todavía corregiría»
(abajo). Solo app (nada del servidor ni de iCloud). Con su «Si»: commit `12fa363`, `version-1.5` y `main` empujadas.
Preguntó si hacía falta un build y pidió el 87: **BUILD 87 (1.5.0) SUBIDO a TestFlight, iOS y Mac** (`d7b9e2c`, desde
un clon limpio, solo el aviso de siempre del dSYM de LinkKit). **Es el 87 el que se envía**, no el 86; antes, que él
mire en TestFlight (iPad o Mac) que la bandeja cambia bien de filtro y de cuenta, lo único no probado a mano.
- **2. Lentitud al registrar:** medida, sin arreglar: es de SwiftData y pide un esquema 10 (detalle abajo, en el
  punto). Recomendado dejarla para la 2.0; espera su decisión.
- **5. La bandeja del banco del iPad y del Mac** (`BankInboxMasterList`, `BankInboxTablePage`): ya no leen todos los
  movimientos. Como el iPhone desde el 9-dic, la vista de dentro se crea con la consulta del filtro y la cuenta
  elegidos (`BankInboxChoice`, `BankInboxFilter.predicate`); los por revisar de la cuenta van en su propia consulta
  (son pocos) y los demás recuentos con `fetchCount`. Pruebas: `BankInboxQueryTests` (cada filtro y cuenta da los
  mismos movimientos en el mismo orden y los mismos recuentos que filtrar en memoria; la columna y la tabla se dibujan).
- **6. La campana de Inicio:** el diario se lee con sus líneas en una sola consulta (`postedEntries(withLines:)`,
  `relationshipKeyPathsForPrefetching`; antes, una por asiento): con 5.000 asientos en Debug, 0,85 → 0,39 s, y lo usan
  también los reportes, la base caja y el apartado. El aviso del pago al IRS mira primero si vence en 15 días y si no,
  no lee el diario (casi todo el año). La campana ya no lee todas las líneas para enterarse de los cambios: Inicio le
  pasa cuántas hay. Dibujar la campana: 390–510 → 32–94 ms; los avisos, 884 → 9 ms. Pruebas: `NoticeBellReadsTests`
  (cada día de 2026 el mismo aviso que el resumen de impuestos estimados; 0 lecturas del diario lejos del pago, 1 cerca).
- **7. Conversaciones largas del asistente:** la app quita las preguntas más antiguas con sus respuestas al pasar de
  59 mensajes o 150.000 bytes, hasta la mitad (`AssistantState.window`), siempre antes de una pregunta, y la primera que
  queda lleva una nota para Claude. El servidor no cambia (`MAX_MENSAJES` sigue en 60). Pruebas: `AssistantWindowTests`
  (20 preguntas con herramienta seguidas: ninguna petición pasa de 59 y todas se contestan).
- `RendimientoPantallasTests` («Resumen diario: una lectura del diario para la semana») comparaba tiempos (la semana
  contra una fecha) y, con la campana sin leer el diario lejos del pago al IRS, dejó de tener sentido: ahora cuenta
  lecturas (`DiaryReads`) en una semana 10 días antes del pago (1, antes 14) y lejos de él (0).
- Cada prueba nueva falla rompiendo a propósito lo que prueba. Queda la **8** (las bases `pruebas_…`, baja).

## Dónde va (10-dic, después 4): revisión externa, 3.ª captura: las dos de prioridad «Alta» (HECHAS, commit `e1befe9`, EMPUJADAS)

El usuario pidió empezar por las dos de prioridad alta de «Lo que todavía corregiría» (abajo, **3** y **4**). Solo son
pruebas: **no cambia nada de la app ni del servidor desplegado** (nada que desplegar ni build nuevo). Con su «Si»:
commit `e1befe9`, `version-1.5` y `main` empujadas.
- **4. Pruebas del servidor** (`servidor/pruebas/`, ver `servidor/README.md`): de 9 a 48. `sesion_test.ts` (la sesión
  de Auth en todas sus formas malas, el secreto de las pruebas, el del barrido, el código de la revisión, una cuenta no
  toca lo de otra, entradas mal formadas), `webhook_test.ts` (la firma de Plaid: sin firma, otra llave, otro cuerpo,
  vieja, HS256, llave vencida; cada aviso y los push; APNs 410/BadDeviceToken olvida el aparato), `plaid_test.ts`
  (sincronizar con ITEM_LOGIN_REQUIRED, otro error, sin conexión, sin llaves, MUTATION_DURING_PAGINATION; conectar
  que falla tras el canje; desconectar con ITEM_NOT_FOUND o con Plaid caído) y `apple_test.ts` (la cadena de la App
  Store entera, el plan con banco, TestFlight, la prueba gratis, el permiso del asistente, la App Store Server API del
  barrido caída o con cada estado, borrar la cuenta con Iniciar sesión con Apple bien, mal, de otro Apple ID o sin
  llaves, y que si Plaid no quita un banco no se borra el usuario). El arnés (`base.ts`) ahora simula Auth (sus llaves
  públicas y `sesion()`) y respuestas con error o sin conexión; `apple.ts` firma compras con una cadena propia
  (`confiarEnLaRaizDePrueba()` es la única trampa). Comprobado que fallan al romper a propósito la firma del webhook,
  las sesiones anónimas y las compras reembolsadas.
- **3. Migración con bases de las versiones publicadas** (`PublishedStoresTests`, corre en cada `swift test` y en
  GitHub): `Packages/ChirograKit/Tests/BasesPublicadas/` tiene la base de la **1.0.1 (15, esquema 3)**, la **1.3.0 (64,
  esquema 5)** y la **1.4.0 (74, esquema 6)**, las que llegaron a la tienda (1.1 y 1.2 solo fueron a TestFlight).
  Cada una la escribió el código de esa versión sacado de git (`scripts/bases-publicadas.sh` con
  `scripts/bases-publicadas/GenerarBasePublicada.swift`): sus datos de ejemplo, un recibo grande en el almacenamiento
  externo y un cierre de libros; su `manifiesto.json` es lo que esa versión contaba y sumaba. La prueba migra una copia
  y compara (cada modelo, el saldo de cada cuenta, cada factura, la empresa, el cierre, los bytes del recibo), mira que
  los libros sigan bien (empresa, balanzas en devengo y caja, saldos guardados, avisos, índices del 9) y que se pueda
  seguir (la factura siguiente, lo cerrado cerrado, reabrir). Todo inventado; el script no copia una base que lleve el
  nombre del usuario o del Mac. Comprobado que falla sin `adoptOrphans` en la etapa 3→4 y con un saldo cambiado.
  Para una versión nueva publicada: sumarla a `VERSIONES` del script y a `PublishedStoresTests.versions`.

## Dónde va (10-dic, después 3): revisión externa, 3.ª captura («Lo que todavía corregiría»): saltados por repetidos (BUILD 86 SUBIDO iOS+Mac)

La revisión, ya con el 85, listó 8 cosas. Se comprobaron todas: ninguna estaba hecha del todo. El usuario eligió
arreglar solo la **1** («Alta») antes de enviar; las otras 7 quedan para la 1.5.1 (abajo). Commits `ef42abd` (código) y
`c23c804` (build 86). **En App Store Connect, elegir el 86.**
- **1. Duplicados de Plaid al reconectar** (`droppingOverlap`): lo que coincidía en día e importe con lo que la cuenta
  ya tenía de otro banco o de un archivo se saltaba sin verse (un «Uber» de $5 del banco se perdía si el archivo tenía
  un «Starbucks» de $5 ese día y Starbucks no llegaba nunca). Exigir el nombre no se hizo: archivos y Plaid escriben
  los comercios distinto y saldrían repetidos. Ahora:
  - `BankFeedRules.overlapSkipped` da los apuntes de traslape de una conexión (por cuenta, desde que se conectó hasta
    que otra conexión toma la cuenta, sin repetir el mismo número de Plaid).
  - El detalle del banco (iPhone y iPad) tiene la fila **«Saltados por repetidos»** con el número, que abre la lista
    (`OverlapSkippedList`); en el Mac, la fila y el botón «Ver saltados por repetidos…» del inspector abren una hoja.
  - Cada uno se trae a «Por revisar» con `Bookkeeper.restoreOverlapSkipped`: entra como un movimiento más de Plaid
    (con sus reglas, en la bitácora `restoreOverlap`), se borran sus apuntes y, si el banco lo vuelve a mandar, no se
    repite (se deduplica por el número de Plaid). Si la cuenta está archivada, lo dice; si ya estaba, no hace nada.
  - Pruebas en `RevExternaPlaidTests` («Revisión externa (3)»): el caso Uber/Starbucks, por conexión y sin repetir, y
    que no toca un movimiento normal. 11 textos nuevos con su inglés (en el Mac, «haz clic en él» en vez de «tócalo»).
  - QA: `-qa.saltados 1` añade la muestra (un banco «First Platypus Bank» con Uber y Zelle saltados);
    `-qa.bancoSaltados 1` abre la lista (iPhone, iPad y la hoja del Mac) y `2` la pregunta. Visto en iPhone, iPad y Mac,
    en español e inglés.
  - En el Mac, el pie de sección de una `List` sale en una línea y cortado: la explicación va como fila.

**Quedan de esa revisión, para la 1.5.1** (la 3 y la 4, hechas y empujadas; la 5, la 6 y la 7, hechas: arriba):
- **2.** Lentitud al registrar (`Account.lines` se relee tras cada `save()`): pide cambiar el esquema con iCloud.
  Medido otra vez el 10-dic (después 4), sin cambiar nada: es de SwiftData, no de Chirogra. Con una lista inversa,
  la primera línea que se ata a una cuenta tras cada `save()` carga todas las de esa cuenta (en un paquete aparte, solo
  con dos modelos: 15 ms con 1.600 líneas y 62 ms con 6.400; el guardado, 4 y 15 ms) y las siguientes antes del
  próximo guardado cuestan 0,1 ms. Da igual en qué lado se declare la inversa o si la línea se inserta antes de atarla.
  Sin la lista, 0 ms. Lo masivo ya guarda por tandas (`inSaveBatches`: reglas y «Aceptar sugeridas»). Lo que queda:
  ~0,1 s por asiento suelto con cuentas de miles de líneas. Quitarlo pide un esquema 10 con `JournalLine.accountID`
  sin la relación (CloudKit no admite relaciones sin inversa), y mientras haya aparatos con la 1.5.0 hay que seguir
  escribiendo la relación (que es lo que cuesta). Recomendado: dejarlo para la 2.0, con un aviso de «actualiza la app».
- **3.** Migración con bases reales en GitHub: hoy se prueba con bases de cada esquema creadas por las pruebas; las
  reales (la de la 1.0 y la copia de su Mac) se probaron a mano y no pueden ir al repo, que es público.
- **4.** Pruebas del servidor de inicio de sesión, webhooks y fallos de Plaid y de Apple (hoy: arranque, tope y bajar
  de plan).
- **5.** `BankInboxMasterList` (iPad y Mac) lee todos los movimientos.
- **6.** La campana de Inicio, ~1,7 s por dibujo con un diario grande.
- **7.** `MAX_MENSAJES = 60` del asistente.
- **8.** Las bases `pruebas_…` que quedan con `PRUEBAS_DB_URL` en un Postgres que no se borra.

## Dónde va (10-dic, después): revisión externa, 2.ª captura («Lo que corregiría antes de publicar») (`banco` v21 y migración DESPLEGADOS, BUILD 85 SUBIDO iOS+Mac, `main` protegida)

La misma revisión, ya con el 84, pidió 7 cosas. Las 7 son ciertas y están hechas («Sí» a commit, despliegue, build 85,
empujar y proteger `main`): commits `4802004` (código), `ee4120a` (build 85) y `9cf8687` (en GitHub, `deno test` carga
cada archivo aparte y con un Postgres compartido el segundo reaplicaba las migraciones: ahora cada uno crea su base).
La migración `20261210120000_banco_bancos_de_mas` está aplicada y `banco` v21 desplegado tal cual el repo (contesta
`sin_sesion` sin sesión; en producción solo había una compra con banco, 1 banco y tope 10: nada marcado). El 85 subió
desde un clon limpio con `verificar.sh` en verde; en GitHub pasaron las 9 pruebas del servidor con Postgres 17,
también la de dos bancos a la vez (el candado). **En App Store Connect, elegir el 85.**
- **1. Traslape entre vueltas de Plaid** (`droppingOverlap`): lo ya saltado en vueltas anteriores compite por los sitios
  con lo que llega; si después llega el que de verdad estaba, el saltado por error vuelve a entrar como un movimiento
  más (con sus reglas) y se salta el nuevo. A igual parecido se queda lo ya saltado (sin nombres, como antes). Los
  apuntes nuevos guardan comercio, nota, cheque, logo y categoría para poder volver enteros. Pruebas en
  `RevExternaPlaidTests` («Revisión externa (2)»), que fallan con el código del 84.
- **4. Prueba de rendimiento que falló en GitHub** (`ReportsPerformanceTests`, en `version-1.5` con `7a00a80`; en `main`,
  el mismo commit pasó): comparaba tiempos con las pruebas en paralelo. Ahora cuenta las lecturas del diario
  (`DiaryReads`, un contador `@TaskLocal` en `postedEntries`, que fuera de una prueba no cuenta nada); comprobado que
  falla si `LedgerReading` vuelve a leer.
- **6. `ScreenSmokeTests` vuelve a correr** (también en `verificar.sh` y Actions): se caía al soltar el `ImageRenderer`
  con Facturas puesta (las filas de la `List` del Mac quitan sus `onAppear`/`onDisappear`, de `recorridoObjetivo`, fuera
  de una actualización). La prueba ahora desmonta la pantalla dentro de un dibujo; ninguna vista cambió.
- **7. README** al día (1.4 en la tienda, 1.5 en TestFlight, Plaid, asistente, `servidor/` y `sitio/`).
- **2. Bajar de plan con bancos de más** («hacer el 2, el 3 y el 5», como se propuso): migración
  `20261210120000_banco_bancos_de_mas` (`banco.conexiones.de_mas_desde`). `revisarDeMas` cuenta por compra (como
  `contarConexiones`) y con el tope del producto de `banco.planes`; marca los conectados más recientemente que pasan
  del tope y desmarca los que vuelven a caber (desconectó otros o subió de plan). El barrido avisa por push al marcarlos
  y a los 30 días los quita en Plaid con `error = 'TOPE_DEL_PLAN'`; también apunta el producto nuevo que da la App Store
  al renovar (`tienda.ts`). `conexiones` trae `de_mas` (`tope`, `conexiones`, `el`) y `quitadas_por_tope`, aparte de
  `desconectadas` (que las apps de antes leen como «30 días sin plan»). Con el plan vencido no se marca nada. La app:
  aviso `overLimit` en Banca («N bancos se desconectan el 9 ene», «Ver planes»), 4 textos nuevos con su inglés.
  **No mira** la prueba gratis (2 bancos): `banco.planes` no sabe si la compra es de prueba.
- **3. Pruebas del servidor** en `servidor/pruebas/` (Deno): la función `banco` tal cual, con `Deno.serve` y `fetch`
  simulados, contra un Postgres con las migraciones del repo y lo de Supabase simulado (Vault, pg_cron). 9 pruebas: el
  tope al conectar (dos a la vez), la prueba gratis, los bancos de más (marca, desmarca, 30 días, compra compartida,
  plan vencido) y el texto del push. En el Mac con PGlite; en Actions, trabajo `servidor` con `postgres:17` (solo ahí
  se prueba de verdad el candado). También `deno check` y `deno lint` (limpio).
- **5. `main` protegida** (se pone al empujar esto): obligatorios `cambios`, `verificar` y `servidor`, también para él
  como administrador; `interfaz` no (falla sola en el simulador de GitHub). El flujo corre en todo push (también solo de
  notas): `cambios` mira qué cambió y lo que no toca se salta (saltado cuenta como en verde). Para subir `main`, esperar
  al verde de `version-1.5` en ese commit.

## Dónde va (10-dic): revisión externa (`banco` v20 DESPLEGADO, BUILD 84 SUBIDO iOS+Mac)

El usuario pasó una revisión hecha por otra herramienta («Lo que todavía corregiría»). Se comprobó punto por punto
contra el código; la 1.5 seguía solo en TestFlight, así que con su «Sí» se arregló lo cierto antes de enviarla.
- **Traslape al reconectar** (app, `Bookkeeper+BankFeeds.swift`): si el banco trae más movimientos del mismo día e
  importe que los que ya estaban, no entran los que más palabras comparten con los de la otra fuente
  (`overlapWords`: nombre, comercio, descripción y número de cheque, sin mayúsculas, acentos ni números sueltos); a
  igual parecido, los primeros, como antes. Reproducido antes del arreglo: «Pago» y «Amazon» de $25 el mismo día
  dejaban fuera «Amazon» y repetían «Pago». Pruebas en `RevExternaPlaidTests.swift`. **Queda:** si los dos llegan en
  vueltas distintas de Plaid y el que faltaba llega primero, se sigue saltando ese (Plaid suele mandar juntos los del
  mismo día).
- **Tope de bancos conectados** (servidor `banco` v20): `conectarCon` vuelve a contar con `contarConexiones` dentro de
  una transacción con `pg_advisory_xact_lock` (`candadoDelTope`: la compra del plan o la cuenta) antes de guardar el
  banco nuevo; el segundo de dos que llegan a la vez recibe `tope` (o `limite_prueba`) y su Item se quita en Plaid.
  Probado con postgres.js contra PGlite (fuera del repo); desplegado con los 8 archivos del repo y comprobado sin
  sesión (401 `sin_sesion`, 401 `firma`, 405).
- **Esquema 9 con datos reales:** `MigrationTests` con `CHIROGRA_STORE` apuntando a la copia del Mac del usuario
  (esquema 7 del 6-dic: 1.357 movimientos del banco, 35 asientos, 6 empresas) migra al 9 y cuadra. La prueba ya acepta
  rutas con espacios («Application Support»).
- **Cierto, sin arreglar:** las pruebas del servidor no corren en GitHub Actions (siguen fuera del repo);
  `ScreenSmokeTests` se sigue saltando (SwiftUI: «no current update to enqueue action to»); README habla de la 1.3.
- Commits `276630b` (código) y `781dc0e` (build 84); `scripts/verificar.sh` en verde en el árbol y en el clon limpio;
  **build 84 SUBIDO** iOS y Mac (mismo aviso de LinkKit sin dSYM).

## Dónde va (9-dic, noche 2): cierre de la lista y los 8 arreglos de antes de la 1.5 (migración APLICADA, `banco` v19 y `asistente` v17 DESPLEGADOS, web PUBLICADA, BUILD 83 SUBIDO iOS+Mac)

El usuario pidió un último recorrido de su lista «para ya cerrar por completo» (el informe de cierre está en su
escritorio, **fuera del repo a propósito**) y luego «las 8 que no piden decisión». Lo hicieron cuatro grupos en copias
aparte (servidor `banco`, servidor `asistente`, app de Plaid, textos y web), cada uno con dos revisores y una
corrección, más un cruce final entre servidor, app y web; juntado en este árbol.
- **Topes de Plaid** (servidor; ver «Servidor `banco`» abajo): por la compra del plan y por la cuenta, en una ventana de
  31 días (`DIAS_DE_LOS_TOPES`, para que ningún mes natural tenga dos topes): 2 pedidos de extracto por banco, en total
  tantos como bancos del plan (`limite_mensual`), bancos nuevos el tope y la mitad; prueba gratis 2 bancos y 2 extractos
  (`limite_prueba`). La app los explica con «en el último mes».
- **Asistente** (servidor): reserva y comprobación del tope de gasto en un paso, con una reserva que cubre lo más que
  puede costar la vuelta; los bloques del asistente se miran por dentro (nada de `*_tool_result` ni `source`); 429 con
  `motivo: "vueltas"`. App: cualquier `motivo` es «uso máximo», «hasta 100 preguntas», sin «el día 1».
- **Permiso del asistente:** la hoja ya no dice «solo las cifras» (nombra nombres, facturas, notas y citas) y se vuelve
  a pedir con `assistant.consent.2`. Propuesto al usuario; si no lo quiere, volver a `assistant.consent`.
- **App, Plaid:** los apuntes `plaid.traslape` no salen en ninguna pantalla ni recuento (`BankTransaction.visible`) y no
  se devuelven a la bandeja; el Mac reconoce «ya conectado» antes de canjear (`BankLinkNext`); importar resuelve la
  empresa una vez (lineal); las reglas automáticas y «Aceptar sugeridas» guardan por tandas de 50
  (`Bookkeeper.inSaveBatches`, con vuelta uno a uno si algo falla) y `post` lee solo las cuentas del asiento.
- **Web y tienda (sin publicar):** privacidad es/en del 9-dic con lo que de verdad se envía y se guarda (13 meses del
  asistente, 40 días de los recuentos, 120 días del banco desconectado); guía con los topes; descripción de la 1.5 y App
  Privacy en APP-STORE.md.
- **Límite conocido:** el 403 `tope` cuenta los bancos de la misma compra conectados desde otra cuenta de Chirogra; la
  app dice «Ya tienes N bancos» y en «Gestionar bancos» solo se ven los de esta cuenta. Raro (Family Sharing en «No»).
- **Pide decisión del usuario:** bajar del plan de contadores a «+ Bank» conserva los 25 bancos (siguen funcionando y
  Plaid los cobra).
- **Hecho el 9-dic por la noche, con su permiso («Hacer del 1 al 5»):**
  - migración `20261209120000` aplicada: una cuenta en `banco.produccion_con_compra_de_prueba` (la que ya tenía un banco
    de verdad), `banco.uso` vacía, las dos tablas sin acceso para `anon` y `authenticated`;
  - `asistente` v17 y `banco` v19 desplegados con los archivos del repo (MCP de Supabase, `verify_jwt` false) y
    comprobados sin sesión ni compra (405, 400, 401 `sin_sesion`, 401 `firma`, 403 `suscripcion`; los bloques
    `*_tool_result` y `source` anidado, 400);
  - código en `5e27fb7` y número de build en `a6f8f28`; `version-1.5` = `main` empujadas, y `sitio.yml` publicó la
    privacidad (es/en, 9-dic) y la guía con los topes (comprobado en chirogra.com);
  - `scripts/verificar.sh` en verde con el 83; **build 83 SUBIDO** iOS y Mac desde un clon limpio de `a6f8f28`
    («Upload succeeded»). Avisos: LinkKit sin dSYM (el de siempre) y «Account credentials have expired» de la cuenta
    de Xcode (la subida pasó igual; si la próxima falla, volver a entrar en Xcode › Settings › Accounts).
- **Le toca a él en App Store Connect:** el precio de $29.99, la captura de «+ Bank», App Privacy de la 1.5 (Product
  Interaction vinculado) y la descripción de la 1.5.

## Dónde va (9-dic, noche): revisión 2 de la lista y «a b c» (SIN COMMITEAR, sin build; servidor SIN DESPLEGAR, migración SIN APLICAR)

Antes de desplegar, el usuario pidió repetir las pruebas de su lista (la revisión 2 está en su escritorio, **fuera del
repo a propósito**) y luego «a b c»: (a) lo que impedía desplegar, (b) los arreglos que quedaron a medias y (c) lo nuevo de
rendimiento. Lo hicieron cinco agentes en copias aparte (Plaid, importes, asistente y dos de rendimiento) y el servidor,
aquí; juntado en este árbol con `scripts/verificar.sh` en verde.
- **Servidor `asistente`:**
  - El gasto se calcula en TypeScript: en SQL, los precios con decimales chocaban con las columnas `bigint`.
  - Bloques:
    - los del asistente se aceptan salvo los que meten contenido de fuera, así que pasa `fallback`;
    - dentro de `tool_result`, solo texto.
  - Antes de llamar al modelo se reserva lo que puede costar la vuelta (`sumar_tokens`, que acepta negativos), y al terminar se cambia por lo real.
  - Cuenta cada intento del modelo de respaldo (`usage.iterations`).
  - El corte por gasto dice `motivo: "gasto"`.
  - Si el contexto del `system` cambió a mitad de conversación (la fecha a medianoche, la base, el idioma), el razonamiento de antes ya no vale: se pide otra vez, una sola vez, con `prefix_mismatch_behavior: "drop_block"` (beta `thinking-binding-controls-2026-08-01`).
- **Servidor `banco`:**
  - `saldo`, apagado: contesta 410 `no_disponible` (la app no lo usa).
  - Topes de Plaid (revisión 5): todos cuentan al mes, hoy y los 30 días anteriores (31 días: un mes natural no tiene
    dos topes enteros), y son del plan que se paga: cuentan a la vez por la cuenta y por la compra
    (`originalTransactionId`, la misma en la prueba gratis y al pagar). `banco.uso` va por `clave`
    (`usuario:<uuid>` o `compra:<tienda>:<originalTransactionId>`).
  - Extractos:
    - 2 pedidos por banco al mes (`limite_extractos`, 429);
    - por persona, al mes, tantos pedidos como bancos admite el plan: 10 o 25 (`limite_mensual`, 429; sustituye a
      `limite_diario`), contando los de bancos ya desconectados.
  - Bancos conectados: los del plan, sumando los de todas las cuentas con la misma compra (`tope`, 403).
  - Bancos nuevos al mes: el tope del plan y la mitad más, 15 o 38 (`limite_conexiones`, 429). `enlace` avisa antes
    de abrir Plaid.
  - Prueba gratis del plan (`offerDiscountType` «FREE_TRIAL» en la compra firmada; también un código de oferta con
    meses gratis): 2 bancos, 2 pedidos de extractos y 3 bancos nuevos al mes; al llegar a los dos primeros,
    `limite_prueba` (403 al conectar, 429 al pedir). Los bancos ya conectados no se tocan si el plan baja.
  - Lo rechazado no cuenta, y lo contado se devuelve si Plaid falla o lo para el otro tope.
  - Con el modelo de costo de las pruebas ($0.30 por banco y mes, $0.50 por extracto), un mes forzando «Chirogra +
    Bank» son 25 bancos y 10 pedidos: $22.50 con 3 cuentas por banco y $27.50 con 4, por debajo de los $29.74 que deja
    el plan; con 5 cuentas por banco, $32.50.
  - Mac: `terminar-navegador` con `canjear: false` devuelve `public_token`, `institucion`, `institucion_id` y
    `mascaras` sin conectar; la app mira si ya lo tiene y llama a `conectar`, como el iPhone. Un servidor anterior
    ignora `canjear` y conecta: sin `public_token` en la respuesta, la app sigue como antes (`cancelada`, `conexion`).
    Desplegar el servidor antes de la build del Mac que lo usa.
  - El barrido borra el uso del asistente de hace más de 13 meses (la fila `total` se queda); `banco.uso` guarda 40
    días. Al borrar la cuenta se borra lo contado por la cuenta; lo de la compra caduca con el barrido.
  - Una compra de prueba solo vale para los bancos de verdad en las cuentas de `banco.produccion_con_compra_de_prueba`.
  - Una compra de la App Store quita la marca de bancos de prueba, sea cual sea su motivo.
- **App, Plaid:**
  - `BankFeedRules` da la cuenta viva de cada banco, las cuentas ocupadas y los recuentos por banco; se usa en los 9 sitios.
  - Los topes de extractos tienen su propia fase.
  - La hoja del Mac ya no se queda esperando después de un error.
  - Reconectar:
    - sugiere el mismo último día;
    - empareja por día e importe lo que ya había (`droppingOverlap`; los saltados quedan como apuntes `plaid.traslape` sin cuenta).
  - Volver a elegir la misma cuenta conserva su fecha.
  - En iPhone, iPad y Mac (`terminar-navegador` con `canjear: false`), un banco que ya está conectado o pide volver a entrar se reconoce antes de canjear.
  - Cuenta de Chirogra cuenta por persona, y los extractos usan los libros de la empresa de la cuenta.
- **App, importes:**
  - Recibos, copias y datos ya guardados por encima del tope ya no cierran la app: lectura recortada, sumas saturadas y `BackupError.amountTooLarge`.
  - Anular o revertir funciona con importes antiguos.
- **App, asistente:**
  - El corte por gasto tiene su propio texto.
  - Un rechazo o una parada no deja nada a medias.
  - Una pregunta de más de 8.000 caracteres se avisa antes de enviarla.
  - Las cantidades infinitas se rechazan.
  - Se puede cancelar la pregunta en curso.
  - La conversación se vacía al cambiar de empresa.
- **Esquema 9: solo índices.**
  - Migración ligera desde el 8.
  - `companyID` lleva `hashModifier: "9"` en Account, JournalEntry, JournalLine y BankTransaction, para que el almacén del 8 migre y reciba los índices.
  - CloudKit no cambia: no hay que desplegar su esquema.
  - La copia sigue en `schemaVersion` 8.
- **Rendimiento (Debug):**
  - CSV de 5.000 filas con 500 malas: de unos 5 min a 160 ms.
  - Conciliar, marcar una casilla: de 5,9 s a 13 ms.
  - Resumen de la semana: de 20,9 s a 2 s.
  - Sincronización con Plaid: una búsqueda por página.
  - Banca: ya no lee todo el diario.
- **Pruebas:**
  - 84 nuevas en el paquete.
  - Servidor: `deno check` y las consultas nuevas probadas con postgres.js contra PGlite (fuera del repo).
- **Guía (sin publicar):** «hasta 100 preguntas», en español e inglés.
- **Falta, con su permiso:**
  - aplicar la migración `20261209120000_banco_compras_de_prueba.sql` (antes que el servidor);
  - desplegar `banco` y `asistente`;
  - commitear;
  - el build 83.
- **Ver en un aparato con iCloud:** la primera apertura con el esquema 9 rehace una vez las tablas de esos cuatro modelos.
- **Queda abierto:**
  - La campana de Inicio tarda unos 1,7 s por dibujo con un diario grande: `ledgerLines()` lee los asientos uno a uno.
  - `BankInboxMasterList` (iPad y Mac) sigue leyendo todos los movimientos.
  - Las listas de documentos suman con `+`.
  - `MAX_MENSAJES = 60` corta las conversaciones largas; la app pide empezar otra.

## Dónde va (9-dic, tarde): los cinco arreglos de la revisión de la lista (SIN COMMITEAR, sin build; servidor SIN DESPLEGAR)

El usuario pasó una lista de 10 áreas para revisar antes de seguir; la revisión (5 revisores de solo lectura) está en su
escritorio, **fuera del repo a propósito**. Pidió «Haz los arreglos» de los cinco más graves y decidió el precio:
**plan normal a $29.99** (`Chirogra.storekit`, precio de reserva de la hoja de planes, APP-STORE, CONTEXTO, DISEÑO-1.5;
el de App Store Connect lo pone él).
- **App, cambiar de empresa a mitad de una sincronización:** `BankFeedSync` fija los libros de la empresa del banco
  (`pinned`) en traer, volver a pedir el historial, desconectar y el estado, y `applyPlaidSync` se pasa solo a la
  empresa de la conexión. Antes lo traído se buscaba en la empresa abierta y se perdía.
- **App, reconectar el mismo banco:** las cuentas de un banco desconectado ya no «ocupan» la cuenta de los libros
  (`ledgerAccountsTakenByBankFeeds`, también en «Elige las cuentas») y «Traer desde» sugiere el día siguiente a lo
  último que tiene la cuenta, también lo traído por Plaid. Texto nuevo: «Lo anterior ya está en tus libros».
- **App, importes sin tope:** `Money.maximumMinorUnits` = $100 mil millones (hay pruebas de facturas de $50 mil
  millones con impuesto). `Money(decimal:)` ya no da un número cualquiera con uno enorme; el campo de dinero, el
  lector de CSV/OFX y Plaid no aceptan más; el validador de asientos tiene `amountTooLarge`; las sumas de los asientos
  y de los reportes no desbordan (`saturatingAdding`).
- **Servidor `banco`:** las compras de sandbox de la App Store (TestFlight) usan los bancos de prueba de Plaid
  (`segunLaCompra`, motivo `compra_de_prueba` en `banco.revisores`), salvo las cuentas de
  `banco.produccion_con_compra_de_prueba` (la migración mete a quien ya tiene un banco de verdad conectado: hoy, solo
  el usuario). Topes en Producción (`banco.uso`): 20 saldos y 10 extractos pedidos al día, y bancos nuevos hasta dos
  veces el tope del plan en 30 días; la app los dice (`dailyLimit`, `connectionsLimit`).
- **Servidor `asistente`:** solo los bloques que usa la app y textos del usuario de hasta 8.000 caracteres; tope de gasto
  por clave: $12 al mes con suscripción y $3 en el uso libre (cada pregunta costó $0.05–0.07 en noviembre).
- **Pruebas nuevas:** `PlaidSyncTests` (reconectar, banco activo que sigue ocupando, otra empresa abierta, importe
  imposible), `LargeAmountTests` (tope, lector, validador, reportes) y `MoneyFieldTests`. Servidor: `deno check`.
- **Falta:** ver la sección de arriba (9-dic, noche): los topes y el asistente cambiaron después.

## Dónde va (9-dic): los arreglos pequeños de la QA (SIN COMMITEAR, sin build)

El usuario eligió «Arreglos pequeños» mientras él hace lo suyo (notas de ASC, Beta Family, probar el 82, capturas).
Son los cuatro de «QA, apuntado sin arreglar» del 8-dic; comprobados en el simulador «Chirogra Banco iPhone» y en una
copia del Mac (`com.chirogra.qa.arreglos`, ya borrada), y `scripts/verificar.sh` en verde.
- **«¿Tienes un código de prueba?»** (iPhone e iPad): en inglés quedaba medio debajo del pie de «Conecta tu banco»
  hasta bajar. Ahora va en el pie, centrado bajo «Continuar» (el `secondary` de `BankSheetFooter`), y se ve siempre:
  es lo que tiene que encontrar el revisor de Apple. En el Mac sigue bajo el enlace de privacidad (ahí cabe).
- **Nota de las tablas del Mac debajo de la burbuja** (Bancos conectados vacío): el pie de `MacTablePage` deja 56 pt a
  la derecha para la burbuja.
- **Etiqueta de la conciliación cortada** («Saldo final del extra…», de la 1.2): `labeledField` en iOS ya no usa
  `LabeledContent` (la prioridad no le llegaba a su etiqueta), sino `LabeledFieldRow`: etiqueta primero y el campo con
  el resto; con letra de accesibilidad, la etiqueta encima. Vale para todos sus usos (reglas, reembolso, nota de
  crédito, impuestos pagados). Visto en es/en, XXXL y AccessibilityXL.
- **Cuenta de Chirogra «Bancos conectados · 0 de 10» sin plan con banco:** sin ese plan dice solo «Bancos conectados».
  Bancos conectados (iPhone y Mac) sigue diciendo «N de 10 bancos» en el subtítulo: no se tocó.
- **«Prueba gratis» en la hoja de planes de StoreKit local:** no es un fallo; es la elegibilidad del simulador.

## Dónde va (8-dic, noche): el build 81 se cuelga al tocar el banco en «Bancos conectados» (ARREGLADO; BUILD 82 SUBIDO iOS y Mac)

El usuario: «se me freeza cuando entro a connected banks y no puedo ni desactivar el banco ni entrar a fairwinds».
- **Lo que pasaba:** 4 informes de su iPhone (`devicectl … systemCrashLogs`, 18:13–18:17), todos 0x8BADF00D con el hilo
  principal dentro de `BankDetailView.body` (simbolizado con un archivo del 81 rehecho desde `0afe6f2`). El servidor
  contestó bien (todo 200; el 409 era el código de revisión con su banco conectado, lo esperado).
- **Reproducido** en el simulador con una copia de los datos de su Mac (FAIRWINDS, 1.349 movimientos, `ZOWNERID` puesto
  a `-` en la copia para tener acceso completo) y una prueba de interfaz de usar y tirar (Banca › Bancos conectados ›
  FAIRWINDS): al tocar el banco, la app quedaba al 100 % de CPU sin fin. El mismo fallo que el del 8-nov
  (`StablePage`): el detalle abierto con `NavigationLink { BankDetailView(...) }` se creaba de nuevo cada vez que la
  pantalla de detrás se rehacía, sus `@CompanyQuery` volvían a leer y la pila lo volvía a crear. Por
  `navigationDestination(item:)` (`-qa.bancoDetalle 1`) no pasaba, por eso no salió en la QA.
- **Arreglo:** `BankDetailView.page(_:)` (`StablePage` con la clave del banco) en los 6 sitios que abren el detalle
  (Bancos conectados ×2, ficha de la cuenta ×2, Cuenta de Chirogra, avisos) y `StablePage` también en los dos enlaces a
  `ConnectedBanksView`. Con el arreglo, la misma prueba: detalle en 1,6 s, atrás y otra vez bien, CPU a 0.
- **Mientras tanto:** en el Mac no pasa (su tabla de bancos no usa `BankDetailView`) y desde ahí se puede desconectar.
  **Build 82 SUBIDO** (8-dic, «sí» del usuario): commits `a99e1f6` (código: este arreglo, QA de Banca e Inicio),
  `99ec596` (guía) y `e58a355` (número de build); `version-1.5` y `main` EMPUJADAS el 8-dic (noche, a petición
  suya) y la web de la 1.5 publicada. Verificación completa bien antes;
  subido desde un clon limpio con `xcodebuild archive` + `-exportArchive` («Upload succeeded» iOS y Mac).

## Dónde va (8-dic): QA, capturas, guía y lentitud de Inicio (en el build 82)

El usuario: «Haz me varias tareas para betafamily tester para que revisen build 81. Después haz del dos al cuatro»
(2 = QA y capturas; 3 = las dos lentitudes; 4 = precio del asistente). `version-1.5` sigue en `0afe6f2`; todo lo de
abajo está sin commitear y sin build.

- **Beta Family:** `~/Desktop/Chirogra 1.5 – tareas Beta Family (build 82).md` (antes del 81; ya dice 82). Trae seis tareas en inglés y también en
  español: datos de ejemplo, banco de prueba con el código de revisión, «Por revisar», conciliar y extracto, Bancos
  conectados y borrar la cuenta. **`REVISION_CODIGO` puesto en Supabase por él el 8-dic** (el código lo generé yo en un archivo del
  escritorio, nunca en el repo) y ya cambiado por `[CODE]` en el archivo. Le falta asignar el 81 al grupo externo y
  poner el código en las notas de App Store Connect.
- **QA (iPhone, iPad y Mac, es/en), arreglado:**
  - «Bancos conectados» se partía en dos líneas en inglés (atajo de Banca y barra del iPad). Ahora el estado se acorta
    a solo el número con `ViewThatFits`; el punto de color sigue (`BankConnectionsSummary.forms`).
  - Filtro de cuenta del iPad: con más de 3 cuentas es un menú, porque los segmentos cortaban «••1…».
  - Tabla «Por revisar» del Mac: el importe salía cortado con la ventana de 1280 y el inspector abierto. Bajé los anchos
    ideales de Descripción, Origen y Propuesta.
  - `-qa.sinBurbuja 1` (solo Debug) esconde la burbuja del asistente para las capturas.
- **QA, apuntado sin arreglar:**
  - en el iPhone, «¿Tienes un código de prueba?» queda medio debajo del pie hasta que se baja;
  - en el Mac, la nota de Bancos conectados vacío queda en parte debajo de la burbuja;
  - la etiqueta de la conciliación se corta en español (viene de la 1.2);
  - Cuenta de Chirogra dice «Bancos conectados · 0 de 10» aunque el plan no tenga banco;
  - la hoja de planes de StoreKit local no enseña «Prueba gratis» (es la elegibilidad del simulador).
- **Capturas de la tienda:** `~/Desktop/Chirogra 1.5 – capturas para subir/{en,es}/{iPhone 6.9,iPad 13,Mac}/05-banco.png`
  (Banca con «Por revisar» y los logos). En el iPhone ocupa el hueco 05. En el iPad y el Mac ya hay 10: **hay que
  quitar una**, la propuesta es `05-impuestos`.
- **Guía (es/en):** `banca-*.jpg` rehechas (Mac 1280×820) y `por-revisar-*.jpg` nuevas, con su `<figure>` en «Conectar
  tu banco». Se publican al unir con `main`, con su permiso.
- **Lentitud de Inicio (punto 3), arreglada:**
  - Dibujar Inicio armaba el libro mayor 85 veces; ahora se arma una vez por evaluación de `body` (`HomeComputations`,
    que `body` vacía al empezar).
  - Los impuestos estimados y los avisos leían el diario una vez por trimestre; ahora comparten una lectura
    (`LedgerReading`).
  - «Primeros pasos» cuenta la apertura en la base (`hasOpeningBalances()`).
  - Con 6.000 líneas en Debug: Inicio pasó de 9,1 s a 1,8 s, el resumen de impuestos de 450 a 120 ms y los avisos de 472
    a 122 ms.
  - Pruebas nuevas: `ReportsPerformanceTests` y `HomePerformanceTests`. Comparan contra una lectura del diario, así que
    no dependen de la máquina, y fallan con el código de antes.
- **Lentitud de registrar (punto 3), SIN ARREGLAR:**
  - Causa: al poner `JournalLine.account`, SwiftData mantiene `Account.lines` y, tras cada `save()`, vuelve a leer todas
    las líneas de esa cuenta. Cuesta 20 ms con 400 líneas, 70 ms con 1.600 y 281 ms con 6.400.
  - El arreglo de raíz es quitar esa inversa o guardar `accountID` en la línea: una **migración del esquema con iCloud**.
    Queda para cuando él lo decida.
  - Guardar en lote al «aceptar todos» bajaría a 14,5 ms por asiento, pero cambia qué se deshace si falla un
    movimiento. No se aplicó.
- **Precio del asistente (punto 4): DECIDIDO, se queda igual.** Siguen Opus 5.5, el mismo precio y el tope de 100 al
  mes.
  - Costo medido en `asistente.uso`, con precios confirmados el 8-dic: 29 preguntas de noviembre a $0.051 cada una. Casi
    tres cuartas partes son de escribir la caché.
  - Peor caso: 100 al mes son $5.07, frente a los $25.49 netos de $29.99 (precio del 9-dic). Con Sonnet 5.5 sería la mitad.
  - En diciembre todavía no hay uso. Se vuelve a mirar cuando haya más clientes.
- **`scripts/verificar.sh`:** en verde el 8-dic con todo lo de arriba (pruebas, iOS y Mac).

## Dónde va (7-dic, tarde): BUILD 81 (1.5.0) SUBIDO a TestFlight, iOS y Mac: logos para lo que llegó antes

`version-1.5` en `079441e` (+ docs), SIN EMPUJAR: `0ba67da` (el relleno) y `079441e` (build 81). Antes de subir,
`scripts/verificar.sh` en verde.

El usuario: «Rellenar los logos». Una vez por banco y aparato, si tiene movimientos de Plaid sin logo ni categoría, la
app vuelve a pedir el historial y se los pone (solo esos dos campos). Detalle en DATOS-V8 «Los que llegaron antes».
Sin cambios en el servidor. Probado en una copia del simulador «Chirogra Banco iPhone» (A60086E5…, «Chirogra Relleno
Logos QA», mía): 171 de antes, todos con categoría y 145 con logo; queda apuntado y no se repite.

## Dónde va (7-dic, mañana): BUILD 80 (1.5.0) SUBIDO a TestFlight, iOS y Mac; `banco` v17 DESPLEGADO

`version-1.5` en `2aac6cf` (+ docs), SIN EMPUJAR: `a316336` (código de prueba para la revisión de Apple), `56019f9`
(logos, esquema 8 y la tarjeta de Banca), `2aac6cf` (build 80). Verificación completa bien antes de commitear. Subido
desde una copia limpia (`git clone`) con `xcodebuild archive` + `-exportArchive` (iOS y Mac, «Upload succeeded»).
Para que Apple pruebe el banco falta lo suyo: el secreto `REVISION_CODIGO` en Supabase y el mismo código en las notas
de App Store Connect (APP-STORE.md, punto 5).

El usuario dijo «Hacer las 3» (7-dic): desplegar el servidor, la tarjeta de Banca como su canvas y commitear y subir el
build 80.
- **`banco` v17 desplegado** (solo cambia `plaid.ts`: `logo` y `categoria`). Comprobado byte a byte contra el repo y en
  sandbox con un banco de prueba ya conectado del usuario fijo de pruebas: 155 movimientos, 128 con logo (también de
  `plaid-counterparty-logos.plaid.com`) y todos con categoría.
- **Tarjeta «Por revisar» de Banca** (canvas `BancaLogos` / `Main` con `logos`): los 4 más recientes, sin ✓ (cada fila
  abre «Revisar transacción»; aceptar y excluir siguen al deslizar) y «Ver los N movimientos» (si hay más de 4) a la
  bandeja entera; sin texto debajo. Fuera los textos «Aceptar: %@» y «✓ acepta lo que propone…» (marcados sin uso).
  QA: `-qa.bancaFinal 1` abre Banca ya abajo, en la tarjeta. Visto en el simulador «Chirogra Logos QA».

## Dónde va (7-dic, madrugada): los logos en la app

- **Esquema 8 en Producción de CloudKit:** creado en Development con `-qa.esquemaCloudKit 1` («listo», 7-dic) y
  DESPLEGADO A PRODUCCIÓN por el usuario el 7-dic («Deploy Schema Changes…»: los dos campos de `CD_BankTransaction`).
- **Interfaz según su canvas, página «6 · Logos de los comercios»** (`MerchantLogo.swift`): placa de 32 pt (16 en la
  tabla del Mac) delante de cada movimiento, con el logo de Plaid en un cuadrado redondeado con fondo blanco y filete o,
  sin logo, el icono de la categoría en gris (`MerchantGlyph`: once grupos de la categoría de Plaid, cheque, eslabón =
  del banco sin logo ni categoría, hoja = de un archivo); en blanco sobre la fila elegida. Título = el comercio que
  reconoce Plaid («Starbucks»); el texto del banco debajo en el detalle y en la tabla del Mac (`bankText`). Detalle e
  inspector del Mac: logo junto al nombre, importe, texto del banco, «Llegó de Ribera Bank» / «Importado de un archivo
  OFX» y «El banco lo marca como «Comida y bebida»». Reglas: el logo (o icono) de un movimiento de la regla; sin
  ninguno, el rayo. Fuera la leyenda del eslabón y la hoja de Banca; la nueva (hoja y eslabón) va debajo de la lista
  completa y de la columna del iPad. Arreglo de paso: «Origen» del inspector del Mac decía «CSV» en los de Plaid.
- **Bajar los logos** (`MerchantLogoStore`): solo `https` de `plaid.com` o sus subdominios; caché en memoria y en disco
  (`Caches/LogosComercios`, 40 MB); lo que falla no se reintenta hasta reabrir; mientras baja o sin conexión, el icono.
- **QA:** `-qa.muestra 1 -qa.logosEjemplo 1` añade movimientos «de Plaid» con logos reales (Starbucks, Uber, United,
  McDonald's) y una regla «Uber». Visto en el simulador «Chirogra Logos QA» (iPhone 17 Pro, mío): lista clara y
  oscura, detalle y Reglas. Pruebas nuevas en `MerchantLogoTests`. 14 textos nuevos con inglés.
- La tarjeta de Banca y el despliegue de `banco`: arriba (7-dic, mañana).

## Dónde va (6-dic, noche, 4): logos de los comercios, esquema 8 (SIN COMMITEAR NI DESPLEGAR)

Decisión del usuario: los logos de los comercios (Wendy's, Home Depot…) van **en la 1.5**. El diseño lo hace él: el
encargo está en [DISEÑO-1.5.md](DISEÑO-1.5.md), «Tercera entrega» (página «6 · Logos de los comercios» del canvas).
Mientras, lo que no depende del diseño ([DATOS-V8.md](DATOS-V8.md)):
- **Esquema 8:** `BankTransaction.merchantLogoURL` y `merchantCategory` (texto, vacío por defecto; migración ligera; 7
  congelado en `FrozenSchemaTests.hashesV7Added`). Copia de seguridad regenerada. Pruebas nuevas en `PlaidSyncTests`,
  `FrozenSchemaTests`, `CloudKitSchemaTests` y `MigrationTests`.
- **Servidor (sin desplegar):** `movimientoParaLaApp` manda `logo` (de `logo_url` o de `counterparties`, solo https) y
  `categoria` (`personal_finance_category.primary`). La app de antes no los lee, así que se puede desplegar antes.
- **Falta:** el diseño y la interfaz (bajar y guardar los logos, el icono sin logo); `-qa.esquemaCloudKit 1` y que el
  usuario despliegue el esquema 8 a Producción **antes de subir un build con él**; desplegar `banco` (con su permiso).

## Dónde va (6-dic, noche, 3): el banco falso para la revisión de Apple (SIN COMMITEAR)

Decisión del usuario: Apple prueba el banco con **un banco falso** (sandbox de Plaid), con un código en «Conecta tu
banco» (eligió ese sitio entre «Conecta tu banco» y Ajustes › Cuenta de Chirogra).
- **App:** en «Conecta tu banco», debajo de «Cómo cuida Chirogra tu privacidad», el enlace «¿Tienes un código de
  prueba?» abre un aviso con el campo; queda «Código de prueba listo» y se manda (`revision { codigo }`) justo antes de
  abrir Plaid, ya con la sesión de Apple. Si no vale, vuelve a «Conecta tu banco» con el aviso debajo («Ese código de
  prueba no vale…» o «…es para una cuenta sin bancos conectados»). 7 textos nuevos con inglés. Visto en el simulador.
- **Servidor (DESPLEGADO con su permiso, 6-dic):** migración `banco_revision` (tabla `banco.revisores`) y `banco` v16:
  `revision` compara con el secreto `REVISION_CODIGO` (sin distinguir mayúsculas) y apunta la cuenta; `enRevision`
  pasa a sandbox a quien esté apuntado (sigue pidiendo el plan con banco, como a cualquiera); con bancos de verdad
  conectados contesta `con_bancos` (dejarían de verse y Plaid los seguiría cobrando); borrar la cuenta la quita.
  Comprobado: sin sesión 401, en pruebas `solo_cuentas`, `prueba-apple` y `conexiones` siguen bien.
- **Falta:** que el usuario ponga el secreto `REVISION_CODIGO` y escriba ese código en las notas de App Store Connect
  (APP-STORE.md, «Notas para la revisión de la 1.5», `[CÓDIGO]`; no va en el repo). Con su cuenta (tiene FAIRWINDS) el
  código bueno debe contestar «es para una cuenta sin bancos conectados»: así se prueba sin tocar nada. El camino
  completo (First Platypus Bank, `user_good` / `pass_good`) necesita otro Apple ID.

## Dónde va (6-dic, noche, 2): BUILD 79 (1.5.0) SUBIDO a TestFlight, iOS y Mac

Lo pidió el usuario («sí» a commitear y subir el 79). Commits en `version-1.5` (SIN EMPUJAR): `d0cb872` revocar Apple,
`1b4f5fd` privacidad/guía/tienda, `6307a89` «Por revisar» sin cuelgues, `38d6a57` build 79. `scripts/verificar.sh` en
verde; desde un clon limpio de `38d6a57`, archivado en Release y subido con `-exportArchive` (solo el aviso de siempre:
LinkKit sin dSYM). Lo que trae el 79 respecto al 78: la bandeja grande ya no cuelga ni cierra la app (abajo, «Lentitud
y cierres») y «Borrar la cuenta» pide confirmarlo a Apple y revoca. Él lo prueba en su iPhone con FAIRWINDS.

## Dónde va (6-dic, noche, chat nuevo): asistente desplegado, revocar Apple, privacidad, guía y textos de la tienda (commiteado en el 79)

- **Su banco real** (FAIRWINDS, Producción) sigue conectado y sincronizando; todavía no ha probado los extractos (las
  columnas `extractos_*` de su conexión están vacías y no hay registros de `extracto`).
- **`asistente` v12 DESPLEGADA** (con su permiso): mismos archivos que el repo, con `../_shared/apple.ts` (el nombre de
  archivo `../_shared/apple.ts` funciona en el MCP). Ya acepta «Chirogra + Bank». Comprobado: arranca y sin compra
  contesta 403 `suscripcion`.
- **Revocar Iniciar sesión con Apple al borrar la cuenta (servidor `banco` v13 DESPLEGADO con su permiso; app sin build):**
  - App: al tocar «Borrar la cuenta», Apple pide confirmarlo (Face ID o contraseña; `AppleAuthorizationCode`, con
    `ASAuthorizationController`) y da un código de un solo uso; si la persona cancela, no se borra nada. Si Apple falla:
    «Apple no pudo confirmarlo. Inténtalo otra vez.» Las pruebas de la app Debug (`-qa.bancoPrueba`) se lo saltan.
  - Servidor: `borrar-cuenta { apple_codigo }` → `banco/apple-id.ts` cambia el código por un token en
    `appleid.apple.com/auth/token` (client_secret firmado con la llave .p8) y lo revoca en `/auth/revoke`; devuelve
    `{ ok, apple }`. Antes de revocar compara el `sub` del `id_token` con el `provider_id` de `auth.identities` de esa
    cuenta: si el aparato tiene otro Apple ID, no revoca. **No se guarda ningún token de Apple.** Si Apple falla o faltan los secretos, la cuenta se borra igual
    y queda en los registros («apple sin llave…», «apple token…», «apple revocar…»).
  - `banco` v13 DESPLEGADO (6-dic): el build 78 no manda `apple_codigo`, así que para él no cambia nada. Comprobado:
    sin sesión 401, `conexiones` de prueba bien.
  - **Comprobar la llave:** `prueba-apple` (solo con `x-chirogra-prueba`) manda a Apple un código inventado: `bien` si
    Apple contesta `invalid_grant` (acepta la llave), `rechazada` con el error de Apple (`invalid_client`: llave, Key ID
    o App ID mal), `ilegible` si el .p8 no se puede leer, `falta` si la función no ve los dos secretos.
  - Secretos `APPLE_SIGNIN_KEY` (el .p8 entero) y `APPLE_SIGNIN_KEY_ID` PUESTOS por el usuario (6-dic; al principio
    el segundo se llamaba `APPLE_SIGNING_KEY_ID` y `prueba-apple` daba `falta`). **Comprobado: `prueba-apple` →
    `{ llave: "bien", apple: "invalid_grant" }`**: Apple acepta la llave. Falta solo el build con la app nueva y una
    prueba de punta a punta con OTRO Apple ID (con el suyo se borraría su cuenta y FAIRWINDS).
- **Lentitud y cierres de «Por revisar» (6-dic, noche; él dijo «se friza al cambiar de función e incluso crash»):**
  - Su iPhone tenía dos cierres (builds 76 y 77, 8:46 y 9:53): `0x8BADF00D`, iOS mató la app porque el hilo principal
    pasó más de 10 s en `BankInboxSection.body` → `BankInboxContext.suggestion` → `Bookkeeper.matchCandidates` (la
    cabecera «Aceptar sugeridas» pedía la propuesta de todos los movimientos, y cada una hacía ~7 búsquedas y recorría
    todas las líneas de la cuenta con su asiento). Lo mismo en la tabla del Mac (todas las filas de golpe) y en el menú
    del iPad. Los dos cierres del Mac del 5-dic eran del simulador «Chirogra Capturas iPad» (copia sin iCloud), no suyos.
  - Arreglo: `BankMatchIndex` (ChirograData): lee una vez por cuenta las líneas y lo emparejado y agrupa por importe;
    `matchCandidates` lo usa por dentro (mismo resultado). `BankInboxContext` comparte uno por `body`; «Aceptar
    sugeridas» marca la línea emparejada (`take`); `BankReviewForm` lo guarda por movimiento (`BankReviewCache`).
  - Medido (prueba `BankInboxPerformanceTests`, 820 movimientos y 1.500 líneas): antes 120 s todas las filas y 155 s la
    cabecera; ahora 0,13 s, con las mismas propuestas. En el simulador mío «Chirogra Rendimiento» con 800 movimientos
    importados: Banca y la bandeja abren con el mismo gasto de CPU que Inicio; «Aceptar sugeridas» (80) en ~2 s.
  - Queda (no hecho): registrar un asiento se hace más lento según crece la cuenta (~10 ms con 100 asientos, ~25 ms
    con 400, en Debug en el Mac; parece el inverso `Account.lines` de SwiftData) e Inicio recalcula impuestos
    estimados, avisos y el libro mayor en cada dibujo (~0,1 s cada uno en Debug al arrancar).
- **«Saldo de ahora»: NO en la 1.5** (decisión del usuario, 6-dic). La acción `saldo` y `BankServer.balances` se quedan
  sin usar.
- **Privacidad** (`sitio/privacidad`, `sitio/privacy`): sección «Conectar tu banco» (Plaid y su política, qué trae, qué
  guarda el servidor, Iniciar sesión con Apple, avisos, 30 días, borrar la cuenta y my.plaid.com). La portada ya no dice
  «no tiene servidores que guarden tu información» sino «tus libros». Se publica al unir con `main`.
- **Guía** (es/en): «Conectar tu banco» en Banca, «Hoy» y el extracto en Conciliar, «Cuenta de Chirogra» en Ajustes,
  «Banco conectado» en el glosario. **Faltan las capturas del banco** para la guía (y la de Banca, que es de antes).
- **Tienda** (APP-STORE.md): «Versión 1.5.0» (promocional, descripción completa que cabe en 4000, What's New, notas para
  Apple) y «App Privacy desde la 1.5» (correo, User ID, información financiera y compras, vinculados).
- **Por decidir con el usuario: cómo prueba Apple el banco.** En Producción de Plaid no hay banco de prueba. Lo habitual
  es un modo de revisión que use el sandbox de Plaid (el servidor ya sabe trabajar en sandbox con `x-chirogra-prueba`) o
  un vídeo de la conexión en las notas.

## Dónde va (6-dic, tarde): BUILD 78 SUBIDO (iOS y Mac) con los extractos y la tabla de cuentas del Mac

- **1.4.0 aprobada** (lo dijo el usuario el 6-dic): apuntada en RESUMEN y APP-STORE, `version-1.4` = `main` empujadas
  (`c13d96a`) y unida a `version-1.5`.
- **Extractos (canvas página 3, hecho):** en la conciliación, sección «Extracto de [mes]» (`BankStatementViews.swift`,
  `ReconciliationStatementSection`, iPhone/iPad en la lista y Mac en el inspector) y, encima, «Hoy» (saldo según el
  banco, el de los libros y la diferencia: `BankBalanceSections(todayOnly:)` y `BankTodayInspectorSection`).
  - **Servidor** (`banco` v11 desplegada, migración `20261206180000_banco_extractos` aplicada): acción `extracto`
    { conexion, cuenta, fecha, pedir } → `listo` (PDF en base64) / `pidiendo` / `no_esta` / `fallo` / `sin_permiso` /
    `no_da`. Mira primero `/statements/list` (gratis); solo con `pedir` llama a `/statements/refresh` con las fechas de
    publicación de 3 días antes del cierre a 21 después (Plaid cobra cada extracto que encuentra en el rango, de todas las
    cuentas del banco; los de otras cuentas quedan en la lista para después). El webhook STATEMENTS_REFRESH_COMPLETE
    apunta el resultado (`extractos_resultado`) y mientras tanto no se vuelve a pedir (10 min).
  - **Al conectar:** `required_if_supported_products: ["statements"]` con un rango de un día (hoy): queda el permiso sin
    cobrar extractos. Si Plaid rechaza la ventana con extractos, se crea sin ellos (registro «enlace sin extractos»).
    Los bancos conectados antes (el del usuario) contestan `sin_permiso`: «Dar permiso para extractos» abre Plaid en modo
    actualizar con `products: ["statements"]` (`BankConnectFlow(statementsFor:)`, `enlace` con `extractos: true`).
  - **App:** el PDF queda en `BankStatementDocument` (uno por cuenta y mes; `Bookkeeper+BankStatements.swift`), se ve con
    Vista rápida, se quita desde el menú contextual y entra en el paquete del contador (carpeta «Extractos»). Sin banco
    conectado (o sin sesión de quien lo conectó), «Adjuntar el PDF del extracto». Pruebas `BankStatementPDFTests`.
  - **Probado en sandbox:** con curl (`no_esta` → `pidiendo` → `listo` con un PDF de 200 KB, webhook SUCCESS,
    `sin_permiso` en un banco sin extractos, ventanas nuevas y de permiso) y en las copias de pruebas del Mac y del
    iPhone (bajado, «Falta tu permiso» y los demás casos con `-qa.extracto bajar|bajando|lento|noEsta|error|permiso|noDa|
    sinInternet|sinPlan`; en el iPhone, con `-qa.extracto` la lista baja sola hasta la sección).
  - **Falta:** probarlo con su banco real (TestFlight 78): «Dar permiso para extractos» y bajar uno. En Producción no se
    pudo comprobar que Plaid acepte los extractos (el equipo «Chirogra» tiene Statements aprobado desde el 24-nov).
- **Mac:** «Elige las cuentas» es una tabla (`BankFeedTable`: cuenta y tipo, saldo, «Va a, en tus libros» y «Traer desde»,
  y debajo por qué se sugiere) en una hoja de 760; los planes en fila (`BankPlansView.macBody`) y todas las hojas de
  planes pasan por `BankPlansSheet` («Cancelar» en la fila de botones y Esc). Los textos de cada cuenta del banco, en
  `BankFeedWording` (los usan las tarjetas y la tabla).
- **Inglés:** los 49 textos nuevos.
- **Queda para enviar la 1.5** (lista completa en RESUMEN, «Siguiente chat»):
  - volver a desplegar `asistente` con `_shared/apple.ts` (la desplegada no conoce el plan con banco);
  - revocar el token de Apple en `borrarCuenta` (falta la llave .p8 de «Sign in with Apple»);
  - privacidad con Plaid en la web, App Privacy, textos y notas de la tienda, guía;
  - «Saldo de ahora» (la acción `saldo` y `BankServer.balances` existen, pero nada las llama);
  - QA completa y envío.

## Dónde va (6-dic, mediodía): BUILD 77 SUBIDO (iOS y Mac) con la forma propia del Mac (canvas `MacBanca`, `MacBancos`, `MacHoja`, `MacCuenta`)

- **Banca › Cuentas:** sin movimiento elegido, el inspector enseña la cuenta de la tarjeta elegida
  (`BankAccountInspector`): saldo en libros, «Saldo según el banco» con su estado, la diferencia explicada (la misma
  frase que la ficha del iPhone, ahora en `BankBalanceGap`) y el banco conectado con «Trae desde» y «Gestionar
  bancos…»; si entra por archivo, hasta qué día llega el último y «Conectar banco…». `MacTablePage` acepta
  `emptyInspector`. Las tarjetas dicen «Saldo en libros · según el banco $X» (o «Según el banco $X» si no cabe).
- **Por revisar:** columna «Origen» (logo y nombre del banco, «Archivo OFX/CSV» o «A mano»).
- **Bancos conectados:** `MacConnectedBanksPage` (en `BankingPage.destination` del Mac): tabla jerárquica, cada banco
  con su estado y «Volver a entrar», y sus cuentas con «Va a, en tus libros» (menú) y «Traer desde» (calendario con
  «Listo»: cada día de más volvería a traer todo), que se guardan al momento (`BankFeedChoices`, `restart` si hace
  falta), y el saldo según el banco. Inspector: el banco (sin elegir, el primero) con su conexión, «Actualizar ahora»,
  «Elegir otras cuentas…» y «Desconectar…»; sin sesión o de otra cuenta, `BankAccessCard`. Pie y subtítulo del canvas.
- **Hojas de conectar:** en el Mac, los botones en fila abajo a la derecha (`BankSheetFooter`), «Cancelar» en la fila
  en los pasos donde tiene sentido (`Step.cancelsInFooter`, `\.bankSheetCancel`) y Esc cierra siempre; sin la barra
  de abajo con «Cancelar». «Conecta tu banco» y «Elige las cuentas» con el icono junto al título; «Termina de conectar
  en el navegador» con «Cancelar» y «Abrir otra vez». «Elige las cuentas» sigue con las tarjetas (el canvas la dibuja
  como tabla: pendiente si el usuario lo pide).
- **Ajustes › Cuenta de Chirogra:** tarjetas de Ajustes del Mac con los botones a la derecha (cerrar sesión, ver
  planes, gestionar bancos, borrar la cuenta).
- **Textos:** `scripts/sync-strings.sh` compila también el Mac y sincroniza con los dos: con solo el iPhone, 257
  textos que solo usa el Mac estaban como sin uso. Los 30 nuevos del Mac, en inglés.
- Visto en la copia de pruebas del Mac (`com.chirogra.qa.banco`) con First Platypus: Banca, Por revisar, Bancos
  conectados con y sin sesión, las hojas y la cuenta; y la ficha del iPhone después del cambio.

## Dónde va (6-dic, mañana): BUILD 76 SUBIDO (iOS y Mac) con el alta con «Conectar mi banco al terminar», textos en inglés y el error del servidor

- **Primera prueba con su banco real (build 75):** salió «El banco no responde ahora» porque en Supabase faltaba
  `PLAID_SECRET_PRODUCTION` (registro: `banco_apagado faltan las llaves de Plaid (production)`). Él lo puso y la ventana
  de Plaid abrió en Producción; el primer webhook firmado llegó bien. Ahora `banco_apagado` sale como «No se pudo
  conectar el banco · Falló algo en el servidor de Chirogra», no como un banco caído.
- **5.6, alta (hecho):** en el paso 3, «Conectar mi banco al terminar» (canvas `Alta`/`AltaConectar`) debajo del saldo
  del banco; encendido, el saldo dice «Llega del banco», sin fecha ni tarjeta, y el botón «Crear y conectar mi banco».
  No sale en el alta del cliente de un contador. Al crear la empresa, la raíz abre `BankConnectFlow` (`BankSetupConnect`)
  y el tutorial de seguir espera a que se cierre. La empresa queda apuntada en este aparato
  (`banca.saldoInicialDelBanco`); con el historial **completo** de un banco de esa empresa, `BankFeedSync` llama a
  `Bookkeeper.recordOpeningBalancesFromBank`: por cada cuenta atada, saldo de hoy según el banco menos todo lo traído
  desde «Traer desde», en un asiento de apertura con esa fecha contra 3900 (se salta las que ya tienen saldo de
  apertura). Prueba `openingFromBank`; probado en un simulador nuevo («Chirogra Alta QA») con First Platypus: dos
  asientos que, sumados a lo traído, dan el saldo del banco. QA: `-qa.altaConectar 1`.
- **Inglés:** los 290 textos de la 1.5 traducidos en `Localizable.xcstrings` (orden de claves de antes; las nuevas en su
  sitio alfabético). Visto en inglés en el simulador.
- **Sigue sin hacer:** extractos, la forma propia del Mac.

## Dónde va (6-dic, madrugada, después): BUILD 75 (1.5.0) SUBIDO a TestFlight, iOS y Mac

Desde un clon limpio de `ac83df6` (build 75; `scripts/verificar.sh` en verde), archivado en Release y subido con
`-exportArchive` (`app-store-connect`, `upload`). Solo avisó de que LinkKit no trae su dSYM (no impide nada). El usuario
lo prueba con su banco de verdad desde TestFlight: ahí «Chirogra + Bank» se compra gratis con su Apple ID y sus libros
no quedan en solo lectura. Al abrir la 1.5 los libros pasan al esquema 7: la 1.4 ya no los abre.

## Dónde va (6-dic, madrugada): servidor de la página 5 — cuentas nuevas, avisos push y los 30 días

El usuario dijo «sí» a las tres (6-dic): desplegar `banco` para cuentas nuevas, la regla de los 30 días y las
notificaciones push en esta 1.5. **Commiteado** encima de a777440 (sin empujar).

- **Servidor (DESPLEGADO, función `banco` v7; migración `banco_avisos` APLICADA).** Columnas nuevas en
  `banco.conexiones` (`cuentas_nuevas`, `webhook_puesto`, `login_avisos`, `login_avisado`, `movimientos_avisado`,
  `desconectada_el`), tablas `banco.planes` (el último plan con banco visto, desde la compra firmada) y
  `banco.aparatos` (tokens de APNs). Webhooks de Plaid en `/functions/v1/banco/webhook`, **firmados** (se comprueba
  `Plaid-Verification`): NEW_ACCOUNTS_AVAILABLE → `cuentas_nuevas`; ITEM_LOGIN_REQUIRED / PENDING_EXPIRATION /
  PENDING_DISCONNECT → `pide_login` y aviso push; LOGIN_REPAIRED; SYNC_UPDATES_AVAILABLE → aviso silencioso (como
  mucho uno por hora y banco). Los Items de antes reciben la dirección al sincronizar (`/item/webhook/update`).
  Acciones nuevas: `reiniciar` (cursor a cero: vuelve a traer todo y la app salta lo que tiene), `cuentas-vistas`,
  `aparato`, `quitar-aparato`, `prueba-aviso` (solo sandbox) y `enlace` con `cuentas: true` (Plaid en modo actualizar
  con `account_selection_enabled`). `conexiones` trae `cuentas_nuevas`, `plan_vence` y `desconectadas`.
  **Barrido diario** (pg_cron `banco-barrido`, 15:00 UTC, con un secreto que solo vive en el Vault): recordatorios de
  «pide volver a entrar» a los 3 y 7 días, y a los 30 días sin plan con banco quita los bancos en Plaid y los deja como
  `desconectada` (con fecha, 120 días). Antes pregunta a la App Store Server API; **sin su llave no desconecta a nadie**.
- **Probado en sandbox:** el webhook firmado llega y se aplica (SYNC_UPDATES_AVAILABLE → hora apuntada;
  `reset_login` → `pide_login` en 5 s); el barrido contesta 200; webhook y barrido sin firma/secreto → 401.
  NEW_ACCOUNTS_AVAILABLE no se puede disparar en sandbox sin «Account Select v2» encendido en Plaid.
- **App (hecho):** 5.3 «Cuenta nueva» en Banca (con «Ahora no») y en el detalle, la fila «Elegir otras cuentas», el
  camino Plaid → «Elige las cuentas nuevas» → `reiniciar` + «Trayendo»; cambiar en el detalle una cuenta que no se
  traía (o «Traer desde» más atrás) vuelve a traer el historial. 5.5 `BankPush`: token de APNs al servidor con sesión
  (se quita al cerrar sesión), el aviso silencioso trae lo nuevo y avisa «Llegaron N…» (una vez al día por banco), tocar
  «pide volver a entrar» abre Bancos conectados de esa empresa; delegados en `App/ChirograApp.swift` (iPhone/iPad
  nuevo, Mac ampliado). 5.7 «En pausa · faltan N días / Tus bancos se desconectan el 30 dic» en Banca, Inicio y la
  fila «Bancos conectados» («Hasta el 30 dic»), y después «Tus bancos se desconectaron el…» con cada cuenta
  «Desconectada · el…». Arreglo: una sincronización que termina después de desconectar ya no reactiva el banco
  (prueba nueva en `PlaidSyncTests`). QA: `-qa.bancoCuentaNueva 1`, `-qa.bancoPlanVence <días>`,
  `-qa.bancoDesconectados 1` (este deja desconectado el banco del simulador: volver a ponerlo con sqlite).
- **Hecho por el usuario el 6-dic, los cinco:** 4 (Account Select «Multi select» en Plaid; el aviso de cuenta nueva
  no se puede disparar en sandbox con bancos conectados sin la ventana de Plaid: se verá en el iPhone) y 5 («Chirogra +
  Bank» creado en App Store Connect con sus textos, $34.99, prueba de 14 días y captura de revisión; APP-STORE.md).
  Y 1 (esquema 7 DESPLEGADO a Producción), 2 (`APNS_KEY`/`APNS_KEY_ID` puestos;
  comprobado: Apple aceptó la llave con un aparato de mentira en sandbox) y 3 (`APPSTORE_*` puestos y API de App
  Store Connect activada; comprobado: Apple contestó 404 «Transaction id not found» a una transacción inventada).
- **Lo que le tocaba al usuario** (hecho el 6-dic, arriba):
  1. **CloudKit:** «Deploy Schema Changes…» del esquema 7 a Producción (creado en Desarrollo el 6-dic, «listo»). Antes
     de instalar la 1.5 en sus aparatos.
  2. **APNs:** en developer.apple.com › Keys, una llave con «Apple Push Notifications service»; en Supabase › Edge
     Functions › Secrets, `APNS_KEY` (el .p8 entero) y `APNS_KEY_ID`.
  3. **App Store Server API:** en App Store Connect › Users and Access › Integrations › In-App Purchase, una llave;
     secretos `APPSTORE_KEY`, `APPSTORE_KEY_ID` y `APPSTORE_ISSUER_ID`. Sin ella el barrido nunca desconecta.
  4. **Plaid:** encender «Account Select v2» (Link › Customization) para «Elegir otras cuentas».
  5. **App Store Connect:** crear «Chirogra + Bank» (`com.chirogra.app.banco.mensual`), pendiente de antes.
- **Instalar en sus aparatos:** copias listas (iPhone Debug y Mac Release, iCloud de Producción) en el scratchpad
  (`inst/`); él eligió esperar. Ojo: la copia de Xcode usa la tienda de prueba (sus libros en solo lectura sin comprar
  en sandbox) y, abierta la 1.5, la 1.4 ya no abre esos libros.
- **Sigue sin hacer:** el interruptor «Conectar mi banco al terminar» del alta (saldo inicial desde el banco),
  extractos, la forma propia del Mac, textos en inglés.

## Dónde va (5-dic, noche, segundo chat, después): la página 5 del canvas («Casos que faltan»)

Sin commitear, encima de lo de abajo. Compila en iPhone, iPad y Mac; pruebas del paquete en verde (129 + 271 + 80).

- **5.1 Sin sesión y otro Apple ID (hecho).** `BankFeedSync.Access` (`full`, `noSession`, `otherAccount`): sin sesión
  se supone que el banco es de la persona; con sesión y otro dueño, «de otra cuenta». De los que no son de este aparato,
  el estado es el que dejó el que sí los trae (llega por iCloud). Aviso «Sin sesión en este iPhone» en Banca (con
  «Ahora no», que no vuelve a salir en el aparato), tarjeta en «Bancos conectados» y en el detalle, que queda de solo ver
  (`BankFeedCards(readOnly:)`). «De otra cuenta de Chirogra» en la lista y en el detalle. «Iniciar sesión en este
  iPhone» es `BankConnectFlow(signInOnly: true)`: la hoja de Apple con el texto del canvas y, al entrar, sincroniza.
  QA: `-qa.bancoAcceso sinsesion|socio`.
- **5.2 Primera suscripción (hecho).** La raíz abre `FirstPlanSheet` (la hoja de los tres planes, `BankPlansView` con
  `origin: .firstPlan`) en lugar de la de la tienda cuando no hay plan: «Tus 7 días de uso libre terminaron» o «Tu
  suscripción venció», «14 días gratis» en cada plan, «Seguir en solo lectura», «Canjear código», Términos y
  Privacidad. La de la tienda sigue para el plan de contadores al llegar al límite de empresas. QA:
  `-qa.suscripcion nueva|vencida`.
- **5.4 Panel de clientes (hecho).** `ClientSummary.connectedBanks` y `banksNeedingLogin`; columna «Bancos» («4», «4 ·
  pide entrar», «4 · en pausa»), «Bancos conectados · 12 de 25» con su barra junto al filtro, el pendiente «Ribera Bank
  pide volver a entrar» (ruta nueva `.connectedBanks`) y «Bancos conectados · 4 de los 12» en el inspector del Mac. Un
  banco que pide entrar pone al cliente en «Pendiente».
- **5.5 Avisos fuera de la app (en parte).** «Llegaron N movimientos de X a «Por revisar»» al terminar el historial si la
  app ya no está a la vista (con un rato de segundo plano en iOS); al tocarla, Banca › Por revisar de esa empresa. En el
  resumen diario, «N movimientos del banco por revisar» (solo hoy) y «X pide volver a entrar» (ya era un aviso de la
  campana). **Falta:** avisar con la app cerrada (pide volver a entrar, lo que llega cada día) necesita webhooks de
  Plaid y notificaciones push desde el servidor.
- **5.6 Primeros pasos (en parte).** «Pon el saldo de tu banco · Conéctalo, importa un archivo o escríbelo a mano» abre
  `BankBalanceWaysView` (las tres formas); el paso cuenta como hecho con un banco conectado. El recorrido de Banca
  termina señalando «Conectar banco». **Falta:** el interruptor «Conectar mi banco al terminar» del alta: necesita que
  Chirogra ponga el saldo inicial con el del banco (saldo de hoy menos lo traído desde «Traer desde»).
- **5.8 Casos pequeños (hecho).** «Trayendo» sin movimientos («Sin movimientos» por cuenta), error del servidor
  (`BankConnectProblem.server`, con «Importar CSV u OFX», que abre importar dentro de la misma hoja; también en «el banco
  no responde»), la ficha de la tarjeta («Debes, según tus libros / según el banco», «los 2 cargos de esta tarjeta») y
  la diferencia que no cuadra («$120.00 son 1 movimiento… Los otros $230.00 no están ahí…» y «Cómo encontrar los
  $230.00 que faltan»: conciliar, traer desde antes y el saldo inicial). QA: `-qa.bancoFicha tarjeta`,
  `-qa.bancoPaso servidor`.
- **Sin hacer, necesitan el servidor:** 5.3 cuentas nuevas (Link en modo actualizar con `account_selection_enabled`,
  leer las cuentas nuevas y el aviso con el webhook `NEW_ACCOUNTS_AVAILABLE`), 5.5 push, 5.7 los 30 días sin plan
  (pendiente de que el usuario la confirme; tarea programada que desconecta).

## Dónde va (5-dic, noche, segundo chat): el diseño del canvas, pasado a la app

El usuario terminó el canvas «Chirogra — 1.5» (artefacto `Kk1VbW7Z8ftJmmdCftNG6v`, 4 páginas: Conectar, El día a día,
Extractos, Plan y cuenta) y pidió empezar por él. **Hecho, sin commitear:**
- **Conectar** (`BankConnectFlow.swift`): una hoja que cambia de paso: «Conecta tu banco» (4 puntos) → planes si el plan
  no trae el banco (`BankPlansView`, tres planes con StoreKit, `origin: .connect | .settings`) → Iniciar sesión con Apple
  en media hoja → Plaid (LinkKit; en el Mac, `BankBrowserStep`) → «Elige las cuentas» → «Trayendo tus movimientos…» y
  «N movimientos llegaron a «Por revisar»». Avisos en media hoja: Plaid cerrado, sin internet, el banco no responde, sin
  cuentas que sirvan (se desconecta solo) y el tope (10; 25 con contadores). «Volver a entrar» va directo a Plaid.
- **Adónde va cada cuenta** (`BankFeedChoices.swift`): las tarjetas «Va a» (menú en línea con la sugerida explicada),
  «Nombre» de la cuenta nueva y «Traer desde» con la sugerencia explicada; al conectar se guardan con «Listo», en el
  detalle del banco al momento.
- **Banca** (iPhone, iPad y Mac): «Conectar banco» junto a importar, invitación (con «×», `banca.invitacionBanco.oculta`)
  y estado vacío nuevos, cada cuenta con el logo del banco y «● Al día · hace 5 min» (o «● Por archivo · hasta el 14 nov»),
  el aviso de arriba (pide volver a entrar, trayendo el historial, sin plan, sin internet; `BankLiveState.swift`),
  «Bancos conectados ● 2 · Al día» y en «Por revisar» el eslabón o la hoja de dónde vino cada movimiento.
  **Decisión del usuario (5-dic): en el iPhone, «Por revisar» va siempre al final** (como el canvas; antes, desde el
  8-nov, arriba si había pendientes).
- **Bancos conectados** y **detalle de un banco** (`ConnectedBanksView.swift`, `BankDetailView`), **Inicio** (tarjeta
  «Pide volver a entrar», `BankLoginHomeCard`), **campana** (`NoticeKind.bankNeedsLogin`), **ficha de la cuenta**
  (saldo según el banco y la diferencia explicada, `BankBalanceSections`) y **Ajustes › Cuenta de Chirogra**
  (`ChirograAccountView`, en Más y en los Ajustes de iPad y Mac; cerrar sesión y «Borrar la cuenta» con `borrar-cuenta`).
- **Arreglo:** la sincronización iba en la tarea de la pantalla y, al cambiar de pantalla, la cancelación salía como «Sin
  conexión». Ahora va en su propia tarea y una cancelación no cuenta como fallo.
- **QA nueva (Debug):** `-qa.bancoFlujo 1` abre la hoja (iPhone y Mac) y `-qa.bancoPaso explica|planes|apple|appleError|
  cancelado|sinInternet|banco|sinCuentas|tope|conectar`; con `-qa.bancoPrueba <secreto> -qa.bancoSinVentana 1
  -qa.bancoPaso conectar -qa.bancoListo 10` recorre el camino entero contra el sandbox sin la ventana de Plaid;
  `-qa.bancoBancos 1`, `-qa.bancoDetalle 1`, `-qa.bancoFicha 1`, `-qa.bancoPideEntrar 1` (Inicio),
  `-qa.sesionFalsa <correo> -qa.cuentaChirogra 1` (Cuenta de Chirogra sin Iniciar sesión con Apple).
- **Visto en simuladores propios** «Chirogra Banco iPhone» (`681D17DD`) y «Chirogra Banco iPad» (`49484598`) y en una copia
  del Mac (`com.chirogra.qa.banco`): camino completo con First Platypus (52 movimientos), claro y oscuro. Pruebas del
  paquete en verde.
- **Falta del canvas:** extractos (página 3, también en el servidor), el Mac con su forma propia (columna «Origen» en la
  tabla de Banca e inspectores de `MacBanca`/`MacBancos`/`MacCuenta`; hoy usa las mismas pantallas que el iPad) y la fila de
  Banca en Más con su estado (Banca está en la barra por omisión).

## Dónde va (5-dic, noche)

- **Probado en sandbox (5-dic, noche):** el usuario puso los secretos `PLAID_CLIENT_ID`, `PLAID_SECRET_SANDBOX`,
  `PLAID_SECRET_PRODUCTION` y `BANCO_PRUEBA`. Contra el servidor (curl): `enlace`, `conectar-prueba` (First Platypus,
  2 cuentas, logo y color), `sincronizar` (145 altas, historial `completo`), `confirmar`, otra vez vacío, turno viejo →
  `turno_vencido`, `saldo`, `desconectar` (fila y llave del Vault borradas), luego `no_existe`. En la app (simulador del
  iPad, Debug sin firmar con `-iCloudSyncEnabled NO`): conecta, ata las dos cuentas, la primera vuelta llega vacía
  (`fetching`) y la segunda trae 115 (30 saltadas por «Traer desde» = hace 90 días); en Por revisar llegan con el signo
  bien (gastos −, intereses y nómina +). El servidor aún tiene esa conexión de prueba del simulador (sandbox, no cobra).
  Después puso `https://chirogra.com/plaid-oauth` en Allowed redirect URIs de Plaid (estaba vacío) y el secreto
  `PLAID_REDIRECT_URI`; `enlace` sigue dando 200. La vuelta de verdad se prueba en el iPhone con un banco OAuth del
  sandbox (Platypus OAuth Bank).
  Idea: Plaid trae `personal_finance_category`; podría sugerir categoría, hoy llegan «Sin categoría».
- **Servidor HECHO y desplegado:** migración `banco` aplicada
  (`20261205120000_banco.sql`), función `banco` versión 2 (`servidor/supabase/functions/banco/`, comprobado que lo
  desplegado es igual al repo). `apple.ts` pasó a `functions/_shared/` con el plan con banco; **el asistente desplegado
  sigue con su copia vieja** (v6): volver a desplegarlo con `_shared/apple.ts` cuando exista el producto
  `com.chirogra.app.banco.mensual`, o quien lo compre se queda sin asistente.
- **Datos HECHOS:** esquema 7 (`SchemaV7.swift`, [DATOS-V7.md](DATOS-V7.md)), `PlaidSync.swift` (ChirograCore) y
  `Bookkeeper+BankFeeds.swift`, con `PlaidSyncTests` (10 pruebas). Todas las del paquete en verde.
- **App, primera versión sin diseño** (para probar el camino; la forma final, con el canvas de
  [DISEÑO-1.5.md](DISEÑO-1.5.md)): `ChirograAccount` (Iniciar sesión con Apple → Supabase, sesión en el llavero del
  aparato), `BankServer`, `BankFeedSync`, `ConnectedBanksView` (Banca › «Bancos conectados» en las tres plataformas),
  `BankConnectSheet`, `BankFeedMappingView`, `BankBrowserWaitView` (Mac) y `PlaidLinkPresenter` (LinkKit 7.5.0 por SPM,
  solo iOS, en su propio archivo porque sus `Environment` y `Account` chocan). Plan «Chirogra + Bank» en
  `SubscriptionStore` (`.bank`, `includesBank`) y en `App/Chirogra.storekit`. Permisos: Iniciar sesión con Apple (iOS y
  Mac) y `applinks:chirogra.com` (iOS). Versión 1.5.0 en project.yml y pbxproj (build sin cambiar: 74).
- **Pruebas en el simulador:** `-iCloudSyncEnabled NO -qa.muestra 1 -qa.seccion bankConnected -qa.bancoPrueba <secreto
  de BANCO_PRUEBA> -qa.bancoConectar 1` conecta First Platypus (sandbox), ata las cuentas y sincroniza. Sin
  `-iCloudSyncEnabled NO`, la app sin firmar se cae en CloudKit al abrir. `-qa.bancoConectar 1` vuelve a conectar otro
  banco en cada arranque (el argumento manda sobre lo guardado): para volver a mirar, lanzar sin él.
- **LinkKit y el sandbox:** `swift package`/`xcodebuild` no bajan binarios desde el sandbox de Claude. Se bajó el zip con
  `curl` a la caché de SwiftPM (`~/Library/Caches/org.swift.swiftpm/artifacts/https___github_com_plaid_plaid_link_ios_releases_download_7_5_0_LinkKit_xcframework_zip`,
  comprobando el checksum del Package.swift de LinkKit) y desde ahí resuelve solo.
- **Falta:** probar en producción con un banco real y con Iniciar sesión con Apple (el proveedor Apple de Supabase Auth ya está encendido, Client ID `com.chirogra.app`: un token falso da «Bad ID token»), el diseño del canvas, textos en inglés en el catálogo,
  borrar la cuenta en Ajustes (con la revocación del token de Apple), extractos, privacidad y tienda.

## Decisiones del usuario (5-dic)

| Tema | Decisión |
|---|---|
| Plan con banco | **«Chirogra + Bank» a $34.99 al mes** (el normal, $29.99 desde el 9-dic). Tope interno de **10 bancos conectados** (Items de Plaid) por persona. |
| Plan de contadores ($99.99) | **Incluye el banco**, con tope de **25 bancos conectados** en total entre todas sus empresas. |
| Quién es quién en el servidor | **Iniciar sesión con Apple**, solo para quien encienda el banco; los demás siguen sin cuenta. Es la verificación en dos pasos declarada a Plaid (el Apple ID la exige). |
| Buzón | **Sin buzón** (cambia PLAN-2.0): el servidor no guarda movimientos. Guarda la llave del banco cifrada (Vault) y el cursor de Plaid; al sincronizar, pide a Plaid lo nuevo y se lo pasa directo a la app, que lo escribe en los libros. |

Costo de Plaid con estos topes (PLAN-2.0 §8): $0.30 por banco conectado al mes; un negocio típico, ~$0.60–2.40. Con
$34.99, tras el 15 % de Apple quedan ~$4.25 más que con el plan normal de $29.99 (eran ~$8.50 con el de $24.99). Peor
caso del contador: 25 × $0.30 = $7.50.

## Cómo queda armado

```
 iPhone / iPad / Mac                                   Supabase «Chirogra» (us-west-2)
 ┌──────────────────────────────┐   sesión de       ┌─────────────────────────────────────┐
 │ Iniciar sesión con Apple ────┼── Supabase Auth ─►│ auth.users                          │
 │                              │                   │ banco.conexiones (sin movimientos): │
 │ Conectar: Link (iPhone/iPad) │ ◄── link_token ── │   item, banco, estado, cursor,      │
 │   o navegador (Mac)          │                   │   llave → vault.secrets (cifrada)   │
 │                              │ ── sincronizar ─► │ función `banco` ── Plaid ──►        │
 │ Escribe BankTransaction en   │ ◄─ altas/cambios/ │   /transactions/sync                │
 │ los libros (iCloud reparte)  │     bajas+cursor  │                                     │
 │ y confirma el cursor ────────┼─── confirmar ───► │ cursor := nuevo                     │
 └──────────────────────────────┘                   └─────────────────────────────────────┘
```

### Sincronizar sin buzón y sin duplicar

El cursor de Plaid lo guarda el servidor, pero **solo avanza cuando la app confirma** que escribió lo recibido:

1. `sincronizar(conexión)`: el servidor toma un **turno** de esa conexión (`turno` + `turno_hasta`, 2 minutos), llama a
   `/transactions/sync` desde el cursor confirmado hasta `has_more = false` (con el reintento de
   `TRANSACTIONS_SYNC_MUTATION_DURING_PAGINATION` desde el cursor inicial, como Tamio) y devuelve las altas, cambios y
   bajas, los saldos de las cuentas y el cursor nuevo. **No lo guarda todavía.**
2. La app escribe en los libros (`BankTransaction` con `sourceRaw = plaid`, `externalID = transaction_id`) y guarda.
3. `confirmar(conexión, turno, cursor)`: el servidor guarda el cursor nuevo y suelta el turno.

Si la app se cae entre 2 y 3, el turno caduca y la siguiente sincronización repite desde el cursor viejo: la app ya
salta lo que tiene (mismo `externalID` en la misma cuenta). Si otro aparato pide sincronizar con el turno tomado,
recibe «otro aparato está trayendo los movimientos» y los verá llegar por iCloud. Después de confirmar, otro aparato
pide desde el cursor nuevo: no recibe otra vez lo mismo aunque iCloud aún no le haya traído lo del primero. Por si
acaso, al importar de iCloud se quitan los duplicados de Plaid (mismo `externalID` y cuenta; se queda el revisado o el
más antiguo).

**Solo movimientos asentados** (decisión técnica, como QuickBooks): los pendientes no entran; cuando el banco los
asienta llegan como alta con otro id. Las bajas de Plaid quitan el movimiento solo si sigue «Por revisar»; si ya se
registró, se queda y se apunta en la bitácora.

Sin webhook en la primera entrega: la app sincroniza al abrir Banca, al tirar para actualizar y como mucho cada pocas
horas en segundo plano. Recién conectado, Plaid tarda en traer el historial (`transactions_update_status` =
`NOT_READY`): la app enseña «El banco está preparando tus movimientos» y vuelve a intentar.

### Conectar

- **iPhone y iPad:** LinkKit por SPM (`https://github.com/plaid/plaid-link-ios-spm`, como Tamio 7.2.0). OAuth con el
  universal link `https://chirogra.com/plaid-oauth` (página y `apple-app-site-association` ya publicados en `main`,
  `b0d14fe`): `applinks:chirogra.com` en los permisos de iOS y el secreto `PLAID_REDIRECT_URI`. LinkKit vuelve solo.
- **Mac (nativa, sin LinkKit):** Hosted Link como Tamio para Mac: el servidor crea el `link_token` con `hosted_link`,
  la Mac abre la URL en el navegador y una hoja «Termina de conectar en el navegador» pregunta cada 3 s con
  `/link/token/get` hasta tener el `public_token`. **Mejora sobre Tamio:** el `link_token` pendiente se guarda con la
  persona y solo esa persona puede terminarlo. Probar un banco OAuth de verdad desde la Mac antes de darla por buena
  (Tamio solo lo probó en sandbox).
- **Cuentas:** solo cheques, ahorro y tarjeta de crédito (`account_filters` al conectar, nunca en modo actualizar, y otra
  vez al recibir). Al conectar, cada cuenta de Plaid se ata a una cuenta de los libros (una existente del mismo tipo o
  una nueva con el nombre y los 4 últimos dígitos) o se deja fuera.
- **Desde cuándo:** cada cuenta lleva una fecha «Traer desde». Por defecto, el día siguiente al último movimiento
  importado (CSV/OFX) de esa cuenta, o el 1 de enero del año si no hay ninguno. Así no se duplica lo que ya se importó a
  mano. Se piden a Plaid 730 días (no cuesta más) y la app descarta lo anterior a la fecha.
- **Volver a entrar al banco** (`ITEM_LOGIN_REQUIRED`, `PENDING_EXPIRATION`, `PENDING_DISCONNECT`): modo actualizar de
  Link con la llave, sin productos ni `account_filters`.
- **Desconectar:** `/item/remove` (tolerante a `ITEM_NOT_FOUND`/`INVALID_ACCESS_TOKEN`), se borra la llave del Vault;
  lo traído se queda en los libros. Si falla algo después de intercambiar el `public_token`, también `/item/remove`
  (que Plaid no cobre un banco que Chirogra no tiene).

### Saldos y extractos

- **Saldo:** el que trae cada sincronización (`accounts[].balances`, sin costo). Se enseña en la cuenta y en la
  conciliación («Saldo según el banco»). `/accounts/balance/get` ($0.10) solo si la persona lo pide al conciliar.
- **Extractos (Statements):** segunda parte de la 1.5. Comprobar en la documentación de Plaid cómo se piden en Link sin
  que deje fuera a los bancos que no los dan, y su costo ($0.50 por extracto). Se bajan solo cuando la persona los pide
  desde la conciliación de ese mes, y se guardan en los libros (`BankStatementDocument`).

### Quién puede

Cada acción de la app lleva la sesión de Supabase (Iniciar sesión con Apple) y, para conectar y sincronizar, la compra
firmada vigente (`apple.ts` del asistente): `com.chirogra.app.banco.mensual` (tope 10) o
`com.chirogra.app.contador.mensual` (tope 25). Sin plan vigente no se conecta ni se sincroniza; lo ya traído se queda.
**Pendiente de decidir:** qué pasa con los bancos conectados de quien deja de pagar (Plaid sigue cobrando $0.30 al mes
por cada uno). Propuesta: a los 30 días sin plan, el servidor los desconecta y se avisa antes en la app.

**El asistente también** tiene que aceptar `com.chirogra.app.banco.mensual` (`PRODUCTOS` de `asistente/apple.ts`): si
no, quien compre el plan con banco se queda sin asistente.

## Servidor (`servidor/supabase`)

- **Migración `banco`** (esquema fuera de la API de datos, como `asistente`):
  - `banco.conexiones`: `id`, `usuario` (id de `auth.users`), `empresa` (el `Company.id` de los libros, para el panel
    del contador), `ambiente` (`sandbox`/`production`), `item_id`, `llave` (id del secreto en `vault.secrets`),
    `institucion_id`, `institucion`, `estado` (`activa`, `pide_login`, `desconectada`), `error`, `cursor`,
    `historial` (`trayendo`, `inicial`, `completo`), `turno`, `turno_hasta`, `creada`, `sincronizada`.
  - `banco.enlaces`: `link_token` pendiente, `usuario`, `conexion` (en modo actualizar), `creado` (se borran a la hora).
  - Sin movimientos ni cuentas de Plaid: las cuentas viajan en cada respuesta.
- **Función `banco`** (`verify_jwt = false`; comprueba ella la sesión con las llaves públicas ES256 del proyecto,
  `/auth/v1/.well-known/jwks.json`): acciones `enlace`, `conectar`, `terminar-navegador`, `sincronizar`, `confirmar`,
  `saldo`, `desconectar`, `conexiones`, `borrar-cuenta`; y `conectar-prueba` solo en sandbox. Errores con `codigo`
  estable que la app traduce.
- **Dos juegos de llaves** (lección de Tamio): `PLAID_CLIENT_ID`, `PLAID_SECRET_PRODUCTION`, `PLAID_SECRET_SANDBOX`. Cada
  conexión recuerda su ambiente. Las pruebas de la app Debug mandan `x-chirogra-prueba` (secreto `BANCO_PRUEBA`) y
  trabajan en sandbox con un usuario de pruebas.
- **Borrar la cuenta** (prometido a Plaid y exigido por Apple con Iniciar sesión con Apple): `/item/remove` de cada
  banco, borrar llaves y filas, revocar el token de Apple (necesita una llave de «Sign in with Apple» del portal de
  desarrollador) y borrar el usuario de Auth.

## App

- **Esquema 7 (solo añadir modelos, sin tocar los del 6):** `Account` tiene relaciones y cambiarla arrastraría otras
  clases, así que la parte del banco va en modelos nuevos, sin relaciones (como la agenda):
  - `BankConnection`: el banco conectado (id del servidor, institución, estado, última sincronización).
  - `BankFeed`: cada cuenta de Plaid y la cuenta de los libros a la que va (`plaidAccountID`, nombre, máscara, tipo,
    `accountID`, `importFrom`, saldo actual y disponible con su fecha).
  - `BankStatementDocument`: el PDF de un extracto (cuenta, periodo, `@Attribute(.externalStorage) data`).
  - `BankTransaction` no cambia: `sourceRaw = plaid` ya existe, el comercio va en `payee`.
  - Pasan por la copia de seguridad (`scripts/gen-backup.py`), «Borrar todo», `FrozenSchemaTests` y `MigrationTests`;
    `-qa.esquemaCloudKit 1` y el usuario despliega a Producción antes de subir el primer build con el 7.
- **`PlaidBankSource`** (ChirograCore): de lo que devuelve el servidor a `BankStatementLine` (importe con el signo al
  revés: en Plaid positivo = sale), con pruebas. Lo demás (reglas, coincidencias, «Por revisar», conciliación) no cambia.
- **Pantallas** (diseño del usuario en Claude Design, encargo en `DISEÑO-1.5.md`): Banca › Conectar banco
  (consentimiento, Iniciar sesión con Apple, Link), elegir cuentas y «Traer desde», estado de cada banco (al día,
  trayendo, pide volver a entrar, sin plan), desconectar, plan «Chirogra + Bank» en la hoja de planes, Ajustes › Cuenta
  de Chirogra (cerrar sesión, borrar la cuenta).

## Orden de trabajo

1. **Servidor en sandbox:** migración, función `banco`, probada con `conectar-prueba` (First Platypus) y `curl`.
2. **Datos:** esquema 7, `PlaidBankSource`, escribir lo sincronizado y confirmar; pruebas.
3. **Iniciar sesión con Apple** en la app (iPhone, iPad, Mac) contra Supabase Auth.
4. **Conectar en el iPhone y el iPad** (LinkKit), luego **en el Mac** (navegador); sincronizar, volver a entrar,
   desconectar. Con el diseño del usuario.
5. **Plan «Chirogra + Bank»** en StoreKit (archivo local y App Store Connect) y en el asistente.
6. **Extractos** y saldo al momento.
7. **Antes de abrir Link a clientes reales** (prometido a Plaid): privacidad con el banco y Plaid publicada en
   chirogra.com/privacy y /privacidad, borrar la cuenta desde la app, App Privacy de la tienda con los datos del banco
   (información financiera y correo, ligados a la persona, sin rastreo), guía y textos de la tienda.
8. QA completa, esquema 7 a Producción, build y envío.

## Lo que le toca al usuario

Los puntos 1, 2 y 3 los HIZO el 5-dic (noche).

1. **Supabase › Edge Functions › Secrets:** `PLAID_CLIENT_ID`, `PLAID_SECRET_SANDBOX`, `PLAID_SECRET_PRODUCTION` (del
   equipo «Chirogra» de Plaid, no del de Tamio) y `BANCO_PRUEBA` (lo genera Claude en un archivo). Más tarde
   `PLAID_REDIRECT_URI` = `https://chirogra.com/plaid-oauth`.
2. **Supabase › Authentication › Sign In / Providers › Apple:** encenderlo con Client IDs = `com.chirogra.app` (para
   iniciar sesión desde la app no hacen falta el Secret Key ni los demás campos).
3. **Plaid › Developers › API › Allowed redirect URIs:** que esté `https://chirogra.com/plaid-oauth` (antes de poner
   `PLAID_REDIRECT_URI`; al revés, Plaid rechaza crear el `link_token`).
4. **App Store Connect:** suscripción nueva `com.chirogra.app.banco.mensual`, «Chirogra + Bank», $34.99 al mes, en el
   grupo «Chirogra» entre el de contadores (arriba) y el mensual.
5. **Antes de publicar:** llave de «Sign in with Apple» (.p8) del portal de desarrollador para revocar al borrar la
   cuenta, y desplegar el esquema 7 a Producción.
