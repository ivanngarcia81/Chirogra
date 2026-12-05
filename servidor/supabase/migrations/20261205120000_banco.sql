-- El banco de la 1.5 (docs/PLAN-1.5.md): los bancos conectados con Plaid, SIN movimientos. El servidor guarda la llave
-- de Plaid (cifrada en el Vault) y el cursor de `/transactions/sync`; los movimientos pasan por la función `banco` de
-- camino a la app, que los escribe en los libros (iCloud), y no se guardan aquí.
--
-- Esquema propio, `banco`, fuera de la API de datos (que solo expone `public`): solo lo usa la función `banco`, que
-- entra directo a la base con SUPABASE_DB_URL.

create schema if not exists banco;
revoke all on schema banco from public, anon, authenticated;

create table banco.conexiones (
  id uuid primary key default gen_random_uuid(),
  -- `auth.users.id` (Iniciar sesión con Apple), o el usuario fijo de las pruebas de sandbox. Sin clave foránea: antes de
  -- borrar una persona hay que quitar sus bancos en Plaid (si no, Plaid los sigue cobrando), y eso lo hace la función.
  usuario uuid not null,
  -- `Company.id` de los libros: a qué empresa va el banco (el contador tiene varias).
  empresa uuid,
  ambiente text not null check (ambiente in ('sandbox', 'production')),
  item_id text not null unique,
  -- `vault.secrets.id` con el access_token de Plaid. Nulo una vez desconectado.
  llave uuid,
  institucion_id text not null default '',
  institucion text not null default '',
  estado text not null default 'activa' check (estado in ('activa', 'pide_login', 'desconectada')),
  error text,
  -- El último cursor que la app confirmó haber escrito en los libros.
  cursor text not null default '',
  -- Un aparato sincronizando: el turno, hasta cuándo vale y el cursor que se guardará al confirmar.
  turno uuid,
  turno_hasta timestamptz,
  cursor_pendiente text,
  historial text not null default 'trayendo' check (historial in ('trayendo', 'inicial', 'completo')),
  creada timestamptz not null default now(),
  sincronizada timestamptz
);
create index conexiones_usuario on banco.conexiones (usuario);

-- Ventanas de Plaid abiertas (sobre todo las del navegador del Mac): solo quien pidió el `link_token` puede terminarla.
create table banco.enlaces (
  link_token text primary key,
  usuario uuid not null,
  ambiente text not null check (ambiente in ('sandbox', 'production')),
  -- En el modo «volver a entrar», la conexión que se repara.
  conexion uuid references banco.conexiones (id) on delete cascade,
  empresa uuid,
  creado timestamptz not null default now()
);
create index enlaces_usuario on banco.enlaces (usuario);

alter table banco.conexiones enable row level security;
alter table banco.enlaces enable row level security;
revoke all on banco.conexiones from public, anon, authenticated;
revoke all on banco.enlaces from public, anon, authenticated;
