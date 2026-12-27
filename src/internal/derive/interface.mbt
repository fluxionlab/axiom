///|
/// What becomes of one derived column.
#derive(Eq, Debug)
pub(all) enum Move {
  /// It grows by this, or shrinks.
  Add(@plan.Value)
  /// It becomes this: the row is later, or earlier, than the one it was taken from.
  Put(value~ : @plan.Value, by~ : @plan.Value, from~ : String)
  /// The row it was taken from no longer counts. Whoever asks reads the rows again and calls `pick`.
  Again
}

///|
/// The derived column of one row that a change touches.
#derive(Eq, Debug)
pub(all) struct Touch {
  host : @plan.RowKey
  column : String
  becomes : Move
}

///|
/// What the change of one source row does to one derived column: nothing, or one touch, or two where
/// the row has gone from one host to another. `was` and `now` see the row as `Line`, before and
/// after; none where it is not there. `current` is what an earliest or latest column holds now: the
/// value it goes by, and the id it was taken from.
///
/// A row counts where its reference is there and `where_` holds of it. Of a sum, an amount that is
/// absent or erased adds nothing; an earliest or latest passes over a row that has nothing to go by.
///
/// `ty` is the type of the derived column. A decimal is a whole number of its smallest parts, so what
/// is added up is told in those of the column; one with a part too small for it is `Wrong`.
///
/// `named` tells what the group is called that has this key, where it is by a key that a row is told to belong. That
/// stands as the id of the host then: there may be no such row, and in the midst of a dispatch more than one.
///
/// The rules ask through this while the dispatch runs, and what is landed comes from it too, so
/// that a rule never sees another number than the one that is written.
pub fn touched(
  derived : @plan.DerivedPlan,
  ty~ : @plan.TypePlan,
  row : @plan.RowKey,
  was~ : &@eval.View?,
  now~ : &@eval.View?,
  named~ : (@plan.Cells) -> String raise @eval.Short,
  current : (String) -> (@plan.Value, String)? raise @eval.Short,
) -> Array[Touch] raise @eval.Short {
  let touch = (host : String, becomes : Move) => Touch::{
    host: { entity: derived.entity, id: host, },
    column: derived.column,
    becomes,
  }
  let out = []
  match derived.formula {
    Count | Sum(_) => {
      let before = added(derived, ty, was, named)
      let after = added(derived, ty, now, named)
      match (before, after) {
        (Some((a, m)), Some((b, n))) if a == b => {
          let by = minus(derived, n, m)
          if by != 0L {
            out.push(touch(a, Add(Int(by))))
          }
        }
        _ => {
          if before is Some((host, n)) && n != 0L {
            out.push(touch(host, Add(Int(minus(derived, 0L, n)))))
          }
          if after is Some((host, n)) && n != 0L {
            out.push(touch(host, Add(Int(n))))
          }
        }
      }
    }
    Latest(value~, by~) | Earliest(value~, by~) => {
      let last = derived.formula is Latest(..)
      let before = placed(derived, by, was, named)
      let after = placed(derived, by, now, named)
      if before is Some((host, _)) &&
        !(after is Some((there, _)) && there == host) &&
        current(host) is Some((_, from)) &&
        from == row.id {
        out.push(touch(host, Again))
      }
      if after is Some((host, at)) && now is Some(view) {
        let put = touch(
          host,
          Put(value=@eval.value_for(value, ty, view), by=at, from=row.id),
        )
        match current(host) {
          None => out.push(put)
          Some((held, from)) if from == row.id =>
            // Moved back, another may be the one now.
            if @eval.compare(at, held) == 0 ||
              (@eval.compare(at, held) > 0) == last {
              let old = match was {
                Some(was) => Some(@eval.value_for(value, ty, was))
                None => None
              }
              if at != held || old != Some(@eval.value_for(value, ty, view)) {
                out.push(put)
              }
            } else {
              out.push(touch(host, Again))
            }
          Some((held, from)) =>
            if goes_first((at, row.id), (held, from), last) {
              out.push(put)
            }
        }
      }
    }
    // It is read from the row above whenever somebody asks.
    Lookup(_) => ()
  }
  out
}

///|
/// The groups whose line of rows, which an earliest or latest column is taken from, is another by this change of one
/// row: those it stood in and stands in, but for where it stands as it did, with the same to take. Where it does not
/// count, it is in no line. Where that cannot be told, a number being too large, say, it is all it is of: whether
/// anybody needs that number is asked when one is taken.
pub fn lines_moved(
  derived : @plan.DerivedPlan,
  ty~ : @plan.TypePlan,
  was~ : &@eval.View?,
  now~ : &@eval.View?,
  named~ : (@plan.Cells) -> String raise @eval.Short,
) -> Array[String] raise @eval.Short {
  guard derived.formula is (Latest(value~, by~) | Earliest(value~, by~)) else {
    return []
  }
  let groups = []
  let add = (group : String) => {
    if !groups.contains(group) {
      groups.push(group)
    }
  }
  try {
    let stood = placed(derived, by, was, named)
    let stands = placed(derived, by, now, named)
    if stood is Some(_) &&
      stood == stands &&
      was is Some(was) &&
      now is Some(now) &&
      @eval.value_for(value, ty, was) == @eval.value_for(value, ty, now) {
      return []
    }
    for place in [stood, stands] {
      if place is Some((group, _)) {
        add(group)
      }
    }
  } catch {
    Wrong(_) => {
      groups.clear()
      for view in [was, now] {
        if view is Some(view) && group_of(derived, view, named) is Some(group) {
          add(group)
        }
      }
    }
    error => raise error
  }
  groups
}

