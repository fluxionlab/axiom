///|
/// Thin statement-counting wrapper over one transaction connection.
priv struct Sql {
  tx : &@driver.TransactionConn
  mut stmts : Int
}

///|
fn to_row(r : @driver.SqlRow) -> Row {
  let out : Row = Map([])
  for i = 0; i < r.columns.length(); i = i + 1 {
    out[r.columns[i]] = r.values[i]
  }
  out
}

///|
async fn Sql::q(
  self : Sql,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Array[Row] {
  self.stmts = self.stmts + 1
  let rows = self.tx.query(sql, params)
  let out : Array[Row] = []
  for r in rows {
    out.push(to_row(r))
  }
  out
}

///|
async fn Sql::x(
  self : Sql,
  sql : String,
  params : Array[@driver.SqlValue],
) -> Int64 {
  self.stmts = self.stmts + 1
  self.tx.execute(sql, params).rows_affected
}

///|
fn qi(name : String) -> String {
  "\"" + name + "\""
}

///|
/// Row lock strengths used by the prototype. Write intent uses `FOR NO KEY UPDATE`, the lock a
/// plain non-key `UPDATE` takes, so that results match what set-level SQL pushdown would do.
const LOCK_NONE : String = ""

///|
const LOCK_SHARE : String = " FOR SHARE"

///|
const LOCK_WRITE : String = " FOR NO KEY UPDATE"

///|
async fn Sql::fetch(
  self : Sql,
  ent : EntityDecl,
  id : String,
  lock : String,
) -> Row? {
  let rows = self.q(
    "SELECT * FROM " + qi(ent.table) + " WHERE id = $1" + lock,
    [vtext(id)],
  )
  if rows.length() == 0 {
    None
  } else {
    Some(rows[0])
  }
}

///|
/// Inserts a full row image. Returns `false` when `conflict_cols` is non-empty and a row with
/// the same key already exists (`ON CONFLICT DO NOTHING`).
async fn Sql::insert(
  self : Sql,
  ent : EntityDecl,
  row : Row,
  conflict_cols : Array[String],
) -> Bool {
  let names : Array[String] = []
  let marks : Array[String] = []
  let params : Array[@driver.SqlValue] = []
  for k, v in row {
    names.push(qi(k))
    params.push(v)
    marks.push("$" + params.length().to_string())
  }
  let mut sql = "INSERT INTO " +
    qi(ent.table) +
    " (" +
    names.join(", ") +
    ") VALUES (" +
    marks.join(", ") +
    ")"
  if conflict_cols.length() > 0 {
    sql = sql +
      " ON CONFLICT (" +
      conflict_cols.map(qi).join(", ") +
      ") DO NOTHING"
  }
  self.x(sql, params) > 0L
}

///|
/// Updates columns of one row and bumps its version. `expect_version` adds a version CAS.
async fn Sql::update(
  self : Sql,
  ent : EntityDecl,
  id : String,
  sets : Array[(String, @driver.SqlValue)],
  expect_version~ : Int64? = None,
) -> Int64 {
  let params : Array[@driver.SqlValue] = []
  let parts : Array[String] = []
  for s in sets {
    params.push(s.1)
    parts.push(qi(s.0) + " = $" + params.length().to_string())
  }
  parts.push("version = version + 1")
  params.push(vtext(id))
  let mut sql = "UPDATE " +
    qi(ent.table) +
    " SET " +
    parts.join(", ") +
    " WHERE id = $" +
    params.length().to_string()
  match expect_version {
    Some(v) => {
      params.push(vint(v))
      sql = sql + " AND version = $" + params.length().to_string()
    }
    None => ()
  }
  self.x(sql, params)
}

///|
fn ddl_type(t : ColType) -> String {
  match t {
    TInt => "BIGINT"
    TText => "TEXT"
    TBool => "BOOLEAN"
  }
}

///|
/// Creates one table per entity: `id TEXT PRIMARY KEY`, `version BIGINT`, declared columns,
/// a unique index for the natural key, declared foreign keys and indexes.
async fn ddl(db : &@driver.DatabaseDriver, sql : String) -> Unit {
  let _ = db.execute(sql, []) catch {
    e => {
      println("DDL FAILED: " + sql + " -- " + err_text(e))
      raise e
    }
  }
}

///|
async fn create_tables(
  db : &@driver.DatabaseDriver,
  model : Model,
) -> Unit {
  for ent in model.entities {
    let cols : Array[String] = [
      "id TEXT PRIMARY KEY", "version BIGINT NOT NULL DEFAULT 0",
    ]
    for cd in ent.cols {
      let mut line = qi(cd.name) + " " + ddl_type(cd.ty)
      if !cd.nullable {
        line = line + " NOT NULL"
      }
      cols.push(line)
    }
    for fk in ent.references {
      match model.entity(fk.1) {
        Some(target) =>
          cols.push(
            "FOREIGN KEY (" +
            qi(fk.0) +
            ") REFERENCES " +
            qi(target.table) +
            " (id)",
          )
        None => ()
      }
    }
    ddl(db, "CREATE TABLE " + qi(ent.table) + " (" + cols.join(", ") + ")")
    if ent.unique_key.length() > 0 {
      ddl(
        db,
        "CREATE UNIQUE INDEX " +
        qi(ent.table + "_nk") +
        " ON " +
        qi(ent.table) +
        " (" +
        ent.unique_key.map(qi).join(", ") +
        ")",
      )
    }
    let mut n = 0
    for idx in ent.indexes {
      n = n + 1
      ddl(
        db,
        "CREATE INDEX " +
        qi(ent.table + "_ix" + n.to_string()) +
        " ON " +
        qi(ent.table) +
        " (" +
        idx.map(qi).join(", ") +
        ")",
      )
    }
  }
}

///|
async fn truncate_tables(
  db : &@driver.DatabaseDriver,
  model : Model,
) -> Unit {
  let names : Array[String] = []
  for ent in model.entities {
    names.push(qi(ent.table))
  }
  ddl(db, "TRUNCATE " + names.join(", ") + " CASCADE")
}
