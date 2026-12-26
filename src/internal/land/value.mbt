///|
/// A value that does not fit the column it is for, or that the database gave for a column that cannot
/// have it. It tells the column and never the value, which may be personal data or a secret.
fn misfit(table : Table, column : Column) -> @run.Stop {
  Broken("not a value of the column \{table.name}.\{column.name}")
}

///|
priv suberror Unfit {
  Unfit
}

///|
/// What is written for `value` in this column, by name: its own column, and the mark beside it when
/// it has one.
fn Table::written(
  self : Table,
  column : Column,
  value : @plan.Value,
) -> Array[(String, @driver.SqlValue)] raise @run.Stop {
  let gone = value is Gone
  if (gone && !column.ty.personal()) || (value is Null && !column.ty.nullable()) {
    raise misfit(self, column)
  }
  let kept : @driver.SqlValue = if gone {
    Null
  } else {
    to_sql(column.ty, value) catch {
      Unfit => raise misfit(self, column)
    }
  }
  if column.has_mark() {
    [
      (bare(@names.column(column.name)), kept),
      (bare(@names.erased_mark(column.name)), Bool(gone)),
    ]
  } else {
    [(bare(@names.column(column.name)), kept)]
  }
}

///|
/// The value of this column in `row`, which has the columns `written` tells of.
fn Table::read(
  self : Table,
  column : Column,
  row : @driver.SqlRow,
) -> @plan.Value raise @run.Stop {
  let misfit = misfit(self, column)
  guard row.get(bare(@names.column(column.name))) is Some(kept) else {
    raise misfit
  }
  let gone = if column.has_mark() {
    guard row.get(bare(@names.erased_mark(column.name))) is Some(v) &&
      v.as_bool() is Some(gone) else {
      raise misfit
    }
    gone
  } else {
    column.ty.personal() && kept is Null
  }
  match kept {
    _ if gone => if kept is Null { Gone } else { raise misfit }
    Null => if column.ty.nullable() { Null } else { raise misfit }
    _ => from_sql(column.ty, kept) catch { Unfit => raise misfit }
  }
}

///|
fn to_sql(
  ty : @plan.TypePlan,
  value : @plan.Value,
) -> @driver.SqlValue raise Unfit {
  match (ty.bare(), value) {
    (_, Null) => Null
    (Json, Text(s)) => {
      // Not JSON, too deep, or with half a character in it.
      let _ = @text.parse_json(s) catch { _ => raise Unfit }
      Text(whole_text(s))
    }
    (Text(_, _) | OneOf(_) | Id(_) | Points(_, _) | Zone, Text(s)) =>
      Text(whole_text(s))
    (Int | Time | Span | Date | Decimal(_, _), Int(n)) => Int(n)
    (Bool, Bool(b)) => Bool(b)
    (Vector(_) | List(_) | Record(_) | Blob, _) =>
      Text(@text.json_text(to_json(ty, value)))
    _ => raise Unfit
  }
}

///|
/// A text that both databases keep as it is: PostgreSQL has no zero character, and half a pair is no
/// character at all.
fn whole_text(s : String) -> String raise Unfit {
  if @text.has_half_pair(s) || s.contains("\u{0}") {
    raise Unfit
  }
  s
}

///|
fn from_sql(
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise Unfit {
  match (ty.bare(), value) {
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _) | Zone, Text(s)) =>
      Text(s)
    (Int | Time | Span | Date | Decimal(_, _), Int(n)) => Int(n)
    (Bool, v) if v.as_bool() is Some(b) => Bool(b)
    (Vector(_) | List(_) | Record(_) | Blob, Text(s)) =>
      from_json(ty, @text.parse_json(s) catch { _ => raise Unfit })
    _ => raise Unfit
  }
}

