// The content of a large object. There is no handle that could be passed on: the same query is asked
// again, with everything made sure of again, and put on record again.

///|
pub(all) enum Content {
  Bytes(Bytes)
  /// There is no such row, or he does not see it.
  NoRow
  /// Nothing was put there.
  NoContent
  /// He sees the row and not this column.
  Hidden
  Erased
}

///|
/// The content of the large object the query shows by this name, of its first row.
///
/// What the store gives has to be what was put there: if it is gone, cut off or another, that is an
/// error, and none of it is handed over.
pub async fn content(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  show~ : String,
) -> Content raise @run.Stop {
  guard query.shows.search_by(s => {
      s.name == show && s.what is Column(path, ..) && path.ty.bare() is Blob
    })
    is Some(place) else {
    raise Broken("\{query.name}: \{show} is no large object")
  }
  let mut before = None
  for ;; {
    let page = ask(env, tables, by, query, args, after=None)
    guard page.rows is [row, ..] else { return NoRow }
    let (key, size) = match row.shows[place] {
      Hidden => return Hidden
      Value(Null) => return NoContent
      Value(Gone) => return Erased
      Value(Many([Text(key), Int(size), ..])) => (key, size)
      _ => raise Broken("\{query.name}: \{show} is not as large objects are")
    }
    if before == Some(key) {
      raise Broken("\{query.name}: what \{show} points at is not in the store")
    }
    match @land.blob_body(env, tables, key) {
      Some(body) => {
        guard body.length().to_int64() == size &&
          digest_of(env, tables, key) == Some(@digest.sha256_hex_of(body)) else {
          raise Broken(
            "\{query.name}: the store has not given what was put there for \{show}",
          )
        }
        return Bytes(body)
      }
      // The row may have come to point at another meanwhile, and this one was taken away.
      None => before = Some(key)
    }
  }
}

///|
/// The digest it was put there with.
async fn digest_of(
  env : @run.Env,
  tables : @land.Tables,
  key : String,
) -> String? raise @run.Stop {
  let rows = env.driver.query(
    "SELECT \"digest\" FROM \{@names.kernel_table(Blob)} WHERE \"key\" = \{tables.parameter(Text(0, 0), 1)}",
    [Text(key)],
  ) catch {
    e => raise tables.stop_of(e)
  }
  match rows {
    [row] if row.get("digest") is Some(Text(digest)) => Some(digest)
    _ => None
  }
}
