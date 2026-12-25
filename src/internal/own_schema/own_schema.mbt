// An application on PostgreSQL has the schema that its sessions make tables in: the first of their
// `search_path` that is there, which `current_schema()` tells. What the framework asks the system
// tables is asked of that schema alone. A table of the same name in a schema further on in the
// `search_path` is another application's, although a statement with the bare name finds it as long as
// there is none in the own one.

///|
/// The own schema of the sessions that `query` asks. Without one there is nowhere to make a table,
/// and nothing that is asked of the system tables has an answer.
pub async fn own_schema(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> String raise @driver.DriverError {
  let rows = query(
    "SELECT current_schema()::text, current_setting('search_path')",
    [],
  )
  match rows {
    [row, ..] if row.get_at(0) is Some(Text(name)) => name
    [row, ..] => {
      let path = row.get_at(1).bind(@driver.SqlValue::as_text).unwrap_or("")
      raise @driver.DriverError::QueryFailed(
        sqlstate=Some("3F000"),
        message="none of the schemas of the search_path (\{path}) is there, or may be used by this user",
      )
    }
    [] =>
      raise @driver.DriverError::QueryFailed(
        sqlstate=None,
        message="the database does not say which schema its sessions make tables in",
      )
  }
}

///|
/// The advisory lock that `key` is for the application of these sessions. PostgreSQL has one space of
/// advisory locks in a database, and two applications in it do not wait for each other. In the
/// schema `public` the lock is `key` itself.
pub async fn own_lock_key(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  key : Int64,
) -> Int64 raise @driver.DriverError {
  match own_schema(query) {
    "public" => key
    name => {
      let digits = @core.sha256_hex("axiom:schema:\{key}:\{name}").to_array()
      let mut own = 0L
      for digit in digits[:16] {
        let value = if digit <= '9' {
          digit.to_int() - '0'.to_int()
        } else {
          digit.to_int() - 'a'.to_int() + 10
        }
        own = (own << 4) | value.to_int64()
      }
      own
    }
  }
}
