///|
/// Columns that belong together, declared once: which there are, of what types, which are personal, and
/// what holds among them. Whose they are and whether they may change is said where the group is placed.
pub struct Group[P] {
  f : P
  priv plan : GroupPlan
}

///|
priv struct GroupPlan {
  name : String
  columns : Array[@plan.ColumnPlan]
  on_remove : Map[String, @plan.OnRemove]
  checks : Array[@plan.CheckPlan]
  /// What is wrong wherever it is placed.
  unfit : Array[@plan.Mistake]
}

///|
/// `checks` go with the group: they hold wherever it is placed, in a row and in a payload.
pub fn[P] group(
  name : String,
  columns : (Columns[P]) -> P,
  checks~ : (P) -> Array[Check[P]] = _ => [],
) -> Group[P] {
  let c : Columns[P] = Columns::new(name)
  let f = columns(c)
  c.judge_group()
  {
    f,
    plan: {
      name,
      columns: c.columns.copy(),
      on_remove: c.on_remove.copy(),
      checks: checks(f).map(c => c.plan),
      unfit: c.gathered.unfit.copy(),
    },
  }
}

///|
/// What belongs to one entity, or is said where the group is placed.
fn[P] Columns::judge_group(c : Columns[P]) -> Unit {
  for column in c.columns {
    let at = "\{c.of}.\{column.name}"
    let one_of = c.one_of.iter().any(g => g.columns.contains(column.name))
    if !(column.how is (Fixed | Link)) || column.group is Some(_) || one_of {
      c.gathered.wrong(
        NotForAGroup,
        at,
        "a group holds plain columns and references, col(..) and refers(..): states, stamps, counted and computed columns belong to one entity, and whether a column may change is said where the group is placed, group(..) or mutable_group(..)",
      )
    }
    if column.owners is [_, ..] {
      c.gathered.wrong(
        OwnerInsideGroup,
        at,
        "whose it is is said where the group is placed, group(..).held_by(..), and not in the group",
      )
    }
  }
}

///|
/// A group of columns as it is placed in `E`, an entity or a payload. `K` is the mark its columns have
/// there.
pub struct Placed[E, P, K] {
  /// The entity or the interaction.
  priv of : String
  priv name : String
  priv group : GroupPlan
  /// Says of one column, by its name in `E`, whose it is.
  priv own : (String, @plan.OwnerPlan) -> Unit
  priv gathered : Gathered
}

///|
fn[E, P, K] Placed::column(self : Placed[E, P, K], name : String) -> String {
  "\{self.name}_\{name}"
}

///|
/// A check of the group, about the columns it has here.
fn[E, P, K] Placed::checks(self : Placed[E, P, K]) -> Array[@plan.CheckPlan] {
  self.group.checks.map(c => {
    ..c,
    cond: c.cond.moved(self.of, name => self.column(name)),
  })
}

///|
fn[E, P, K] Columns::place(
  self : Columns[E],
  name : String,
  of : Group[P],
  changes~ : Bool,
) -> Placed[E, P, K] {
  let placed : Placed[E, P, K] = {
    of: self.of,
    name,
    group: of.plan,
    own: (column, owner) => {
      self.change(column, c => { ..c, owners: [..c.owners, owner], })
    },
    gathered: self.gathered,
  }
  for c in of.plan.columns {
    let column = placed.column(c.name)
    if c.how is Link && changes {
      self.gathered.wrong(
        ReferenceThatChanges,
        "\{self.of}.\{name}",
        "\{of.plan.name}.\{c.name} is a reference, and a reference never changes: place the group with group(..), or take the reference out of it",
      )
    }
    self.columns.push({
      name: column,
      ty: c.ty,
      how: if changes && c.how is Fixed {
        Mutable
      } else {
        c.how
      },
      owners: [],
      group: Some((name, of.plan.name)),
    })
    if of.plan.on_remove.get(c.name) is Some(on_remove) {
      self.on_remove[column] = on_remove
    }
  }
  self.checks.append(placed.checks())
  self.gathered.unfit.append(of.plan.unfit)
  placed
}

///|
/// Places a group: given at birth, never changed. Its columns are stored as `to_city`, after the name
/// it has here.
pub fn[E, P] Columns::group(
  self : Columns[E],
  name : String,
  of : Group[P],
) -> Placed[E, P, Fixed] {
  self.place(name, of, changes=false)
}

///|
/// The same: given at birth, changed by rules.
pub fn[E, P] Columns::mutable_group(
  self : Columns[E],
  name : String,
  of : Group[P],
) -> Placed[E, P, Mutable] {
  self.place(name, of, changes=true)
}

