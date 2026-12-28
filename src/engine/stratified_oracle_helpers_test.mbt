///|
async fn s112_reset_schema(pg : &@driver.DatabaseDriver) -> Unit {
  let _ = pg.execute("DROP SCHEMA public CASCADE", [])
  let _ = pg.execute("CREATE SCHEMA public", [])
}

///|
fn s112_row_map(rows : Array[@driver.SqlRow]) -> Map[String, @driver.SqlRow] {
  let m : Map[String, @driver.SqlRow] = Map([])
  for r in rows {
    match r.get("id") {
      Some(@driver.SqlValue::Text(id)) => m[id] = r
      _ => ()
    }
  }
  m
}

///|
fn s112_get_str(
  rows : Map[String, @driver.SqlRow],
  pk : String,
  col : String,
) -> String {
  match rows.get(pk) {
    Some(r) =>
      match r.get(col) {
        Some(@driver.SqlValue::Text(s)) => s
        _ => ""
      }
    None => ""
  }
}

///|
fn s112_get_int(
  rows : Map[String, @driver.SqlRow],
  pk : String,
  col : String,
) -> Int64 {
  match rows.get(pk) {
    Some(r) =>
      match r.get(col) {
        Some(@driver.SqlValue::Int(n)) => n
        _ => -999999L
      }
    None => -999999L
  }
}

///|
fn s112_get_bool(
  rows : Map[String, @driver.SqlRow],
  pk : String,
  col : String,
) -> Bool {
  match rows.get(pk) {
    Some(r) =>
      match r.get(col) {
        Some(@driver.SqlValue::Bool(b)) => b
        _ => false
      }
    None => false
  }
}

///|
fn s112_reached_cause_names(
  res : @engine.DispatchResult,
  transition_name : String,
  entity : String,
  row_id : String,
  target_state : String,
) -> Array[String] {
  let out : Array[String] = []
  for rc in res.reached_causes {
    if rc.transition_name == transition_name &&
      rc.entity == entity &&
      rc.row_id == row_id &&
      rc.target_state == target_state {
      out.push(rc.cause_name)
    }
  }
  out.sort_by(String::lexical_compare)
  out
}

///|
fn s112_assert_compile_needs_order(
  scenario_id : String,
  modules : Array[@ontology.SchemaModule],
) -> Unit raise {
  let mut ok = false
  try {
    let _ = @plan.compile_modules(modules)
  } catch {
    @plan.PlanError::CompileNeedsOrder(..) => ok = true
    _ => fail("\{scenario_id}: expected CompileNeedsOrder, got other PlanError")
  }
  if !ok {
    fail("\{scenario_id}: expected CompileNeedsOrder, but compile succeeded")
  }
}

///|
fn s112_assert_compile_rejected(
  scenario_id : String,
  modules : Array[@ontology.SchemaModule],
) -> Unit raise {
  let mut ok = false
  try {
    let _ = @plan.compile_modules(modules)
  } catch {
    @plan.PlanError::CompileNeedsOrder(..) =>
      fail("\{scenario_id}: expected CompileRejected, got CompileNeedsOrder")
    _ => ok = true
  }
  if !ok {
    fail("\{scenario_id}: expected CompileRejected, but compile succeeded")
  }
}

///|
async fn s112_run_pg_shuffles(
  pg : &@driver.DatabaseDriver,
  scenario_id : String,
  modules : Array[@ontology.SchemaModule],
  inter_name : String,
  seed_fn : async (@engine.Engine) -> Unit,
  input_fn : (Int64) -> @engine.DispatchInput,
  verify_fn : async (@engine.Engine, @engine.DispatchResult) -> Unit,
  shuffles~ : Int32 = 5,
) -> Unit {
  let plan = @plan.compile_modules(modules) catch {
    _ => fail("\{scenario_id}: unexpected compile error")
  }
  s112_reset_schema(pg)
  let eng = @engine.Engine::open(pg, plan)
  let truncate_sql = {
    let buf = StringBuilder()
    buf.write_string("TRUNCATE TABLE \"_Change_\", \"_DispatchReached_\"")
    for ent in plan.entities() {
      buf.write_string(", ")
      buf.write_string(@sql_compiler.quote_pg_ident(ent.name()))
    }
    buf.write_string(" CASCADE")
    buf.to_string()
  }
  for s = 0; s < shuffles; s = s + 1 {
    if s > 0 {
      let _ = pg.execute(truncate_sql, [])
    }
    seed_fn(eng)
    let inp = input_fn(s.to_int64() + 1L)
    let res = eng.dispatch(inter_name, input=inp) catch {
      err =>
        fail("\{scenario_id} (seed=\{s}): unexpected dispatch error: \{err}")
    }
    verify_fn(eng, res)
  }
}

///|
async fn s112_assert_pg_refused(
  pg : &@driver.DatabaseDriver,
  scenario_id : String,
  modules : Array[@ontology.SchemaModule],
  inter_name : String,
  expected_code : String,
  seed_fn : async (@engine.Engine) -> Unit,
  input_fn : (Int64) -> @engine.DispatchInput,
  shuffles~ : Int32 = 5,
) -> Unit {
  let plan = @plan.compile_modules(modules) catch {
    _ => fail("\{scenario_id}: unexpected compile error")
  }
  s112_reset_schema(pg)
  let eng = @engine.Engine::open(pg, plan)
  let truncate_sql = {
    let buf = StringBuilder()
    buf.write_string("TRUNCATE TABLE \"_Change_\", \"_DispatchReached_\"")
    for ent in plan.entities() {
      buf.write_string(", ")
      buf.write_string(@sql_compiler.quote_pg_ident(ent.name()))
    }
    buf.write_string(" CASCADE")
    buf.to_string()
  }
  for s = 0; s < shuffles; s = s + 1 {
    if s > 0 {
      let _ = pg.execute(truncate_sql, [])
    }
    seed_fn(eng)
    let inp = input_fn(s.to_int64() + 1L)
    let mut got_code : String? = None
    try {
      let _ = eng.dispatch(inter_name, input=inp)
    } catch {
      @engine.EngineError::Refused(code~) => got_code = Some(code)
      err =>
        fail(
          "\{scenario_id} (seed=\{s}): expected Refused(\{expected_code}), got \{err}",
        )
    }
    match got_code {
      Some(c) =>
        if c != expected_code {
          fail(
            "\{scenario_id} (seed=\{s}): expected Refused(\{expected_code}), got Refused(\{c})",
          )
        }
      None =>
        fail(
          "\{scenario_id} (seed=\{s}): expected Refused(\{expected_code}), but dispatch succeeded",
        )
    }
  }
}
