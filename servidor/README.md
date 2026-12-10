# Servidor de Chirogra

Proyecto de Supabase **«chirogra»** (organización Chirogra, aparte del de Tamio): el asistente de la 1.4
(`docs/PLAN-1.4.md` §2) y el banco de la 1.5 (`docs/PLAN-1.5.md`).

- `supabase/functions/asistente/`: la función. Pasa la conversación de la app a Claude (`claude-opus-5-5`, esfuerzo
  `low`, con los `fallbacks` del servidor) y devuelve la respuesta. No guarda conversaciones ni nada de los libros.
  - `apple.ts`: comprueba la compra firmada por la App Store (100 preguntas al mes por suscripción) o, en el uso libre,
    el `AppTransaction` (20 preguntas en total).
  - `herramientas.ts`: las herramientas que pide Claude. Las ejecuta la app (`AssistantTools.run`), no el servidor.
  - `prompt.ts`: las instrucciones; `guia.ts` lee la guía de uso de chirogra.com (/guia y /guide) y la guarda en memoria.
- `supabase/functions/banco/`: los bancos conectados con Plaid (la cabecera de `index.ts` explica cada acción). Cada día,
  pg_cron llama a su barrido: recordatorios, los 30 días sin plan y, tras bajar a un plan con menos bancos, los de más
  (se avisa y a los 30 días se quitan en Plaid los conectados más recientemente).
- `supabase/migrations/`: los esquemas `asistente` y `banco` (fuera de la API de datos).
- `pruebas/`: las pruebas de `banco` (ver abajo).

Secretos del proyecto (Edge Functions › Secrets), nunca en el repo:

- `ANTHROPIC_API_KEY`: la clave de Anthropic «chirogra-asistente» (la puso el usuario el 26-nov).
- `ASISTENTE_PRUEBA`: contraseña de las pruebas de la app Debug (`-qa.asistentePrueba <secreto>`). Se puede borrar.

## Pruebas

`pruebas/` prueba la función `banco` tal cual contra un Postgres con las migraciones del repo. Plaid, la App Store,
Iniciar sesión con Apple, APNs y Auth no se llaman: `pruebas/base.ts` simula sus respuestas (también las que fallan:
un estado de error o sin conexión) y lo propio de Supabase (Vault, pg_cron, `auth`). GitHub Actions las corre en cada
push que toca `servidor/` (trabajo `servidor` de `.github/workflows/pruebas.yml`, con un Postgres 17 de verdad).

- `banco_test.ts`: el tope de bancos al conectar y los bancos de más al bajar de plan.
- `sesion_test.ts`: quién entra (la sesión de Auth: caducada, de otro proyecto, anónima, mal firmada…; el secreto de
  las pruebas; el del barrido; el código de la revisión de Apple), que una cuenta no toca lo de otra y lo que llega mal.
- `webhook_test.ts`: la firma de los avisos de Plaid y lo que hace cada aviso; las notificaciones push y los aparatos
  que Apple ya no conoce.
- `plaid_test.ts`: cuando Plaid falla al sincronizar (volver a entrar, otro error, sin conexión, sin llaves, cambios
  mientras pagina), al conectar (el banco se quita en Plaid) y al desconectar.
- `apple_test.ts`: las compras firmadas (la cadena entera, el plan con banco, TestFlight, la prueba gratis, el
  asistente), la App Store Server API del barrido (30 días sin plan) y borrar la cuenta con Iniciar sesión con Apple.

`pruebas/apple.ts` firma compras con una cadena de certificados hecha en las pruebas. La función solo acepta la raíz de
Apple (por su huella), así que esas compras no valen, y así se prueba. Para probar una compra buena,
`confiarEnLaRaizDePrueba()` hace que la huella de esa raíz salga como la de Apple. Es la única trampa: la cadena, las
fechas, las extensiones y la firma se comprueban de verdad.

En el Mac, sin instalar nada en el sistema (`npm i deno` en una carpeta aparte), con PGlite en vez de Postgres:

```bash
cd servidor
deno check supabase/functions/banco/index.ts supabase/functions/asistente/index.ts pruebas/*.ts
deno lint supabase/functions pruebas
deno test -A pruebas/
```

Con PGlite las consultas van de una en una: la prueba de dos bancos que se conectan a la vez solo prueba el candado
de verdad en GitHub (o con `PRUEBAS_DB_URL` apuntando a un Postgres).
