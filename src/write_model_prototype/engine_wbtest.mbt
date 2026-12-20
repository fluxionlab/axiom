///|
/// What the framework remembers about one fenced read of the decision.
priv struct FencedObs {
  entity : String
  id : String
  columns : Array[String]
  observed : Row?
}

///|
priv struct Report {
  mut status : String
  mut attempts : Int32
  mut decision_runs : Int32
  mut savepoint_rollbacks : Int32
  mut stmts : Int32
  mut isolation : String
  mut replayed : Bool
  /// Post-rule images of the rows the interaction appended (what the caller gets back).
  appended : Array[Row]
  /// Rows given birth by rules in the committed attempt.
  born : Array[NewRow]
  /// In-place decision re-runs (return-rows convention) whose outcome differed from the run
  /// they replaced.
  mut outcome_changes : Int32
}

///|
fn Report::new() -> Report {
  {
    status: "pending",
    attempts: 0,
    decision_runs: 0,
    savepoint_rollbacks: 0,
    stmts: 0,
    isolation: "",
    replayed: false,
    appended: [],
    born: [],
    outcome_changes: 0,
  }
}

///|
fn Report::show(self : Report) -> String {
  "\{self.status} attempts=\{self.attempts} decision_runs=\{self.decision_runs} savepoint_rollbacks=\{self.savepoint_rollbacks} statements=\{self.stmts}"
}

///|
priv struct NewRow {
  entity : String
  values : Row
}

///|
/// Value returned by a decision in the "return rows and outcome" calling convention.
priv struct Decision {
  outcome : String
  rows : Array[NewRow]
}

///|
/// Context handed to opaque decision code in both calling conventions. In the "return rows"
/// convention only the read methods are usable; `append` is rejected.
priv struct Ctx {
  model : Model
  interaction : InteractionDecl
  sql : Sql
  actor : Actor
  report : Report
  allow_append : Bool
  /// Entities written by rules this interaction fires directly (decides the read lock strength).
  write_entities : Array[String]
  obs : Array[FencedObs]
  lock_on_read : Bool
  mut appended : Int32
}

///|
fn project(row : Row, columns : Array[String]) -> Row {
  let out : Row = Map([])
  match row.get("id") {
    Some(v) => out["id"] = v
    None => ()
  }
  for col in columns {
    match row.get(col) {
      Some(v) => out[col] = v
      None => ()
    }
  }
  out
}

///|
fn same_projection(a : Row?, b : Row?, columns : Array[String]) -> Bool {
  match (a, b) {
    (None, None) => true
    (Some(x), Some(y)) => {
      for col in columns {
        let xv = x.get(col).unwrap_or(@driver.SqlValue::Null)
        let yv = y.get(col).unwrap_or(@driver.SqlValue::Null)
        if !value_eq(xv, yv) {
          return false
        }
      }
      true
    }
    _ => false
  }
}

///|
/// Guarding read of the declared columns of one row. Only the declared columns are returned, so
/// the decision cannot branch on a column it did not declare.
async fn Ctx::read_fenced(self : Ctx, entity : String, id : String) -> Row? {
  let mut declared : Array[String]? = None
  for gr in self.interaction.guard_reads {
    match gr {
      Fenced(entity=e, columns~) => if e == entity { declared = Some(columns) }
      Advisory(..) => ()
    }
  }
  guard declared is Some(columns) else {
    raise FootprintViolation(
      "interaction \{self.interaction.name} performs an undeclared fenced read of \{entity}",
    )
  }
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  let lock = if !self.lock_on_read {
    LOCK_NONE
  } else if self.write_entities.contains(entity) {
    LOCK_WRITE
  } else {
    LOCK_SHARE
  }
  let found = self.sql.fetch(ent, id, lock)
  let observed : Row? = match found {
    Some(r) => Some(project(r, columns))
    None => None
  }
  self.obs.push({ entity, id, columns, observed, })
  observed
}

