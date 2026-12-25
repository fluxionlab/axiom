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
/// Whether the `search_path` goes on to another schema that is there. A name that the own schema has no
/// table for may be found in it, now or when another application is installed there.
pub async fn goes_on(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
) -> Bool raise @driver.DriverError {
  query(
    "SELECT 1 FROM unnest(current_schemas(false)) AS s(name) WHERE s.name <> current_schema() LIMIT 1",
    [],
  )
  is [_, ..]
}

///|
/// Those of the tables `names` that a statement with the bare name would find in a schema that is not
/// the own one, each with that schema. The database is asked what it finds: a view would do as well.
pub async fn found_elsewhere(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  names : Array[String],
) -> Array[(String, String)] raise @driver.DriverError {
  if names.is_empty() {
    return []
  }
  let list = names
    .map(name => "'\{name.replace_all(old="'", new="''")}'")
    .join(", ")
  query(
    "SELECT t.name, n.nspname::text FROM unnest(ARRAY[\{list}]::text[]) WITH ORDINALITY AS t(name, nr) " +
    "JOIN pg_class c ON c.oid = to_regclass(quote_ident(t.name)) AND c.relkind IN ('r', 'p', 'v', 'm', 'f', 'S') " +
    "JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname <> current_schema() ORDER BY t.nr",
    [],
  ).filter_map(row => {
    if (row.get_at(0), row.get_at(1)) is (Some(Text(name)), Some(Text(schema))) {
      Some((name, schema))
    } else {
      None
    }
  })
}

///|
/// The names of a `search_path` as they are written there, without the quotes: one without quotes in
/// lower case, as PostgreSQL takes it.
fn names_of_path(path : String) -> Array[String] {
  let names = []
  let name = StringBuilder()
  let mut quoted = false
  let chars = path.to_array()
  let mut i = 0
  while i < chars.length() {
    match chars[i] {
      '"' if quoted && chars.get(i + 1) is Some('"') => {
        name.write_char('"')
        i += 1
      }
      '"' => quoted = !quoted
      c if quoted => name.write_char(c)
      ',' => {
        names.push(name.to_string())
        name.reset()
      }
      ' ' | '\t' | '\n' | '\r' => ()
      c => name.write_string(c.to_string().to_lower())
    }
    i += 1
  }
  names.push(name.to_string())
  names
}

///|
/// Whether `own` is the own schema only since it has the name of the user: `$user` comes before it in
/// `path`, or it is not written out there.
fn is_by_name_of_user(path : String, own : String) -> Bool {
  names_of_path(path).iter().find_first(name => name == own || name == "$user") ==
  Some("$user")
}

///|
/// Why nothing is to be made or read in this database, if anything speaks against it: it is of the
/// engine that comes after this one, or, on PostgreSQL, `tables_further_on`. A database is of one engine.
/// On PostgreSQL that goes for the own schema: another one may be of the other engine.
pub async fn refused(
  dialect : @driver.Dialect,
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  new~ : Bool,
) -> String? raise @driver.DriverError {
  let name = @core.next_engine_table_name
  let there = query(
    match dialect {
      Sqlite =>
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = '\{name}'"
      Postgres =>
        "SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = current_schema() AND c.relname = '\{name}' AND c.relkind IN ('r', 'p')"
    },
    [],
  )
  if !there.is_empty() {
    return Some(
      "This database is of the engine that comes after this one: it has the table '\{name}'. Nothing was changed. A database is worked on by one engine: give this application a database of its own, or on PostgreSQL a schema of its own",
    )
  }
  match dialect {
    Sqlite => None
    Postgres => tables_further_on(query, new~)
  }
}

///|
/// Why nothing is to be made or read in the own schema of these sessions, if anything speaks against
/// it: it has no table of the framework, and one further on in the `search_path` has. That may be
/// another application, and this one be `new`, or it may be this one, whose sessions have got another
/// schema of their own: the default `search_path` begins with the name of the user, and it is enough
/// that somebody makes a schema of that name. So one that is to be installed, a `new` one, is refused
/// too if its schema is not written out in the `search_path`. Raises as `own_schema`.
async fn tables_further_on(
  query : async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
  new~ : Bool,
) -> String? raise @driver.DriverError {
  let own = own_schema(query)
  let names = @core.framework_table_names.map(name => "'\{name}'").join(", ")
  let rows = query(
    "SELECT s.name::text, current_setting('search_path'), CASE WHEN current_schema() = current_user THEN 1 ELSE 0 END " +
    "FROM unnest(current_schemas(false)) WITH ORDINALITY AS s(name, nr) " +
    "WHERE EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = s.name AND c.relkind IN ('r', 'p') AND c.relname IN (\{names})) " +
    "ORDER BY s.nr LIMIT 1",
    [],
  )
  guard rows is [row, ..] &&
    row.get_at(0) is Some(Text(there)) &&
    row.get_at(1) is Some(Text(path)) &&
    there != own &&
    (!new || (row.get_at(2) == Some(Int(1L)) && is_by_name_of_user(path, own))) else {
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
