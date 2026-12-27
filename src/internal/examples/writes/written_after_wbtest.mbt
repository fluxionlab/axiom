// What is written of somebody after he was erased: the rows are made and changed all the same, and what is his is
// not in them. Whatever is worked out from them goes by the rows as they are kept, and not by what was given.

///|
let a_name : @m.Type[@m.Personal[String]] = @m.personal(
  @m.text(least=1, most=50),
)

///|
struct Hiker {
  presence : @m.Field[Hiker, Presence, @m.Staged]
}

///|
let hiker_pen : @m.Pen[Hiker] = @m.pen(@m.name("Hiker"), c => {
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
})

///|
let hiker : @m.Entity[Hiker] = hiker_pen.entity()

///|
/// A hut with a book in it, in which whoever comes by writes.
struct Hut {
  shut : @m.Field[Hut, Bool, @m.Mutable]
  anns : @m.Field[Hut, Int64, @m.Derived]
  steps : @m.Field[Hut, Int64, @m.Derived]
  blank : @m.Field[Hut, Int64, @m.Derived]
  last_is : @m.Field[Hut, Int64?, @m.Derived]
  first_is : @m.Field[Hut, Int64?, @m.Derived]
  /// What the last one and the first one are called.
  last_name : @m.Field[Hut, String?, @m.Derived]
  first_name : @m.Field[Hut, String?, @m.Derived]
}

///|
let hut_pen : @m.Pen[Hut] = @m.pen(@m.name("Hut"), c => {
  shut: c.mutable("shut", @m.bool),
  anns: c.derived("anns", @m.int),
  steps: c.derived("steps", @m.int),
  blank: c.derived("blank", @m.int),
  last_is: c.derived("last_is", @m.opt(@m.int)),
  first_is: c.derived("first_is", @m.opt(@m.int)),
  last_name: c.derived("last_name", @m.opt(public_(@m.text(least=1, most=50)))),
  first_name: c.derived(
    "first_name",
    @m.opt(public_(@m.text(least=1, most=50))),
  ),
})

///|
let hut : @m.Entity[Hut] = hut_pen.entity()

///|
let thirteen : @m.Refusal = @m.refusal("thirteen")

///|
let book_is_shut : @m.Refusal = @m.refusal("book_is_shut")

///|
struct Scrawl {
  hut : @m.Field[Scrawl, @m.Id[Hut], @m.Link]
  by : @m.Field[Scrawl, @m.Id[Hiker], @m.Link]
  /// Who was there with him.
  beside : @m.Field[Scrawl, @m.Id[Hiker], @m.Link]
  name : @m.Field[Scrawl, @m.Personal[String], @m.Mutable]
  other : @m.Field[Scrawl, @m.Personal[String], @m.Mutable]
  steps : @m.Field[Scrawl, Int64, @m.Mutable]
  /// Loaded: only what is signed, and not after ninety-nine steps. Shipped: the same is written once more beside
  /// it, and where it has fifty the book is shut.
  page : @m.Field[Scrawl, BaleState, @m.Staged]
}

///|
let not_signed : @m.Refusal = @m.refusal("not_signed")

///|
let scrawl : @m.Entity[Scrawl] = scrawl_of(None).entity()

///|
/// `who`: what is asked of a row is asked by who counts, of this kind for each name.
fn scrawl_of(who : ((String) -> @m.Who[Scrawl])?) -> @m.Pen[Scrawl] {
  let says = (x : @m.Host[Scrawl, @m.Plain], f : Scrawl, this : String) => {
    match who {
      Some(who) => who(this).is_live(x.id())
      None => says(x[f.name], this)
    }
  }
  @m.pen(
    @m.name("Scrawl"),
    c => {
      let by = c.refers("by_id", hiker.name)
      let beside = c.refers("beside_id", hiker.name)
      let name = c.held_by(c.mutable("name", a_name), by)
      {
        hut: c.refers("hut_id", hut.name),
        by,
        beside,
        name,
        other: c.held_by(c.mutable("other", a_name), beside),
        steps: c.mutable("steps", @m.int),
        page: c.state("page", all=[Waiting, Loaded, Shipped], born=[
          Waiting,
          Loaded,
        ]),
      }
    },
    // Whoever has walked thirteen says who he is.
    checks=f => {
      [
        @m.check(
          x => says(x, f, "").negate() | x[f.steps].equals(@m.lit(13L)).negate(),
          or_refuse=thirteen,
        ),
      ]
    },
    gates=f => {
      [
        @m.gate(
          f.page,
          Loaded,
          x => says(x, f, "").negate() & x[f.steps].equals(@m.lit(99L)).negate(),
          or_refuse=not_signed,
        ),
      ]
    },
  )
}

///|
/// Whether this is the name. Of one that is gone it is as if nothing was written.
fn[H, V] says(
  name : @m.Expr[H, V, @m.Personal[String]],
  this : String,
) -> @m.Expr[H, V, Bool] {
  name.or_erased(@m.lit("")).equals(@m.lit(this))
}

