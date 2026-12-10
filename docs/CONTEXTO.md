# Chirogra: contexto para retomar en otro chat

Estado de Chirogra al **25 de noviembre de 2026**. **Para empezar rápido, lee primero
[RESUMEN-PARA-SEGUIR.md](RESUMEN-PARA-SEGUIR.md)** (estado, tabla de builds y lo siguiente); luego este, entero. El diseño técnico está en
[DISEÑO.md](DISEÑO.md), el sistema visual y los argumentos de QA en [REDISEÑO-NATIVO.md](REDISEÑO-NATIVO.md) (§5), los
datos en [DATOS-V4.md](DATOS-V4.md) (y [DATOS-V2.md](DATOS-V2.md)), la fase 2 en [PLAN-FASE2.md](PLAN-FASE2.md) y la
ficha de la App Store en [APP-STORE.md](APP-STORE.md). Aquí van el estado, lo pendiente, las decisiones del usuario, lo
aprendido y cómo se trabaja. **Al usuario se le habla siempre en español.**

El historial día a día (builds 2 a 21, pruebas, guiones) se quitó el 9-nov para que este archivo no crezca: está en git
(`git show 0f7bb1e:docs/CONTEXTO.md`) y en los mensajes de los commits.

## Dónde nos quedamos (empieza aquí)

**Resumen al 30-nov:** `version-1.4` unida a `main` y la web de la 1.4 publicada (guía con capturas nuevas,
privacidad con el asistente); el asistente con los bloques del icono, sin build todavía (va en el 72). Capturas de
la tienda de la 1.4 en el escritorio. Detalle en RESUMEN, «Último chat».

**Resumen al 25-nov:** **1.3.0 en la tienda** (build 64). Plaid aprobó producción para el equipo «Chirogra» (24-nov).
Orden: 1.4 (agenda, asistente, impuestos estimados) → 1.5 (Plaid) → 2.0 (contador, Stripe, nómina). Esperando los
informes de los testers del 65. Detalle en RESUMEN, «Último chat».

**Resumen al 23-nov** (lo de debajo es el detalle y la historia):
- **Último build: 65 (1.3.0)**, subido iOS y macOS el 23-nov (`00ace74`): auditoría técnica (base caja con notas de
  crédito, suma SHA-256 en las copias, aviso de iCloud en local, saldos rehechos tras sincronizar, importes en 128 bits)
  y pruebas de interfaz del iPhone (`scripts/interfaz.sh`). **64** (21-nov noche): icono «chirogra pencils».
- **1.0 aprobada el 22-nov con el build 15; 1.3.0 (iOS y macOS) en revisión con el build 64** y la suscripción de
  contadores. `version-1.3` empujada el 23-nov con Actions en verde; `main` en `83b1db4` (web), sin cambios.
- Capturas `00-bienvenida.png` de la tienda rehechas con el icono nuevo (23-nov).

**Resumen al 21-nov (tarde):**
- **Último build: 61 (1.3.0)**, subido iOS y macOS el 21-nov (`8dbdd3b`): campos de varias líneas con aire y el detalle
  gris en la misma línea en el iPad. **60** (21-nov): iPad más consistente (Conciliación y Reglas con lista y detalle,
  repaso de diseño de las 27 secciones, detalles a 720 pt y reportes a 820 pt **centrados**) y **recorrido de la primera
  vez en el iPad**. **59** (21-nov): **anular un cobro** (`Bookkeeper.voidPayment`; anulado = asiento revertido, sin
  cambio de esquema). **58**, **57** y **56** (21-nov, mañana): Clientes e «Idioma», botones del recibo, informe de Eric y
  repaso visual del iPhone. Detalle en RESUMEN, «Último chat» y «Lo siguiente».
- `version-1.3` con el 61 y su resumen; `main` en `83b1db4` (web), sin cambios.
- iPhone del usuario con TestFlight (59); **iPad con el Debug del código del 61** (Producción). En ese Debug la hoja de
  planes sale al abrir: el uso libre empezó el 10-nov (lo comparten los aparatos por iCloud, `freeUse.start`) y el Debug
  usa otra tienda de prueba sin su suscripción de TestFlight. No es un fallo.
- El usuario está revisando el **iPad** pantalla por pantalla y manda capturas: lo siguiente probablemente sea más de eso.

**Resumen al 18-nov:**
- **Último build: 52 (1.3.0)**, subido iOS y macOS el 18-nov (`5643a27`): el recorrido vuelve a salir al borrar los
  datos de ejemplo y la bienvenida dice «Sin cuenta ni contraseña». **51** (17-nov): recorrido de la primera vez en cada
  pestaña del iPhone (`DesignSystem/Recorrido.swift`). **50** (17-nov): aviso de iCloud, cobro y precio de la factura.
  Detalle en RESUMEN, «Último chat» y «Lo siguiente».
- `version-1.3` empujada el 18-nov; `main` en `83b1db4` (web con «Kairogra»), sin cambios desde el 17-nov.
- Testers: Userbrain, Beta Family y UXtweak con el enlace público de TestFlight; el usuario asigna cada build al grupo.
- **Ojo al subir:** `xcodegen` quita la clave `ubiquity-kvstore-identifier` de `App/Chirogra.entitlements`; restaurarla
  con `git checkout` en el clon de subida (abajo, «Proyecto, subidas y aparatos»).

**Resumen al 16-nov:**
- **16-nov tarde: builds 47 y 48 subidos** (iOS y macOS) tras dos tests de Userbrain: el alta ya no se vacía al volver a
  la app (47); precio de la factura del iPhone en su fila, «Guardar borrador» con texto e Inicio con cifras en color
  (48). El usuario **está probando el 48**. **Build 49 anotado:** avisar antes de emitir una factura de $0, más lo que
  digan los testers del 48. Detalle en RESUMEN, «Último chat» y «Lo siguiente».
- `version-1.3` en `f99bd71` y `main` en `c5f687d`, las dos empujadas el 16-nov.
- **16-nov: limpieza con 5 agentes** (código muerto, duplicados, 170 textos sin uso del catálogo) unida a `version-1.3`
  y `main`, sin cambios de comportamiento (346 pruebas, 25 pantallas del Mac iguales píxel a píxel), más el orden
  estable de las tasas en Reportes › Sales tax. Detalle en RESUMEN, «Último chat». Sin build nuevo.
- **Último build: 48 (1.3.0)**, subido el 16-nov. **46** (15-nov): tabla de Clientes del iPad sobre gris. **45**
  (14-nov): icono χρ (abajo, «Ícono» en «Decisiones del usuario»).
- La **1.0** quedó **aprobada el 22-nov con el build 15**, y el mismo día el usuario **envió a revisión la 1.3.0 con el build 64** (iOS y macOS) y la suscripción «Chirogra para contadores»; al aprobarla, **directo la 1.3** con un «What's New» de 1.1 + 1.2 + 1.3 y el
  plan de contadores en el envío.
- iPhone y Mac del usuario con el código del 45 (Producción); el 46 sin instalar; el iPad sin instalar desde el 41.
- Plan de la 2.0 en [PLAN-2.0.md](PLAN-2.0.md); código cuando la 1.3 esté en la tienda.
- El 14 y el 15-nov dos chats trabajaron a la vez en `version-1.3`: antes de tocar nada, `git fetch` y mirar
  `git log origin/version-1.3 origin/main`.

- **`main` lleva todo** (fase 2 sin servidor unida el 9-nov, merge `6f745a4`) y está empujado. El 9-nov se borraron
  las worktrees y ramas locales de los agentes y `fase2-integracion` (todo estaba ya en `main`); en GitHub sigue
  `origin/fase2-integracion`, igual que lo unido.
- **Rama `version-1.2`**: la 1.2 entera (último build 43); ya está dentro de `main` y de `version-1.3`. La 1.1 está
  en el commit `e56f45c` (build 30).