///|
/// The caller gives a whole group.
pub fn[I, U, P] Asks::group(
  self : Asks[I, U],
  name : String,
  of : Group[P],
) -> Placed[I, P, Told] {
  let takes = self.takes
  let placed : Placed[I, P, Told] = {
    of: self.of,
    name,
    group: of.plan,
    own: (column, owner) => {
      for i, item in takes {
        if item.name == column {
          takes[i] = { ..item, owners: [..item.owners, owner], }
        }
      }
    },
    gathered: self.gathered,
  }
  for c in of.plan.columns {
    if c.ty.innermost() is (Id(_) | Points(_, _)) {
      self.gathered.wrong(
        RowNamedByGroup,
        "\{self.of}.\{name}",
        "\{of.plan.name}.\{c.name} names a row, and a payload says whose that row has to be: take it out of the group and ask for it with arg_id(..) or arg_row(..)",
      )
    }
    takes.push({
      name: placed.column(c.name),
      ty: c.ty,
      whose: None,
      repeats: false,
      missing: None,
      seen: false,
      only_noted: false,
      holder: None,
      owners: [],
    })
  }
  self.checks.append(placed.checks())
  self.gathered.unfit.append(of.plan.unfit)
  placed
}

///|
fn[E, P, K] Placed::owned(
  self : Placed[E, P, K],
  owner : @plan.OwnerPlan,
) -> Placed[E, P, K] {
  let personal = self.group.columns.filter(c => c.ty.personal())
  if personal is [] {
    self.gathered.wrong(
      NothingPersonalInGroup,
      "\{self.of}.\{self.name}",
      "is said to be somebody's, and nothing in \{self.group.name} is personal",
    )
  }
  personal.each(c => (self.own)(self.column(c.name), owner))
  self
}

///|
/// Whose the personal data in it are, all of them here. What is of two people is two groups.
pub fn[E, P, K, U, K2 : Ties] Placed::held_by(
  self : Placed[E, P, K],
  who : Field[E, Id[U], K2],
) -> Placed[E, P, K] {
  self.owned(who.owner(shared=false, once=false))
}

///|
/// The row is that person.
pub fn[E, P, K] Placed::held_by_itself(
  self : Placed[E, P, K],
) -> Placed[E, P, K] {
  self.owned(itself(self.of))
}

///|
/// One column of it, used as any other.
pub fn[E, P, T, K] Placed::col(
  self : Placed[E, P, K],
  c : Field[P, T, Fixed],
) -> Field[E, T, K] {
  {
    of: self.of,
    hops: [],
    name: self.column(c.name),
    ty: c.ty,
    kept: None,
    once: false,
  }
}

///|
/// A reference in it, used as any other.
pub fn[E, P, R] Placed::link(
  self : Placed[E, P, Fixed],
  c : Field[P, Id[R], Link],
) -> Field[E, Id[R], Link] {
  {
    of: self.of,
    hops: [],
    name: self.column(c.name),
    ty: c.ty,
    kept: None,
    once: false,
  }
}

///|
/// All its columns, where a decision says which it reads.
pub fn[E, P, K] Placed::cols(self : Placed[E, P, K]) -> Array[Col[E]] {
  self.group.columns.map(c => { name: self.column(c.name), as_read: None, })
}

///|
/// All of a group, as it is in one row or was given in a payload.
#warnings("-unused_field")
pub struct Whole[H, V, P] {
  /// The group it is a copy of.
  priv group : String
  /// Where it is taken from, as the listing tells it: `event.to`.
  priv from : String
  /// By the name of the column in the group: what it comes to, and the value itself in a decision.
  priv cells : Map[String, (@plan.Ast, Result[@plan.Value, String]?)]
}

///|
fn[E, P, K, H, V] Placed::seen(
  self : Placed[E, P, K],
  row : @plan.Row,
  called : String,
) -> Whole[H, V, P] {
  let cells = Map([])
  for c in self.group.columns {
    let path : @plan.Path = {
      from: self.of,
      hops: [],
      column: self.column(c.name),
      ty: c.ty,
    }
    cells[c.name] = (@plan.Ast::Cell(row, path), None)
  }
  { group: self.group.name, from: "\{called}.\{self.name}", cells, }
}

///|
pub fn[H, V, P, K] Event::whole(
  _self : Event[H, V],
  of : Placed[V, P, K],
) -> Whole[H, V, P] {
  of.seen(Event, "event")
}

///|
pub fn[H, V, P, K] Host::whole(
  _self : Host[H, V],
  of : Placed[H, P, K],
) -> Whole[H, V, P] {
  of.seen(Host, "host")
}

///|
pub fn[H, V, P, K] After::whole(
  _self : After[H, V],
  of : Placed[H, P, K],
) -> Whole[H, V, P] {
  of.seen(After, "after")
}