///|
/// Those who are called so.
fn called(this : String) -> @m.Who[Scrawl] {
  let which = if this == "" { "nobody" } else { "somebody" }
  @m.callers("scrawl", of=scrawl, never_stops="it is only asked about").only(
    which,
    me => says(me[scrawl.f.name], this),
    or_refuse=shut_,
  )
}

///|
/// All of one hut with so many steps, as long as there are any.
struct Pace {
  hut : @m.Field[Pace, @m.Id[Hut], @m.Link]
  steps : @m.Field[Pace, Int64, @m.Fixed]
  many : @m.Field[Pace, Int64, @m.Derived]
  anns : @m.Field[Pace, Int64, @m.Derived]
  /// Ann's, if there is one of hers.
  name : @m.Field[Pace, String?, @m.Derived]
}

///|
let pace : @m.Entity[Pace] = @m.projection(
  @m.name("Pace"),
  of=scrawl,
  many="many",
  (g, many) => {
    hut: g.by_ref("hut_id", scrawl.f.hut),
    steps: g.by("steps", scrawl.f.steps),
    many,
    anns: g.derived("anns", @m.int),
    name: g.derived("name", @m.opt(public_(@m.text(least=1, most=50)))),
  },
)

///|
struct Signs {
  hut : @m.Field[Signs, @m.Id[Hut], @m.Told]
  by : @m.Field[Signs, @m.Id[Hiker], @m.Told]
  beside : @m.Field[Signs, @m.Id[Hiker], @m.Told]
  name : @m.Field[Signs, @m.Personal[String], @m.Told]
  other : @m.Field[Signs, @m.Personal[String], @m.Told]
  steps : @m.Field[Signs, Int64, @m.Told]
  loaded : @m.Field[Signs, Bool, @m.Told]
  /// Whoever is with him leaves for good at once.
  leaves : @m.Field[Signs, Bool, @m.Told]
}

///|
let signs : @m.Interaction[Signs, Unit, @m.System] = @m.interaction(
  "Signs",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let by = i.arg_id(
      "by_id",
      hiker.name,
      @m.anyones().on_its_own(why="whoever comes by"),
    )
    let beside = i.arg_id("beside_id", hiker.name, @m.anyones())
    {
      hut: i.arg_id("hut_id", hut.name, @m.anyones().on_its_own(why="any hut")),
      by,
      beside,
      name: i.held_by(i.arg("name", a_name), by),
      other: i.held_by(i.arg("other", a_name), beside),
      steps: i.arg("steps", @m.int),
      loaded: i.arg("loaded", @m.bool),
      leaves: i.arg("leaves", @m.bool),
    }
  },
)

///|
fn signs_rules(i : Signs, pen : @m.Pen[Scrawl]) -> Array[@m.Step[Signs]] {
  [
    @m.at(hut, e => @m.by_id(e[i.hut]), (_, e) => {
      let signs = page => {
        pen.births(_ => {
          [
            scrawl.f.hut.from(e[i.hut]),
            scrawl.f.by.from(e[i.by]),
            scrawl.f.beside.from(e[i.beside]),
            scrawl.f.name.from(e[i.name]),
            scrawl.f.other.from(e[i.other]),
            scrawl.f.steps.from(e[i.steps]),
            scrawl.f.page.born(page),
          ]
        })
      }
      @m.when(e[i.loaded], signs(Loaded)).otherwise(signs(Waiting))
    }),
    @m.at(hiker, e => @m.by_id(e[i.beside]), (h, e) => {
      @m.when(
        e[i.leaves],
        hiker_pen.apply(
          h.moves(hiker.f.presence, from=[Here], to=Left, or_refuse=has_left),
        ),
      ).otherwise(@m.skip(why="he stays"))
    }),
  ]
}

///|
struct HandsIn {
  hut : @m.Field[HandsIn, @m.Id[Hut], @m.Told]
  by : @m.Field[HandsIn, @m.Id[Hiker], @m.Told]
  name : @m.Field[HandsIn, @m.Personal[String], @m.Told]
  rows : @m.Appends[HandsIn, Scrawl]
}

///|
/// The same written by a decision, one after another.
fn hands_in(pen : @m.Pen[Scrawl]) -> @m.Interaction[HandsIn, Unit, @m.System] {
  @m.interaction(
    "HandsIn",
    who=@m.system,
    outcome=@m.done(),
    i => {
      hut: i.arg_id("hut_id", hut.name, @m.anyones()),
      by: i.arg_id("by_id", hiker.name, @m.anyones()),
      name: i.arg("name", a_name),
      rows: i.appends(pen.entity()),
    },
    decide=(_, args, i) => {
      [21L, 22L].map(steps => {
        pen.row(i.rows, [
          scrawl.f.hut.to(args[i.hut]),
          scrawl.f.by.to(args[i.by]),
          scrawl.f.beside.to(args[i.by]),
          scrawl.f.name.to(args[i.name]),
          scrawl.f.other.to(args[i.name]),
          scrawl.f.steps.to(steps),
          scrawl.f.page.born(Waiting),
        ])
      })
    },
  )
}

