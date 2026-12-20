///|
/// Declaration of an interaction in the transaction-function shape: the opaque body performs
/// every write through `TxCtx` operations. Its footprint is a set of `(entity, kind)` pairs and
/// its guarding reads are declared per entity; both are enforced when the operations run.
priv struct TxDecl {
  name : String
  /// `(entity, "create" | "update")`.
  footprint : Array[(String, String)]
  fenced_entities : Array[String]
  outcomes : Array[String]
  aborts : Array[String]
}

///|
priv struct TxCtx {
  model : Model
  decl : TxDecl
  sql : Sql
  actor : Actor
  lock_on_read : Bool
  /// Version of every row read through `read_fenced`, keyed by `entity/id`.
  versions : Map[String, Int64]
  mut writes : Int32
}

///|
fn TxCtx::require(
  self : TxCtx,
  entity : String,
  kind : String,
) -> Unit raise PrototypeError {
  for f in self.decl.footprint {
    if f.0 == entity && f.1 == kind {
      return
    }
  }
  raise FootprintViolation(
    "transaction function \{self.decl.name} attempted an undeclared \{kind} of \{entity}",
  )
}

///|
/// Guarding read of one row (the "row with a version" kind). The row's version is remembered and
/// re-asserted by every later `update` of that row.
async fn TxCtx::read_fenced(self : TxCtx, entity : String, id : String) -> Row? {
  if !self.decl.fenced_entities.contains(entity) {
    raise FootprintViolation(
      "transaction function \{self.decl.name} performs an undeclared fenced read of \{entity}",
    )
  }
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  let mut writes_entity = false
  for f in self.decl.footprint {
    if f.0 == entity && f.1 == "update" {
      writes_entity = true
    }
  }
  let lock = if !self.lock_on_read {
    LOCK_NONE
  } else if writes_entity {
    LOCK_WRITE
  } else {
    LOCK_SHARE
  }
  let found = self.sql.fetch(ent, id, lock)
  match found {
    Some(r) => self.versions[entity + "/" + id] = row_int(r, "version")
    None => ()
  }
  found
}

///|
async fn TxCtx::before_write(self : TxCtx) -> Unit {
  if self.writes == 0 {
    self.actor.at("decided")
  }
  self.writes = self.writes + 1
}

///|
/// Creates a row. Returns `false` when the entity has a natural key and the key already exists.
async fn TxCtx::create(self : TxCtx, entity : String, values : Row) -> Bool {
  self.require(entity, "create")
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  self.before_write()
  let full = full_initial_row(ent, row_text(values, "id"))
  for k, v in values {
    full[k] = v
  }
  let key = if ent.unique_key.length() > 0 { ent.unique_key } else { ["id"] }
  self.sql.insert(ent, full, key)
}

///|
/// Updates a row previously obtained through `read_fenced`, with the expectation that its
/// version is unchanged. Fails closed when the row was not read first.
async fn TxCtx::update(
  self : TxCtx,
  entity : String,
  id : String,
  sets : Row,
) -> Unit {
  self.require(entity, "update")
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  let key = entity + "/" + id
  guard self.versions.get(key) is Some(version) else {
    raise FootprintViolation(
      "transaction function \{self.decl.name} updates \{entity} '\{id}' without a guarding read",
    )
  }
  self.before_write()
  let pairs : Array[(String, @driver.SqlValue)] = []
  for k, v in sets {
    pairs.push((k, v))
  }
  let n = self.sql.update(ent, id, pairs, expect_version=Some(version))
  if n == 0L {
    raise StaleGuardRead("\{entity} '\{id}' changed after the function read it")
  }
  self.versions[key] = version + 1L
}

///|
/// NEGATIVE CONTROL ONLY: an update with no expectation, i.e. what a hand-written handler does
/// when it forgets the compare-and-set.
async fn TxCtx::update_without_expectation(
  self : TxCtx,
  entity : String,
  id : String,
  sets : Row,
) -> Unit {
  self.require(entity, "update")
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  self.before_write()
  let pairs : Array[(String, @driver.SqlValue)] = []
  for k, v in sets {
    pairs.push((k, v))
  }
  let _ = self.sql.update(ent, id, pairs)
}

///|
/// Dispatch of a transaction function. A failed version expectation is discovered after rows
/// may have been written, so the framework rolls back to a savepoint and re-runs the body with
/// locking reads.
async fn dispatch_tx(
  model : Model,
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  decl : TxDecl,
  payload : Row,
  body : async (TxCtx, Row) -> String,
  pessimistic~ : Bool = false,
) -> Report {
  let report = Report::new()
  run_transaction(db, isolation, actor, report, decl.aborts, async fn(sql) {
    sql.tx.savepoint("body")
    sql.stmts = sql.stmts + 1
    let mut lock_on_read = pessimistic
    let mut outcome = ""
    for ;; {
      let ctx : TxCtx = {
        model,
        decl,
        sql,
        actor,
        lock_on_read,
        versions: Map([]),
        writes: 0,
      }
      report.decision_runs = report.decision_runs + 1
      let attempt : Result[String, Error] = try {
        let o = body(ctx, payload)
        if ctx.writes == 0 {
          actor.at("decided")
        }
        Ok(o)
      } catch {
        e => Err(e)
      }
      match attempt {
        Ok(o) => {
          outcome = o
          break
        }
        Err(StaleGuardRead(_)) => {
          actor.note(
            "version expectation failed: rollback to savepoint, body re-run with locking reads",
          )
          sql.tx.rollback_to_savepoint("body")
          sql.stmts = sql.stmts + 1
          report.savepoint_rollbacks = report.savepoint_rollbacks + 1
          report.replayed = false
          lock_on_read = true
          if report.decision_runs > 4 {
            raise Internal("guarding reads did not stabilise")
          }
        }
        Err(e) => raise e
      }
    }
    if !decl.outcomes.contains(outcome) && outcome != "replayed" {
      raise FootprintViolation(
        "transaction function \{decl.name} returned undeclared outcome '\{outcome}'",
      )
    }
    if outcome == "replayed" {
      report.replayed = true
    }
    outcome
  })
  actor.finish(report.show())
  report
}
