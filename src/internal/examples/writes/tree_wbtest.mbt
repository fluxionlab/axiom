// What can come of a dispatch: which arms can be done, and which rows are the same.

///|
priv enum Light {
  Off
  On
  Out
}

///|
impl @m.Choice for Light with fn text(self) {
  match self {
    Off => "off"
    On => "on"
    Out => "out"
  }
}

///|
impl @m.State for Light with fn next(self) {
  match self {
    Off => [On, Out]
    On => [Off, Out]
    Out => []
  }
}

///|
priv struct Lamp {
  times : @m.Field[Lamp, Int64, @m.Mutable]
  light : @m.Field[Lamp, Light, @m.Staged]
}

///|
let lamp_pen : @m.Pen[Lamp] = @m.pen(@m.name("Lamp"), c => {
  times: c.mutable("times", @m.int),
  light: c.state("light", all=[Off, On, Out], born=[Off, On]),
})

///|
let lamp : @m.Entity[Lamp] = lamp_pen.entity()

///|
priv struct Turn {
  lamp : @m.Field[Turn, @m.Id[Lamp], @m.Found]
}

///|
/// Turns it on, and does this.
fn turning(
  wires : (@m.Wiring) -> Unit,
  more~ : (Turn) -> Array[@m.Step[Turn]] = _ => [],
) -> Array[@m.Module] {
  let turn : @m.Interaction[Turn, Unit, @m.System] = @m.interaction(
    "Turn",
    who=@m.system,
    outcome=@m.done(),
    i => { lamp: i.arg_row("lamp_id", lamp.name, missing=gone), },
  )
  [
    @m.module_("lamps", [lamp.part(), turn.part()], wires=w => {
      w.when_asked(turn, (i, _) => {
        [
          @m.at(lamp, e => @m.by_id(e[i.lamp]), (l, _) => {
            lamp_pen.in_turn(@m.always(lamp_pen.apply(moving(l, [Off], On))))
          }),
          ..more(i),
        ]
      })
      wires(w)
    }),
  ]
}

///|
fn[V] moving(
  l : @m.Host[Lamp, V],
  from : Array[Light],
  to : Light,
) -> @m.Effect[Lamp, V] {
  l.moves(lamp.f.light, from~, to~, or_refuse=not_now)
}

///|
/// Its own row once more, where it is in this state. `place`: which it is among all that meet, where that is
/// said.
fn if_it_is(
  at : Light,
  then : (@m.Host[Lamp, Lamp]) -> @m.Effect[Lamp, Lamp],
  place? : Int32,
) -> @m.Step[Lamp] {
  @m.at(lamp, _ => @m.own_row(), (l, _) => {
    let cases = @m.when(l[lamp.f.light].among([at]), lamp_pen.apply(then(l))).otherwise(
      @m.skip(),
    )
    match place {
      Some(place) => lamp_pen.in_turn(cases, place~)
      None => cases
    }
  })
}

///|
fn counting(l : @m.Host[Lamp, Lamp]) -> @m.Effect[Lamp, Lamp] {
  l.set(lamp.f.times, @m.lit(1))
}

///|
/// The nodes of the one interaction, and what is told of its tree besides.
fn grown(modules : Array[@m.Module]) -> String {
  let program = @check.program(plans(modules))
  let (wrong, never) = astray(program)
  assert_eq(wrong, []) catch {
    e => return "\{e}"
  }
  let out = program.roots[0].nodes.mapi((i, n) => {
    let by = n.from.map_or("", f => {
      " <- \{f.node} \{f.rule} \{f.branch |> @debug.to_string} \{f.effect}"
    })
    "\{i} \{n.entity} \{n.happens |> @debug.to_string}\{by}"
  })
  out.append(never.map(n => "never: \{n}"))
  for tree in @locks.trees(program) {
    out.append(tree.endless.map(way => "endless: \{way.join(" > ")}"))
    if tree.too_many {
      out.push("too many")
    }
  }
  out.join("\n")
}

///|
test "an arm that asks for a state it cannot be in is never done" {
  inspect(
    grown(
      turning(w => {
        w.on(lamp.f.light.enters(On), [
          if_it_is(Out, counting),
          if_it_is(On, counting),
        ])
      }),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["times"]) <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
      #|never: Asked("Turn") 2: lamps: Lamp.light enters on#1 Arm(0)
    ),
  )
}