///|
struct Rewrites {
  scrawl : @m.Field[Rewrites, @m.Id[Scrawl], @m.Told]
  name : @m.Field[Rewrites, @m.Personal[String], @m.Told]
  steps : @m.Field[Rewrites, Int64, @m.Told]
  page : @m.Field[Rewrites, BaleState, @m.Told]
}

///|
let rewrites : @m.Interaction[Rewrites, Unit, @m.System] = @m.interaction(
  "Rewrites",
  who=@m.system,
  outcome=@m.done(),
  i => {
    scrawl: i.arg_id("scrawl_id", scrawl.name, @m.anyones()),
    name: i.arg("name", a_name),
    steps: i.arg("steps", @m.int),
    page: i.arg("page", @m.one_of([Waiting, Loaded, Shipped])),
  },
)

///|
fn rewrites_rules(
  i : Rewrites,
  pen : @m.Pen[Scrawl],
) -> Array[@m.Step[Rewrites]] {
  [
    @m.at(scrawl, e => @m.by_id(e[i.scrawl]), (s, e) => {
      let set = [
        s.set(scrawl.f.name, e[i.name]),
        s.set(scrawl.f.steps, e[i.steps]),
      ]
      let turns = to => {
        pen.apply(
          s.moves(scrawl.f.page, from=[Waiting], to~, or_refuse=not_now),
          more=set,
        )
      }
      @m.when(e[i.page].among([Loaded]), turns(Loaded))
      .when(e[i.page].among([Shipped]), turns(Shipped))
      .otherwise(pen.apply(set[0], more=[set[1]]))
    }),
  ]
}

///|
struct TearsOut {
  scrawl : @m.Field[TearsOut, @m.Id[Scrawl], @m.Told]
}

///|
let tears_out : @m.Interaction[TearsOut, Unit, @m.System] = @m.interaction(
  "TearsOut",
  who=@m.system,
  outcome=@m.done(),
  i => { scrawl: i.arg_id("scrawl_id", scrawl.name, @m.anyones()), },
)

///|
fn tears_out_rules(
  i : TearsOut,
  pen : @m.Pen[Scrawl],
) -> Array[@m.Step[TearsOut]] {
  [
    @m.at(scrawl, e => @m.by_id(e[i.scrawl]), (s, _) => {
      @m.always(pen.apply(s.remove()))
    }),
  ]
}

///|
struct GoesHome {
  who : @m.Field[GoesHome, @m.Id[Hiker], @m.Told]
}

///|
let goes_home : @m.Interaction[GoesHome, Unit, @m.System] = @m.interaction(
  "GoesHome",
  who=@m.system,
  outcome=@m.done(),
  i => { who: i.arg_id("who_id", hiker.name, @m.anyones()), },
)

///|
fn goes_home_rules(
  i : GoesHome,
  _ : @m.Me[GoesHome, @m.System],
) -> Array[@m.Step[GoesHome]] {
  [
    @m.at(hiker, e => @m.by_id(e[i.who]), (h, _) => {
      @m.always(
        hiker_pen.apply(
          h.moves(hiker.f.presence, from=[Here], to=Left, or_refuse=has_left),
        ),
      )
    }),
  ]
}

///|
struct ShutsBook {
  hut : @m.Field[ShutsBook, @m.Id[Hut], @m.Told]
}

///|
let shuts_book : @m.Interaction[ShutsBook, Unit, @m.System] = @m.interaction(
  "ShutsBook",
  who=@m.system,
  outcome=@m.done(),
  i => { hut: i.arg_id("hut_id", hut.name, @m.anyones()), },
)

///|
/// Nothing is written in the book any more by this name; whatever is by it now has no steps from then on.
fn shuts_book_rules(
  i : ShutsBook,
  pen : @m.Pen[Scrawl],
  by_who~ : Bool,
  name : String,
) -> Array[@m.Step[ShutsBook]] {
  [
    @m.at(hut, e => @m.by_id(e[i.hut]), (h, _) => {
      @m.always(hut_pen.apply(h.set(hut.f.shut, @m.lit(true))))
    }),
    @m.each(
      scrawl,
      within=scrawl.f.hut,
      of=e => e[i.hut],
      where_=(s, _) => {
        if by_who {
          called(name).is_live(s.id())
        } else {
          says(s[scrawl.f.name], name)
        }
      },
      door=@m.closed((h, _) => h[hut.f.shut], or_refuse=book_is_shut),
      (s, _) => @m.always(pen.apply(s.set(scrawl.f.steps, @m.lit(0L)))),
    ),
  ]
}

