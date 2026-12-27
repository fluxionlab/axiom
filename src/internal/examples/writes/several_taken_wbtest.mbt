// One dispatch breaks several things at once. Which of them it is told follows from what is declared: the
// same on both databases and each time, whatever ids the new rows are given and whichever is written first.
// First what each row must hold by itself, then the keys, then that no row ends before it begins, then that
// no two overlap; and among several of a kind the entities and what they declare by their order.

///|
struct Lane {
  a : @m.Field[Lane, Int64?, @m.Fixed]
  b : @m.Field[Lane, Int64?, @m.Fixed]
  tag : @m.Field[Lane, Int64?, @m.Fixed]
  number : @m.Field[Lane, Int64?, @m.Fixed]
  size : @m.Field[Lane, Int64, @m.Fixed]
  from : @m.Field[Lane, Int64, @m.Fixed]
  until : @m.Field[Lane, Int64, @m.Fixed]
}

///|
fn lane(name : String) -> @m.Pen[Lane] {
  let taken = (what : String) => {
    @m.refusal("\{name.to_lower()}_\{what}_taken", status=409)
  }
  @m.pen(
    @m.name(name),
    c => {
      a: c.col("a", @m.opt(@m.int)),
      b: c.col("b", @m.opt(@m.int)),
      tag: c.col("tag", @m.opt(@m.int)),
      number: c.col("number", @m.opt(@m.int)),
      size: c.col("size", @m.int),
      from: c.col("from", @m.int),
      until: c.col("until", @m.int),
    },
    keys=l => {
      [
        @m.key([l.number.col()], or_refuse=taken("number")),
        @m.key([l.tag.col()], or_refuse=taken("tag")),
      ]
    },
    checks=l => {
      [
        @m.check(
          x => x[l.size].less(@m.lit(100L)),
          or_refuse=@m.refusal("\{name.to_lower()}_too_wide", status=422),
        ),
        @m.check(
          x => x[l.size].at_least(@m.lit(1L)),
          or_refuse=@m.refusal("\{name.to_lower()}_too_narrow", status=422),
        ),
      ]
    },
    // `b` before `a`: neither the letters nor the columns say which comes first.
    apart=l => {
      [l.b, l.a].mapi((i, c) => {
        @m.no_overlap(
          [c.col()],
          from=l.from,
          until=l.until,
          or_refuse=taken(if i == 0 { "b" } else { "a" }),
        )
      })
    },
  )
}

///|
/// The one that is declared first has the later name.
let upper_pen : @m.Pen[Lane] = lane("Upper")

///|
let upper : @m.Entity[Lane] = upper_pen.entity()

///|
let lower_pen : @m.Pen[Lane] = lane("Lower")

///|
let lower : @m.Entity[Lane] = lower_pen.entity()

///|
struct Stretch {
  upper : @m.Field[Stretch, Bool, @m.Told]
  a : @m.Field[Stretch, Int64?, @m.Told]
  b : @m.Field[Stretch, Int64?, @m.Told]
  tag : @m.Field[Stretch, Int64?, @m.Told]
  number : @m.Field[Stretch, Int64?, @m.Told]
  size : @m.Field[Stretch, Int64, @m.Told]
  until : @m.Field[Stretch, Int64, @m.Told]
}

///|
let stretch : @m.Record[Stretch] = @m.record(@m.anyone, i => {
  upper: i.arg("upper", @m.bool),
  a: i.arg("a", @m.opt(@m.int)),
  b: i.arg("b", @m.opt(@m.int)),
  tag: i.arg("tag", @m.opt(@m.int)),
  number: i.arg("number", @m.opt(@m.int)),
  size: i.arg("size", @m.int),
  until: i.arg("until", @m.int),
})

///|
struct TakeLanes {
  all : @m.Field[TakeLanes, Array[@m.Args[Stretch]], @m.Told]
  upper : @m.Appends[TakeLanes, Lane]
  lower : @m.Appends[TakeLanes, Lane]
}

