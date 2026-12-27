// A bell rings when its hour has come, as long as it may, and once for each hour. Whether it may is told by the bell
// itself, or by a row above it. Where it has rung and may not for a while, it rings once more as soon as it may again:
// whichever row says so, and however far above the bell that one is.

///|
struct Parish {
  open : @m.Field[Parish, Bool, @m.Mutable]
}

///|
let parish_pen : @m.Pen[Parish] = @m.pen(@m.name("Parish"), c => {
  open: c.mutable("open", @m.bool),
})

///|
let parish : @m.Entity[Parish] = parish_pen.entity()

///|
struct Tower {
  parish : @m.Field[Tower, @m.Id[Parish], @m.Link]
  open : @m.Field[Tower, Bool, @m.Mutable]
  parish_open : @m.Field[Tower, Bool, @m.Derived]
}

///|
let tower_pen : @m.Pen[Tower] = @m.pen(@m.name("Tower"), c => {
  parish: c.refers("parish_id", parish.name),
  open: c.mutable("open", @m.bool),
  parish_open: c.derived("parish_open", @m.bool),
})

///|
let tower : @m.Entity[Tower] = tower_pen.entity()

///|
struct Ringer {
  awake : @m.Field[Ringer, Bool, @m.Mutable]
}

///|
let ringer_pen : @m.Pen[Ringer] = @m.pen(@m.name("Ringer"), c => {
  awake: c.mutable("awake", @m.bool),
})

///|
let ringer : @m.Entity[Ringer] = ringer_pen.entity()

///|
let ringing : @m.Who[Ringer] = @m.callers("ringer", of=ringer, live=me => {
  [(me[ringer.f.awake], no)]
})

///|
struct Bell {
  tower : @m.Field[Bell, @m.Id[Tower], @m.Link]
  ringer : @m.Field[Bell, @m.Id[Ringer], @m.Link]
  open : @m.Field[Bell, Bool, @m.Mutable]
  hour : @m.Field[Bell, @m.Time, @m.Mutable]
  rung : @m.Field[Bell, Int64, @m.Mutable]
  tower_open : @m.Field[Bell, Bool, @m.Derived]
  parish_open : @m.Field[Bell, Bool, @m.Derived]
}

///|
let bell_pen : @m.Pen[Bell] = @m.pen(@m.name("Bell"), c => {
  tower: c.refers("tower_id", tower.name),
  ringer: c.refers("ringer_id", ringer.name),
  open: c.mutable("open", @m.bool),
  hour: c.mutable("hour", @m.time),
  rung: c.mutable("rung", @m.int),
  tower_open: c.derived("tower_open", @m.bool),
  parish_open: c.derived("parish_open", @m.bool),
})

///|
let bell : @m.Entity[Bell] = bell_pen.entity()

///|
struct Opens[E] {
  row : @m.Field[Opens[E], @m.Id[E], @m.Told]
  open : @m.Field[Opens[E], Bool, @m.Told]
}

///|
/// It writes this row, and no other.
fn[E] opens(
  of : @m.Entity[E],
  name : String,
) -> @m.Interaction[Opens[E], Unit, @m.System] {
  @m.interaction("\{name}Opens", who=@m.system, outcome=@m.done(), i => {
    row: i.arg_id("row_id", of.name, @m.anyones()),
    open: i.arg("open", @m.bool),
  })
}

///|
fn[E] opened(
  w : @m.Wiring,
  asked : @m.Interaction[Opens[E], Unit, @m.System],
  pen : @m.Pen[E],
  open : @m.Field[E, Bool, @m.Mutable],
) -> Unit {
  w.when_asked(asked, (i, _) => {
    [
      @m.at(pen.entity(), e => @m.by_id(e[i.row]), (x, e) => {
        @m.always(pen.apply(x.set(open, e[i.open])))
      }),
    ]
  })
}

///|
let parish_opens : @m.Interaction[Opens[Parish], Unit, @m.System] = opens(
  parish, "Parish",
)

///|
let tower_opens : @m.Interaction[Opens[Tower], Unit, @m.System] = opens(
  tower, "Tower",
)

///|
let ringer_wakes : @m.Interaction[Opens[Ringer], Unit, @m.System] = opens(
  ringer, "Ringer",
)

///|
let bell_opens : @m.Interaction[Opens[Bell], Unit, @m.System] = opens(
  bell, "Bell",
)

