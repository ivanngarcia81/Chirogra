# Chirogra: resumen para empezar el siguiente chat (escrito el 11-dic-2026; **`version-1.5` = `main` = GitHub en `e0c4c50`**, `main` PROTEGIDA; web de la 1.5 publicada en chirogra.com; último build **87** (1.5.0, TestFlight iOS y Mac); servidor `banco` v21 y `asistente` v17; **1.4.0 APROBADA por Apple** (build 74); **1.5 con Plaid: falta que él pruebe el 87, haga sus tareas de App Store Connect y la envíe**, ver «Siguiente chat (11-dic)»)

Lee esto primero y después [PLAN-1.5.md](PLAN-1.5.md) («Dónde va», la sección de arriba es la más nueva) y
[CONTEXTO.md](CONTEXTO.md) («Dónde nos quedamos» y «Lo aprendido»).
**Al usuario se le habla siempre en español.**

## Siguiente chat (11-dic): enviar la 1.5 con el build 87

**En una línea:** la 1.5.0 está lista en el **build 87** (TestFlight, iOS y Mac). Él tiene que probarlo, hacer sus
tareas de App Store Connect y enviarlo a revisión; **lo envía él**, a mí me toca darle la lista. Nada por desplegar.
**Nuevo el 11-dic (commit `3cd7760`, empujado en `version-1.5`, sin build):** «Traer desde» adelantado quita los «Por
revisar» de antes (PLAN-1.5, «Dónde va (11-dic)»). Va en la 1.5.1, o en un build 88 si al probar el 87 sale algo que lo
pida. `main` sigue en `e0c4c50` (lo enviado); unirla solo con su permiso.

**Lo primero, preguntarle:**
1. ¿Probó el 87 en TestFlight, en el iPad o en el Mac? En la bandeja del banco, ¿la lista cambia bien entre
   «Por revisar», «Revisados» y «Excluidos» y de una cuenta a otra? Es lo único del 87 que no se probó a mano (las
   pruebas automáticas sí cubren cada filtro y cada cuenta). Si algo falla: arreglarlo en `version-1.5`, pasar
   `scripts/verificar.sh` y, con su permiso, subir el build 88.
2. ¿Ya hizo las tareas de App Store Connect (lista abajo) y envió la 1.5.0 con el **87**?
3. ¿Qué decide de «Esperan su decisión» (abajo)? Sobre todo la lentitud al registrar: recomiendo dejarla para la 2.0.

**Lo del 10-dic, en corto:** el 10-dic, en un solo día, una revisión externa (otra herramienta) leyó la 1.5 tres veces.
Todo lo que pidió está hecho y empujado, salvo dos cosas: la 2, que está medida y espera su decisión, y la 8, de
prioridad baja. Detalle en «Antes: el 10-dic» (abajo) y en PLAN-1.5, «Dónde va (10-dic, …)».
- 1.ª lectura → build 84: el traslape al reconectar y el tope de bancos (servidor `banco` v20).
- 2.ª lectura → build 85: 7 arreglos. Entre ellos, los bancos de más al bajar de plan (`banco` v21 y la migración
  `20261210120000`), las pruebas del servidor en GitHub y la protección de `main`.
- 3.ª lectura («Lo que todavía corregiría», 8 puntos):
  - 1 → build 86: «Saltados por repetidos».
  - 3 y 4: solo pruebas (`e1befe9`): pruebas del servidor de 9 a 48 y `PublishedStoresTests` con las bases de la 1.0,
    la 1.3 y la 1.4.
  - 5, 6 y 7 → **build 87** (`12fa363` y `d7b9e2c`): la bandeja del iPad y del Mac por filtro, la campana de Inicio
    sin leer el diario y el asistente, que recorta las conversaciones largas.
  - 2: medida (abajo).
  - 8: abierta (las bases `pruebas_…`, baja).

**Dónde está todo (comprobado el 11-dic):**
- **Git:** `version-1.5`, `main` y GitHub están en `e0c4c50` y el árbol está limpio, salvo estas notas del 11-dic si
  aún no se han commiteado (mirar `git status`). Las pruebas de GitHub están en verde en `e0c4c50` (en las dos ramas) y
  en `d7b9e2c` (el código del 87).
  - `main` está protegida: GitHub la rechaza si ese commit no tiene `cambios`, `verificar` y `servidor` en verde.
    Primero se empuja `version-1.5`, se espera al verde y después `git push origin version-1.5:main`.
  - Un empuje nuevo cancela las pruebas que estén corriendo en la misma rama: hay que esperar a las del último commit.
- **Build 87** (1.5.0) en TestFlight, iOS y Mac, subido el 10-dic, de madrugada, desde un clon limpio de `d7b9e2c` y
  con `scripts/verificar.sh` en verde. Solo salió el aviso de siempre del dSYM de LinkKit. La receta está en CONTEXTO,
  «Subir un build». Del 83 al 86 siguen en TestFlight, pero **va el 87**.
- **Supabase** (proyecto `nybetiuxfzkbfoijssfo`): `banco` v21 y `asistente` v17 desplegados el 10-dic, tal como están
  en el repo. Migraciones `20261209120000_banco_compras_de_prueba` y `20261210120000_banco_bancos_de_mas` aplicadas.
  El 87 no cambió nada del servidor.
- **Web:** chirogra.com tiene la guía y la privacidad de la 1.5 (publicadas el 9-dic al unir con `main`).
- **Disco del Mac:** 67 GB libres el 11-dic (el 10-dic se llenó a mitad de un build). Antes de borrar algo para hacer
  sitio, avisarle.
- **Qué lleva la 1.5 desde el 82:**
  - La revisión de su lista: tres pasadas el 9-dic. Los informes están en su escritorio, **fuera del repo a
    propósito**, porque el repo es público.
  - Topes de Plaid en ventana de 31 días, tope de gasto del asistente, apuntes de traslape ocultos y esquema 9 (solo
    índices).
  - Las tres lecturas de la revisión externa del 10-dic (arriba).

**Le toca a él en App Store Connect (al 11-dic no ha dicho que esté hecho):**
1. Precio de **$29.99** del plan normal.
2. La captura de revisión de «Chirogra + Bank»: `~/Desktop/Chirogra + Bank – captura de revision.png`.
3. App Privacy de la 1.5: Product Interaction vinculado a la cuenta. El texto está en APP-STORE.md.
4. La descripción de la 1.5: APP-STORE.md, 3.988 caracteres.
5. Las notas de la revisión con el código, en iOS y en Mac (ver «Notas de App Store Connect» más abajo). **Falta que
   confirme que las pegó.**
6. Capturas `05-banco` (`~/Desktop/Chirogra 1.5 – capturas para subir/`). En el iPad y en el Mac ya hay 10, así que
   hay que quitar una; la propuesta es `05-impuestos`.
7. Elegir el **87** y enviar la 1.5.0 en iOS y en Mac. **Lo envía él** (eligió «Lo envío yo» el 10-dic).

Si quiere testers con el 87, las tareas de Beta Family siguen valiendo (`~/Desktop/Chirogra 1.5 – tareas Beta Family
(build 82).md`), pero hay que asignar el **87** al grupo externo.

**Esperan su decisión:**
- **La lentitud al registrar** (punto 2 de la revisión): medida el 10-dic.
  - Qué pasa: después de cada `save()`, la primera `line.account = x` carga todas las líneas de esa cuenta. Es la
    relación inversa `Account.lines` de SwiftData.
  - Para quitarlo hace falta un esquema 10 con iCloud, porque CloudKit exige las inversas.
  - **Recomendado: la 2.0.** Detalle en PLAN-1.5, punto 2 de «Quedan de esa revisión».
- **Decidido el 11-dic:** el permiso del asistente **se queda como está** (`assistant.consent.2`: se vuelve a pedir a
  todos con el texto nuevo). Y **«Traer desde» adelantado quita los «Por revisar» de antes**: HECHO en `3cd7760`,
  sin build (PLAN-1.5, «Dónde va (11-dic)»).

**Queda abierto, para después de la 1.5** (PLAN-1.5, «Dónde va (9-dic, noche)», «Queda abierto», y el 8 de la
revisión):
- las listas de documentos suman con `+`;
- el 403 `tope` cuenta los bancos de la misma compra conectados desde otra cuenta de Chirogra (raro);
- bajar de plan no mira la prueba gratis (2 bancos): `banco.planes` no sabe si la compra es de prueba;
- con `PRUEBAS_DB_URL` en el Mac, cada archivo de pruebas deja una base `pruebas_…` en ese servidor (el 8, baja).

**Ver en un aparato:** quien venga del 82 o de antes rehace una vez los índices del esquema 9 al abrir el 87, y esa
primera apertura puede tardar un poco más. Su cuenta sigue con su banco real (FAIRWINDS) en TestFlight porque está en
`banco.produccion_con_compra_de_prueba`.

**Si Apple rechaza la 1.5:** se arregla en `version-1.5`, se pasa `scripts/verificar.sh` y se hace el build siguiente
(el 88). Con su permiso, se empuja y se une a `main`. La 1.4 ya está aprobada y `version-1.4` no hace falta tocarla.
**Cuando Apple la apruebe:** apuntarlo aquí y en la memoria. Lo siguiente es la 1.5.1 con lo que quede abierto, o la
2.0 (`docs/PLAN-2.0.md`), según diga él.

**Reglas que siguen en pie:**
- hablarle siempre en español;
- no commitear, empujar ni subir builds si él no lo dice;
- desplegar funciones de Supabase, aplicar migraciones, unir a `main` y publicar la web, solo con su permiso;
- el envío a revisión lo hace él: se le da la lista;
- los secretos los pone él en el panel de Supabase y nunca se piden por el chat;
- `REVISION_CODIGO` y `BANCO_PRUEBA` no se imprimen ni se guardan en el repo ni en la memoria;
- no abrir el archivo del código del escritorio salvo dentro de un comando que lo pegue sin mostrarlo;
- el repo es **público**: nada de detalles de seguridad en él (los informes van a su escritorio) y nunca su id de
  usuario escrito en el código;
- no tocar el simulador `BEB1EA39` (es de Tamio);
- nunca commitear una carpeta `.claude/`;
- no mover el ratón del Mac;
- instalar el Mac con el pbxproj del repo y firmar con la identidad de desarrollo, nunca ad hoc;
- avisarle antes de borrar nada para hacer sitio en el disco;
- si el clasificador de permisos bloquea algo, no rodearlo: decírselo.

## Antes: el 10-dic, la revisión externa (builds 84 a 87)

Lo de «elegir el 84, el 85 o el 86» ya no vale: **va el 87**.

**10-dic, después (5): de esa revisión, la 2 medida (es de SwiftData: esquema 10, recomendado para la 2.0) y las tres
«Media» HECHAS y EMPUJADAS (`12fa363`), BUILD 87 SUBIDO iOS y Mac (`d7b9e2c`): en ASC se envía el 87.** la bandeja del banco del iPad y del Mac pide solo su filtro y su cuenta; la campana de
Inicio ya no lee el diario casi nunca y el diario se lee de una vez; el asistente recorta las conversaciones largas en
vez de pedir otra. Solo app. Antes de enviar el 87, que mire en TestFlight (iPad o Mac) que la bandeja cambia bien de
filtro y de cuenta. Detalle en PLAN-1.5, «Dónde va (10-dic, después 5)».

**10-dic, después (4): las dos de prioridad «Alta» de esa revisión, HECHAS y EMPUJADAS (`e1befe9`).** Solo pruebas (ni la
app ni el servidor desplegado cambian; el 86 sigue siendo el que se envía): 39 pruebas nuevas del servidor (sesión,
webhooks, fallos de Plaid y de Apple; de 9 a 48) y `PublishedStoresTests`, que migra las bases de la 1.0, la 1.3 y la
1.4 escritas con el código de cada una (`Tests/BasesPublicadas/`, `scripts/bases-publicadas.sh`). Detalle en
PLAN-1.5, «Dónde va (10-dic, después 4)». En GitHub corren las dos (trabajos `verificar` y `servidor`).

**10-dic, después (3): 3.ª captura de la revisión externa y BUILD 86 SUBIDO.** La revisión, ya con el 85, listó 8
cosas («Lo que todavía corregiría»); ninguna estaba hecha del todo. Con su «Sí» se arregló solo la 1 (la única que
podía hacer perder un movimiento): lo que Plaid se salta al reconectar por coincidir en día e importe ahora se ve en
**«Saltados por repetidos»** (detalle del banco; en el Mac, el inspector) y se puede traer a «Por revisar». Commits
`ef42abd` (código) y `c23c804` (build 86); detalle y las 7 que quedan en PLAN-1.5, «Dónde va (10-dic, después 3)».
**En App Store Connect hay que elegir el 87** (el 86 tampoco: el 87 lleva además las tres «Media» de arriba).

**10-dic, después (2): 2.ª captura de la revisión externa arreglada y BUILD 85 SUBIDO.** La misma revisión, ya con el
84, pidió 7 cosas («Lo que corregiría antes de publicar»); las 7 son ciertas y están hechas, con su «Sí»: traslape entre
vueltas de Plaid, bancos de más al bajar de plan (avisa y a los 30 días los quita en Plaid; servidor `banco` v21 y
migración `20261210120000` aplicadas), pruebas del servidor en `servidor/pruebas/` y en Actions (trabajo `servidor`),
prueba de rendimiento por lecturas, `ScreenSmokeTests` otra vez, README al día y **`main` protegida** (para subirla
tienen que estar en verde `cambios`, `verificar` y `servidor` en ese commit, también para él). Commits `4802004`
(código), `ee4120a` (build 85) y `9cf8687` (pruebas del servidor en GitHub); detalle en PLAN-1.5, «Dónde va (10-dic,
después)». **En App Store Connect hay que elegir el 85, no el 84.**

**10-dic, después: revisión externa arreglada y BUILD 84 SUBIDO.** El usuario pasó una revisión hecha por otra
herramienta; se comprobó punto por punto y, con su «Sí», se arreglaron el traslape al reconectar (elige por nombre) y
el tope de bancos al conectar dos a la vez (servidor `banco` v20, desplegado). Commits `276630b` (código) y `781dc0e`
(build 84); detalle en PLAN-1.5, «Dónde va (10-dic)». **En App Store Connect hay que elegir el 84, no el 83.**

## Antes: terminar la 1.5 y enviarla (9-dic, mañana)

**Dónde está todo:**
- **Git:** `version-1.5` = `main`, empujadas el 8-dic (noche) a petición suya. Las pruebas de GitHub pasaron en
  verde con `77a655a` (el código del 82); lo que vino después son solo notas.
- **Web:** al unir con `main`, `sitio.yml` publicó la guía y la privacidad de la 1.5 (con Plaid) en chirogra.com. La guía
  pública ya habla de Banca aunque la 1.5 aún no está en la tienda; él lo sabe.
