///|
/// `Tables::stop_of`. The text of the database is never passed on: it may have a value in it.
fn stop_for(tables : Tables, error : @driver.DriverError) -> @run.Stop {
  match error {
    UniqueViolation(constraint~, message~) =>
      tables.key_that_broke(constraint.unwrap_or(message))
    ForeignKeyViolation(message~) => tables.reference_that_broke(message)
    CheckViolation(constraint~, ..) =>
      match tables.check_that_broke(constraint) {
        Some((entity, check)) => Refused(check.or_refuse, at=entity, about=None)
        None if tables.apart_out_of_order(constraint) is Some(stop) => stop
        None =>
          Broken(
            "the database refused a row by \{tables.known_name(constraint)}",
          )
      }
    NotNullViolation(column~, ..) =>
      Broken(
        "the database has no value for a column that must have one: \{tables.known_name(column)}",
      )
    RetryableConflict(..) => Again("another transaction stood in the way")
    ConnectionBusy(_) => Again("the connection was busy for too long")
    ConnectionFailed(_) | Closed => Again("the connection was lost")
    error if error.lost_connection() => Again("the connection was lost")
    // Two that may not overlap do. The driver tells the constraint only within the text.
    QueryFailed(sqlstate=Some("23P01"), message~) if tables.apart_that_broke(
        message,
      )
      is Some(stop) => stop
    // Five characters of the standard.
    QueryFailed(sqlstate=Some(state), ..) =>
      Broken("the database refused a statement with SQLSTATE \{state}")
    QueryFailed(..) => Broken("the database refused a statement")
    TransactionCapability(_) | Unsupported(_) =>
      Broken("the database cannot do what a statement asks")
  }
}

///|
/// A key of the application is refused with its own words. The first answer to the same request is
/// there by now, so whoever begins again finds it.
fn Tables::key_that_broke(self : Tables, told : String) -> @run.Stop {
  let told = told.trim().to_owned()
  let names = (quoted : String) => {
    told == bare(quoted) || told == "index '\{bare(quoted)}'"
  }
  for t in self.tables {
    for i, key in t.keys {
      // PostgreSQL tells the index, SQLite the columns, or the index where it has more in it.
      let listed = key.columns.map(c => {
        "\{bare(@names.table(t.name))}.\{bare(@names.column(c))}"
      })
      if names(@names.key_index(t.name, i)) || told == listed.join(", ") {
        return refused_by_key(t.name, key)
      }
    }
    if names(@names.primary_key(t.name)) || told == "\{t.name}.id" {
      return Broken(
        "a row of \{t.name} is born with an id that is there already",
      )
    }
  }
  if told.contains("once_key") {
    Again("the same request was done just now")
  } else {
    Broken("the database refused a row of the kernel that is there already")
  }
}

///|
fn refused_by_key(entity : String, key : @plan.KeyPlan) -> @run.Stop {
  Refused(
    key.or_refuse,
    at="\{entity}.key(\{key.columns.join(", ")})",
    about=None,
  )
}

///|
fn still_referenced(entity : String, column : String) -> @run.Stop {
  Refused(
    { code: "still_referenced", status: 409, },
    at="\{entity}.\{column}",
    about=None,
  )
}

///|
fn not_found(entity : String, column : String) -> @run.Stop {
  Refused(
    { code: "not_found", status: 404, },
    at="\{entity}.\{column}",
    about=None,
  )
}

///|
/// `land` has asked before whether every reference holds, so this is only for what came in between.
/// PostgreSQL tells the constraint in its text, whatever the language of that; SQLite tells nothing.
fn Tables::reference_that_broke(self : Tables, message : String) -> @run.Stop {
  for t in self.tables {
    for c in t.columns {
      if c.refers is Some(_) &&
        message.contains(@names.reference(t.name, c.name)) {
        return Again(
          "the row \{t.name}.\{c.name} points at was gone, or pointed at anew, just now",
        )
      }
    }
  }
  Again("a row was gone, or pointed at anew, just now")
}

///|
/// A name of a column or a constraint, if it is one that was declared.
fn Tables::known_name(self : Tables, told : String?) -> String {
  guard told is Some(told) else { return "a rule it does not name" }
  for t in self.tables {
    for c in t.columns {
      if told == c.name || told == bare(@names.erased_check(t.name, c.name)) {
        return "\{t.name}.\{c.name}"
      }
    }
  }
  "a rule of the kernel"
}
