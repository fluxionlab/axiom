///|
/// Where the reading of a row begins.
#derive(Eq)
priv enum Start {
  /// The row of this node, as `Event` or `Was` has it: the entity last.
  Of(Int32, @plan.Row, String)
  /// The rows had by a line.
  Held(Int32)
  /// All that the rows of a line are chosen from by a condition, those too that are left out.
  Chosen(Int32)
  /// A record in the payload: what stands before the names of its items.
  Listed(String)
}

///|
/// What an expression speaks of, and why the rows it reads are held.
priv struct Sight {
  /// More than one for a row that is looked for by an id that may be this or that.
  rows : Map[@plan.Row, Array[Start]]
  /// The row of the caller.
  me : Start?
  /// The rows it begins at, where a column that can change is asked of them. None where they are held
  /// strongly enough as it is.
  own : @plan.Why?
  /// Why the caller's own row is held, where a column that can change is asked of it. None where it is asked
  /// whether he counts: whoever changes that takes the strongest lock, so it is enough that he stays there.
  his : @plan.Why?
  /// Those walked to.
  up : @plan.Why
  /// Another row that has to be there.
  other : @plan.Why
  /// The item of the payload it is said of, and what stands before the names of those beside it.
  item : (String, String)?
  at : String
}

///|
/// The lines of one tree, as they come together. A line is only ever added at the end, for others go by
/// its place.
priv struct Lines {
  program : @plan.Program
  tree : Tree
  sets : Array[Batch]
  counted : Array[(String, String)]
  /// The entities of which somebody takes the strongest lock; None while that is being found out.
  strong : Array[String]?
  born_of : Map[@plan.FromPlan, Array[Int32]]
  rows : Array[@plan.LockPlan]
  keys : Array[@plan.KeyLockPlan]
  /// The columns that change along with others and have been followed, by the line of their rows.
  followed : Array[(Int32, String)]
}

///|
fn Lines::of(
  program : @plan.Program,
  tree : Tree,
  sets : Array[Batch],
  strong : Array[String]?,
) -> @plan.RootPlan {
  let born_of : Map[@plan.FromPlan, Array[Int32]] = Map([])
  for i, node in tree.nodes {
    if node.plan.from is Some(from) {
      born_of.get_or_init(from, () => []).push(i)
    }
  }
  let self : Lines = {
    program,
    tree,
    sets,
    counted: counted(program),
    strong,
    born_of,
    rows: [],
    keys: [],
    followed: [],
  }
  let me = self.begins()
  for i in 0..<tree.doings.length() {
    self.does(i, me)
  }
  for n in 0..<tree.nodes.length() {
    self.happens(n)
  }
  if strong is Some(strong) {
    self.gives_up(strong)
  }
  self.guesses()
  {
    root: tree.root,
    nodes: tree.nodes.map(n => n.plan),
    rows: self.rows,
    keys: self.keys,
  }
}

///|
fn Lines::hold(
  self : Lines,
  entity : String,
  reach : @plan.Reach,
  why : @plan.Why,
  changes~ : Bool = false,
  strong~ : Bool = false,
  when~ : @plan.When,
  at~ : String,
) -> Int32 {
  let strength = strength(why, changes~, strong~)
  for i, line in self.rows {
    if line.why == why && line.entity == entity && line.reach == reach {
      self.rows[i] = { ..line, strength: line.strength.stronger(strength), }
      return i
    }
  }
  self.rows.push({ entity, reach, strength, why, when, at, })
  self.rows.length() - 1
}

///|
/// The same rows for one more reason.
fn Lines::also(
  self : Lines,
  line : Int32,
  why : @plan.Why,
  changes~ : Bool = false,
  strong~ : Bool = false,
  at~ : String,
) -> Int32 {
  let { entity, reach, when, .. } = self.rows[line]
  self.hold(entity, reach, why, changes~, strong~, when~, at~)
}

///|
fn when_of(node : Int32) -> @plan.When {
  if node == 0 {
    Round(0)
  } else {
    Node(node)
  }
}

///|
/// When what one row more tells can be known.
fn Lines::after(self : Lines, line : Int32) -> @plan.When {
  match self.rows[line].when {
    Round(n) => Round(n + 1)
    x => x
  }
}

///|
fn Lines::entity_at(self : Lines, start : Start) -> String {
  match start {
    Of(_, _, entity) => entity
    Held(line) | Chosen(line) => self.rows[line].entity
    Listed(_) => @plan.RECORD
  }
}

///|
fn Lines::column(
  self : Lines,
  entity : String,
  column : String,
) -> @plan.ColumnPlan? {
  self.program.entity(entity).bind(e => e.column(column))
}

///|
fn Lines::is_counted(self : Lines, entity : String, column : String) -> Bool {
  self.counted.contains((entity, column))
}

///|
/// Along this column, where it points at a row.
fn Lines::hop(self : Lines, entity : String, column : String) -> @plan.Hop? {
  guard self.column(entity, column) is Some(c) && c.ty.points_to() is Some(to) else {
    return None
  }
  Some({ via: column, to, maybe: c.ty.nullable(), now: c.how is Mutable, })
}

///|
/// The row a reference of these leads to.
fn Lines::step(
  self : Lines,
  from : Start,
  hop : @plan.Hop,
  why : @plan.Why,
  changes~ : Bool = false,
  strong~ : Bool = false,
  at~ : String,
) -> Int32 {
  let (reach, when) : (@plan.Reach, @plan.When) = match from {
    Of(node, row, entity) =>
      (
        Told(
          node~,
          Cell(row, { from: entity, hops: [], column: hop.via, ty: Id(hop.to), }),
        ),
        when_of(node),
      )
    Held(line) => (Along(line~, hop), self.after(line))
    Chosen(line) => (Through(line~, hop), self.after(line))
    Listed(before) => (Item("\{before}\{hop.via}"), Round(0))
  }
  self.hold(hop.to, reach, why, changes~, strong~, when~, at~)
}

///|
/// A column that is copied from above is not there to be read: the way goes on to where it stands.
pub fn stored(
  program : @plan.Program,
  entity : String,
  hops : Array[@plan.Hop],
  column : String?,
) -> (Array[@plan.Hop], String?) {
  let out : Array[@plan.Hop] = []
  let mut at = entity
  let real = (at : String, column : String) => {
    if formula(program, at, column) is Some(Lookup(path)) {
      let (more, last) = stored(program, at, path.hops, Some(path.column))
      out.append(more)
      last.unwrap_or(column)
    } else {
      column
    }
  }
  for hop in hops {
    let via = real(at, hop.via)
    out.push({ ..hop, via, })
    at = hop.to
  }
  let last = column.map(c => real(at, c))
  (out, last)
}

