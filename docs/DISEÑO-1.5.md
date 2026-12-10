# Chirogra 1.5 — El banco con Plaid (encargo de diseño)

Para pegar en Claude Design y hacer el canvas «Chirogra — 1.5». El plan completo está en [PLAN-1.5.md](PLAN-1.5.md);
aquí solo lo que hay que dibujar.

## Qué es
Chirogra es una app de contabilidad para pequeños negocios de EE. UU. (iPhone, iPad y Mac; iOS 26, iPadOS 26 y
macOS Tahoe, con Liquid Glass). Sus usuarios son dueños de negocio sin formación contable. Hoy los movimientos del banco
entran importando un CSV u OFX en **Banca** y quedan en «Por revisar», donde se registran como gasto, cobro o
traspaso, con reglas y conciliación. La 1.5 **conecta el banco**: los movimientos llegan solos (solo lectura, con
Plaid). Todo lo de «Por revisar», reglas y conciliación ya existe y no cambia.

Va con un plan nuevo, **«Chirogra + Bank»** ($34.99 al mes; el normal, $29.99 desde el 9-dic; el de contadores, $99.99, también
lo incluye). Para conectar hace falta **Iniciar sesión con Apple** (una vez por aparato); quien no use el banco sigue
sin cuenta, como hoy.

## Estilo
El mismo del canvas de la 1.4: fondos agrupados del sistema, **Tinta** (`#3A3FD1` / `#9A9EFF`) como único color propio,
botón principal en vidrio, **sin cápsulas de estado** (punto de color + texto: «● Al día»), claro y oscuro, letra
dinámica, bilingüe con aire, iPad con barra lateral y detalle a 720 pt centrado. El logo y el color de cada banco
(los da Plaid; si no, un círculo con su inicial).

## 1. Conectar un banco

1. **Dónde empieza:** en Banca, un botón «Conectar banco» (junto a «Importar CSV u OFX», que se queda). Proponer
   también cómo se invita a conectar cuando Banca está vacía.
2. **Explicación antes de Plaid** (lo exige Plaid): qué hace y qué no. Solo lectura (no mueve dinero, no paga), la
   contraseña se escribe en la ventana de Plaid y Chirogra no la ve, qué se guarda (los movimientos van a tus libros
   en tu iCloud; el servidor de Chirogra solo guarda la llave del banco, cifrada), se desconecta cuando quieras y lo
   traído se queda. Enlace a la privacidad. Botón «Continuar».
3. **Sin plan con banco:** la hoja de planes con el tercer plan (ver §4).
4. **Iniciar sesión con Apple** (si el aparato no tiene sesión): una línea de por qué («Para guardar la conexión de tu
   banco de forma segura») y el botón de Apple.
5. **Ventana de Plaid:** es de Plaid, no se dibuja. En el **Mac** se abre en el navegador: dibujar la hoja que espera
   («Termina de conectar en el navegador», «Abrir otra vez», «Cancelar»).
6. **Elegir las cuentas** (lo más importante): cada cuenta que trae el banco (nombre, ••últimos dígitos, tipo —
   cheques, ahorro o tarjeta— y saldo) y adónde va en los libros: una cuenta que ya existe (la app sugiere la que
   cuadra), **«Crear cuenta nueva»** o **«No traer»**. Y **«Traer desde»** (fecha) por cuenta, con la sugerencia
   explicada: «Desde el 1 de enero» o «Desde el 15 de nov (lo anterior ya lo importaste)». Botón «Listo».
7. **Recién conectado:** «Trayendo tus movimientos…» (Plaid tarda de segundos a minutos la primera vez) y luego cuántos
   llegaron a «Por revisar».

## 2. El banco conectado, en el día a día

- **En Banca:** cada cuenta conectada lleva su banco y cuándo se actualizó («● Al día · hace 5 min»). Tirar para
  actualizar. Los movimientos de Plaid en «Por revisar» se ven igual que los importados; proponer si hace falta una
  marca discreta de dónde vino cada uno (banco conectado / archivo).
