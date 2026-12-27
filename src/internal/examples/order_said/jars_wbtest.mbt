// Jars with peas in them, for trying two rules beside each other. No application is opened with them.

///|
priv enum St {
  Open
  Shut
  Held
  Loose
}

///|
impl @m.Choice for St with fn text(self) {
  match self {
    Open => "open"
    Shut => "shut"
    Held => "held"
    Loose => "loose"
  }
}

///|
impl @m.State for St with fn next(self) {
  match self {
    Open => [Shut]
    _ => []
  }
}

///|
priv struct Jar {
  sum : @m.Field[Jar, Int64, @m.Derived]
  held : @m.Field[Jar, Int64, @m.Derived]
  n : @m.Field[Jar, Int64, @m.Mutable]
  m : @m.Field[Jar, Int64, @m.Mutable]
  why : @m.Field[Jar, Int64, @m.Mutable]
  state : @m.Field[Jar, St, @m.Staged]
}

///|
priv struct Pea {
  jar : @m.Field[Pea, @m.Id[Jar], @m.Link]
  by : @m.Field[Pea, Int64, @m.Fixed]
  after : @m.Field[Pea, Int64, @m.Fixed]
  state : @m.Field[Pea, St, @m.Staged]
}

///|
priv struct Hit {
  jar : @m.Field[Hit, @m.Id[Jar], @m.Link]
  amount : @m.Field[Hit, Int64, @m.Fixed]
}

///|
priv struct Band {
  left : @m.Field[Band, @m.Id[Jar], @m.Link]
  right : @m.Field[Band, @m.Id[Jar], @m.Link]
  why : @m.Field[Band, Int64, @m.Mutable]
  state : @m.Field[Band, St, @m.Staged]
}

///|
/// There is one at most on a jar, as long as it is held.
priv struct Cork {
  jar : @m.Field[Cork, @m.Id[Jar], @m.Link]
  why : @m.Field[Cork, Int64, @m.Mutable]
  state : @m.Field[Cork, St, @m.Staged]
}

///|
priv struct Go {
  jar : @m.Field[Go, @m.Id[Jar], @m.Told]
  rows : @m.Appends[Go, Hit]
}

///|
priv struct All {
  jar : @m.Entity[Jar]
  jar_pen : @m.Pen[Jar]
  pea : @m.Entity[Pea]
  pea_pen : @m.Pen[Pea]
  hit : @m.Entity[Hit]
  band : @m.Entity[Band]
  band_pen : @m.Pen[Band]
  cork : @m.Entity[Cork]
  cork_pen : @m.Pen[Cork]
}

///|
let gone : @m.Refusal = @m.refusal("gone", status=404)

///|
let bad : @m.Refusal = @m.refusal("bad", status=409)