///|
/// Reads a column, or only the way to a row, holding every row on it. Gives the last row and the column
/// as it is stored there.
fn Lines::walk(
  self : Lines,
  from : Start,
  hops : Array[@plan.Hop],
  column : String?,
  own : @plan.Why?,
  up : @plan.Why,
  at~ : String,
) -> (Start, String?) {
  let (hops, column) = stored(self.program, self.entity_at(from), hops, column)
  let mut here = from
  let mut why = own
  let read = (here : Start, column : String, why : @plan.Why?) => {
    if here is Held(line) &&
      why is Some(why) &&
      self.column(self.entity_at(here), column) is Some(c) &&
      c.varies() {
      ignore(self.also(line, why, changes=true, at~))
    }
  }
  for hop in hops {
    read(here, hop.via, why)
    here = Held(self.step(here, hop, up, at~))
    why = Some(up)
  }
  if column is Some(column) {
    read(here, column, why)
  }
  (here, column)
}

///|
/// The rows whose id this may come to, held for this reason, with all that is read to find them. More than one
/// where it is this or that: which of them it is may only be told later. None where it comes to no id, or to
/// that of a row that nothing here speaks of.
fn Lines::rows_of(
  self : Lines,
  id : @plan.Ast,
  sight : Sight,
  why : @plan.Why,
  changes~ : Bool = false,
) -> Array[Start] {
  let at = sight.at
  let begun = (start : Start) => {
    match start {
      Held(line) => [Start::Held(self.also(line, why, changes~, at~))]
      // What stands in one that is left out cannot change either: whoever changes it holds the anchor.
      Chosen(line) => {
        ignore(self.also(line, why, changes~, at~))
        [start]
      }
      Of(node, row, entity) =>
        // What was asked for is no row.
        if self.program.entity(entity) is Some(_) {
          [
            Held(
              self.hold(
                entity,
                Told(node~, IdOf(row)),
                why,
                changes~,
                when=when_of(node),
                at~,
              ),
            ),
          ]
        } else {
          []
        }
      // It is no row, and has no id.
      Listed(_) => []
    }
  }
  let along = (start : Start, path : @plan.Path) => {
    guard path.ty.points_to() is Some(to) else { return [] }
    let (here, column) = self.walk(
      start,
      path.hops,
      Some(path.column),
      sight.own,
      sight.up,
      at~,
    )
    let via = column.unwrap_or(path.column)
    let hop = self
      .hop(self.entity_at(here), via)
      .unwrap_or({ via, to, maybe: path.ty.nullable(), now: false, })
    [Start::Held(self.step(here, hop, why, changes~, at~))]
  }
  let said = (row : @plan.Row) => sight.rows.get(row).unwrap_or([])
  let me = match sight.me {
    Some(me) => [me]
    None => []
  }
  let out : Array[Start] = []
  for one in may_be(id) {
    let lines = match one {
      OfRow(row) => said(row).map(begun).flatten()
      Along(row, path) => said(row).map(start => along(start, path)).flatten()
      OfMe => me.map(begun).flatten()
      AlongMe(path) => me.map(start => along(start, path)).flatten()
      Named(name, to) => {
        let before = sight.item.map_or("", i => i.1)
        [
          Held(
            self.hold(
              to,
              Item("\{before}\{name}"),
              why,
              changes~,
              when=Round(0),
              at~,
            ),
          ),
        ]
      }
      Value(ast, to) =>
        [
          Held(
            self.hold(to, Told(node=0, ast), why, changes~, when=Round(0), at~),
          ),
        ]
    }
    for line in lines {
      if !out.contains(line) {
        out.push(line)
      }
    }
  }
  out
}

///|
/// Where one id comes from.
priv enum MayBe {
  OfRow(@plan.Row)
  Along(@plan.Row, @plan.Path)
  OfMe
  AlongMe(@plan.Path)
  /// The item of the payload with this name.
  Named(String, String)
  /// Known before anything is read, and it does not change while it is being done: what the other side has
  /// answered, what the credentials say, a setting, a constant.
  Value(@plan.Ast, String)
}

///|
/// All the ids an expression may come to. Every kind of expression is written here: one that is not would come
/// to a row that nobody holds, and nobody would be told.
fn may_be(id : @plan.Ast) -> Array[MayBe] {
  let value = (ty : @plan.TypePlan) => {
    match ty.points_to() {
      Some(to) => [Value(id, to)]
      None => []
    }
  }
  match id {
    IdOf(row) => [OfRow(row)]
    Cell(row, path) => [Along(row, path)]
    MineId => [OfMe]
    Mine(path) => [AlongMe(path)]
    Arg(name, ty) =>
      match ty.points_to() {
        Some(to) => [Named(name, to)]
        None => []
      }
    Answer(_, ty) | Claim(_, ty) | Setting(_, ty) | Lit(Of(ty, _)) => value(ty)
    // An id is only ever written down with its type.
    Lit(
      NoValue
      | Text(_)
      | Int(_)
      | Bool(_)
      | Span(_)
      | Decimal(_, _)
      | Choice(_)
      | Empty
      | Forever,
    ) => []
    // A moment.
    Now | EvenLate(_) | Received => []
    // Yes or no, or how many.
    IsLive(_, _)
    | Held(_)
    | IfGiven(_, _)
    | Beside(_)
    | Newborn(_)
    | HowMany(_) => []
    Apply(op, parts) =>
      match op {
        // The same id with less around it, and one or the other.
        There | Opened | OrElse | OrErased | OrHidden | OrKeep =>
          parts.map(may_be).flatten()
        // What is asked in order to choose is not what it comes to.
        If | Inside => parts[1:].to_owned().map(may_be).flatten()
        // Yes or no.
        Less
        | AtMost
        | Equal
        | In
        | Contains
        | And
        | Or
        | Not
        | IsNone
        | Known(_)
        | UnlessErased(_) => []
        // A number, a moment, a length of time, a day, a digest.
        Add
        | Sub
        | Times
        | Over(_)
        | Later
        | Since
        | Digest(_)
        | DateOf
        | WeekdayOf
        | MinuteOfDay
        | MomentOf
        | DaysAfter => []
      }
  }
}

