// Two rules are caused by one thing, and meet in one. Whoever has a say there can put them in an order, either way round,
// and nobody else can; and what has caused them does not tell them apart.

///|
fn[V] leaves(g : @m.Host[Guest, V]) -> @m.Then[Guest, V] {
  guest_pen.apply(
    g.moves(guest.f.stay, from=[Here, Regular], to=Left, or_refuse=taken),
  )
}

///|
fn[H] a_round(of : @m.Expr[H, Go, @m.Id[Bar]]) -> @m.Then[H, Go] {
  round_pen.births(_ => [round.f.bar.from(of), round.f.n.from(@m.lit(1L))])
}

///|
/// Whether the second has found what it does something for.
async fn found(t : @trial.Trial, id : @m.Id[Bar]) -> String {
  if t.rows(round).filter(r => r[round.f.bar] == id) is [] {
    "found nothing"
  } else {
    "found it"
  }
}

///|
let meetings : Array[Meeting] = [
  {
    name: "a cell",
    say: [OfBar],
    // Both write it.
    rules: (i, first, second) => {
      let writes = (turns : Turns, n : Int64) => {
        at_bar(i, turns, (b, _) => {
          @m.always(bar_pen.apply(b.set(bar.f.n, @m.lit(n))))
        })
      }
      [writes(first, 1L), writes(second, 2L)]
    },
    tells: async fn(t, id) {
      guard t.row(bar, id) is Some(b) else { fail("no bar") }
      "it says \{b[bar.f.n]}"
    },
  },
  {
    name: "a key",
    say: [OfStool],
    // Both want the stool at this place, and whoever makes it says what stands in it.
    rules: (i, first, second) => {
      let wants = (turns : Turns, n : Int64) => {
        @m.at(
          stool,
          e => {
            stool_pen.or_born(
              [stool.f.bar.matches(e[i.bar]), stool.f.place.matches(@m.lit(1L))],
              [stool.f.n.from(@m.lit(n))],
            )
          },
          (_, _) => in_turn(@m.always(@m.skip(why="it is there")), turns),
        )
      }
      [wants(first, 1L), wants(second, 2L)]
    },
    tells: async fn(t, id) {
      let all = t.rows(stool).filter(s => s[stool.f.bar] == id)
      "made by \{all.map(s => s[stool.f.n].to_string()).join(", ")}"
    },
  },
  {
    name: "a number",
    say: [OfRound],
    rules: (i, first, second) => {
      let numbered = (turns : Turns, n : Int64) => {
        at_bar(i, turns, (b, _) => {
          @m.always(
            round_pen.births(_ => {
              [round.f.bar.from(b.id()), round.f.n.from(@m.lit(n))]
            }),
          )
        })
      }
      [numbered(first, 1L), numbered(second, 2L)]
    },
    tells: async fn(t, id) {
      let all = t.rows(round).filter(r => r[round.f.bar] == id)
      let by_number = all.map(r => (r[round.f.no], r[round.f.n]))
      by_number.sort()
      "numbered \{by_number.map(r => r.1.to_string()).join(", ")}"
    },
  },
  {
    name: "a total",
    say: [OfBar, OfPint],
    // Both move it, and the second goes by it.
    rules: (i, first, second) => {
      [
        at_bar(i, first, (b, e) => @m.always(a_pint(b.id(), e[i.guest], 3L))),
        at_bar(i, second, (b, e) => {
          @m.when(
            b[bar.f.drunk].less(@m.lit(1L)),
            a_pint(b.id(), e[i.guest], 4L),
          ).otherwise(@m.skip(why="somebody has drunk already"))
        }),
      ]
    },
    tells: async fn(t, id) {
      guard t.row(bar, id) is Some(b) else { fail("no bar") }
      "\{b[bar.f.drunk]} are drunk"
    },
  },
  {
    name: "a total by who counts",
    say: [OfBar, OfGuest],
    // The first moves it by what becomes of the guest, and the second goes by it and moves it as well.
    rules: (i, first, second) => {
      [
        at_guest(i, first, (g, _) => {
          @m.always(
            guest_pen.apply(
              g.moves(
                guest.f.stay,
                from=[Here, Regular],
                to=Left,
                or_refuse=taken,
              ),
            ),
          )
        }),
        at_bar(i, second, (b, _) => {
          @m.when(
            b[bar.f.counted].at_least(@m.lit(1L)),
            guest_pen.births(_ => {
              [guest.f.bar.from(b.id()), guest.f.stay.born(Here)]
            }),
          ).otherwise(@m.skip(why="nobody is there"))
        }),
      ]
    },
    tells: async fn(t, id) {
      let all = t.rows(guest).filter(g => g[guest.f.bar] == id)
      if all is [_] {
        "nobody comes"
      } else {
        "another one comes"
      }
    },
  },
  {
    name: "a row that comes into a set",
    say: [OfPint],
    rules: (i, first, second) => {
      [
        at_bar(i, first, (b, e) => @m.always(a_pint(b.id(), e[i.guest], 3L))),
        @m.each(
          pint,
          within=pint.f.bar,
          of=e => e[i.bar],
          missing=gone,
          where_=(_, _) => @m.lit(true),
          through=@m.any_order(why="each by itself"),
          (p, _) => {
            in_turn(
              @m.always(pint_pen.apply(p.set(pint.f.seen, @m.lit(1L)))),
              second,
            )
          },
        ),
      ]
    },
    tells: async fn(t, id) {
      let all = t.rows(pint).filter(p => p[pint.f.bar] == id)
      let seen = all.filter(p => p[pint.f.seen] == 1L)
      "\{seen.length()} of \{all.length()} are seen"
    },
  },
  {
    name: "a row that stands for others",
    say: [OfPint],
    // The first brings the first of them, and the second does something where there are any.
    rules: (i, first, second) => {
      [
        at_bar(i, first, (b, e) => @m.always(a_pint(b.id(), e[i.guest], 3L))),
        @m.at(
          size,
          e => {
            @m.by_key(
              [size.f.bar.matches(e[i.bar]), size.f.n.matches(@m.lit(3L))],
              missing=@m.skip(),
            )
          },
          (x, _) => in_turn(@m.always(a_round(x[size.f.bar])), second),
        ),
      ]
    },
    tells: found,
  },
  {
    name: "a row that stands for those that count",
    say: [OfGuest],
    rules: (i, first, second) => {
      [
        at_guest(i, first, (g, _) => @m.always(leaves(g))),
        @m.at(
          party,
          e => @m.by_key([party.f.bar.matches(e[i.bar])], missing=@m.skip()),
          (x, _) => in_turn(@m.always(a_round(x[party.f.bar])), second),
        ),
      ]
    },
    tells: found,
  },
  {
    name: "a total of a row that stands for others",
    say: [OfGuest, OfPint],
    rules: (i, first, second) => {
      [
        at_bar(i, first, (b, e) => @m.always(a_pint(b.id(), e[i.guest], 3L))),
        @m.at(
          crowd,
          e => @m.by_key([crowd.f.bar.matches(e[i.bar])], missing=@m.skip()),
          (x, _) => {
            in_turn(
              @m.when(
                x[crowd.f.drunk].at_least(@m.lit(1L)),
                a_round(x[crowd.f.bar]),
              ).otherwise(@m.skip(why="nobody has drunk")),
              second,
            )
          },
        ),
      ]
    },
    tells: found,
  },
  {
    name: "whether somebody counts",
    say: [OfGuest],
    rules: (i, first, second) => {
      [
        at_guest(i, first, (g, _) => {
          @m.always(
            guest_pen.apply(
              g.moves(
                guest.f.stay,
                from=[Here, Regular],
                to=Left,
                or_refuse=taken,
              ),
            ),
          )
        }),
        at_guest(i, second, (g, e) => {
          @m.when(
            guests.is_live(g.id()),
            guest_pen.apply(
              g.moves(guest.f.stay, from=[Here], to=Regular, or_refuse=taken),
              more=[
                round_pen.born(_ => {
                  [round.f.bar.from(e[i.bar]), round.f.n.from(@m.lit(1L))]
                }),
              ],
            ),
          ).otherwise(@m.skip(why="the guest counts no longer"))
        }),
      ]
    },
    tells: async fn(t, id) {
      let all = t.rows(round).filter(r => r[round.f.bar] == id)
      if all is [] {
        "found gone"
      } else {
        "found there"
      }
    },
  },
]