///|
/// Some jars are hit at once, or one with `one`, and each hit causes these rules. `apart`: a band goes round two jars.
fn build(
  steps : (All) -> Array[@m.Step[Hit]],
  apart~ : Bool = false,
  one~ : Bool = false,
) -> @m.Module {
  let int = @m.int
  let jar_pen : @m.Pen[Jar] = @m.pen(@m.name("Jar"), c => {
    sum: c.derived("sum", int),
    held: c.derived("held", int),
    n: c.mutable("n", int),
    m: c.mutable("m", int),
    why: c.mutable("why", int),
    state: c.state("state", all=[Open, Shut], born=[Open]),
  })
  let jar : @m.Entity[Jar] = jar_pen.entity()
  let pea_pen : @m.Pen[Pea] = @m.pen(@m.name("Pea"), c => {
    jar: c.refers("jar_id", jar.name),
    by: c.col("by", int),
    after: c.col("after", int),
    state: c.state("state", all=[Held, Loose], born=[Held, Loose]),
  })
  let pea : @m.Entity[Pea] = pea_pen.entity()
  let hit_pen : @m.Pen[Hit] = @m.pen(@m.name("Hit"), c => {
    jar: c.refers("jar_id", jar.name),
    amount: c.col("amount", int),
  })
  let hit : @m.Entity[Hit] = hit_pen.entity()
  let band_pen : @m.Pen[Band] = @m.pen(
    @m.name("Band"),
    c => {
      left: c.refers("left_id", jar.name),
      right: c.refers("right_id", jar.name),
      why: c.mutable("why", int),
      state: c.state("state", all=[Open, Shut], born=[Open]),
    },
    keys=p => [@m.key([p.left.col(), p.right.col()], or_refuse=bad)],
    checks=p => {
      if apart {
        [@m.check(x => x[p.left].equals(x[p.right]).negate(), or_refuse=bad)]
      } else {
        []
      }
    },
  )
  let band : @m.Entity[Band] = band_pen.entity()
  let cork_pen : @m.Pen[Cork] = @m.pen(
    @m.name("Cork"),
    c => {
      jar: c.refers("jar_id", jar.name),
      why: c.mutable("why", int),
      state: c.state("state", all=[Held, Loose], born=[Held, Loose]),
    },
    keys=c => [@m.key([c.jar.col()], while_=c.state.in_([Held]), or_refuse=bad)],
  )
  let cork : @m.Entity[Cork] = cork_pen.entity()
  let go : @m.Interaction[Go, Unit, @m.System] = @m.interaction(
    "Go",
    who=@m.system,
    outcome=@m.done(),
    i => {
      jar: i.arg_id("jar_id", jar.name, @m.anyones()),
      rows: if one {
        i.appends_one(hit)
      } else {
        i.appends(hit)
      },
    },
    decide=(_, _, _) => [],
  )
  let all : All = {
    jar,
    jar_pen,
    pea,
    pea_pen,
    hit,
    band,
    band_pen,
    cork,
    cork_pen,
  }
  @m.module_(
    "jars",
    [jar.part(), pea.part(), hit.part(), band.part(), cork.part(), go.part()],
    wires=w => {
      w.compute(
        jar.f.sum,
        @m.sum(pea, by=pea.f.jar, value=pea.f.by, where_=_ => @m.lit(true)),
      )
      w.compute(
        jar.f.held,
        @m.count(pea, by=pea.f.jar, where_=x => x[pea.f.state].among([Held])),
      )
      w.on(hit.born(), steps(all))
    },
  )
}

///|
fn on_jar(
  a : All,
  what : (@m.Host[Jar, Hit], @m.Event[Jar, Hit]) -> @m.Cases[Jar, Hit],
) -> @m.Step[Hit] {
  @m.at(a.jar, e => @m.by_id(e[a.hit.f.jar], missing=@m.refuse(gone)), what)
}

///|
fn put(
  a : All,
  x : @m.Host[Jar, Hit],
  delta : @m.Expr[Jar, Hit, Int64],
  after : @m.Expr[Jar, Hit, Int64],
  state : St,
) -> @m.Effect[Jar, Hit] {
  ignore(x)
  a.pea_pen.born(_ => {
    [
      a.pea.f.jar.from(x.id()),
      a.pea.f.by.from(delta),
      a.pea.f.after.from(after),
      a.pea.f.state.born(state),
    ]
  })
}

///|
/// Which of the rules that a hit causes have to say their order, by their numbers, and what they meet in. One that meets
/// itself does so for two hits.
fn met(
  steps : (All) -> Array[@m.Step[Hit]],
  apart~ : Bool = false,
  one~ : Bool = false,
) -> String raise {
  let m = build(steps, apart~, one~)
  let found = @meet.judged(@check.program([m.plan(@kernel.Cap::mint())]))
  assert_true(found.too_many is [] && found.round is [])
  let nth = (name : String) => {
    name.strip_prefix("jars: Hit born#").map_or(name, n => n.to_owned())
  }
  if found.asked is [] {
    return "nothing to say"
  }
  found.asked
  .map(one => {
    let at = one.at.map(p => p.split(" of ").collect()[0].to_owned())
    "\{nth(one.a)} \{nth(one.b)}: \{at.join(", ")}"
  })
  .join(" | ")
}

///|
/// Where a place is given, that is its turn among those that meet in a row of this pen, whichever row it is about.
fn[E, H, V] in_its_turn(
  pen : @m.Pen[E],
  place : Int32?,
  cases : @m.Cases[H, V],
) -> @m.Cases[H, V] {
  match place {
    Some(place) => pen.in_turn(place~, cases)
    None => cases
  }
}