///|
/// The values of a group that are there already.
fn[E, P, K] Placed::held(
  self : Placed[E, P, K],
  value : (String) -> @plan.Value raise?,
) -> Whole[Plain, Plain, P] raise? {
  let cells = Map([])
  for c in self.group.columns {
    let v = value(self.column(c.name))
    cells[c.name] = (@plan.Ast::Lit(written(c.ty, v)), Some(Ok(v)))
  }
  { group: self.group.name, from: "\{self.of}.\{self.name}", cells, }
}

///|
/// In a decision: all of a group the caller has given.
pub fn[I, P] Args::whole(
  self : Args[I],
  of : Placed[I, P, Told],
) -> Whole[Plain, Plain, P] raise {
  of.held(fn(column) raise {
    if self.port is Some(port) {
      port.took(column)
    }
    self.values.get(column).unwrap_or(Null)
  })
}

///|
/// In a decision: all of a group of a row it has read. Its columns were declared to be read, with
/// `cols()`.
pub fn[E, P, K] Row::whole(
  self : Row[E],
  of : Placed[E, P, K],
) -> Whole[Plain, Plain, P] raise {
  of.held(fn(column) raise { self.stored_in(column) })
}

///|
/// A column that is not copied with the rest of its group.
pub struct Except[P] {
  priv column : String
  priv why : String
}

///|
/// It is not copied, and why. Where it is to have another value, that is written as for any column.
pub fn[P, T, K : Own] left_out(
  c : Field[P, T, K],
  why~ : String = "",
) -> Except[P] {
  { column: c.name, why, }
}

///|
/// Every column that is not left out, by its name in `E`.
fn[H, V, E, P, K] Placed::copied(
  self : Placed[E, P, K],
  whole : Whole[H, V, P],
  except : Array[Except[P]],
) -> Array[Cell[H, V, E]] {
  self.group.columns
  .filter(c => !except.iter().any(x => x.column == c.name))
  .mapi((i, c) => {
    // Two groups may be declared with columns of one type; only the same one can be copied.
    let (ast, value) = match whole.cells.get(c.name) {
      Some(cell) if whole.group == self.group.name => cell
      _ =>
        (
          Lit(NoValue),
          Some(Err("of the group \{self.group.name}, but of \{whole.group}")),
        )
    }
    {
      plan: {
        column: self.column(c.name),
        value: ast,
        left_out: if i == 0 {
          except.map(x => (self.column(x.column), x.why))
        } else {
          []
        },
        over: None,
      },
      value,
    }
  })
}

///|
/// All of a group as cells of a new row: `[..p.f.to.from(e.whole(i.to)), ..]`. A column that is not to be
/// copied is named in `except`.
pub fn[H, V, E, P, K] Placed::from(
  self : Placed[E, P, K],
  whole : Whole[H, V, P],
  except~ : Array[Except[P]] = [],
) -> Array[Cell[H, V, E]] {
  self.copied(whole, except)
}

///|
/// All of a group is written over the one that is there.
pub fn[H, V, P] Host::takes(
  _self : Host[H, V],
  into : Placed[H, P, Mutable],
  whole : Whole[H, V, P],
  except~ : Array[Except[P]] = [],
) -> Effect[H, V] {
  let cells = into.copied(whole, except)
  let (plans, bag) = plans_of(into.of, cells)
  { plans: plans.map(c => Set(c)), bag, }
}

///|
/// The same expression about a row that has these columns under other names. Only a check of a group is
/// moved, and that speaks of one row: `Host`.
fn @plan.Ast::moved(
  self : @plan.Ast,
  into : String,
  named : (String) -> String,
) -> @plan.Ast {
  let go = (x : @plan.Ast) => x.moved(into, named)
  match self {
    Cell(Host, path) =>
      Cell(
        Host,
        match path.hops {
          [] => { ..path, from: into, column: named(path.column), }
          [first, .. rest] =>
            {
              ..path,
              from: into,
              hops: [{ ..first, via: named(first.via), }, ..rest],
            }
        },
      )
    // The condition itself is about the row the reference leads to, and stays as it is.
    Held({ on: Host, at: [first, .. rest], .. } as h) =>
      Held({ ..h, at: [{ ..first, via: named(first.via), }, ..rest], })
    Apply(op, parts) => Apply(op, parts.map(go))
    IsLive(who, id) => IsLive(who, go(id))
    IfGiven(name, x) => IfGiven(name, go(x))
    Beside(b) => Beside({ ..b, where_: go(b.where_), })
    HowMany(set) => HowMany({ ..set, of: go(set.of), where_: go(set.where_), })
    Cell(_, _)
    | IdOf(_)
    | Mine(_)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | Held(_)
    | Arg(_, _)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_) => self
  }
}
