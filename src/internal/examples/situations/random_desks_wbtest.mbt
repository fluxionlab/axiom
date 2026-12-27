// Random rules about numbers that desks come to have and give up: a key that changes hands. A desk gives up
// its number by getting another, by being done with where only those in use have one, by being removed, and
// by going along with the office it stands in.

///|
#derive(Eq)
priv enum Deed {
  OneMore
  Becomes(Int64)
  Hold
}

///|
priv enum Deals {
  Renumber(Int32, Int64, Int64) // which desk, its new number, and only while n is less
  Done(Int32)
  Gone(Int32)
  /// The other office is closed, and all that stands in it goes along.
  Closes
  Find(Int64, Deed)
  OneWith(Int64, Deed)
  /// Something is done to the one that is found; where there is none, one is made with this n.
  FindOrNew(Int64, Deed, Int64)
  New(Int64)
}

///|
priv struct OnDesks {
  deals : Deals
  place : Int32?
}

///|
fn OnDesks::t(self : OnDesks) -> String {
  let what = (d : Deed) => {
    match d {
      OneMore => "n+1"
      Becomes(x) => "n:=\{x}"
      Hold => "hold"
    }
  }
  (match self.deals {
    Renumber(i, k, x) => "desk \{i}: k:=\{k} while n<\{x}"
    Done(i) => "desk \{i}: done"
    Gone(i) => "desk \{i}: gone"
    Closes => "the other office is closed"
    Find(k, d) => "at k=\{k}: \{what(d)}"
    FindOrNew(k, d, n) => "at k=\{k}: \{what(d)}, or new with n=\{n}"
    OneWith(k, d) => "make k=\{k}: \{what(d)}"
    New(k) => "new k=\{k}"
  }) +
  (if self.place is Some(p) { " @\{p}" } else { "" })
}

///|
struct Office {
  x : @m.Field[Office, Int64, @m.Fixed]
}

///|
let office_pen : @m.Pen[Office] = @m.pen(@m.name("Office"), c => {
  x: c.col("x", @m.int),
})

///|
let office : @m.Entity[Office] = office_pen.entity()

///|
struct Placed {
  office : @m.Field[Placed, @m.Id[Office]?, @m.Link]
  k : @m.Field[Placed, Int64, @m.Mutable]
  n : @m.Field[Placed, Int64, @m.Mutable]
  st : @m.Field[Placed, St, @m.Staged]
}

///|
/// A desk, in an office or in none. `held`: no other has its number while it is free or held; otherwise, none ever.
fn placed_with(held : Bool) -> @m.Pen[Placed] {
  @m.pen(
    @m.name("Desk"),
    c => {
      office: c.refers_opt("office_id", office.name, on_remove=@m.RemoveToo),
      k: c.mutable("k", @m.int),
      n: c.mutable("n", @m.int),
      st: c.state("st", all=all_st, born=[P]),
    },
    keys=c => {
      [
        if held {
          @m.key([c.k.col()], while_=c.st.in_([P, H]), or_refuse=no)
        } else {
          @m.key([c.k.col()], or_refuse=no)
        },
      ]
    },
  )
}

///|
struct Request {
  office : @m.Field[Request, @m.Id[Office], @m.Told]
  other : @m.Field[Request, @m.Id[Office], @m.Told]
  a : @m.Field[Request, @m.Id[Placed], @m.Found]
  b : @m.Field[Request, @m.Id[Placed], @m.Found]
}

///|
let request : @m.Interaction[Request, Unit, @m.System] = @m.interaction(
  "Request",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    {
      office: i.arg_id("office_id", office.name, @m.anyones()),
      other: i.arg_id("other_id", office.name, @m.anyones()),
      a: i.arg_row("a_id", @m.name("Desk"), missing=no, on_its_own=why),
      b: i.arg_row("b_id", @m.name("Desk"), missing=no, on_its_own=why),
    }
  },
)