///|
/// Whether it is Ann's is asked of the name itself, or by who counts. `told_apart`: of the first and the last it
/// is kept whether they are hers, and not how many steps they have. `shuts`: by which name nothing is written any
/// more once the book is shut.
fn trails(
  by_who~ : Bool,
  told_apart~ : Bool,
  shuts~ : String,
) -> (Array[@m.Module], @m.Interaction[HandsIn, Unit, @m.System]) {
  let pen = scrawl_of(if by_who { Some(called) } else { None })
  let hands_in = hands_in(pen)
  let is_ann = (s : @m.Raw[Scrawl, @m.Plain]) => {
    if by_who {
      called("ANN").is_live(s.id())
    } else {
      says(s[scrawl.f.name], "ANN")
    }
  }
  let modules = [
    @m.module_(
      "trails",
      [
        hiker.part(),
        hut.part(),
        pen.entity().part(),
        pace.part(),
        signs.part(),
        rewrites.part(),
        hands_in.part(),
        tears_out.part(),
        goes_home.part(),
        shuts_book.part(),
      ],
      wires=w => {
        w.when_asked(goes_home, goes_home_rules)
        w.when_asked(tears_out, (i, _) => tears_out_rules(i, pen))
        w.when_asked(rewrites, (i, _) => rewrites_rules(i, pen))
        w.when_asked(signs, (i, _) => signs_rules(i, pen))
        w.when_asked(shuts_book, (i, _) => {
          shuts_book_rules(i, pen, by_who~, shuts)
        })
        let by = scrawl.f.hut
        let steps = (s : @m.Raw[Scrawl, @m.Plain]) => s[scrawl.f.steps]
        let which = (s : @m.Raw[Scrawl, @m.Plain]) => {
          if told_apart {
            @m.choose(is_ann(s), @m.lit(100L), @m.lit(200L))
          } else {
            steps(s)
          }
        }
        w.on(scrawl.f.page.enters(Shipped), [
          @m.at(hut, e => @m.by_id(e[scrawl.f.hut]), (_, e) => {
            @m.always(
              pen.births(_ => {
                [
                  scrawl.f.hut.from(e[scrawl.f.hut]),
                  scrawl.f.by.from(e[scrawl.f.by]),
                  scrawl.f.beside.from(e[scrawl.f.beside]),
                  scrawl.f.name.from(e[scrawl.f.name]),
                  scrawl.f.other.from(e[scrawl.f.other]),
                  scrawl.f.steps.from(e[scrawl.f.steps] + @m.lit(1L)),
                  scrawl.f.page.born(Waiting),
                ]
              }),
            )
          }),
          @m.at(hut, e => @m.by_id(e[scrawl.f.hut]), (h, e) => {
            @m.when(
              e[scrawl.f.steps].equals(@m.lit(50L)),
              hut_pen.apply(h.set(hut.f.shut, @m.lit(true))),
            ).otherwise(@m.skip())
          }),
        ])
        // In the layer after it has come into the state it goes on to ninety-nine.
        w.on(scrawl.f.page.enters(Loaded), [
          @m.at(scrawl, _ => @m.own_row(), (s, _) => {
            @m.when(
              s[scrawl.f.steps].equals(@m.lit(98L)),
              pen.apply(s.set(scrawl.f.steps, @m.lit(99L))),
            ).otherwise(@m.skip())
          }),
        ])
        w.compute(hut.f.anns, @m.count(scrawl, by~, where_=is_ann))
        w.compute(
          hut.f.steps,
          @m.sum(scrawl, by~, value=x => x[scrawl.f.steps], where_=is_ann),
        )
        w.compute(
          hut.f.blank,
          @m.count(scrawl, by~, where_=s => says(s[scrawl.f.name], "")),
        )
        let same = @m.alike(scrawl.f.hut.is_in(pace.f.hut), more=[
          scrawl.f.steps.is_in(pace.f.steps),
        ])
        w.compute(pace.f.anns, @m.count(scrawl, by=same, where_=is_ann))
        w.compute(
          pace.f.name,
          @m.earliest(
            scrawl,
            by=same,
            value=s => s[scrawl.f.name].or_erased(@m.lit("gone")),
            order=s => @m.choose(is_ann(s), @m.lit(1L), @m.lit(2L)),
          ),
        )
        w.compute(
          hut.f.last_is,
          @m.latest(scrawl, by~, value=which, order=steps),
        )
        w.compute(
          hut.f.first_is,
          @m.earliest(scrawl, by~, value=which, order=steps),
        )
        w.compute(
          hut.f.last_name,
          @m.latest(
            scrawl,
            by~,
            value=s => s[scrawl.f.name].or_erased(@m.lit("gone")),
            order=steps,
          ),
        )
        w.compute(
          hut.f.first_name,
          @m.earliest(
            scrawl,
            by~,
            value=s => s[scrawl.f.name].or_erased(@m.lit("gone")),
            order=steps,
          ),
        )
      },
    ),
  ]
  (modules, hands_in)
}

///|
priv struct Outing {
  t : @trial.Trial
  hands_in : @m.Interaction[HandsIn, Unit, @m.System]
  told_apart : Bool
  hut : @m.Id[Hut]
}

