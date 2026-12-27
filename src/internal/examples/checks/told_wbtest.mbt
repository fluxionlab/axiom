// What the listing tells of answers and of what comes later: every place in which a code can be written down is
// here once, each with a code of its own.

///|
fn because(code : String) -> @m.Refusal {
  @m.refusal(code, status=409)
}

///|
priv struct Clerk {
  active : @m.Field[Clerk, Bool, @m.Mutable]
  senior : @m.Field[Clerk, Bool, @m.Mutable]
}

///|
let clerk_row_pen : @m.Pen[Clerk] = @m.pen(@m.name("Clerk"), c => {
  active: c.mutable("active", @m.bool),
  senior: c.mutable("senior", @m.bool),
})

///|
let clerk_row : @m.Entity[Clerk] = clerk_row_pen.entity()

///|
let clerks : @m.Who[Clerk] = @m.callers("clerk", of=clerk_row, live=me => {
  [
    (me[clerk_row.f.active], because("clerk_left")),
    (me[clerk_row.f.active], because("clerk_away")),
  ]
})

///|
/// The same, who also looks after what is unfinished.
let watchers : @m.Who[Watcher] = @m.callers("watcher", of=watcher_row, live=me => {
  [(me[watcher_row.f.active], because("watcher_left"))]
})

///|
priv struct Watcher {
  active : @m.Field[Watcher, Bool, @m.Mutable]
}

///|
let watcher_row_pen : @m.Pen[Watcher] = @m.pen(@m.name("Watcher"), c => {
  active: c.mutable("active", @m.bool),
})

///|
let watcher_row : @m.Entity[Watcher] = watcher_row_pen.entity()

///|
priv struct Desk_ {
  a : @m.Field[Desk_, @m.Id[Clerk], @m.Link]
  b : @m.Field[Desk_, @m.Id[Clerk], @m.Link]
  n : @m.Field[Desk_, Int64, @m.Mutable]
  glow : @m.Field[Desk_, Glow, @m.Staged]
  from : @m.Field[Desk_, @m.Time, @m.Mutable]
  until : @m.Field[Desk_, @m.Time, @m.Mutable]
  papers : @m.Field[Desk_, Int64, @m.Derived]
}

///|
let desk__pen : @m.Pen[Desk_] = @m.pen(
  @m.name("Desk"),
  c => {
    a: c.refers("a_id", clerk_row.name),
    b: c.refers("b_id", clerk_row.name),
    n: c.mutable("n", @m.int),
    glow: c.state("glow", all=[Off, On], born=[Off]),
    from: c.mutable("from", @m.time),
    until: c.mutable("until", @m.time),
    papers: c.derived("papers", @m.int),
  },
  keys=d => {
    [
      @m.key(
        [d.n.col()],
        while_=d.glow.in_([On]),
        or_refuse=because("desk_taken"),
      ),
      @m.pair_key(
        d.a,
        d.b,
        itself=RefusedAs(because("desk_of_one")),
        or_refuse=because("desk_of_both"),
      ),
    ]
  },
  gates=d => {
    [
      @m.gate(
        d.glow,
        On,
        x => x[d.n].more(@m.lit(0)),
        or_refuse=because("desk_not_ready"),
      ),
    ]
  },
  checks=d => {
    [@m.check(x => x[d.n].less(@m.lit(9)), or_refuse=because("desk_too_much"))]
  },
  apart=d => {
    [
      @m.no_overlap(
        [d.n.col()],
        from=d.from,
        until=d.until,
        or_refuse=because("desk_twice"),
      ),
    ]
  },
)

///|
let desk_ : @m.Entity[Desk_] = desk__pen.entity()

///|
priv struct Paper {
  desk : @m.Field[Paper, @m.Id[Desk_], @m.Link]
  n : @m.Field[Paper, Int64, @m.Mutable]
}

///|
let paper_pen : @m.Pen[Paper] = @m.pen(@m.name("Paper"), c => {
  desk: c.refers("desk_id", desk_.name),
  n: c.mutable("n", @m.int),
})

///|
let paper : @m.Entity[Paper] = paper_pen.entity()

///|
priv struct Part_ {
  n : @m.Field[Part_, Int64, @m.Told]
}

///|
let part_ : @m.Record[Part_] = @m.record(
  clerks,
  p => { n: p.arg("n", @m.int), },
  checks=p => {
    [@m.check(x => x[p.n].more(@m.lit(0)), or_refuse=because("part_unfit"))]
  },
)

