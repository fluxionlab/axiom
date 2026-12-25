///|
/// A value that does not fit the column it is for, or that the database gave for a column that cannot
/// have it. It tells the column and never the value, which may be personal data or a secret.
pub(all) suberror Misfit {
  Misfit(table~ : String, column~ : String)
}

///|
pub impl Show for Misfit with fn output(self, logger) {
  let Misfit(table~, column~) = self
  logger.write_string("not a value of the column \{table}.\{column}")
}

///|
priv suberror Unfit {
  Unfit
}

///|
/// What is written for `value` in this column, by name: its own column, and the mark beside it when
/// it has one.
pub fn Table::written(
  self : Table,
  column : Column,
  value : @plan.Value,
) -> Array[(String, @driver.SqlValue)] raise Misfit {
  let gone = value is Gone
  if (gone && !column.ty.personal()) || (value is Null && !column.ty.nullable()) {
    raise Misfit(table=self.name, column=column.name)
  }
  let kept : @driver.SqlValue = if gone {
    Null
  } else {
    to_sql(column.ty, value) catch {
      Unfit => raise Misfit(table=self.name, column=column.name)
    }
  }
  if column.has_mark() {
    [(column.name, kept), (mark_name(column.name), Bool(gone))]
  } else {
    [(column.name, kept)]
  }
}

///|
/// The value of this column in `row`, which has the columns `written` tells of.
pub fn Table::read(
  self : Table,
  column : Column,
  row : @driver.SqlRow,
) -> @plan.Value raise Misfit {
  let misfit = Misfit(table=self.name, column=column.name)
  guard row.get(column.name) is Some(kept) else { raise misfit }
  let gone = if column.has_mark() {
    guard row.get(mark_name(column.name)) is Some(v) &&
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
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), Text(s)) => Text(s)
    (Int | Time | Span | Decimal(_, _), Int(n)) => Int(n)
    (Bool, Bool(b)) => Bool(b)
    (Vector(_) | List(_) | Record(_) | Blob, _) =>
      Text(@text.json_text(to_json(ty, value)))
    _ => raise Unfit
  }
}

///|
fn from_sql(
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise Unfit {
  match (ty.bare(), value) {
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), Text(s)) => Text(s)
    (Int | Time | Span | Decimal(_, _), Int(n)) => Int(n)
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
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), Text(s)) =>
      Json::string(s)
    (Int | Time | Span | Decimal(_, _), Int(n)) => @text.json_of_int(n)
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
    (Record(cells), One(given)) => {
      let out : Map[String, Json] = Map([])
      for cell in cells {
        guard given.get(cell.0) is Some(v) else { raise Unfit }
        out[cell.0] = to_json(cell.1, v)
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
    (Text(_, _) | Json | OneOf(_) | Id(_) | Points(_, _), String(s)) => Text(s)
    (Int | Time | Span | Decimal(_, _), Number(n, repr~)) => Int(whole(n, repr))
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
    (Record(cells), Object(all)) => {
      let out : Map[String, @plan.Value] = Map([])
      for cell in cells {
        guard all.get(cell.0) is Some(x) else { raise Unfit }
        out[cell.0] = from_json(cell.1, x)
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
