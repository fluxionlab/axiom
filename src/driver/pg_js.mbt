///|
#external
priv type JsPgPool

///|
#external
priv type JsPgClient

///|
#external
priv type JsPgConnectResult

///|
#external
priv type JsPgParamArray

///|
#external
priv type JsPgQueryResult

///|
extern "js" fn js_next_global_tx_id() -> Int32 =
  #| () => {
  #|   const next = ((globalThis.__axiomNextTxId || 0) + 1) | 0;
  #|   globalThis.__axiomNextTxId = next;
  #|   return next;
  #| }

///|
extern "js" fn js_pg_next_db_seq() -> Int32 =
  #| () => {
  #|   const next = ((globalThis.__axiomPgDbSeq || 0) + 1) | 0;
  #|   globalThis.__axiomPgDbSeq = next;
  #|   return next;
  #| }

///|
extern "js" fn js_pg_getpid() -> Int32 =
  #| () => (process.pid | 0)

///|
extern "js" fn js_pg_getenv(name : String) -> String =
  #| (name) => (typeof process.env[name] === "string" ? process.env[name] : "")

///|
extern "js" fn js_pg_realpath_cwd() -> String =
  #| () => {
  #|   const fs = require("node:fs");
  #|   try { return fs.realpathSync(process.cwd()); } catch (_) { return process.cwd(); }
  #| }

///|
extern "js" fn js_pg_create_pool(url : String, max_conns : Int32) -> JsPgPool =
  #| (url, maxConns) => {
  #|   const { Pool, types } = require("pg");
  #|   const byteaParser = types.getTypeParser(17, "text");
  #|   const customTypes = {
  #|     getTypeParser(oid, format) {
  #|       if (oid === 17) return byteaParser;
  #|       return (v) => v;
  #|     },
  #|   };
  #|   const pool = new Pool({
  #|     connectionString: url,
  #|     max: maxConns,
  #|     types: customTypes,
  #|   });
  #|   pool.__axiomClosed = false;
  #|   pool.__axiomWaiters = new Set();
  #|   pool.on("error", () => {});
  #|   return pool;
  #| }