///|
async fn Outing::on(
  t : @trial.Trial,
  told_apart~ : Bool,
  hands_in~ : @m.Interaction[HandsIn, Unit, @m.System],
) -> Outing {
  let hut = t.seed(hut, [@trial.holds(hut.f.shut, false)])
  { t, hands_in, told_apart, hut, }
}

///|
async fn Outing::comes(self : Outing) -> @m.Id[Hiker] {
  self.t.seed(hiker, [@trial.holds(hiker.f.presence, Here)])
}

///|
fn Outing::desk(self : Outing) -> @m.By[@m.System] {
  self.t.door().system("the desk")
}

///|
/// What comes of it, and that all that is worked out is as the rows now are.
async fn Outing::does(self : Outing, f : async () -> Unit) -> String {
  let said = code(f)
  self.agrees()
  said
}

///|
async fn Outing::signs(
  self : Outing,
  by : @m.Id[Hiker],
  name : String,
  steps : Int64,
  beside~ : @m.Id[Hiker] = by,
  other~ : String = "nobody",
  loaded~ : Bool = false,
  leaves~ : Bool = false,
) -> Unit {
  let cells = [
    signs.f.hut.to(self.hut),
    signs.f.by.to(by),
    signs.f.beside.to(beside),
    signs.f.name.to(@m.Personal::of(name)),
    signs.f.other.to(@m.Personal::of(other)),
    signs.f.steps.to(steps),
    signs.f.loaded.to(loaded),
    signs.f.leaves.to(leaves),
  ]
  ignore(self.t.app().dispatch(signs, by=self.desk(), cells))
}

///|
async fn Outing::writes(
  self : Outing,
  by : @m.Id[Hiker],
  name : String,
  steps : Int64,
  beside~ : @m.Id[Hiker] = by,
  other~ : String = "nobody",
  loaded~ : Bool = false,
  leaves~ : Bool = false,
) -> String {
  self.does(() => self.signs(by, name, steps, beside~, other~, loaded~, leaves~))
}

///|
async fn Outing::sends_home(self : Outing, who : @m.Id[Hiker]) -> Unit {
  let cells = [goes_home.f.who.to(who)]
  ignore(self.t.app().dispatch(goes_home, by=self.desk(), cells))
}

///|
async fn Outing::goes(self : Outing, who : @m.Id[Hiker]) -> String {
  self.does(() => self.sends_home(who))
}

///|
async fn Outing::makes_it(
  self : Outing,
  one : @m.Id[Scrawl],
  name : String,
  steps : Int64,
  page~ : BaleState = Waiting,
) -> String {
  self.does(() => {
    ignore(
      self.t
      .app()
      .dispatch(rewrites, by=self.desk(), [
        rewrites.f.scrawl.to(one),
        rewrites.f.name.to(@m.Personal::of(name)),
        rewrites.f.steps.to(steps),
        rewrites.f.page.to(page),
      ]),
    )
  })
}

///|
async fn Outing::hands_in(
  self : Outing,
  by : @m.Id[Hiker],
  name : String,
) -> String {
  let i = self.hands_in.f
  self.does(() => {
    ignore(
      self.t
      .app()
      .dispatch(self.hands_in, by=self.desk(), [
        i.hut.to(self.hut),
        i.by.to(by),
        i.name.to(@m.Personal::of(name)),
      ]),
    )
  })
}

///|
async fn Outing::one_with(self : Outing, steps : Int64) -> @m.Id[Scrawl] {
  self.t.rows(scrawl).filter(r => r[scrawl.f.steps] == steps)[0].id()
}

///|
/// What is kept of a name.
fn left_of(name : @m.Personal[String]) -> String {
  match name {
    Known(name) => name
    Erased => "gone"
  }
}

///|
/// The names as they are kept, by their steps.
async fn Outing::kept(self : Outing) -> Array[(Int64, String)] {
  let out = self.t
    .rows(scrawl)
    .map(r => (r[scrawl.f.steps], left_of(r[scrawl.f.name])))
  out.sort_by_key(one => one.0)
  out
}

///|
/// Every total is worked out again here from the rows that are kept.
async fn Outing::agrees(self : Outing) -> Unit {
  let kept = self.kept()
  let anns = kept.filter(one => one.1 == "ANN")
  let which = (one : (Int64, String)) => {
    if !self.told_apart {
      one.0
    } else if one.1 == "ANN" {
      100L
    } else {
      200L
    }
  }
  let many = anns.length().to_int64()
  let blank = kept.filter(one => one.1 == "gone").length().to_int64()
  let h = self.t.row(hut, self.hut).unwrap()
  @debug.assert_eq(
    (h[hut.f.anns], h[hut.f.steps], h[hut.f.blank]),
    (many, anns.fold(init=0L, (n, one) => n + one.0), blank),
  )
  @debug.assert_eq(
    (h[hut.f.last_is], h[hut.f.first_is]),
    (kept.last().map(which), kept.get(0).map(which)),
  )
  @debug.assert_eq(h[hut.f.last_name], kept.last().map(one => one.1))
  @debug.assert_eq(h[hut.f.first_name], kept.get(0).map(one => one.1))
  let paces : Map[Int64, Array[String]] = Map([])
  for one in kept {
    paces.get_or_init(one.0, () => []).push(one.1)
  }
  let found = self.t.rows(pace)
  assert_eq(found.length(), paces.length())
  for p in found {
    let names = paces.get(p[pace.f.steps]).unwrap_or([])
    let anns = names.filter(n => n == "ANN")
    assert_eq(
      (p[pace.f.many], p[pace.f.anns]),
      (names.length().to_int64(), anns.length().to_int64()),
    )
    guard p[pace.f.name] is Some(name) &&
      (if anns is [] { names } else { anns }).contains(name) else {
      fail("\{p[pace.f.steps]}: \{@debug.to_string(p[pace.f.name])}")
    }
  }
}