///|
fn bells(
  may : (@m.Host[Bell, @m.Plain]) -> @m.Expr[Bell, @m.Plain, Bool],
) -> Array[@m.Module] {
  let rings = @m.timer("Rings", of=bell, at=b => b.hour, while_=may)
  [
    @m.module_(
      "bells",
      [
        parish.part(),
        tower.part(),
        ringer.part(),
        bell.part(),
        parish_opens.part(),
        tower_opens.part(),
        ringer_wakes.part(),
        bell_opens.part(),
        rings.part(),
      ],
      wires=w => {
        opened(w, parish_opens, parish_pen, parish.f.open)
        opened(w, tower_opens, tower_pen, tower.f.open)
        opened(w, ringer_wakes, ringer_pen, ringer.f.awake)
        opened(w, bell_opens, bell_pen, bell.f.open)
        w.on(rings.due(), [
          @m.at(bell, _ => @m.own_row(), (b, _) => {
            @m.always(
              bell_pen.apply(b.set(bell.f.rung, b[bell.f.rung] + @m.lit(1L))),
            )
          }),
        ])
        w.compute(
          tower.f.parish_open,
          @m.lookup(tower.f.parish.then(parish.f.open)),
        )
        w.compute(bell.f.tower_open, @m.lookup(bell.f.tower.then(tower.f.open)))
        w.compute(
          bell.f.parish_open,
          @m.lookup(bell.f.tower.then(tower.f.parish_open)),
        )
      },
    ),
  ]
}

///|
/// The row that says whether a bell may ring.
enum Says {
  Itself
  ItsTower
  ItsParish
  ItsRinger
}

///|
let ways : Array[
  (String, Says, (@m.Host[Bell, @m.Plain]) -> @m.Expr[Bell, @m.Plain, Bool]),
] = {
  let up = bell.f.tower
  let to_parish = up.then(tower.f.parish)
  [
    ("itself", Itself, b => b[bell.f.open]),
    ("tower", ItsTower, b => b[up.then(tower.f.open)]),
    ("parish", ItsParish, b => b[to_parish.then(parish.f.open)]),
    ("tower_looked_up", ItsTower, b => b[bell.f.tower_open]),
    ("parish_looked_up_twice", ItsParish, b => b[bell.f.parish_open]),
    ("parish_looked_up_there", ItsParish, b => b[up.then(tower.f.parish_open)]),
    (
      "a_name_of_the_tower",
      ItsTower,
      b => {
        b.holds_at(up, @m.condition("is_open", of=tower, t => t[tower.f.open]))
      },
    ),
    ("its_ringer", ItsRinger, b => ringing.is_live(b[bell.f.ringer])),
    (
      "either",
      ItsTower,
      b => b[up.then(tower.f.open)] | b[bell.f.open].negate(),
    ),
  ]
}

///|
async test "a bell that has rung and may not for a while rings once more, whichever row says that it may" {
  for one in ways {
    let (name, says, may) = one
    on_new("bells_\{name}", bells(may), async fn(t, by) {
      let p = t.seed(parish, [@trial.holds(parish.f.open, true)])
      let w = t.seed(tower, [
        @trial.holds(tower.f.parish, p),
        @trial.holds(tower.f.open, true),
      ])
      let r = t.seed(ringer, [@trial.holds(ringer.f.awake, true)])
      let a_bell = () => {
        t.seed(bell, [
          @trial.holds(bell.f.tower, w),
          @trial.holds(bell.f.ringer, r),
          @trial.holds(bell.f.open, true),
          @trial.holds(bell.f.hour, start),
          @trial.holds(bell.f.rung, 0L),
        ])
      }
      let two = [a_bell(), a_bell()]
      let rung = async fn() {
        t.pass(@m.minutes(1))
        let out = []
        for id in two {
          out.push(t.row(bell, id).unwrap()[bell.f.rung])
        }
        out
      }
      let all_open = async fn(open : Bool) {
        let app = t.app()
        match says {
          Itself =>
            for id in two {
              let given = [bell_opens.f.row.to(id), bell_opens.f.open.to(open)]
              ignore(app.dispatch(bell_opens, by~, given))
            }
          ItsTower => {
            let given = [tower_opens.f.row.to(w), tower_opens.f.open.to(open)]
            ignore(app.dispatch(tower_opens, by~, given))
          }
          ItsParish => {
            let given = [parish_opens.f.row.to(p), parish_opens.f.open.to(open)]
            ignore(app.dispatch(parish_opens, by~, given))
          }
          ItsRinger => {
            let given = [ringer_wakes.f.row.to(r), ringer_wakes.f.open.to(open)]
            ignore(app.dispatch(ringer_wakes, by~, given))
          }
        }
      }
      let told = [rung(), rung()]
      all_open(false)
      told.push(rung())
      all_open(true)
      told.push(rung())
      told.push(rung())
      assert_eq((name, told), (name, [[1L, 1], [1, 1], [1, 1], [2, 2], [2, 2]]))
    })
  }
}