///|
fn Meeting::modules(
  self : Meeting,
  first : Turns,
  second : Turns,
) -> Array[@m.Module] {
  [
    @m.module_(
      "bars",
      [
        bar.part(),
        guest.part(),
        pint.part(),
        round.part(),
        stool.part(),
        lamp.part(),
        size.part(),
        crowd.part(),
        party.part(),
        go.part(),
      ],
      wires=w => {
        w.compute(
          crowd.f.drunk,
          @m.sum(pint, by=@m.alike(pint.f.bar.is_in(crowd.f.bar)), value=x => {
            x[pint.f.n]
          }),
        )
        w.compute(
          bar.f.drunk,
          @m.sum(pint, by=pint.f.bar, value=x => x[pint.f.n]),
        )
        w.compute(
          bar.f.counted,
          @m.count(guest, by=guest.f.bar, where_=g => guests.is_live(g.id())),
        )
        w.when_asked(go, (i, _) => (self.rules)(i, first, second))
      },
    ),
  ]
}

///|
/// What comes of it, or that it is not opened, and why.
async fn Meeting::done(
  self : Meeting,
  store : @app.Store,
  first : Turns,
  second : Turns,
) -> String {
  let t = @trial.Trial::open(
    self.modules(first, second),
    store~,
    starts_at=@m.at_ms(1_700_000_000_000L),
  ) catch {
    @app.Rejected([found]) if found.check == "C73.who_is_first" =>
      return "refused: \{found.what}"
    @app.Rejected(found) =>
      return "NOT EXPECTED \{found.map(f => "\{f.check} \{f.what}").join("; ")}"
  }
  let id = t.seed(bar, [@trial.holds(bar.f.n, 0L)])
  let one = t.seed(guest, [
    @trial.holds(guest.f.bar, id),
    @trial.holds(guest.f.stay, Stay::Here),
  ])
  ignore(
    t
    .app()
    .dispatch(go, by=t.door().system("the door"), [
      go.f.bar.to(id),
      go.f.guest.to(one),
    ]),
  )
  let told = (self.tells)(t, id)
  t.close()
  told
}