- **Build 82** en TestFlight (iOS y Mac): arregla el cuelgue del 81 al tocar un banco en «Bancos conectados» del iPhone
  (`NavigationLink { BankDetailView }` sin `StablePage`; ahora `BankDetailView.page(_:)`). Lleva también la QA de Banca,
  Inicio más rápido y las fotos nuevas de la guía.
- **`REVISION_CODIGO`** puesto por él en Supabase y probado. El código vive solo en `~/Desktop/Chirogra – código de
  revisión (REVISION_CODIGO).txt`: nunca en el repo ni en el chat. Se le dio una vez porque lo pidió. Con bancos reales
  conectados el código responde 409 `con_bancos` («es para una cuenta sin bancos conectados»): es lo esperado.
- **Notas de App Store Connect (9-dic):** le copié al portapapeles las notas de APP-STORE.md («Notas para la revisión
  de la 1.5», 1.980 caracteres) con el código en lugar de `[CÓDIGO]`, y le di los pasos: iOS App y macOS App › 1.5.0 ›
  App Review Information › Notes, pegar, «Sign-in required» sin marcar, Save. **Falta que confirme que las pegó.**
  Para volver a copiarlas sin mostrar el código: leer el código del archivo del escritorio dentro del mismo comando,
  sustituir `[CÓDIGO]` y mandarlo a `pbcopy`.

**Lo que preguntó del historial de Plaid (8-dic, respondido):**
- El servidor pide **730 días** (`DIAS_DE_HISTORIA` en `servidor/supabase/functions/banco/index.ts`); cuánto da de verdad
  depende del banco.
- Cada cuenta tiene **«Traer desde»** al conectar («Elige las cuentas»). Sugiere el 1 de enero del año, o el día
  siguiente a la última importación CSV/OFX de esa cuenta. Lo anterior no entra en los libros.
- En Bancos conectados › banco se puede cambiar. Moverla **atrás** vuelve a pedir el historial (`refetchRequests` →
  `sync.restart`). Moverla **adelante** no borraba lo ya traído; desde el 11-dic (`3cd7760`) quita los «Por
  revisar» de ese banco anteriores a la fecha nueva.
- Preguntó porque pensaba que el historial causaba el cuelgue: **no**. Sus 1.349 movimientos de FAIRWINDS (1-ene a
  4-dic, todos en «Por revisar») abren en 1,6 s con el 82.
- **Le ofrecí** que al adelantar «Traer desde» se quiten los «Por revisar» anteriores a la fecha. Dijo que sí el 11-dic,
  y está hecho (PLAN-1.5, «Dónde va (11-dic)»).
- En enero, la sugerencia del 1 de enero trae muy poco: quien quiera el año anterior tiene que elegir una fecha antes.

**Siguiente:**
1. **Él:** asignar el **82** (no el 81) al grupo externo de Beta Family; las tareas están en
   `~/Desktop/Chirogra 1.5 – tareas Beta Family (build 82).md`. E instalar el 82 en su iPhone y comprobar FAIRWINDS.
2. **Él:** pegar las notas en App Store Connect (iOS y Mac). Confirmarlo.
3. Quitar una captura del iPad y una del Mac para que entre `05-banco` (propuesta: quitar `05-impuestos`).
4. Lo que traiga de probar el 82 o de Beta Family. Si algo se cuelga en el iPhone: `xcrun devicectl device info files`
   y `device copy from --device 00008150-0005793E3EC0401C --domain-type systemCrashLogs` (emparejado por red), y
   simbolizar con un archive del mismo commit (`atos -o <dSYM> -l 0x100000000`).
5. ~~Si dice que sí: borrar los «Por revisar» anteriores al adelantar «Traer desde».~~ Hecho el 11-dic.
6. La lentitud de registrar: la causa está encontrada, pero el arreglo es una migración del esquema y queda sin hacer.
7. **Enviar la 1.5.0, solo con su permiso.**

**Reglas que siguen en pie:** hablarle siempre en español; no commitear, empujar ni subir builds si él no lo dice;
desplegar funciones de Supabase, unir a `main` y publicar la web solo con su permiso; los secretos los pone él en el
panel de Supabase y nunca se piden por el chat; no tocar el simulador `BEB1EA39` (es de Tamio); nunca commitear una
carpeta `.claude/`; no mover el ratón del Mac.

## Antes: seguir la 1.5 con Plaid (escrito el 6-dic, noche)

La 1.5 está en **`version-1.5`** (empujada, sale de `version-1.4`). El build 78 está en TestFlight y lleva todo el
canvas «Chirogra — 1.5» (páginas 1 a 5), la forma propia del Mac y los extractos. El usuario usa la 1.5 con **su banco
real** (en Producción de Plaid desde el build 75). Si Apple pide algo de la 1.4, se arregla en `version-1.4` y se une a
`version-1.5`.

**Hecho el 6-dic (builds 75 a 78; detalle en PLAN-1.5 «Dónde va»):**
- **75:** la 1.5 a TestFlight (página 5: cuentas nuevas, avisos push, 30 días sin plan; servidor `banco` v7 con
  webhooks firmados y el barrido diario de pg_cron).
- **76:** en el alta, «Conectar mi banco al terminar» (el saldo inicial lo da el banco), los 290 textos de la 1.5 en
  inglés y `banco_apagado` como fallo del servidor.
- **77:** la forma propia del Mac (inspector de la cuenta en Banca, columna «Origen», tabla de Bancos conectados, hojas
  con los botones abajo a la derecha, Ajustes › Cuenta de Chirogra).
- **78:** **extractos** (servidor `banco` v11 y migración `banco_extractos`; en la conciliación, «Hoy» y «Extracto de
  [mes]»: bajarlo del banco, adjuntar el PDF, y entra en el paquete del contador). En el Mac, **«Elige las cuentas»** pasa a
  ser una tabla y **los planes van en fila**.
- **El usuario hizo:** desplegó el esquema 7 a Producción y puso las llaves de APNs y de la App Store Server API. Encendió
  Account Select «Multi select» en Plaid, creó «Chirogra + Bank» en App Store Connect y puso `PLAID_SECRET_PRODUCTION`.
  Ya conectó su banco real.
- **1.4.0 aprobada** (lo dijo el 6-dic). Está apuntada en APP-STORE.md y `main` = `version-1.4` en `c13d96a`.

**8-dic: BUILD 82 SUBIDO iOS y Mac** (commits `a99e1f6`, `99ec596`, `e58a355` + docs; EMPUJADOS el 8-dic con `main` al día; detalle en PLAN-1.5
«Dónde va (8-dic, noche)» y «Dónde va (8-dic)»):
- **el 81 se colgaba al tocar el banco en «Bancos conectados»** (iPhone de Iván): `NavigationLink { BankDetailView }`
  sin `StablePage`; arreglado en el 82 con `BankDetailView.page(_:)`;
- tareas de Beta Family para el build 82 en `~/Desktop/Chirogra 1.5 – tareas Beta Family (build 82).md`, con
  el código de revisión ya puesto en lugar de `[CODE]`;
- arreglos de la QA de Banca (textos que se partían, filtro del iPad, importe cortado en la tabla del Mac);
- capturas `05-banco` de la 1.5 y las fotos de la guía;
- **Inicio ya no recalcula en cada dibujo**: de 9,1 s a 1,8 s con 6.000 líneas;
- la lentitud de registrar tiene la causa encontrada, pero su arreglo es una migración del esquema y queda sin hacer;
- **precio del asistente decidido: se queda igual** (Opus 5.5, el mismo precio y 100 al mes).

**Siguiente después del 8-dic** (ya sustituido por «Siguiente chat (9-dic)», arriba):
1. Lo que traiga él de probar el 82 o de Beta Family (asignar el 82 al grupo externo, no el 81).
2. ~~Empujar `version-1.5`~~ HECHO el 8-dic (noche, a petición suya): `version-1.5` y `main` en el mismo commit;
   la web (guía y privacidad de la 1.5, con Plaid) quedó publicada en chirogra.com por `sitio.yml`.
3. `REVISION_CODIGO`: **él lo puso en Supabase el 8-dic** (lo generé yo en `~/Desktop/Chirogra – código de revisión
   (REVISION_CODIGO).txt`, nunca en el repo). Él ya lo probó en su iPhone (salió «es para una cuenta sin bancos
   conectados», lo esperado: el código vale). Falta ponerlo en las notas de App Store Connect en lugar de `[CÓDIGO]`.
4. Quitar una captura del iPad y del Mac para que entre `05-banco`.
5. Enviar la 1.5.0, solo con su permiso.

**BUILD 80 SUBIDO (7-dic, mañana, iOS y Mac; `version-1.5` en `2aac6cf` + docs, SIN EMPUJAR):** los logos de los
comercios (esquema 8, ya en Producción de CloudKit; `banco` v17 desplegado), la tarjeta «Por revisar» de Banca como su
canvas y el código de prueba para la revisión de Apple. Commits `a316336` (revisión de Apple), `56019f9` (logos y
tarjeta) y `2aac6cf` (número de build). Subido con `xcodebuild -exportArchive` desde una copia limpia, como el 79 (el
aviso de LinkKit sin dSYM sale igual que en el 79).

**Logos de los comercios (6-dic, noche, 4; 7-dic: en el build 80):** él los quiere en la 1.5.
Esquema 8 (`merchantLogoURL`, `merchantCategory` en `BankTransaction`, DATOS-V8.md) DESPLEGADO A PRODUCCIÓN de
CloudKit por él el 7-dic; `banco` v17 (manda `logo` y `categoria`) DESPLEGADO el 7-dic con su permiso («Hacer las
3»). Interfaz según su canvas (página 6) en `MerchantLogo.swift`, y la tarjeta «Por revisar» de Banca como su canvas
(4 movimientos, sin ✓, «Ver los N movimientos»). Detalle en PLAN-1.5 «Dónde va (7-dic, mañana)» y «(7-dic, madrugada)».
Los que ya llegaron: el usuario pidió rellenarlos (7-dic); hecho en `0ba67da` y SUBIDO en el build 81 (DATOS-V8 «Los
que llegaron antes»).

**Banco falso para Apple (6-dic, noche, 3; servidor DESPLEGADO, app commiteada para el build 80):** «¿Tienes un código
de prueba?» en «Conecta tu banco» → `revision` → esa cuenta usa el sandbox de Plaid. Falta el secreto
`REVISION_CODIGO` (lo pone él) y el código en las notas de App Store Connect. Detalle en PLAN-1.5 «Dónde va (6-dic,
noche, 3)».

**BUILD 79 SUBIDO (6-dic, noche, iOS y Mac; `version-1.5` en `38d6a57` + docs, SIN EMPUJAR):** arregla los cierres
del iPhone en «Por revisar» (0x8BADF00D en los builds 76 y 77: la bandeja con cientos de movimientos del banco pedía la
propuesta de cada uno leyendo la cuenta entera; ahora `BankMatchIndex`, de 120 s a 0,13 s con 820) y trae la
revocación de Apple al borrar la cuenta. Detalle en PLAN-1.5 «Dónde va (6-dic, noche, 2)» y «Lentitud y cierres».
Quedan sin hacer dos lentitudes menores (registrar con libros grandes e Inicio recalculando en cada dibujo).

**Hecho en el chat siguiente (6-dic, noche, commiteado en el 79; detalle en PLAN-1.5 «Dónde va»):** `asistente` v12
desplegada (punto 2), revocar Apple (punto 3: `banco` v13 DESPLEGADO y secretos `APPLE_SIGNIN_KEY`/`APPLE_SIGNIN_KEY_ID` puestos;
`prueba-apple` dice que Apple acepta la llave; la app que manda el código va en el build 79), privacidad, guía y textos de la tienda (punto 4, sin capturas), «Saldo de
ahora» descartado para la 1.5 (punto 5). **Decidido:** Apple prueba el banco con un banco falso (código de prueba, arriba).

**Siguiente, en este orden salvo que el usuario diga otra cosa:**
1. **Lo que traiga de probar el 80 con su banco** (el 80 trae los logos en lo que llegue nuevo; el 79 ya no se colgaba en «Por revisar»): en una conciliación de su cuenta conectada saldrá «Falta tu permiso»,
   porque su banco se conectó antes de los extractos. Primero «Dar permiso para extractos» (Plaid en modo actualizar con
   `products: ["statements"]`), después «Bajar el extracto de [mes]». En Producción no se pudo comprobar que Plaid acepte
   los extractos. Si algo falla, mirar:
   - los registros de la función `banco` (`query_logs`, servicio `edge-function`; «enlace sin extractos» y los errores
     `plaid` con su código);
   - las columnas `extractos_*` de `banco.conexiones`.
2. **Volver a desplegar `asistente`** con `_shared/apple.ts`. La desplegada (versión 11, con el código de la v6) trae su
   propia copia vieja de `apple.ts`, que no conoce `com.chirogra.app.banco.mensual`: quien tenga solo «Chirogra + Bank»
   se queda sin asistente. Pedirle permiso antes de desplegar.
3. **Borrar la cuenta:** `borrarCuenta` (en `banco/index.ts`) quita los bancos, las filas y el usuario de Auth, pero **no
   revoca el token de Apple**. Esto lo exige Apple con Iniciar sesión con Apple. Hace falta que el usuario cree una llave
   de «Sign in with Apple» (.p8) en el portal de desarrollador y la ponga en los secretos (no pedirla en el chat).
4. **Antes de enviar la 1.5** (prometido a Plaid):
   - privacidad con el banco y Plaid en `sitio/privacy` y `sitio/privacidad` (hoy no nombran Plaid; se publican al unir
     con `main`);
   - App Privacy de la tienda con los datos del banco (información financiera y correo, ligados a la persona, sin
     rastreo);
   - textos de la 1.5.0 en APP-STORE.md (descripción, What's New, notas para Apple: hoy dicen «there is no bank
     connection», y hay que explicar cómo probar el banco);
   - la guía (es/en) con el banco y las capturas.
5. **Saldo al momento** (`/accounts/balance/get`, $0.10 la llamada) al conciliar:
   - el servidor ya tiene la acción `saldo` y la app tiene `BankServer.balances(serverID:)`, pero **nada la llama**;
   - «Hoy» enseña el saldo que trae cada sincronización.
   Preguntarle si quiere un botón «Saldo de ahora» en la 1.5.
6. **QA completa** (iPhone, iPad, Mac, es/en), build y envío de la 1.5.0 con «Chirogra + Bank».

**Para probar:**
- **Mis simuladores del banco:** «Chirogra Banco iPhone» (`681D17DD`) y «Chirogra Banco iPad» (`49484598`). Los de
  capturas: `02059FCC` y `5CEE9169`. **No tocar `BEB1EA39`** (Tamio).