- **Estados de un banco** (dibujar cada uno, dónde se ve y qué botón lleva):
  - Al día.
  - Trayendo el historial (recién conectado).
  - **Pide volver a entrar** (cambió la contraseña o el banco lo pide cada cierto tiempo): «Volver a entrar» abre Plaid
    otra vez. Que se vea también desde Inicio o la campana, porque sin eso dejan de llegar movimientos.
  - Sin plan con banco (se acabó la suscripción): lo traído se queda; «Ver planes».
  - Sin conexión a internet.
- **Gestionar bancos** (en Banca o en Ajustes, proponer): la lista de bancos conectados con sus cuentas, a qué cuenta
  de los libros va cada una (se puede cambiar), «Traer desde», y **Desconectar** (confirmación: «Chirogra deja de leer
  este banco. Los N movimientos ya traídos se quedan en tus libros»). Tope: 10 bancos (25 con el plan de contadores).
- **Saldo del banco** en la ficha de la cuenta y en la conciliación: «Saldo según el banco: $12,480.22 · hace 5 min»
  junto al saldo en libros, y la diferencia si la hay.

## 3. Extractos (segunda parte de la 1.5)
En la conciliación de un mes de una cuenta conectada: «Bajar el extracto de [mes]» → el PDF queda en la conciliación y
entra en el paquete del contador. Dibujar el botón, el PDF ya bajado y el caso de un banco que no da extractos.

## 4. Plan y cuenta
- **Hoja de planes** con tres planes: Chirogra ($29.99), **Chirogra + Bank** ($34.99: todo lo de Chirogra y el banco
  conectado) y Chirogra para contadores ($99.99, ya incluye el banco). Que se entienda la diferencia en una línea.
- **Ajustes › Cuenta de Chirogra** (solo si se inició sesión): el correo (o «correo oculto de Apple»), los bancos
  conectados, «Cerrar sesión en este aparato» y **«Borrar la cuenta»** (lo exigen Apple y Plaid: desconecta todos los
  bancos y borra la cuenta; los libros no se tocan, siguen en tu iCloud).

## Dónde vive
- **Mac e iPad:** dentro de Banca (barra lateral, grupo existente). Proponer si «Bancos conectados» es una subsección.
- **iPhone:** Banca está en Más (o en la barra si la persona la puso); proponer el camino.

## Fuera de esta entrega
El contador dentro de la app, Stripe y nómina (2.0). No dibujarlos.

## Qué entregar
iPhone (claro y oscuro), iPad horizontal y Mac: el camino de conectar completo (§1), Banca con bancos conectados y sus
estados (§2), gestionar bancos, la hoja de planes y Ajustes › Cuenta. Con los casos vacíos y de error.

---

# Segunda entrega (5-dic): los casos que faltan

Para pegar en Claude Design, en el mismo canvas «Chirogra — 1.5», como una página nueva: «5 · Casos que faltan». La
página 1 a la 4 ya están en la app. Mismo estilo: fondos agrupados del sistema, Tinta como único color propio, botón
principal en vidrio, estado con punto de color + texto (sin cápsulas), claro y oscuro, letra dinámica; iPhone primero
y, donde cambie, iPad y Mac.

1. **Un aparato sin sesión.** La persona conectó el banco en su iPhone y abre Chirogra en su iPad o su Mac, donde no
   ha iniciado sesión con Apple. Los movimientos le llegan igual por iCloud, pero desde ese aparato no puede actualizar,
   volver a entrar ni cambiar adónde va cada cuenta. Dibujar cómo se ve en Banca (la fila de la cuenta y «Bancos
   conectados») y en el detalle del banco, con un «Iniciar sesión en este iPad» que no asuste. Y el caso de un banco que
   conectó **otro Apple ID** (por ejemplo, el socio con su propio iPhone): se ve, pero no se toca.
