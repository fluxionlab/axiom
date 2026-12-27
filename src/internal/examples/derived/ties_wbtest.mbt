// Two that stand at one place in a line. Which of them is the latest is told by their ids: always the same one, and
// neither the one that was made last nor the one whose rule came last. Whoever wants that, orders by a number that
// is counted.

///|
struct Queue {
  last : @m.Field[Queue, Int64?, @m.Derived]
  first : @m.Field[Queue, Int64?, @m.Derived]
  /// The same by the number that is counted.
  last_nr : @m.Field[Queue, Int64?, @m.Derived]
  first_nr : @m.Field[Queue, Int64?, @m.Derived]
}

///|
let queue_pen : @m.Pen[Queue] = @m.pen(@m.name("Queue"), c => {
  last: c.derived("last", @m.opt(@m.int)),
  first: c.derived("first", @m.opt(@m.int)),
  last_nr: c.derived("last_nr", @m.opt(@m.int)),
  first_nr: c.derived("first_nr", @m.opt(@m.int)),
})

///|
let queue : @m.Entity[Queue] = queue_pen.entity()

///|
struct Waiter {
  queue : @m.Field[Waiter, @m.Id[Queue], @m.Link]
  at : @m.Field[Waiter, Int64, @m.Fixed]
  body : @m.Field[Waiter, Int64, @m.Fixed]
  nr : @m.Field[Waiter, Int64, @m.Stamped]?
}

///|
/// `counted`: each is given a number. Where one dispatch makes several, that takes an order.
fn waiter_of(counted : Bool) -> @m.Pen[Waiter] {
  @m.pen(@m.name("Waiter"), c => {
    let queue = c.refers("queue_id", queue.name)
    {
      queue,
      at: c.col("at", @m.int),
      body: c.col("body", @m.int),
      nr: if counted {
        Some(c.sequence("nr", within=[queue.col()]))
      } else {
        None
      },
    }
  })
}

///|
struct Joins {
  queue : @m.Field[Joins, @m.Id[Queue], @m.Told]
  at : @m.Field[Joins, Int64, @m.Told]
}

///|
/// Two rules, each of which makes one, both at the same place. `said`: which of them comes first.
fn joins_of(waiter_pen : @m.Pen[Waiter], said : Bool) -> Ruled[Joins] {
  let waiter = waiter_pen.entity()
  let one = (i : Joins, body : Int64) => {
    @m.at(queue, e => @m.by_id(e[i.queue]), (q, e) => {
      // The second one is written first.
      let place = if !said {
        None
      } else if body == 1L {
        Some(0)
      } else {
        Some(1)
      }
      at_place(
        waiter_pen,
        place,
        @m.always(
          waiter_pen.births(_ => {
            [
              waiter.f.queue.from(q.id()),
              waiter.f.at.from(e[i.at]),
              waiter.f.body.from(@m.lit(body)),
            ]
          }),
        ),
      )
    })
  }
  let asked : @m.Interaction[Joins, Unit, @m.System] = @m.interaction(
    "Joins",
    who=@m.system,
    outcome=@m.done(),
    i => {
      queue: i.arg_id("queue_id", queue.name, @m.anyones()),
      at: i.arg("at", @m.int),
    },
  )
  { asked, does: i => [one(i, 2L), one(i, 1L)], }
}

///|
struct JoinsBoth {
  queue : @m.Field[JoinsBoth, @m.Id[Queue], @m.Told]
  at : @m.Field[JoinsBoth, Int64, @m.Told]
  waiters : @m.Appends[JoinsBoth, Waiter]
}

///|
/// One decision that makes both.
fn both_of(
  waiter_pen : @m.Pen[Waiter],
) -> @m.Interaction[JoinsBoth, Unit, @m.System] {
  let waiter = waiter_pen.entity()
  @m.interaction(
    "JoinsBoth",
    who=@m.system,
    outcome=@m.done(),
    i => {
      queue: i.arg_id("queue_id", queue.name, @m.anyones()),
      at: i.arg("at", @m.int),
      waiters: i.appends(waiter),
    },
    decide=(_, args, i) => {
      [1L, 2L].map(body => {
        waiter_pen.row(i.waiters, [
          waiter.f.queue.to(args[i.queue]),
          waiter.f.at.to(args[i.at]),
          waiter.f.body.to(body),
        ])
      })
    },
  )
}

