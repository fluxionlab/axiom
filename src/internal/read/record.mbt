// Who has looked at what: `_Access_`. It tells rows and columns, never what stood in them, and never
// what somebody was looked for by.

///|
/// Somebody has looked at what is kept on record: what is written into the accesses, one row each.
#derive(Eq, Debug)
pub(all) struct Look {
  /// Given when he looked, so that one written down again is there once.
  id : String
  at : Int64
  /// Each of his layers. Whoever has none is told by the name of his kind.
  by : Array[@land.Owner]
  /// The query or the interaction.
  act : String
  /// `*`: the row as a whole.
  column : String
  /// The row the column is in. None where nothing was found, or where the rows were only counted.
  row : @plan.RowKey?
  /// The row it was walked from.
  through : @plan.RowKey?
  /// Whose it is. The same column of two people is two looks.
  owner : @land.Owner?
  found : Bool
}

///|
/// What comes back with a column that is kept on record: `#` and `@` after the name.
priv struct Kept {
  name : String
  column : String
  /// The entity of the row it is in.
  entity : String
  /// It is computed from rows there may be none of.
  may_be_none : Bool
  owners : Array[@plan.OwnerPlan]
  /// For each of them who has no account, of which entity the one is that may turn out to be his.
  accounts : Array[String?]
}

///|
/// Whether a look at this column goes on record: it says so itself, or the one says so that it is
/// taken from.
fn goes_on_record(program : @plan.Program, path : @plan.Path) -> Bool {
  if path.ty.on_record() {
    return true
  }
  let entity = path.hops.last().map_or(path.from, h => h.to)
  match looked_up_from(program, entity, path.column) {
    Some(above) => goes_on_record(program, above)
    None =>
      program.entity(entity).bind(e => e.column(path.column)) is Some(c) &&
      c.ty.on_record()
  }
}

///|
/// Somebody who is looking, and what he has looked at so far.
priv struct Looking {
  env : @run.Env
  by : Array[@land.Owner]
  act : String
  now : Int64
  /// What he may call his own here: a look at that is not kept.
  mine : Array[@land.Owner]
  looks : Array[Look]
}

///|
/// The policies are those that apply to him: what is his is his by one of them.
fn Looking::new(
  env : @run.Env,
  by : @plan.ByPlan,
  applying : Array[@plan.PolicyPlan],
  act : String,
  now : Int64,
) -> Looking {
  let layers : Array[@land.Owner] = by.layers.map(l => { kind: l.of, id: l.id, })
  let mine = []
  for p in applying {
    if layer_of(by, p.who) is Some(layer) {
      for l in layers[:layer + 1] {
        if !mine.contains(l) {
          mine.push(l)
        }
      }
    }
  }
  {
    env,
    by: if layers.is_empty() {
      [{ kind: by.name, id: by.id, }]
    } else {
      layers
    },
    act,
    now,
    mine,
    looks: [],
  }
}

///|
fn Looking::keep(
  self : Looking,
  column : String,
  row : @plan.RowKey?,
  through : @plan.RowKey?,
  owner : @land.Owner?,
  found~ : Bool,
) -> Unit {
  self.looks.push({
    id: (self.env.new_id)(),
    at: self.now,
    by: self.by,
    act: self.act,
    column,
    row,
    through,
    owner,
    found,
  })
}

///|
/// He is handed this column of the row that has come back. Where there is nothing left to see, or
/// where there never was a row it could be of, he has looked at nothing.
fn Looking::sees(
  self : Looking,
  kept : Kept,
  value : @plan.Value,
  row : @driver.SqlRow,
  through : @plan.RowKey,
) -> Unit raise @run.Stop {
  if value is Gone || (value is Null && kept.may_be_none) {
    return
  }
  // A reference that leads nowhere brings no column to look at.
  guard came(row, "\{kept.name}#", self.act) is Text(id) else { return }
  let owners = []
  for i, o in kept.owners {
    if came(row, "\{kept.name}@\{i + 1}", self.act) is Text(id) {
      // Once it is known which account is his, it is of that.
      let owner : @land.Owner = match kept.accounts[i] {
        Some(kind) if came(row, "\{kept.name}=\{i + 1}", self.act) is Text(id) =>
          { kind, id, }
        _ => { kind: o.to, id, }
      }
      if self.mine.contains(owner) {
        return
      }
      // Whoever it was shared with may look at it unwritten, and does not count as whose it is.
      if !o.shared {
        owners.push(owner)
      }
    }
  }
  let at : @plan.RowKey? = Some({ entity: kept.entity, id, })
  if owners.is_empty() {
    self.keep(kept.column, at, Some(through), None, found=true)
  }
  for owner in owners {
    self.keep(kept.column, at, Some(through), Some(owner), found=true)
  }
}

///|
/// The row by which this is kept: an array of the kind and the id.
fn row_told(entity : String, id : String) -> Json {
  Json::array([Json::string(entity), Json::string(id)])
}

///|
/// Writes them down. One that is there already is left as it is.
pub async fn keep_looks(
  tx : &@driver.TransactionConn,
  tables : @land.Tables,
  looks : Array[Look],
) -> Unit raise @run.Stop {
  // PostgreSQL takes 65535 parameters in one statement. One row that is shown may be several looks.
  for start = 0; start < looks.length(); start = start + 1000 {
    let end = @cmp.minimum(start + 1000, looks.length())
    let rows = []
    let binds : Array[@driver.SqlValue] = []
    for look in looks[start:end] {
      let at = binds.length()
      let word = (n : Int32) => tables.parameter(Text(0, 0), at + n)
      rows.push(
        "(\{word(1)}, \{tables.parameter(Int, at + 2)}, \{word(3)}, \{word(4)}, \{word(5)})",
      )
      binds.append([
        Text(look.id),
        Int(look.at),
        Text(
          @text.json_text(Json::array(look.by.map(o => row_told(o.kind, o.id)))),
        ),
        Text(look.act),
        Text(@text.json_text(look.what())),
      ])
    }
    let _ = tx.execute(
      "INSERT INTO \{@names.kernel_table(Access)} (\"id\", \"at\", \"who\", \"query\", \"found\") VALUES \{rows.join(", ")} ON CONFLICT DO NOTHING",
      binds,
    ) catch {
      e => raise tables.stop_of(e)
    }
  }
}

///|
/// All of it that has no column of its own.
fn Look::what(self : Look) -> Json {
  let at = (row : @plan.RowKey?) => {
    row.map_or(Json::null(), r => row_told(r.entity, r.id))
  }
  Json::object({
    "column": Json::string(self.column),
    "row": at(self.row),
    "through": at(self.through),
    "owner": self.owner.map_or(Json::null(), o => row_told(o.kind, o.id)),
    "found": Json::boolean(self.found),
  })
}