///|
/// The host a row counts for, and how much it adds there.
fn added(
  derived : @plan.DerivedPlan,
  ty : @plan.TypePlan,
  view : &@eval.View?,
  named : (@plan.Cells) -> String raise @eval.Short,
) -> (String, Int64)? raise @eval.Short {
  guard view is Some(view) && host_of(derived, view, named) is Some(host) else {
    return None
  }
  match derived.formula {
    Sum(x) =>
      match @eval.value_for(x, ty, view) {
        Int(n) => Some((host, n))
        Null | Gone => Some((host, 0L))
        _ => raise Wrong("a sum of what is no number")
      }
    _ => Some((host, 1L))
  }
}

///|
/// The host a row counts for, and the value it goes by there.
fn placed(
  derived : @plan.DerivedPlan,
  by : @plan.Ast,
  view : &@eval.View?,
  named : (@plan.Cells) -> String raise @eval.Short,
) -> (String, @plan.Value)? raise @eval.Short {
  guard view is Some(view) && host_of(derived, view, named) is Some(host) else {
    return None
  }
  match @eval.value(by, view) {
    Null | Gone => None
    at => Some((host, at))
  }
}

///|
/// The row this one counts for.
fn host_of(
  derived : @plan.DerivedPlan,
  view : &@eval.View,
  named : (@plan.Cells) -> String raise @eval.Short,
) -> String? raise @eval.Short {
  let group = group_of(derived, view, named)
  if group is Some(_) && @eval.holds(derived.where_, view) {
    group
  } else {
    None
  }
}

///|
/// The group it is of, whether it counts there or not.
fn group_of(
  derived : @plan.DerivedPlan,
  view : &@eval.View,
  named : (@plan.Cells) -> String raise @eval.Short,
) -> String? raise @eval.Short {
  let cell = (column : String) => {
    view.cell(Line, {
      from: derived.source,
      hops: [],
      column,
      ty: Id(derived.entity),
    })
  }
  match derived.by {
    Refers(column) =>
      match cell(column) {
        Text(host) => Some(host)
        Null => None
        _ => raise Wrong("\{derived.source}.\{column} is no reference")
      }
    Alike(_) => {
      let cells : @plan.Cells = Map([])
      for column in derived.by.columns() {
        cells[column] = cell(column)
      }
      match derived.by.key(cells) {
        Some(key) => Some(named(key))
        None => None
      }
    }
  }
}

///|
/// Whether the first of two rows, each told by what it goes by and its id, comes before the second:
/// is later, or earlier.
fn goes_first(
  a : (@plan.Value, String),
  b : (@plan.Value, String),
  last : Bool,
) -> Bool raise @eval.Short {
  let order = match @eval.compare(a.0, b.0) {
    0 => @eval.compare(Text(a.1), Text(b.1))
    n => n
  }
  if last {
    order > 0
  } else {
    order < 0
  }
}

///|
fn minus(
  derived : @plan.DerivedPlan,
  a : Int64,
  b : Int64,
) -> Int64 raise @eval.Short {
  let out = a - b
  // Only two of different signs can go beyond, and then the sign turns.
  if (a < 0L) != (b < 0L) && (out < 0L) != (a < 0L) {
    raise Wrong(
      "\{derived.entity}.\{derived.column}: the result is beyond the largest number that can be kept",
    )
  }
  out
}

///|
/// The first or the last of these rows by the order of the column, the id last of all: what the
/// column becomes, and the id of the row. The rows are those that belong to one host, whether or not
/// they count.
pub fn pick(
  derived : @plan.DerivedPlan,
  ty~ : @plan.TypePlan,
  rows : Array[(String, &@eval.View)],
) -> (@plan.Value, String)? raise @eval.Short {
  let (value, by, last) = match derived.formula {
    Latest(value~, by~) => (value, by, true)
    Earliest(value~, by~) => (value, by, false)
    _ => raise Wrong("\{derived.entity}.\{derived.column} is taken from no row")
  }
  let mut best : (@plan.Value, String)? = None
  let mut view : &@eval.View? = None
  for row in rows {
    // It is known already which row they belong to.
    guard placed(derived, by, Some(row.1), _ => "") is Some((_, at)) else {
      continue
    }
    let better = match best {
      Some(best) => goes_first((at, row.0), best, last)
      None => true
    }
    if better {
      best = Some((at, row.0))
      view = Some(row.1)
    }
  }
  match (best, view) {
    (Some((_, id)), Some(view)) => Some((@eval.value_for(value, ty, view), id))
    _ => None
  }
}
