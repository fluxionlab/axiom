// The turns of a layer. Each finds the rows as the layer has found them, and what those have done that are said to come
// before it. Of two of which nothing is said neither finds what the other does.
//
// Nothing is worked out here of whether two have to do with each other. The check at the start has asked for an order
// wherever it can be so by what is declared, and here what a rule has really read and written is held against that.

///|
/// A layer being done.
priv struct Turns {
  was : Work
  start : Touched
  calls : Array[Call]
  places : @order.Places
  /// One after the other as they have their turns.
  line : Array[Int32]
  /// Those of each place, and those of each strand, as they are lined up.
  of_place : Array[Array[Int32]]
  of_strand : Array[Array[Int32]]
  /// How many of its strand come before it.
  before : Array[Int32]
  /// What each has done. None as long as it has not had its turn, and of one that has refused or waits for one that has.
  done : Array[Piece?]
  /// The rows with all done of so many of the first places.
  mut over_places : (Work, Int32)
  /// The same with so many of a strand as well.
  over_strands : Map[Int32, (Work, Int32)]
  /// The rows with all done that have had their turn, where each is to find that: see `Round`.
  over_all : Work?
  /// Those that have had their turn, one after the other.
  did : Array[Int32]
  /// The rules of which that is held and read which could not be told before others of the layer were done.
  ready : Map[String, Unit]
}

///|
fn Turns::new(
  was : Work,
  start : Touched,
  calls : Array[Call],
  places : @order.Places,
  line : Array[Int32],
) -> Turns {
  let n = calls.length()
  let of_place = []
  let of_strand = []
  let before = Array::make(n, 0)
  let put = (all : Array[Array[Int32]], at : Int32, i : Int32) => {
    while all.length() <= at {
      all.push([])
    }
    all[at].push(i)
  }
  for i in line {
    if places.place[i] >= 0 {
      put(of_place, places.place[i], i)
      put(of_strand, places.strand[i], i)
    }
  }
  for all in of_strand {
    for nth, i in all {
      before[i] = if nth > 0 && places.at[all[nth - 1]] == places.at[i] {
        before[all[nth - 1]]
      } else {
        nth
      }
    }
  }
  let nobody = () => was.fork(start.copy())
  {
    was,
    start,
    calls,
    places,
    line,
    of_place,
    of_strand,
    before,
    done: Array::make(n, None),
    over_places: (nobody(), 0),
    over_strands: Map([]),
    over_all: if was.ledger.round is First {
      None
    } else {
      Some(nobody())
    },
    did: [],
    ready: Map([]),
  }
}

///|
/// What these have done is done here too.
async fn Turns::take(self : Turns, over : Work, all : ArrayView[Int32]) -> Unit {
  for i in all {
    if self.done[i] is Some(one) {
      for part in one.parts {
        over.take_over(part, [])
      }
    }
  }
}

///|
/// The rows as this one finds them: with all done that are said to come before it.
async fn Turns::over(self : Turns, i : Int32) -> Work {
  if self.over_all is Some(over) {
    // Of whoever changes what this one goes by as it was before, it finds nothing in any round.
    return if self.was.run.engine.table.as_it_was(self.calls[i].step.name)
      is Some(others) &&
      self.did.iter().any(k => others.contains(self.calls[k].step.name)) {
      let over = self.was.fork(self.start.copy())
      self.take(
        over,
        self.did.filter(k => !others.contains(self.calls[k].step.name)),
      )
      over
    } else {
      over
    }
  }
  let place = self.places.place[i]
  guard place >= 0 else { return self.was.fork(self.start.copy()) }
  let (over, so_far) = self.over_places
  for at in so_far..<place {
    self.take(over, self.of_place[at])
    self.over_places = (over, at + 1)
  }
  let before = self.before[i]
  guard before > 0 else { return over }
  let strand = self.places.strand[i]
  let (mine, so_far) = self.over_strands.get_or_init(strand, () => {
    (over.fork(over.store.now.copy()), 0)
  })
  self.take(mine, self.of_strand[strand][so_far:before])
  self.over_strands[strand] = (mine, before)
  mine
}

///|
/// This one done.
async fn Turns::turn(self : Turns, i : Int32) -> Piece {
  let was = self.was
  let call = self.calls[i]
  let over = self.over(i)
  let after = self.places.place[i] > 0 || self.before[i] > 0
  if after {
    self.ahead(i, over)
  }
  let on = over.fork(over.store.now.copy())
  let one = on.go_through(call, after)
  over.same_moment(on)
  was.same_moment(on)
  was.swept.append(on.swept)
  if one.err is Some(Broken(_) as error) {
    on.nothing_points_at_removed()
    raise error
  }
  was.as_told(one)
  if one.err is Some(error) {
    raise error
  }
  if after {
    was.run.engine.note("after others: \{call.step.name}")
  }
  if self.over_all is Some(over) {
    for part in one.parts {
      over.take_over(part, [])
    }
    self.did.push(i)
  }
  one
}