///|
/// Everything an expression reads is held.
fn Lines::ask(self : Lines, ast : @plan.Ast, sight : Sight) -> Unit {
  let sight = { ..sight, rows: sight.rows.copy(), }
  let { own, up, at, .. } = sight
  ast.look(line="", me="", x => {
    match x {
      Column(row, read) => {
        let (start, why) = match row {
          Some(Beside(_) as row) => (sight.rows.get(row), Some(sight.other))
          Some(row) => (sight.rows.get(row), own)
          None => (sight.me.map(me => [me]), sight.his)
        }
        // There is none where he who asks has no row, and where it is a row of a set: see `Set` below.
        for start in start.unwrap_or([]) {
          ignore(
            self.walk(
              start,
              read.hops(),
              read.path.map(p => p.column),
              why,
              up,
              at~,
            ),
          )
        }
      }
      Row(b, side) => {
        let row = @plan.Row::Beside(b.number)
        sight.rows.remove(row)
        if side <= 0 && b.within() is Some((_, _, id)) {
          ignore(self.rows_of(id, sight, NoneAnchor))
        }
        if side >= 0 {
          let lines = match b.its_id() {
            Some(id) => self.rows_of(id, sight, sight.other)
            None => {
              // It is found by what it says. By a key of which a column can change it could be
              // another one by now.
              let changes = b
                .same_columns()
                .iter()
                .any(c => self.column(b.entity, c) is Some(c) && c.varies())
              // Only the check of an item asks for such a row.
              sight.item.map_or([], item => {
                [
                  Held(
                    self.hold(
                      b.entity,
                      Tied(item.0),
                      if changes {
                        FoundByKey
                      } else {
                        sight.other
                      },
                      changes~,
                      when=Round(1),
                      at~,
                    ),
                  ),
                ]
              })
            }
          }
          if lines is [_, ..] {
            sight.rows[row] = lines
          }
        }
      }
      Live(who, id) =>
        for line in self.rows_of(id, sight, up, changes=true) {
          self.counts(who, line, up, at)
        }
      // The rows of a set are held by its anchor: see `sets`.
      Set(_) => ()
    }
  })
}

///|
/// Everything that tells whether he counts, from his own row on.
fn Lines::counts(
  self : Lines,
  who : @plan.WhoPlan,
  him : Start,
  why : @plan.Why,
  at : String,
) -> Unit {
  let mut here = him
  for w in who.layers() {
    let sight : Sight = {
      rows: Map([]),
      me: Some(here),
      own: None,
      his: None,
      up: why,
      other: why,
      item: None,
      at,
    }
    for t in w.terms() {
      self.ask(t.cond, sight)
    }
    if w.layer is Some(l) &&
      self.rows_of(Mine(l.through), sight, why, changes=true) is [next, ..] {
      here = next
    }
  }
}

///|
/// What is held whatever comes of it. Gives the row of the caller.
fn Lines::begins(self : Lines) -> Start? {
  let received = () => {
    ignore(
      self.hold(
        "_Received_",
        Received,
        Received,
        when=Round(0),
        at=root_name(self.tree.root),
      ),
    )
  }
  let answered = (name : String) => {
    guard self.program.process(name) is Some(p) else { return }
    if !(self.tree.root is Unknown(_)) {
      received()
    }
    let why : @plan.Why = if self.tree.caused is [[_, ..], ..] {
      Answered
    } else {
      AnsweredLate
    }
    ignore(self.hold(p.entity, Cause, why, when=Round(0), at=name))
  }
  match self.tree.root {
    Asked(name) => return self.program.ask(name).bind(a => self.asked(a))
    Completed(name)
    | Failed(name)
    | LateCompleted(name)
    | LateFailed(name)
    | TurnedCompleted(name)
    | TurnedFailed(name)
    | Unknown(name)
    | Nowhere(name) => answered(name)
    Due(name) =>
      if self.program.timer(name) is Some(t) {
        let line = self.hold(t.entity, Cause, Due, when=Round(0), at=name)
        self.ask(t.while_, {
          rows: Map([(Host, [Held(line)])]),
          me: None,
          own: None,
          his: None,
          up: DueUp,
          other: DueUp,
          item: None,
          at: name,
        })
      }
    Seed => ()
  }
  None
}

///|
fn root_name(root : @plan.RootKey) -> String {
  match root {
    Asked(name)
    | Completed(name)
    | Failed(name)
    | LateCompleted(name)
    | LateFailed(name)
    | TurnedCompleted(name)
    | TurnedFailed(name)
    | Unknown(name)
    | Nowhere(name)
    | Due(name) => name
    Seed => ""
  }
}

///|
/// What an interaction holds before it is decided, and what its decision reads.
fn Lines::asked(self : Lines, ask : @plan.AskPlan) -> Start? {
  let layers = ask.who.layers().filter(w => w.of is Some(_))
  let lines : Array[Int32] = []
  for i, w in layers {
    guard w.of is Some(of) else { continue }
    // The one who signed in is the first.
    let reach = @plan.Reach::Layer(layers.length() - 1 - i)
    // Who writes what is asked of his own row takes the strongest lock, so it is enough that he stays
    // there. Erasing him does not.
    let mut personal = false
    for t in w.terms() {
      t.cond.walk(x => {
        if x is Mine({ hops: [], column, .. }) &&
          of.column(column) is Some(c) &&
          c.ty.personal() {
          personal = true
        }
      })
    }
    let line = self.hold(
      of.name,
      reach,
      Caller,
      changes=personal,
      when=Round(0),
      at=ask.name,
    )
    lines.push(line)
    let sight : Sight = {
      rows: Map([]),
      me: Some(Held(line)),
      own: None,
      his: None,
      up: CallerUp,
      other: CallerUp,
      item: None,
      at: ask.name,
    }
    for t in w.terms() {
      self.ask(t.cond, sight)
    }
    if w.layer is Some(l) {
      ignore(
        self.walk(
          Held(line),
          l.through.hops,
          Some(l.through.column),
          None,
          CallerUp,
          at=ask.name,
        ),
      )
    }
  }
  let me = lines.get(0).map(l => Start::Held(l))
  let of_payload : Map[@plan.Row, Array[Start]] = Map([
    (Event, [Of(0, Event, ask.name)]),
  ])
  for p in ask.placed() {
    let his = match layers.search_by(w => w.same_kind(p.who)) {
      Some(i) => Some(Start::Held(lines[i]))
      None => me
    }
    self.named(ask, p, his)
  }
  // A check speaks of what it is said of as a host is spoken of, be it a row or a payload.
  let checked = (checks : Array[@plan.CheckPlan], of : Start, at : String) => {
    for c in checks {
      self.ask(c.cond, {
        rows: Map([(Host, [of])]),
        me,
        own: Some(Up),
        his: Some(Caller),
        up: Up,
        other: Up,
        item: None,
        at,
      })
    }
  }
  checked(ask.checks, Of(0, Event, ask.name), ask.name)
  for p in ask.placed() {
    if p.item.ty.innermost() is Record(record) {
      checked(record.checks, Listed("\{p.at}."), "\{ask.name}.\{p.at}")
    }
  }
  for need in ask.needs {
    let sight : Sight = {
      rows: of_payload,
      me,
      own: Some(Needs),
      his: Some(Caller),
      up: NeedsUp,
      other: NeedsUp,
      item: None,
      at: ask.name,
    }
    need.find.expressions(x => self.ask(x, sight))
    let line = match need.find {
      ById(id, missing=_) | ByMaybe(id, none=_, missing=_) =>
        self.hold(
          need.entity,
          Told(node=0, id),
          Needs,
          when=Round(1),
          at=ask.name,
        )
      ByKey(key~, cells, missing=_) | OrBorn(key~, cells, rest=_) => {
        self.keys.push({
          key: Of(entity=need.entity, key~, cells),
          why: LookedFor,
          node: 0,
          when: Round(0),
          at: ask.name,
        })
        self.hold(
          need.entity,
          Keyed(node=0, key~, cells),
          Needs,
          when=Round(1),
          at=ask.name,
        )
      }
      OwnRow => continue
    }
    let rows = of_payload.copy()
    rows[Host] = [Held(line)]
    self.ask(need.cond, { ..sight, rows, })
  }
  for n, read in ask.reads {
    self.reads(ask, n, read)
  }
  match ask.once {
    Some(PerCaller(_)) =>
      self.keys.push({
        key: Once,
        why: Once,
        node: 0,
        when: Round(0),
        at: ask.name,
      })
    Some(Reported(_, sent_as=_)) => {
      self.keys.push({
        key: Once,
        why: Reported,
        node: 0,
        when: Round(0),
        at: ask.name,
      })
      ignore(
        self.hold("_Received_", Received, Received, when=Round(0), at=ask.name),
      )
    }
    None => ()
  }
  me
}

