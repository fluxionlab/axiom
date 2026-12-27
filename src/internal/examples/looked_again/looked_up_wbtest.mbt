// A berth takes no ship that is longer than the coast allows. How long that is, it looks up: in the coast itself, or in
// a row on the way there, where it is looked up in turn and nothing of it is kept. Whichever way that is, the check of
// the berth is asked once more when the coast allows less.

///|
struct Coast {
  most : @m.Field[Coast, Int64, @m.Mutable]
}

///|
let coast_pen : @m.Pen[Coast] = @m.pen(@m.name("Coast"), c => {
  most: c.mutable("most", @m.int),
})

///|
let coast : @m.Entity[Coast] = coast_pen.entity()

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
  length : @m.Field[Berth, Int64, @m.Mutable]
  most : @m.Field[Berth, Int64, @m.Derived]
}

///|
let berth_pen : @m.Pen[Berth] = @m.pen(
  @m.name("Berth"),
  c => {
    quay: c.refers("quay_id", quay.name),
    length: c.mutable("length", @m.int),
    most: c.derived("most", @m.int),
  },
  checks=b => [@m.check(x => x[b.length].at_most(x[b.most]), or_refuse=no)],
)

///|
let berth : @m.Entity[Berth] = berth_pen.entity()

///|
struct Allow {
  coast : @m.Field[Allow, @m.Id[Coast], @m.Told]
  most : @m.Field[Allow, Int64, @m.Told]
}

///|
let allow : @m.Interaction[Allow, Unit, @m.System] = @m.interaction(
  "Allow",
  who=@m.system,
  outcome=@m.done(),
  i => {
    coast: i.arg_id("coast_id", coast.name, @m.anyones()),
    most: i.arg("most", @m.int),
  },
)

///|
/// `berth_by` and `quay_by`: how each of them looks it up.
fn coasts(
  berth_by : @m.Formula[Berth, Int64, @m.Derived],
  quay_by : @m.Formula[Quay, Int64, @m.Derived],
) -> Array[@m.Module] {
  [
    @m.module_(
      "coasts",
      [coast.part(), harbour.part(), quay.part(), berth.part(), allow.part()],
      wires=w => {
        w.when_asked(allow, (i, _) => {
          [
            @m.at(coast, e => @m.by_id(e[i.coast]), (c, e) => {
              @m.always(coast_pen.apply(c.set(coast.f.most, e[i.most])))
            }),
          ]
        })
        w.compute(harbour.f.most, @m.lookup(harbour.f.coast.then(coast.f.most)))
        w.compute(quay.f.most, quay_by)
        w.compute(berth.f.most, berth_by)
      },
    ),
  ]
}

///|
async test "a check goes by what is looked up in a row that looks it up itself: it is asked once more" {
  let to_quay = berth.f.quay
  let to_harbour = to_quay.then(quay.f.harbour)
  let to_coast = quay.f.harbour.then(harbour.f.coast)
  let (past, by_harbour) = (
    @m.lookup(to_coast.then(coast.f.most)),
    @m.lookup(quay.f.harbour.then(harbour.f.most)),
  )
  let ways = [
    (
      "in_the_coast",
      @m.lookup(to_harbour.then(harbour.f.coast).then(coast.f.most)),
      past,
    ),
    ("in_the_harbour", @m.lookup(to_harbour.then(harbour.f.most)), past),
    ("in_the_quay", @m.lookup(to_quay.then(quay.f.most)), past),
    ("in_each", @m.lookup(to_quay.then(quay.f.most)), by_harbour),
  ]
  for one in ways {
    let (name, berth_by, quay_by) = one
    on_new("coasts_\{name}", coasts(berth_by, quay_by), async fn(t, by) {
      let a_berth = async fn(length : Int64) {
        let c = t.seed(coast, [@trial.holds(coast.f.most, 10L)])
        let h = t.seed(harbour, [@trial.holds(harbour.f.coast, c)])
        let q = t.seed(quay, [@trial.holds(quay.f.harbour, h)])
        ignore(
          t.seed(berth, [
            @trial.holds(berth.f.quay, q),
            @trial.holds(berth.f.length, length),
          ]),
        )
        c
      }
      let allows = async fn(c : @m.Id[Coast], most : Int64) {
        let said = said_by(() => {
          ignore(
            t
            .app()
            .dispatch(allow, by~, [allow.f.coast.to(c), allow.f.most.to(most)]),
          )
        })
        (said, t.row(coast, c).unwrap()[coast.f.most])
      }
      let (long, short) = (a_berth(8L), a_berth(3L))
      assert_eq((name, allows(long, 5L)), (name, ("no", 10L)))
      assert_eq((name, allows(long, 8L)), (name, ("done", 8L)))
      // Another coast, and a berth that is short enough.
      assert_eq((name, allows(short, 5L)), (name, ("done", 5L)))
    })
  }
}
