// How long a ship each berth takes, the coast says. The berth looks it up in the quay, that one in the harbour, and that
// one in the coast; nothing of it is kept on the way. Where coasts allow less, every berth below them is asked once more.

///|
struct Sea {
  nr : @m.Field[Sea, Int64, @m.Fixed]
  words : @m.Field[Sea, Int64, @m.Derived]
}

///|
let sea_pen : @m.Pen[Sea] = @m.pen(@m.name("Sea"), c => {
  nr: c.col("nr", @m.int),
  words: c.derived("words", @m.int),
})

///|
let sea : @m.Entity[Sea] = sea_pen.entity()

///|
struct Coast {
  sea : @m.Field[Coast, @m.Id[Sea], @m.Link]
  most : @m.Field[Coast, Int64, @m.Mutable]
}

///|
let coast_pen : @m.Pen[Coast] = @m.pen(@m.name("Coast"), c => {
  sea: c.refers("sea_id", sea.name),
  most: c.mutable("most", @m.int),
})

///|
let coast : @m.Entity[Coast] = coast_pen.entity()

///|
/// How much the coasts of a sea allow from now on.
struct Word {
  sea : @m.Field[Word, @m.Id[Sea], @m.Link]
  most : @m.Field[Word, Int64, @m.Fixed]
}

///|
let word_pen : @m.Pen[Word] = @m.pen(@m.name("Word"), c => {
  sea: c.refers("sea_id", sea.name),
  most: c.col("most", @m.int),
})

///|
let word : @m.Entity[Word] = word_pen.entity()

///|
struct Harbour {
  coast : @m.Field[Harbour, @m.Id[Coast], @m.Link]
  most : @m.Field[Harbour, Int64, @m.Derived]
}

///|
let harbour_pen : @m.Pen[Harbour] = @m.pen(@m.name("Harbour"), c => {
  coast: c.refers("coast_id", coast.name),
  most: c.derived("most", @m.int),
})

///|
let harbour : @m.Entity[Harbour] = harbour_pen.entity()

///|
struct Quay {
  harbour : @m.Field[Quay, @m.Id[Harbour], @m.Link]
  most : @m.Field[Quay, Int64, @m.Derived]
}

///|
let quay_pen : @m.Pen[Quay] = @m.pen(@m.name("Quay"), c => {
  harbour: c.refers("harbour_id", harbour.name),
  most: c.derived("most", @m.int),
})

///|
let quay : @m.Entity[Quay] = quay_pen.entity()

///|
struct Berth {
  quay : @m.Field[Berth, @m.Id[Quay], @m.Link]
  length : @m.Field[Berth, Int64, @m.Fixed]
  most : @m.Field[Berth, Int64, @m.Derived]
}

///|
let berth_pen : @m.Pen[Berth] = @m.pen(
  @m.name("Berth"),
  c => {
    quay: c.refers("quay_id", quay.name),
    length: c.col("length", @m.int),
    most: c.derived("most", @m.int),
  },
  checks=b => {
    [@m.check(x => x[b.length].at_most(x[b.most]), or_refuse=not_found)]
  },
)

///|
let berth : @m.Entity[Berth] = berth_pen.entity()

///|
struct Settles {
  many : @m.Field[Settles, Int64, @m.Told]
  apart : @m.Field[Settles, Bool, @m.Told]
  seas : @m.Appends[Settles, Sea]
  coasts : @m.Appends[Settles, Coast]
  harbours : @m.Appends[Settles, Harbour]
  quays : @m.Appends[Settles, Quay]
  berths : @m.Appends[Settles, Berth]
}

///|
/// A sea with so many berths, each in a harbour of its own; all of one coast, or `apart`, each of another.
let settles : @m.Interaction[Settles, Unit, @m.System] = @m.interaction(
  "Settles",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    apart: i.arg("apart", @m.bool),
    seas: i.appends(sea),
    coasts: i.appends(coast),
    harbours: i.appends(harbour),
    quays: i.appends(quay),
    berths: i.appends(berth),
  },
  decide=(ctx, args, i) => {
    let s = sea_pen.numbered(ctx, i.seas, [sea.f.nr.to(1L)])
    let out = [s.row()]
    let a_coast = () => {
      let c = coast_pen.numbered(ctx, i.coasts, [
        coast.f.sea.to(s.id()),
        coast.f.most.to(9L),
      ])
      out.push(c.row())
      c.id()
    }
    let one = if args[i.apart] { None } else { Some(a_coast()) }
    for _ in 0L..<args[i.many] {
      let h = harbour_pen.numbered(ctx, i.harbours, [
        harbour.f.coast.to(one.unwrap_or_else(a_coast)),
      ])
      let q = quay_pen.numbered(ctx, i.quays, [quay.f.harbour.to(h.id())])
      out.append([
        h.row(),
        q.row(),
        berth_pen.row(i.berths, [berth.f.quay.to(q.id()), berth.f.length.to(5L)]),
      ])
    }
    out
  },
)