- **Flags del simulador:** `-iCloudSyncEnabled NO -qa.suscripcion activa -qa.bancoPrueba <BANCO_PRUEBA>`. Además:
  - en el iPhone, `-qa.pestana banking -qa.bancoBancos 1` (en el iPhone no sirve `-qa.seccion bankConnected`);
  - `-qa.bancoConectar 1` conecta First Platypus;
  - `-qa.extracto bajar|bajando|lento|noEsta|error|permiso|noDa|sinInternet|sinPlan` fuerza los casos del extracto.
    En el iPhone, la lista baja sola hasta la sección: el simulador no se puede desplazar.
- **Mac:** una copia con otro bundle id (`com.chirogra.qa.banco`, construida con flags de xcodebuild, sin iCloud). Se
  borró al terminar el 6-dic: rehacerla si hace falta.
- **`BANCO_PRUEBA`:** no está en el repo ni en la memoria. Lo tiene el usuario.
  - Si el chat no lo tiene, pedirle que lo deje en un archivo del scratchpad, nunca en el chat.
  - Si no lo encuentra, generar otro (`openssl rand -hex 24`) y que lo cambie él en los secretos.
  - **Nunca imprimirlo.**
- **Servidor con curl:** cabecera `x-chirogra-prueba` y `{"accion": …}`. Las acciones están en la cabecera de
  `servidor/supabase/functions/banco/index.ts`.
  - El usuario de pruebas del sandbox tiene un **tope de 10 conexiones**: desconectar las de prueba al acabar (quedan unas 8,
    no cobran).
  - La función se despliega con el MCP de Supabase (`deploy_edge_function`, `verify_jwt` false) con `banco/*.ts` y
    `_shared/apple.ts`. El chequeo de tipos se hace con `deno@2` de npm.
- **Plaid:** equipo «Chirogra» `6b04d81ce1b977000ef535cc` (Statements, Transactions y Balance aprobados el 24-nov). El
  conector de Plaid de Claude solo lee.
- **El MCP de Supabase no deja crear secretos** (`create_edge_function_secret` lo rechazó el clasificador): los pone el
  usuario en el panel.

**Precio del asistente:** decidido el 8-dic, se queda igual (PLAN-1.5 «Dónde va (8-dic)»). Pendientes pequeños que pueden ir en la 1.5: «Impuestos estimados» en
la lista de Más del iPhone y los de «Lo siguiente» 2 y 3.

## Estado

- **Asistente, puntos 1 a 4 de lo que faltaba (26-nov tarde, build 69):**
  1. **Registrar con una frase:** herramientas `preparar_gasto`, `preparar_factura`, `preparar_cobro` y `preparar_cita`
     (`Assistant/AssistantDrafts.swift`). La app busca proveedor, categoría, cuenta, cliente o factura en los libros y
     enseña una tarjeta con «Guardar» y «Editar» (el editor de siempre, relleno: `ExpenseEditorView(prefill:onSaved:)`,
     `AppointmentEditorView(prefill:)`). La factura se guarda como borrador («Guardar borrador» → «Abrir el borrador»).
     Nada se guarda sin pulsar. Lo guardado se le dice a Claude en la pregunta siguiente («[Nota de la app]»).
  2. **«Ir a…»:** `abrir_pantalla` con 29 pantallas (`AssistantScreens`; los ids, iguales en `herramientas.ts`). El botón
     sale debajo de la respuesta.
  3. **`sales_tax`** (pendiente, periodo en curso y anterior con fecha límite) y **`buscar_movimientos`** (gastos,
     facturas por pagar, facturas y cobros con totales por tipo).
  4. **⌘K abre el asistente** (Mac e iPad con teclado) y **la búsqueda pasa a ⌘F** (decisión del usuario del 26-nov). La
     guía de la web todavía dice ⌘K para buscar: cambiarla con los textos de la 1.4.
  - **Servidor: función `asistente` versión 6** (30-nov: v5 sin las «Novedades de la 1.4» provisionales, que ahora
    explica la guía publicada; probado con «¿Cómo pongo una cita que se repite…?», contesta con la guía e «Ir a Agenda»). La app nueva manda `capacidades: ["borradores", "pantallas"]` y solo
    entonces el servidor le da esas herramientas e instrucciones: el build 68 sigue igual que antes.
  - Probado en el simulador (iPhone, `-qa.asistentePregunta`): gasto de Adobe, factura a Hotel Mirador, cobro de Clínica
    Del Valle, cita con Café Aurora, «¿cómo registro un cobro?», sales tax y «¿cuánto le he facturado a Hotel Mirador?».
    Pruebas nuevas: `AssistantDraftsTests` (9) y 3 más en `AssistantToolsTests`.