///|
/// Each way it is declared, on both databases.
async fn on_outing(
  name : String,
  f : async (Outing) -> Unit,
  shuts~ : String = "ANN",
) -> Unit {
  for told_apart in [false, true] {
    for by_who in [false, true] {
      let (modules, hands_in) = trails(by_who~, told_apart~, shuts~)
      on_new("\{name}_\{by_who}_\{told_apart}", modules, async fn(t) {
        f(Outing::on(t, told_apart~, hands_in~))
      })
    }
  }
}

///|
async test "what is worked out from a row that is written of somebody after he was erased is as if he had never been named" {
  on_outing("written_after", async fn(o) {
    let (ann, bob) = (o.comes(), o.comes())
    assert_eq(o.writes(ann, "ANN", 5L), "done")
    assert_eq(o.writes(bob, "BOB", 6L), "done")
    assert_eq(o.goes(ann), "done")
    @debug.assert_eq(o.kept(), [(5L, "gone"), (6L, "BOB")])
    // The least and the most of all: both of the ones at the ends are hers.
    assert_eq(o.writes(ann, "ANN", 9L), "done")
    assert_eq(o.writes(ann, "ANN", 2L), "done")
    @debug.assert_eq(o.kept(), [
      (2L, "gone"),
      (5L, "gone"),
      (6L, "BOB"),
      (9L, "gone"),
    ])
    assert_eq(found_of(o.t, "ANN"), [])
  })
}

///|
async test "a row that was written of somebody after he was erased is changed and taken away, and nothing of it is left in a total" {
  on_outing("changed_after", async fn(o) {
    let ann = o.comes()
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 9L), "done")
    let one = o.t.rows(scrawl)[0].id()
    assert_eq(o.makes_it(one, "ANN", 7L), "done")
    @debug.assert_eq(o.kept(), [(7L, "gone")])
    assert_eq(o.makes_it(one, "BEA", 8L), "done")
    @debug.assert_eq(o.kept(), [(8L, "gone")])
    let torn = o.does(() => {
      ignore(
        o.t.app().dispatch(tears_out, by=o.desk(), [tears_out.f.scrawl.to(one)]),
      )
    })
    assert_eq(torn, "done")
    assert_eq(o.kept().length(), 0)
    assert_eq(found_of(o.t, "ANN"), [])
  })
}

///|
async test "one is erased, and in the same dispatch a row is written of him and of one who was erased before" {
  on_outing("both_after", async fn(o) {
    let (ann, bob, cid) = (o.comes(), o.comes(), o.comes())
    let others = async fn() {
      o.t.rows(scrawl).map(r => left_of(r[scrawl.f.other]))
    }
    assert_eq(o.goes(ann), "done")
    // What is of the one goes, and what is of the other in the same row stays.
    assert_eq(o.writes(ann, "ANN", 1L, beside=bob, other="BOB"), "done")
    @debug.assert_eq((o.kept(), others()), ([(1L, "gone")], ["BOB"]))
    assert_eq(o.writes(cid, "ANN", 2L, beside=ann, other="BEA"), "done")
    @debug.assert_eq(o.kept()[1], (2L, "ANN"))
    assert_eq(found_of(o.t, "BEA"), [])
    assert_eq(
      o.writes(ann, "ANN", 3L, beside=bob, other="BOB", leaves=true),
      "done",
    )
    @debug.assert_eq(o.kept()[2], (3L, "gone"))
    assert_eq(found_of(o.t, "BOB"), [])
  })
}

///|
async test "what a check of a row asks of a name is asked of the row as it is kept" {
  on_outing("thirteen_after", async fn(o) {
    let ann = o.comes()
    assert_eq(o.writes(ann, "ANN", 13L), "done")
    let one = o.t.rows(scrawl)[0].id()
    assert_eq(o.makes_it(one, "ANN", 5L), "done")
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 13L), "thirteen")
    assert_eq(o.writes(ann, "ANN", 14L), "done")
    @debug.assert_eq(o.kept(), [(5L, "gone"), (14L, "gone")])
  })
}

///|
async fn Outing::shuts(self : Outing) -> String {
  self.does(() => {
    ignore(
      self.t
      .app()
      .dispatch(shuts_book, by=self.desk(), [shuts_book.f.hut.to(self.hut)]),
    )
  })
}