///|
let take_lanes : @m.Interaction[TakeLanes, Unit, @m.System] = @m.interaction(
  "TakeLanes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    all: i.arg("all", @m.list(stretch.ty)),
    upper: i.appends(upper),
    lower: i.appends(lower),
  },
  decide=(_, args, i) => {
    args[i.all].map(s => {
      let (pen, rows, f) = if s[stretch.f.upper] {
        (upper_pen, i.upper, upper.f)
      } else {
        (lower_pen, i.lower, lower.f)
      }
      pen.row(rows, [
        f.a.to(s[stretch.f.a]),
        f.b.to(s[stretch.f.b]),
        f.tag.to(s[stretch.f.tag]),
        f.number.to(s[stretch.f.number]),
        f.size.to(s[stretch.f.size]),
        f.from.to(10L),
        f.until.to(s[stretch.f.until]),
      ])
    })
  },
)

///|
let lanes : @m.Module = @m.module_("lanes", [
  upper.part(),
  lower.part(),
  take_lanes.part(),
])

///|
fn stretched(
  in_upper : Bool,
  a : Int64?,
  b : Int64?,
  tag? : Int64,
  number? : Int64,
  size~ : Int64 = 1L,
  until~ : Int64 = 20L,
) -> @m.Args[Stretch] {
  stretch.of([
    stretch.f.upper.to(in_upper),
    stretch.f.a.to(a),
    stretch.f.b.to(b),
    stretch.f.tag.to(tag),
    stretch.f.number.to(number),
    stretch.f.size.to(size),
    stretch.f.until.to(until),
  ])
}

