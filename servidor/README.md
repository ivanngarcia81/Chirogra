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

`pruebas/` prueba la función `banco` tal cual (el tope de bancos al conectar, los bancos de más al bajar de plan, el
barrido) contra un Postgres con las migraciones del repo. Plaid, la App Store y APNs no se llaman: `pruebas/base.ts`
simula sus respuestas y lo propio de Supabase (Vault, pg_cron). GitHub Actions las corre en cada push que toca
`servidor/` (trabajo `servidor` de `.github/workflows/pruebas.yml`, con un Postgres 17 de verdad).

En el Mac, sin instalar nada en el sistema (`npm i deno` en una carpeta aparte), con PGlite en vez de Postgres:

```bash
cd servidor
deno check supabase/functions/banco/index.ts supabase/functions/asistente/index.ts pruebas/*.ts
deno lint supabase/functions pruebas
deno test -A pruebas/
```

Con PGlite las consultas van de una en una: la prueba de dos bancos que se conectan a la vez solo prueba el candado
de verdad en GitHub (o con `PRUEBAS_DB_URL` apuntando a un Postgres).