///|
/// A row the payload names.
fn Lines::named(
  self : Lines,
  ask : @plan.AskPlan,
  p : @plan.PlacedPlan,
  me : Start?,
) -> Unit {
  let to = match (p.item.whose, p.item.ty.innermost().points_to()) {
    (Some(whose), _) => whose.to
    (None, Some(to)) => to
    (None, None) => return
  }
  let at = "\{ask.name}.\{p.at}"
  let hold = (why : @plan.Why, changes : Bool) => {
    self.hold(to, Item(p.at), why, changes~, when=Round(0), at~)
  }
  if p.item.missing is Some(_) {
    ignore(hold(Present, false))
  }
  if p.item.seen {
    ignore(hold(Seen, true))
  }
  guard p.item.whose is Some(whose) else { return }
  let before = p.names[:p.names.length() - 1].iter().map(n => "\{n}.").join("")
  let ask_it = (
    cond : @plan.Ast,
    own : @plan.Why,
    up : @plan.Why,
    other : @plan.Why,
  ) => {
    let line = hold(own, false)
    self.ask(cond, {
      rows: Map([(Line, [Held(line)])]),
      me,
      own: Some(own),
      his: Some(Caller),
      up,
      other,
      item: Some((p.at, before)),
      at,
    })
  }
  match whose.by {
    Anyones => ()
    His(ways) =>
      for way in ways {
        ask_it(way.1, Mine, MineUp, MineUp)
      }
    Code(column, item, ty) =>
      ask_it(
        Apply(Equal, [Cell(Line, column), Arg(item, ty)]),
        WhoKnows,
        MineUp,
        MineUp,
      )
  }
  for also in whose.also {
    match also {
      Never(his) => ask_it(Apply(Not, [his]), Mine, MineUp, MineUp)
      Fits(_, there) => ask_it(there, GoesWith, MineUp, GoesWithOther)
    }
  }
}

///|
/// What the decision may ask for. Which rows that comes to is known when it has been tried.
fn Lines::reads(
  self : Lines,
  ask : @plan.AskPlan,
  n : Int32,
  read : @plan.GuardedPlan,
) -> Unit {
  let at = ask.name
  let copied = (line : Int32, columns : Array[String]) => {
    for c in columns {
      ignore(self.walk(Held(line), [], Some(c), None, Up, at~))
    }
  }
  match read {
    One(entity~, key~, columns~, as_read=_) => {
      if key is Some(key) &&
        self.program.limits_of(entity).bind(l => l.keys.get(key)) is Some(plan) {
        self.keys.push({
          // Only the decision knows with what it will ask.
          key: Of(
            entity~,
            key~,
            plan.columns.map(column => {
              column,
              value: Lit(NoValue),
              left_out: [],
              over: None,
            }),
          ),
          why: LookedFor,
          node: 0,
          when: Rehearsed,
          at,
        })
      }
      let line = self.hold(entity, Read(n), Read, when=Rehearsed, at~)
      copied(line, columns)
    }
    All(
      entity~,
      within~,
      where_~,
      columns~,
      may_leave_out=_,
      order=_,
      as_read=_,
      may_grow=_,
    ) => {
      if self.hop(entity, within) is Some(hop) {
        ignore(
          self.hold(hop.to, ReadAnchor(n), ReadAnchor, when=Rehearsed, at~),
        )
      }
      let line = self.hold(entity, Read(n), ReadOf, when=Rehearsed, at~)
      copied(line, columns)
      if where_ is Some(where_) {
        self.ask(where_, {
          rows: Map([(Line, [Chosen(line)])]),
          me: None,
          own: None,
          his: None,
          up: Up,
          other: Up,
          item: None,
          at,
        })
      }
    }
  }
}

///|
/// The node of this kind this effect has brought about.
fn Lines::came_of(
  self : Lines,
  from : @plan.FromPlan,
  is_it : (@plan.HappensPlan) -> Bool,
) -> Int32? {
  self.born_of
  .get(from)
  .bind(all => {
    all.iter().find_first(n => is_it(self.tree.nodes[n].plan.happens))
  })
}