2. **La primera suscripción con tres planes.** La hoja de planes de la página 4 supone que ya se tiene Chirogra. Falta
   la de quien aún no tiene plan: al terminar los 7 días de uso libre (sigue con 14 días gratis; hoy no se cobra nada) y
   con la suscripción vencida (los libros quedan en solo lectura). Con los tres planes (Chirogra $29.99, Chirogra + Bank
   $34.99, Chirogra para contadores $99.99), la prueba gratis donde aplique, «Restaurar compras», «Canjear código»,
   Términos y Privacidad (lo pide Apple). iPhone, iPad y Mac.
3. **Cuentas nuevas del mismo banco.** El banco avisa de que hay una cuenta nueva (abrió una tarjeta, por ejemplo) o la
   persona quiere traer una cuenta que no compartió al conectar. Dibujar el aviso (en Banca y en el detalle del banco) y
   el botón del detalle, «Elegir otras cuentas», que abre la ventana de Plaid y vuelve a «Elige las cuentas» solo con
   las nuevas.
4. **Plan de contadores.** En el Panel de clientes (la lista de empresas del contador con lo pendiente de cada una):
   qué se ve cuando el banco de una empresa pide volver a entrar o está en pausa. Y el tope de 25 bancos, repartido
   entre todas las empresas («Bancos conectados · 12 de 25» y cuántos lleva cada empresa). iPad y Mac.
5. **Avisos fuera de la app.** Notificaciones del sistema (iPhone y Mac): «Llegaron 38 movimientos de Ribera Bank a
   «Por revisar»» (lo promete la pantalla «Trayendo…») y «Ribera Bank pide volver a entrar». El texto, cuándo sale cada
   una sin cansar (como mucho una por banco y por día) y adónde lleva al tocarla. Y cómo entran en el resumen diario de
   avisos de la 1.4.
6. **Primeros pasos y alta.** La tarjeta «Primeros pasos» de Inicio dice «Pon el saldo de tu banco» y el alta de una
   empresa pide el «Saldo del banco». Proponer dónde entra «Conecta tu banco» (sin quitar importar CSV u OFX, que va con
   cualquier plan, ni el saldo a mano) y si el tutorial «Aprende haciendo» lo enseña.
7. **Sin plan durante 30 días** (propuesta pendiente de que el usuario la confirme): quien deja de pagar el plan con
   banco tiene sus bancos en pausa y, a los 30 días, se desconectan solos (Plaid cobra por banco conectado). Dibujar el
   aviso de antes («Tus bancos se desconectan el 30 dic. Lo que ya llegó se queda en tus libros»), en Banca e Inicio, y
   cómo queda Banca después.
8. **Casos pequeños** que se resolvieron sin diseño, para confirmarlos o rehacerlos:
   - «Trayendo» que termina sin ningún movimiento (cuenta nueva o sin uso): hoy, «Aún no hay movimientos nuevos».
   - El error genérico al conectar (no es internet ni el banco: falló el servidor de Chirogra).
   - La ficha de una **tarjeta de crédito** conectada: «Saldo según el banco» es lo que se debe, y la diferencia dicha
     así: «Según el banco debes $120.00 más que en tus libros».
   - La ficha cuando la diferencia **no** cuadra con lo que sigue en «Por revisar» (movimientos anteriores a «Traer
     desde», un saldo inicial distinto): qué se explica y qué se propone hacer (¿conciliar?).

**Ya está en el canvas, no hace falta dibujarlo:** extractos (página 3), el Mac con su forma propia y «Llegaron 3
movimientos» en la campana.

**Qué entregar:** la página «5 · Casos que faltan» con el iPhone en claro (y en oscuro donde haya algo nuevo de color),
y el iPad y el Mac en los puntos 1, 2 y 4.

---

# Tercera entrega (6-dic): logos de los comercios

Para pegar en Claude Design, en el mismo canvas «Chirogra — 1.5», como una página nueva: «6 · Logos de los comercios».
Mismo estilo: fondos agrupados del sistema, Tinta como único color propio, estado con punto de color + texto (sin
cápsulas), claro y oscuro, letra dinámica.