///|
priv struct Files {
  desk : @m.Field[Files, @m.Id[Desk_], @m.Found]
  n : @m.Field[Files, Int64, @m.Told]
}

///|
let files : @m.Interaction[Files, Unit, Clerk] = @m.interaction(
  "Files",
  who=clerks
    .only(
      "senior",
      me => me[clerk_row.f.senior],
      or_refuse=because("not_senior"),
    )
    .even_if_not_live([because("clerk_left")], why="he may finish"),
  outcome=@m.done(),
  i => {
    ignore(i.arg("parts", @m.list(part_.ty)))
    ignore(i.refuses(because("not_today")))
    {
      desk: i.arg_row("desk", desk_.name, missing=because("no_desk"), seen=true),
      n: i.arg("n", @m.int),
    }
  },
  checks=i => {
    [@m.check(x => x[i.n].more(@m.lit(0)), or_refuse=because("n_unfit"))]
  },
  needs=(i, _) => {
    [
      @m.need(
        desk_,
        e => @m.by_id(e[i.desk]),
        (d, _) => d[desk_.f.n].more(@m.lit(0)),
        or_refuse=because("desk_empty"),
      ),
    ]
  },
)

///|
fn files_rules(i : Files, _ : @m.Me[Files, Clerk]) -> Array[@m.Step[Files]] {
  [
    @m.at(
      desk_,
      e => @m.by_id(e[i.desk], missing=@m.refuse(because("desk_gone"))),
      (d, _) => {
        @m.when(
          d[desk_.f.n].more(@m.lit(3)),
          desk__pen.apply(
            d.moves(
              desk_.f.glow,
              from=[Off],
              to=On,
              or_refuse=because("desk_not_off"),
            ),
          ),
        ).otherwise(@m.refuse(because("desk_too_little")))
      },
    ),
    @m.each(
      paper,
      within=paper.f.desk,
      of=e => e[i.desk],
      missing=because("no_desk_of_papers"),
      if_none=Some(because("no_paper")),
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each by itself"),
      door=@m.closed(
        (_, x) => x[paper.f.n].more(@m.lit(3)),
        or_refuse=because("paper_too_late"),
      ),
      (p, _) => @m.always(paper_pen.apply(p.set(paper.f.n, @m.lit(1)))),
    ),
    @m.each(
      paper,
      within=paper.f.desk,
      of=e => e[i.desk],
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each by itself"),
      (p, _) => @m.always(paper_pen.apply(p.set(paper.f.n, @m.lit(2)))),
    ),
    @m.each(
      paper,
      within=paper.f.desk,
      of=e => e[i.desk],
      where_=(_, _) => @m.lit(true),
      through=@m.any_order(why="each by itself"),
      door=@m.still_open(why="they are read later"),
      (p, _) => @m.always(paper_pen.apply(p.set(paper.f.n, @m.lit(3)))),
    ),
  ]
}

///|
priv struct Stamp {
  no : @m.Field[Stamp, Int64, @m.Fixed]
}

///|
let stamp : @m.Group[Stamp] = @m.group(
  "Stamp",
  c => { no: c.col("no", @m.int), },
  checks=s => {
    [@m.check(x => x[s.no].more(@m.lit(0)), or_refuse=because("stamp_unfit"))]
  },
)

///|
priv struct Stamped_ {
  stamp : @m.Placed[Stamped_, Stamp, @m.Fixed]
}

///|
/// What an answer has to be like, and one that comes late.
fn stamps_papers() -> @m.Part {
  let p : @m.Process[Desk_, Stamped_] = desk__pen.process(
    "Stamp",
    state=d => d.glow,
    starts=[On],
    sends=_ => [],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => { stamp: c.group("stamp", stamp), },
    completed=(_, _, _) => @m.always(@m.skip(why="a try")),
    failed=(_, _) => @m.always(@m.skip(why="a try")),
    unknown=Off,
    look_up=@m.never_look_up(why="a try"),
    turned=@m.turned_only_recorded(why="a try"),
  )
  p.part()
}

///|
fn told_app() -> Array[@m.Module] {
  [
    @m.module_(
      "told",
      [
        clerk_row.part(),
        watcher_row.part(),
        desk_.part(),
        paper.part(),
        files.part(),
        stamps_papers(),
        @m.unfinished_goes_to(watchers).part(),
      ],
      wires=w => {
        w.when_asked(files, files_rules)
        w.compute(desk_.f.papers, @m.count(paper, by=paper.f.desk))
      },
    ),
  ]
}