///|
/// Read declared as advisory: full row, no lock, no re-assertion.
async fn Ctx::read_advisory(self : Ctx, entity : String, id : String) -> Row? {
  let mut declared = false
  for gr in self.interaction.guard_reads {
    match gr {
      Advisory(entity=e) => if e == entity { declared = true }
      Fenced(..) => ()
    }
  }
  if !declared {
    raise FootprintViolation(
      "interaction \{self.interaction.name} performs an undeclared advisory read of \{entity}",
    )
  }
  guard self.model.entity(entity) is Some(ent) else {
    raise Internal("unknown entity \{entity}")
  }
  self.sql.fetch(ent, id, LOCK_NONE)
}

///|
/// Footprint check for one appended row, and materialisation of rule-owned initial values.
/// This is the single place where what a decision writes is compared with its declaration.
fn check_and_complete_row(
  model : Model,
  interaction : InteractionDecl,
  nr : NewRow,
) -> (EntityDecl, Row) raise PrototypeError {
  if !interaction.appends.contains(nr.entity) {
    raise FootprintViolation(
      "interaction \{interaction.name} appended a \{nr.entity} row outside its declared footprint",
    )
  }
  guard model.entity(nr.entity) is Some(ent) else {
    raise Internal("unknown entity \{nr.entity}")
  }
  if nr.values.get("id") is None {
    raise Internal("appended \{nr.entity} row has no id")
  }
  let full : Row = Map([])
  for k, v in nr.values {
    if k == "id" {
      full[k] = v
      continue
    }
    match ent.col(k) {
      None => raise FootprintViolation("\{nr.entity} has no column '\{k}'")
      Some(cd) =>
        if cd.owner == ByRule {
          let birth_ok = match ent.state_graph {
            Some(g) =>
              g.column == k &&
              (match v {
                @driver.SqlValue::Text(s) => g.birth_states.contains(s)
                _ => false
              })
            None => false
          }
          if !birth_ok {
            raise FootprintViolation(
              "interaction \{interaction.name} tried to set rule-owned column \{nr.entity}.\{k}",
            )
          }
        }
    }
    full[k] = v
  }
  for cd in ent.cols {
    if full.get(cd.name) is None {
      if cd.owner == ByRule || cd.nullable {
        full[cd.name] = cd.initial
      } else {
        raise FootprintViolation(
          "appended \{nr.entity} row is missing decision-owned column '\{cd.name}'",
        )
      }
    }
  }
  full["version"] = vint(0L)
  (ent, full)
}

///|
fn full_initial_row(ent : EntityDecl, id : String) -> Row {
  let full : Row = Map([])
  full["id"] = vtext(id)
  full["version"] = vint(0L)
  for cd in ent.cols {
    full[cd.name] = cd.initial
  }
  full
}

///|
fn rule_fires(
  rule : Rule,
  entity : String,
  row : Row,
) -> Bool raise PrototypeError {
  if rule.trigger != entity {
    return false
  }
  match rule.when_ {
    Some(w) => eval_bool(w, { host: None, host_after: None, event: Some(row), })
    None => true
  }
}

///|
fn check_obs_fresh(
  obs : Array[FencedObs],
  entity : String,
  id : String,
  current : Row?,
) -> Unit raise PrototypeError {
  for o in obs {
    if o.entity == entity && o.id == id {
      if !same_projection(o.observed, current, o.columns) {
        raise StaleGuardRead(
          "\{entity} '\{id}' changed after the decision read it",
        )
      }
    }
  }
}

