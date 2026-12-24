import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PGlite } from "@electric-sql/pglite";
test("profiles and preferences isolate two users and reject anonymous access", async () => {
  const db = new PGlite();
  const a = "00000000-0000-4000-8000-000000000001",
    b = a.slice(0, -1) + "2";
  await db.exec(`create role authenticated; create role anon; create schema auth; create table auth.users(id uuid primary key);
 insert into auth.users values ('${a}'),('${b}');
 create function auth.uid() returns uuid language sql stable as $$select current_setting('app.uid')::uuid$$;`);
  for (const file of ["001_profiles", "002_preferences"])
    await db.exec(
      readFileSync(
        "../apps/android/supabase/migrations/" + file + ".sql",
        "utf8",
      ),
    );
  for (const [table, col, value] of [
    ["profiles", "name", "'Amy'"],
    ["preferences", "settings", "'{}'"],
  ]) {
    await db.exec(
      `set role authenticated;set app.uid='${a}';insert into ${table} values ('${a}',${value});`,
    );
    await assert.rejects(
      db.exec(`insert into ${table} values ('${b}',${value})`),
      /row-level security/,
    );
    await db.exec(`set app.uid='${b}'`);
    assert.equal((await db.query("select * from " + table)).rows.length, 0);
    assert.equal(
      (await db.query(`update ${table} set ${col}=${value} returning id`)).rows
        .length,
      0,
    );
    await db.exec("set role anon");
    await assert.rejects(
      db.query("select * from " + table),
      /permission denied/,
    );
    await db.exec("reset role");
  }
  await db.close();
});