## Qué es
Con cada movimiento que llega del banco conectado, Plaid manda también:
- **El logo del comercio** (Home Depot, Shell, Amazon, Wendy's…): un PNG cuadrado de 100×100 px, a veces con fondo
  blanco o de color y a veces transparente. Se ve nítido hasta unos **32 pt** (en el iPhone son 3 px por punto); más
  grande, borroso.
- **El nombre limpio del comercio** («Wendy's», aunque el banco diga «WENDY'S #1042»).
- **La categoría:** comida y bebida, tiendas, transporte, viajes, servicios, renta y servicios públicos, ingresos,
  transferencias, pagos de préstamos, comisiones del banco, etc. Plaid tiene su propio icono de color por categoría,
  pero no sigue nuestro estilo.

No todos los movimientos traen logo: comercios pequeños, cheques, transferencias, Zelle a una persona, depósitos y
comisiones del banco suelen venir sin él. Los importados de un archivo (CSV u OFX) y los que llegaron antes de esta
versión no lo traen nunca. Mientras el logo baja o sin internet, se ve lo mismo que sin logo.

## Qué dibujar
1. **La fila de «Por revisar»** (iPhone, en Banca y en la lista completa; iPad, en la lista de la izquierda). Hoy no
   lleva icono: arriba, la descripción y el importe; abajo, el eslabón o la hoja (de dónde vino), la fecha, la cuenta
   y la propuesta con su punto. Dónde va el logo, de qué forma (círculo o cuadrado redondeado) y de qué tamaño, y cómo
   cuadra con las dos líneas.
2. **Sin logo.** Qué sale en su lugar para que la columna no baile: un icono de la categoría a nuestro estilo, la
   inicial en un círculo (como los bancos sin logo), el icono de Plaid o nada. Lo mismo para los importados de archivo.
3. **Con logo, ¿sigue haciendo falta el eslabón/hoja** de dónde vino el movimiento?
4. **El título:** ¿el nombre limpio del comercio («Wendy's») y la descripción del banco más pequeña, o como hoy?
5. **Fila seleccionada** en iPad y Mac (fondo Tinta) y **modo oscuro** con logos de fondo blanco (¿borde fino?).
6. **El detalle de un movimiento** (iPhone e iPad; en el Mac, el panel de la derecha): ¿el logo arriba, junto al
   nombre y el importe? Recordar el tope de unos 32 pt.
7. **Mac, la tabla «Por revisar»** (columnas Fecha, Descripción, Origen, Cuenta, Propuesta, Importe): ¿logo pequeño
   dentro de Descripción, o la tabla sin logos?
8. **Proponer si también va** en la conciliación (las líneas que vinieron del banco) y en Reglas («Siempre que diga
   Home Depot…»). Si no aporta, no.

## Datos para el dibujo (un negocio pequeño)
| Del banco | Logo | Importe |
|---|---|---|
| THE HOME DEPOT #6512 | Home Depot | −$184.37 |
| SHELL OIL 57444 | Shell | −$52.10 |
| AMAZON MKTPLACE PMTS | Amazon | −$36.99 |
| WENDY'S #1042 | Wendy's | −$14.62 |
| VERIZON WIRELESS | Verizon | −$89.00 |
| SQUARE INC DEPOSIT | Square | +$1,240.50 |
| TACOS EL GÜERO | sin logo (comida) | −$23.40 |
| ZELLE TO MARIA LOPEZ | sin logo (transferencia) | −$300.00 |
| CHECK 1043 | sin logo (cheque) | −$650.00 |
| MONTHLY SERVICE FEE | sin logo (comisión del banco) | −$12.00 |

Y alguno importado de un archivo, sin logo.

**Qué entregar:** la página «6 · Logos de los comercios» con el iPhone en claro y oscuro (lista y detalle), el iPad
(lista con una fila seleccionada) y el Mac (tabla e inspector).