///|
/// Applies every rule fired by one appended (or rule-born) row, in declaration order.
async fn apply_rules(
  model : Model,
  sql : Sql,
  actor : Actor,
  obs : Array[FencedObs],
  entity : String,
  row : Row,
) -> Unit {
  guard model.entity(entity) is Some(trig_e) else {
    raise Internal("unknown entity \{entity}")
  }
  let row_id = row_text(row, "id")
  for rule in model.rules {
    if !rule_fires(rule, entity, row) {
      continue
    }
    guard model.entity(rule.host) is Some(host_e) else {
      raise Internal("unknown host \{rule.host}")
    }
    match rule.target {
      ById(event_col~, birth~) => {
        let host_id = row_text(row, event_col)
        if birth {
          let _ = sql.insert(host_e, full_initial_row(host_e, host_id), ["id"])
        }
        let host = match sql.fetch(host_e, host_id, LOCK_WRITE) {
          Some(h) => h
          None => raise BusinessAbort(rule.missing_code)
        }
        check_obs_fresh(obs, rule.host, host_id, Some(host))
        let env : ExprEnv = {
          host: Some(host),
          host_after: None,
          event: Some(row),
        }
        for g in rule.guards {
          if !eval_bool(g.cond, env) {
            raise BusinessAbort(g.code)
          }
        }
        let after : Row = Map([])
        for k, v in host {
          after[k] = v
        }
        let sets : Array[(String, @driver.SqlValue)] = []
        for p in rule.patch {
          let v = eval_expr(p.1, env)
          sets.push((p.0, v))
          after[p.0] = v
        }
        after["version"] = vint(row_int(host, "version") + 1L)
        let _ = sql.update(host_e, host_id, sets)
        let env_after : ExprEnv = {
          host: Some(host),
          host_after: Some(after),
          event: Some(row),
        }
        if rule.write_back.length() > 0 {
          let back : Array[(String, @driver.SqlValue)] = []
          for wb in rule.write_back {
            let v = eval_expr(wb.1, env_after)
            back.push((wb.0, v))
            row[wb.0] = v
          }
          let _ = sql.update(trig_e, row_id, back)
        }
        actor.at("rule:" + rule.name)
        for b in rule.births {
          guard model.entity(b.entity) is Some(born_e) else {
            raise Internal("unknown born entity \{b.entity}")
          }
          let born_id = match eval_expr(b.id, env_after) {
            @driver.SqlValue::Text(s) => s
            _ => raise Internal("birth id must be text")
          }
          let born = full_initial_row(born_e, born_id)
          for v in b.values {
            born[v.0] = eval_expr(v.1, env_after)
          }
          let _ = sql.insert(born_e, born, [])
          sql.born.push({ entity: b.entity, values: born, })
          apply_rules(model, sql, actor, obs, b.entity, born)
        }
      }
      SetWhere(host_fk~, event_key~, where_~, ..) => {
        let params : Array[@driver.SqlValue] = []
        let parts : Array[String] = []
        for p in rule.patch {
          parts.push(qi(p.0) + " = " + expr_to_sql(p.1, row, params))
        }
        parts.push("version = version + 1")
        let pred = expr_to_sql(where_, row, params)
        params.push(row.get(event_key).unwrap_or(@driver.SqlValue::Null))
        let stmt = "UPDATE " +
          qi(host_e.table) +
          " SET " +
          parts.join(", ") +
          " WHERE " +
          qi(host_fk) +
          " = $" +
          params.length().to_string() +
          " AND " +
          pred
        let n = sql.x(stmt, params)
        actor.note("rule \{rule.name} moved \{n} row(s)")
        actor.at("rule:" + rule.name)
      }
    }
  }
}

///|
/// Inserts one appended row (after the footprint check) and applies the rules it fires.
/// Returns `false` when the row is a replay of an existing natural key.
async fn insert_and_fold(
  model : Model,
  interaction : InteractionDecl,
  sql : Sql,
  actor : Actor,
  obs : Array[FencedObs],
  nr : NewRow,
) -> (Bool, Row) {
  let (ent, full) = check_and_complete_row(model, interaction, nr)
  let inserted = sql.insert(ent, full, ent.unique_key)
  if !inserted {
    actor.note("append of \{nr.entity} is a replay of an existing natural key")
    return (false, full)
  }
  apply_rules(model, sql, actor, obs, nr.entity, full)
  (true, full)
}