///|
async test "of several that are broken at once, what is declared says which is told" {
  on_new("several_taken", [lanes], async fn(t) {
    let by = t.door().system("the yard")
    let take = async fn(all : Array[@m.Args[Stretch]]) {
      said_by(() => {
        ignore(t.app().dispatch(take_lanes, by~, [take_lanes.f.all.to(all)]))
      })
    }
    // 1 is taken in each, by `a` and by `b`; the rest is free.
    assert_eq(
      take([
        stretched(true, Some(1L), Some(1L), number=1L, tag=1L),
        stretched(false, Some(1L), Some(1L), number=1L, tag=1L),
      ]),
      "done",
    )
    let u = true
    let l = false
    let one = Some(1L)
    let back = 5L
    let cases : Array[(String, () -> Array[@m.Args[Stretch]], String)] = [
      ("one row, both", () => [stretched(u, one, one)], "upper_b_taken"),
      (
        "two rows, one each",
        () => [stretched(u, one, None), stretched(u, None, one)],
        "upper_b_taken",
      ),
      (
        "two entities, the first by its last",
        () => [stretched(u, one, None), stretched(l, None, one)],
        "upper_a_taken",
      ),
      (
        "two entities, the first by its first",
        () => [stretched(u, None, one), stretched(l, one, None)],
        "upper_b_taken",
      ),
      (
        "among themselves by one, with another by the other",
        () => {
          [
            stretched(u, Some(2L), None),
            stretched(u, Some(2L), None),
            stretched(u, None, one),
          ]
        },
        "upper_b_taken",
      ),
      (
        "one overlaps, and one is over before it begins",
        () => {
          [stretched(u, None, one), stretched(u, Some(3L), None, until=back)]
        },
        "upper_a_taken",
      ),
      (
        "one overlaps, and one of the other entity is over before it begins",
        () => {
          [stretched(u, None, one), stretched(l, Some(3L), None, until=back)]
        },
        "lower_a_taken",
      ),
      (
        "over before they begin, one each",
        () => {
          [
            stretched(u, Some(3L), None, until=back),
            stretched(u, None, Some(3L), until=back),
          ]
        },
        "upper_b_taken",
      ),
      (
        "over before they begin, of two entities",
        () => {
          [
            stretched(l, None, Some(3L), until=back),
            stretched(u, Some(3L), None, until=back),
          ]
        },
        "upper_a_taken",
      ),
      (
        "one overlaps, and one has a key that is taken",
        () => [stretched(u, None, one), stretched(l, None, None, number=1L)],
        "lower_number_taken",
      ),
      (
        "one row overlaps and has a key that is taken",
        () => [stretched(u, one, one, number=1L)],
        "upper_number_taken",
      ),
      (
        "one is over before it begins, and one has a key that is taken",
        () => {
          [
            stretched(u, None, Some(3L), until=back),
            stretched(l, None, None, number=1L),
          ]
        },
        "lower_number_taken",
      ),
      (
        "two keys, one each",
        () => {
          [
            stretched(u, None, None, tag=1L),
            stretched(u, None, None, number=1L),
          ]
        },
        "upper_number_taken",
      ),
      (
        "two keys of two entities",
        () => {
          [
            stretched(l, None, None, number=1L),
            stretched(u, None, None, tag=1L),
          ]
        },
        "upper_tag_taken",
      ),
      (
        "one key by each other, and one by what is there",
        () => {
          [
            stretched(u, None, None, tag=7L),
            stretched(u, None, None, tag=7L),
            stretched(u, None, None, number=1L),
          ]
        },
        "upper_number_taken",
      ),
      (
        "one key by what is there, and one by each other",
        () => {
          [
            stretched(u, None, None, number=7L),
            stretched(u, None, None, number=7L),
            stretched(u, None, None, tag=1L),
          ]
        },
        "upper_number_taken",
      ),
      (
        "two checks, one each",
        () => {
          [
            stretched(u, None, None, size=0L),
            stretched(u, None, None, size=100L),
          ]
        },
        "upper_too_wide",
      ),
      (
        "two checks of two entities",
        () => {
          [
            stretched(l, None, None, size=100L),
            stretched(u, None, None, size=0L),
          ]
        },
        "upper_too_narrow",
      ),
      (
        "one of each kind",
        () => {
          [
            stretched(u, None, one),
            stretched(u, None, Some(3L), until=back),
            stretched(u, None, None, number=1L),
            stretched(l, None, None, size=100L),
          ]
        },
        "lower_too_wide",
      ),
    ]
    for case in cases {
      let (what, rows, code) = case
      for round in 0..<10 {
        let rows = rows()
        if round % 2 == 1 {
          rows.rev_in_place()
        }
        assert_eq((what, round, take(rows)), (what, round, code))
      }
    }
    assert_eq((t.rows(upper).length(), t.rows(lower).length()), (1, 1))
  })
}

///|
async test "postgres: many at once, each in the way of others by either, and all of them are told so" {
  @bench.on_postgres("several_taken_rush", async fn(url) {
    let t = @trial.Trial::open(
      [lanes],
      store=@app.postgres(url),
      starts_at=start,
    )
    let by = t.door().system("the yard")
    let said : Map[String, Int32] = Map([])
    @async.with_task_group(fn(group) {
      for who in 0L..<12L {
        group.spawn_bg(async fn() {
          for round in 0L..<20L {
            // Of the others some name the same two the other way round.
            let (x, y) = (round * 2L, round * 2L + 1L)
            let (x, y) = if who % 2L == 0L { (x, y) } else { (y, x) }
            let number = Some(10000L + round * 100L + who * 2L)
            let next = number.map(n => n + 1L)
            let told = said_by(() => {
              ignore(
                t
                .app()
                .dispatch(take_lanes, by~, [
                  take_lanes.f.all.to([
                    stretched(true, Some(x), Some(y), number?),
                    stretched(who % 3L == 0L, Some(y), Some(x), number?=next),
                  ]),
                ]),
              )
            })
            said[told] = said.get(told).unwrap_or(0) + 1
          }
        })
      }
    })
    t.close()
    assert_eq(said.get("done").unwrap_or(0) >= 20, true)
    for what, _ in said {
      assert_true(
        what
        is ("done"
        | "upper_b_taken"
        | "upper_a_taken"
        | "lower_b_taken"
        | "lower_a_taken"),
        msg=what,
      )
    }
  })
}