///|
struct Lowers {
  sea : @m.Field[Lowers, @m.Id[Sea], @m.Told]
  most : @m.Field[Lowers, Int64, @m.Told]
}

///|
/// Every coast of the sea allows so much from now on. That is written down first, and the coasts go by how often it
/// was: which of them change is not known before.
let lowers : @m.Interaction[Lowers, Unit, @m.System] = @m.interaction(
  "Lowers",
  who=@m.system,
  outcome=@m.done(),
  i => {
    sea: i.arg_id("sea_id", sea.name, @m.anyones()),
    most: i.arg("most", @m.int),
  },
)

///|
let looked_up : @m.Module = @m.module_(
  "looked_up",
  [
    sea.part(),
    coast.part(),
    word.part(),
    harbour.part(),
    quay.part(),
    berth.part(),
    settles.part(),
    lowers.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.compute(harbour.f.most, @m.lookup(harbour.f.coast.then(coast.f.most)))
    w.compute(quay.f.most, @m.lookup(quay.f.harbour.then(harbour.f.most)))
    w.compute(berth.f.most, @m.lookup(berth.f.quay.then(quay.f.most)))
    w.compute(sea.f.words, @m.count(word, by=word.f.sea))
    w.when_asked(lowers, (i, _) => {
      [
        @m.at(sea, e => @m.by_id(e[i.sea], missing=@m.refuse(not_found)), (s, e) => {
          @m.always(
            word_pen.births(_ => {
              [word.f.sea.from(s.id()), word.f.most.from(e[i.most])]
            }),
          )
        }),
      ]
    })
    w.on(word.born(), [
      @m.each(
        coast,
        within=coast.f.sea,
        of=e => e[word.f.sea],
        missing=not_found,
        where_=(_, _) => @m.lit(true),
        (c, e) => {
          @m.when(
            c[coast.f.sea.then(sea.f.words)].at_least(@m.lit(1L)),
            coast_pen.apply(c.set(coast.f.most, e[word.f.most])),
          ).otherwise(@m.skip(why="nothing was said"))
        },
      ),
    ])
  },
)

///|
test "nothing is wrong with what is looked up where it is looked up in turn" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([looked_up.plan(cap)]).map(f => {
      "\{f.check} \{f.at}: \{f.what}"
    }),
    [],
  )
}

///|
/// A coast allows less, which is refused where a berth holds a longer ship; and then somewhat less, which is not.
async fn lowered(what : String, apart~ : Bool) -> Unit {
  on_both(under => Yard::open(under, looked_up, []), async fn(yard) {
    let system = yard.door.system("the yard")
    takes_the_same(
      yard,
      what,
      many => {
        let s = yard.does(settles, system, [
            settles.f.many.to(many.to_int64()),
            settles.f.apart.to(apart),
          ]).born
          .iter()
          .find_first(r => r.entity == "Sea")
          .unwrap().id
        let to = async fn(most : Int64) {
          ignore(
            yard.does(lowers, system, [
              lowers.f.sea.to(@m.Id::parse(s)),
              lowers.f.most.to(most),
            ]),
          )
        }
        let refused = try {
          to(4L)
          "done"
        } catch {
          @run.Stop::Refused(_, ..) => "refused"
          error => raise error
        }
        (yard.watched.during(() => to(6L)), refused)
      },
      _ => ["refused"],
    )
  })
}

///|
async test "a coast allows less, and so many berths look that up by way of others" {
  lowered(
    "many rows are checked by what is looked up level by level",
    apart=false,
  )
}

///|
async test "so many coasts allow less, and below each there is a berth that looks it up by way of others" {
  lowered(
    "many rows change, and others are checked by what is looked up there level by level",
    apart=true,
  )
}
