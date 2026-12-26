// Random rules about numbers that desks come to have and give up: a key that changes hands.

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
  Find(Int64, Deed)
  OneWith(Int64, Deed)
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
    Find(k, d) => "at k=\{k}: \{what(d)}"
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
let office : @m.Entity[Office] = @m.entity(@m.name("Office"), c => {
  x: c.col("x", @m.int),
})

///|
struct Request {
  office : @m.Field[Request, @m.Id[Office], @m.Told]
  a : @m.Field[Request, @m.Id[Desk], @m.Told]
  b : @m.Field[Request, @m.Id[Desk], @m.Told]
}

///|
let request : @m.Interaction[Request, Unit, @m.System] = @m.interaction(
  "Request",
  who=@m.system,
  outcome=@m.done(),
  i => {
    office: i.arg_id("office_id", office.name, @m.anyones()),
    a: i.arg_id("a_id", @m.name("Desk"), @m.anyones()),
    b: i.arg_id("b_id", @m.name("Desk"), @m.anyones()),
  },
)

///|
fn OnDesks::step(
  self : OnDesks,
  d : @m.Entity[Desk],
  i : Request,
  held : Bool,
) -> @m.Step[Request] {
  let f = d.f
  let of = (n : Int32) => if n == 0 { i.a } else { i.b }
  let by_id = (
    n : Int32,
    go : (@m.Host[Desk, Request]) -> @m.Cases[Desk, Request],
  ) => {
    @m.at(d, e => @m.by_id(e[of(n)], missing=@m.skip(why="gone")), (x, _) => {
      go(x)
    })
  }
  let does = (x : @m.Host[Desk, Request], what : Deed) => {
    match what {
      OneMore => @m.always(@m.apply(x.set(f.n, x[f.n] + @m.lit(1L))))
      Becomes(v) => @m.always(@m.apply(x.set(f.n, @m.lit(v))))
      Hold =>
        @m.when(
          x[f.st].among([P]),
          @m.apply(x.moves(f.st, from=[P], to=H, or_refuse=no)),
        ).otherwise(@m.skip(why="not free"))
    }
  }
  let step = match self.deals {
    Renumber(n, k, x) =>
      by_id(n, h => {
        @m.when(h[f.n].less(@m.lit(x)), @m.apply(h.set(f.k, @m.lit(k)))).otherwise(
          @m.skip(why="no"),
        )
      })
    Done(n) =>
      by_id(n, h => {
        @m.when(
          h[f.st].among([P, H]),
          @m.apply(h.moves(f.st, from=[P, H], to=D, or_refuse=no)),
        ).otherwise(@m.skip(why="done"))
      })
    Gone(n) => by_id(n, h => @m.always(@m.apply(h.remove())))
    Find(k, what) =>
      @m.at(
        d,
        _ => {
          if held {
            @m.by_key_while(
              [f.k.matches(@m.lit(k))],
              f.st.in_([P, H]),
              missing=@m.skip(why="none"),
            )
          } else {
            @m.by_key([f.k.matches(@m.lit(k))], missing=@m.skip(why="none"))
          }
        },
        (x, _) => does(x, what),
      )
    OneWith(k, what) =>
      @m.at(
        d,
        _ => {
          @m.or_born([f.k.matches(@m.lit(k))], [
            f.n.from(@m.lit(0L)),
            f.st.born(P),
          ])
        },
        (x, _) => does(x, what),
      )
    New(k) =>
      @m.at(office, e => @m.by_id(e[i.office]), (_, _) => {
        @m.always(
          @m.apply(
            @m.born(d, _ => {
              [f.k.from(@m.lit(k)), f.n.from(@m.lit(9L)), f.st.born(P)]
            }),
          ),
        )
      })
  }
  at_place(step, self.place, d)
}

///|
priv struct DeskNow {
  of : Int32
  mut k : Int64
  mut n : Int64
  mut st : String
}

///|
/// By hand: the rules one after the other. `None`: refused.
fn desks_by_hand(
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String)],
  held : Bool,
) -> String? {
  let mut rows = desks.mapi((i, s) => DeskNow::{
    of: i,
    k: s.0,
    n: s.1,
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
  for one in rules {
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
      Find(k, what) | OneWith(k, what) => {
        let all = rows.filter(r => r.k == k && has(r))
        // Two that have the number at that moment: the key speaks.
        guard all.length() < 2 else { return None }
        if all is [r] {
          does(r, what)
        } else if one.deals is OneWith(_, _) {
          let r : DeskNow = { of: 9, k, n: 0L, st: "p", }
          rows.push(r)
          does(r, what)
        }
      }
      New(k) => rows.push({ of: 9, k, n: 9L, st: "p", })
    }
  }
  let keys = rows.filter(has).map(r => r.k)
  for i, k in keys {
    if keys[i + 1:].contains(k) {
      return None
    }
  }
  let out = rows.map(r => "\{r.k} \{r.n} \{r.st}")
  out.sort()
  Some(out.join(", "))
}

///|
fn desks_every_way(
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String)],
  held : Bool,
) -> Array[String] {
  every_order(
    rules.length(),
    (a, b) => rules[a].place is Some(p) && rules[b].place is Some(q) && p < q,
    line => {
      desks_by_hand(line.map(i => rules[i]), desks, held).unwrap_or("refused")
    },
  )
}

///|
async fn desks_by_engine(
  store : @app.Store,
  rules : Array[OnDesks],
  desks : Array[(Int64, Int64, String)],
  held : Bool,
) -> (String, Bool) {
  let d = desks_with(held)
  let m = @m.module_("rekeyed", [d.part(), office.part(), request.part()], wires=w => {
    w.when_asked(request, (i, _) => rules.map(r => r.step(d, i, held)))
  })
  let trial = @trial.Trial::open([m], store~, starts_at=start)
  let office_id = trial.seed(office, [@trial.holds(office.f.x, 0L)])
  let ids = []
  for s in desks {
    ids.push(
      trial.seed(d, [
        @trial.holds(d.f.k, s.0),
        @trial.holds(d.f.n, s.1),
        @trial.holds(d.f.st, St::of(s.2)),
      ]),
    )
  }
  let got = outcome(
    async fn() {
      ignore(
        trial
        .app()
        .dispatch(request, by=trial.door().system("c"), [
          request.f.office.to(office_id),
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
  let late = held_late(trial)
  trial.close()
  ("\{got}\{late}", old)
}

///|
async test "rules about keys that change hands, at random" {
  let tries = Tries::new("desks")
  for seed in tries.first..<(tries.first + tries.many) {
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
      let rule = match dice.roll(8) {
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
      (1L, dice.roll(3).to_int64(), st()),
      (2L, dice.roll(3).to_int64(), st()),
    ]
    let got = tries.on(store => desks_by_engine(store, rules, desks, held))
    ignore(
      tries.compare(
        got,
        desks_every_way(rules, desks, held),
        said=said == 0,
        "\{seed} [\{rules.map(r => r.t()).join("; ")}] desks \{@debug.to_string(desks)} \{if held { "while held" } else { "always" }}",
      ),
    )
  }
  tries.ends([
    "all said: done", "all said: refused", "free: done", "free: refused", "free: needs an order",
    "old read: done",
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
    let desks = [(1L, 0L, "p"), (2L, 0L, "p")]
    on_both(
      "made sure of twice, once after a third\{if turned { ", listed the other way" } else { "" }}",
      "1 0 d, 2 0 p, 3 2 p",
      store => desks_by_engine(store, rules, desks, false).0,
    )
  }
}
