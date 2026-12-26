///|
/// Rows that point at one, the anchor, of which somebody has gone by which there are. A row that is not
/// there cannot be locked: he holds the anchor, and so does whoever brings one in.
pub struct Batch {
  entity : String
  within : String
  anchor : String
  /// What the one who brings a row in holds the anchor for.
  enters : @plan.Why
  /// Every row of it is held, whether it fits or not: then one that is changed is met on itself, and
  /// only a new one has to meet the anchor.
  each_row : Bool
  /// Which of them are meant, said of `row`.
  where_ : @plan.Ast
  row : @plan.Row
  /// The columns of the row that this goes by.
  looks_at : Array[String]
  /// What shuts it for good: said of the row that comes in, `Host`, and the anchor, `Event`.
  shut : @plan.Ast?
  at : String
}

///|
/// Every batch somebody goes by, whoever it is: a batch is the same for all dispatches.
pub fn sets(program : @plan.Program) -> Array[Batch] {
  let out : Array[Batch] = []
  let add = (batch : Batch) => out.push(batch)
  program.steps(step => {
    guard step.host is Each(each) else { return }
    add({
      entity: step.entity,
      within: each.within,
      anchor: each.anchor,
      enters: SweepEnter,
      each_row: false,
      where_: each.where_,
      row: Line,
      looks_at: each.where_.own_columns(Line),
      shut: if each.shut is Closed(cond, _) {
        Some(cond)
      } else {
        None
      },
      at: step.name,
    })
  })
  for a in program.asks {
    for read in a.reads {
      guard read is All(entity~, within~, where_~, ..) &&
        program.entity(entity).bind(e => e.column(within)) is Some(c) &&
        c.ty.points_to() is Some(anchor) else {
        continue
      }
      add({
        entity,
        within,
        anchor,
        enters: ReadEnter,
        each_row: where_ is None,
        where_: where_.unwrap_or(Lit(Bool(true))),
        row: Line,
        looks_at: where_.map_or([], w => w.own_columns(Line)),
        shut: None,
        at: a.name,
      })
    }
    for named in a.named() {
      for way in named.whose.ways() {
        way.1.look(line=named.whose.to, me="", x => {
          guard x is Row(b, side) &&
            side <= 0 &&
            b.batch() is Some((within, anchor)) else {
            return
          }
          add({
            entity: b.entity,
            within,
            anchor,
            enters: NoneEnter,
            each_row: false,
            where_: b.where_,
            row: Beside(b.number),
            looks_at: b.where_.own_columns(Beside(b.number)),
            shut: None,
            at: "\{a.name}.\{named.at}",
          })
        })
      }
    }
  }
  out
}

///|
/// The columns that decide whether somebody counts as a caller, of his own row: of what kind of caller
/// ever acts. Who writes one takes the strongest lock, so that whoever calls holds his row only so that
/// it stays there.
fn counted(program : @plan.Program) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let add = (entity : String, column : String) => {
    if !out.contains((entity, column)) {
      out.push((entity, column))
    }
  }
  for a in program.asks {
    for w in a.who.layers() {
      guard w.of is Some(of) else { continue }
      for column in w.own_columns() {
        match formula(program, of.name, column) {
          // Copied from above: what is asked of his own row is the way there.
          Some(Lookup({ hops: [first, ..], .. })) => add(of.name, first.via)
          _ => add(of.name, column)
        }
      }
    }
  }
  out
}

///|
pub fn formula(
  program : @plan.Program,
  entity : String,
  column : String,
) -> @plan.FormulaPlan? {
  program.derived
  .iter()
  .find_first(d => d.entity == entity && d.column == column)
  .map(d => d.formula)
}
