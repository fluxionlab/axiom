// Two rules may do one and the same thing, and then nobody has to say who is first. Here are pairs that only look so:
// they look for different numbers, or it is only this time that the number looked for is the one that is given, or
// one of them reads what is written along with what both write.

///|
struct Carton {
  sum : @m.Field[Carton, Int64, @m.Derived]
}

///|
let carton_pen : @m.Pen[Carton] = @m.pen(@m.name("Carton"), c => {
  sum: c.derived("sum", @m.int),
})

///|
let carton : @m.Entity[Carton] = carton_pen.entity()

///|
struct Chit {
  carton : @m.Field[Chit, @m.Id[Carton], @m.Link]
  k : @m.Field[Chit, Int64, @m.Fixed]
  n : @m.Field[Chit, Int64, @m.Mutable]
}

///|
let chit_pen : @m.Pen[Chit] = @m.pen(
  @m.name("Chit"),
  c => {
    carton: c.refers("carton_id", carton.name),
    k: c.col("k", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.carton.col(), c.k.col()], or_refuse=no)],
)

///|
let chit : @m.Entity[Chit] = chit_pen.entity()

///|
struct Stub {
  n : @m.Field[Stub, Int64, @m.Mutable]
  code : @m.Field[Stub, @m.Personal[String], @m.Mutable]
  first_code : @m.Field[Stub, @m.Personal[String], @m.Fixed]
  code_end : @m.Field[Stub, @m.Personal[String], @m.Derived]
}

///|
let stub_pen : @m.Pen[Stub] = @m.pen(@m.name("Stub"), c => {
  let text = @m.personal(@m.text(least=0, most=20))
  let code = c.held_by_itself(c.mutable("code", text))
  {
    n: c.mutable("n", @m.int),
    code,
    first_code: c.held_by_itself(c.col("first_code", text)),
    code_end: c.tail("code_end", of=code, keep=2),
  }
})

///|
let stub : @m.Entity[Stub] = stub_pen.entity()

///|
struct Sort_chits {
  carton : @m.Field[Sort_chits, @m.Id[Carton], @m.Found]
  stub : @m.Field[Sort_chits, @m.Id[Stub], @m.Found]
  told : @m.Field[Sort_chits, Int64, @m.Told]
}

///|
/// There are chits 5 and 7 with one and two in `n`, and a stub with none. The payload names the stub and tells a
/// number.
async fn chits_come_to(
  store : @app.Store,
  rules : (Sort_chits) -> Array[@m.Step[Sort_chits]],
  told : Int64,
) -> String {
  let sort : @m.Interaction[Sort_chits, Unit, @m.System] = @m.interaction(
    "SortChits",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let why = "for this example"
      {
        carton: i.arg_row("carton", carton.name, missing=no, on_its_own=why),
        stub: i.arg_row("stub", stub.name, missing=no, on_its_own=why),
        told: i.arg("told", @m.int),
      }
    },
  )
  let m = @m.module_(
    "chits",
    [carton.part(), chit.part(), stub.part(), sort.part()],
    wires=w => {
      w.when_asked(sort, (i, _) => rules(i))
      w.compute(carton.f.sum, @m.sum(chit, by=chit.f.carton, value=chit.f.n))
    },
  )
  let trial = opened([m], store)
  let f = chit.f
  let at = trial.seed(carton, [])
  let seeds = async fn(k : Int64, n : Int64) {
    trial.seed(chit, [
      @trial.holds(f.carton, at),
      @trial.holds(f.k, k),
      @trial.holds(f.n, n),
    ])
  }
  ignore(seeds(5L, 1L))
  ignore(seeds(7L, 2L))
  let one = trial.seed(stub, [
    @trial.holds(stub.f.n, 0L),
    @trial.holds(stub.f.code, @m.Personal::of("a11")),
    @trial.holds(stub.f.first_code, @m.Personal::of("a22")),
  ])
  let got = outcome(
    trial,
    () => {
      ignore(
        trial
        .app()
        .dispatch(sort, by=trial.door().system("c"), [
          sort.f.carton.to(at),
          sort.f.stub.to(one),
          sort.f.told.to(told),
        ]),
      )
    },
    () => {
      found(
        trial,
        "SELECT \"k\", \"n\" FROM \{@names.table("Chit")} ORDER BY 1",
      )
    },
  )
  let late = held_late(trial)
  trial.close()
  "\{got}\{late}"
}

