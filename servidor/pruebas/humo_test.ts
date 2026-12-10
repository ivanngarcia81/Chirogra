import { assertEquals } from "jsr:@std/assert@1";
import { limpiar, peticion, sql } from "./base.ts";

Deno.test("las migraciones se aplican y la función contesta", async () => {
  await limpiar();
  const tablas = await sql`select table_name from information_schema.tables where table_schema = 'banco' order by 1`;
  assertEquals(tablas.map((t) => t.table_name).includes("conexiones"), true);
  const r = await peticion({ accion: "conexiones" });
  assertEquals(r.status, 200);
  assertEquals((await r.json()).conexiones, []);
});