///|
/// The lines under this heading.
fn told_under(title : String, modules : Array[@m.Module]) -> Array[String] {
  let out = []
  let mut there = false
  for line in @app.listing(modules).split("\n") {
    if line.has_prefix("== ") {
      there = line == "== \{title}"
    } else if there {
      out.push(line.to_owned())
    }
  }
  out
}

///|
test "each code is told with when it is the answer, wherever it is written down" {
  let told = told_under("refusals", told_app())
  debug_inspect(
    told,
    content=(
      #|[
      #|  "clerk_away: clerk no longer counts",
      #|  "clerk_left: clerk has no row any more, or it leads to somebody else; also where the code is let through",
      #|  "desk_empty: Files: what is needed of a Desk does not hold",
      #|  "desk_gone: Files#1: the rule says so",
      #|  "desk_not_off: Files#1: glow is not off",
      #|  "desk_not_ready: a Desk comes into glow = on without what that takes",
      #|  "desk_of_both: another Desk has the same a_id, b_id",
      #|  "desk_of_one: a Desk has the same twice in a_id and b_id",
      #|  "desk_taken: another Desk has the same n, while glow = on",
      #|  "desk_too_little: Files#1: the rule says so",
      #|  "desk_too_much: a Desk would be as none may be",
      #|  "desk_twice: a Desk overlaps with another of the same n",
      #|  "n_unfit: Files: what is given does not hold together",
      #|  "no_desk: Files.desk: there is no such row",
      #|  "no_desk_of_papers: Files#2: the Desk whose rows are meant is not there",
      #|  "no_paper: Files#2: there is no Paper to do it to",
      #|  "not_senior: is clerk, and not senior",
      #|  "not_today: Files: its decision says so",
      #|  "paper_too_late: Files#2: a Paper comes in where none may any more",
      #|  "part_unfit: Files.parts: what is given does not hold together",
      #|  "stamp_unfit: Stamp: what is given does not hold together",
      #|  "watcher_left: watcher no longer counts",
      #|]
    ),
  )
}

///|
/// Where each kind of reason is written in that application. One that is added does not compile until it is said
/// here, and is not found until it is written there.
fn where_told(why : @plan.WhyRefused) -> String {
  match why {
    NotCounted => "clerk_away"
    NoRowOfHis => "clerk_left"
    NotOf(_) => "not_senior"
    NotThere => "no_desk"
    GivenUnfit => "n_unfit"
    Needed(_) => "desk_empty"
    Decided => "not_today"
    Taken(_, _) => "desk_taken"
    PairOfOne(_) => "desk_of_one"
    Gate(_, _) => "desk_not_ready"
    RowUnfit => "desk_too_much"
    Overlaps(_) => "desk_twice"
    RuleSays => "desk_gone"
    NoAnchor(_) => "no_desk_of_papers"
    NoneOf(_) => "no_paper"
    NotIn(_, _) => "desk_not_off"
    Shut(_) => "paper_too_late"
  }
}

///|
test "no code that is declared is left out, however the walk goes" {
  let cap = @kernel.Cap::mint()
  let plans = told_app().map(m => m.plan(cap))
  // What the plans say themselves, taken as text: a refusal is a code with a status, wherever it stands.
  let declared = []
  let parts = @debug.to_string(plans.map(m => (m.parts, m.wires, m.derived)))
    .split("code: \"")
    .map(s => s.to_owned())
    .collect()
  for part in parts[1:] {
    guard part.split("\"").collect() is [code, after, ..] &&
      after.trim(chars=", \n").has_prefix("status:") else {
      continue
    }
    if !declared.contains(code.to_owned()) {
      declared.push(code.to_owned())
    }
  }
  declared.sort()
  let told = told_under("refusals", told_app())
    .filter(line => !line.has_prefix("  "))
    .map(line => line.split(":").collect()[0].to_owned())
  told.sort()
  assert_eq(told, declared)
  assert_true(declared.length() > 20)
  let written = @plan.all_written(plans).refusals
  for kind in (@quickcheck.samples(1000) : Array[@plan.WhyRefused]) {
    let code = where_told(kind)
    let there = written
      .iter()
      .any(r => r.code == code && where_told(r.why) == code)
    assert_true(there, msg=code)
  }
}

///|
test "what is no new version and what may come later is told" {
  debug_inspect(
    told_under("what is no new version", told_app()),
    content=(
      #|["Files.desk: he is not told where only papers of the Desk changed since he looked at it, for the framework computes that"]
    ),
  )
  debug_inspect(
    told_under("what may still come later", told_app()),
    content=(
      #|[
      #|  "Files#3: a Paper may come in once all is done, and nothing is done to it",
      #|  "Files#4: a Paper may come in once all is done, and nothing is done to it, because \"they are read later\"",
      #|  "Stamp: an answer that comes when another rule has taken the Desk on is only kept, for somebody to look at",
      #|]
    ),
  )
}