///|
/// Immediate append of the "restricted write context" calling convention: the row is inserted
/// and its rules are applied before the call returns the post-rule image.
async fn Ctx::append(self : Ctx, entity : String, values : Row) -> Row {
  if !self.allow_append {
    raise FootprintViolation(
      "a decision in the return-rows convention has no write API",
    )
  }
  if self.appended == 0 {
    self.actor.at("decided")
  }
  self.appended = self.appended + 1
  let (inserted, full) = insert_and_fold(
    self.model,
    self.interaction,
    self.sql,
    self.actor,
    self.obs,
    { entity, values, },
  )
  if !inserted {
    self.report.replayed = true
  }
  full
}

///|
fn direct_write_entities(
  model : Model,
  interaction : InteractionDecl,
) -> Array[String] {
  let out : Array[String] = []
  for r in model.rules {
    if interaction.appends.contains(r.trigger) && !out.contains(r.host) {
      out.push(r.host)
    }
  }
  out
}

///|
fn check_outcome(
  interaction : InteractionDecl,
  outcome : String,
) -> Unit raise PrototypeError {
  if !interaction.outcomes.contains(outcome) {
    raise FootprintViolation(
      "interaction \{interaction.name} returned undeclared outcome '\{outcome}'",
    )
  }
}

///|
priv enum Isolation {
  RC
  SER
}

///|
fn Isolation::level(self : Isolation) -> @driver.IsolationLevel {
  match self {
    RC => @driver.IsolationLevel::ReadCommitted
    SER => @driver.IsolationLevel::Serializable
  }
}

///|
fn Isolation::tag(self : Isolation) -> String {
  match self {
    RC => "RC"
    SER => "SER"
  }
}

///|
/// Runs `body` in a transaction of the given isolation level with a bounded retry loop on
/// retryable conflicts (serialization failure, deadlock). `body` returns the committed outcome.
async fn run_transaction(
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  report : Report,
  declared_aborts : Array[String],
  body : async (Sql) -> String,
) -> Unit {
  for ;; {
    if report.attempts > 0 {
      actor.retry_gate()
    }
    report.attempts = report.attempts + 1
    let tx = db.begin_transaction(isolation.level())
    let sql : Sql = { tx, stmts: 0, born: [], }
    let result : Result[String, Error] = try {
      actor.pid = backend_pid(tx)
      report.isolation = show_isolation(tx)
      actor.note("attempt \{report.attempts} isolation=\{report.isolation}")
      actor.at("begin")
      let outcome = body(sql)
      actor.at("written")
      db.commit(tx)
      Ok(outcome)
    } catch {
      e => Err(e)
    }
    report.stmts = report.stmts + sql.stmts
    match result {
      Ok(outcome) => {
        for b in sql.born {
          report.born.push(b)
        }
        report.status = if report.replayed {
          "committed:replayed"
        } else {
          "committed:" + outcome
        }
        return
      }
      Err(e) => {
        db.rollback(tx) catch {
          _ => ()
        }
        match e {
          BusinessAbort(code) => {
            report.status = if declared_aborts.contains(code) {
              "aborted:" + code
            } else {
              "failed:undeclared abort code " + code
            }
            return
          }
          @driver.DriverError::RetryableConflict(sqlstate~, ..) => {
            actor.note(
              "retryable conflict sqlstate=\{sqlstate.unwrap_or("?")}, transaction rolled back",
            )
            if report.attempts >= 6 {
              report.status = "failed:retry budget exhausted"
              return
            }
            continue
          }
          FootprintViolation(msg) => {
            report.status = "failed:footprint violation: " + msg
            return
          }
          other => {
            report.status = "failed:" + err_text(other)
            return
          }
        }
      }
    }
  }
}

///|
fn all_aborts(interaction : InteractionDecl) -> Array[String] {
  let out : Array[String] = []
  for a in interaction.decision_aborts {
    out.push(a)
  }
  for a in interaction.rule_aborts {
    out.push(a)
  }
  out
}

