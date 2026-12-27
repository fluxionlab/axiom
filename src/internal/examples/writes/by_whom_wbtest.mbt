// Two rules that say which of them is first, and write the same: both are on record, whether or not a third
// has to wait for them.

///|
struct Sign {
  says : @m.Field[Sign, Int64, @m.Mutable]
  read : @m.Field[Sign, Int64, @m.Mutable]
}

///|
let sign_pen : @m.Pen[Sign] = @m.pen(@m.name("Sign"), c => {
  says: c.mutable("says", @m.int),
  read: c.mutable("read", @m.int),
})

///|
let sign : @m.Entity[Sign] = sign_pen.entity()

///|
struct PaintsNine {
  sign : @m.Field[PaintsNine, @m.Id[Sign], @m.Told]
}

///|
let paints_nine : @m.Interaction[PaintsNine, Unit, @m.System] = @m.interaction(
  "PaintsNine",
  who=@m.system,
  outcome=@m.done(),
  i => { sign: i.arg_id("sign_id", sign.name, @m.anyones()), },
)

///|
/// `third`: another reads what the two have written. `turned`: they are listed the other way round.
fn paints_nine_rules(
  i : PaintsNine,
  third~ : Bool,
  turned~ : Bool,
) -> Array[@m.Step[PaintsNine]] {
  let nine = (place : Int32) => {
    @m.at(sign, e => @m.by_id(e[i.sign]), (s, _) => {
      sign_pen.in_turn(
        place~,
        @m.always(sign_pen.apply(s.set(sign.f.says, @m.lit(9L)))),
      )
    })
  }
  let reads = @m.at(sign, e => @m.by_id(e[i.sign]), (s, _) => {
    sign_pen.in_turn(
      place=3,
      @m.always(sign_pen.apply(s.set(sign.f.read, s[sign.f.says]))),
    )
  })
  let two = if turned { [nine(2), nine(1)] } else { [nine(1), nine(2)] }
  if third {
    [..two, reads]
  } else {
    two
  }
}

///|
async test "of two that write the same in turn both are on record, whether or not a third waits for them" {
  for third in [false, true] {
    for turned in [false, true] {
      let modules = [
        @m.module_("signs", [sign.part(), paints_nine.part()], wires=w => {
          w.when_asked(paints_nine, (i, _) => {
            paints_nine_rules(i, third~, turned~)
          })
        }),
      ]
      on_new("by_whom_\{third}_\{turned}", modules, async fn(t) {
        // One that says so already nobody has changed.
        for was in [0L, 9L] {
          let one = t.seed(sign, [
            @trial.holds(sign.f.says, was),
            @trial.holds(sign.f.read, 0L),
          ])
          let cells = [paints_nine.f.sign.to(one)]
          ignore(
            t.app().dispatch(paints_nine, by=t.door().system("the desk"), cells),
          )
          let rows = t.under().env.driver.query(
            "SELECT \"by\" FROM \{@names.kernel_table(Change)} WHERE \"column\" = 'says' AND \"was\" = '0'",
            [],
          )
          guard rows.map(r => r.get_at(0)) is [Some(Text(by))] else {
            fail("one change: \{rows.length()}")
          }
          guard @text.parse_json(by) is Array(rules) else { fail(by) }
          assert_eq(rules.length(), 2, msg=by)
        }
        assert_eq(
          t.rows(sign).map(s => s[sign.f.read]),
          Array::make(2, if third { 9L } else { 0L }),
        )
      })
    }
  }
}