///|
/// A rule, for the rows it is about.
fn Lines::does(self : Lines, i : Int32, me : Start?) -> Unit {
  let doing = self.tree.doings[i]
  let step = doing.step()
  let node = doing.node
  let { plan: { entity: of, .. }, newborn, .. } = self.tree.nodes[node]
  let at = step.name
  let when = when_of(node)
  let from = (branch : @plan.BranchPlan, effect : Int32) => {
    step.from(node~, step=doing.place, branch~, effect~)
  }
  let mut why : @plan.Why = HostAsked
  let mut strong = false
  for a in doing.arms {
    guard step.arms[a].then is Apply(effects) else { continue }
    for e in effects {
      let (more, columns) : (@plan.Why, Array[String]) = match e {
        Set(c) | SetIfGiven(c) => (Host, [c.column])
        Moves(column~, to~, ..) =>
          (
            if self.erases(step.entity, column, to) {
              Erased
            } else {
              Host
            },
            [column],
          )
        Remove => (Removed, [])
        Born(_, entity=_) => continue
      }
      let rank = (w : @plan.Why) => {
        match w {
          HostAsked => 0
          Host => 2
          Erased => 3
          _ => 4
        }
      }
      if rank(more) > rank(why) {
        why = more
      }
      strong = strong ||
        columns.iter().any(c => self.is_counted(step.entity, c))
    }
  }
  // A row that this dispatch has given birth to is nobody else's yet.
  let host = if doing.same_row && newborn {
    Start::Of(node, Event, of)
  } else {
    Held(
      self.hold(
        step.entity,
        Hosts(node~, rule=step.name),
        why,
        strong~,
        when~,
        at~,
      ),
    )
  }
  let sight : Sight = {
    rows: Map([(Event, [Of(node, Event, of)]), (Was, [Of(node, Was, of)])]),
    me,
    own: None,
    his: Some(Caller),
    up: Up,
    other: Up,
    item: None,
    at,
  }
  // Which of several has its turn first is told by what is read here, when the layer begins.
  for turn in step.turns {
    turn.line.by.each(by => self.ask(by.of, sight))
  }
  let look_for = (key : Int32, cells : Array[@plan.CellPlan]) => {
    self.keys.push({
      key: Of(entity=step.entity, key~, cells),
      why: LookedFor,
      node,
      when,
      at,
    })
  }
  let write = (sight : Sight, branch : @plan.BranchPlan, then : @plan.ThenPlan) => {
    let rows = sight.rows.copy()
    match
      then
      .change()
      .bind(effect => self.came_of(from(branch, effect), h => h is Changed(_))) {
      Some(n) => rows[After] = [Of(n, Event, step.entity)]
      None => if rows.get(Host) is Some(host) { rows[After] = host }
    }
    then.expressions(x => self.ask(x, { ..sight, rows, }))
  }
  match step.host {
    At(ById(id, missing=_)) | At(ByMaybe(id, none=_, missing=_)) =>
      self.ask(id, sight)
    At(ByKey(key~, cells, missing=_)) => {
      cells.each(c => self.ask(c.value, sight))
      look_for(key, cells)
    }
    At(OrBorn(key~, cells, rest~)) => {
      [..cells, ..rest].each(c => self.ask(c.value, sight))
      look_for(key, cells)
    }
    At(OwnRow) => ()
    Each(each) => {
      self.ask(each.of, sight)
      ignore(self.hold(each.anchor, Told(node~, each.of), Sweep, when~, at~))
      let rows = sight.rows.copy()
      let from = if host is Held(line) { Start::Chosen(line) } else { host }
      rows[Line] = [from]
      rows[Host] = [from]
      self.ask(each.where_, { ..sight, rows, })
    }
  }
  for one in step.branches() {
    if one.0 is (Missing | Nobody) {
      write(sight, one.0, one.1)
    }
  }
  let arms = (host : Start) => {
    let rows = sight.rows.copy()
    rows[Host] = [host]
    let sight = { ..sight, rows, }
    let last = doing.arms.last().unwrap_or(-1)
    for a, arm in step.arms {
      guard a <= last else { break }
      match arm.if_ {
        When(cond) => self.ask(cond, sight)
        Judged(_, x, y, called=_) => {
          self.ask(x, sight)
          self.ask(y, sight)
        }
        Always | Otherwise => ()
      }
      if doing.arms.contains(a) {
        write(sight, Arm(a), arm.then)
      }
    }
  }
  arms(host)
  if step.host is At(OrBorn(_, key=_, rest=_)) &&
    self.came_of(from(Newborn, 0), h => h is Born) is Some(n) {
    arms(Of(n, Event, step.entity))
  }
}

///|
fn Lines::erases(
  self : Lines,
  entity : String,
  column : String,
  state : String,
) -> Bool {
  self.column(entity, column) is Some({ how: State(plan), .. }) &&
  plan.erases.contains(state)
}

///|
/// What has to be held because of what has happened to the row of a node.
fn Lines::happens(self : Lines, n : Int32) -> Unit {
  let { plan, ways, newborn, by, .. } = self.tree.nodes[n]
  let entity = plan.entity
  let now = Start::Of(n, Event, entity)
  let was = Start::Of(n, Was, entity)
  let limits = self.program.limits_of(entity)
  let at = match plan.from {
    Some(from) => from.rule
    None => root_name(self.tree.root)
  }
  let sight = (up : @plan.Why) => Sight::{
    rows: Map([(Host, [now])]),
    me: None,
    own: None,
    his: None,
    up,
    other: up,
    item: None,
    at,
  }
  match plan.happens {
    Asked | Answered | Due => ()
    Born => {
      let columns = self.program.entity(entity).map_or([], e => e.columns)
      if limits is Some(limits) {
        for i, key in limits.keys {
          // In a state in which the key does not hold it does not take it.
          if key.while_ is Some((column, states)) &&
            ways
            .iter()
            .all(w => w.get(column) is Some(Choice(s)) && !states.contains(s)) {
            continue
          }
          self.key(n, i, key, Event, Gained)
          if key.replays {
            ignore(
              self.hold(
                entity,
                Keyed(node=n, key=i, self.cells_of(entity, key, Event)),
                Again,
                changes=self.tells_more(entity) ||
                  self.replays_by_what_changes(entity, limits),
                when=when_of(n),
                at~,
              ),
            )
          }
        }
        for one in limits.sequences {
          for c in one.1 {
            if self.hop(entity, c) is Some(hop) {
              ignore(self.step(now, hop, Numbered, at~))
            }
          }
        }
      }
      self.enters(now, entity, None, ways, at)
      self.totals(now, entity, None, Total, at)
      self.limits_ask(now, entity, at)
      self.puts(n, entity, columns, at)
    }
    Enters(column~, state~) => {
      if limits is Some(limits) {
        for g in limits.gates {
          if g.column == column && g.state == state {
            self.ask(g.cond, sight(if newborn { GateBirth } else { GateMove }))
          }
        }
      }
      for p in self.program.processes {
        if p.entity == entity && p.column == column && p.starts.contains(state) {
          for s in p.sends {
            self.ask(s.value, sight(SentUp))
          }
        }
      }
      if !newborn && self.erases(entity, column, state) {
        self.erased(n, entity, at)
      }
    }
    Changed(columns) => {
      if limits is Some(limits) {
        for i, key in limits.keys {
          let own = key.columns.iter().any(c => columns.contains(c))
          let mut gains = own
          let mut gives = own
          if key.while_ is Some((column, states)) &&
            self.moved(by, plan, column) is Some((starts, to)) {
            if states.contains(to) {
              gains = gains || starts.iter().any(s => !states.contains(s))
            } else {
              gives = gives || starts.iter().any(s => states.contains(s))
            }
          }
          if gives {
            self.key(n, i, key, Was, GivenUp)
          }
          if gains {
            self.key(n, i, key, Event, Gained)
          }
        }
      }
      self.enters(now, entity, Some(columns), ways, at)
      self.totals(now, entity, Some(columns), Total, at)
      // Where it now hangs on another one, the one before has changed as well.
      for d in self.program.derived {
        if d.source == entity &&
          !(d.formula is Lookup(_)) &&
          d.by.columns().iter().any(c => columns.contains(c)) {
          self.total(was, d, Total, at)
        }
      }
      self.limits_ask(now, entity, at)
      self.timers_ask(now, entity, at)
      self.below(now, entity, columns, at)
      self.puts(n, entity, columns.filter_map(c => self.column(entity, c)), at)
    }
    Removed => {
      // The one the rule is about is held as that already.
      let too = by < 0 ||
        self.tree.doings[by].step().entity != entity ||
        self.program
        .pointing_at(entity)
        .iter()
        .any(p => p.too && p.entity == entity)
      if too {
        ignore(self.hold(entity, Row(node=n), RemovedToo, when=when_of(n), at~))
      }
      if limits is Some(limits) {
        for i, key in limits.keys {
          self.key(n, i, key, Was, GivenUp)
        }
      }
      self.totals(was, entity, None, RemovedParent, at)
    }
  }
}