///|
/// Inside a list or a record there are no columns, so a value is JSON there.
fn to_json(ty : @plan.TypePlan, value : @plan.Value) -> Json raise Unfit {
  match (ty.bare(), value) {
    (_, Null) => if ty.nullable() { Json::null() } else { raise Unfit }
    (Json, Text(s)) => {
      let _ = @text.parse_json(s) catch { _ => raise Unfit }
      Json::string(whole_text(s))
    }
    (Text(_, _) | OneOf(_) | Id(_) | Points(_, _) | Zone, Text(s)) =>
      Json::string(whole_text(s))
    (Int | Time | Span | Date | Decimal(_, _), Int(n)) => @text.json_of_int(n)
    (Bool, Bool(b)) => Json::boolean(b)
    (Vector(n), Floats(all)) =>
      if all.length() == n && all.iter().all(x => !x.is_nan() && !x.is_inf()) {
        Json::array(all.map(x => Json::number(x)))
      } else {
        raise Unfit
      }
    (Blob, Many([Text(key), Int(size), Text(media)])) =>
      Json::array([
        Json::string(key),
        @text.json_of_int(size),
        Json::string(media),
      ])
    (List(t), Many(all)) => {
      let out = []
      for v in all {
        out.push(to_json(t, v))
      }
      Json::array(out)
    }
    (Record(record), One(given)) => {
      let out : Map[String, Json] = Map([])
      for item in record.items {
        guard given.get(item.name) is Some(v) else { raise Unfit }
        out[item.name] = to_json(item.ty, v)
      }
      guard given.length() == out.length() else { raise Unfit }
      Json::object(out)
    }
    _ => raise Unfit
  }
}

///|
fn from_json(ty : @plan.TypePlan, json : Json) -> @plan.Value raise Unfit {
  match (ty.bare(), json) {
    (_, Null) => if ty.nullable() { Null } else { raise Unfit }
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _) | Zone, String(s)) =>
      Text(s)
    (Int | Time | Span | Date | Decimal(_, _), Number(n, repr~)) =>
      Int(whole(n, repr))
    (Bool, True) => Bool(true)
    (Bool, False) => Bool(false)
    (Vector(size), Array(all)) if all.length() == size => {
      let out = []
      for x in all {
        guard x is Number(n, ..) else { raise Unfit }
        out.push(n)
      }
      Floats(out)
    }
    (Blob, Array([String(key), Number(n, repr~), String(media)])) =>
      Many([Text(key), Int(whole(n, repr)), Text(media)])
    (List(t), Array(all)) => {
      let out = []
      for x in all {
        out.push(from_json(t, x))
      }
      Many(out)
    }
    (Record(record), Object(all)) => {
      let out : Map[String, @plan.Value] = Map([])
      for item in record.items {
        guard all.get(item.name) is Some(x) else { raise Unfit }
        out[item.name] = from_json(item.ty, x)
      }
      guard all.length() == out.length() else { raise Unfit }
      One(out)
    }
    _ => raise Unfit
  }
}

///|
/// An `Int64` does not go through a `Double`.
fn whole(n : Double, repr : String?) -> Int64 raise Unfit {
  @string.parse_int64(@text.number_text(n, repr)) catch {
    _ => raise Unfit
  }
}

///|
/// A name as a row tells it, without its quotes. No name has any in it.
fn bare(name : String) -> String {
  name[1:name.length() - 1].to_owned()
}

///|
fn Tables::table(self : Tables, entity : String) -> Table raise @run.Stop {
  match self.tables.iter().find_first(t => t.name == entity) {
    Some(t) => t
    None => raise Broken("there is no entity \{entity}")
  }
}

///|
/// A row as `Tables::columns` has brought it.
fn Table::stored(
  self : Table,
  row : @driver.SqlRow,
) -> @plan.Stored raise @run.Stop {
  guard row.get("id") is Some(Text(id)) &&
    row.get(bare(@names.own(Version))) is Some(Int(version)) &&
    row.get(bare(@names.own(LastEvent))) is Some(Text(event)) else {
    raise Broken("a row of \{self.name} has not its own columns")
  }
  let cells : @plan.Cells = Map([])
  for c in self.columns {
    cells[c.name] = self.read(c, row)
  }
  { key: { entity: self.name, id, }, cells, version: version.to_int(), event, }
}
