-- 1.5, página 3 del canvas («Extractos»): el PDF del extracto de un mes, solo cuando la persona lo pide al conciliar.
-- Plaid lo saca del banco con `/statements/refresh` (tarda unos segundos, cobra por cada extracto que encuentra en el
-- rango, de todas las cuentas del banco) y avisa con el webhook STATEMENTS · STATEMENTS_REFRESH_COMPLETE. Aquí se apunta
-- el último pedido de cada conexión: mientras Plaid trabaja, la app pregunta sin volver a pedir (ni a cobrar).

alter table banco.conexiones
  -- Cuándo se pidió y el rango de fechas de publicación que se pidió.
  add column extractos_pedido timestamptz,
  add column extractos_desde date,
  add column extractos_hasta date,
  -- Lo que dijo Plaid al terminar: `SUCCESS` o `FAILURE`; `null` mientras trabaja.
  add column extractos_resultado text;