- **Versiones en App Store Connect:**
  - **1.0: APROBADA el 22-nov con el build 15** (aviso del usuario; el 15 ya trae el arreglo de iCloud de la 1.0.1, así
    que la 1.0.1 sobra). Historia: el 7-nov se envió a revisión con la suscripción «Chirogra monthly» y su grupo. Apple la
    **rechazó** porque la descripción no tenía el enlace a las condiciones de uso (EULA). El 9-nov el usuario la
    **reenvió** con el **build 11** (en revisión esa noche): descripción completa con «Privacy Policy: …» y «Terms of Use: …» al final (en/es,
    iOS y macOS; texto en APP-STORE.md) y «Chirogra monthly» en el envío; **el plan de contadores NO va en la 1.0**.
    El aviso «Newer Build Available» es normal: se pulsa Submit.
  - **Decisión del 13-nov: cuando Apple apruebe la 1.0 se envía directo la 1.3** (su último build, probado antes en
    TestFlight), sin pasar por la 1.0.1, la 1.1 ni la 1.2: el build de la 1.3 ya lo lleva todo. Hace falta un «What's
    New» que junte 1.1 + 1.2 + 1.3 (se prepara entonces) y el plan de contadores en el envío. Lo de abajo sobre la
    1.0.1, la 1.1 y la 1.2 queda como referencia.
  - **1.0.1 (build 15): enviarla en cuanto Apple apruebe la 1.0.** El build 11 tiene el fallo de iCloud en Producción
    (no sincroniza nada; ver «Lo aprendido») y el 15 lo arregla. Crear la versión 1.0.1 (iOS y macOS), elegir el build
    15, notas: «La app del Mac recibe al momento los cambios de tus otros aparatos; un aparato nuevo trae tus libros de
    iCloud sin pedir el alta».
  - **1.1.0 (builds 16 a 21, TestFlight):** la fase 2 entera. El **21** (`467cdcf`) lo prueba el usuario; el **22** (`3662619`, subido
    el 10-nov para iOS y macOS) lleva además la bienvenida en carrusel (abajo). **Toda la fase 2 va en la 1.1** (decisión del
    9-nov: no se esconde nada para 1.2/1.3), con el plan de contadores en el envío. Lista en el **build 30**.
  - **1.2.0 (builds 31 a 40, TestFlight):** lista en el **build 41** (38: arreglos de la QA de Hudson; 39: pestañas y favoritos del iPhone; 40: Seguridad aparte, «Mover dinero» y el resto de Hudson; 41: icono nuevo, la χ cursiva; abajo, «C»). Se envía cuando esté aprobada la 1.1.
    **Build 42 subido el 13-nov para iOS y macOS** (`36c85ad`; abajo, «Build 42»).
    **1.3.0: build 46 subido el 15-nov para iOS y macOS** (`786f6fa`, rama `version-1.3`): la tabla de Clientes del iPad
    sin fondo blanco propio (`.scrollContentBackground(.hidden)` en `ClientsView.table`), sobre `Palette.background`.
    **Build 43 subido el 13-nov (noche) para iOS y macOS** (`809bb88`): iconos de color en las subsecciones de la barra lateral (Mac e iPad,
    `SidebarItem.systemImage`/`color`; decisión del usuario entre Tinta y colores) y la hoja de planes del Mac:
    «Restaurar compras» y «Canjear código» como enlaces bajo el texto (`macStoreLinks`; StoreKit los apilaba en la franja
    fija de abajo y tapaban el segundo plan), 760 de alto (contadores 680). La hoja solo se abre sola con una empresa en
    solo lectura: para verla en un Mac sin empresas hace falta una compilación de un solo uso que la abra al arrancar.
- **Build 42 (13-nov): lo borrado no vuelve de iCloud.** El usuario vio volver empresas borradas. Los borrados sí viajan
  (comprobado en el historial de la base del Mac), pero un aparato que aún tiene los libros los vuelve a subir y CloudKit
  los toma por nuevos. Arreglo (`ChirograData/DeletedCompanies.swift`):
  - Cada empresa borrada (`deleteCompany`, `eraseAll`, y la sustituida al restaurar la copia de otra) se apunta en el
    almacén de **clave-valor de iCloud** (`NSUbiquitousKeyValueStore`, una clave `deletedCompany.<id>` por empresa; no
    toca el esquema de CloudKit). Permiso nuevo en los dos `.entitlements`:
    `com.apple.developer.ubiquity-kvstore-identifier = $(TeamIdentifierPrefix)$(CFBundleIdentifier)` (se firma solo).
  - `DeletedCompanies.sweep` borra lo que quede de esas empresas (la empresa y sus registros con su `companyID`, nunca
    los huérfanos): al abrir (`ChirograApp.init`), antes de cada pasada de `AppAutomations` (también en solo lectura) y
    al cambiar la lista en otro aparato (`didChangeExternallyNotification`). Solo con iCloud encendido
    (`DeletedCompanies.isEnabled`, lo fija `ChirograApp`).
  - Al abrir y al volver al primer plano, las automatizaciones esperan a la importación de iCloud (hasta 15 s,
    `SyncMonitor.waitForImport`): así un aparato atrasado recibe el borrado antes de escribir en esa empresa.
  - Restaurar la copia de una empresa borrada le da **ids nuevos** (sus ids cuentan como ocupados): si no, un aparato
    que aún la tuviera apuntada la borraría otra vez en todos.
  - **«Borrar todo y empezar de cero…»** (`Settings/StartOver.swift`) al final de Ajustes › iCloud y copias, solo con
    libros propios (con los de ejemplo sigue «Empezar con mi empresa»). Se confirma escribiendo BORRAR / DELETE; borra
    con `eraseAll`, vuelve al alta y, con iCloud, una hoja espera hasta 45 s a que suba el borrado
    (`SyncMonitor.lastExportStart`) o avisa de que se subirá con conexión. QA: `-qa.empezarDeCero 1|subiendo|listo|pendiente`.
  - Guía es/en: «Empezar de cero» / «Start over» y su entrada del glosario. «What's New» de la 1.2 con una línea más.
  - Medido: el barrido con 50 empresas apuntadas tarda ~0,13 s en el Mac (en disco, datos de ejemplo).
