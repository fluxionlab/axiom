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
        message="none of the schemas of the search_path (\{path}) is there, or may be used by this user, so that there is nowhere to make a table: make the schema (CREATE SCHEMA), or set the search_path to one that is there for all connections of the application, in their address (?options=-c%20search_path%3Dname) or by ALTER ROLE or ALTER DATABASE … SET search_path",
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
/// Why nothing is to be made or read in the own schema of these sessions, if anything speaks against
/// it: it has no table of the framework, and one further on in the `search_path` has. That may be
/// another application, and this one be `new`, or it may be this one, whose sessions have got another
/// schema of their own: the default `search_path` begins with the name of the user, and it is enough
/// that somebody makes a schema of that name. So one that is to be installed, a `new` one, is refused
/// too if its schema is not written out in the `search_path`. Raises as `own_schema`.
pub async fn tables_further_on(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  new~ : Bool,
) -> String? raise @driver.DriverError {
  let own = own_schema(query)
  let names = @core.framework_table_names.map(name => "'\{name}'").join(", ")
  let rows = query(
    "SELECT s.name::text, current_setting('search_path'), CASE WHEN strpos(current_setting('search_path'), '$user') > 0 AND current_schema() = current_user THEN 1 ELSE 0 END " +
    "FROM unnest(current_schemas(false)) WITH ORDINALITY AS s(name, nr) " +
    "WHERE EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = s.name AND c.relkind IN ('r', 'p') AND c.relname IN (\{names})) " +
    "ORDER BY s.nr LIMIT 1",
    [],
  )
  guard rows is [row, ..] &&
    row.get_at(0) is Some(Text(there)) &&
    row.get_at(1) is Some(Text(path)) &&
    there != own &&
    (!new || row.get_at(2) == Some(Int(1L))) else {
    return None
  }
  Some(
    "The sessions of this application have the schema '\{own}' for their own, the first in the search_path (\{path}) that is there. It has no table of the framework, and '\{there}', which is further on, has. If those are the tables of this application, let the search_path of all its connections begin with '\{there}'. If it is to have tables of its own in '\{own}', let the search_path begin with that name, written out, and install it (`install=true`, or `setup_with_mode` with `Install`)",
  )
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