///|
/// The same in a word, where it is not opened.
fn in_short(told : String) -> String {
  guard told.has_prefix("refused: ") else { return told }
  if told.contains("no say there") {
    "has no say"
  } else if told.contains("one row may have caused both") {
    "refused, for one thing has caused both"
  } else if told.contains("Nothing says which is first") {
    "asked for"
  } else {
    told
  }
}

///|
async test "whoever has a say in what two rules meet in puts them in order, and nobody else does" {
  let out = []
  let told_by : Map[String, String] = Map([])
  for one in meetings {
    let done = (first : Turns, second : Turns) => {
      one.done(@app.sqlite(":memory:"), first, second)
    }
    let nobody = done([], [])
    out.push("\{one.name}, said by nobody: \{in_short(nobody)}")
    told_by["\{one.name}, by nobody"] = nobody
    let none = []
    for owner in owners {
      let told = done([(owner, 1)], [(owner, 2)])
      if in_short(told) == "has no say" {
        none.push(owner)
        if owner is OfLamp {
          told_by["\{one.name}, by the lamp"] = told
        }
        continue
      }
      let turned = done([(owner, 2)], [(owner, 1)])
      let level = done([(owner, 1)], [(owner, 1)])
      out.push(
        "  \{owner.name()}: \{in_short(told)}; the other way round \{in_short(turned)}; at one place \{in_short(level)}",
      )
      // One that has no say may say what it likes besides.
      if !(owner is OfLamp) {
        assert_eq(
          done([(owner, 1), (OfLamp, 2)], [(owner, 2), (OfLamp, 1)]),
          told,
        )
      }
    }
    assert_eq(
      owners.filter(o => !none.contains(o)),
      owners.filter(o => one.say.contains(o)),
    )
    out.push("  no say: \{none.map(o => o.name()).join(", ")}")
  }
  inspect(
    out.join("\n"),
    content=(
      #|a cell, said by nobody: asked for
      #|  Bar: it says 2; the other way round it says 1; at one place refused, for one thing has caused both
      #|  no say: Guest, Pint, Round, Stool, Lamp
      #|a key, said by nobody: asked for
      #|  Stool: made by 1; the other way round made by 2; at one place refused, for one thing has caused both
      #|  no say: Bar, Guest, Pint, Round, Lamp
      #|a number, said by nobody: asked for
      #|  Round: numbered 1, 2; the other way round numbered 2, 1; at one place refused, for one thing has caused both
      #|  no say: Bar, Guest, Pint, Stool, Lamp
      #|a total, said by nobody: asked for
      #|  Bar: 3 are drunk; the other way round 7 are drunk; at one place refused, for one thing has caused both
      #|  Pint: 3 are drunk; the other way round 7 are drunk; at one place refused, for one thing has caused both
      #|  no say: Guest, Round, Stool, Lamp
      #|a total by who counts, said by nobody: asked for
      #|  Bar: nobody comes; the other way round another one comes; at one place refused, for one thing has caused both
      #|  Guest: nobody comes; the other way round another one comes; at one place refused, for one thing has caused both
      #|  no say: Pint, Round, Stool, Lamp
      #|a row that comes into a set, said by nobody: asked for
      #|  Pint: 1 of 1 are seen; the other way round 0 of 1 are seen; at one place refused, for one thing has caused both
      #|  no say: Bar, Guest, Round, Stool, Lamp
      #|a row that stands for others, said by nobody: asked for
      #|  Pint: found it; the other way round found nothing; at one place refused, for one thing has caused both
      #|  no say: Bar, Guest, Round, Stool, Lamp
      #|a row that stands for those that count, said by nobody: asked for
      #|  Guest: found nothing; the other way round found it; at one place refused, for one thing has caused both
      #|  no say: Bar, Pint, Round, Stool, Lamp
      #|a total of a row that stands for others, said by nobody: asked for
      #|  Guest: found it; the other way round found nothing; at one place refused, for one thing has caused both
      #|  Pint: found it; the other way round found nothing; at one place refused, for one thing has caused both
      #|  no say: Bar, Round, Stool, Lamp
      #|whether somebody counts, said by nobody: asked for
      #|  Guest: found gone; the other way round found there; at one place refused, for one thing has caused both
      #|  no say: Bar, Pint, Round, Stool, Lamp
    ),
  )
  inspect(
    told_by.iter().map(two => "\{two.0}: \{two.1}").collect().join("\n"),
    content=(
      #|a cell, by nobody: refused: when Go is asked, both have to do with Bar.n, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Bar, the first with place=0 and the other with place=1: the other finds what the first has done
      #|a cell, by the lamp: refused: when Go is asked, both have to do with Bar.n, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Bar, the first with place=0 and the other with place=1: the other finds what the first has done
      #|a key, by nobody: refused: when Go is asked, both have to do with which Stool there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Stool, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Stool) on Go#1 and .as_read(Stool) on Go#2
      #|a key, by the lamp: refused: when Go is asked, both have to do with which Stool there are, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Stool, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Stool) on Go#1 and .as_read(Stool) on Go#2
      #|a number, by nobody: refused: when Go is asked, both have to do with the next number of Round.no, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Round, the first with place=0 and the other with place=1: the other finds what the first has done
      #|a number, by the lamp: refused: when Go is asked, both have to do with the next number of Round.no, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Round, the first with place=0 and the other with place=1: the other finds what the first has done
      #|a total, by nobody: refused: when Go is asked, both have to do with Bar.drunk, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Bar or Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Bar.drunk) on Go#2
      #|a total, by the lamp: refused: when Go is asked, both have to do with Bar.drunk, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Bar or Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Bar.drunk) on Go#2
      #|a total by who counts, by nobody: refused: when Go is asked, both have to do with Bar.counted, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Bar or Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Bar.counted) on Go#2
      #|a total by who counts, by the lamp: refused: when Go is asked, both have to do with Bar.counted, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Bar or Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Bar.counted) on Go#2
      #|a row that comes into a set, by nobody: refused: when Go is asked, both have to do with which Pint there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Pint) on Go#2
      #|a row that comes into a set, by the lamp: refused: when Go is asked, both have to do with which Pint there are, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Pint) on Go#2
      #|a row that stands for others, by nobody: refused: when Go is asked, both have to do with which Size there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Size) on Go#2
      #|a row that stands for others, by the lamp: refused: when Go is asked, both have to do with which Size there are, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Size) on Go#2
      #|a row that stands for those that count, by nobody: refused: when Go is asked, both have to do with which Party there are, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Party) on Go#2
      #|a row that stands for those that count, by the lamp: refused: when Go is asked, both have to do with which Party there are, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Party) on Go#2
      #|a total of a row that stands for others, by nobody: refused: when Go is asked, both have to do with Crowd.drunk, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Pint or Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Crowd.drunk) on Go#2
      #|a total of a row that stands for others, by the lamp: refused: when Go is asked, both have to do with Crowd.drunk, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Pint or Guest, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Crowd.drunk) on Go#2
      #|whether somebody counts, by nobody: refused: when Go is asked, both have to do with Guest.stay, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Guest, the first with place=0 and the other with place=1: the other finds what the first has done
      #|whether somebody counts, by the lamp: refused: when Go is asked, both have to do with Guest.stay, and one of them changes it. Nothing says which is first: the pen of Lamp has no say there. Put the cases of both in in_turn(..) of the pen of Guest, the first with place=0 and the other with place=1: the other finds what the first has done
    ),
  )
}