///|
/// Into the set of those without a name comes one that was written with it. It comes in as any other does, and
/// where the set is closed it does not.
async test "a set that nobody comes into any more is asked of the row as it is kept" {
  on_outing("shut_after", shuts="", async fn(o) {
    let (ann, bob) = (o.comes(), o.comes())
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 4L), "done")
    assert_eq(o.shuts(), "done")
    @debug.assert_eq(o.kept(), [(0L, "gone")])
    assert_eq(o.writes(ann, "ANN", 5L), "book_is_shut")
    assert_eq(o.writes(bob, "BOB", 6L), "done")
    // One that has been in it since before may be written again.
    let one = o.one_with(0L)
    assert_eq(o.makes_it(one, "ANN", 7L), "done")
    @debug.assert_eq(o.kept(), [(6L, "BOB"), (7L, "gone")])
    assert_eq(o.hands_in(ann, "ANN"), "book_is_shut")
    // And of what it leads to in the next layer none comes in.
    assert_eq(o.makes_it(one, "ANN", 8L, page=Shipped), "book_is_shut")
    @debug.assert_eq(o.kept(), [(6L, "BOB"), (7L, "gone")])
  })
  // Into the set of those with her name it does not come.
  on_outing("shut_to_ann", shuts="ANN", async fn(o) {
    let (ann, bob) = (o.comes(), o.comes())
    assert_eq(o.goes(ann), "done")
    assert_eq(o.shuts(), "done")
    assert_eq(o.writes(bob, "ANN", 3L), "book_is_shut")
    assert_eq(o.hands_in(bob, "ANN"), "book_is_shut")
    assert_eq(o.writes(ann, "ANN", 4L), "done")
    assert_eq(o.makes_it(o.one_with(4L), "ANN", 5L, page=Shipped), "done")
    assert_eq(o.hands_in(ann, "ANN"), "done")
    @debug.assert_eq(o.kept(), [
      (5L, "gone"),
      (6L, "gone"),
      (21L, "gone"),
      (22L, "gone"),
    ])
  })
  // It is shut by the same layer in which one comes in: that one is let be, by what was given or is kept alike.
  on_outing("shut_with_it", shuts="", async fn(o) {
    let (ann, bob) = (o.comes(), o.comes())
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(bob, "BOB", 1L, beside=ann, other="ANN"), "done")
    assert_eq(o.writes(ann, "ANN", 3L), "done")
    assert_eq(o.makes_it(o.one_with(3L), "ANN", 50L, page=Shipped), "done")
    @debug.assert_eq(o.kept(), [(1L, "BOB"), (50L, "gone"), (51L, "gone")])
    assert_eq(o.writes(ann, "ANN", 4L), "book_is_shut")
  })
}

///|
async test "what is asked of whoever comes into a state is asked of the row as it is kept" {
  on_outing("signed_after", async fn(o) {
    let (ann, bob) = (o.comes(), o.comes())
    assert_eq(o.writes(ann, "ANN", 1L, loaded=true), "done")
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 2L, loaded=true), "not_signed")
    assert_eq(o.writes(ann, "ANN", 3L), "done")
    assert_eq(o.makes_it(o.one_with(3L), "ANN", 4L, page=Loaded), "not_signed")
    assert_eq(o.writes(bob, "BOB", 5L, loaded=true), "done")
    @debug.assert_eq(o.kept(), [(1L, "gone"), (3L, "gone"), (5L, "BOB")])
    // What a later layer makes of the row has no say in it, though something in the row is gone.
    assert_eq(
      o.writes(bob, "BOB", 98L, beside=ann, other="ANN", loaded=true),
      "done",
    )
    assert_eq(o.writes(bob, "BOB", 99L, loaded=true), "not_signed")
    @debug.assert_eq(o.kept(), [
      (1L, "gone"),
      (3L, "gone"),
      (5L, "BOB"),
      (99L, "BOB"),
    ])
  })
}

///|
async test "what is written in a layer below is as if he had never been named, too" {
  on_outing("below_after", async fn(o) {
    let ann = o.comes()
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 3L), "done")
    assert_eq(o.makes_it(o.one_with(3L), "ANN", 5L, page=Shipped), "done")
    @debug.assert_eq(o.kept(), [(5L, "gone"), (6L, "gone")])
    // A check asks the one in the layer below.
    assert_eq(o.writes(ann, "ANN", 1L), "done")
    assert_eq(o.makes_it(o.one_with(1L), "ANN", 12L, page=Shipped), "thirteen")
    assert_eq(found_of(o.t, "ANN"), [])
  })
}

///|
async test "the record says that it is gone because he was erased" {
  on_outing("record_after", async fn(o) {
    let ann = o.comes()
    assert_eq(o.goes(ann), "done")
    assert_eq(o.writes(ann, "ANN", 9L), "done")
    let rows = o.t.under().env.driver.query(
      "SELECT \"now\", \"by\" FROM \{@names.kernel_table(Change)} WHERE \"entity\" = 'Scrawl' AND \"column\" = 'name'",
      [],
    )
    @debug.assert_eq(rows.map(r => r.values), [[Null, Text("[[\"erase\",0]]")]])
  })
}