///|
/// Dispatch in the "return rows and outcome" calling convention.
///
/// 1. Run the decision with unlocked reads; it returns an outcome and rows, having written nothing.
/// 2. Check the whole returned footprint in one place.
/// 3. Lock every existing rule target and every fenced row in canonical `(entity, id)` order.
/// 4. Re-assert the fenced reads under those locks; when one is stale, re-run the decision in
///    place (no rollback: nothing has been written) and repeat from 2.
/// 5. Insert the rows and apply the rules they fire.
async fn dispatch_returning(
  model : Model,
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  interaction_name : String,
  payload : Row,
  decision : async (Ctx, Row) -> Decision,
  prelock~ : Bool = true,
  fenced_write~ : Bool = false,
  static_lock~ : Bool = false,
  lock_reads_first~ : Bool = false,
) -> Report {
  let report = Report::new()
  guard model.interaction(interaction_name) is Some(interaction) else {
    report.status = "failed:unknown interaction"
    actor.finish(report.show())
    return report
  }
  let write_entities = direct_write_entities(model, interaction)
  run_transaction(db, isolation, actor, report, all_aborts(interaction), async fn(
    sql,
  ) {
    let mut ctx : Ctx = {
      model,
      interaction,
      sql,
      actor,
      report,
      allow_append: false,
      write_entities,
      obs: [],
      // `lock_reads_first`: fenced reads take their lock when the decision first reads, so
      // nothing can commit between the read and the lock.
      lock_on_read: lock_reads_first,
      appended: 0,
    }
    report.decision_runs = report.decision_runs + 1
    let mut d = decision(ctx, payload)
    actor.at("decided")
    let mut rounds = 0
    for ;; {
      rounds = rounds + 1
      if rounds > 4 {
        raise Internal("guarding reads did not stabilise")
      }
      check_outcome(interaction, d.outcome)
      let completed : Array[(EntityDecl, Row)] = []
      for nr in d.rows {
        completed.push(check_and_complete_row(model, interaction, nr))
      }
      if !prelock {
        break
      }
      // Lock set: write intent on rule targets, share on other fenced rows.
      let locks : Array[(String, String, String)] = []
      // Rows that a rule may create by key: created here, in the same canonical order, so that
      // the wait on a concurrent creator of the same row is ordered like the row locks.
      let births_by_key : Array[String] = []
      for pair in completed {
        let (ent, full) = pair
        for rule in model.rules {
          if rule_fires(rule, ent.name, full) {
            match rule.target {
              ById(event_col~, birth~) => {
                let host_id = row_text(full, event_col)
                locks.push((rule.host, host_id, LOCK_WRITE))
                if birth {
                  births_by_key.push(rule.host + "/" + host_id)
                }
              }
              SetWhere(..) => ()
            }
          }
        }
      }
      for o in ctx.obs {
        let mut covered = false
        for l in locks {
          if l.0 == o.entity && l.1 == o.id {
            covered = true
          }
        }
        if !covered {
          // `static_lock`: the strength is decided by what the interaction can write (its
          // declaration), not by what this run of the decision happened to return.
          let strong = fenced_write ||
            (static_lock && write_entities.contains(o.entity))
          locks.push(
            (o.entity, o.id, if strong { LOCK_WRITE } else { LOCK_SHARE }),
          )
        }
      }
      // Canonical lock order: entity declaration order (anchors are declared before the
      // entities whose sets they serialise), then id.
      fn rank(entity : String) -> Int32 {
        for idx = 0; idx < model.entities.length(); idx = idx + 1 {
          if model.entities[idx].name == entity {
            return idx
          }
        }
        model.entities.length()
      }

      locks.sort_by(fn(a, b) {
        let ra = rank(a.0)
        let rb = rank(b.0)
        if ra != rb {
          ra.compare(rb)
        } else {
          a.1.compare(b.1)
        }
      })
      let images : Map[String, Row?] = Map([])
      for l in locks {
        let key = l.0 + "/" + l.1
        if images.contains(key) {
          continue
        }
        guard model.entity(l.0) is Some(ent) else {
          raise Internal("unknown entity \{l.0}")
        }
        if births_by_key.contains(key) {
          let _ = sql.insert(ent, full_initial_row(ent, l.1), ["id"])
        }
        images[key] = sql.fetch(ent, l.1, l.2)
      }
      actor.at("locked")
      let mut stale = false
      for o in ctx.obs {
        let current : Row? = images.get(o.entity + "/" + o.id).unwrap_or(None)
        if !same_projection(o.observed, current, o.columns) {
          stale = true
        }
      }
      if !stale {
        break
      }
      actor.note("fenced read stale under lock: decision re-run in place")
      ctx = {
        model,
        interaction,
        sql,
        actor,
        report,
        allow_append: false,
        write_entities,
        obs: [],
        lock_on_read: true,
        appended: 0,
      }
      report.decision_runs = report.decision_runs + 1
      let before = d.outcome
      d = decision(ctx, payload)
      if d.outcome != before {
        report.outcome_changes = report.outcome_changes + 1
      }
      if actor.yield_on_rerun {
        actor.at("decided")
      }
    }
    if fenced_write {
      // Re-assertion that leaves a trace: every fenced row is modified (version bump), so a
      // Serializable transaction that later touches the row fails instead of proceeding on a
      // snapshot taken before this transaction's rows existed.
      for o in ctx.obs {
        guard model.entity(o.entity) is Some(ent) else {
          raise Internal("unknown entity \{o.entity}")
        }
        let _ = sql.update(ent, o.id, [])
      }
      actor.note("fenced rows written (version bump)")
    }
    report.appended.clear()
    for nr in d.rows {
      let (inserted, image) = insert_and_fold(
        model,
        interaction,
        sql,
        actor,
        ctx.obs,
        nr,
      )
      if !inserted {
        report.replayed = true
      } else {
        report.appended.push(image)
      }
    }
    d.outcome
  })
  actor.finish(report.show())
  report
}