- **Bienvenida en carrusel (aprobada por el usuario el 10-nov en su iPhone; build 22):** opción B del canvas «Chirogra — Bienvenida»
  (https://claude.ai/artifact/PB4NmST2UPeAA3wTZFjres) en `Onboarding/WelcomeView.swift`. Sale sin empresas antes del
  alta (ajuste `welcome.seen`); «Crear mi empresa» → paso 1, que ya no lleva los datos de ejemplo ni el aviso de iCloud
  (pasaron a la última página; «Atrás» del paso 1 vuelve a ella). Botones en vidrio, no morados como el canvas.
  `-qa.bienvenida N` la abre en la página N; `-qa.muestra` y `-qa.alta` la saltan.
- **Esquema 4 desplegado a Producción** (8-nov). El build 20 se probó en Producción en el iPhone y el Mac del usuario
  (8-nov): sincronizan libros, clientes, empresas, banca y recibos. `/Applications/Chirogra.app` y la app del iPhone
  tienen esa compilación de prueba (Debug, entorno Production); instalar encima desde TestFlight conserva los datos.

**Siguiente (orden acordado el 10-nov; al día el 11-nov):**

*A. Ahora, mientras Apple revisa la 1.0 (todo entra en la 1.1, sin tocar el esquema de iCloud):*
1. Usuario: build 28 probado en TestFlight el 10-nov («With receipt» bien en inglés). Falta probar el **build 30**.
2. **Plan de contadores: COMPLETO en App Store Connect** (el usuario lo terminó el 10-nov: textos, disponibilidad,
   precio y nivel). Sin enviar a revisión: va **con la 1.1**, en el mismo envío.
3. **Panel de clientes: HECHO el 10-nov, en el build 23** (`5473946`, subido el 10-nov para iOS y macOS). Canvas «Chirogra — Panel de
   clientes» (https://claude.ai/artifact/46eihuFoKbh8RrMEvHHNxA), encargo en `docs/PANEL-CLIENTES.md`. Datos:
   `Bookkeeper.clientSummaries` (`ChirograData/Bookkeeper+Clients.swift`, pruebas en `ClientSummaryTests`): estado
   (urgente: sales tax vencido o a ≤ 7 días, o banco sin conciliar > 60 días; pendiente: banco por revisar, facturas
   vencidas, conciliación > 30 días o avisos), sales tax del último periodo sin pagar (o el del periodo en curso),
   la cuenta más atrasada en conciliar, cierre y último asiento. Pantalla: `ChirograUI/Clients/ClientsView.swift`
   (iPhone: tarjetas; iPad y Mac: `Table`; Mac: inspector y menú contextual). Navegación: `ClientsRouter` —
   `AppSection.clients` arriba en la barra lateral (se abre al arrancar), en el iPhone el panel tapa las pestañas
   al abrir e Inicio lleva «‹ Clientes»; «Todos los clientes» en el selector de empresa; cada pendiente cambia de
   empresa y abre su pantalla (`ClientRoute`, la recoge cada pantalla con `onClientRoute`). Existe con el plan para
   contadores o con más de una empresa. «Clientes» del panel es la clave `clients.title` («Clients»; el de Ventas
   es «Customers»). Decisiones del usuario: Clientes como pantalla principal del iPhone y filtros en cápsulas.
   Probado en simulador (iPhone: todas las rutas con una prueba de UI; iPad claro y oscuro) y copia del Mac.
4. **Reclasificar en lote: HECHO el 10-nov, en el build 24.** «Reclasificar gastos…» (`Expenses/ReclassifyExpensesView.swift`;
   menú «···» de Gastos en iPhone e iPad, «Reclasificar…» en la barra del Mac): categoría actual + periodo, gastos
   marcados, categoría nueva. `Bookkeeper.reclassifyExpenses` cambia solo las líneas de la categoría actual con
   `updateExpense` (reversión + asiento nuevo); los de periodo cerrado se cuentan aparte (`ReclassifyTests`). Los
   movimientos del banco ya categorizados no entran (crean gastos, que sí entran; los depósitos no).
5. **Arreglos menores: HECHOS el 10-nov, en el build 24.** Puerto Rico 10.5 % estatal comprobado (IVU 11.5 % = 10.5 +
   1 municipal, guías de 2026 de terceros); al cambiar el estado en Ajustes se crea su tasa
   (`Bookkeeper.stateChanged`, y pasa a predeterminada si la anterior era la estatal sola; `StateChangeTests`); los
   fallos de la tasa o del saldo de apertura tras crear la empresa salen en un aviso de la raíz (`SetupIssue`); el
   aviso 1099 del Mac solo cuenta a los que llegan al mínimo. Ya estaban: la nota «Todo se lee en este aparato» y el
   aviso de la primera lectura del recibo (también en el Mac). **No hecho:** el permiso de red del Mac solo hace falta
   para bajar la tabla de sales tax por código postal (`PostalTaxTableLoader.remoteURL`). **Resuelto el 11-nov (build
   36):** la tabla va dentro de la app y `remoteURL` sigue en `nil`, así que no hace falta.
6. Build 24 con 4 y 5 (`d7c2e0a`), subido el 10-nov para iOS y macOS.
6b. **QA con tres agentes (10-nov, iPhone, iPad y copia del Mac):** sin cierres; lo nuevo funciona; las cifras cuadran.
   **Build 25** (`f23f5a7`, subido el 10-nov para iOS y macOS) arregla: «+» de Inicio en solo lectura (ahora `whenWritable`); gráfica de Inicio (meses como
   categorías, par desde cero y desplazado: con fechas y `.position(by:)` salía corrida); «Por cobrar» de Ventas con
   filtro; ventana del Mac de 1242 pt (la nota de solo lectura con `fixedSize` vertical en la barra estrecha al crear
   la ventana); textos de la tienda con el idioma de la app; panel (columnas según el ancho, «Client», inspector y
   filtro, orden guardado y en el menú, búsqueda en Archivados, chip a la vista, plurales); «Añadir cliente» del Mac
   (un solo pie, sin repetir el nombre); mayúsculas en inglés de botones; presupuesto sin el año repetido; fecha de
   renovación; «6%». **Pendiente de la QA:** letra grande (cifras partidas en Impuestos, Plan de cuentas y Banca;
   panel del iPad), orden variable de las tasas en Impuestos, doble chevron del Libro mayor (Mac), buscador de Gastos
   cortado en inglés (Mac), controles de < 44 pt (botón del aviso de solo lectura), «Seguridad» abre lo mismo que
   «iCloud y copias», signo menos mezclado (− y -) y campana de Avisos que desaparece al abrirlos desde el panel.
   **Decisión del usuario del 10-nov (cambia la del 2-nov):** la tarjeta del mes de Gastos (Mac, iPhone e iPad) usa la
   base de Inicio y del estado de resultados (gastos + costo de ventas de los asientos, con las facturas de proveedor)
   y, si el mes las tiene, dice «Incluye $X de facturas de proveedor». Lo eligió viendo las dos versiones en el Mac.
   **Segunda tanda de la QA (10-nov, build 26 `eccaaa9`, subido para iOS y macOS, con lo anterior):** letra grande (Plan de cuentas
   y Banca en líneas, Impuestos uno debajo del otro y cifras en una línea, Empresas con «Ejemplo» debajo, títulos
   cortos de Reportes en el iPhone, panel en tarjetas en el iPad); tasas en orden estable (`stableOrder`: la mayor
   primero y luego por nombre); un solo chevron en el Libro mayor del Mac; «Buscar gastos» en el Mac; el aviso de
   solo lectura entero abre la suscripción y «Buscar en…» con 44 pt; «Seguridad» baja al bloqueo; signo «−» en todos
   los importes (`Int64.money`); el mensaje del carrusel reserva tres líneas. **Sin hacer, a propósito:** la campana de
   Avisos que desaparece al abrirlos (lo hace el sistema con la hoja que sale del botón), la barra de «Continuar» del
   alta en el iPad (vidrio normal del sistema), el selector Devengado/Caja con letra grande, textos cortados menores del
   Mac (los datos de ejemplo en inglés, hechos en el build 29). Informes completos de los agentes en el scratchpad de la sesión (no en el repo).
   **Build 27** (`7095e90`, subido el 10-nov para iOS y macOS): «Con recibo» del filtro de Gastos salía en español con la
   app en inglés (faltaba en el catálogo); `StringCatalogTests.enumLabelsAreInCatalog` exige ahora en el catálogo las
   etiquetas de los enums de `ChirograUI` (se traducen con `localizedTitle` y el compilador no las extrae).
   **Build 28** (`b379921`, subido el 10-nov para iOS y macOS): en el panel, la fila elegida pone en blanco estado, cifras de color y «LLC · Texas»
   (el rojo sobre Tinta no se leía) y las columnas Sales tax, Avisos y Última actividad ya no se cortan en el Mac
   ni Sales tax en el iPad vertical. Textos de la 1.1 (descripción, What's New, revisor) y capturas: APP-STORE.md.
   **Build 29** (subido el 10-nov para iOS y macOS): los datos de ejemplo salen en el idioma de la app («Rios Design &
   Build», «Aurora Café», «Workshop rent»…; `SampleTexts` en `SampleData.swift`), con las mismas cifras en los dos.
   La bienvenida pasa `Locale.app` (idioma de la app, no la región del aparato): antes, con la app en inglés y la
   región en español, todo salía en español, también el plan de cuentas. Comprobado en el simulador en los dos idiomas.
   **Build 30** (subido el 10-nov para iOS y macOS): en la tarjeta «Gastos deducibles» de Impuestos (`TaxesView.deductionsCard`),
   «Ver por línea» y «Exportar para mi contador…» van lado a lado solo si caben enteros (`ViewThatFits`); si no, uno
   debajo del otro. En inglés se partía en tres líneas en el iPad y se cortaba en el Mac. Capturas 05-impuestos (en) rehechas.

*B. Cuando Apple apruebe la 1.0:*
7. **Decidido el 13-nov:** enviar directo la 1.3 (su último build, probado en TestFlight) con un «What's New» que
   junte 1.1, 1.2 y 1.3 y el plan de contadores en el envío. No se envían la 1.0.1, la 1.1 ni la 1.2.
8. Capturas: las de la 1.1 (carrusel y panel) y las que hagan falta de la 1.2 y la 1.3; notas para el revisor juntas.

*C. 1.2, sin servidor pero con cambio de esquema (desplegar a Producción y probar, ver «Lo aprendido»).* **HECHA en
la rama `version-1.2`, empujada hasta el build 37** (detalle en [DATOS-V5.md](DATOS-V5.md); «What's New» y notas
para el revisor en APP-STORE.md, «Versión 1.2.0»). Esquema 5 (solo añade tres
textos), datos y pantallas, con 316 pruebas pasando. Vista en la copia del Mac y en el simulador del iPhone. **Esquema 5 desplegado a
Producción el 10-nov** (creado en Development con `-qa.esquemaCloudKit 1`, que ahora sale sin abrir los libros). Commit `084a042`.
**Probada en Producción en el Mac (10-nov):** la migración conserva todo (comprobado con una copia del respaldo) y la
empresa «Prueba 1.2 LLC» (`-qa.prueba12 1`) subió a iCloud sin errores con los campos nuevos. El usuario la vio llegar
entera a su iPhone con la 1.1 (10-nov). Empresa de prueba borrada desde el iPhone (el borrado
llegó al Mac en 90 s). **1.2.0 build 31 (`b4d04c5`) subido el 10-nov para iOS y macOS** a App Store Connect. No se
envía a revisión hasta que estén aprobadas la 1.0 y la 1.1. Ojo: instalar la 1.2 en un aparato pasa sus libros al
esquema 5, y la 1.1 ya no los abre.
**Build 32 (`0b4137d`, subido el 10-nov para iOS y macOS)**: la bienvenida del contador (opción A del canvas «Chirogra — Contadores»; DATOS-V5.md).
**Build 33 (`87e7a39`, subido el 11-nov para iOS y macOS)**: arreglos de la QA de la 1.2 con tres agentes (iPhone, iPad, copia del Mac). Lo más serio: en
iOS, un `TextField` dentro de un `LabeledContent` con el estilo de la app (`InkValueLabeledContentStyle`, valor en
`fixedSize`) solo toma el toque sobre su propio texto; `labeledField` pasa al estilo del sistema (Proveedor, Otro
motivo, Reglas, Conciliación). **Hecho después (build 37):** el mismo patrón en el descuento de la factura,
«Para» y «Asunto» de Enviar, el presupuesto (total y meses), el importe de las plantillas de asiento y el monto parcial
del Mac: `.fieldRow()` (`Components.swift`) les pone el estilo del sistema en iOS. Los `MoneyField` sueltos del
reembolso, la nota de crédito y el pago de sales tax llevan `labeledField` (en iOS no tenían etiqueta). Y «Devengado |
Caja» del iPhone pasa al menú «Base: …» con letra de accesibilidad (el segmentado cortaba «Devengado»). Comprobado con
toques de XCUITest en el iPad (asiento, Enviar, monto parcial, presupuesto: el campo toma el foco tocando la fila) y
capturas del iPhone con letra AX3. Decisiones del usuario (11-nov): la bitácora se queda en el idioma del
momento; las plantillas de asiento no se marcan como del contador; la reversión de un ajuste del contador sí.
**Build 34 (`ea8e881`, subido el 11-nov para iOS y macOS)**: «Saltar» de la bienvenida del iPhone y el iPad en cápsula
de vidrio (`.buttonStyle(.glass)`, `.capsule`): como texto suelto, el usuario no lo veía.
**Build 35 (`4d667f7`, subido el 11-nov para iOS y macOS)**: «Ocultar» / «Mostrar» en los «Primeros pasos» de Inicio
también cuando aún no hay movimientos (`@AppStorage("homeSetupStepsHidden")`, por aparato; QA
`-homeSetupStepsHidden YES`). Antes solo salía con movimientos.
**Build 36 (`08a6367`, subido el 11-nov para iOS y macOS)**: **sales tax por código postal dentro de la app**
(decisión del usuario del 11-nov, DATOS-V5.md «Tasas de ciudad por código postal»). `sales-tax-zip.json` es recurso de
`ChirograData` (27,583 ZIP, 34 estados, ~3 MB): 19 del Streamlined + TX, CA, IL, FL y NY con condado y ciudad; NJ, CT,
MD, MA, MI, IN, KY, ME, RI y DC solo con la del estado. Sale como sugerencia «aproximada» en el alta, en Ajustes y en
el cliente. `PostalTaxTableLoader` usa la más nueva entre la descargada y la que trae la app; `remoteURL` sigue en
`nil`, así que **no hace falta el permiso de red del Mac**. Se regenera **cada trimestre** con `scripts/tasas/`
(`descargar.sh` y `generar.py`) y un build nuevo. El buscador por dirección de Texas da 403 a las descargas
automáticas: no se rodea; se usa `city-rates.xlsx` (por ciudad). Pruebas: `PostalTaxTableTests` (320 en total).
**Build 37 (`bcf3776`, código en `e002ed1`, subido el 12-nov para iOS y macOS)**: las filas con campo que solo
tomaban el toque sobre la cifra (`.fieldRow()`), títulos en tres importes sueltos y «Base: …» en menú con letra de
accesibilidad (detalle arriba, en el build 33, «Hecho después»).
**Build 39 (`3d04c54`, código en `afeb040`, subido el 12-nov para iOS y macOS)**: **pestañas y favoritos a elección en
el iPhone** (decisiones del usuario del 12-nov: las dos cosas, Inicio fijo, por aparato). `Shell/PhoneShortcuts.swift`:
`PhoneTool` (catálogo de herramientas: Ventas, Gastos, Banca, Todos los reportes y cada reporte, Impuestos, Tasas,
Deducibles, Plan de cuentas, Diario, Libro mayor, Cierre, Bitácora, Empresas; lo de Ajustes se queda solo en Más) y
`PhoneShortcuts` (ids separados por comas en `@AppStorage`: `phone.tabs`, por defecto `sales,expenses,banking`, máx. 3;
`more.favorites`). La pestaña del `TabView` es ahora un `String` (`home`, id de la herramienta, `more`). «Más ›
Personalizar» abre `CustomizeTabsView` y `CustomizeFavoritesView` (lista en edición como «Personalizar controles»: lo
puesto con − y asa, el resto con +; dibujo de la barra arriba). `MoreRow(tool:)` añade el menú de pulsación larga
(«Añadir a Favoritos», «Poner en la barra»). Rutas del panel: si Ventas o Banca no están en la barra, `follow` va a Más
y `MoreView` empuja la pantalla, que recoge la ruta. «Balance» y «Flujo» como nombres cortos de pestaña. QA:
`-phone.tabs journal,taxes,report.income` fija la barra al arrancar (dominio de argumentos: mientras esté, no se
guarda lo que se cambie). **Sin comprobar:** VoiceOver de verdad en el signo menos (XCUITest lo ve como «Reordenar
Eliminar», sin el nombre).
**Build 40 (`201e886`, código en `a4cb5fb` y `a2fe01e`, subido el 12-nov para iOS y macOS)**: lo que quedaba de la QA de Hudson y **Seguridad separada** (el usuario
vio que «iCloud y copias» y «Seguridad» de Más abrían la misma pantalla y pidió «separarlas de verdad»).
`SettingsPage.security` y `SecurityView` (bloqueo con Face ID o Touch ID y si está fijada la contraseña de cierre);
`ICloudAndBackupsView` (iCloud, suscripción, copias) sustituye a `DataAndSecurityView`; en iPad y Mac son dos páginas
de Ajustes. **Mover dinero** (H03, `Accounting/MoveMoney.swift`): en el «+» de Inicio del iPhone, en la barra de Inicio
del iPad y el Mac y en la ficha de cada cuenta de dinero de Banca (`LedgerView` y la tabla ancha del iPad); abre las
plantillas de siempre con las cuentas puestas (`JournalEntryEditorView(shortcut:)`, hoja titulada «Mover dinero»;
«Pagar la tarjeta» = traspaso con la tarjeta de destino). Ficha de la cuenta en llano (H24): «Entró / Salió» (tarjeta:
«Pagos / Cargos»), salvo con el plan para contadores. Cobro mayor que el saldo o de $0 dice «Máximo $X (saldo
pendiente)» (H11). La vista previa de importar dice «N ya importados · M nuevos» y no deja importar si no hay nuevos
(H12, `alreadyImportedCount`). El ZIP del alta propone el estado (H13, `PostalState`: la tabla y, si no, los prefijos
del USPS) y los ejemplos ya no son de Texas. La bitácora resume «Gasto reclasificado: … · Categoría: A → B» (H20). La
factura con cobros muestra «Editar» y «Anular» desactivados con el motivo (H21). Pruebas: `Build40Tests` (338 en
total).
   **1.3.0 (rama `version-1.3`, 13-nov noche, build 44 subido iOS y macOS):** lo que quedaba de la QA de Hudson.
   - **H04** (`7825510`): en el iPhone, «‹ Octubre de 2026 ›» bajo Mes · Trimestre · Año en Resultados, Flujo y Sales
     tax; las flechas cambian de periodo (la derecha se apaga en el actual) y tocar el nombre abre «Desde / Hasta»
     (decisión del usuario entre flechas y selector de fechas, con muestra). `periodOffset` en `ReportsView`;
     `-qa.periodoAtras N`, `-qa.periodoFechas 1`.
   - **H19** (`9ea88eb`): el paquete del contador trae «Antigüedad por cobrar/pagar» y «Conciliaciones» (CSV y PDF, con
     las partidas sin conciliar en página aparte); `ReconciliationReport` (ChirograCore) y
     `Bookkeeper.reconciliationReport`. La antigüedad sale con el saldo que había a la fecha (el de hoy más lo cobrado o
     pagado después), también en el reporte de Antigüedad con «Al» pasado; en un periodo sin terminar, el paquete corta
     en hoy. El CSV de resultados lleva el código de cuenta.
   - **H22** (`79e8272`): etiquetas de VoiceOver en las fichas de cliente y proveedor; en la factura del iPad «Impuesto,
     línea 1» con su valor, el impuesto con la tasa elegida, producto y precio con su línea; `MoneyField` usa su título
     como etiqueta. Comprobado con el árbol de accesibilidad en los simuladores.
   - **H23: no se reproduce** (13-nov): CPU en reposo 0,0 % en Gastos (igual que Inicio, Ventas y Banca) y con XCUITest
     cada toque en Gastos, Por pagar y Recurrentes tarda 1–2 s, como en las demás pestañas. Sin cambios.
9. Asientos de ajuste marcados como del contador: hecho (`EntrySource.accountantAdjustment`).
10. Bitácora de cambios: hecho (aparato y antes/después; Contabilidad › «Bitácora de cambios»).
11. Banca: dividir y motivo al excluir: hecho (canvas `BancaRevisar`).

*D. 2.0, con servidor:* **plan escrito el 13-nov en [PLAN-2.0.md](PLAN-2.0.md)**, con las decisiones del usuario en la
tabla del principio. Se programa cuando la 1.3 esté en la tienda.
12. **Híbrido:** los libros siguen en iCloud; Supabase (proyecto aparte del de Tamio) guarda los tokens, las
    invitaciones y un buzón que la app recoge y escribe en los libros.
13. **Plaid solo lectura** (Transactions, Balance y Statements desde el inicio). **Equipo nuevo «Chirogra» en el panel
    de Plaid**, no el de Tamio (claves, cobro, nombre y logo propios), con su acceso a producción, Statements pedido
    aparte y el registro OAuth con los bancos grandes; las respuestas del cuestionario de Tamio sirven de base.
14. **El contador entra gratis desde la app** compartiendo la empresa por iCloud (CKShare), con permisos que elige el
    cliente (ver, ver y preguntar, editar). Lo primero es una prueba de concepto: SwiftData no comparte.
15. **Stripe Connect** sin comisión de Chirogra; **nómina** con Gusto Embedded o Check (base + por empleado). Todo sale
    junto en la 2.0; plan «Chirogra + Banco» con el precio según los costos. Solo EE. UU.
16. **Trámites que el usuario puede empezar ya:** Plaid (equipo, producción, Statements), cotizaciones de Gusto
    Embedded y Check, perfil de plataforma en Stripe Connect.

*Fijo cada año:* actualizar el mínimo del 1099-NEC (`Form1099.swift`, `inflationAdjusted`).

## Pendiente menor y sin comprobar

- Sin decidir: quien tenga libros en la 1.0 con iCloud apagado y estrene otro aparato con la 1.0.1 ve el alta; el aviso
  `OtherDeviceSection` del alta le dice que encienda iCloud en el primero.
- **1099-NEC:** la tabla `inflationAdjusted` de `ChirograData/Form1099.swift` ($600 hasta 2025, $2,000 desde 2026) hay
  que **actualizarla cada año** cuando el IRS publique la cifra.
- Sin comprobar: VoiceOver de verdad y letra grande; correo real (`MFMailComposeViewController`, `NSSharingService`);
  logo desde Fotos; un cargo automático que se cobre solo al vencer; registrar y revertir un asiento en pantalla en el
  Mac; si el botón de idioma del alta abre la página de Chirogra en Ajustes o la raíz.
- **No construido a propósito (espera al servidor):** Plaid, Stripe Connect, sales tax exacto por dirección, usuarios y
  permisos, «Vista por el cliente», nómina ([PLAN-2.0.md](PLAN-2.0.md)).

## Estado de las cuentas y servicios

- **App Store Connect:** app «Chirogra» (iOS + macOS, English (U.S.), bundle `com.chirogra.app`, Apple ID 6830687358,
  SKU CHIROGRA-001). Suscripción `com.chirogra.app.mensual` («Chirogra monthly», grupo «Chirogra», 1 mes, 2 semanas
  gratis). Categoría, «Data Not Collected», 4+ y notas de revisión en APP-STORE.md. Capturas en el escritorio del
  usuario («Chirogra – capturas App Store»; en el Mac se captura a 1624×986 y se compone en 2880×1800).
- **iCloud:** contenedor `iCloud.com.chirogra.app` (App ID `com.chirogra.app` con iCloud + Push). Esquema 5 en Producción (10-nov; la 1.1 usa el 4).
  En Producción quedan datos de ejemplo de las pruebas: se borran con «Empezar con mi empresa».
- **Web:** https://chirogra.com, GitHub Pages desde `sitio/` de `main` (workflow «Sitio», se publica al empujar).
  Dominio del usuario en Cloudflare, DNS «DNS only» (4 A y 4 AAAA de GitHub Pages, `www` CNAME →
  `ivanngarcia81.github.io`). Privacidad `/privacidad/` · `/privacy/`, soporte `/soporte/` · `/support/`, guía
  `/guia/` · `/guide/` (con glosario: al cambiar un menú de la app, ponerlo al día en los dos idiomas; al cambiar una
  pantalla, rehacer su captura).
- **Correo:** `soporte@chirogra.com` se reenvía al Gmail del usuario con Cloudflare Email Routing (activado el 9-nov;
  MX `route1-3.mx.cloudflare.net`, SPF y DKIM `cf2024-1` puestos por Cloudflare). Solo recibe: para enviar desde esa
  dirección haría falta otro servicio.

## Decisiones del usuario (no deshacer sin preguntar)

- **Precio:** plan normal mensual con 14 días gratis, **$29.99** (decisión del 9-dic; antes se pensaba en $24.99 los 3
  primeros meses de lanzamiento). Los suscritos conservan su precio. **Plan para contadores: $99.99 al mes** (9-nov; QuickBooks Online
  Accountant es gratis para el contador y cobra $38–$340 al mes por empresa cliente). Con el banco, plan
  «Chirogra + Bank» a $34.99 (decidido el 5-dic).
- **Suscripción vencida = solo lectura** (se ven los libros, copias, CSV y PDF; no se registra nada). «Canjear código»
  en Ajustes › Suscripción y en la pantalla de planes.
- **Empresas:** plan normal, 1; **plan para contadores, sin límite** (`CompanyLimits.accountant`). Las archivadas y la de
  ejemplo **cuentan**. Sin el producto de contador a la venta, el límite es 1. Al bajar de plan se conservan y usan
  todas. En TestFlight (sandbox) no hay límite, para probar. Una empresa pasa de un plan a otro con la copia
  `.chirogra`. El contador dentro de la app del cliente (caso B) espera al servidor.
- **Banca:** las reglas creadas desde la bandeja solo proponen; número de pendientes en la barra lateral; «Por revisar»
  arriba en el iPhone si hay pendientes. **Recibos:** tabla de sales tax de fuentes oficiales (SST, 24 estados); el
  lector se prepara al abrir la app. **Reportes:** presupuestos dentro de Reportes; el flujo de efectivo sigue la base.
- **Diseño:** rediseño nativo según el canvas (manda el canvas salvo lo de esta lista). Botón principal en vidrio sin
  relleno (`.glass`), nada de botones morados. Pestañas del iPhone: Inicio · Ventas · Gastos · Banca · Más (Reportes e
  Impuestos en «Más», Impuestos antes que Contabilidad). **Desde el 12-nov (build 39) el usuario elige las tres del
  medio** y sus favoritos de Más (Más › Personalizar); **Inicio y Más fijos**, guardado por aparato; esa barra es la de fábrica. Fila elegida de la columna maestro rellena de Tinta. iPad:
  maestro-detalle; Mac: tabla a todo el ancho + inspector de ~300 pt (⌥⌘I), densidad de Mac (28 pt; barra lateral 220 pt
  en Mac, 280 en iPad). **Elevación «como Tamio»** (8-nov): en el Mac, suelo gris `Palette.background`, tarjetas y
  tablas blancas `Palette.surface` con filo y sombra corta (`macElevation`), inspector sin fondo propio; en el iPad
  `padElevation` y las listas maestro en `Palette.masterColumn`. Ajustes del Mac con tarjetas propias
  (`Settings/SettingsCards.swift`).
- **Pronunciación del nombre** (16-nov): **«Kairogra»**, porque es griego (χειρόγραφον). Dos testers de Userbrain no
  supieron cómo leerlo («Chiro…», «KyraGra», «TriRobra»).
- **Ícono:** **«Ecuación»** (27-nov, para la 1.4): la ecuación contable en tres bloques redondeados sobre azul marino
  (`automatic-gradient` del `icon.json`): a la izquierda, alto, los activos (azafrán `#FFB84D`); a la derecha, arriba,
  los pasivos (blanco) y abajo el capital (gris pizarra `#6B7686`). Archivo del usuario («chirogra Ecuacion.icon» del
  escritorio) copiado tal cual a `App/AppIcon.icon` (capas `03`–`05`; `02-brillo` va oculta; CoreSVG avisa de un error
  al compilar, por los filtros de sombra de los SVG, pero el icono sale bien). Antes: «chirogra pencils» (21-nov, build
  64: lapicero y lápiz en χ con la ρ azafrán), la χρ de letra (14-nov, build 45), la χ cursiva (build 41) y la χ
  redonda con punto (build 20). `LogoMark` y la bienvenida lo dibujan con `LogoGlyph` (`DesignSystem/LogoGlyph.swift`,
  los tres `rect` de los SVG: si cambia el icono, volver a sacarlo de ahí, no retocarlo a mano) y `Palette.logoFill/
  logoAssets/logoLiabilities/logoEquity` (el azul sacado del PNG que exporta `ictool`, arriba y abajo); la bienvenida
  dibuja el contorno de los activos, luego el de los pasivos, luego el del capital, los rellena y al final llega la
  sombra. **Desde el 30-nov el asistente también lleva los bloques** (pedido suyo): `AssistantMark` dibuja `LogoGlyph`
  sin el fondo, activos en azafrán, pasivos en `Palette.brand` y capital en la marca al 50 % (el blanco no se ve sobre
  el vidrio claro de la burbuja); `AssistantGlyph.swift` (los lápices) borrado; la guía dice «burbuja de los tres bloques». El de
  la web (`sitio/img/icono.png`, 256 px) sale de `ictool` (el de `Xcode.app/Contents/Applications/Icon Composer.app/Contents/Executables/`; el de
  `Developer/usr/bin` no sabe `--export-image`: `ictool App/AppIcon.icon
  --export-image --platform macOS --rendition Default --width 128 --height 128 --scale 2 --output-file …`). Capturas
  de la guía `bienvenida-es/en.jpg` rehechas el 21-nov y el 27-nov con una copia de prueba del Mac (`-qa.alta 1
  -qa.altaEstado TX -qa.altaZip 78702 -qa.tablaZip muestra -qa.altaCiudad Austin -qa.altaCiudadTasa 2`, `open -g` para
  no quitarle el foco, `screencapture -l` de la ventana de 900 de ancho): ventana de 900×1040 fijada con
  `defaults write com.chirogra.qa.<nombre> "NSWindow Frame SwiftUI.WindowGroup<SwiftUI._ConditionalContent<SwiftUI.ModifiedContent<ChirograUI.ChirograRootView, _SwiftData_SwiftUI.(unknown context at $26f90eaa8).PassthroughModelContainerViewModifier>, ChirograUI.StoreRecoveryView>>-1-AppWindow-1" "300 0 900 1040 0 0 3840 2130 "`
  (la clave cambió con `StoreRecoveryView` y la pantalla del usuario ahora es 3840×2160 a 1x; mirar con `defaults read`
  qué clave guarda la app), recorte de 600 px desde (150, 48), 936 de alto en español y 918 en inglés.
- Gastos y Banca arrancan en el último mes con movimientos; la tarjeta de Gastos suma solo gastos. Método de pago según
  la cuenta (banco → débito/transferencia/cheque; tarjeta → tarjeta; caja → efectivo).
- **Editar algo contabilizado = reversión + asiento nuevo** (DISEÑO §6.5). Una factura emitida sin cobros se edita así
  (mismo número, «Editada» en Actividad).
- **Alta:** idioma, estado → «Tasa de Texas» fija → ciudad → tasa de la ciudad → total sumado (máx. 20 %), tipo de
  empresa, saldo inicial opcional. «Sales tax por pagar · Vence el …» en Inicio.
- **Nómina:** sí, pero junto con el servidor, integrando Gusto Embedded o Check (no desde cero).
- **Cobro en línea:** hoy, enlace de pago propio («Pagar ahora» y QR). Con servidor: Stripe Connect (el dinero no pasa
  por Chirogra), cuenta puente «Fondos no depositados», en el plan «Chirogra + Banco».
  Apple Pay y Google Pay (decisión del usuario, 11-nov): sin integración propia, van dentro de Stripe. Hoy ya salen en
  los enlaces de Stripe o Square que el negocio pega en «Pagar ahora»; con Stripe Connect, dejarlos encendidos en los
  métodos de pago de la cuenta. Idea aparte para después: «Tap to Pay on iPhone» (cobro en persona con el iPhone, por
  Stripe Terminal; pide permiso de Apple). La suscripción de Chirogra sigue siendo compra dentro de la app.
- El guion de prueba del usuario (artículo 32kiNBUgqBpqTrZ4MTfgc7) está **terminado**: no pedir otra ronda salvo que él
  lo pida.

## Lo aprendido (no repetir errores)

- **Recorrido y listas (21-nov):** `.recorridoObjetivo(...)` va por dentro de `.masterRow(...)`; por fuera, la fila
  elegida de la columna maestro perdía su fondo de Tinta (texto blanco sobre blanco). En el iPad la barra lateral solo es
  objetivo si se ve (`RootView.sidebarVisible`): en vertical empieza escondida y su marco seguía ahí.
- **`.id` en un `Form`/`List` (build 57):** `.recorridoObjetivo(...).id(...)` sobre una vista que da varias filas
  (`ReceiptPickerButtons`) las junta en una sola; el objetivo va en una sola fila.
- **iOS 27 y la barra de arriba (build 54):** el nombre de accesibilidad de los botones ya no está en la vista de UIKit
  sino en un elemento dentro de `UIKitBarItemHost`; `Recorrido.marcoEnVentana` mira también `accessibilityElements`.
- **Columnas maestro del iPad:** el título comparte fila con los botones de la barra; con «+ Texto» y «⋯» el sistema lo
  corta o lo esconde. Regla: «+» solo si hay otro botón o la etiqueta es larga.
- **Catálogo de textos:** `scripts/sync-strings.sh` solo compila iOS y marca «stale» los textos del Mac (y reordena
  claves): para pocos textos nuevos, añadirlos con un script de Python que conserve el formato (`json.dumps(indent=2,
  ensure_ascii=False, separators=(',', ' : '))`). En inglés, títulos de las tarjetas del recorrido en tipo oración.
- **Pie de sección en una `List` del Mac (10-dic):** sale en una línea y cortado, aunque lleve `fixedSize`; un texto
  largo va como fila (`listRowBackground(.clear)`, sin separador). En el iPhone y el iPad el pie sí crece.
- **Disco lleno (10-dic):** con el disco lleno no arranca ningún comando (ni para borrar) y las capturas que manda el
  usuario llegan vacías. Las compilaciones de `build/` (unos 13 GB entre todas) y los clones de cada build en el
  scratchpad son lo más grande que dejamos; apagar los simuladores que no se usan (llegaron a estar 5 encendidos).

- **CloudKit en Producción es para siempre:** solo añadir (opcionales o con valor por defecto), **nunca renombrar** (con
  CloudKit Core Data se niega y la app se cierra al abrir; `originalName` no sirve), nunca reutilizar un nombre, ningún
  nombre reservado (`entityName` choca con `CD_entityName`: en Desarrollo llega vacío y en Producción rechaza el lote
  entero; ese fue el fallo de la 1.0). Migraciones que mueven datos, a medida (`willMigrate`/`didMigrate`, como
  `migrateV2toV3`). Lo vigilan `CloudKitSchemaTests` y `MigrationTests`. Reglas completas en PLAN-FASE2.md.
- **Cambio de esquema:** `-qa.esquemaCloudKit 1` (Debug, Mac con iCloud; resultado en el ajuste
  `qa.esquemaCloudKit.resultado`) → el usuario despliega en la consola de CloudKit («Deploy Schema Changes…») →
  **probar en Producción** con una compilación firmada por el equipo con
  `com.apple.developer.icloud-container-environment = Production` (así se usan los `-qa.*`). El registro de CloudKit se
  ve con `devicectl … --console`, `DEVICECTL_CHILD_OS_ACTIVITY_DT_MODE=enable` y `-com.apple.CoreData.CloudKitDebug 3`
  (con la app de TestFlight no sale). Al cambiar el esquema, volver a ejecutar `scripts/gen-backup.py` (`BackupTests`
  lo exige).
- **Dos entornos de CloudKit** (13-nov): las compilaciones instaladas desde Xcode iban a Development y TestFlight a
  Producción; el Mac (Taller Luna, de pruebas) y el iPhone (Jupiter y Saturn) no se veían. Se apartó la base del Mac a
  `~/Documents/Chirogra-respaldo-Mac-desarrollo-13nov` y se instaló el 42 con Producción. Ver «Instalar en los aparatos».
- **Build 42 probado entre aparatos (13-nov):** el usuario borró Saturn LLC en el iPhone (TestFlight 42) con el Mac
  cerrado; al abrir el Mac, el barrido la borró al arrancar (60 registros, autor la propia app, antes de la importación)
  y a los dos minutos no había vuelto.
- **Borrar con CloudKit no basta para que no vuelva** (13-nov): cualquier aparato que aún tenga los registros y los
  modifique o los vuelva a exportar (iCloud encendido con libros propios, zona borrada desde los Ajustes del sistema)
  los recrea en todos. Por eso `DeletedCompanies` (build 42). Para investigar: copiar `Chirogra.store*` del contenedor
  y mirar `ATRANSACTION`/`ACHANGE` (autor `NSCloudKitMirroringDelegate.import` = llegó de iCloud) y
  `ANSCKRECORDMETADATA` + `ANSCKRECORDMETADATAENCODEDRECORDASSET` (CKRecord archivado y comprimido con LZFSE, `bvx2`).
- **Un almacén por empresa en el mismo contenedor NO sirve** (comparten la zona de CloudKit y se mezclan): por eso un solo
  almacén con `companyID` en cada registro.
- **iCloud:** el Mac tiene que registrarse para los avisos push (`ChirograAppDelegate`) o no importa hasta reabrir.
  `ChirograStore.resolveSyncPreference()` enciende iCloud la primera vez si no hay libros locales (`hasLocalBooks(at:)`
  abre la base y busca una empresa) y lo deja apagado si los hay.
- **Cuelgue al 100 % de CPU** con `navigationDestination(isPresented:)` + `@CompanyQuery`: usar
  `StablePage`/`stableDestination` (`Shell/CompanyScope.swift`).
- **macOS 27:** `controlBackgroundColor` y `windowBackgroundColor` son blancos los dos (por eso colores fijos). Un
  `ScrollView`/`Form` estrecho hace que la barra pinte su franja blanca solo encima de él: el contenedor de desplazamiento
  a todo el ancho y la columna dentro (`SettingsForm`, alta con `contentMargins`). Las secciones del `Form` `.grouped`
  del Mac no admiten `listRowBackground` ni `backgroundStyle`.
- `Shape` con aislamiento MainActor por defecto: declararlo `nonisolated`.
- Con la hoja de suscripción abierta, `quit` por AppleScript falla («User canceled (-128)»): usar `kill`.
- La prueba de humo de `BankingView` con `ImageRenderer` se cae en ese renderizador (en pantalla funciona).
- **StoreKit en el simulador:** con `xcodebuild test` no se usa `App/Chirogra.storekit` (ni poniéndolo en la acción de
  pruebas del esquema): el simulador pregunta a la sandbox de verdad, que solo devuelve productos completos en App Store
  Connect. Para capturar la pantalla de compra: en la prueba de `UITestsQA`, `SKTestSession(configurationFileNamed:)`
  con el `.storekit` como recurso del target de pruebas. Muestra el nombre interno del producto y lo guarda en caché.
- En el simulador, `simctl uninstall` con el simulador apagado no hace nada: arrancarlo antes (`simctl boot` y
  `bootstatus`), o los datos de la prueba anterior siguen ahí.
- Animaciones de entrada: un cambio de estado en `onChange(initial: true)` u `onAppear` cae en la misma pasada en que
  aparece la vista y SwiftUI lo pinta ya terminado. Usar `.task(id:)` con una espera corta (la bienvenida usa 150 ms).
  Las capturas finales no lo delatan: comprobarlo con varias capturas seguidas (`simctl io … screenshot` en bucle).
- Para ver la bienvenida en el iPhone del usuario sin tocar su app: copia «Chirogra Prueba»
  (`com.chirogra.qa.bienvenida`, entitlements vacíos y, solo en la copia, `resolveSyncPreference` con iCloud apagado).

## Reglas de trabajo

- **Commit y push solo cuando el usuario lo pida** (suele decir «commitea y empújalo»). Instalar en los aparatos cuando
  lo pida.
- **Verificar uno mismo antes de pedirle que pruebe:** simulador, copia de prueba del Mac y aparatos (abajo).
- Accesibilidad: 44 pt en iOS, Dynamic Type, VoiceOver, contraste AA. Bilingüe: textos nuevos en
  `App/Localizable.xcstrings` con su inglés y los mismos marcadores (`%@`, no `%1$@`; lo exige `StringCatalogTests`).
- Hojas de editor con `.editorSheetSizing()`; formularios con `.formStyle(.grouped)` (o `SettingsForm` en Ajustes).
- Avisar antes de borrar nada del ordenador del usuario. No cambiar ajustes del sistema ni de Xcode. **No buscar claves
  ni credenciales en el ordenador del usuario.** No mover el ratón del Mac: el usuario lo usa.
- El canvas de Claude Design es de solo lectura: https://claude.ai/artifact/Ai344mUq54BECC4Pw4quV9 (herramienta
  Artifact, `path: project/<tablero>.dc.html`).
- **No tocar el simulador de iPad `BEB1EA39`:** es de otro proyecto (Tamio).

### Equipo de agentes
Para bloques grandes, el coordinador lanza agentes en worktrees (`isolation: worktree`; la sesión tiene que estar con el
directorio actual dentro del repo), **cada uno con archivos distintos y su propio simulador y copia del Mac**. Si hay que
cambiar el modelo, primero un agente de datos y después los de pantallas. Los agentes hacen commit en su rama; el
coordinador los junta en una rama de integración, compila, pasa `swift test`, revisa en pantalla y, cuando el usuario lo
aprueba, pasa a `main`. Después se borran las worktrees y ramas.

### Fusionar el catálogo de textos
Si dos ramas añaden textos, git choca en `App/Localizable.xcstrings`. Usar `scripts/merge-xcstrings.py` (las tres
versiones salen de `git show ":1:App/Localizable.xcstrings"`, `":2:…"`, `":3:…"`; en zsh, con comillas). Revisar a mano
las claves que lista como cambiadas en las dos ramas.

## Proyecto, subidas y aparatos

- **Proyecto:** `project.yml` es la fuente; se regenera con `xcodegen` **en una copia** (scratchpad) y se copian al repo
  `project.pbxproj`, el esquema, `Info.plist` y los `.entitlements`, comparando antes con `diff`.
- **Antes de subir:** `scripts/verificar.sh` (pruebas, iOS y Mac compilados, número de build igual en los dos sitios; ~3 min;
  `--rapido` solo pruebas). GitHub Actions corre lo mismo en cada push (`.github/workflows/pruebas.yml`).
- **`main` protegida (10-dic):** GitHub solo deja subirla si ese commit tiene `cambios`, `verificar` y `servidor` en
  verde (también al administrador; sin forzar ni borrar). Empujar antes `version-1.5` y esperar al verde. Lo que no
  toca la app o el servidor se salta, y saltado cuenta como verde. Las pruebas del servidor: `servidor/README.md`.
- **Subir un build:** `CURRENT_PROJECT_VERSION` en `project.yml` **y** en el pbxproj (comprobar con xcodegen en una copia
  que coinciden); `MARKETING_VERSION` si cambia la versión. Desde un clon limpio del commit: `xcodebuild archive`
  (Release, `-destination 'generic/platform=iOS'` y luego `'generic/platform=macOS'`,
  `DEVELOPMENT_TEAM=4N9XEU7F4P -allowProvisioningUpdates`) y `xcodebuild -exportArchive -exportOptionsPlist <plist>
  -allowProvisioningUpdates` con `method` `app-store-connect`, `destination` `upload`, `teamID` 4N9XEU7F4P,
  `signingStyle` `automatic`. Usa la cuenta del usuario en Xcode. El usuario prefiere que se suba directamente.
- **Entitlements y xcodegen:** `project.yml` no lleva `com.apple.developer.ubiquity-kvstore-identifier` (lo usan los
  recorridos vistos y el uso libre); `xcodegen` lo quita de `App/Chirogra.entitlements`. En el clon de subida, después
  de `xcodegen`, `git checkout App/Chirogra.entitlements` (build 52, 18-nov).
- **StoreKit:** `App/Chirogra.storekit` en el esquema de Xcode: al ejecutar desde Xcode se compra de prueba. Fuera de
  Xcode, o con otro bundle id, la pantalla dice «Subscription Unavailable» (normal).
- Equipo de firma `4N9XEU7F4P`, bundle id `com.chirogra.app`. iPhone 17 Pro Max `00008150-0005793E3EC0401C`; iPad Pro
  12,9″ (5.ª gen.) `00008103-001439A91E6B001E`.

### Comprobar en pantalla
- **Pruebas de interfaz del repo (23-nov):** objetivo `PruebasInterfaz` (`UITests/FlujosTests.swift`, en `project.yml`
  y en el esquema), `scripts/interfaz.sh` y un trabajo de GitHub Actions. Arrancan con `-qa.reiniciar 1 -qa.muestra 1`
  (borra los libros y carga los de ejemplo, solo Debug). Las de abajo, de QA con capturas, siguen siendo temporales.
- **Simulador** (iPhone/iPad): pruebas de interfaz temporales con un target `UITestsQA` añadido a `project.yml` +
  `xcodegen`, en una copia del repo en el scratchpad (**nunca commitear** `UITestsQA`, el cambio de `project.yml` ni el
  `.xcodeproj` regenerado). Las capturas horizontales salen giradas.
  Trucos del iPad (11-nov): `-qa.muestra 1` solo carga el ejemplo si la app no tiene ya otra empresa (si la tiene,
  `xcrun simctl uninstall <id> com.chirogra.app` en el simulador de QA); las facturas son maestro-detalle (tocar la
  factura, y Enviar sale por «Recordatorio»; `-qa.enviar` y `-qa.pago` son solo del Mac); el diario pide tocar «Nuevo
  asiento»; el título «Monto» del pago parcial está oculto a la accesibilidad (`app.textFields.firstMatch`). El foco se
  comprueba con `value(forKey: "hasKeyboardFocus")`; letra grande con `-UIPreferredContentSizeCategoryName
  UICTContentSizeCategoryAccessibilityXL`.
- **Mac sin tocar los datos del usuario:** copia de prueba con otro identificador (`PRODUCT_BUNDLE_IDENTIFIER=com.chirogra.qa.<nombre>
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= CODE_SIGN_ENTITLEMENTS=<un .entitlements con <dict/>>`),
  arrancada con `open -g -j -n <app> --args -iCloudSyncEnabled NO -qa.…` (REDISEÑO-NATIVO §5: `-qa.muestra 1`,
  `-qa.seccion`, `-qa.ajustes`, `-qa.suscripcion activa|vencida|contador|nueva`, `-qa.apariencia claro`…). Captura con
  `screencapture -l <windowID> -o -x` (id por PID con `CGWindowListCopyWindowInfo` con `optionAll`; las hojas son
  ventanas aparte). Al terminar, `kill` del PID y `rm -rf ~/Library/Containers/com.chirogra.qa.<nombre>`. System Events
  busca procesos por nombre: si hace falta accesibilidad, renombrar la copia («ChirograQA»).
- **Capturas de la tienda en el Mac** (10-nov): la pantalla es de 1920×1080 a 1x. En la copia, `defaultSize` de
  `App/ChirograApp.swift` a 1624×986 y arrancar con `-ApplePersistenceIgnoreState YES` (si no, vuelve al tamaño
  guardado); para que la ventana salga activa, `open -a <copia>` justo antes de `screencapture` y luego `open -a` de la
  app que estaba delante (`activate()` desde otro proceso no sirve). Se compone en 2880×1800 sobre el degradado lila
  (`#E2E7FD` → `#F7F7FD`, ventana de 2500 px centrada, sombra). El panel con seis empresas: un `-qa.panelMuestra`
  hecho en la copia (cinco empresas con `forNewCompany`, asientos, facturas vencidas, extracto y conciliaciones).
- **Aparato físico:** `xcodebuild test … -destination 'id=<UDID>' -resultBundlePath r.xcresult DEVELOPMENT_TEAM=4N9XEU7F4P
  -allowProvisioningUpdates` con capturas como `XCTAttachment` (`xcrun xcresulttool export attachments`); al terminar,
  `xcrun devicectl device uninstall app --device <UDID> com.chirogra.uitestsqa.xctrunner`. Cambia los datos del usuario.

### Instalar en los aparatos
**Siempre con iCloud de Producción** (13-nov): una compilación firmada para desarrollo usa el entorno **Development** de
CloudKit si no lleva `com.apple.developer.icloud-container-environment = Production`, y entonces no ve lo del iPhone con
TestFlight. Peor: al cambiar un aparato de entorno, sus libros locales se suben al otro y lo borrado en uno no existe en
el otro (lo que el usuario veía «volver»). Antes de compilar, en el clon:
`/usr/libexec/PlistBuddy -c "Add :com.apple.developer.icloud-container-environment string Production" App/Chirogra-macOS.entitlements`
(y lo mismo en `App/Chirogra.entitlements` para el iPhone). Comprobar con `codesign -d --entitlements :- <app>`.

Desde un clon limpio del commit aprobado, en una carpeta temporal (`$T`):

```bash
git clone -q ~/Documents/GitHub/Chirogra $T/src && git -C $T/src checkout -q <hash>
cd $T/src && xcodebuild -project Chirogra.xcodeproj -scheme Chirogra -configuration Debug -destination 'generic/platform=iOS' -derivedDataPath $T/dd DEVELOPMENT_TEAM=4N9XEU7F4P -allowProvisioningUpdates build
xcrun devicectl device install app --device <UDID> $T/dd/Build/Products/Debug-iphoneos/Chirogra.app
```

Para el Mac, compilar con `-configuration Release -destination 'platform=macOS'` y luego:

```bash
osascript -e 'tell application id "com.chirogra.app" to quit'; rm -rf /Applications/Chirogra.app && ditto $T/dd/Build/Products/Release/Chirogra.app /Applications/Chirogra.app && codesign -v /Applications/Chirogra.app && open /Applications/Chirogra.app
```

Problemas conocidos: si el aparato sale «desconectado», reintentar. «The developer disk image could not be mounted» o
«device was still locked» = desbloquearlo y reintentar. Al empujar en zsh, el hash entre comillas
(`"<hash>:refs/heads/main"`).