///|
/// Looks for the chit with one number, and makes one with another where there is none.
fn looks_for(
  i : Sort_chits,
  number : (@m.Event[Chit, Sort_chits]) -> @m.Expr[Chit, Sort_chits, Int64],
  makes : Int64,
  then : (@m.Host[Chit, Sort_chits]) -> @m.Then[Chit, Sort_chits],
) -> @m.Step[Sort_chits] {
  let f = chit.f
  @m.at(
    chit,
    e => {
      @m.by_key(
        [f.carton.matches(e[i.carton]), f.k.matches(number(e))],
        missing=chit_pen.births(_ => {
          [
            f.carton.from(e[i.carton]),
            f.k.from(@m.lit(makes)),
            f.n.from(@m.lit(0L)),
          ]
        }),
      )
    },
    (x, _) => @m.always(then(x)),
  )
}

///|
async test "two that do the same to the rows with different numbers are two" {
  let with_sum = (i : Sort_chits, k : Int64) => {
    looks_for(i, _ => @m.lit(k), k, x => {
      chit_pen.apply(x.set(chit.f.n, x[chit.f.carton.then(carton.f.sum)]))
    })
  }
  // Each is given the sum of the carton: the second is given more than the first.
  on_both("chits 5 and 7", "needs an order", store => {
    chits_come_to(store, i => [with_sum(i, 5L), with_sum(i, 7L)], 0L)
  })
  // The same chit twice is one thing: 1 + 2, and then 3 + 2, whichever of them is first.
  on_both("chit 5 twice", "5 5, 7 2", store => {
    chits_come_to(store, i => [with_sum(i, 5L), with_sum(i, 5L)], 0L)
  })
}

///|
async test "that the number looked for is the one that is given this time makes no one thing of two" {
  let rules = (i : Sort_chits) => {
    let one = looks_for(i, e => e[i.told], 8L, x => {
      chit_pen.apply(x.set(chit.f.n, @m.lit(9L)))
    })
    [one, one]
  }
  // Chit 7 is there, and both write the same into it.
  on_both("looks for 7", at_the_start("5 1, 7 9"), store => {
    chits_come_to(store, rules, 7L)
  })
  // There is no chit 6, and both would make a chit 8.
  on_both("looks for 6", at_the_start("refused"), store => {
    chits_come_to(store, rules, 6L)
  })
  // There is none, and the chit that one makes is the very one the other looks for. That is so by what was told.
  on_both("looks for 8", "needs an order", store => {
    chits_come_to(store, rules, 8L)
  })
}

///|
async test "what is kept of a text is written with it" {
  let f = stub.f
  let rule = (i : Sort_chits, reads : Bool) => {
    @m.at(stub, e => @m.by_id(e[i.stub]), (x, _) => {
      let renews = x.set(f.code, x[f.first_code])
      if reads {
        @m.when(
          x[f.code_end].unless_erased(
            s => s.equals(@m.lit("22")),
            if_erased=false,
          ),
          stub_pen.apply(renews, more=[x.set(f.n, @m.lit(9L))]),
        ).otherwise(stub_pen.apply(renews))
      } else {
        @m.always(stub_pen.apply(renews))
      }
    })
  }
  // Both write the same text, and that alone is no reason to say who is first.
  on_both("neither reads its end", "5 1, 7 2", store => {
    chits_come_to(store, i => [rule(i, false), rule(i, false)], 0L)
  })
  on_both("one reads its end", "needs an order", store => {
    chits_come_to(store, i => [rule(i, true), rule(i, false)], 0L)
  })
}
