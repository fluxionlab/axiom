// Of somebody who is erased something was told, and something was left empty. What was left empty is none, before he goes,
// in the very dispatch in which he goes, and ever after: to a rule, to a decision and to whoever asks, and in either way
// to write it, as personal data that may be empty and as a value that may be absent and is personal. Whoever may not see
// it is told nothing at all of which it is.

///|
priv struct Slip {
  by : @m.Field[Slip, @m.Id[Pal], @m.Link]
  word : @m.Field[Slip, @m.Personal[String?], @m.Mutable]
  said : @m.Field[Slip, String, @m.Kept]
}

///|
let plain : @m.Type[String] = @m.not_personal(
  @m.text(least=0, most=20),
  why="one of three words",
)

///|
let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
  let by = c.refers("by_id", pal.name)
  {
    by,
    word: c.held_by(c.mutable("word", @m.personal(@m.opt(short))), by),
    said: c.kept("said", plain, starts=""),
  }
})

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
/// It shows the word of a slip, if it is of any.
priv struct Copy {
  by : @m.Field[Copy, @m.Id[Pal], @m.Link]
  of : @m.Field[Copy, @m.Id[Slip]?, @m.Link]
  word : @m.Field[Copy, @m.Personal[String]?, @m.Derived]
  said : @m.Field[Copy, String, @m.Kept]
}

///|
let copy_pen : @m.Pen[Copy] = @m.pen(@m.name("Copy"), c => {
  let by = c.refers("by_id", pal.name)
  {
    by,
    of: c.refers_opt("of_id", slip.name),
    word: c.held_by(c.derived("word", @m.opt(@m.personal(short))), by),
    said: c.kept("said", plain, starts=""),
  }
})

///|
let copy_ : @m.Entity[Copy] = copy_pen.entity()

///|
/// The same two questions of either: whether it is empty, and whether it is this word.
fn[H, V] is_empty(
  word : @m.Expr[H, V, @m.Personal[String?]],
) -> @m.Expr[H, V, Bool] {
  word.unless_erased(w => w.is_none(), if_erased=false)
}

///|
fn[H, V] is_old(
  word : @m.Expr[H, V, @m.Personal[String?]],
) -> @m.Expr[H, V, Bool] {
  word.unless_erased(
    w => w.known(x => x.equals(@m.lit("old")), if_none=false),
    if_erased=false,
  )
}

///|
fn[H, V] is_empty_copy(
  word : @m.Expr[H, V, @m.Personal[String]?],
) -> @m.Expr[H, V, Bool] {
  word.is_none()
}

///|
fn[H, V] is_old_copy(
  word : @m.Expr[H, V, @m.Personal[String]?],
) -> @m.Expr[H, V, Bool] {
  word.known(
    w => w.unless_erased(x => x.equals(@m.lit("old")), if_erased=false),
    if_none=false,
  )
}

///|
priv struct Sorts {
  pal : @m.Field[Sorts, @m.Id[Pal], @m.Told]
  slips : @m.ProtectsSet[Sorts, Slip, Pal]
  copies : @m.ProtectsSet[Sorts, Copy, Pal]
}

///|
/// What the last decision has found.
let heard : Ref[Array[String]] = Ref([])

///|
fn in_a_word(word : @m.Personal[String]?) -> String {
  match word {
    None => "none"
    Some(Known(word)) => word
    Some(Erased) => "erased"
  }
}

///|
fn in_one_word(word : @m.Personal[String?]) -> String {
  match word {
    Known(None) => "none"
    Known(Some(word)) => word
    Erased => "erased"
  }
}

///|
let sorts : @m.Interaction[Sorts, Unit, @m.System] = @m.interaction(
  "Sorts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    pal: i.arg_id("pal_id", pal.name, @m.anyones()),
    slips: i.protects_set(
      slip,
      within=x => x.by,
      may_grow="all are there from the beginning",
      x => [x.word.col()],
    ),
    copies: i.protects_set(
      copy_,
      within=x => x.by,
      may_grow="all are there from the beginning",
      x => [x.word.col()],
    ),
  },
  decide=(ctx, args, i) => {
    let slips = ctx.all(i.slips, args[i.pal])
    let copies = ctx.all(i.copies, args[i.pal])
    heard.val = [
      ..slips.map(r => in_one_word(r[slip.f.word])),
      ..copies.map(r => "copy: \{in_a_word(r[copy_.f.word])}"),
    ]
    []
  },
)

///|
let own_slips : @m.Grant[Slip] = @m.grant(
  "own_slips",
  of=slip,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=x => [x.word.see()],
)

///|
let own_copies : @m.Grant[Copy] = @m.grant(
  "own_copies",
  of=copy_,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=x => [x.word.see()],
)

///|
priv struct Slips {
  word : @m.Field[Slips, @m.Personal[String?], @m.Shown]
}

///|
priv struct Copies {
  word : @m.Field[Copies, @m.Personal[String]?, @m.Shown]
}