///|
fn OnDesks::step(
  self : OnDesks,
  d_pen : @m.Pen[Placed],
  i : Request,
  held : Bool,
) -> @m.Step[Request] {
  let d = d_pen.entity()
  let f = d.f
  let of = (n : Int32) => if n == 0 { i.a } else { i.b }
  let by_id = (
    n : Int32,
    go : (@m.Host[Placed, Request]) -> @m.Cases[Placed, Request],
  ) => {
    @m.at(d, e => @m.by_id(e[of(n)], missing=@m.skip(why="gone")), (x, _) => {
      in_its_turn(d_pen, self.place, go(x))
    })
  }
  let does = (x : @m.Host[Placed, Request], what : Deed) => {
    match what {
      OneMore => @m.always(d_pen.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
      Becomes(v) => @m.always(d_pen.apply(x.set(f.n, @m.lit(v))))
      Hold =>
        @m.when(
          x[f.st].among([P]),
          d_pen.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="not free"))
    }
  }
  match self.deals {
    Renumber(n, k, x) =>
      by_id(n, h => {
        @m.when(h[f.n].less(@m.lit(x)), d_pen.apply(h.set(f.k, @m.lit(k)))).otherwise(
          @m.skip(why="no"),
        )
      })
    Done(n) =>
      by_id(n, h => {
        @m.when(
          h[f.st].among([P, H]),
          d_pen.apply(h.moves(f.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="done"))
      })
    Gone(n) => by_id(n, h => @m.always(d_pen.apply(h.remove())))
    Closes =>
      @m.at(
        office,
        e => @m.by_id(e[i.other], missing=@m.skip(why="it is closed")),
        (x, _) => {
          in_its_turn(
            d_pen,
            self.place,
            @m.always(office_pen.apply(x.remove())),
          )
        },
      )
    Find(k, what) | FindOrNew(k, what, _) =>
      @m.at(
        d,
        e => {
          let missing = if self.deals is FindOrNew(_, _, n) {
            d_pen.births(_ => {
              [
                f.office.from(@m.none()),
                f.k.from(@m.lit(k)),
                f.n.from(@m.lit(n)),
                f.st.born(P),
              ]
            })
          } else {
            @m.skip(why="none")
          }
          if held {
            @m.by_key_while(
              [f.k.matches(@m.lit(k))],
              f.st.in_([P, H]),
              missing~,
            )
          } else {
            @m.by_key([f.k.matches(@m.lit(k))], missing~)
          }
        },
        (x, _) => in_its_turn(d_pen, self.place, does(x, what)),
      )
    OneWith(k, what) =>
      @m.at(
        d,
        e => {
          d_pen.or_born([f.k.matches(@m.lit(k))], [
            f.office.from(@m.none()),
            f.n.from(@m.lit(0L)),
            f.st.born(P),
          ])
        },
        (x, _) => in_its_turn(d_pen, self.place, does(x, what)),
      )
    New(k) =>
      @m.at(office, e => @m.by_id(e[i.office]), (x, _) => {
        in_its_turn(
          d_pen,
          self.place,
          @m.always(
            d_pen.births(_ => {
              [
                f.office.from(@m.some(x.id())),
                f.k.from(@m.lit(k)),
                f.n.from(@m.lit(9L)),
                f.st.born(P),
              ]
            }),
          ),
        )
      })
  }
}

///|
priv struct DeskNow {
  of : Int32
  /// It stands in the other office.
  there : Bool
  mut k : Int64
  mut n : Int64
  born : Int64
  mut st : String
}

///|
/// By hand: the rules one after the other. `None`: refused.
fn desks_after(
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String, Bool)],
  held : Bool,
) -> Array[DeskNow]? {
  let mut rows = desks.mapi((i, s) => DeskNow::{
    of: i,
    there: s.3,
    k: s.0,
    n: s.1,
    born: s.1,
    st: s.2,
  })
  let has = (r : DeskNow) => !held || r.st != "d"
  let does = (r : DeskNow, what : Deed) => {
    match what {
      OneMore => r.n += 1L
      Becomes(v) => r.n = v
      Hold => if r.st == "p" { r.st = "h" }
    }
  }
  for nth, one in rules {
    match one.deals {
      Renumber(i, k, x) =>
        for r in rows {
          if r.of == i && r.n < x {
            r.k = k
          }
        }
      Done(i) =>
        for r in rows {
          if r.of == i {
            r.st = "d"
          }
        }
      Gone(i) => rows = rows.filter(r => r.of != i)
      Closes => rows = rows.filter(r => !r.there)
      Find(k, what) | OneWith(k, what) | FindOrNew(k, what, _) => {
        let all = rows.filter(r => r.k == k && has(r))
        // Two that have the number at that moment: the key speaks.
        guard all.length() < 2 else { return None }
        if all is [r] {
          does(r, what)
        } else if one.deals is OneWith(_, _) {
          let r : DeskNow = {
            of: 100 + k.to_int(),
            there: false,
            k,
            n: 0L,
            born: 0L,
            st: "p",
          }
          rows.push(r)
          does(r, what)
        } else if one.deals is FindOrNew(_, _, n) {
          rows.push({
            of: 100 + k.to_int(),
            there: false,
            k,
            n,
            born: n,
            st: "p",
          })
        }
      }
      New(k) =>
        rows.push({ of: nth + 2, there: false, k, n: 9L, born: 9L, st: "p", })
    }
  }
  Some(rows)
}