///|
fn queues(
  waiter : @m.Entity[Waiter],
  joins : Ruled[Joins],
  joins_both : @m.Interaction[JoinsBoth, Unit, @m.System],
) -> @m.Module {
  @m.module_(
    "queues",
    [queue.part(), waiter.part(), joins.asked.part(), joins_both.part()],
    wires=w => {
      joins.wired(w)
      let f = waiter.f
      let by = f.queue
      let value = (x : @m.Raw[Waiter, @m.Plain]) => x[f.body]
      let at = (x : @m.Raw[Waiter, @m.Plain]) => x[f.at]
      let nr = (x : @m.Raw[Waiter, @m.Plain]) => {
        match f.nr {
          Some(nr) => x[nr]
          None => x[f.at]
        }
      }
      w.compute(queue.f.last, @m.latest(waiter, by~, value~, order=at))
      w.compute(queue.f.first, @m.earliest(waiter, by~, value~, order=at))
      w.compute(queue.f.last_nr, @m.latest(waiter, by~, value~, order=nr))
      w.compute(queue.f.first_nr, @m.earliest(waiter, by~, value~, order=nr))
    },
  )
}

///|
async test "two that come to one place in one dispatch are told apart by their ids, whichever was made first" {
  for said in [false, true] {
    let waiter_pen = waiter_of(said)
    let waiter = waiter_pen.entity()
    let joins = joins_of(waiter_pen, said)
    let joins_both = both_of(waiter_pen)
    on_each("derived_ties", [queues(waiter, joins, joins_both)], async fn(t) {
      let system = t.door().system("the door")
      // How often the greater id was that of the one made last.
      let mut agree = 0
      let mut all = 0
      for both in [false, true] {
        for _ in 0..<12 {
          let one = t.seed(queue, [])
          // The second time they come before the two that are there, and are the earliest.
          for at in [5L, 3L] {
            if both {
              ignore(
                t
                .app()
                .dispatch(joins_both, by=system, [
                  joins_both.f.queue.to(one),
                  joins_both.f.at.to(at),
                ]),
              )
            } else {
              ignore(
                t
                .app()
                .dispatch(joins.asked, by=system, [
                  joins.asked.f.queue.to(one),
                  joins.asked.f.at.to(at),
                ]),
              )
            }
            let mine = t.rows(waiter).filter(r => r[waiter.f.queue] == one)
            let end = (last : Bool, place : (@m.Row[Waiter]) -> Int64 raise) => {
              let mut best = mine[0]
              for r in mine {
                let c = place(r).compare(place(best))
                let c = if c == 0 {
                  r.id().text(cap).compare(best.id().text(cap))
                } else {
                  c
                }
                if (if last { c > 0 } else { c < 0 }) {
                  best = r
                }
              }
              best[waiter.f.body]
            }
            let is_ = t.row(queue, one).unwrap()
            let last = end(true, r => r[waiter.f.at])
            assert_eq(is_[queue.f.last], Some(last))
            assert_eq(is_[queue.f.first], Some(end(false, r => r[waiter.f.at])))
            if waiter.f.nr is Some(nr) {
              assert_eq(is_[queue.f.last_nr], Some(end(true, r => r[nr])))
              assert_eq(is_[queue.f.first_nr], Some(end(false, r => r[nr])))
              // The rule that comes second makes the one that is counted last.
              assert_eq(is_[queue.f.last_nr], Some(2L))
            }
            if last == 2L {
              agree += 1
            }
            all += 1
          }
        }
      }
      // Were it always the one or always the other, it would not have been the ids that told.
      assert_true(agree > 0 && agree < all, msg="\{agree} of \{all}")
    })
  }
}

///|
test "it is listed where two may stand at one place, and not where they are counted" {
  let pen = waiter_of(true)
  let told = @app.listing([
    queues(pen.entity(), joins_of(pen, true), both_of(pen)),
  ])
  let line = (column : String) => {
    "Queue.\{column}: nothing says that no two Waiter of one Queue stand at the same place; of two that do, the one with the greater id is the later, which says nothing of which was there first: if that matters, order them by a sequence within queue_id"
  }
  assert_eq(
    told
    .split("== several may stand at one place in a line\n")
    .map(s => s.to_owned())
    .to_array()[1:].to_owned(),
    ["\{line("last")}\n\{line("first")}\n"],
  )
}