///|
async test "on both databases the second finds what the first has done, whoever of those that have a say has said it" {
  @bench.on_postgres("whose_word", async fn(url) {
    for one in meetings {
      for owner in one.say {
        for turns in [(1, 2), (2, 1)] {
          let (first, second) = ([(owner, turns.0)], [(owner, turns.1)])
          let of_sqlite = one.done(@app.sqlite(":memory:"), first, second)
          assert_false(of_sqlite.has_prefix("refused"), msg=of_sqlite)
          assert_eq(
            one.done(@app.postgres(url), first, second),
            of_sqlite,
            msg="\{one.name}, \{owner.name()} \{turns.0} \{turns.1}",
          )
        }
      }
    }
  })
}

///|
/// What is wrong with it, for an application and for a test that opens what is left unsaid too.
async fn Meeting::wrong(
  self : Meeting,
  first : Turns,
  second : Turns,
) -> String {
  let told = async fn(cap : @kernel.Cap) {
    let t = @trial.Trial::open_as(
      self.modules(first, second),
      cap,
      store=@app.sqlite(":memory:"),
      starts_at=@m.at_ms(1_700_000_000_000L),
    ) catch {
      @app.Rejected(found) =>
        return found.map(f => "\{f.check} \{f.at}: \{f.what}").join("; ")
    }
    t.close()
    "opened"
  }
  "\{told(@kernel.Cap::mint())}\nWhere what is unsaid is let through: \{told(@kernel.Cap::for_what_is_unsaid())}"
}