///|
/// What is left behind when all is done, or that a number is another's.
fn desks_text(rows : Array[DeskNow], held : Bool) -> String {
  let keys = rows.filter(r => !held || r.st != "d").map(r => r.k)
  for i, k in keys {
    if keys[i + 1:].contains(k) {
      return "refused"
    }
  }
  let out = rows.map(r => "\{r.k} \{r.n} \{r.st}")
  out.sort()
  out.join(", ")
}

///|
/// The rows as cells. One that a rule makes for itself is called by that rule, and one that others would
/// make as well by its number.
fn desk_cells(rows : Array[DeskNow], line : Array[Int32], held : Bool) -> Rows_ {
  let cells : Map[String, Cell_] = Map([])
  let born : Map[String, Cell_] = Map([])
  let keys : Map[String, String] = Map([])
  for r in rows {
    let name = if r.of < 2 {
      "\{r.of}"
    } else if r.of >= 100 {
      "with \{r.of}"
    } else {
      "new by \{line[r.of - 2]}"
    }
    cells["\{name} k"] = N(r.k)
    cells["\{name} n"] = N(r.n)
    cells["\{name} st"] = T(r.st)
    if r.of >= 2 {
      born["\{name} n"] = N(r.born)
    }
    if !held || r.st != "d" {
      keys["\{r.k}"] = name
    }
  }
  { cells, born, keys, totals: Map([]), }
}

///|
/// What comes of it where nobody sees what the others do of whom nothing is said, empty where that is not
/// told; and why an order has to be asked for.
fn desks_together(
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String, Bool)],
  held : Bool,
) -> (Array[String], Array[String]) {
  let before = (a, b) => {
    rules[a].place is Some(p) && rules[b].place is Some(q) && p < q
  }
  let after = (line : Array[Int32]) => {
    desks_after(line.map(i => rules[i]), desks, held).map(rows => {
      desk_cells(rows, line, held)
    })
  }
  let takes = (i : Int32) => {
    match rules[i].deals {
      OneWith(k, _) => Some(("\{k}", true))
      FindOrNew(k, _, _) => Some(("\{k}", false))
      _ => None
    }
  }
  let asks = has_to_ask(
    rules.length(),
    before,
    (i, _) => { rule: i, alike: false, set: None, takes: takes(i), reads: [], },
    after,
  )
  // Who comes second to the row that both make goes on with it as with one it has found, if it is a row
  // that is made where none is found. That is no longer what each does by itself.
  let found : Map[String, Bool] = Map([])
  for i in 0..<rules.length() {
    if takes(i) is Some((k, goes_on)) {
      let goes_on = goes_on && found.get(k).unwrap_or(true)
      guard goes_on || !found.contains(k) else { return ([], asks) }
      found[k] = goes_on
    }
  }
  guard put_together(rules.length(), before, after) is Some(all) else {
    return (["refused"], asks)
  }
  let all = all.map(cells => {
    let rows = []
    for name, cell in cells {
      if name.strip_suffix(" k") is Some(row) &&
        cell is N(k) &&
        cells.get("\{row} n") is Some(N(n)) &&
        cells.get("\{row} st") is Some(T(st)) {
        rows.push(DeskNow::{ of: 0, there: false, k, n, born: n, st, })
      }
    }
    desks_text(rows, held)
  })
  (all, asks)
}

///|
fn desks_every_way(
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String, Bool)],
  held : Bool,
) -> Array[String] {
  every_order(
    rules.length(),
    (a, b) => rules[a].place is Some(p) && rules[b].place is Some(q) && p < q,
    line => {
      match desks_after(line.map(i => rules[i]), desks, held) {
        Some(rows) => desks_text(rows, held)
        None => "refused"
      }
    },
  )
}

