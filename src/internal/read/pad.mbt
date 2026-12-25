// What `internal/land` and `internal/run` will answer once their bodies are written: how a name
// stands in a statement, how a value goes there and comes back, what an error of the database means.
// It goes by the tables that `internal/land` makes. When those are merged this file goes.

///|
fn quoted(name : String) -> String {
  "\"\{name.replace_all(old="\"", new="\"\"")}\""
}

///|
/// The table of an entity.
fn table(entity : String) -> String {
  quoted(entity)
}

///|
/// The column of an entity as its author named it, or `id`.
fn column(name : String) -> String {
  quoted(name)
}

///|
/// How often the row was changed.
let version : String = "\"_version\""

///|
/// The type of a parameter, said each time: PostgreSQL cannot tell it where the parameter is only
/// asked whether it is null, and refuses the statement.
fn typed(
  dialect : @driver.Dialect,
  ty : @plan.TypePlan,
  placeholder : String,
) -> String {
  match dialect {
    Sqlite => placeholder
    Postgres =>
      match ty.bare() {
        Int | Time | Span | Decimal(_, _) => "\{placeholder}::bigint"
        Bool => "\{placeholder}::boolean"
        _ => "\{placeholder}::text"
      }
  }
}

///|
/// A value as it is written. It says what does not fit and never the value.
fn bound(
  ty : @plan.TypePlan,
  value : @plan.Value,
) -> @driver.SqlValue raise @run.Stop {
  match (ty.bare(), value) {
    (_, Null) => Null
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), Text(s)) => Text(s)
    (Int | Time | Span | Decimal(_, _), Int(n)) => Int(n)
    (Bool, Bool(b)) => Bool(b)
    (List(t), Many(all)) => {
      guard t.bare() is (Id(_) | Text(_, _) | OneOf(_)) else {
        raise @run.Broken("a list of this type is not an argument yet")
      }
      let out = []
      for x in all {
        guard x is Text(s) else {
          raise @run.Broken("a value of another type than was declared")
        }
        out.push(Json::string(s))
      }
      Text(@text.json_text(Json::array(out)))
    }
    _ => raise @run.Broken("a value of another type than was declared")
  }
}

///|
/// A value as it was read.
fn value_of(
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise @run.Stop {
  match (ty.bare(), value) {
    (_, Null) => Null
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), Text(s)) => Text(s)
    (Int | Time | Span | Decimal(_, _), Int(n)) => Int(n)
    (Bool, v) if v.as_bool() is Some(b) => Bool(b)
    _ => raise @run.Broken("a column of a type that is not read yet")
  }
}

///|
/// What the database says may quote a value, so only its code is told.
fn stop_of(error : @driver.DriverError) -> @run.Stop {
  match error {
    RetryableConflict(sqlstate~, ..) =>
      Again("the database: \{sqlstate.unwrap_or("conflict")}")
    ConnectionFailed(_) | ConnectionBusy(_) => Again("the connection was lost")
    QueryFailed(sqlstate~, ..) =>
      Broken("the database: \{sqlstate.unwrap_or("a statement failed")}")
    _ => Broken("the database has refused a read")
  }
}