///|
/// Dispatch in the "restricted write context" calling convention. Appends are executed
/// immediately. A stale fenced read is only discovered when a rule locks its host, after rows
/// have been written, so the framework rolls back to a savepoint and re-runs the decision with
/// locking reads.
async fn dispatch_context(
  model : Model,
  db : &@driver.DatabaseDriver,
  isolation : Isolation,
  actor : Actor,
  interaction_name : String,
  payload : Row,
  decision : async (Ctx, Row) -> String,
  pessimistic~ : Bool = false,
) -> Report {
  let report = Report::new()
  guard model.interaction(interaction_name) is Some(interaction) else {
    report.status = "failed:unknown interaction"
    actor.finish(report.show())
    return report
  }
  let write_entities = direct_write_entities(model, interaction)
  run_transaction(db, isolation, actor, report, all_aborts(interaction), async fn(
    sql,
  ) {
    sql.tx.savepoint("decision")
    sql.stmts = sql.stmts + 1
    let mut lock_on_read = pessimistic
    let mut outcome = ""
    for ;; {
      let ctx : Ctx = {
        model,
        interaction,
        sql,
        actor,
        report,
        allow_append: true,
        write_entities,
        obs: [],
        lock_on_read,
        appended: 0,
      }
      report.decision_runs = report.decision_runs + 1
      let attempt : Result[String, Error] = try {
        let o = decision(ctx, payload)
        if ctx.appended == 0 {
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
            "fenced read stale after rows were written: rollback to savepoint, decision re-run with locking reads",
          )
          sql.tx.rollback_to_savepoint("decision")
          sql.born.clear()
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
    check_outcome(interaction, outcome)
    outcome
  })
  actor.finish(report.show())
  report
}

///|
/// Marks a decision that performs no read at all. Decisions are async functions; this is the
/// only suspension point of such a decision.
async fn no_reads() -> Unit {
  @async.pause()
}