///|
/// What a turn needs may hang on what those before it write, and could not be told when the layer began. By now
/// they are done: so it is held and read for all turns of the rule, at once and not for each when it comes to it.
/// Whatever comes before one of them comes before all, but for the others of the rule itself. `over`: the rows with
/// all these done.
///
/// Those of one place come one after the other as well, and it is told of each as if none of them had been done
/// yet. Where one changes what the next goes by, that is held and read when its turn comes, as it cannot be known
/// any sooner; and what was held for it before is held in vain.
async fn Turns::ahead(self : Turns, i : Int32, over : Work) -> Unit {
  let name = self.calls[i].step.name
  guard !self.ready.contains(name) else { return }
  self.ready[name] = ()
  over.turns_ahead(
    self.line
    .filter(i => self.calls[i].step.name == name && self.done[i] is None)
    .map(i => self.calls[i]),
  )
}

///|
/// Does them all, and gives them back in the order in which they are put together.
async fn Work::in_order(
  self : Work,
  was : Work,
  calls : Array[Call],
  start : Touched,
) -> Array[Ran] {
  guard calls is [_, ..] else { return [] }
  self.all_is_said(calls)
  let places = @order.Places::of(calls.map(call => call.said))
  let line = places.line(back=self.ledger.round is Back)
  was.layer_ahead(line.map(i => calls[i]))
  let turns = Turns::new(self, start, calls, places, line)
  // Where several refuse of which nothing says who is first, all are asked, and not only whichever is done
  // first here. What is said to come after one that refuses, or waits for one, is not done.
  let mut place = turns.of_place.length()
  let strands : Map[Int32, Int32] = Map([])
  let mut no : No? = None
  for i in line {
    let strand = places.strand[i]
    if place < places.place[i] ||
      (strands.get(strand) is Some(at) && at < places.at[i]) {
      continue
    }
    turns.done[i] = Some(turns.turn(i)) catch {
      @run.Stop::Refused(plan, at~, about~) => {
        no = Some(No::first(no, self.no(calls[i].step, plan, at, about)))
        if places.place[i] >= 0 {
          place = places.place[i]
          if !strands.contains(strand) {
            strands[strand] = places.at[i]
          }
        }
        None
      }
      error => raise error
    }
  }
  if no is Some(no) {
    raise no.stop()
  }
  let out = []
  for i in line {
    guard turns.done[i] is Some(one) else { continue }
    for part in one.parts {
      if part.work.met {
        self.run.engine.note("reached already: \{part.call.step.name}")
      }
      out.push(part)
    }
  }
  out
}

///|
/// An application of which it is asked which of two rules is first is opened by nobody but a test. There a layer is not
/// begun in which both have their turns. Nor is one, in service as in a test, in which two have their turns of which it was
/// told that they never do.
fn Work::all_is_said(self : Work, calls : Array[Call]) -> Unit raise @run.Stop {
  let turns : Map[String, Array[Call]] = Map([])
  for call in calls {
    turns.get_or_init(call.step.name, () => []).push(call)
  }
  let table = self.run.engine.table
  let hands_over = self.layer == 1 && !self.made.is_empty()
  let two = table.unsaid((a, b) => {
    if b == @order.WHAT_IS_HANDED_OVER {
      hands_over && turns.contains(a)
    } else if a == b {
      // Of a set there may be several rows for one cause.
      turns.get(a) is Some(all) &&
      (all.length() > 1 || all[0].step.host is Each(_))
    } else {
      turns.contains(a) && turns.contains(b)
    }
  })
  if two is Some((a, b)) {
    raise Broken(
      "NEEDS-ORDER \{a} ; \{if a == b { "itself" } else { b }}: nothing says which of them is first, or they are put in one place where nothing tells them apart",
    )
  }
  let rules = turns.to_array()
  for i, one in rules {
    let (a, causes) = one
    let stop = (b : String) => {
      self.run.memory.unforeseen = Some(a)
      raise @run.Stop::Broken(
        "NOT-FORESEEN \{a} ; \{if a == b { "itself" } else { b }}: both have their turns in one layer",
      )
    }
    if causes.length() > 1 && table.never_both(a, a) {
      stop(a)
    }
    for other in rules[i + 1:] {
      let (b, others) = other
      if table.never_both(a, b) ||
        (
          table.never_for_one(a, b) &&
          causes
          .iter()
          .any(x => others.iter().any(y => x.event.row == y.event.row))
        ) {
        stop(b)
      }
    }
  }
}