///|
extern "js" fn js_pg_pool_connect(
  pool : JsPgPool,
  hnsw_ef_search : Int32,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[JsPgConnectResult] =
  #| (pool, hnswEfSearch, signal) => {
  #|   return new Promise((resolve, reject) => {
  #|     if (pool.__axiomClosed) {
  #|       resolve({ ok: false, client: null, message: "pool closed" });
  #|       return;
  #|     }
  #|     let done = false;
  #|     const cleanup = () => {
  #|       if (signal) signal.removeEventListener("abort", onAbort);
  #|       if (pool.__axiomWaiters) pool.__axiomWaiters.delete(onClose);
  #|     };
  #|     const onClose = () => {
  #|       if (!done) {
  #|         done = true;
  #|         cleanup();
  #|         resolve({ ok: false, client: null, message: "pool closed" });
  #|       }
  #|     };
  #|     const onAbort = () => {
  #|       if (!done) {
  #|         done = true;
  #|         cleanup();
  #|         const err = new Error("connection acquire aborted");
  #|         err.name = "AbortError";
  #|         reject(err);
  #|       }
  #|     };
  #|     if (signal && signal.aborted) {
  #|       onAbort();
  #|       return;
  #|     }
  #|     if (signal) signal.addEventListener("abort", onAbort, { once: true });
  #|     if (pool.__axiomWaiters) pool.__axiomWaiters.add(onClose);
  #|     pool.connect().then(
  #|       async (client) => {
  #|         if (!client.__axiomSet) {
  #|           try {
  #|             await client.query("SET jit = off");
  #|             if (hnswEfSearch > 0) {
  #|               await client.query("SET hnsw.ef_search = " + String(hnswEfSearch));
  #|             }
  #|             client.__axiomSet = true;
  #|           } catch (err) {
  #|             cleanup();
  #|             try { client.release(true); } catch (_) {}
  #|             if (!done) {
  #|               done = true;
  #|               resolve({ ok: false, client: null, message: String(err?.message || err) });
  #|             }
  #|             return;
  #|           }
  #|         }
  #|         cleanup();
  #|         if (done || pool.__axiomClosed) {
  #|           try { client.release(true); } catch (_) {}
  #|           if (!done) {
  #|             done = true;
  #|             resolve({ ok: false, client: null, message: "pool closed" });
  #|           }
  #|           return;
  #|         }
  #|         client.__axiomBroken = false;
  #|         client.__axiomReleased = false;
  #|         if (!client.__axiomErrBound) {
  #|           client.__axiomErrBound = true;
  #|           client.on("error", () => { client.__axiomBroken = true; });
  #|         }
  #|         done = true;
  #|         resolve({ ok: true, client, message: "" });
  #|       },
  #|       (err) => {
  #|         cleanup();
  #|         if (!done) {
  #|           done = true;
  #|           resolve({ ok: false, client: null, message: String(err?.message || err) });
  #|         }
  #|       }
  #|     );
  #|   });
  #| }

///|
extern "js" fn js_pg_conn_res_ok(r : JsPgConnectResult) -> Bool =
  #| (r) => Boolean(r && r.ok)

///|
extern "js" fn js_pg_conn_res_client(r : JsPgConnectResult) -> JsPgClient =
  #| (r) => r.client

///|
extern "js" fn js_pg_conn_res_message(r : JsPgConnectResult) -> String =
  #| (r) => String(r?.message || "")

///|
extern "js" fn js_pg_client_is_broken(c : JsPgClient) -> Bool =
  #| (c) => Boolean(!c || c.__axiomBroken || c._ending)

///|
extern "js" fn js_pg_client_release(c : JsPgClient, destroy : Bool) -> Unit =
  #| (c, destroy) => {
  #|   if (c && !c.__axiomReleased) {
  #|     c.__axiomReleased = true;
  #|     try {
  #|       c.release(Boolean(destroy || c.__axiomBroken || c._ending));
  #|     } catch (_) {}
  #|   }
  #| }

///|
extern "js" fn js_pg_dedicated_connect(
  url : String,
  hnsw_ef_search : Int32,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[JsPgConnectResult] =
  #| (url, hnswEfSearch, signal) => {
  #|   return new Promise((resolve, reject) => {
  #|     const { Client, types } = require("pg");
  #|     const byteaParser = types.getTypeParser(17, "text");
  #|     const customTypes = {
  #|       getTypeParser(oid, format) {
  #|         if (oid === 17) return byteaParser;
  #|         return (v) => v;
  #|       },
  #|     };
  #|     const client = new Client({
  #|       connectionString: url,
  #|       types: customTypes,
  #|     });
  #|     client.__axiomBroken = false;
  #|     client.__axiomReleased = false;
  #|     client.__axiomDedicated = true;
  #|     client.on("error", () => { client.__axiomBroken = true; });
  #|     let done = false;
  #|     const onAbort = () => {
  #|       if (!done) {
  #|         done = true;
  #|         client.__axiomReleased = true;
  #|         try { client.end().catch(() => {}); } catch (_) {}
  #|         const err = new Error("dedicated connection connect aborted");
  #|         err.name = "AbortError";
  #|         reject(err);
  #|       }
  #|     };
  #|     if (signal && signal.aborted) {
  #|       onAbort();
  #|       return;
  #|     }
  #|     if (signal) signal.addEventListener("abort", onAbort, { once: true });
  #|     client.connect().then(
  #|       async () => {
  #|         try {
  #|           await client.query("SET jit = off");
  #|           if (hnswEfSearch > 0) {
  #|             await client.query("SET hnsw.ef_search = " + String(hnswEfSearch));
  #|           }
  #|           client.__axiomSet = true;
  #|         } catch (err) {
  #|           if (signal) signal.removeEventListener("abort", onAbort);
  #|           client.__axiomReleased = true;
  #|           try { client.end().catch(() => {}); } catch (_) {}
  #|           if (!done) {
  #|             done = true;
  #|             resolve({ ok: false, client: null, message: String(err?.message || err) });
  #|           }
  #|           return;
  #|         }
  #|         if (signal) signal.removeEventListener("abort", onAbort);
  #|         if (done) {
  #|           client.__axiomReleased = true;
  #|           try { client.end().catch(() => {}); } catch (_) {}
  #|           return;
  #|         }
  #|         done = true;
  #|         resolve({ ok: true, client, message: "" });
  #|       },
  #|       (err) => {
  #|         if (signal) signal.removeEventListener("abort", onAbort);
  #|         client.__axiomReleased = true;
  #|         try { client.end().catch(() => {}); } catch (_) {}
  #|         if (!done) {
  #|           done = true;
  #|           resolve({ ok: false, client: null, message: String(err?.message || err) });
  #|         }
  #|       }
  #|     );
  #|   });
  #| }

///|
extern "js" fn js_pg_dedicated_destroy_fire_and_forget(c : JsPgClient) -> Unit =
  #| (c) => {
  #|   if (c && !c.__axiomReleased) {
  #|     c.__axiomReleased = true;
  #|     try { c.end().catch(() => {}); } catch (_) {}
  #|   }
  #| }

///|
extern "js" fn js_pg_dedicated_destroy_async(
  c : JsPgClient,
) -> @js_async.Promise[Unit] =
  #| (c) => {
  #|   if (!c) return Promise.resolve();
  #|   const stream = c.connection && c.connection.stream;
  #|   const waitClosed = (stream && !stream.destroyed)
  #|     ? new Promise((resolve) => {
  #|         let done = false;
  #|         const finish = () => { if (!done) { done = true; resolve(); } };
  #|         stream.once("close", finish);
  #|         setTimeout(finish, 200);
  #|       })
  #|     : Promise.resolve();
  #|   if (!c.__axiomReleased) {
  #|     c.__axiomReleased = true;
  #|     const p = c.end().catch(() => {});
  #|     return Promise.all([p, waitClosed]).then(() => undefined);
  #|   }
  #|   return waitClosed;
  #| }

///|
extern "js" fn js_pg_pool_mark_closed(pool : JsPgPool) -> Unit =
  #| (pool) => {
  #|   pool.__axiomClosed = true;
  #|   if (pool.__axiomWaiters) {
  #|     const waiters = Array.from(pool.__axiomWaiters);
  #|     pool.__axiomWaiters.clear();
  #|     for (const w of waiters) {
  #|       try { w(); } catch (_) {}
  #|     }
  #|   }
  #| }

///|
extern "js" fn js_pg_pool_end(pool : JsPgPool) -> @js_async.Promise[Unit] =
  #| (pool) => {
  #|   pool.__axiomClosed = true;
  #|   return pool.end().catch(() => {});
  #| }

///|
extern "js" fn js_pg_params_new() -> JsPgParamArray =
  #| () => []

///|
extern "js" fn js_pg_params_push_null(arr : JsPgParamArray) -> Unit =
  #| (arr) => { arr.push(null); }

///|
extern "js" fn js_pg_params_push_text(arr : JsPgParamArray, s : String) -> Unit =
  #| (arr, s) => { arr.push(s); }

///|
extern "js" fn js_pg_client_query(
  client : JsPgClient,
  sql : String,
  params : JsPgParamArray,
) -> @js_async.Promise[JsPgQueryResult] =
  #| (client, sql, params) => {
  #|   if (!client || client.__axiomBroken || client._ending) {
  #|     return Promise.resolve({
  #|       ok: false,
  #|       cols: [],
  #|       oids: [],
  #|       rows: [],
  #|       rowCountHi: 0,
  #|       rowCountLo: 0,
  #|       sqlstate: "",
  #|       constraint: "",
  #|       column: "",
  #|       message: "PostgreSQL connection is broken",
  #|       broken: true,
  #|     });
  #|   }
  #|   return client.query({ text: sql, values: params, rowMode: "array" }).then(
  #|     (res) => {
  #|       const cols = (res.fields || []).map((f) => f.name);
  #|       const oids = (res.fields || []).map((f) => (f.dataTypeID | 0));
  #|       const rc = BigInt(typeof res.rowCount === "number" ? res.rowCount : 0);
  #|       return {
  #|         ok: true,
  #|         command: res.command,
  #|         cols,
  #|         oids,
  #|         rows: res.rows || [],
  #|         rowCountHi: Number((rc >> 32n) & 0xffffffffn) | 0,
  #|         rowCountLo: Number(rc & 0xffffffffn) | 0,
  #|         sqlstate: "",
  #|         constraint: "",
  #|         column: "",
  #|         message: "",
  #|         broken: false,
  #|       };
  #|     },
  #|     (err) => {
  #|       const code = typeof err?.code === "string" ? err.code : "";
  #|       const isFatal =
  #|         code.startsWith("08") ||
  #|         code === "57P01" ||
  #|         code === "57P02" ||
  #|         code === "57P03" ||
  #|         Boolean(client.__axiomBroken) ||
  #|         Boolean(client._ending) ||
  #|         client._connected === false;
  #|       if (isFatal) {
  #|         client.__axiomBroken = true;
  #|       }
  #|       return {
  #|         ok: false,
  #|         cols: [],
  #|         oids: [],
  #|         rows: [],
  #|         rowCountHi: 0,
  #|         rowCountLo: 0,
  #|         sqlstate: code,
  #|         constraint: typeof err?.constraint === "string" ? err.constraint : "",
  #|         column: typeof err?.column === "string" ? err.column : "",
  #|         message: String(err?.message || err),
  #|         broken: isFatal,
  #|       };
  #|     }
  #|   );
  #| }

///|
extern "js" fn js_pg_res_ok(r : JsPgQueryResult) -> Bool =
  #| (r) => Boolean(r && r.ok)

///|
extern "js" fn js_pg_res_broken(r : JsPgQueryResult) -> Bool =
  #| (r) => Boolean(r && r.broken)

///|
extern "js" fn js_pg_res_sqlstate(r : JsPgQueryResult) -> String =
  #| (r) => String(r?.sqlstate || "")

///|
extern "js" fn js_pg_res_constraint(r : JsPgQueryResult) -> String =
  #| (r) => String(r?.constraint || "")

///|
/// The command tag, without its row count.
extern "js" fn js_pg_res_command(r : JsPgQueryResult) -> String =
  #| (r) => String(r?.command || "")

///|
extern "js" fn js_pg_res_column(r : JsPgQueryResult) -> String =
  #| (r) => String(r?.column || "")

///|
extern "js" fn js_pg_res_message(r : JsPgQueryResult) -> String =
  #| (r) => String(r?.message || "")

///|
extern "js" fn js_pg_res_row_count_hi(r : JsPgQueryResult) -> Int32 =
  #| (r) => (r.rowCountHi | 0)

///|
extern "js" fn js_pg_res_row_count_lo(r : JsPgQueryResult) -> Int32 =
  #| (r) => (r.rowCountLo | 0)

///|
extern "js" fn js_pg_res_col_count(r : JsPgQueryResult) -> Int32 =
  #| (r) => (r.cols.length | 0)

///|
extern "js" fn js_pg_res_col_name(r : JsPgQueryResult, col : Int32) -> String =
  #| (r, col) => r.cols[col] || ""

///|
extern "js" fn js_pg_res_col_oid(r : JsPgQueryResult, col : Int32) -> Int32 =
  #| (r, col) => (r.oids[col] | 0)

///|
extern "js" fn js_pg_res_row_count(r : JsPgQueryResult) -> Int32 =
  #| (r) => (r.rows.length | 0)

///|
extern "js" fn js_pg_res_is_null(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Bool =
  #| (r, row, col) => {
  #|   const v = r.rows[row][col];
  #|   return v === null || v === undefined;
  #| }

///|
extern "js" fn js_pg_res_val_text(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> String =
  #| (r, row, col) => String(r.rows[row][col])

///|
extern "js" fn js_pg_res_val_int_hi(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Int32 =
  #| (r, row, col) => {
  #|   const v = BigInt(r.rows[row][col]);
  #|   return Number((v >> 32n) & 0xffffffffn) | 0;
  #| }

///|
extern "js" fn js_pg_res_val_int_lo(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Int32 =
  #| (r, row, col) => {
  #|   const v = BigInt(r.rows[row][col]);
  #|   return Number(v & 0xffffffffn) | 0;
  #| }

///|
extern "js" fn js_pg_res_val_float(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Double =
  #| (r, row, col) => Number(r.rows[row][col])

///|
extern "js" fn js_pg_res_val_bool(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Bool =
  #| (r, row, col) => {
  #|   const v = r.rows[row][col];
  #|   if (typeof v === "boolean") return v;
  #|   const s = String(v);
  #|   return s === "t" || s === "T" || s === "true" || s === "1";
  #| }

///|
extern "js" fn js_pg_res_val_bytea(
  r : JsPgQueryResult,
  row : Int32,
  col : Int32,
) -> Bytes =
  #| (r, row, col) => {
  #|   const v = r.rows[row][col];
  #|   if (v instanceof Uint8Array) return new Uint8Array(v);
  #|   if (typeof v === "string" && v.startsWith("\\x")) {
  #|     return new Uint8Array(Buffer.from(v.slice(2), "hex"));
  #|   }
  #|   return new Uint8Array(0);
  #| }

///|
fn next_global_tx_id() -> Int64 {
  js_next_global_tx_id().to_int64()
}

///|
fn pg_next_db_seq() -> Int64 {
  js_pg_next_db_seq().to_int64()
}

///|
fn pg_getpid() -> Int64 {
  js_pg_getpid().to_int64()
}

///|
fn pg_getenv(name : String) -> String {
  js_pg_getenv(name)
}

///|
fn pg_realpath_cwd() -> String {
  js_pg_realpath_cwd()
}

///|
priv struct PgJsConnSlot {
  client : JsPgClient
  mut broken : Bool
  /// The first error of the transaction that is open that no savepoint took back
  mut failure : DriverError?
  mut tx_constraint_sink : Ref[String?]?
}

///|
/// Node.js PostgreSQL async database driver backed by `pg.Pool` + `@js_async.Promise::wait`.
pub struct PostgresDriver {
  priv url : String
  priv db_name : String
  priv max_conns : Int32
  priv hnsw_ef_search : Int32?
  priv pool : JsPgPool
  priv mut closed : Bool
  priv mut in_flight_conns : Int32
  priv active_txs : Map[Int64, PgJsConnSlot]
  priv active_advisory_locks : Map[Int64, PgJsConnSlot]
}

///|
priv struct PostgresTxConn {
  driver : PostgresDriver
  tx_id : Int64
  isolation : IsolationLevel
  last_constraint : Ref[String?]
}

///|
priv struct PostgresAdvisoryLock {
  driver : PostgresDriver
  lock_id : Int64
  key : Int64
  mut released : Bool
}

///|
fn encode_pg_params_js(params : Array[SqlValue]) -> JsPgParamArray {
  let arr = js_pg_params_new()
  for v in params {
    match v {
      SqlValue::Null => js_pg_params_push_null(arr)
      SqlValue::Int(i) => js_pg_params_push_text(arr, i.to_string())
      SqlValue::Float(f) => js_pg_params_push_text(arr, f.to_string())
      SqlValue::Decimal(d) => js_pg_params_push_text(arr, d.to_string())
      SqlValue::Text(s) => js_pg_params_push_text(arr, s)
      SqlValue::Bool(b) =>
        js_pg_params_push_text(arr, if b { "true" } else { "false" })
      SqlValue::Bytes(bs) =>
        js_pg_params_push_text(arr, encode_bytes_pg_hex(bs))
    }
  }
  arr
}

///|
async fn run_pg_raw_js(
  slot : PgJsConnSlot,
  sql : String,
  params : Array[SqlValue],
) -> JsPgQueryResult raise DriverError {
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = None
  }
  if slot.broken || js_pg_client_is_broken(slot.client) {
    slot.broken = true
    raise DriverError::ConnectionFailed("PostgreSQL connection is broken")
  }
  refuse_too_many_pg_params(params)
  refuse_unheld_text(Postgres, sql, params)
  let res = js_pg_client_query(slot.client, sql, encode_pg_params_js(params)).wait() catch {
    err => {
      slot.broken = true
      raise DriverError::ConnectionFailed(err.to_string())
    }
  }
  if js_pg_res_ok(res) {
    return res
  }
  let sqlstate_str = js_pg_res_sqlstate(res)
  let constraint_str = js_pg_res_constraint(res)
  let column_str = js_pg_res_column(res)
  let msg = js_pg_res_message(res)
  let sqlstate_opt = if sqlstate_str.length() > 0 {
    Some(sqlstate_str)
  } else {
    None
  }
  let constraint_opt = if constraint_str.length() > 0 {
    Some(constraint_str)
  } else {
    None
  }
  let column_opt = if column_str.length() > 0 { Some(column_str) } else { None }
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = constraint_opt
  }
  let mut err = classify_postgres_error(
    sqlstate_opt, constraint_opt, column_opt, msg,
  )
  if js_pg_res_broken(res) || is_connection_fatal_sqlstate(sqlstate_opt) {
    slot.broken = true
    err = lost_with_connection(err)
  }
  if slot.failure is None {
    slot.failure = Some(err)
  }
  raise err
}

///|
fn decode_pg_rows_js(res : JsPgQueryResult) -> Array[SqlRow] {
  let ncols = js_pg_res_col_count(res)
  let nrows = js_pg_res_row_count(res)
  let columns : Array[String] = []
  let oids : Array[Int32] = []
  for c = 0; c < ncols; c = c + 1 {
    columns.push(js_pg_res_col_name(res, c))
    oids.push(js_pg_res_col_oid(res, c))
  }
  let rows : Array[SqlRow] = []
  for r = 0; r < nrows; r = r + 1 {
    let values : Array[SqlValue] = []
    for c = 0; c < ncols; c = c + 1 {
      if js_pg_res_is_null(res, r, c) {
        values.push(SqlValue::Null)
      } else {
        let oid = oids[c]
        let val = match oid {
          16 => SqlValue::Bool(js_pg_res_val_bool(res, r, c))
          17 => SqlValue::Bytes(js_pg_res_val_bytea(res, r, c))
          20 | 21 | 23 | 26 =>
            SqlValue::Int(
              i64_from_parts(
                js_pg_res_val_int_hi(res, r, c),
                js_pg_res_val_int_lo(res, r, c),
              ),
            )
          700 | 701 => SqlValue::Float(js_pg_res_val_float(res, r, c))
          1700 => decode_pg_numeric_text(js_pg_res_val_text(res, r, c))
          _ => SqlValue::Text(js_pg_res_val_text(res, r, c))
        }
        values.push(val)
      }
    }
    rows.push(SqlRow::new(columns.copy(), values))
  }
  rows
}

///|
/// Opens a pooled PostgreSQL driver connected to `url` and verifies initial connectivity.
pub async fn PostgresDriver::open(
  url : String,
  max_connections~ : Int32 = 8,
  hnsw_ef_search~ : Int32? = None,
) -> PostgresDriver raise DriverError {
  if max_connections <= 0 {
    raise DriverError::ConnectionFailed("max_connections must be >= 1")
  }
  let validated_ef = validate_hnsw_ef_search(hnsw_ef_search)
  let ef_arg = validated_ef.unwrap_or(0)
  refuse_unheld_address(Postgres, url)
  let pool = js_pg_create_pool(url, max_connections)
  let conn_res = @js_async.run_promise(fn(signal) {
    js_pg_pool_connect(pool, ef_arg, signal)
  }) catch {
    err => {
      js_pg_pool_end(pool).wait() catch {
        _ => ()
      }
      raise DriverError::ConnectionFailed(err.to_string())
    }
  }
  if !js_pg_conn_res_ok(conn_res) {
    let msg = js_pg_conn_res_message(conn_res)
    js_pg_pool_end(pool).wait() catch {
      _ => ()
    }
    raise DriverError::ConnectionFailed(msg)
  }
  let slot : PgJsConnSlot = {
    client: js_pg_conn_res_client(conn_res),
    broken: false,
    failure: None,
    tx_constraint_sink: None,
  }
  let _ = run_pg_raw_js(slot, "SELECT 1", []) catch {
    err => {
      js_pg_client_release(slot.client, true)
      js_pg_pool_end(pool).wait() catch {
        _ => ()
      }
      raise DriverError::ConnectionFailed(driver_error_summary(err))
    }
  }
  js_pg_client_release(slot.client, false)
  {
    url,
    db_name: extract_pg_url_database(url),
    max_conns: max_connections,
    hnsw_ef_search: validated_ef,
    pool,
    closed: false,
    in_flight_conns: 0,
    active_txs: {},
    active_advisory_locks: Map([]),
  }
}

///|
pub fn PostgresDriver::hnsw_ef_search(self : PostgresDriver) -> Int32? {
  self.hnsw_ef_search
}

///|
pub fn PostgresDriver::url(self : PostgresDriver) -> String {
  self.url
}

///|
pub fn PostgresDriver::database_name(self : PostgresDriver) -> String {
  self.db_name
}

///|
pub fn PostgresDriver::max_connections(self : PostgresDriver) -> Int32 {
  self.max_conns
}

///|
pub fn PostgresDriver::active_tx_count(self : PostgresDriver) -> Int32 {
  self.active_txs.length()
}

///|
pub fn PostgresDriver::active_advisory_lock_count(
  self : PostgresDriver,
) -> Int32 {
  self.active_advisory_locks.length()
}

///|
pub fn PostgresDriver::in_flight_count(self : PostgresDriver) -> Int32 {
  self.in_flight_conns
}

///|
fn PostgresDriver::ensure_open(self : PostgresDriver) -> Unit raise DriverError {
  if self.closed {
    raise DriverError::Closed
  }
}

///|
async fn PostgresDriver::acquire_conn(
  self : PostgresDriver,
) -> PgJsConnSlot raise DriverError {
  self.ensure_open()
  let ef_arg = self.hnsw_ef_search.unwrap_or(0)
  let conn_res = @js_async.run_promise(fn(signal) {
    js_pg_pool_connect(self.pool, ef_arg, signal)
  }) catch {
    err => raise DriverError::ConnectionFailed(err.to_string())
  }
  if !js_pg_conn_res_ok(conn_res) {
    if self.closed {
      raise DriverError::Closed
    }
    raise DriverError::ConnectionFailed(js_pg_conn_res_message(conn_res))
  }
  let client = js_pg_conn_res_client(conn_res)
  if self.closed {
    js_pg_client_release(client, true)
    raise DriverError::Closed
  }
  self.in_flight_conns = self.in_flight_conns + 1
  { client, broken: false, failure: None, tx_constraint_sink: None, }
}

///|
async fn PostgresDriver::connect_dedicated_conn(
  self : PostgresDriver,
) -> PgJsConnSlot raise DriverError {
  self.ensure_open()
  let ef_arg = self.hnsw_ef_search.unwrap_or(0)
  let conn_res = @js_async.run_promise(fn(signal) {
    js_pg_dedicated_connect(self.url, ef_arg, signal)
  }) catch {
    err => raise DriverError::ConnectionFailed(err.to_string())
  }
  if !js_pg_conn_res_ok(conn_res) {
    if self.closed {
      raise DriverError::Closed
    }
    raise DriverError::ConnectionFailed(js_pg_conn_res_message(conn_res))
  }
  let client = js_pg_conn_res_client(conn_res)
  if self.closed {
    js_pg_dedicated_destroy_async(client).wait() catch {
      _ => ()
    }
    raise DriverError::Closed
  }
  { client, broken: false, failure: None, tx_constraint_sink: None, }
}

///|
fn PostgresDriver::release_conn(
  self : PostgresDriver,
  slot : PgJsConnSlot,
  force_destroy : Bool,
) -> Unit {
  slot.tx_constraint_sink = None
  if self.in_flight_conns > 0 {
    self.in_flight_conns = self.in_flight_conns - 1
  }
  let destroy = force_destroy ||
    self.closed ||
    slot.broken ||
    js_pg_client_is_broken(slot.client)
  js_pg_client_release(slot.client, destroy)
}

///|
fn PostgresTxConn::require_slot(
  self : PostgresTxConn,
) -> PgJsConnSlot raise DriverError {
  self.driver.ensure_open()
  match self.driver.active_txs.get(self.tx_id) {
    Some(slot) => slot
    None =>
      raise DriverError::TransactionCapability(
        "transaction is no longer active",
      )
  }
}

///|
impl TransactionConn for PostgresTxConn with fn tx_id(self) {
  self.tx_id
}

///|
impl TransactionConn for PostgresTxConn with fn isolation(self) {
  self.isolation
}

///|
impl TransactionConn for PostgresTxConn with fn dialect(_self) {
  Dialect::Postgres
}

///|
impl TransactionConn for PostgresTxConn with fn query(self, sql, params) {
  let slot = self.require_slot()
  let res = run_pg_raw_js(slot, sql, params)
  decode_pg_rows_js(res)
}

///|
impl TransactionConn for PostgresTxConn with fn execute(self, sql, params) {
  let slot = self.require_slot()
  let res = run_pg_raw_js(slot, sql, params)
  let rows_affected = i64_from_parts(
    js_pg_res_row_count_hi(res),
    js_pg_res_row_count_lo(res),
  )
  ExecResult::new(rows_affected~, last_insert_rowid=None)
}

///|
impl TransactionConn for PostgresTxConn with fn savepoint(self, name) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let _ = run_pg_raw_js(
    slot,
    "SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
}

///|
impl TransactionConn for PostgresTxConn with fn release_savepoint(self, name) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let _ = run_pg_raw_js(
    slot,
    "RELEASE SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
}

///|
impl TransactionConn for PostgresTxConn with fn rollback_to_savepoint(
  self,
  name,
) {
  let slot = self.require_slot()
  if !is_valid_savepoint_name(name) {
    raise invalid_savepoint_name(name)
  }
  let _ = run_pg_raw_js(
    slot,
    "ROLLBACK TO SAVEPOINT " + Dialect::Postgres.quote_identifier(name),
    [],
  )
  slot.failure = None
  if slot.tx_constraint_sink is Some(sink) {
    sink.val = None
  }
}

///|
impl TransactionConn for PostgresTxConn with fn last_constraint_name(self) {
  self.last_constraint.val
}

///|
pub impl DatabaseDriver for PostgresDriver with fn dialect(_self) {
  Dialect::Postgres
}

///|
pub impl DatabaseDriver for PostgresDriver with fn capabilities(_self) {
  DriverCapability::postgres()
}

///|
pub impl DatabaseDriver for PostgresDriver with fn query(self, sql, params) {
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, false)
  let res = run_pg_raw_js(slot, sql, params)
  let rows = decode_pg_rows_js(res)
  self.release_conn(slot, false)
  rows
}

///|
pub impl DatabaseDriver for PostgresDriver with fn execute(self, sql, params) {
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, false)
  let res = run_pg_raw_js(slot, sql, params)
  let rows_affected = i64_from_parts(
    js_pg_res_row_count_hi(res),
    js_pg_res_row_count_lo(res),
  )
  self.release_conn(slot, false)
  ExecResult::new(rows_affected~, last_insert_rowid=None)
}

///|
pub impl DatabaseDriver for PostgresDriver with fn begin_transaction(
  self,
  isolation,
) {
  self.ensure_open()
  DriverCapability::postgres().check_isolation(isolation)
  let slot = self.acquire_conn()
  errdefer self.release_conn(slot, true)
  let _ = run_pg_raw_js(slot, isolation_begin_sql(isolation), [])
  slot.failure = None
  let constraint_sink : Ref[String?] = Ref(None)
  slot.tx_constraint_sink = Some(constraint_sink)
  let tid = next_global_tx_id()
  self.active_txs.set(tid, slot)
  PostgresTxConn::{
    driver: self,
    tx_id: tid,
    isolation,
    last_constraint: constraint_sink,
  }
}

///|
pub impl DatabaseDriver for PostgresDriver with fn commit(self, tx) {
  self.ensure_open()
  let tid = tx.tx_id()
  let slot = match self.active_txs.get(tid) {
    Some(s) => s
    None =>
      raise DriverError::TransactionCapability(
        "transaction does not belong to this PostgreSQL driver or is no longer active",
      )
  }
  self.active_txs.remove(tid)
  let answer = {
    errdefer self.release_conn(slot, true)
    js_pg_res_command(run_pg_raw_js(slot, "COMMIT", []))
  }
  // Whatever the answer, the transaction is over and the connection is good
  self.release_conn(slot, false)
  check_commit_answer(answer, slot.failure)
}

///|
pub impl DatabaseDriver for PostgresDriver with fn rollback(self, tx) {
  self.ensure_open()
  let tid = tx.tx_id()
  let slot = match self.active_txs.get(tid) {
    Some(s) => s
    None =>
      raise DriverError::TransactionCapability(
        "transaction does not belong to this PostgreSQL driver or is no longer active",
      )
  }
  self.active_txs.remove(tid)
  errdefer self.release_conn(slot, true)
  if !slot.broken && !js_pg_client_is_broken(slot.client) {
    let _ = run_pg_raw_js(slot, "ROLLBACK", [])
    self.release_conn(slot, false)
  } else {
    self.release_conn(slot, true)
  }
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn lock_key(self) {
  self.key
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn is_held(self) {
  !self.released &&
  !self.driver.closed &&
  self.driver.active_advisory_locks.contains(self.lock_id)
}

///|
impl AdvisoryLockHandle for PostgresAdvisoryLock with fn release(self) {
  if self.released {
    return
  }
  self.released = true
  if self.driver.closed {
    return
  }
  let slot = match self.driver.active_advisory_locks.get(self.lock_id) {
    Some(s) => s
    None => return
  }
  self.driver.active_advisory_locks.remove(self.lock_id)
  // The session is of the lock alone, and ends here in any case; the lock ends with it.
  errdefer js_pg_dedicated_destroy_fire_and_forget(slot.client)
  let lost = try
    run_pg_raw_js(slot, "SELECT pg_advisory_unlock($1::bigint)", [
      SqlValue::Int(self.key),
    ])
  catch {
    err if slot.broken || js_pg_client_is_broken(slot.client) => Some(err)
    // Refused by a database that is there: it sees the session end.
    _ => None
  } noraise {
    _ => None
  }
  js_pg_dedicated_destroy_async(slot.client).wait() catch {
    _ => ()
  }
  if lost is Some(err) {
    raise err
  }
}

///|
pub impl DatabaseDriver for PostgresDriver with fn try_acquire_advisory_lock(
  self,
  key,
) {
  self.ensure_open()
  let slot = self.connect_dedicated_conn()
  let mut keep_slot = false
  errdefer (if !keep_slot {
    js_pg_dedicated_destroy_fire_and_forget(slot.client)
  })
  let res = run_pg_raw_js(
    slot,
    "SELECT pg_try_advisory_lock($1::bigint) AS acquired",
    [SqlValue::Int(key)],
  )
  let rows = decode_pg_rows_js(res)
  let acquired = match rows.get(0) {
    Some(row) =>
      match row.get("acquired") {
        Some(SqlValue::Bool(b)) => b
        _ => false
      }
    None => false
  }
  if acquired {
    if self.closed {
      js_pg_dedicated_destroy_async(slot.client).wait() catch {
        _ => ()
      }
      keep_slot = true
      raise DriverError::Closed
    }
    let lock_id = next_global_tx_id()
    self.active_advisory_locks.set(lock_id, slot)
    keep_slot = true
    Some(PostgresAdvisoryLock::{ driver: self, lock_id, key, released: false, })
  } else {
    js_pg_dedicated_destroy_async(slot.client).wait() catch {
      _ => ()
    }
    keep_slot = true
    None
  }
}

///|
pub impl DatabaseDriver for PostgresDriver with fn close(self) {
  if self.closed {
    return
  }
  self.closed = true
  js_pg_pool_mark_closed(self.pool)
  for _, slot in self.active_txs {
    js_pg_client_release(slot.client, true)
  }
  self.active_txs.clear()
  for _, slot in self.active_advisory_locks {
    js_pg_dedicated_destroy_async(slot.client).wait() catch {
      _ => ()
    }
  }
  self.active_advisory_locks.clear()
  self.in_flight_conns = 0
  js_pg_pool_end(self.pool).wait() catch {
    _ => ()
  }
}