- **Puntos 5 a 9 (26-nov noche, commit `fcd68e7`, EMPUJADO; van en el build 70):**
  5. **Avisos:** tres tipos nuevos en la campana (`NoticeKind.budgetExceeded`, `.estimatedTaxDue`, `.appointmentToInvoice`;
     `notices(asOf:calendar:basis:)`), «Pregúntale al asistente» en cada aviso (abre el asistente con la pregunta
     escrita, sin mandarla: `AssistantState.compose`) y el **resumen diario** (`Home/NoticeDigest.swift`): una
     notificación al día a la hora elegida, solo con lo nuevo (o lo que vence ese día) y las citas, programada 7 días por
     adelantado; tocarla abre la campana (`ClientsRouter.open(_, route: .notices)`), «Preguntar al asistente» abre el
     asistente. `NotificationRouter` es el delegado de notificaciones (también enseña las de citas con la app abierta).
     Ajustes › Avisos (`SettingsPage.notices`): resumen diario (apagado de entrada) y avisos de citas.
  6. **Mac › Impuestos estimados:** inspector con «Registrar pago al IRS» (`IRSPaymentSheet(inline: true)`), canvas
     `MacApartado`.
  7. **Privacidad:** `sitio/privacidad` y `sitio/privacy` con la sección del asistente (se publican al unir con `main`);
     la pantalla de permiso dice ahora «Chirogra no guarda… Anthropic no las usa para entrenar»; etiqueta de App
     Privacy en APP-STORE.md («App Privacy desde la 1.4»), la marca el usuario.
  8. **Textos:** guía (es/en) con El asistente, Agenda (Schedule en inglés), Impuestos estimados, el resumen diario y
     ⌘F/⌘K; APP-STORE.md «Versión 1.4.0» (promocional, secciones de la descripción, What's New, notas para Apple).
     Capturas de la tienda y de la guía HECHAS el 30-nov (ver «Último chat»); la guía nueva está publicada y las
     «Novedades de la 1.4» provisionales ya no están en el prompt del servidor.
  9. **QA (iPhone, iPad, Mac, es/en):** **el Mac no tenía permiso de red saliente** (`ENABLE_OUTGOING_NETWORK_CONNECTIONS`,
     com.apple.security.network.client): en los builds 68 y 69 del Mac el asistente siempre dice «No hay conexión»;
     arreglado en project.yml y pbxproj, va en el 70 (duda abierta: el usuario dice que en el Mac «hay conexión»; ver «Último chat»). Además: un cobro sin factura que cuadre ya no enseña tarjeta
     (`AssistantDraft.isShown`, Claude pregunta cuál), la tarjeta incompleta se sustituye por la corregida, «Buscar ⌘F».
  - **Burbuja en el Mac (26-nov, petición del usuario):** la burbuja flotante también en el Mac (antes un botón de la
    barra), de 48 pt, abajo a la derecha de la parte principal de la pantalla: las pantallas con inspector propio marcan
    esa parte con `.assistantBubbleArea()` (preferencia `AssistantBubbleArea`) y la burbuja queda a la izquierda del
    inspector, sin tapar sus botones. Vista en Inicio (con y sin inspector), Facturas, Agenda y con el asistente abierto.
  - **Después:** el precio de la suscripción con el asistente, cuando haya más clientes.
- **Servidor del asistente EN MARCHA (26-nov), en el build 68:** proyecto de Supabase **«Chirogra»**
  (`nybetiuxfzkbfoijssfo`, organización Chirogra, plan gratis), función `asistente` desplegada (versión 2) y esquema
  `asistente.uso` creado. Código en `servidor/` (README ahí). Secretos: `ANTHROPIC_API_KEY` y `ASISTENTE_PRUEBA` (los
  puso el usuario; la de prueba está en el scratchpad de la sesión, `asistente-prueba.txt`, y en la app Debug va con
  `-qa.asistentePrueba`). Probado en el simulador con `-qa.asistentePregunta`: contesta «¿cómo registro un cobro?» con la
  guía y «¿cuánto gané y en qué gasté más?» con dos herramientas (cifras iguales a Inicio). Uso medido: la primera
  pregunta escribe ~17 mil tokens en caché (~$0.09); con la caché caliente, ~$0.02 por pregunta. Falta: probar la
  compra real (TestFlight), respuestas que se escriben poco a poco y los borradores (preparar_gasto…).
- **Icono «Ecuación» (27-nov, commit `a0574a4`, en el build 71):** la ecuación
  contable en tres bloques sobre azul marino (activos azafrán a la izquierda; pasivos blancos y capital gris a la
  derecha). Archivo del usuario copiado tal cual a `App/AppIcon.icon`; `LogoMark` y la bienvenida con `LogoGlyph` nuevo
  (la bienvenida dibuja los tres bloques uno a uno); **desde el 30-nov el asistente también lleva los bloques**
  (`AssistantMark` con `LogoGlyph`, sin el fondo; pasivos en `Palette.brand` y capital en la marca al 50 %, porque el
  bloque blanco no se ve sobre el vidrio claro; `AssistantGlyph` borrado; va en el build 72). Detalle en
  CONTEXTO, «Ícono». **Web publicada:** `sitio/img/icono.png` y las capturas `bienvenida-es/en.jpg` de la guía, en
  `main` (`de19b72`, solo esas tres imágenes; el resto de la web de la 1.4 sigue esperando a la unión con `main`).
  Comprobado: compila iOS y Mac, el icono compilado del Mac sale bien y la bienvenida del Mac (copia
  `com.chirogra.qa.icono`) dibuja el logo nuevo.
- **Último build: 78 (1.5.0, 6-dic), en TestFlight iOS y Mac** (extractos y la tabla de cuentas del Mac; 75 a 77 en la tabla y en «Último chat»). La 1.4.0 salió con el **74** (enviado el 5-dic, APROBADO el 6-dic). Antes: 73 (30-nov, recorrido corto sin repetir lo de «Aprende haciendo») y **72 (1.4.0, 30-nov): el 71 con el asistente en bloques.** Antes: **71 (1.4.0, 27-nov): el 70 con el icono «Ecuación»** (subido por el chat del tutorial, iOS y Mac).
  Antes: **70 (1.4.0, `4f77961`)**, lo subió a TestFlight el chat del tutorial el 26-nov noche (comprobar en TestFlight que
  llegó iOS y macOS): tutorial «Aprende haciendo» ([TUTORIAL-GUIADO.md](TUTORIAL-GUIADO.md)) + puntos 5 a 9 + burbuja del Mac.
  Antes: 69, subido el 26-nov (`805125e`): los puntos 1 a 4 del asistente (arriba). Antes: 68,
  el asistente contesta preguntas escritas con el servidor (el usuario lo probó con su suscripción real el 26-nov: entró como
  «sub», 1 pregunta, ~7 centavos). Antes: 67, subido el 26-nov: el asistente con los lápices del icono en vez
  de la chispa, y en el iPad y el Mac su panel con cabecera propia (la «X» dentro del panel), línea divisoria y fondo
  gris más claro (`Palette.assistantPanel`). Antes: 66 (1.4.0), subido el 25-nov (`c0c2e33`): agenda (avisos y Calendario),
  impuestos estimados y asistente sin servidor. **Esquema 6 de CloudKit creado en Desarrollo el 25-nov
  (`-qa.esquemaCloudKit 1` → «listo») y DESPLEGADO A PRODUCCIÓN por el usuario el 25-nov** («Deploy Schema Changes…»):
  el 66 ya se puede usar con libros reales.
  Antes: 65 (1.3.0, 23-nov, `00ace74`): auditoría técnica y pruebas de interfaz. Antes: 64 (21-nov noche, icono «chirogra pencils»); del 22 al 63, en la tabla.
- **En App Store Connect:** la **1.4.0 (iOS y macOS, build 74) quedó APROBADA el 6-dic** (lo dijo el usuario; se
  envió el 5-dic). Antes: la **1.0 quedó aprobada el 22-nov con el build 15**, y **la 1.3.0 (iOS y macOS, build 64,
  con la suscripción «Chirogra para contadores») está APROBADA y EN LA TIENDA** (lo dijo el usuario el 25-nov; textos en
  APP-STORE.md, «Envío de la 1.3.0 tras aprobarse la 1.0»). El 65 (auditoría técnica) solo está en TestFlight: sus
  arreglos y los de los testers salen con la siguiente versión (1.4, o una 1.3.1 si algo es grave). Se saltaron la 1.0.1, la 1.1 y la 1.2 (decidido el 13-nov): el «What's
  New» junta las tres. iOS y Mac llevan textos distintos (el Mac sin recorrido ni líneas del iPhone/iPad, y «adjunta» en
  vez de «escanea» recibos). Si Apple rechaza algo, el usuario trae el mensaje del Resolution Center. Si la web de App
  Store Connect falla (sin apps, lo saca al entrar), suele ser la sesión de Safari (pestaña privada / borrar datos).
- **Rama de trabajo: `version-1.4`** (1.4.0, creada el 25-nov desde `version-1.3` en `81f8708`; build 66; empujada el
  25-nov junto con `version-1.3`). La 1.4
  tiene su canvas: https://claude.ai/artifact/GDQsZiSZRruwx3PhhLytyt (encargo en [DISEÑO-1.4.md](DISEÑO-1.4.md)).
- **Ramas:** `version-1.3` con el 65, sus docs y `81f8708` (arreglos de Yurii S.), **empujada el 25-nov** (GitHub Actions en verde: pruebas, compilación y
  las 4 de interfaz). `main` en `83b1db4` (build 50 y la web con «Kairogra»), empujada el 17-nov; los builds de después
  no tocan la web (`sitio/`, se publica desde `main`), así que no hace falta moverla.
- **Testers externos** (Userbrain, Beta Family, UXtweak) entran con el enlace público
  https://testflight.apple.com/join/RGwqqUyw; el usuario asigna cada build a ese grupo (el 22-nov seguían con el 61).
- **Aparatos del usuario:** iPhone con TestFlight (build 59 el 21-nov). **iPad Pro 12,9″ con el Debug del código del
  61** (Producción), instalado a petición suya el 21-nov: ahí la hoja de planes sale al abrir porque el Debug usa otra
  tienda de prueba sin su suscripción (no es un fallo; CONTEXTO, «Dónde nos quedamos»). Mac: TestFlight.
- **Capturas de la tienda:** las seis `00-bienvenida.png` de `~/Desktop/Chirogra – capturas App Store` (en y es; iPhone
  6.9, iPad 13, Mac) **rehechas el 23-nov** con el icono «chirogra pencils»; las viejas, en «Anteriores bienvenida (logo
  χ)» de la misma carpeta. El logo de `~/Desktop/Chirogra-logo` (cuadrado a sangre y redondeado, 1024 px, sRGB)
  **rehecho el 23-nov** con el icono nuevo (los viejos, en «Anteriores (logo χρ)»); el cuadrado es el del App profile de
  Plaid. **Con el icono «Ecuación» (27-nov) hay que rehacer las dos cosas otra vez** antes de enviar la 1.4 (y cambiar
  el logo del App profile de Plaid si el usuario quiere).
- **Plaid para la 1.5 (antes 2.0):** equipo nuevo **«Chirogra»** (`6b04d81ce1b977000ef535cc`; el de Tamio es otro),
  solicitud enviada el 23-nov y **PRODUCCIÓN APROBADA el 24-nov** (Pay As You Go; Transactions, Balance y Statements; uso
  «SMB bookkeeping»). Tareas del Home del panel **hechas por el usuario el 26-nov** (con este chat): casos de uso de Data
  Transparency (solo «Track and manage your finances» y «Do business accounting»), Compliance Center «Up to date», App
  profile (descripción de 250 caracteres) e Institutions guardado. La página de vuelta `https://chirogra.com/plaid-oauth`
  y el `apple-app-site-association` están publicados en `main` (`b0d14fe`). **Falta:** que el usuario añada esa URL en
  Developers › API › Allowed redirect URIs (comprobar con él). Política de seguridad para el cuestionario en
  [SECURITY-POLICY.md](SECURITY-POLICY.md) y en PDF en `~/Desktop/Chirogra-Information-Security-Policy.pdf` (si se
  cambia, regenerarlo: Markdown → HTML → Chrome sin cabecera). Dependabot (alertas y actualizaciones de seguridad), escaneo
  de secretos y protección al empujar **activados el 23-nov** en el repo (público; 0 alertas). Compromete además a borrar del buzón lo no recogido en 30 días y a borrar la cuenta desde
  la app.
- **Orden de versiones (decidido el 25-nov):** **1.4** agenda + asistente con Claude + **apartado para impuestos
  estimados** (pedido de un cliente, confirmado el 25-nov) → **1.5** banco con Plaid y plan «Chirogra + Bank» (reutiliza
  el servidor de la 1.4) → **2.0** contador dentro, Stripe y nómina. Planes en [PLAN-1.4.md](PLAN-1.4.md) y
  [PLAN-2.0.md](PLAN-2.0.md) (§1 Plaid es ahora la 1.5).

El detalle de cada build del 49 al 64 (los antiguos puntos «0.» de «Lo siguiente») se quitó el 23-nov para que no se
acumule: está en `git show 1fe35ff:docs/RESUMEN-PARA-SEGUIR.md` y en los mensajes de los commits.

| Build | Commit | Qué trae |
|---|---|---|
| 22 | `3662619` | Bienvenida en carrusel animado (opción B del canvas «Chirogra — Bienvenida»). |
| 23 | `5473946` | Panel de clientes del plan para contadores (canvas del usuario «Chirogra — Panel de clientes», encargo en [PANEL-CLIENTES.md](PANEL-CLIENTES.md)). |
| 24 | `d7c2e0a` | «Reclasificar gastos…» en lote; tasa al cambiar de estado en Ajustes; errores del alta visibles; aviso 1099 del Mac; Puerto Rico 10.5 % comprobado. |
| 25 | `f23f5a7` | Arreglos de la QA con tres agentes (iPhone, iPad y copia del Mac): «+» de Inicio en solo lectura, gráfica de Inicio, «Por cobrar» filtrado, ventana del Mac, panel, textos y plurales. |
| 26 | `eccaaa9` | Tarjeta del mes de Gastos con la base de Inicio (decisión del 10-nov, cambia la del 2-nov), letra grande, tasas en orden estable, signo «−», «Seguridad» en Más. |
| 27 | `7095e90` | «With receipt» en el filtro de Gastos en inglés (faltaba en el catálogo) y prueba que exige en el catálogo las etiquetas de los enums. |
| 28 | `b379921` | Panel de clientes: fila elegida legible (blanco sobre Tinta) y columnas Sales tax, Avisos y Última actividad sin cortar. |
| 29 | `713ecd2` | Con la app en inglés, la empresa de ejemplo sale en inglés («Rios Design & Build»), también con la región en español. |
| 30 | `e56f45c` | Tarjeta de deducibles de Impuestos: «Export for My Accountant…» ya no se parte en tres líneas (iPad) ni se corta (Mac); si no caben, los botones van uno debajo del otro. **Último de la 1.1.** |
| 31 | `b4d04c5` | **Versión 1.2.0** (rama `version-1.2`): ajustes del contador, bitácora de cambios, Dividir y motivo al excluir. Esquema 5 desplegado y probado en Producción. |
| 32 | `0b4137d` | 1.2.0: la última página de la bienvenida pregunta «¿Para quién llevas los libros?»; camino del contador (canvas «Chirogra — Contadores», opción A). |
| 33 | `87e7a39` | 1.2.0: arreglos de la QA con tres agentes (11-nov): campos de Banca que no tomaban el toque (`labeledField` con el estilo del sistema), Dividir con cuenta e importe en filas separadas, filtro «Del contador» en el diario del iPhone y el iPad, bitácora con fechas «5 nov 2026», «−$» y estados de estimado en palabras, textos de Excluir y del alta del contador, letra grande en la bienvenida. |
| 34 | `e802c4b` | 1.2.0: «Saltar» de la bienvenida del iPhone y el iPad en cápsula de vidrio (el usuario no lo veía como texto suelto). |
| 35 | `a89b78f` | 1.2.0: «Ocultar» / «Mostrar» en los «Primeros pasos» de Inicio también sin movimientos (`homeSetupStepsHidden`, por aparato). |
| 36 | `3e50675` | 1.2.0: **sales tax por código postal dentro de la app**: 27,583 ZIP en 34 estados (24 con tasa de condado y ciudad, 10 solo con la del estado). Se sugiere en el alta, en Ajustes y en el cliente. `scripts/tasas/`, DATOS-V5.md. |
| 37 | `e002ed1` | 1.2.0: filas con campo que toman el toque en toda la fila (`.fieldRow()`: descuento, Enviar, presupuesto, plantillas, monto parcial); títulos en los importes de reembolso, nota de crédito y pago de sales tax; «Base: …» en menú con letra de accesibilidad. |
| 38 | `6616919` | 1.2.0: **arreglos de la QA de Hudson** (prueba completa como empresario, contador y auditor; informe en el worktree `Chirogra-QA-Hudson`, carpeta `QA/` sin seguimiento): cierre con motivo obligatorio sin contraseña, «Registrar con fecha» del primer día abierto, «Fijar contraseña y cerrar», «Libros cerrados hasta…» en Inicio, aviso bajo las fechas cerradas y «Cambios después del cierre» (pantalla y paquete del contador); reclasificar lo conciliado sin romper la conciliación; impuesto incluido en $0; fecha al convertir estimado; vencimiento de proveedor; «Saldada: cobrado + crédito»; Total y Saldo en el Mac; alta sin tipo de negocio elegido; guía al día. 330 pruebas; 22/22 controles de Hudson. |
| 39 | `afeb040` | 1.2.0: **pestañas y favoritos a elección en el iPhone** (decisión del usuario del 12-nov): «Más › Personalizar» › Pestañas (entre Inicio y Más, fijos, caben 3 herramientas a elección y en orden) y Favoritos (arriba de Más, sin límite); mantener pulsada una herramienta de Más la añade. Por aparato (`phone.tabs`, `more.favorites`). `Shell/PhoneShortcuts.swift`, guía es/en, `PhoneShortcutsTests` (335 pruebas). |
| 40 | `a2fe01e` | 1.2.0: **Seguridad aparte de iCloud y copias** (pedido del usuario: las dos filas de Más abrían la misma pantalla) y el resto de la QA de Hudson: «Mover dinero» (traspaso, pagar la tarjeta, retiro y aportación) en el «+» de Inicio y en cada cuenta de Banca; ficha de la cuenta con «Entró / Salió»; «Máximo $X (saldo pendiente)» al cobrar; «N ya importados · M nuevos» al reimportar; el ZIP del alta propone el estado; bitácora «Categoría: A → B»; factura con cobros con «Editar» y «Anular» desactivados y el motivo. 338 pruebas. |
| 41 | `ae9ced3` | 1.2.0: **icono nuevo, la χ cursiva** (archivo del usuario «chirogra greek inicials.icon»), también en `LogoMark` (`ChiGlyph`, sacado del SVG), en la animación de la bienvenida (contorno y luego relleno) y en la web. |
| 42 | `36c85ad` | 1.2.0: **lo borrado no vuelve de iCloud**: cada empresa borrada se apunta en el almacén de clave-valor de iCloud (`DeletedCompanies`, permiso `ubiquity-kvstore-identifier` nuevo) y todos los aparatos la vuelven a borrar si alguien la sube otra vez; las automatizaciones esperan a la importación al abrir; **«Borrar todo y empezar de cero…»** en Ajustes › iCloud y copias (escribir BORRAR; espera a que el borrado suba). 343 pruebas. |
| 43 | `809bb88` | 1.2.0: **iconos de color en las subsecciones de la barra lateral** (Mac e iPad; decisión del usuario del 13-nov) y **hoja de planes del Mac** sin los botones de StoreKit encima del segundo plan («Restaurar compras» y «Canjear código» como enlaces, 760 de alto). |
| 44 | `7825510`…`79e8272` | **1.3.0** (rama `version-1.3`): H04 (flechas de periodo en los reportes del iPhone), H19 (antigüedad y conciliaciones en el paquete del contador) y H22 (etiquetas de VoiceOver). |
| 45 | `55add7e` | 1.3.0: icono χρ (χ blanca, ρ azafrán) en la app, la bienvenida y la web. |
| 46 | `786f6fa` | 1.3.0: la tabla de Clientes del iPad ya no pinta su fondo blanco (`.scrollContentBackground(.hidden)`): va sobre el gris de la pantalla y se distingue de la barra lateral (pedido del 15-nov). |
| 47 | `1f96a17` | 1.3.0: **el alta ya no se vacía al salir y volver a la app** (test de Userbrain): `RootView` solo enseña la pantalla de espera de iCloud en la primera importación (`sync.isFirstImport`, antes `isSyncing`, que volvía a ser cierto cada vez que la app volvía al primer plano). |
| 48 | `f99bd71` | 1.3.0: tras el 2.º test de Userbrain: en la factura del iPhone el **precio en su propia fila** (campo con borde) y tocar «Total de la línea» lleva al precio; **«Guardar borrador» con texto** en vez del ✓; **Inicio con cifras en color** (ingresos verde, gastos rojo, ganancia color de marca o rojo si es negativa; también la gráfica y el Mac), «Ganancia del mes» / «Profit this month» y «Sales tax you owe». 346 pruebas. |
| 49 | `292f269` | 1.3.0: arreglos de los testers de Userbrain: 7 días de uso libre, confirmación de factura de $0, «Para guardar, falta: …», franja de iCloud con 20 s de gracia, pista para personalizar la barra, «Se pronuncia «Kairogra»». 346 pruebas. |
| 50 | `9f32335` | 1.3.0: aviso de iCloud en una línea con «×» (sin cuenta, nota azul que no vuelve; «Detalles» con el código), «Marcar como pagada · $X», botón «Precio» en la barra del teclado, «Registrar gasto» en la ficha de la cuenta, «Por cobrar» en grande. 346 pruebas. |
| 51 | `4d84399` | 1.3.0: recorrido de la primera vez en cada pestaña del iPhone (estilo A «Foco» de Claude Design), «Ver el recorrido otra vez» en Más › Ayuda; fuera la pista de personalizar la barra. 346 pruebas. |
| 52 | `5643a27` | 1.3.0: tras un tester de Beta Family: al borrar los datos de ejemplo el recorrido vuelve a salir con la empresa propia; «Sin cuenta ni contraseña: tus libros se quedan en tus aparatos y en tu iCloud.» en la última página de la bienvenida. 346 pruebas. |
| 53 | `a5f6468` | 1.3.0: tras Yurii S. (tester de pago de Beta Family; iPhone 16e, iOS 26.7.1, letra XL, región de Ucrania, oscuro): en Ventas, si «1 570,00 US$ of 2 570 US$» no cabe junto al cliente, «of …» baja a su línea (salía «M…»); «Ver el recorrido otra vez» lleva a Inicio; defensa del hueco del teclado sin teclado (`ignoringStaleKeyboardSpace`; lista cortada y barra de Total a media pantalla, no reproducido). 346 pruebas. |
| 54 | `801e8c3` | 1.3.0: **«Tutorial completo»** en Más › Ayuda (cada pantalla del iPhone explica todos sus botones la primera vez; el corto no cambia); **iOS 27**: los pasos que iluminan botones de la barra de arriba ya no se saltan (`marcoEnVentana` mira `accessibilityElements`); en Inicio el recorrido ilumina el título del grupo con su tarjeta (iPhone 13 mini, Jiga T. de Beta Family). 177 + 75 pruebas. |
| 55 | `216d429` | 1.3.0: tras Yurii S. (Beta Family, build 54; iPhone 16e, formato de Ucrania, oscuro): **campos de dinero** que se editan sin la moneda (`MoneyField`: «10,99» al escribir, «10,99 US$» al salir; antes lo tecleado se pegaba tras «US$» y el importe no cambiaba: «10,99 US$80», «1,00 US$896253»; en EE. UU. «$510.99»); lee coma o punto decimal; **difuminado** (`.ultraThinMaterial`) en la primera tarjeta de cada recorrido, la que no ilumina nada. 177 + 75 + 87 pruebas (`ScreenSmokeTests` ya se caía en el 54: `ImageRenderer`, «no current update to enqueue action to»). |
| 56 | `130588b` | 1.3.0: tras Eric (Beta Family, build 55; iPhone 13, iOS 27.2.1; app 3/5, recomendación 2/5) y un **repaso visual** de toda la app. 350 pruebas (94 + 181 + 75). |
| 57 | `c13f955` | 1.3.0: en «Nuevo gasto › Recibo» los tres botones (escanear, foto, archivo) vuelven a ir **uno por fila**; salían amontonados en una sola (captura del usuario con el 56; venía del 54). 350 pruebas. |
| 58 | `944e0ad` | 1.3.0: **Clientes** sin avisos encimados (con un filtro vacío, «Nothing to handle» se montaba sobre «¿Llevas los libros de otro negocio?»; captura del usuario) y **«Idioma»** en Más › Moneda y formatos lleva a Ajustes › Apps › Chirogra. 350 pruebas. |
| 59 | `34f6cc0` | 1.3.0: **anular un cobro** (pendiente del informe de Eric): cada cobro en su fila de «Actividad» de la factura; tocarlo o «⋯ › Anular cobro…» lo revierte en su fecha, la factura vuelve a quedar pendiente y el movimiento del banco enlazado vuelve a «Por revisar». 355 pruebas. |
| 60 | `229695f` | 1.3.0: **iPad**: Conciliación y Reglas con lista y detalle; repaso de diseño de las 27 secciones (títulos de columna enteros, «Facturas», icono de color en Banca, Libro mayor con título grande, lápiz de Editar); detalles a 720 pt y reportes a 820 pt **centrados**; tabla de líneas de la factura alineada; **recorrido de la primera vez en el iPad**. 355 pruebas. |
| 61 | `8dbdd3b` | 1.3.0: `fieldBox` con 8 pt arriba y abajo («Notas y términos» de la factura ya no pega el texto arriba); en los detalles del iPad el dato gris va **en la misma línea** que el título (`TituloConDetalle`: líneas de factura, estimado, factura por pagar y asiento; historial del gasto). Capturas del usuario. 355 pruebas. |
| 62 | `b0a1777` | 1.3.0: revisión externa del 21-nov: copias `.chirogra` **con contraseña** (AES-GCM, PBKDF2; se pide al restaurar), números de documento repetidos tras sincronizar se renumeran (`resolveNumberCollisions`, bitácora y aviso), **sin `fatalError`** si la base no abre (`StoreRecoveryView`); iPad: todas las listas como Inicio. `scripts/verificar.sh` y GitHub Actions (`pruebas.yml`, runner `xcode-27`). |
| 63 | `864153d` | 1.3.0: iPad: Libro mayor, Cierre, Bitácora e Impuestos a 820 pt centrados; Ajustes en la tarjeta gris; Bitácora con lista y detalle; más aire en deducibles y estados. Capturas del usuario. |
| 64 | `b2c8e43` | 1.3.0: **icono «chirogra pencils»** (lapicero y lápiz cruzados en χ, ρ azafrán con brillo de lupa; archivo del usuario), también `LogoMark` y la bienvenida (`LogoGlyph`), el icono de la web y las capturas de la guía. **Enviado a revisión** (1.3.0 iOS y macOS) el 22-nov. |
| 65 | `00ace74` | 1.3.0: **auditoría técnica** (base caja con notas de crédito y saldo a favor, suma SHA-256 en las copias, aviso de iCloud en local, saldos rehechos tras sincronizar, importes en 128 bits, sales tax de las notas, aviso de tabla por ZIP vieja, no anular facturas con nota) y **pruebas de interfaz** en el repo (`PruebasInterfaz`, `scripts/interfaz.sh`). 403 pruebas + 4 de interfaz. |
| 66 | `c0c2e33` | 1.4.0: agenda (avisos, Calendario), impuestos estimados, asistente sin servidor (esquema 6). |
| 67 | `aea107d` | 1.4.0: asistente con los lápices de Chirogra; panel del iPad y Mac con cabecera, «X», línea y fondo más claro. |
| 68 | `7f3d0e4` | 1.4.0: el asistente contesta preguntas escritas con el servidor de Supabase «Chirogra» (Claude Opus 5.5 y herramientas en el aparato). |
| 69 | `805125e` | 1.4.0: asistente que registra con una frase (gasto, factura, cobro, cita), botón «Ir a…», sales tax y buscar movimientos; ⌘K asistente, ⌘F buscar. |
| 70 | `4f77961` | 1.4.0: tutorial de seguir «Aprende haciendo»; avisos nuevos en la campana y resumen diario (Ajustes › Avisos); Mac con permiso de red, inspector «Registrar pago al IRS» y burbuja flotante; privacidad y guía de la web; textos de la tienda. |
| 71 | «Build 71» | 1.4.0: icono «Ecuación» (tres bloques: activos, pasivos y capital), `LogoMark` y bienvenida; el asistente sigue con los lápices. |
| 72 | «Build 72» | 1.4.0: el asistente con los tres bloques del icono (`AssistantMark` con `LogoGlyph`); guía y web de la 1.4 publicadas. |
| 73 | «Build 73» | 1.4.0: el recorrido corto de Ventas y Gastos ya no repite «Crea una factura» ni «Anota un gasto» si la persona los hizo en «Aprende haciendo». |
| 74 | «Build 74» | 1.4.0, **el build para enviar la 1.4**: listas del asistente como listas (`AssistantMarkdown`), la burbuja del iPhone se esconde al bajar y vuelve al subir (`AssistantScrollWatcher`), el inspector «Registrar pago al IRS» del Mac ya no se abre con el cursor en la fecha. |
| 75 | `ac83df6` | **1.5.0** (rama `version-1.5`): el banco con Plaid (servidor `banco`, esquema 7, Iniciar sesión con Apple, LinkKit en iPhone/iPad, navegador en el Mac) con el canvas «Chirogra — 1.5», páginas 1, 2, 4 y 5 (cuentas nuevas, avisos push, 30 días sin plan). |
| 76 | `cd8feb3` | 1.5.0: «Conectar mi banco al terminar» en el alta (saldo inicial desde el banco), los 290 textos de la 1.5 en inglés, `banco_apagado` como fallo del servidor. |
| 77 | `7af4123` | 1.5.0: la forma propia del Mac (inspector de la cuenta, «Origen» en Por revisar, tabla de Bancos conectados, hojas de conectar, Ajustes › Cuenta de Chirogra). |
| 78 | `2ac00fc` | 1.5.0: **extractos** al conciliar (bajar del banco o adjuntar el PDF; paquete del contador; servidor `banco` v11) y «Hoy» en la conciliación; en el Mac, «Elige las cuentas» en tabla y los planes en fila. |
| 79 | `38d6a57` | 1.5.0: «Por revisar» ya no se cuelga con cientos de movimientos del banco (`BankMatchIndex`); borrar la cuenta revoca Iniciar sesión con Apple. |
| 80 | `2aac6cf` | 1.5.0: **logos de los comercios** (esquema 8; `banco` v17), la tarjeta «Por revisar» de Banca con 4 y «Ver los N», y el código de prueba para la revisión de Apple. |
| 81 | `079441e` | 1.5.0: rellena el logo y la categoría de los movimientos del banco que llegaron antes del esquema 8 (vuelve a pedir el historial una vez por banco y aparato). |
| 82 | `e58a355` | 1.5.0: ya no se cuelga al tocar un banco en «Bancos conectados» (`BankDetailView.page`), QA de Banca, capturas `05-banco` y la lentitud de Inicio (9,1 s → 1,8 s). |
| 83 | `a6f8f28` | 1.5.0: la revisión de su lista antes de publicar (topes de Plaid en 31 días, tope de gasto del asistente, apuntes de traslape ocultos, esquema 9 solo con índices, rendimiento). |
| 84 | `781dc0e` | 1.5.0: revisión externa: el traslape al reconectar elige por nombre; servidor `banco` v20 con el tope de bancos contado con candado. |

## Último chat (6-dic, de la madrugada a la noche): builds 75 a 78 de la 1.5

- **Qué pidió el usuario, por orden:**
  - «sí» a desplegar la página 5 con servidor (cuentas nuevas, push, 30 días), y luego subir el 75;
  - probar con su banco real;
  - el alta con el banco y el inglés (76);
  - la forma propia del Mac (77);
  - «Haz todo lo pendiente»: la tabla del Mac, extractos, apuntar la 1.4 aprobada y unirla a `main`, limpiar (78);
  - al final, «Empújalo y haz el resumen para iniciar el siguiente chat».
- **Lo que hizo él:** las llaves de APNs y de la App Store Server API, el esquema 7 a Producción, «Chirogra + Bank» en
  App Store Connect, Account Select en Plaid y `PLAID_SECRET_PRODUCTION` (sin ella, el 75 decía «El banco no responde
  ahora»).
- **Fallos del camino:**
  - un reemplazo con regex demasiado ancho se comió unas 200 líneas de `MacBankViews.swift` y `BankingTablePage.swift`
    (deshecho con `git checkout`: reemplazar siempre con el texto exacto);
  - `BankStatementError` ya existía (importar CSV/OFX), así que el nuevo se llama `BankStatementPDFError`;
  - `MacInspectorRow(String) {}` no existe: es `MacInspectorRow(label:) {}`;
  - el tope de 10 conexiones del usuario de pruebas del sandbox.
- **Limpieza:** se borraron la copia de pruebas del Mac (`~/Library/Containers/com.chirogra.qa.banco`) y el simulador
  «Chirogra Alta QA».

## Chat anterior (5-dic, noche): empieza la 1.5 con Plaid

- **Qué pidió el usuario:** «empieza la 1.5 con Plaid». Se creó `version-1.5`, se preguntaron las cuatro decisiones
  (arriba, «Siguiente chat») y se hizo el servidor, el esquema 7 y la app sin diseño. Luego puso los secretos de Plaid,
  el proveedor Apple y la redirect URI, y se probó todo en sandbox. Al final: «comitéalo y súbelo».
- **Fallos del camino:** el primer despliegue de `banco` subió `_shared/apple.ts` como relleno (corregido en la v2,
  comprobado igual al repo); `BankConnection.init` tiene que ir en una línea para `gen-backup.py`; LinkKit choca con
  `Environment`/`Account` y vive solo en `PlaidLinkPresenter.swift`.
- **Nuevo para QA:** `-qa.seccion bankConnected` abre Banca › Bancos conectados.

## Chat anterior (5-dic, tarde): build 74, el que se envía con la 1.4

- **Qué pidió el usuario:** «¿qué falta para terminar la 1.4?» y luego «sí» a los cuatro puntos: las tres cosas vistas
  en las capturas del 30-nov y rehacer `00-bienvenida` con el icono «Ecuación». Todo en el build 74.
- **Listas del asistente:** `Assistant/AssistantMarkdown.swift` parte la respuesta en párrafos, viñetas («- », «* »,
  «• »), listas numeradas («1.» o «1)») con sublistas por sangría y títulos («#»); dentro de cada bloque, Markdown en
  línea como antes. Pruebas en `AssistantMarkdownTests`. Para verlo sin servidor (solo Debug):
  `-qa.asistente 1 -qa.asistenteRespuesta "texto"` (y `-qa.asistentePregunta` para la pregunta).
- **Burbuja del iPhone (eligió «se esconde al bajar»):** `AssistantState.bubbleScrolledAway`; un gesto de arrastre en la
  ventana (`AssistantScrollWatcher`, simultáneo con todo, sin cancelar toques) mira la lista vertical que hay debajo
  del dedo: bajando más de 6 pt se esconde, subiendo o cerca de arriba vuelve; al cambiar de pestaña o de pantalla
  vuelve (`assistantBubbleReturnsOnNavigation`). Un `onScrollGeometryChange` por pestaña no llegaba a las pantallas
  abiertas dentro de ella. iPad y Mac sin cambios. Prueba de interfaz `testLaBurbujaSeEscondeAlBajarYVuelveAlSubir`
  (Inicio y Plan de cuentas desde Más).
- **Mac, Impuestos estimados:** `DateFieldFocusGuard` suelta el teclado si AppKit lo deja en la fecha al aparecer o al
  activarse la ventana (las dos primeras veces). Visto en la copia del Mac.
- **Capturas:** las seis `00-bienvenida.png` rehechas con el icono «Ecuación» (las de los lápices, en «Anteriores 1.3
  (bienvenida lápices)»). iPhone/iPad: `-qa.reiniciar 1 -qa.bienvenida 1`, 10 s de espera; Mac: ventana 1624×979 y
  `componer`. En la copia del Mac, borrar antes las claves «NSWindow Frame…» con `defaults export`/`delete` (el bucle
  de shell no las borraba y la ventana volvía a 1280×820).
- **Prueba del tutorial:** `-qa.recorrido guiado` ahora olvida los recorridos vistos (al repetir la prueba en el mismo
  simulador el corto de Ventas ya no salía y fallaba).
- **Ojo:** «Impuestos estimados» no está en la lista de Más del iPhone (solo en el catálogo de pestañas y en
  Impuestos); no se tocó.
- **Envío de la 1.4 (5-dic, tarde):** el usuario cambió App Privacy («Yes, we collect data»: Other User Content,
  Other Financial Info y Product Interaction; App Functionality, no vinculado, sin rastreo), subió las capturas 00, 01,
  07, 08 y 09, pegó los textos y **envió a revisión iOS y Mac con el build 74**. La descripción con las secciones nuevas
  no cabía en 4000 caracteres: la recortada que se pegó está ahora en APP-STORE.md (arriba, en cada idioma). Copia de
  las 30 capturas y de las dos descripciones en el escritorio, «Chirogra 1.4 – capturas para subir».

## Chat anterior (30-nov): asistente con los bloques, capturas de la 1.4 y unión con `main`

- **Qué pidió el usuario:** quitar el worktree `Chirogra-tutorial` (hecho, y las ramas locales `icono-ecuacion` y
  `tutorial-seguir`, ya unidas); que el asistente pase a los bloques del icono (hecho, sin build: va en el 72); las
  capturas de la 1.4; y unir `version-1.4` con `main` (hecho y empujado: web publicada con la guía y la privacidad de
  la 1.4).
- **Capturas de la tienda** en el escritorio («Chirogra – capturas App Store», es/en × iPhone 6.9, iPad 13 y Mac):
  `01-inicio` rehecha (las de la 1.3 en «Anteriores 1.3 (Inicio)») y tres nuevas: `07-asistente` (pregunta «¿Cuánto
  gané este mes y en qué gasté más?» contestada por el servidor), `08-agenda` (Día en el iPhone, Semana en iPad y Mac)
  y `09-impuestos-estimados`. Las 02–06 siguen siendo las de la 1.3. Las sube él en App Store Connect con la 1.4.
- **Capturas de la guía** (Mac, 1280×820, es/en): `inicio` rehecha y nuevas `asistente`, `agenda` e
  `impuestos-estimados` en `sitio/img/guia/`, con sus `<figure>` en la guía.
- **Cómo se hicieron (para repetir):** simuladores propios «Chirogra Capturas iPhone» (17 Pro Max) e «iPad» (iPad Pro
  13″ M5), `simctl launch` con `-qa.reiniciar 1 -qa.muestra 1 -qa.suscripcion activa -sampleBooksBannerHidden YES
  -iCloudSyncEnabled NO -AppleLanguages (en)`; `-qa.reiniciar 1` hace falta para que los datos de ejemplo salgan en el
  idioma (si no, se quedan en el de la primera carga). iPhone: `-phone.tabs sales,agenda,expenses -qa.pestana agenda`
  y `-qa.pestana taxes.estimated`. Mac: copia `com.chirogra.qa.capturas` (ad hoc) con `defaultSize` leído de
  `-qa.ancho/-qa.alto` solo en la copia, y borrar antes el «NSWindow Frame…» de sus defaults (si no, vuelve al tamaño
  guardado). El asistente con `-qa.asistente 1 -qa.asistentePregunta … -qa.asistentePrueba <secreto>`.
- **Visto al hacerlas, sin arreglar (a decidir por él):** las respuestas del asistente enseñan las listas con «- » y
  «1.» tal cual, no como viñetas; la burbuja tapa a veces el importe de la derecha de una fila (Impuestos estimados del
  iPhone, «Hoy» de Inicio); en el Mac, el inspector de Impuestos estimados se abre con el foco en la fecha.
- **Tutorial y asistente (pregunta del usuario):** ¿hace falta el tutorial si está el asistente? Sí: el tutorial enseña
  qué se puede hacer (el asistente solo contesta lo que se pregunta), no gasta las 20/100 preguntas y no necesita red.
  Se propusieron tres cosas: (1) acortar «Aprende haciendo» y presentar en él al asistente, (2) que los recorridos
  cortos no repitan lo hecho en él, (3) quitar el tutorial completo. Eligió **solo la 2** (build 73, ver
  [TUTORIAL-GUIADO.md](TUTORIAL-GUIADO.md)); la 1 y la 3 quedan sin hacer.

## Chat anterior (26 y 27-nov, en paralelo con el del asistente): Plaid, tutorial «Aprende haciendo», build 70 e icono «Ecuación»

- **Qué pidió el usuario y en qué orden:** terminar lo de Plaid (lo guié paso a paso por el panel; página de vuelta y
  enlace universal empujados a `main` en `b0d14fe`); un **tutorial de seguir** («si dice presione aquí, va y presiona»)
  desde que crea su empresa, con cliente, factura, gasto e impuestos, en iPhone, iPad y Mac, para la 1.4 y **en una rama
  aparte** para no chocar con el otro chat (`tutorial-seguir`, ver [TUTORIAL-GUIADO.md](TUTORIAL-GUIADO.md)); ponérselo
  en el iPhone y en el Mac (copias «Chirogra Prueba», Debug sin iCloud); arreglar la hoja de enviar que salía gris en el
  Mac (`esperandoHojas`); commit y push sin build; unirlo a `version-1.4` con lo del otro chat (`27e5329`, sin choques,
  5/5 pruebas de interfaz); y **subir el build 70** (iOS y Mac, «EXPORT SUCCEEDED» los dos).
- **27-nov:** instalar el icono «chirogra Ecuacion.icon» de su escritorio en iOS y macOS, poner el logo en la web y la
  bienvenida, commit, push y este resumen (ver «Estado», el icono). Rama de trabajo `icono-ecuacion` en el worktree
  `~/Documents/GitHub/Chirogra-tutorial`, unida a `version-1.4` por avance rápido.
- **Copias «Chirogra Prueba» BORRADAS** (27-nov, a petición suya) del iPhone y del Mac, con sus contenedores.
  Luego pidió **subir el build 71** (el icono).
- **Sin hacer, a decidir por él:** si el asistente pasa también a los bloques; textos y orden del tutorial cuando lo
  pruebe.
- **Limitación conocida del tutorial en el Mac:** «Guardar» y «Emitir factura» de la barra de la hoja no se iluminan
  (son AppKit); la tarjeta lo dice en el texto.
- **Worktree:** `~/Documents/GitHub/Chirogra-tutorial` sigue ahí (rama `icono-ecuacion`); se puede quitar con
  `git worktree remove` cuando nadie lo use. `tutorial-seguir` ya está unida.

## Chat anterior (26-nov, tarde y noche): asistente completo (puntos 1 a 9) y burbuja en el Mac

- **Qué pidió el usuario y en qué orden:** comprobar en el servidor su pregunta desde TestFlight (entró como «sub»);
  hacer los puntos 1 a 4 del asistente (build 69, ver «Estado»); eligió **⌘K asistente y ⌘F buscar**; probó «registrar
  con la IA» en el iPhone y salió bien; luego los puntos 5 a 9 (commit `fcd68e7`); y la **burbuja flotante también en
  el Mac** (la quitó antes porque tapaba los botones del inspector; ahora queda a su izquierda, `.assistantBubbleArea()`).
  Dijo «haz commit y súbelo a GitHub y no hagas el build todavía»; el build 70 lo subió el otro chat (el del tutorial),
  que trae encima `fcd68e7`.
- **Duda abierta del Mac:** al Mac de los builds 68 y 69 le falta `com.apple.security.network.client` (comprobado con
  `codesign -d --entitlements` en `/Applications/Chirogra.app`), y la copia de prueba sin ese permiso decía «No hay
  conexión». El usuario dice que en el Mac «hay conexión». En los registros de Supabase hubo preguntas «sub» del build 69
  a las 3:23 p. m. (EST) con `CFNetwork/3896.200.61 Darwin/27.2.0`, que es igual en macOS 27.2 y en iOS 27.2: no se sabe
  si fueron del Mac o del iPhone. Con el 70 da igual (lleva el permiso), pero si vuelve a salir, preguntarle si fue en
  el Mac y si contestó con sus números.
- **Precio de la suscripción con el asistente:** lo decide él más adelante, cuando haya más clientes («si crece se va a
  gastar el costo rápido»).
- **Yuri (Yurii S.)** probará en el iPad cuando Apple apruebe la beta externa; el usuario le manda el enlace.
- **Otros chats en paralelo:** el del tutorial trabajó en el worktree `~/Documents/GitHub/Chirogra-tutorial` (rama
  `tutorial-seguir`), lo unió a `version-1.4` y subió el 70. Antes de trabajar aquí, `git fetch` y `git pull` si la rama
  va por detrás. Solo un chat sube cada número de build.

## Chat anterior (25-nov, tarde): informe de Yurii S. en el iPad y comienzo de la 1.4

- **Informe de Yurii S.** (Beta Family, iPad Pro 11″, iPadOS 26.7.1, formato de Ucrania; 4/5 general, **2/5
  facilidad**, 3/5 recomendar). Tres arreglos en `81f8708` (`version-1.3`), comprobados con una prueba de interfaz
  temporal en el simulador «iPad Pro 11-inch (M5)» `BEC858CE` que falla con el código de antes y pasa con este:
  importes en una línea en todas las tablas (`amountColumn(_:)`; «2 400,00 / US$» bajaba a dos líneas), la barra lateral
  guarda su desplazamiento (`Sidebar.scrollOffset`; se rehacía con cada página y volvía arriba) y la presentación de
  cada recorrido no se salta con un toque en su primer segundo (`Recorrido.tocarVelo`).
- **Pendiente de su informe:** pide un tutorial más simple que explique anular cobros y las líneas de la factura,
  «sobre todo en el iPad». Sin hacer; idea: «Void Payment…» también en la lista de cobros de la factura.
- **1.4 empezada** a petición del usuario: rama `version-1.4` (1.4.0) y encargo del canvas en
  [DISEÑO-1.4.md](DISEÑO-1.4.md) (agenda, asistente con opción A botón / B burbuja, permiso, apartado para impuestos).

## Chat anterior (23 al 25-nov): Plaid aprobado, 1.3 en la tienda, orden de versiones y testers

Sin código: todo fue trámites, decisiones y testers. Commits del chat: `cec3bf1` (resumen limpio), `ad732e0` (política
de seguridad), `d7a4663`, `a2d9a31`, `63c6ed4` (empujados); lo del 24–25-nov (este resumen y los planes), sin commitear hasta que el usuario lo diga.

- **La 1.3.0 está en la tienda** (iOS y macOS, build 64; el usuario lo dijo el 25-nov). Lo siguiente sale como 1.4.0 (o
  1.3.1 si un tester encuentra algo grave).
- **Plaid, equipo «Chirogra»:** pasos del panel hechos con el usuario por capturas (equipo nuevo, Pay As You Go,
  verificación del negocio, casos de uso, cuestionario de seguridad con [SECURITY-POLICY.md](SECURITY-POLICY.md) y su
  PDF, PDF de MFA del consumidor en `~/Desktop/Chirogra-Consumer-MFA.pdf`, logo cuadrado de `~/Desktop/Chirogra-logo`).
  **Producción aprobada el 24-nov.** Quedan las tareas del Home: **Add use case descriptions** (Link › Data
  Transparency Messaging; contabilidad/finanzas del negocio, nada de pagos ni préstamos; **Publish**; el usuario iba a
  mandar captura de la lista), Compliance Center (OAuth) y la redirect URI. Dependabot y escaneo de secretos activados.
- **Orden de versiones (25-nov):** 1.4 = agenda + asistente con Claude + **apartado para impuestos estimados** (un
  cliente preguntó por «R&B» y confirmó que quería apartar lo de cada trimestre: 1040-ES, 4 pagos al año; PLAN-1.4 §3);
  1.5 = banco con Plaid y plan «Chirogra + Bank», reutilizando el servidor de la 1.4; 2.0 = contador, Stripe y nómina.
  Recomendación mía (B) aceptada al decir «comenzar con la 1.4 y así subir la secuencia».
- **Asistente con IA:** se le explicó cómo funcionaría (botón arriba en Inicio / barra del iPad y Mac, ⌘K; guiar,
  registrar con borrador que él confirma, preguntas sobre los números, avisos; permiso la primera vez; 100 al mes). En el
  canvas de diseño de la 1.4 decide **botón o burbuja flotante**.
- **Apple Pay:** Chirogra no tiene código de Apple Pay (PassKit). A un cliente le salió «Set up Apple Pay»: es la hoja de
  compra de iOS al tocar un plan sin forma de pago en su cuenta de Apple; él dijo que fue por error. Cobro de facturas
  con Apple Pay: solo a través del enlace de Stripe/Square en «Pagar ahora» (y Stripe Connect en la 2.0).
- **Beta Family:** Jiga T. («iPad», en realidad iPhone 13 mini; recorridos ocultos por las marcas de iCloud de otra
  prueba, sin cambios de código). **Yurii S. (iPad, 25-nov)** se atascó con la tarea «factura de dos líneas → cobro →
  anular el cobro»: (1) la hoja de planes tras los 7 días (TestFlight no cobra, pero pide la contraseña de la cuenta de
  Apple, que no recordaba); (2) buscaba «Save»: en el iPad el botón es **«Issue Invoice»**, arriba a la derecha; (3) al
  emitir pregunta si enviarla («Not Now»); (4) **«Void Payment…» solo sale en «⋯» cuando ya hay un cobro**, y en el menú
  estaba «Void Invoice», que podía tocar por error. Se le guió paso a paso por el chat de Beta Family. Esperando su
  informe.
- **BetaTesting.com:** prueba «Single Session» para dueños de negocio (iPhone/iPad), 5 testers × 2 créditos, sin
  Expedite. Al lanzar salía «There are no published tasks/surveys…»: hay que publicar las tareas antes; no se sabe si
  ya lo arregló.

**Para los textos de los tests:** decir «Issue Invoice» y no «Save»; avisar «If a subscription screen appears, tap
"Try Free" (TestFlight never charges); have your Apple Account password handy»; separar crear factura, cobrar y anular
en pasos numerados. **Idea si más testers tropiezan:** «Void Payment…» también en la lista de cobros de la factura.

## Chat anterior (23-nov): auditoría técnica, pruebas de interfaz y build 65

Pedido del usuario: revisar a fondo un informe externo («Auditoría técnica y correcciones de Chirogra — Build 64») y
corregir desde la causa lo que fuera real. Commiteado en `205400a`; luego, a petición suya, pruebas de interfaz
(`0e9d365`) y **build 65 subido iOS y macOS** (`00ace74`). Empujado, Actions en verde. `scripts/verificar.sh` y `scripts/interfaz.sh`
en verde.

- **Base caja con notas de crédito (error real):** `cashBasisLedgerLines()` repartía cada cobro sobre la factura menos
  sus notas, calculado con los datos de hoy: una nota posterior reescribía periodos pasados (el día del cobro salía
  $125 haber / $25 debe), y el saldo a favor aplicado a **otra** factura no movía nada, así que cuentas y sales tax en
  caja salían mal (escenario $100 + nota $20 aplicada a otra de $50: 4000 = $100 en vez de $80, 4100 = $28.35 en vez
  de $50, sales tax $8.25 en vez de $6.60). Ahora cada documento lleva lo que le falta por reconocer
  (`CashBasisPending`) y los hechos se recorren por fecha (detalle en el comentario de la función y DATOS-V4 §4).
  Los reembolsos ya no se reparten entre todas las notas del cliente. `CashBasisCreditTests` (15 pruebas, una con
  historias al azar que comprueba que nada reescribe un día pasado y que, liquidado todo, caja = devengo por cuenta).
  Las pantallas con base caja (Reportes, Impuestos, Deducibles, Presupuestos) recalculan al aplicar saldo a favor
  (`CreditApplication` en la clave de su caché).
- **Copias (error real):** sin contraseña no tenían suma de comprobación (el zlib de Apple es DEFLATE sin suma): de 300
  copias con un bit cambiado, 80 se restauraban sin aviso con otros datos. Ahora el JSON lleva delante
  `"integrity":"sha256:…"` (`Backup+Integrity.swift`), mismo formato 1: las versiones anteriores la leen igual y las
  copias de antes se abren igual. `BackupIntegrityTests`. El cifrado (AES-GCM + PBKDF2) y la copia automática antes de
  restaurar ya estaban del build 62.
- **iCloud:** si el contenedor con CloudKit falla, la app abría el mismo almacén en local **sin decirlo**; ahora la
  franja de iCloud lo avisa (`ChirograStore.cloudKitOpenFailure`). Comprobado que en local se sigue guardando el
  historial que CloudKit sube después. Nuevo `reconcileDocumentBalances()` (`Bookkeeper+Consistency.swift`) tras cada
  sincronización: rehace lo cobrado, acreditado y reembolsado de facturas, facturas de proveedor y notas a partir de
  sus registros (dos cobros a la vez en dos aparatos dejaban la suma de uno solo); solo corrige lo que vio igual dos
  pasadas seguidas, con línea en la bitácora. `DocumentBalanceTests`, `StoreRecoveryTests`.
- **Importes extremos (error real):** `(a * b).dividedRoundingHalfAwayFromZero(by:)` en 64 bits cerraba la app: una
  factura de $100 millones con $10 millones de descuento. Ahora `Int64.multiplied(by:dividedRoundingHalfAwayFromZeroBy:)`
  en 128 bits en los 9 sitios. `LargeAmountTests`.
- **Sales tax:** el reporte restaba de cada nota de crédito el importe entero como gravable; con líneas no gravables no
  cuadraba con el diario. Ahora usa la base y el impuesto contabilizados (`issuedTaxableBase`). Aviso en la sugerencia
  por ZIP cuando la tabla tiene más de 100 días (`PostalTaxTable.isStale`; la incluida es del 11-nov-2026, así que el
  aviso sale desde el 20-feb-2027 si no se regenera). La descarga de chirogra.com (apagada) ya no puede poner una tabla
  más vieja. `SalesTaxCreditNoteTests`, `PostalTaxTableAgeTests`.
- **Migración real:** almacén escrito por el código de la 1.0 publicada (build 15, `c214680`, esquema 3) migrado con
  `CHIROGRA_STORE=… swift test --filter MigrationTests`: cuadra, sin huérfanos, nada que corregir en saldos. El almacén
  quedó en el scratchpad de este chat (se pierde); se regenera con un worktree de `c214680` y `SampleData.populate`.
- **Revisión independiente (agente) de la base caja y los saldos:** 4 hallazgos arreglados con su prueba (comprobado
  que fallan sin el arreglo): cada reembolso consume las notas que ya existían cuando se hizo (`refundAllocations`; una
  nota antedatada emitida después reescribía un mes pasado), signo al deshacer una toma fallida, confirmación de saldos
  por tiempo (10 min, no dos pasadas: una importación llega en varias tandas) y diccionarios sin cierre con ids
  repetidos. Además, ya no se puede **anular una factura con nota de crédito** aunque su cobro se haya anulado.
  403 pruebas (94 + 229 + 80).
- **Pruebas de interfaz (pedido del usuario):** objetivo `PruebasInterfaz` (`UITests/FlujosTests.swift`) con 4 flujos
  del iPhone que comprueban resultados, no solo que se dibuje: cobrar la F-1003 desde Inicio (Por cobrar baja $1,100.02),
  anular ese cobro (vuelve), emitir una factura nueva (Por cobrar sube su total) y Reportes en base caja (el cobro suma
  $1,092.40 a Total ingresos; en devengado nada). `-qa.reiniciar 1` (solo Debug) borra los libros al abrir.
  `scripts/interfaz.sh` y un trabajo `interfaz` en `pruebas.yml`, en verde en GitHub tras tres arreglos: el script
  propaga el fallo (con `pipefail`, `|| true` lo tapaba), arranca el simulador antes (en frío caducaba la primera
  prueba) y la prueba cierra el teclado con insistencia; si falla, Actions adjunta el `.xcresult` con capturas. En
  GitHub tardan unos 10 minutos (cada prueba 1–4 min). Truco:
  el precio de una línea se escribe con el botón «Precio» de la barra del teclado (tocar el campo a veces no da foco) y
  se confirma con «Listo»; las pruebas van con `@MainActor`.
- **Docs:** README al día (estado real, 1.4/2.0 como previstas, iCloud, `verificar.sh`); DATOS-V4 §4.
- **Pendiente:** `ScreenSmokeTests` sigue cayéndose (SwiftUI, «no current update to enqueue action to», también en
  serie); solo hay pruebas de interfaz del iPhone (ni iPad ni Mac); la tabla por ZIP no marca los ZIP que cruzan
  jurisdicciones (habría que regenerarla con los archivos oficiales); `Money(decimal:)` da un valor sin sentido por
  encima de ~$92 mil billones.

## Chat anterior (21-nov noche y 22-nov): build 64, aprobación de la 1.0 y envío de la 1.3.0

- **Tarea de Beta Family para revisar el iPad** (en inglés y español: About, What to test, 4 tareas y 5 preguntas
  aparte), dada en el chat.
- **Build 64 (`b2c8e43`):** el usuario pidió cambiar el icono por `~/Desktop/chirogra pencils.icon`. Copiado tal cual a
  `App/AppIcon.icon`; dentro de la app `LogoGlyph` (`DesignSystem/LogoGlyph.swift`, sustituye a `ChiGlyph`/`RhoGlyph`)
  dibuja las 7 piezas sacadas de los SVG de las capas, con `Palette.logoFill` (degradado P3 del icono), `logoTip` y
  `logoBall`; la bienvenida dibuja el contorno de cada pieza (lapicero, lápiz, ρ) y luego la rellena. Icono de la web
  con `ictool`; `bienvenida-es/en.jpg` de la guía rehechas con la copia QA del Mac (la clave del marco de la ventana
  cambió: CONTEXTO, «Ícono»). Visto en el simulador y el Mac; `verificar.sh --rapido` en verde. Subido iOS y macOS.
- **Apple aprobó la 1.0 el 22-nov con el build 15** (no el 11). El mismo día el usuario **envió la 1.3.0 (iOS y macOS)
  con el build 64** y la suscripción «Chirogra para contadores». Textos usados (What's New iOS, What's New Mac, notas
  de revisión iOS y Mac) en APP-STORE.md, «Envío de la 1.3.0 tras aprobarse la 1.0». Al crear la versión se puso
  `1.3.0` porque el build lleva ese número; la suscripción se añade en «In-App Purchases and Subscriptions» de la
  versión (no en «In-App Purchases › Create», que es para consumibles).
- **Capturas de la tienda:** las `00-bienvenida.png` llevaban el logo viejo (χρ); se rehicieron el 23-nov (ver «Estado»).

## Chat anterior (21-nov, mediodía y tarde): builds 59, 60 y 61

- **Build 59 (`34f6cc0`):** el usuario eligió hacer **«Anular cobro»**, el pendiente que quedaba del informe de Eric.
  Visto en el simulador y subido a petición suya.
- **Build 60 (`229695f`):** se puso a revisar la app **en su iPad** (Debug instalado desde el Mac) y mandó capturas con
  lo que veía mal rodeado: Conciliación y Reglas estiradas (pidió lista y detalle), «Sales sourcing» apretado, títulos de
  la tabla de la factura descolocados y la fila más baja que el campo, «Payables (0)» en dos líneas. Pidió además un
  **repaso de diseño de toda la app**: se capturaron las 27 secciones del iPad (con detalle) y del Mac, se arreglaron las
  diferencias y se le mandaron hojas antes/después. Decisiones suyas: reportes a 820 pt **centrados** (todos, también
  Presupuesto), detalles a 720 pt **centrados**, icono de color en las cuentas, y el **recorrido de la primera vez en el
  iPad** en el mismo build. Preguntó por qué en el iPad la hoja de planes salía enseguida.
- **Build 61 (`8dbdd3b`):** dos capturas más del iPad: «Notas y términos» con el texto pegado arriba, y el dato gris
  («1 × $50.00 · taxable», «Nov 21, 2026 · Current») que quería en la misma línea.
- **Cómo se trabajó:** él prueba en su iPad y manda capturas; se arregla, se ve en el simulador del iPad
  (`ADB9E3BB`, en horizontal y vertical) con hojas antes/después, se le reinstala el Debug y él dice «súbelo». Pruebas de
  interfaz en una copia del repo en el scratchpad (sin commitear): `IPadTodo` (cada sección por `-qa.seccion`, con
  `QA_LISTA` y `QA_SOLO_MAESTRO`; toca la primera fila de la columna maestro por su posición: con la barra lateral
  cerrada la columna empieza en x = 0), `IPadRecorrido` (`-qa.recorrido reset`, paso a paso), `IPadRepaso`, `AnularCobro`.
  El Mac, con una copia ad hoc sin iCloud (`com.chirogra.qa.repaso`) abierta en segundo plano por sección y
  `screencapture -l` de su ventana. Las capturas del iPad en horizontal se guardan con la orientación en el PNG: `NSImage`
  las dibuja derechas, `sips -r` no gira los píxeles.

## Chat anterior (21-nov, mañana): builds 56, 57 y 58

- **Build 56 (`130588b`):** informe de Beta Family de **Eric** con el 55 (recomendación 2/5: «no security assurances»,
  «parece hecho con IA») y un **repaso visual** de toda la app. Hecho con **un agente por arreglo** en worktrees.
  El usuario vio capturas antes/después de cada cambio de diseño y eligió **mantener el círculo de iniciales** en las
  fichas de cliente y proveedor.
- **Build 57 (`c13f955`):** captura del usuario con el 56: los botones del recibo de «Nuevo gasto» salían amontonados
  en una fila. Venía del 54 (`.id` del tutorial sobre el grupo de botones).
- **Build 58 (`944e0ad`):** otra captura suya: en Clientes, con un filtro vacío, dos avisos se pisaban. Y preguntó
  **dónde se cambia el idioma**: no se encontraba. Ahora la fila «Idioma» de Más › Moneda y formatos lleva a Ajustes.
  Antes de subirlo pidió **instalar el Debug en su iPhone** para verlo (iPhone 17 Pro Max, `00008150-0005793E3EC0401C`,
  con `devicectl` e iCloud de Producción, ver CONTEXTO «Instalar en los aparatos»).
- **Cómo se trabajó:** capturas en el simulador «Chirogra QA 16e» (`44631678`) con pruebas de interfaz `UITestsQA` en
  una copia aparte (no se commitean: `Build56QA`, `Build56Repaso`, `Build56Cabeceras`, `Build56Circulo`,
  `Build56Menores`, `Build56Recibo`, `Build57Clientes`, `Build58Idioma`). Hojas de capturas antes/después mandadas al
  usuario. El usuario manda capturas de su iPhone con lo que ve mal rodeado: arreglar, enseñar antes/después y
  esperar su «sí» para el build.
- **Worktrees de agentes:** nacen de `main` (`83b1db4`), no de `version-1.3`. Al agente: `git merge --ff-only <HEAD>` y
  `git apply --index <parche de lo sin commitear>`; recoger con `git add -N . && git diff --binary` y aplicar con
  `git apply --3way` (antes `git add -u` si hay cambios sin preparar). Sus DerivedData (~1,5 GB cada uno) llenaron el
  disco: borrarlos al terminar. Los 12 worktrees y sus ramas `worktree-agent-*` ya se borraron.
- **Pruebas:** `swift test --skip ScreenSmokeTests` (94 + 181 + 75 = 350). `ScreenSmokeTests` se cae desde el 54.
  `ReceiptReaderTests` (Vision) falla a veces con el Mac cargado (simuladores, compilaciones); sola pasa.

## Chat anterior (17 y 18-nov): builds 50, 51 y 52, recorrido y testers

- **Builds subidos (iOS y macOS):** 50 (`9f32335`, aviso de iCloud, cobro, precio), 51 (`4d84399`, recorrido de la
  primera vez en cada pestaña del iPhone, estilo A «Foco» de Claude Design) y 52 (`5643a27`, tras un tester de Beta
  Family). 346 pruebas en todos.
- **Build 52:** al borrar los datos de ejemplo se olvidan los recorridos vistos (el tester vio el recorrido con la
  empresa inventada y pedía «el tutorial para mi propio negocio»); y en la última página de la bienvenida, «Sin cuenta
  ni contraseña: tus libros se quedan en tus aparatos y en tu iCloud.» (pedía «entrar con Apple o Google o como
  invitado»: no sabía que no hay cuenta; «como invitado» ya es «Probar con datos de ejemplo»).
- **Testers:** Userbrain (graban la pantalla y hablan), **Beta Family** (formulario con «About the app» y «What to
  test»; tarea del 52 en inglés y español con 3 tareas y 5 preguntas) y **UXtweak** (solo imágenes: se recomendó
  *First Click Test*, sin moderar, con 6 tareas sobre las capturas `01-inicio`, `02-ventas`, `03-gastos` de la tienda,
  copiadas a `~/Desktop/Chirogra-UXtweak`). Los comentarios de errores llegan por «Compartir comentarios beta» de
  TestFlight (captura → miniatura) y se leen en App Store Connect › TestFlight › Comentarios.
- **Redes:** se le dieron textos para invitar a probar con el enlace de TestFlight (Instagram/Facebook, X/Threads e
  inglés) y el logo a 1024 px en `~/Desktop/Chirogra-logo` (redondeado con fondo transparente y cuadrado para perfil,
  sacados de `App/AppIcon.icon/Assets/chirogra-N-icono.svg`).
- **Balance de los testers (pregunta del usuario):** del 47 al 52 casi todo salió de ellos: el alta que se vaciaba
  (fallo real), el error de iCloud sin cuenta, la suscripción que asustaba (3 de 3), el precio de la factura, la factura
  de $0, la pronunciación y el recorrido en la empresa propia. Límites: pocos (unos 6 + 1), casi todo primera impresión
  y no siempre dueños de negocio. Recomendado: esperar lo que digan del 52 antes de más cambios y buscar 2 o 3 negocios
  reales que la usen unas semanas.
- **Ojo al subir:** `xcodegen` quita `com.apple.developer.ubiquity-kvstore-identifier` de `App/Chirogra.entitlements`
  (no está en `project.yml`). En el clon de subida, después de `xcodegen`, `git checkout App/Chirogra.entitlements`, o
  los recorridos vistos no se guardan en iCloud.

## Chats anteriores (16-nov, tarde): testers de Userbrain y builds 47 y 48

- **Testers externos:** el usuario usa **Userbrain** (testers pagados que graban la pantalla y hablan) y TestFlight
  externo con enlace público (lo crea él en App Store Connect). Se le dieron el texto de «What to Test», una tarea
  única para Userbrain y la frase del paso 1 («A simple bookkeeping app for US small businesses to track sales,
  expenses, invoices, and sales tax on iPhone, iPad, and Mac.»).
- **Dos tests vistos (los dos con el build 34).** En el resumen de Userbrain son CS (1.º) y TH (2.º):
  - El alta se vaciaba al salir de la app → **arreglado en el 47** (solo se ve con iCloud real: comprobarlo en TestFlight).
  - La hoja de suscripción asustó al 1.º («It's trying to charge me»), que abandonó. El 2.º siguió tras leer «You will
    not be charged» porque la tarea de Userbrain ya lo explicaba.
  - No encontraba dónde poner el precio de la factura; creía que no se podía guardar sin enviar; calculaba la ganancia
    restando en Banca → **arreglado en el 48** (opción C elegida por el usuario tras ver capturas; la variante de
    recuadros grandes descartada).
  - Pidió asteriscos en los campos obligatorios → **decidido no ponerlos por ahora**: la app ya marca «Opcional». Si
    más testers se pierden, una línea «Falta: …» bajo Continuar.
  - Otros del resumen de Userbrain sin cambio: tipos de negocio que no encajan con algunos sectores (un solo
    comentario) y datos inventados en el alta (normal en un test).
- **Pendientes de decisión del usuario:** si la suscripción deja usar la app un tiempo antes de pedirla (hoy sale al
  crear la empresa, con prueba de 14 días).

## Chat anterior (16-nov, mañana): auditoría y limpieza con 5 agentes

- Pedido del usuario: quitar código muerto, duplicados, archivos y recursos sin uso **sin cambiar nada de lo que hace
  la app**. Cinco agentes en worktrees (Core+Data; tres de ChirograUI por carpetas; recursos/docs/scripts), un revisor
  independiente del diff y unificaciones entre carpetas del coordinador. Rama `limpieza-auditoria`, unida a
  `version-1.3` y `main` (sin build nuevo: lo de la 1.3 ya subido es el 46).
- Quitado: 170 textos del catálogo sin uso (las otras 271 «stale» son textos solo del Mac, **no borrarlas**:
  `sync-strings.sh` solo compila iOS), `scripts/sales-tax-zip.py` (lo sustituyó `scripts/tasas/`), componentes y
  colores sin uso (`FilterChip`, `UnderlineTabs`, `MiniStat`, `HeroCard`, `FlowLayout`, `onBrand`, `outflow`…),
  `Company.shownName` (= `Company.name`), `StatusChip.background` (no se dibujaba). Unificados: `failureAlert`,
  `receiptFileImporter`, `receiptRemovalDialog`, `BillSummarySection`, `BillFilter.matches`, ayudantes de Reportes,
  reparto prorrateado y desglose de sales tax en Core. −268 líneas Swift, catálogo 762 → 709 KB, app iOS −88 KB.
- Comprobado: 346 pruebas, iOS y macOS compilan, 25 pantallas del Mac iguales píxel a píxel antes y después.
- **Arreglo de paso (aprobado por el usuario):** Reportes › Sales tax sacaba las tasas en otro orden en cada arranque
  (líneas de impuesto = relación sin orden); ahora `ReportBuilder.salesTaxSummary` las ordena como `stableOrder`.
- Docs que se ven desactualizados (sin tocar): `README.md` (conciliación y recibos como pendientes, iCloud),
  `DISEÑO.md` («nada implementado»), y `REDISEÑO-NATIVO.md`/`DISEÑO.md` nombran tokens ya borrados.

## Chat de antes (14 y 15-nov)

- **Icono χρ (build 45, `55add7e`, 14-nov):** el `AppIcon.icon` del usuario (χ blanca y ρ azafrán `#F2B33D` sobre el
  degradado índigo) copiado tal cual a `App/AppIcon.icon`. Dentro de la app, `LogoMark` dibuja lo mismo con `ChiGlyph`
  y `RhoGlyph` (`DesignSystem/ChiGlyph.swift`, generados de los dos `<path>` del SVG: si cambia el icono, regenerarlos)
  y `Palette.logoRho`. La bienvenida dibuja el contorno de la χ, luego el de la ρ, y las rellena. También el icono de la
  web y las capturas `bienvenida-es/en.jpg` de la guía. Detalle en CONTEXTO, «Ícono».
- **Build 46 (`786f6fa`, 15-nov):** la tabla de Clientes del iPad ya no pinta su fondo blanco y va sobre el gris de la
  pantalla, distinta de la barra lateral (el usuario las veía del mismo color). Visto en el simulador del iPad, claro y
  oscuro.
- **Ojo para el siguiente chat:** el 14 y el 15-nov trabajaron dos chats a la vez en `version-1.3`. Antes de tocar nada,
  `git fetch` y `git log origin/version-1.3 origin/main` para ver qué hizo el otro.
- **Truco de capturas de la guía en el Mac:** `defaultSize` no bastó para la ventana de 900×1040. Fijarla con
  `defaults write com.chirogra.qa.<nombre> "NSWindow Frame SwiftUI.WindowGroup<ChirograUI.ChirograRootView>-1-AppWindow-1"
  "300 0 900 1040 0 0 1920 1050 "` y arrancar con `-qa.alta 1 -qa.altaEstado TX -qa.altaCiudad Austin
  -qa.altaCiudadTasa 2 -qa.altaZip 78702`; recorte de 600 px de ancho desde (150, 48), 936 de alto en español y 918 en
  inglés.

## Lo que le toca al usuario

00. **Probar el build 78 con su banco real** (iPhone y Mac, TestFlight):
    - en una conciliación de la cuenta conectada, «Dar permiso para extractos» y luego «Bajar el extracto de [mes]»;
    - en el Mac, «Elige las cuentas» (tabla) y los planes en fila.
    Traer aquí lo que vea mal, con capturas.
00b. **La 1.4.0 está APROBADA** (6-dic, build 74). Si no salió sola a la tienda, publicarla y comprobar la ficha.
0. **Para enviar la 1.5:**
   - la llave de «Sign in with Apple» (.p8) en los secretos, para revocar el token al borrar la cuenta (no pegarla en el
     chat);
   - decir si quiere «Saldo de ahora» ($0.10 la llamada);
   - marcar App Privacy con los datos del banco cuando estén los textos.
   Hecho el 6-dic: esquema 7 en Producción, APNs, App Store Server API, «Chirogra + Bank», Account Select y
   `PLAID_SECRET_PRODUCTION`.
0b. **Testers:** traer los informes que lleguen (Yurii S. en Beta Family, BetaTesting.com).
1. **Asignar el 64 o el 65** al grupo de testers externos del enlace público y mandar más testers (Beta Family,
   Userbrain, UXtweak). Traer aquí sus informes.
2. **Seguir revisando el iPad** (con el Debug o desde TestFlight, que no enseña la hoja de planes al abrir) y mandar
   capturas de lo que vea mal; el recorrido del iPad se repite en Ajustes › «Ver el recorrido otra vez».
3. **Probar en un aparato** lo que solo se ha visto en el simulador: el recorrido con Reducir movimiento y VoiceOver, y
   el aviso de iCloud en el iPad (si sale, captura de «Detalles»).
4. **Para la 1.4:** la clave de Anthropic y el proyecto de Supabase «chirogra» los pone él en los secretos (no crearlos
   ni buscarlos). Pregunta abierta: si la suscripción cuesta más con el asistente.

## Lo siguiente

0. **1.4 en `version-1.4`:** canvas hecho (asistente con **burbuja flotante**, elegida el 25-nov). **Datos de la agenda
   y de los impuestos estimados hechos** (esquema 6: `Appointment`, `EstimatedTaxSetting`, `EstimatedTaxPayment`;
   [DATOS-V6.md](DATOS-V6.md); commit `cd974ed`, sin empujar). **Pantallas
   de la agenda, primera tanda** (25-nov, commit `3d0fb18`): `Agenda/` con Día (franjas), Semana (tira de días) y Lista
   («Por facturar»), ficha de la cita, editor (pregunta centrada «Solo esta / Esta y las siguientes»), «Crear factura»
   y «Crear estimado» desde la cita (`InvoiceEditorView(appointment:)`), Agenda en la barra lateral (después de
   Ventas) y en Más del iPhone, y citas en los datos de ejemplo. QA: `-qa.seccion agenda`, `-agenda.mode day|week|list`,
   en el iPhone `-phone.tabs sales,agenda,expenses -qa.pestana agenda`. Después (commit `6d966ed`): «Hoy» en Inicio
   (tarjeta del iPhone y sección de la columna del iPad, solo si la agenda se usa) y «Citas» en la ficha del cliente
   (`Agenda/AgendaCards.swift`). **Avisos** (commiteados): notificaciones
   locales de los próximos 14 días (máx. 50) que se rehacen al cambiar una cita (`AppointmentReminderScheduler` en
   `AppShell`); el permiso se pide al guardar la primera cita con aviso, no al abrir; se apagan por aparato en el «⋯» de
   la Agenda. **Calendario** (opción A del usuario, 25-nov:
   acceso completo; commiteado): «Añadir las citas a Calendario» en el «⋯» de la Agenda, por aparato; las citas van a
   un calendario propio «Chirogra» y cada evento lleva `chirogra://cita/<empresa>/<cita>` en su URL, así que se ponen al
   día (y se quitan al cancelar o borrar) sin duplicarse entre aparatos ni al reinstalar (`AppointmentCalendar`
   en `Agenda/AppointmentCalendar.swift`; `NSCalendarsFullAccessUsageDescription` y `ENABLE_RESOURCE_ACCESS_CALENDARS` en
   project.yml). **iPad y Mac** (commiteado): Día y Lista en
   una tarjeta con la ficha de la cita al lado (`AppointmentDetailView(embedded:)`) y la Semana en 7 columnas con
   franjas (`WeekGrid`); visto en el iPad de 11″, el Mac solo compilado. La agenda queda completa. **Pantallas de impuestos estimados** (commiteadas):
   `Taxes/EstimatedTaxViews.swift` con la tarjeta «Apartado para impuestos» (Inicio del iPhone entre «Ingresos y gastos»
   y «Por cobrar», y arriba de Reportes; oculta por defecto en S/C-corp), la pantalla (pago que toca, «Registrar pago
   al IRS», las cuatro fechas, pagos anotados con «Quitar», porcentaje y tarjeta) y la hoja «Pago al IRS». Impuestos
   tiene subsecciones en la barra (`SidebarItem.taxes`: «Impuesto sobre ventas» e «Impuestos estimados») y Más del
   iPhone la herramienta nueva. QA: `-qa.seccion estimatedTax`. La sección del iPad en Inicio
   («Apartado para impuestos» en la columna) hecha después (commiteada); falta el inspector del Mac. **Asistente sin servidor** (commiteado): burbuja flotante (`Assistant/`, encima de la barra de pestañas
   en el iPhone, abajo a la derecha del detalle en iPad y Mac), hoja en el iPhone y panel (inspector) en iPad y Mac,
   permiso la primera vez (`assistant.consent`, por aparato; desde la 1.5, `assistant.consent.2`, para que se vuelva a ver con el texto nuevo), sin conexión y solo lectura. Las sugerencias de cifras
   (ganancia del mes, quién me debe, cuánto apartar) se contestan ya en el aparato (`AssistantTools`, lo que el servidor
   usará como herramientas) con tarjetas e «Ir a…»; «Anota un gasto» abre el editor; una pregunta escrita dice que falta
   el servidor. Siguiente del asistente: servidor (función `asistente` en Supabase «chirogra») cuando el usuario ponga
   la clave de Anthropic y cree el proyecto; después, las pantallas de impuestos estimados. Los trámites del usuario (clave de Anthropic y
   Supabase «chirogra») hacen falta para el asistente (§4.4).
1. **Informes de testers:** leerlos, arreglar desde la causa, enseñarle capturas antes/después y esperar su «súbelo».
   Los xlsx de Beta Family se leen descomprimiéndolos (no hay openpyxl); las fotos son enlaces firmados en
   `xl/worksheets/_rels/sheet3.xml.rels` que caducan a los 7 días (bajarlas con curl).
2. **Pendientes técnicos (del 65):** `ScreenSmokeTests` se cae (SwiftUI con `ImageRenderer`, «no current update to
   enqueue action to»; correr el resto con `--skip ScreenSmokeTests`); solo hay pruebas de interfaz del iPhone (ni iPad
   ni Mac); la tabla por ZIP no marca los ZIP que cruzan jurisdicciones (regenerarla con los archivos oficiales);
   `Money(decimal:)` da un valor sin sentido por encima de ~$92 mil billones.
3. **Pendientes menores sin cerrar:** la confirmación de «Anular cobro»
   sale como globo con flecha (el usuario puede pedir un aviso centrado); el hueco del teclado del informe de Yurii S.
   (build 53) no se reprodujo: si vuelve, preguntar si usa teclado de otra app, Bluetooth o dictado.
4. **Tasas por código postal: cada trimestre** (1 ene, 1 abr, 1 jul, 1 oct; la próxima, el 1-ene-2027) correr
   `scripts/tasas/descargar.sh` y `generar.py` y subir un build (DATOS-V5.md). Faltan AL AK AZ CO HI ID LA MO MS NM PA
   SC VA. Sin regenerar, el aviso de tabla vieja sale desde el 20-feb-2027.
5. **1.4 con agenda, asistente con IA e impuestos estimados:** plan en [PLAN-1.4.md](PLAN-1.4.md) (rama
   `version-1.4` aparte; Claude a través de Supabase «chirogra» en región de EE. UU.; 100 preguntas al mes, citas que se
   repiten, modelo tras medir; §3 apartado para impuestos). Lo primero: los
   trámites del usuario y el canvas de diseño.
6. **1.5 con el banco (Plaid):** EMPEZADA en `version-1.5`, plan en [PLAN-1.5.md](PLAN-1.5.md) (lo siguiente, arriba en
   «Siguiente chat»). **2.0** (contador, Stripe, nómina): plan en [PLAN-2.0.md](PLAN-2.0.md); la 1.5 cambió el buzón
   (no hay). Trámites de la 2.0 (cotizaciones de
   Gusto Embedded y Check, Stripe Connect) cuando toque.

## Cómo se trabaja con este usuario

- Commit, push y subir builds **solo cuando lo pida**.
- Probar en copias, nunca en sus datos: simuladores `B8931A17` (iPhone) y `ADB9E3BB` (iPad); en el Mac, una copia con
  otro bundle id, firmada ad hoc y sin iCloud. **No tocar el simulador `BEB1EA39`** (es de Tamio).
- No mover el ratón del Mac, no cambiar ajustes del sistema ni de Xcode, no buscar claves, avisar antes de borrar.
- En su iPhone, para enseñarle algo sin tocar su app: la copia «Chirogra Prueba» (`com.chirogra.qa.bienvenida`).
- Para decisiones de diseño, mostrarle muestras reales (capturas de la app) antes de cambiar algo que él ya decidió.
- Subir un build: `CURRENT_PROJECT_VERSION` en `project.yml` y en el pbxproj, clon limpio del commit (`git clone
  --no-local`), `xcodebuild archive` (iOS y macOS, `DEVELOPMENT_TEAM=4N9XEU7F4P -allowProvisioningUpdates`) y
  `-exportArchive` con `method app-store-connect`, `destination upload` (CONTEXTO, «Subir un build»).
- En un simulador nuevo: `-iCloudSyncEnabled NO` (sin cuenta de iCloud, CloudKit cierra la app) y `-qa.suscripcion
  activa` (si no, la pantalla de planes tapa Inicio).
- **Revisión en sus aparatos (21-nov):** cuando pide ver algo antes del build, se le instala el Debug (iPhone
  `00008150-0005793E3EC0401C`, iPad `00008103-001439A91E6B001E`) desde una copia del árbol de trabajo con
  `icloud-container-environment = Production`. Al ser de desarrollo se pueden leer sus ajustes con `devicectl device copy
  from --domain-type appDataContainer` (así se vio el `freeUse.start` del 10-nov). Él decide «súbelo» o «publícalo».
- Decisiones de diseño del iPad (21-nov): detalles de una columna a 720 pt y reportes a 820 pt, **centrados**; títulos de
  columna maestro siempre enteros («+» solo si hay otro botón o la etiqueta es larga); lápiz para Editar; el dato gris
  en la misma línea si cabe.
