-- 1.5, página 5 del canvas («Casos que faltan»): cuentas nuevas del mismo banco, avisos fuera de la app (notificaciones
-- push) y los 30 días sin plan con banco (decisión del usuario del 6-dic: en pausa y, a los 30 días, se desconectan).

alter table banco.conexiones
  -- Plaid avisó (webhook NEW_ACCOUNTS_AVAILABLE) de que el banco tiene cuentas que aún no se compartieron.
  add column cuentas_nuevas boolean not null default false,
  -- El Item ya tiene puesta la dirección de los webhooks de Plaid (los conectados antes de esto se ponen al sincronizar).
  add column webhook_puesto boolean not null default false,
  -- «Pide volver a entrar»: cuántos avisos push van (el primero al pedirlo, luego a los 3 y a los 7 días) y el último.
  add column login_avisos int not null default 0,
  add column login_avisado timestamptz,
  -- El último aviso silencioso de «hay movimientos nuevos» (para no despertar la app a cada rato).
  add column movimientos_avisado timestamptz,
  -- Desconectada por pasar 30 días sin plan con banco: cuándo. La fila se queda un tiempo (sin llave) para que la app
  -- lo diga así («Tus bancos se desconectaron el 30 dic»).
  add column desconectada_el timestamptz;

-- El último plan con banco que se vio de cada persona (con la compra firmada que manda la app): para saber desde cuándo
-- no lo tiene. Antes de desconectar, el barrido pregunta a la App Store (una renovación que la app aún no mandó).
create table banco.planes (
  usuario uuid not null,
  ambiente text not null check (ambiente in ('sandbox', 'production')),
  producto text not null,
  transaccion_original text not null,
  vence timestamptz not null,
  -- La tienda de la compra: `sandbox` (Xcode y TestFlight) o `production` (App Store).
  tienda text not null default 'production' check (tienda in ('sandbox', 'production')),
  visto timestamptz not null default now(),
  primary key (usuario, ambiente)
);

-- Los aparatos de cada persona para las notificaciones push (APNs).
create table banco.aparatos (
  token text primary key,
  usuario uuid not null,
  -- `sandbox` (compilado desde Xcode) o `production` (TestFlight y App Store).
  apns text not null check (apns in ('sandbox', 'production')),
  plataforma text not null default 'ios' check (plataforma in ('ios', 'macos')),
  idioma text not null default 'es' check (idioma in ('es', 'en')),
  actualizado timestamptz not null default now()
);
create index aparatos_usuario on banco.aparatos (usuario);

alter table banco.planes enable row level security;
alter table banco.aparatos enable row level security;
revoke all on banco.planes from public, anon, authenticated;
revoke all on banco.aparatos from public, anon, authenticated;

-- El barrido de cada día (recordatorios de «pide volver a entrar» y los 30 días sin plan): pg_cron llama a la función
-- con un secreto que solo está en el Vault (nadie lo ve; la función lo lee de ahí).
create extension if not exists pg_net with schema extensions;
create extension if not exists pg_cron;

select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'banco_barrido',
                           'Lo manda pg_cron a /functions/v1/banco/barrido');

select cron.schedule('banco-barrido', '0 15 * * *', $$
  select net.http_post(
    url := 'https://nybetiuxfzkbfoijssfo.supabase.co/functions/v1/banco/barrido',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-chirogra-barrido', (select decrypted_secret from vault.decrypted_secrets where name = 'banco_barrido')),
    body := '{}'::jsonb,
    timeout_milliseconds := 60000)
$$);