///|
/// All of them, those that are empty, and those with this word.
let slips_by : Array[@m.Query[Slips]] = [
  ("slips", _ => @m.lit(true)),
  ("empty_slips", x => is_empty(x)),
  ("old_slips", x => is_old(x)),
].map(one => {
  @m.query(
    one.0,
    of=slip,
    under=[own_slips],
    at_most=10,
    q => { word: q.shows("word", slip.f.word), },
    where_=(x, _, _) => (one.1)(x[slip.f.word]),
    order=(x, _, _) => @m.sorted([x.id().asc()]),
  )
})

///|
let copies_by : Array[@m.Query[Copies]] = [
  ("copies", _ => @m.lit(true)),
  ("empty_copies", x => is_empty_copy(x)),
  ("old_copies", x => is_old_copy(x)),
].map(one => {
  @m.query(
    one.0,
    of=copy_,
    under=[own_copies],
    at_most=10,
    q => { word: q.shows("word", copy_.f.word), },
    where_=(x, _, _) => (one.1)(x[copy_.f.word]),
    order=(x, _, _) => @m.sorted([x.id().asc()]),
  )
})

///|
/// Whoever may only see that there are such rows, and what is in his own.
priv struct Veiled {
  slip : @m.Field[Veiled, @m.Visible[@m.Personal[String?]], @m.Shown]
}

///|
let veiled : @m.Query[Veiled] = @m.query(
  "veiled",
  of=slip,
  under=[
    @m.grant("slips_there", of=slip, to=pals, allows=(_, _) => @m.lit(true), shows=x => {
      [x.by.see()]
    }),
    @m.grant(
      "slips_mine",
      of=slip,
      to=pals,
      allows=(x, me) => x[slip.f.by].equals(me.id()),
      shows=x => [x.word.see()],
    ),
  ],
  at_most=10,
  q => { slip: q.shows_if_visible("word", slip.f.word), },
)

///|
priv struct VeiledCopy {
  copy_ : @m.Field[VeiledCopy, @m.Visible[@m.Personal[String]?], @m.Shown]
}

///|
let veiled_copies : @m.Query[VeiledCopy] = @m.query(
  "veiled_copies",
  of=copy_,
  under=[
    @m.grant("copies_there", of=copy_, to=pals, allows=(_, _) => @m.lit(true), shows=x => {
      [x.by.see()]
    }),
    @m.grant(
      "copies_mine",
      of=copy_,
      to=pals,
      allows=(x, me) => x[copy_.f.by].equals(me.id()),
      shows=x => [x.word.see()],
    ),
  ],
  at_most=10,
  q => { copy_: q.shows_if_visible("word", copy_.f.word), },
)

///|
/// What a rule finds in each of his slips and copies is written beside it.
fn[V] sorts_them(
  slips : ((@m.Host[Slip, V], @m.Event[Slip, V]) -> @m.Cases[Slip, V]) -> @m.Step[
    V,
  ],
  copies : ((@m.Host[Copy, V], @m.Event[Copy, V]) -> @m.Cases[Copy, V]) -> @m.Step[
    V,
  ],
) -> Array[@m.Step[V]] {
  [
    slips((x, _) => {
      let says = (word : String) => {
        slip_pen.apply(x.set(slip.f.said, @m.lit(word)))
      }
      @m.when(is_empty(x[slip.f.word]), says("none"))
      .when(is_old(x[slip.f.word]), says("old"))
      .otherwise(says("erased"))
    }),
    copies((x, _) => {
      let says = (word : String) => {
        copy_pen.apply(x.set(copy_.f.said, @m.lit(word)))
      }
      @m.when(is_empty_copy(x[copy_.f.word]), says("none"))
      .when(is_old_copy(x[copy_.f.word]), says("old"))
      .otherwise(says("erased"))
    }),
  ]
}

///|
/// `sorts`: also in the dispatch in which he goes.
fn drawer(at_once : Bool) -> @m.Module {
  @m.module_(
    "drawer",
    [
      pal.part(),
      slip.part(),
      copy_.part(),
      sorts.part(),
      pal_goes.part(),
      veiled.part(),
      veiled_copies.part(),
      ..slips_by.map(q => q.part()),
      ..copies_by.map(q => q.part()),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.compute(
        copy_.f.word,
        @m.lookup(copy_.f.of.maybe_then_personal_opt(slip.f.word)),
      )
      w.when_asked(sorts, (i, _) => {
        sorts_them(
          f => {
            @m.each(
              slip,
              within=slip.f.by,
              of=e => e[i.pal],
              where_=(_, _) => @m.lit(true),
              f,
            )
          },
          f => {
            @m.each(
              copy_,
              within=copy_.f.by,
              of=e => e[i.pal],
              where_=(_, _) => @m.lit(true),
              f,
            )
          },
        )
      })
      w.when_asked(pal_goes, (i, _) => {
        [
          @m.at(pal, e => @m.by_id(e[i.pal]), (p, _) => {
            @m.always(
              pal_pen.apply(
                p.moves(
                  pal.f.there,
                  from=[On],
                  to=Off,
                  or_refuse=ashore_already,
                ),
              ),
            )
          }),
        ]
      })
      if at_once {
        w.on(
          pal.f.there.enters(Off),
          sorts_them(
            f => {
              @m.each(
                slip,
                within=slip.f.by,
                of=e => e.id(),
                where_=(_, _) => @m.lit(true),
                f,
              )
            },
            f => {
              @m.each(
                copy_,
                within=copy_.f.by,
                of=e => e.id(),
                where_=(_, _) => @m.lit(true),
                f,
              )
            },
          ),
        )
      }
    },
  )
}

