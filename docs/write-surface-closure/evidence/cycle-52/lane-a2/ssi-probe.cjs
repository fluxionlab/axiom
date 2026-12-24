// Does the one-off look for rows under the older key format make Serializable
// transactions conflict that would not without it? Two transactions change the
// state of two different computations; each first reads `reads`.
// Run: NODE_PATH=node_modules node ssi-probe.cjs
const { Client } = require("pg");
const base = "postgresql://axiom:axiom@127.0.0.1:55439/";
const name = `axiom_test_ssi_probe_${process.pid}`;
const look =
  `SELECT "key" FROM "_RealDictionary_" WHERE substr("key", 1, 8) = '__axiom_' AND NOT (substr("key", 1, 16) = '__axiom_state__:' OR substr("key", 1, 20) = '__axiom_ep_settled__') LIMIT 1`;
const connect = async (db) => {
  const c = new Client({ connectionString: base + db });
  await c.connect();
  return c;
};
(async () => {
  const admin = await connect("axiom_default");
  await admin.query(`CREATE DATABASE "${name}"`);
  const [a, b] = [await connect(name), await connect(name)];
  try {
    await a.query(`CREATE TABLE "_RealDictionary_" ("key" TEXT PRIMARY KEY, "value_int" BIGINT)`);
    for (let i = 0; i < 2000; i++)
      await a.query(`INSERT INTO "_RealDictionary_" VALUES ($1, 0)`, [`__axiom_state__:avg:3:k${i}:1:h`]);
    await a.query(`ANALYZE "_RealDictionary_"`);
    const add = (c, k) =>
      c.query(`UPDATE "_RealDictionary_" SET "value_int" = "value_int" + 1 WHERE "key" = $1`, [`__axiom_state__:avg:3:${k}:1:h`]);
    for (const [label, first, second] of [
      ["neither looks", false, false],
      ["one looks", true, false],
      ["both look", true, true],
    ]) {
      const run = async (c, looks, k) => {
        await c.query("BEGIN ISOLATION LEVEL SERIALIZABLE");
        if (looks) await c.query(look);
        await add(c, k);
      };
      const end = async (c) => {
        try { await c.query("COMMIT"); return "committed"; }
        catch (e) { await c.query("ROLLBACK"); return e.code; }
      };
      const guard = async (f) => { try { return (await f()) ?? "ok"; } catch (e) { return e.code; } };
      const r1 = await guard(() => run(a, first, "k10"));
      const r2 = await guard(() => run(b, second, "k1900"));
      console.log(label, "|", r1, r2, "|", await end(a), await end(b));
    }
  } finally {
    await a.end(); await b.end();
    await admin.query(`DROP DATABASE "${name}"`);
    await admin.end();
  }
})();