///|
/// From where to where the change of this node moves this state.
fn Lines::moved(
  self : Lines,
  by : Int32,
  plan : @plan.NodePlan,
  column : String,
) -> (Array[String], String)? {
  guard by >= 0 &&
    plan.from is Some({ branch: Arm(a), .. }) &&
    self.tree.doings[by].step().arms[a].then is Apply(effects) else {
    return None
  }
  for e in effects {
    if e is Moves(column=c, from~, to~, ..) && c == column {
      return Some((from, to))
    }
  }
  None
}

///|
fn Lines::cells_of(
  self : Lines,
  entity : String,
  key : @plan.KeyPlan,
  row : @plan.Row,
) -> Array[@plan.CellPlan] {
  key.columns.map(column => {
    let ty = self.column(entity, column).map_or(@plan.TypePlan::Json, c => c.ty)
    let path : @plan.Path = { from: entity, hops: [], column, ty, }
    { column, value: Cell(row, path), left_out: [], over: None, }
  })
}

///|
fn Lines::key(
  self : Lines,
  node : Int32,
  i : Int32,
  key : @plan.KeyPlan,
  row : @plan.Row,
  why : @plan.KeyWhy,
) -> Unit {
  let entity = self.tree.nodes[node].plan.entity
  self.keys.push({
    key: Of(entity~, key=i, self.cells_of(entity, key, row)),
    why,
    node,
    when: when_of(node),
    at: "\{entity} (\{key.columns.join(", ")})",
  })
}

///|
/// Handing back the row that is there tells more than its id. What keeps a record of having been done
/// once never does.
fn Lines::tells_more(self : Lines, entity : String) -> Bool {
  guard self.tree.root is Asked(name) &&
    self.program.ask(name) is Some(ask) &&
    ask.once is None else {
    return false
  }
  (
    self.program.limits_of(entity) is Some(limits) &&
    limits.keys.iter().any(k => k.replays && k.gives_back is [_, ..])
  ) ||
  (ask.outcome is StateOrNumber(entity=e, column=_) && e == entity)
}

///|
/// The row is found by its key and compared with what is told again: whether anything of that can have
/// changed.
fn Lines::replays_by_what_changes(
  self : Lines,
  entity : String,
  limits : @plan.LimitsPlan,
) -> Bool {
  self.program
  .entity(entity)
  .map_or(false, e => {
    e.columns
    .iter()
    .any(c => !(c.how is (Caller(_) | Derived)) && c.ty.personal())
  }) ||
  limits.keys
  .iter()
  .any(k => {
    k.replays &&
    k.columns.iter().any(c => self.column(entity, c) is Some(c) && c.varies())
  })
}

///|
/// A row comes into the batches somebody goes by: born, or changed in a column that tells whether it
/// is one of those that are meant.
fn Lines::enters(
  self : Lines,
  from : Start,
  entity : String,
  columns : Array[String]?,
  ways : Array[Known],
  at : String,
) -> Unit {
  for b in self.sets {
    guard b.entity == entity else { continue }
    if columns is Some(columns) {
      guard !b.each_row && b.looks_at.iter().any(c => columns.contains(c)) else {
        continue
      }
    }
    if ways is [_, ..] &&
      ways.iter().all(w => settled(b.where_, [(b.row, w)]) == Some(false)) {
      continue
    }
    guard self.hop(entity, b.within) is Some(hop) else { continue }
    let anchor = self.step(from, hop, b.enters, at~)
    if b.shut is Some(shut) {
      self.ask(shut, {
        rows: Map([(Host, [from]), (Event, [Held(anchor)])]),
        me: None,
        own: Some(b.enters),
        his: None,
        up: Up,
        other: Up,
        item: None,
        at,
      })
    }
  }
}

///|
/// The totals that change with a row, or with these columns of it, and those above them.
fn Lines::totals(
  self : Lines,
  from : Start,
  entity : String,
  columns : Array[String]?,
  why : @plan.Why,
  at : String,
) -> Unit {
  for d in self.program.derived {
    guard d.source == entity && !(d.formula is Lookup(_)) else { continue }
    if columns is Some(columns) {
      guard d.own_columns().iter().any(c => columns.contains(c)) else {
        continue
      }
    }
    self.total(from, d, why, at)
  }
}

///|
fn Lines::total(
  self : Lines,
  from : Start,
  d : @plan.DerivedPlan,
  why : @plan.Why,
  at : String,
) -> Unit {
  let projects = self.program.projects(d)
  // With the last of them the row goes that stands for them. One that is only made takes none away.
  let strong = self.is_counted(d.entity, d.column) ||
    (
      projects &&
      !(from is Of(node, Event, _) && self.tree.nodes[node].plan.happens is Born)
    )
  let line = match d.by {
    Refers(column) => {
      guard self.hop(d.source, column) is Some(hop) else { return }
      self.step(from, hop, why, strong~, at~)
    }
    Alike(pairs) => {
      guard self.program.key_of_group(d) is Some(key) else { return }
      let (reach, of, node, when) : (
        @plan.Reach,
        @plan.KeyedPlan,
        Int32,
        @plan.When,
      ) = match from {
        Of(node, row, _) => {
          let cells = pairs.filter_map(p => {
            guard self.column(d.source, p.0) is Some(c) else { return None }
            let path : @plan.Path = {
              from: d.source,
              hops: [],
              column: p.0,
              ty: c.ty,
            }
            Some(@plan.CellPlan::{
              column: p.1,
              value: Cell(row, path),
              left_out: [],
              over: None,
            })
          })
          (
            Keyed(node~, key~, cells),
            Of(entity=d.entity, key~, cells),
            node,
            when_of(node),
          )
        }
        Held(line) =>
          (
            KeyedAs(line~, key~, pairs),
            As(entity=d.entity, key~, line~, pairs),
            @plan.node_of(self.rows, line).unwrap_or(0),
            self.after(line),
          )
        // Neither is a row that changes.
        Listed(_) | Chosen(_) => return
      }
      if !self.keys
        .iter()
        .any(k => k.key == of && k.node == node && k.why is Counted) {
        self.keys.push({
          key: of,
          why: Counted,
          node,
          when,
          at: "\{d.entity}.\{d.column}",
        })
      }
      self.hold(d.entity, reach, why, strong~, when~, at~)
    }
  }
  if projects {
    self.stands_for(from, line, d, at)
  }
  self.follow(line, d.entity, d.column, at)
}