///|
async fn what_was_empty(store : @app.Store, at_once : Bool) -> Unit {
  let modules = [drawer(at_once)]
  @debug.assert_eq(@app.check_all(modules), [])
  let t = @trial.Trial::open(modules, store~, starts_at=@m.at_ms(0L))
  let a_pal = async fn(nick : String) {
    t.seed(pal, [
      @trial.holds(pal.f.nick, @m.Personal::of(nick)),
      @trial.holds(pal.f.there, On),
    ])
  }
  let (ann, bob) = (a_pal("ann"), a_pal("bob"))
  let a_slip = async fn(word : String?) {
    t.seed(slip, [
      @trial.holds(slip.f.by, ann),
      @trial.holds(slip.f.word, @m.Personal::of(word)),
    ])
  }
  let a_copy = async fn(of : @m.Id[Slip]?) {
    ignore(
      t.seed(copy_, [
        @trial.holds(copy_.f.by, ann),
        @trial.holds(copy_.f.of, of),
      ]),
    )
  }
  let (full, empty) = (a_slip(Some("old")), a_slip(None))
  a_copy(Some(full))
  a_copy(Some(empty))
  a_copy(None)
  let sorted = (all : Array[String]) => {
    let all = all.copy()
    all.sort()
    all.join(" ")
  }
  // What the rule has written, and what each of the queries hands over.
  let written = async fn() {
    "\{sorted(t.rows(slip).map(r => r[slip.f.said]))}; \{sorted(t.rows(copy_).map(r => r[copy_.f.said]))}"
  }
  let shown = async fn() {
    let nobody = t.door().visitor(until=@m.at_ms(1000L), claims=[])
    let slips = []
    for q in slips_by {
      let page = t.app().ask(q, by=nobody, [])
      slips.push(sorted(page.rows.map(r => in_one_word(r[q.f.word]))))
    }
    let copies = []
    for q in copies_by {
      let page = t.app().ask(q, by=nobody, [])
      copies.push(sorted(page.rows.map(r => in_a_word(r[q.f.word]))))
    }
    "\{slips.join(" | ")}; \{copies.join(" | ")}"
  }
  let decided = async fn() {
    ignore(
      t
      .app()
      .dispatch(sorts, by=t.door().system("the desk"), [sorts.f.pal.to(ann)]),
    )
    sorted(heard.val)
  }
  let hidden = async fn() {
    let bob = t.door().signed_in(pals, bob, until=@m.at_ms(1000L))
    let slips = t.app().ask(veiled, by=bob, []).rows
    let copies = t.app().ask(veiled_copies, by=bob, []).rows
    (
      slips.length(),
      slips.iter().all(r => r[veiled.f.slip] is Hidden),
      copies.length(),
      copies.iter().all(r => r[veiled_copies.f.copy_] is Hidden),
    )
  }
  let nothing = (2, true, 3, true)
  @debug.assert_eq(decided(), "old none copy: old copy: none copy: none")
  @debug.assert_eq(written(), "old none; old none none")
  @debug.assert_eq(
    shown(),
    "old none | none | old; old none none | none none | old",
  )
  @debug.assert_eq(hidden(), nothing)
  ignore(
    t
    .app()
    .dispatch(pal_goes, by=t.door().system("the desk"), [pal_goes.f.pal.to(ann)]),
  )
  if at_once {
    // What was there may be there still for a rule of that dispatch. What was empty is none.
    let said = written()
    assert_true(
      said == "none erased; none none erased" ||
      said == "old none; old none none",
      msg=said,
    )
  }
  @debug.assert_eq(
    shown(),
    "none erased | none | ; none none erased | none none | ",
  )
  @debug.assert_eq(hidden(), nothing)
  @debug.assert_eq(decided(), "none erased copy: none copy: none copy: erased")
  @debug.assert_eq(written(), "none erased; none none erased")
  t.close()
}

///|
async test "what somebody left empty is none to everybody, before he is erased, while he is and after it" {
  for at_once in [false, true] {
    what_was_empty(@app.sqlite(":memory:"), at_once)
  }
}

///|
async test "what somebody left empty is none to everybody, on PostgreSQL" {
  for at_once in [false, true] {
    @bench.on_postgres("was_empty_\{at_once}", async fn(url) {
      what_was_empty(@app.postgres(url), at_once)
    })
  }
}