///|
test "what is done first may have moved it" {
  inspect(
    grown(
      turning(w => {
        w.on(lamp.f.light.enters(On), [
          if_it_is(On, l => moving(l, [On], Out), place=0),
          if_it_is(Out, counting, place=1),
        ])
      }),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["light"]) <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
      #|4 Lamp Enters(column="light", state="out") <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
      #|5 Lamp Changed(["times"]) <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
    ),
  )
}

///|
test "which of the two is first is not said, so either may be" {
  inspect(
    grown(
      turning(w => {
        w.on(lamp.f.light.enters(On), [
          if_it_is(Out, counting),
          if_it_is(On, l => moving(l, [On], Out)),
        ])
      }),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["light"]) <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
      #|4 Lamp Enters(column="light", state="out") <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
      #|5 Lamp Changed(["times"]) <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
    ),
  )
}

///|
test "what is done after it cannot have moved it" {
  inspect(
    grown(
      turning(w => {
        w.on(lamp.f.light.enters(On), [
          if_it_is(Out, counting, place=0),
          if_it_is(On, l => moving(l, [On], Out), place=1),
        ])
      }),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["light"]) <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
      #|4 Lamp Enters(column="light", state="out") <- 2 lamps: Lamp.light enters on#2 Arm(0) 0
      #|never: Asked("Turn") 2: lamps: Lamp.light enters on#1 Arm(0)
    ),
  )
}

///|
test "a rule that comes back to itself is gone through once" {
  inspect(
    grown(
      turning(w => {
        w.on(lamp.f.light.enters(On), [if_it_is(On, l => moving(l, [On], Off))])
        w.on(lamp.f.light.enters(Off), [
          if_it_is(Off, l => moving(l, [Off], On)),
        ])
      }),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["light"]) <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
      #|4 Lamp Enters(column="light", state="off") <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
      #|5 Lamp Changed(["light"]) <- 4 lamps: Lamp.light enters off#1 Arm(0) 0
      #|6 Lamp Enters(column="light", state="on") <- 4 lamps: Lamp.light enters off#1 Arm(0) 0
      #|never: Asked("Turn") 6: lamps: Lamp.light enters on#1 Arm(0)
      #|endless: Turn#1 > lamps: Lamp.light enters on#1 > lamps: Lamp.light enters off#1 > lamps: Lamp.light enters on#1
    ),
  )
}

///|
test "two rows one rule gives birth to are two, and so is the row it moves" {
  let new_one = () => {
    lamp_pen.born(_ => [lamp.f.times.from(@m.lit(0)), lamp.f.light.born(On)])
  }
  inspect(
    grown(
      turning(
        w => {
          w.on(lamp.f.light.enters(On), [
            if_it_is(On, counting),
            if_it_is(Out, counting),
          ])
        },
        more=i => {
          [
            @m.at(lamp, e => @m.by_id(e[i.lamp]), (l, _) => {
              lamp_pen.in_turn(
                place=1,
                @m.always(
                  lamp_pen.apply(moving(l, [On], Out), more=[
                    new_one(),
                    new_one(),
                  ]),
                ),
              )
            }),
          ]
        },
      ),
    ),
    content=(
      #|0 Turn Asked
      #|1 Lamp Changed(["light"]) <- 0 Turn#1 Arm(0) 0
      #|2 Lamp Enters(column="light", state="on") <- 0 Turn#1 Arm(0) 0
      #|3 Lamp Changed(["times"]) <- 2 lamps: Lamp.light enters on#1 Arm(0) 0
      #|4 Lamp Changed(["light"]) <- 0 Turn#2 Arm(0) 0
      #|5 Lamp Enters(column="light", state="out") <- 0 Turn#2 Arm(0) 0
      #|6 Lamp Born <- 0 Turn#2 Arm(0) 1
      #|7 Lamp Enters(column="light", state="on") <- 0 Turn#2 Arm(0) 1
      #|8 Lamp Changed(["times"]) <- 7 lamps: Lamp.light enters on#1 Arm(0) 0
      #|9 Lamp Born <- 0 Turn#2 Arm(0) 2
      #|10 Lamp Enters(column="light", state="on") <- 0 Turn#2 Arm(0) 2
      #|11 Lamp Changed(["times"]) <- 10 lamps: Lamp.light enters on#1 Arm(0) 0
      #|never: Asked("Turn") 2: lamps: Lamp.light enters on#2 Arm(0)
      #|never: Asked("Turn") 7: lamps: Lamp.light enters on#2 Arm(0)
      #|never: Asked("Turn") 10: lamps: Lamp.light enters on#2 Arm(0)
    ),
  )
}
