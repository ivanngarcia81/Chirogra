-- 1.5, revisión de Apple (decisión del usuario del 6-dic: «un banco falso»). En Producción de Plaid no hay bancos de
-- prueba, así que el revisor escribe en «Conecta tu banco» el código que va en las notas para Apple (secreto
-- REVISION_CODIGO): desde entonces su cuenta conecta bancos de prueba de Plaid (sandbox: First Platypus Bank,
-- user_good / pass_good). Las demás cuentas no cambian. Solo la función `banco` (service role) lo lee.

create table banco.revisores (
  usuario uuid primary key,
  desde timestamptz not null default now()
);

alter table banco.revisores enable row level security;
revoke all on banco.revisores from public, anon, authenticated;