///|
async test "one is erased while something of his is written, and whichever is first nothing of it is left" {
  on_outing("while_he_goes", async fn(o) {
    for i in 20..<60 {
      let ann = o.comes()
      let said = []
      let writes = () => {
        said.push(code(() => o.signs(ann, "ANN", i.to_int64())))
      }
      let goes = () => said.push(code(() => o.sends_home(ann)))
      @async.with_task_group(fn(group) {
        for one in (if i % 2 == 0 { [writes, goes] } else { [goes, writes] }) {
          group.spawn_bg(one)
        }
      })
      assert_eq(said, ["done", "done"])
      assert_eq(found_of(o.t, "ANN"), [])
    }
    o.agrees()
    assert_eq(o.kept().length(), 40)
  })
}

///|
/// Where any of it is found in what is kept.
async fn found_of(t : @trial.Trial, text : String) -> Array[String] {
  let out = []
  for
    one in [
      (@names.table("Scrawl"), "name"),
      (@names.table("Scrawl"), "other"),
      (@names.kernel_table(Personal), "value"),
      (@names.kernel_table(Event), "payload"),
      (@names.kernel_table(Change), "was"),
      (@names.kernel_table(Change), "now"),
    ] {
    let (table, column) = one
    let rows = t.under().env.driver.query(
      "SELECT 1 FROM \{table} WHERE CAST(\"\{column}\" AS TEXT) LIKE '%\{text}%'",
      [],
    )
    if !rows.is_empty() {
      out.push("\{table}.\{column}")
    }
  }
  out
}

///|
struct NameTag {
  by : @m.Field[NameTag, @m.Id[Hiker], @m.Link]
  name : @m.Field[NameTag, @m.Personal[String], @m.Mutable]
}

///|
/// No two have the same name on them.
let name_tag_pen : @m.Pen[NameTag] = @m.pen(
  @m.name("NameTag"),
  c => {
    let by = c.refers("by_id", hiker.name)
    { by, name: c.held_by(c.mutable("name", a_name), by), }
  },
  keys=b => [@m.key([b.name.col()], or_refuse=not_signed)],
)

///|
let name_tag : @m.Entity[NameTag] = name_tag_pen.entity()

///|
struct TiesTag {
  by : @m.Field[TiesTag, @m.Id[Hiker], @m.Told]
  name : @m.Field[TiesTag, @m.Personal[String], @m.Told]
}

///|
let ties_tag : @m.Interaction[TiesTag, Unit, @m.System] = @m.interaction(
  "TiesTag",
  who=@m.system,
  outcome=@m.done(),
  i => {
    by: i.arg_id("by_id", hiker.name, @m.anyones()),
    name: i.arg("name", a_name),
  },
)

///|
fn ties_tag_rules(
  i : TiesTag,
  _ : @m.Me[TiesTag, @m.System],
) -> Array[@m.Step[TiesTag]] {
  [
    @m.at(hiker, e => @m.by_id(e[i.by]), (_, e) => {
      @m.always(
        name_tag_pen.births(_ => {
          [name_tag.f.by.from(e[i.by]), name_tag.f.name.from(e[i.name])]
        }),
      )
    }),
  ]
}

///|
async test "a name that is not kept is in nobody's way, though it is the only one of its kind" {
  let modules = [
    @m.module_(
      "tags",
      [hiker.part(), name_tag.part(), ties_tag.part(), goes_home.part()],
      wires=w => {
        w.when_asked(ties_tag, ties_tag_rules)
        w.when_asked(goes_home, goes_home_rules)
      },
    ),
  ]
  on_new("tags_after", modules, async fn(t) {
    let comes = () => t.seed(hiker, [@trial.holds(hiker.f.presence, Here)])
    let (ann, bob) = (comes(), comes())
    let by = t.door().system("the desk")
    let cells = [goes_home.f.who.to(ann)]
    ignore(t.app().dispatch(goes_home, by~, cells))
    let tie = async fn(who : @m.Id[Hiker], name : String) {
      let cells = [
        ties_tag.f.by.to(who),
        ties_tag.f.name.to(@m.Personal::of(name)),
      ]
      code(() => ignore(t.app().dispatch(ties_tag, by~, cells)))
    }
    assert_eq(tie(bob, "BOB"), "done")
    assert_eq(tie(bob, "BOB"), "not_signed")
    assert_eq(tie(ann, "BOB"), "done")
    assert_eq(tie(ann, "ANN"), "done")
    assert_eq(tie(ann, "ANN"), "done")
    let names = t.rows(name_tag).map(r => left_of(r[name_tag.f.name]))
    names.sort()
    assert_eq(names, ["BOB", "gone", "gone", "gone"])
  })
}