///|
async test "two pens that both have a say and say the opposite are not let through, whatever a test asks for" {
  guard meetings.iter().find_first(one => one.name == "a total") is Some(total) else {
    fail("no total")
  }
  inspect(
    total.wrong([], []),
    content=(
      #|C73.who_is_first Go#1 ; Go#2: when Go is asked, both have to do with Bar.drunk, and one of them changes it. Nothing says which is first. Put the cases of both in in_turn(..) of the pen of Bar or Pint, the first with place=0 and the other with place=1: the other finds what the first has done. Or, where a rule is to go by what was there before, whatever the other does, .as_read(Bar.drunk) on Go#2
      #|Where what is unsaid is let through: opened
    ),
  )
  inspect(
    total.wrong([(OfBar, 1), (OfPint, 2)], [(OfBar, 2), (OfPint, 1)]),
    content=(
      #|C73.who_is_first Go#1 ; Go#2: when Go is asked, the pen of Bar says one thing of which is first, and that of Pint another, and both have a say. Let in_turn say the same of both
      #|Where what is unsaid is let through: C73.who_is_first Go#1 ; Go#2: when Go is asked, the pen of Bar says one thing of which is first, and that of Pint another, and both have a say. Let in_turn say the same of both
    ),
  )
  inspect(
    total.wrong([(OfBar, 1), (OfPint, 7)], [(OfBar, 2), (OfPint, 8)]),
    content=(
      #|opened
      #|Where what is unsaid is let through: opened
    ),
  )
}
