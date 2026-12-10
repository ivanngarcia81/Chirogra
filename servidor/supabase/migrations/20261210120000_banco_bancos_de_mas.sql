-- Revisión externa del 10-dic (2): al bajar a un plan con menos bancos (de contadores, 25, a «Chirogra + Bank», 10), los
-- de más seguían conectados y Plaid los seguía cobrando. Ahora el barrido de cada día los marca (los conectados más
-- recientemente, los que pasan del tope del plan) y, a los 30 días, los quita en Plaid, como a quien se queda sin plan
-- con banco. Mientras, la persona puede desconectar ella los que no use: entonces los demás caben y se desmarcan.

alter table banco.conexiones
  -- Desde cuándo este banco pasa del tope del plan (`null` si cabe). A los 30 días, el barrido lo desconecta con el
  -- error `TOPE_DEL_PLAN`.
  add column de_mas_desde timestamptz;