///|
/// The row that stands for these is made or goes: what is computed from it changes too, and it comes into sets
/// somebody goes by. It may not be there yet, so what it hangs on is told by the row it is made of.
fn Lines::stands_for(
  self : Lines,
  from : Start,
  line : Int32,
  d : @plan.DerivedPlan,
  at : String,
) -> Unit {
  guard d.by is Alike(pairs) else { return }
  let there = (column : String) => {
    pairs.iter().find_first(p => p.1 == column).map_or(column, p => p.0)
  }
  for b in self.sets {
    guard b.entity == d.entity &&
      self.hop(d.source, there(b.within)) is Some(hop) else {
      continue
    }
    let anchor = self.step(from, hop, b.enters, at~)
    if b.shut is Some(shut) {
      self.ask(shut, {
        rows: Map([(Host, [Held(line)]), (Event, [Held(anchor)])]),
        me: None,
        own: Some(b.enters),
        his: None,
        up: Up,
        other: Up,
        item: None,
        at,
      })
    }
  }
  for above in self.program.derived {
    guard above.source == d.entity && !(above.formula is Lookup(_)) else {
      continue
    }
    let by : @plan.GroupPlan = match above.by {
      Refers(column) => Refers(there(column))
      Alike(pairs) => Alike(pairs.map(p => (there(p.0), p.1)))
    }
    self.total(from, { ..above, source: d.source, by, }, TotalUp, at)
  }
}

///|
/// This column of the rows of a line has changed, not by a rule but along with something else.
fn Lines::follow(
  self : Lines,
  line : Int32,
  entity : String,
  column : String,
  at : String,
) -> Unit {
  if self.followed.contains((line, column)) {
    return
  }
  self.followed.push((line, column))
  let columns = [column]
  let from = Start::Held(line)
  self.enters(from, entity, Some(columns), [], at)
  self.totals(from, entity, Some(columns), TotalUp, at)
  self.limits_ask(from, entity, at)
  self.timers_ask(from, entity, at)
  self.below(from, entity, columns, at)
}

///|
/// What has to hold of the row at any time is asked again before the commit.
fn Lines::limits_ask(
  self : Lines,
  from : Start,
  entity : String,
  at : String,
) -> Unit {
  guard self.program.limits_of(entity) is Some(limits) else { return }
  for c in limits.checks {
    self.ask(c.cond, {
      rows: Map([(Host, [from])]),
      me: None,
      own: None,
      his: None,
      up: LimitUp,
      other: LimitUp,
      item: None,
      at,
    })
  }
}

///|
/// Of a row that is changed it is asked whether its timers still have something to wait for: where they have not, they
/// forget for which moment they went off.
fn Lines::timers_ask(
  self : Lines,
  from : Start,
  entity : String,
  at : String,
) -> Unit {
  for t in self.program.timers {
    guard t.entity == entity else { continue }
    self.ask(t.while_, {
      rows: Map([(Host, [from])]),
      me: None,
      own: None,
      his: None,
      up: DueUp,
      other: DueUp,
      item: None,
      at,
    })
  }
}

///|
/// The rows further down of which something goes by one of these columns: a limit has to hold of what it is now, and a
/// timer may have nothing left to wait for.
fn Lines::below(
  self : Lines,
  from : Start,
  entity : String,
  columns : Array[String],
  at : String,
) -> Unit {
  for limits in self.program.limits {
    for c in limits.checks {
      self.go_by(
        limits.entity,
        c.cond,
        LimitUp,
        LimitUp,
        from,
        entity,
        columns,
        at,
      )
    }
  }
  for t in self.program.timers {
    self.go_by(t.entity, t.while_, DueUp, Waits, from, entity, columns, at)
  }
}

///|
/// Holds the rows of `of` that `cond` is about where it goes by one of these columns of the rows of `from`: for
/// `why`, and those on the way to them for `up`.
fn Lines::go_by(
  self : Lines,
  of : String,
  cond : @plan.Ast,
  up : @plan.Why,
  why : @plan.Why,
  from : Start,
  entity : String,
  columns : Array[String],
  at : String,
) -> Unit {
  for above in above(self.program, of, cond) {
    guard above.entity() == entity && columns.contains(above.column) else {
      continue
    }
    let mut line = match from {
      Held(line) => line
      Of(node, _, _) =>
        self.hold(entity, Row(node~), up, when=when_of(node), at~)
      Listed(_) | Chosen(_) => continue
    }
    for j = above.hops.length() - 1; j >= 0; j = j - 1 {
      let (entity, why) = if j == 0 {
        (of, why)
      } else {
        (above.hops[j - 1].to, up)
      }
      line = self.hold(
        entity,
        Within(line~, above.hops[j].via),
        why,
        when=self.after(line),
        at~,
      )
    }
    if why is Waits {
      self.timers_ask(Held(line), of, at)
    }
  }
}

///|
/// What is written into these columns points at rows that have to stay there, or is somebody's.
fn Lines::puts(
  self : Lines,
  node : Int32,
  entity : String,
  columns : Array[@plan.ColumnPlan],
  at : String,
) -> Unit {
  let from = Start::Of(node, Event, entity)
  for c in columns {
    if self.strong is Some(strong) &&
      self.hop(entity, c.name) is Some(hop) &&
      strong.contains(hop.to) {
      ignore(self.step(from, hop, PointedAt, at~))
    }
    if c.ty.personal() {
      for o in owners(c) {
        guard self.hop_of_owner(entity, o) is Some((hops, hop)) else {
          continue
        }
        let (here, _) = self.walk(from, hops, None, None, Owner, at~)
        ignore(self.step(here, hop, Owner, at~))
      }
    }
  }
}

///|
/// Whose the column is, not who may see it besides.
fn owners(c : @plan.ColumnPlan) -> Array[@plan.OwnerPlan] {
  c.owners.filter(o => !o.shared)
}

///|
/// The way from a row to the person something of it belongs to; None where the row is he.
fn Lines::hop_of_owner(
  self : Lines,
  entity : String,
  o : @plan.OwnerPlan,
) -> (Array[@plan.Hop], @plan.Hop)? {
  let (hops, column) = stored(
    self.program,
    entity,
    o.path.hops,
    Some(o.path.column),
  )
  let last = hops.last().map_or(entity, h => h.to)
  column.bind(c => self.hop(last, c)).map(hop => (hops, hop))
}

