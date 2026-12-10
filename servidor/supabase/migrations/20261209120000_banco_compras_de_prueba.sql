-- Revisión del 9-dic: las compras de prueba (TestFlight, Xcode) ya no conectan bancos de verdad.
--
-- Una compra de sandbox de la App Store (TestFlight, Xcode) lleva al sandbox de Plaid (bancos de prueba), como el
-- código de la revisión de Apple: los bancos de verdad, que Plaid cobra, son para las compras de la App Store; el motivo queda en `banco.revisores.motivo`. Si después compra en
-- la App Store, vuelve a los bancos de verdad.
--
-- Excepción: `banco.produccion_con_compra_de_prueba`, las cuentas que siguen con bancos de verdad aunque su compra
-- sea de prueba (el dueño probando su banco real con TestFlight). Se llena con quien ya tiene un banco de verdad
-- conectado al aplicar esto; los demás se añaden a mano con SQL.
--
-- Topes de lo que Plaid cobra en Producción (`banco.uso`): pedidos de extractos y bancos nuevos al mes (hoy y los 30
-- días anteriores), contados por la cuenta (`usuario:<uuid>`) y por la compra del plan
-- (`compra:<tienda>:<originalTransactionId>`). El barrido de cada día guarda 40 días; al borrar la cuenta se borra lo de
-- la cuenta y lo de la compra caduca con el barrido.

alter table banco.revisores
  add column motivo text not null default 'codigo' check (motivo in ('codigo', 'compra_de_prueba'));

create table banco.produccion_con_compra_de_prueba (
  usuario uuid primary key,
  desde timestamptz not null default now()
);
alter table banco.produccion_con_compra_de_prueba enable row level security;
revoke all on banco.produccion_con_compra_de_prueba from public, anon, authenticated;

insert into banco.produccion_con_compra_de_prueba (usuario)
select distinct usuario from banco.conexiones where ambiente = 'production' and estado <> 'desconectada'
on conflict do nothing;

create table banco.uso (
  clave text not null,
  accion text not null,
  dia date not null default current_date,
  n integer not null default 0,
  primary key (clave, accion, dia)
);
alter table banco.uso enable row level security;
revoke all on banco.uso from public, anon, authenticated;