///|
/// What it has read and written is among what the check at the start has gone by, of these rows, or that has told nothing:
/// two could have met without anybody having been asked for an order. That is an error of the kernel, and in service as in
/// a test nothing of the dispatch is done then.
fn Work::as_told(self : Work, one : Piece) -> Unit raise @run.Stop {
  let step = one.call.step
  let name = step.name
  let stop = (does : String) => {
    self.run.memory.unforeseen = Some(name)
    raise @run.Stop::Broken("NOT-FORESEEN \{name} \{does}")
  }
  guard self.run.engine.table.told(name) is Some(told) else {
    stop("is told of nowhere")
  }
  let look = (yes : Bool, does : () -> String) => {
    if !yes || self.run.engine.overlooks == Some(name) {
      stop(does())
    }
  }
  let cause = one.call.event.row
  if step.host is Each({ take: Some(_), .. }) {
    look(told.touches.takes, () => "takes some only")
  }
  let asked = (at : Place, host : @plan.RowKey?) => {
    match at {
      There(row) =>
        look(
          told.may_find(
            row.entity,
            own=Some(row) == host,
            cause=Some(row) == cause,
          ),
          () => "asks for \{at.text()}",
        )
      // To read of a row is to go by whether it is there as well.
      Cell(row, column) => {
        let own = Some(row) == host
        let cause = Some(row) == cause
        look(
          told.may_find(row.entity, own~, cause~) &&
          told.may_read(row.entity, column, own~, cause~),
          () => "asks for \{at.text()}",
        )
      }
      // Whoever goes by it looks for a row by it: see `Turn::sought`. A number is only given.
      Key(_, _, _) | Next(_, _, _) => ()
    }
  }
  for at in one.before {
    asked(at, None)
  }
  for set in one.sets {
    let (entity, within, with_new, by) = set
    look(told.may_go_through(entity, within, with_new~, by~), () => {
      "goes through the \{entity} of one \{within}"
    })
  }
  for one, _ in one.aside {
    asked(one.0, Some(one.1))
  }
  for part in one.parts {
    let host = part.turn.about
    if told.own_row && host is Some(row) {
      look(Some(row) == cause, () => "is about \{There(row).text()}")
    }
    for at, _ in part.turn.seen {
      asked(at, host)
    }
    for one, _ in part.turn.sought {
      let (entity, columns) = one
      look(told.may_look_for(entity, columns), () => {
        "asks which \{entity} there are by \{columns.join(", ")}"
      })
    }
    for row, _ in part.turn.bore {
      look(told.may_bear(row.entity), () => "makes \{There(row).text()}")
    }
    let wrote = part.turn.wrote
    for at, how in wrote {
      match at {
        // It is only written that it goes: what comes is in `bore`.
        There(row) =>
          look(told.may_remove(row.entity, own=Some(row) == host), () => {
            "removes \{at.text()}"
          })
        // Of a row that has come, or is gone, all that stood in it comes or goes.
        Cell(row, column) =>
          look(
            part.turn.bore.contains(row) ||
            wrote.contains(There(row)) ||
            (
              told.may_write(row.entity, column, own=Some(row) == host) &&
              (
                !(how is Adds) ||
                told.may_add(row.entity, column, own=Some(row) == host)
              )
            ),
            () => "writes \{at.text()}",
          )
        // Who has a key changes with what stands in its columns, or with the row.
        Key(_, _, _) => ()
        Next(entity, column, _) =>
          look(told.may_number(entity, column), () => "takes \{at.text()}")
      }
    }
  }
}

///|
/// A refusal of a rule, and where it is written: in which rule, and how far down in it.
priv struct No {
  plan : @plan.RefusalPlan
  at : String
  about : @run.About?
  rule : Int32
  part : Int32
}

///|
fn No::stop(self : No) -> @run.Stop {
  Refused(self.plan, at=self.at, about=self.about)
}

///|
/// Which of two is told where nothing says who is first: the one that is written first. Neither in what
/// order they are done here nor which id a row has makes a difference to that.
fn No::first(one : No?, other : No) -> No {
  match one {
    Some(one) if one.rule < other.rule ||
      (one.rule == other.rule && one.part <= other.part) => one
    _ => other
  }
}

///|
fn Work::no(
  self : Work,
  step : @plan.StepPlan,
  plan : @plan.RefusalPlan,
  at : String,
  about : @run.About?,
) -> No {
  let codes = []
  if step.host is Each({ missing: Some(missing), .. }) {
    codes.push(missing.code)
  }
  for one in step.branches() {
    match one.1 {
      Refuse(plan) => codes.push(plan.code)
      Apply(effects) =>
        for effect in effects {
          if effect is Moves(or_refuse=Some(plan), ..) {
            codes.push(plan.code)
          }
        }
      Skip(_) => ()
    }
  }
  if step.host is Each({ if_none: Some(plan), .. }) {
    codes.push(plan.code)
  }
  {
    plan,
    at,
    about,
    rule: self.run.engine.index.nth.get(step.name).unwrap_or(-1),
    // What is not written in the rule is about the row it starts from, or about what it gives a new one.
    part: codes.search(plan.code).unwrap_or(-1),
  }
}