///|
/// The person of this row is erased: all that is his is cleared, wherever it stands, and what changes
/// with it changes.
///
/// A key that has something of it is not locked. Nobody can be told that it is free before this is
/// committed, and nobody of this dispatch can take it, for the keys are looked at before.
fn Lines::erased(
  self : Lines,
  node : Int32,
  entity : String,
  at : String,
) -> Unit {
  let him = self.hold(entity, Row(node~), Erased, when=when_of(node), at~)
  for e in self.program.entities {
    for c in e.columns {
      guard c.ty.personal() else { continue }
      for o in owners(c) {
        guard o.to == entity else { continue }
        let strong = self.is_counted(e.name, c.name)
        match self.hop_of_owner(e.name, o) {
          None => if e.name == entity { self.follow(him, entity, c.name, at) }
          Some((hops, hop)) => {
            let ways = [..hops, hop]
            let mut line = him
            for j = ways.length() - 1; j >= 0; j = j - 1 {
              line = self.hold(
                if j == 0 {
                  e.name
                } else {
                  ways[j - 1].to
                },
                Within(line~, ways[j].via),
                if j == 0 {
                  ErasedOf
                } else {
                  Owner
                },
                strong~,
                when=self.after(line),
                at~,
              )
            }
            self.follow(line, e.name, c.name, at)
          }
        }
      }
    }
  }
}

///|
/// Rows that give up a key another row of the same dispatch takes are written twice, and with the second
/// time the database looks again at what they point at.
fn Lines::gives_up(self : Lines, strong : Array[String]) -> Unit {
  for limits in self.program.limits {
    let entity = limits.entity
    let hops = self.program
      .entity(entity)
      .map_or([], e => e.columns)
      .filter_map(c => self.hop(entity, c.name))
      .filter(h => strong.contains(h.to))
    guard hops is [_, ..] else { continue }
    for key in limits.keys {
      let gives : Array[Int32] = []
      let takes : Array[Int32] = []
      let mut many = false
      for n, node in self.tree.nodes {
        guard node.plan.entity == entity &&
          node.plan.happens is Changed(columns) else {
          continue
        }
        let own = key.columns.iter().any(c => columns.contains(c))
        let mut gains = own
        let mut gone = own
        if key.while_ is Some((column, states)) &&
          self.moved(node.by, node.plan, column) is Some((starts, to)) {
          gains = gains ||
            (states.contains(to) && starts.iter().any(s => !states.contains(s)))
          gone = gone ||
            (!states.contains(to) && starts.iter().any(s => states.contains(s)))
        }
        if gains {
          takes.push(n)
        }
        if gone {
          gives.push(n)
        }
        if (gains || gone) &&
          (self.tree.is_batch(node.by) || self.tree.repeats(node.by)) {
          many = true
        }
      }
      for n in gives {
        if takes.iter().any(t => many || t != n) {
          for hop in hops {
            ignore(
              self.step(
                Of(n, Event, entity),
                hop,
                GivesUpKey,
                at=self.tree.nodes[n].plan.from.map_or("", f => f.rule),
              ),
            )
          }
        }
      }
    }
  }
}

///|
/// The rows the decision hands over point at others, and those are not known before it has decided. Where
/// only one row of that kind is in hand it is taken for the one that is meant, and held along with the
/// rest: if it is not, the dispatch finds out and begins again.
fn Lines::guesses(self : Lines) -> Unit {
  let told : Array[String] = []
  let in_hand : Array[(String, @plan.Reach, @plan.When, Bool)] = []
  let add = (
    entity : String,
    reach : @plan.Reach,
    when : @plan.When,
    many : Bool,
  ) => {
    if !in_hand.iter().any(x => x.0 == entity && x.1 == reach) {
      in_hand.push((entity, reach, when, many))
    }
  }
  // A row the payload names is in hand, whether it is held for that or not.
  if self.tree.root is Asked(name) && self.program.ask(name) is Some(ask) {
    for p in ask.placed() {
      if p.item.ty.innermost().points_to() is Some(entity) {
        add(entity, Item(p.at), Round(0), p.many)
      }
    }
  }
  for line in self.rows {
    if line.when is Round(_) &&
      line.reach is (Layer(_) | Item(_) | Along(_, line=_) | Through(_, line=_)) {
      add(line.entity, line.reach, line.when, self.may_be_many(line))
    }
    if line.when is Rehearsed {
      told.push(line.entity)
    }
  }
  // Which row is guessed for which: whatever is reached along that one is reached along this one.
  let guessed : Map[Int32, Int32] = Map([])
  for i, line in self.rows.copy() {
    let (reach, when) : (@plan.Reach, @plan.When) = match line.reach {
      Told(node~, Cell(Event, { hops: [], .. })) => {
        guard node > 0 &&
          self.tree.nodes[node].plan.from is Some({ branch: Decided, .. }) &&
          !told.contains(line.entity) &&
          in_hand.filter(x => x.0 == line.entity) is [(_, reach, when, false)] else {
          continue
        }
        (reach, when)
      }
      Along(line=from, hop) => {
        guard guessed.get(from) is Some(from) else { continue }
        (Along(line=from, hop), self.after(from))
      }
      // Held as it is told, at its own time: only for the row a decision has pointed at can another one be
      // guessed beforehand.
      Told(_)
      | Layer(_)
      | Item(_)
      | Cause
      | Keyed(_)
      | KeyedAs(_)
      | Within(_)
      // Which rows a condition is asked of is not guessed for a row that is itself a guess.
      | Through(_)
      | Received
      | Read(_)
      | ReadAnchor(_)
      | Tied(_)
      | Row(_)
      | Hosts(_) => continue
    }
    let there = self.rows.search_by(r => {
      r.reach == reach && r.why == line.why && r.entity == line.entity
    })
    match there {
      Some(there) => guessed[i] = there
      None => {
        guessed[i] = self.rows.length()
        self.rows.push({ ..line, reach, when, at: "\{line.at}, as is guessed", })
      }
    }
  }
}

///|
fn Lines::may_be_many(self : Lines, line : @plan.LockPlan) -> Bool {
  match line.reach {
    Item(name) =>
      self.tree.root is Asked(ask) &&
      self.program.ask(ask) is Some(ask) &&
      ask.placed().iter().any(p => p.at == name && p.many)
    Along(line~, _) | KeyedAs(line~, key=_, _) =>
      self.may_be_many(self.rows[line])
    Through(line=_, _)
    | Within(line=_, _)
    | Tied(_)
    | Read(_)
    | Hosts(node=_, rule=_) => true
    Layer(_)
    | Cause
    | Told(node=_, _)
    | Keyed(node=_, key=_, _)
    | Received
    | ReadAnchor(_)
    | Row(node=_) => false
  }
}