///|
async fn desks_by_engine(
  store : @app.Store,
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String, Bool)],
  held : Bool,
  tries? : Tries,
) -> (String, Bool) {
  let d_pen = placed_with(held)
  let d = d_pen.entity()
  let m = @m.module_("rekeyed", [d.part(), office.part(), request.part()], wires=w => {
    w.when_asked(request, (i, _) => rules.map(r => r.step(d_pen, i, held)))
  })
  let trial = opened([m], store)
  let office_id = trial.seed(office, [@trial.holds(office.f.x, 0L)])
  let other = trial.seed(office, [@trial.holds(office.f.x, 1L)])
  let ids = []
  for s in desks {
    ids.push(
      trial.seed(d, [
        @trial.holds(d.f.office, Some(if s.3 { other } else { office_id })),
        @trial.holds(d.f.k, s.0),
        @trial.holds(d.f.n, s.1),
        @trial.holds(d.f.st, St::of(s.2)),
      ]),
    )
  }
  let got = outcome(
    trial,
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(request, by=trial.door().system("c"), [
          request.f.office.to(office_id),
          request.f.other.to(other),
          request.f.a.to(ids[0]),
          request.f.b.to(ids[1]),
        ]),
      )
    },
    async fn() {
      let rows = found(
          trial,
          "SELECT \"k\", \"n\", \"st\" FROM \{@names.table("Desk")}",
        )
        .split(", ")
        .map(x => x.to_owned())
        .to_array()
      rows.sort()
      rows.join(", ")
    },
  )
  let old = trial.layer_notes().any(n => n.contains("goes by what was"))
  let late = held_late(trial, tries?)
  trial.close()
  ("\{got}\{late}", old)
}

///|
async test "rules about keys that change hands, at random" {
  let tries = Tries::new("desks")
  for seed in tries.seeds() {
    let dice = Dice::new(seed, 77UL)
    let held = dice.roll(2) == 0
    let said = dice.roll(3)
    let k = () => 1L + dice.roll(3).to_int64()
    let what = () => {
      match dice.roll(4) {
        0 => Becomes(dice.roll(3).to_int64())
        1 => Hold
        _ => OneMore
      }
    }
    let rules : Array[OnDesks] = Array::makei(2 + dice.roll(2), i => {
      let rule = match dice.roll(11) {
        0 | 1 =>
          Renumber(
            dice.roll(2),
            k(),
            if dice.roll(3) == 0 {
              1L + dice.roll(3).to_int64()
            } else {
              99L
            },
          )
        2 => Done(dice.roll(2))
        3 => Gone(dice.roll(2))
        4 => New(k())
        5 => if held { Find(k(), what()) } else { OneWith(k(), what()) }
        6 => Closes
        7 | 8 => FindOrNew(k(), what(), 5L + dice.roll(2).to_int64())
        _ => Find(k(), what())
      }
      {
        deals: rule,
        place: if said == 0 {
          Some(i)
        } else if said == 1 && dice.roll(2) == 0 {
          Some(dice.roll(2))
        } else {
          None
        },
      }
    })
    if dice.roll(2) == 0 {
      rules.rev_in_place()
    }
    let st = () => ["p", "p", "h"][dice.roll(3)]
    let desks = [
      (1L, dice.roll(3).to_int64(), st(), dice.roll(2) == 0),
      (2L, dice.roll(3).to_int64(), st(), dice.roll(2) == 0),
    ]
    let got = tries.on(store => {
      desks_by_engine(store, rules, desks, held, tries~)
    })
    let show = "\{seed} [\{rules.map(r => r.t()).join("; ")}] desks \{@debug.to_string(desks)} \{if held { "while held" } else { "always" }}"
    let hand = desks_every_way(rules, desks, held)
    let (together, asks) = desks_together(rules, desks, held)
    ignore(tries.compare(got, hand, said=said == 0, together~, asks~, show))
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: refused", "free: needs an order",
    "old read: done", "old read, and compared", "has to ask: one takes or makes the row whose key another gives or takes away",
  ])
}

///|
async test "one that comes after another is found with what that other has done" {
  // Two make sure of the same row, one of them after a third; the other has to find the very row that
  // was made, and not one made as if the third were not there.
  let rules : Array[OnDesks] = [
    { deals: OneWith(3L, OneMore), place: Some(1), },
    { deals: Done(0), place: Some(0), },
    { deals: OneWith(3L, OneMore), place: None, },
  ]
  for turned in [false, true] {
    let rules = rules.copy()
    if turned {
      rules.rev_in_place()
    }
    let desks = [(1L, 0L, "p", false), (2L, 0L, "p", false)]
    on_both(
      "made sure of twice, once after a third\{if turned { ", listed the other way" } else { "" }}",
      "1 0 d, 2 0 p, 3 2 p",
      store => desks_by_engine(store, rules, desks, false).0,
    )
  }
}