///|
priv struct Word_ {
  no : @m.Field[Word_, String, @m.Told]
}

///|
test "in which order things are done that are reported is told where any are" {
  let word : @m.Interaction[Word_, Unit, @m.System] = @m.interaction(
    "Word",
    who=@m.system,
    outcome=@m.done(),
    i => { no: i.arg("no", @m.text(least=1, most=9)), },
    once=@m.reported(i => [i.no.col()]),
  )
  let told = (modules : Array[@m.Module]) => {
    @app.listing(modules).contains("\nreported: what is received first")
  }
  assert_true(told([@m.module_("words", [word.part()])]))
  assert_false(told(told_app()))
}

///|
struct Rung_ {
  tag : @m.Field[Rung_, Int64, @m.Fixed]
  next : @m.Field[Rung_, Int64, @m.Mutable]
}

///|
let rung__pen : @m.Pen[Rung_] = @m.pen(
  @m.name("Rung"),
  c => { tag: c.col("tag", @m.int), next: c.mutable("next", @m.int), },
  keys=c => [@m.key([c.tag.col()], or_refuse=because("rung_there"))],
)

///|
let rung_ : @m.Entity[Rung_] = rung__pen.entity()

///|
struct Tread_ {
  rung : @m.Field[Tread_, @m.Id[Rung_], @m.Link]
}

///|
let tread__pen : @m.Pen[Tread_] = @m.pen(@m.name("Tread"), c => {
  rung: c.refers("rung_id", rung_.name, on_remove=@m.RemoveToo),
})

///|
let tread_ : @m.Entity[Tread_] = tread__pen.entity()

///|
struct Stepped_ {
  rung : @m.Field[Stepped_, @m.Id[Rung_], @m.Link]
}

///|
let stepped__pen : @m.Pen[Stepped_] = @m.pen(@m.name("Stepped"), c => {
  rung: c.refers("rung_id", rung_.name, on_remove=@m.RemoveToo),
})

///|
let stepped_ : @m.Entity[Stepped_] = stepped__pen.entity()

///|
/// Whoever treads on a rung comes to the one whose tag is its `next`, and puts up the `next` of that one. `apart`: which
/// one it is is written down first, and it is changed for that, by its id.
fn treads(apart : Bool) -> @m.Module {
  let f = rung_.f
  let puts_up = (x : @m.Host[Rung_, Tread_]) => {
    @m.always(rung__pen.apply(x.set(f.next, x[f.next] + @m.lit(1000L))))
  }
  let writes_down = (x : @m.Host[Rung_, Tread_]) => {
    @m.always(stepped__pen.births(_ => [stepped_.f.rung.from(x.id())]))
  }
  @m.module_("treads", [rung_.part(), tread_.part(), stepped_.part()], wires=w => {
    w.on(tread_.born(), [
      @m.at(
        rung_,
        e => {
          @m.by_key(
            [f.tag.matches(e[tread_.f.rung.then(f.next)])],
            missing=@m.skip(why="none"),
          )
        },
        (x, e) => {
          rung__pen.in_turn(
            by=[e[tread_.f.rung.then(f.tag)].first_least()],
            if apart {
              writes_down(x)
            } else {
              puts_up(x)
            },
          )
        },
      ),
    ])
    if apart {
      w.on(stepped_.born(), [
        @m.at(rung_, e => @m.by_id(e[stepped_.f.rung]), (x, _) => {
          @m.always(rung__pen.apply(x.set(f.next, x[f.next] + @m.lit(1000L))))
        }),
      ])
    }
  })
}

///|
test "a rule that finds its row by what it changes is told, and how to write it otherwise" {
  let title = "rules that have their turns one by one"
  debug_inspect(
    told_under(title, [treads(false)]),
    content=(
      #|[
      #|  "\"treads: Tread born\"#1: it finds its Rung by Rung.next and changes that as well, so that of many turns in one dispatch each has to look for its row by itself, and takes statements of its own",
      #|  "  to have all of them done at once, let it only find the Rung and make a row that names it, and let that row's birth cause the change, found by its id; each then finds its row by what stood in Rung.next before any of them",
      #|]
    ),
  )
  // Written as it is told there.
  debug_inspect(
    told_under(title, [treads(true)]),
    content=(
      #|[]
    ),
  )
}
