# Chirogra 1.5 — El banco con Plaid (encargo de diseño)

Para pegar en Claude Design y hacer el canvas «Chirogra — 1.5». El plan completo está en [PLAN-1.5.md](PLAN-1.5.md);
aquí solo lo que hay que dibujar.

## Qué es
Chirogra es una app de contabilidad para pequeños negocios de EE. UU. (iPhone, iPad y Mac; iOS 26, iPadOS 26 y
macOS Tahoe, con Liquid Glass). Sus usuarios son dueños de negocio sin formación contable. Hoy los movimientos del banco
entran importando un CSV u OFX en **Banca** y quedan en «Por revisar», donde se registran como gasto, cobro o
traspaso, con reglas y conciliación. La 1.5 **conecta el banco**: los movimientos llegan solos (solo lectura, con
Plaid). Todo lo de «Por revisar», reglas y conciliación ya existe y no cambia.

Va con un plan nuevo, **«Chirogra + Bank»** ($34.99 al mes; el normal sigue a $24.99; el de contadores, $99.99, también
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
- **Hoja de planes** con tres planes: Chirogra ($24.99), **Chirogra + Bank** ($34.99: todo lo de Chirogra y el banco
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
