///|
enum PassState {
  Unused
  Used
  Locked
}

///|
impl @m.Choice for PassState with fn text(self) {
  match self {
    Unused => "unused"
    Used => "used"
    Locked => "locked"
  }
}

///|
impl @m.State for PassState with fn next(self) {
  match self {
    Unused => [Used, Locked]
    Used | Locked => []
  }
}

///|
enum Verdict {
  Accepted
  WrongCode
}

///|
impl @m.Choice for Verdict with fn text(self) {
  match self {
    Accepted => "accepted"
    WrongCode => "wrong_code"
  }
}

///|
impl @m.State for Verdict with fn next(_self) {
  []
}

///|
struct Pass {
  booking : @m.Field[Pass, @m.Id[Booking], @m.Link]
  code_hash : @m.Field[Pass, @m.Secret[String], @m.Fixed]
  wrong : @m.Field[Pass, Int64, @m.Kept]
  state : @m.Field[Pass, PassState, @m.Staged]
}

///|
let pass_pen : @m.Pen[Pass] = @m.pen(@m.name("Pass"), c => {
  booking: c.refers("booking_id", booking.name),
  code_hash: c.col("code_hash", @m.secret(public_(@m.text(least=1, most=200)))),
  wrong: c.kept("wrong", @m.int, starts=0),
  state: c.state("state", all=[Unused, Used, Locked], born=[Unused]),
})

///|
let pass : @m.Entity[Pass] = pass_pen.entity()

///|
struct CheckIn {
  pass : @m.Field[CheckIn, @m.Id[Pass], @m.Link]
  verdict : @m.Field[CheckIn, Verdict, @m.Staged]
}

///|
let check_in_pen : @m.Pen[CheckIn] = @m.pen(@m.name("CheckIn"), c => {
  pass: c.refers("pass_id", pass.name),
  verdict: c.state("verdict", all=[Accepted, WrongCode], born=[
    Accepted,
    WrongCode,
  ]),
})

///|
let check_in : @m.Entity[CheckIn] = check_in_pen.entity()

///|
let no_pass : @m.Refusal = @m.refusal("pass_not_found", status=404)

///|
let pass_spent : @m.Refusal = @m.refusal("pass_spent", status=409)

///|
let no_booking : @m.Refusal = @m.refusal("booking_not_found", status=404)

///|
fn digest(code : @m.Secret[String]) -> @m.Secret[String] {
  @m.Secret::of("#" + code.expose())
}

///|
struct IssuePass {
  booking : @m.Field[IssuePass, @m.Id[Booking], @m.Told]
  code : @m.Field[IssuePass, @m.Secret[String], @m.Told]
  passes : @m.Appends[IssuePass, Pass]
}

///|
let issue_pass : @m.Interaction[IssuePass, Unit, @m.System] = @m.interaction(
  "IssuePass",
  who=@m.system,
  outcome=@m.done(),
  i => {
    booking: i.arg_id("booking_id", booking.name, @m.anyones()),
    code: i.arg("code", @m.secret(@m.text(least=1, most=200))),
    passes: i.appends(pass),
  },
  decide=(_, args, i) => {
    [
      pass_pen.row(i.passes, [
        pass.f.booking.to(args[i.booking]),
        pass.f.code_hash.to(digest(args[i.code])),
        pass.f.state.born(Unused),
      ]),
    ]
  },
)

///|
struct ShowPass {
  pass : @m.Field[ShowPass, @m.Id[Pass], @m.Told]
  code : @m.Field[ShowPass, @m.Secret[String], @m.Told]
}

///|
let show_pass : @m.Interaction[ShowPass, Verdict, @m.Anyone] = @m.interaction(
  "ShowPass",
  who=@m.anyone,
  outcome=check_in.outcome(c => c.verdict),
  i => {
    pass: i.arg_id("pass_id", pass.name, @m.anyones()),
    code: i.arg("code", @m.secret(@m.text(least=1, most=200))),
  },
)

///|
fn show_pass_rules(
  i : ShowPass,
  _ : @m.Me[ShowPass, @m.Anyone],
) -> Array[@m.Step[ShowPass]] {
  [
    @m.at(pass, e => @m.by_id(e[i.pass], missing=@m.refuse(no_pass)), (p, _) => {
      let { code_hash, wrong, state, .. } = pass.f
      let one_more = p[wrong] + @m.lit(1)
      let tried = (v : Verdict) => {
        check_in_pen.born(_ => {
          [check_in.f.pass.from(p.id()), check_in.f.verdict.born(v)]
        })
      }
      let spend = (to : PassState) => {
        p.moves(state, from=[Unused], to~, or_refuse=pass_spent)
      }
      @m.when(p[state].among([Unused]).negate(), @m.refuse(pass_spent))
      .when_judged(
        "digest_matches",
        code_hash,
        i.code,
        (hash, code) => digest(code).expose() == hash.expose(),
        pass_pen.apply(tried(Accepted), more=[spend(Used)]),
      )
      .when(
        one_more.less(@m.lit(5)),
        pass_pen.apply(tried(WrongCode), more=[p.set(wrong, one_more)]),
      )
      .otherwise(
        pass_pen.apply(tried(WrongCode), more=[
          spend(Locked),
          p.set(wrong, one_more),
        ]),
      )
    }),
  ]
}

///|
let check_ins : @m.Module = @m.module_(
  "check_ins",
  [pass.part(), check_in.part(), issue_pass.part(), show_pass.part()],
  wires=w => w.when_asked(show_pass, show_pass_rules),
)
