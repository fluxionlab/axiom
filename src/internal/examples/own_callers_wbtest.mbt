///|
priv struct Desk {
  level : @m.Field[Desk, Int64, @m.Mutable]
  most : @m.Field[Desk, Int64?, @m.Mutable]
  score : @m.Field[Desk, @m.Decimal, @m.Mutable]
  until : @m.Field[Desk, @m.Time, @m.Mutable]
  open : @m.Field[Desk, Bool, @m.Mutable]
}

///|
fn desk_of(columns : (@m.Columns[Desk]) -> Desk) -> @m.Entity[Desk] {
  @m.pen(@m.name("Desk"), columns).entity()
}

///|
let desk_row : @m.Entity[Desk] = desk_of(c => {
  level: c.mutable("level", @m.int),
  most: c.mutable("most", @m.opt(@m.int)),
  score: c.mutable("score", @m.decimal(6, 2)),
  until: c.mutable("until", @m.time),
  open: c.mutable("open", @m.bool),
})

///|
/// One kind of caller, on `Desk`, who counts under these conditions.
fn sitting(
  live : (@m.Me[@m.Plain, Desk]) -> Array[@m.Expr[@m.Plain, @m.Plain, Bool]],
) -> Array[@m.Module] {
  let who = @m.callers("sitting", of=desk_row, live=me => {
    live(me).map(cond => (cond, nope))
  })
  let sit : @m.Interaction[Unit, Unit, Desk] = @m.interaction(
    "Sit",
    who~,
    _ => (),
    outcome=@m.done(),
  )
  [@m.module_("own", [desk_row.part(), sit.part()])]
}

///|
let appealing : @m.Who[User] = person.even_if_not_live(
  [suspended],
  why="he may appeal",
)

///|
fn asked_of_person(at : String) -> String {
  "C35 \{at}: is_live is asked of person with even_if_not_live, which is for where he comes himself and changes nothing here: ask it of person without that. If one who no longer counts will do here as well, write that in the condition"
}

///|
priv struct Mates {
  id : @m.Field[Mates, @m.Id[Membership], @m.Shown]
}

///|
priv struct Leave {
  as_ : @m.Field[Leave, @m.Id[Membership], @m.Told]
}

///|
priv struct Chit {
  due : @m.Field[Chit, @m.Time?, @m.Mutable]
}

///|
/// A `Chit` is made by a rule when `who` has called, and by another once an earlier one is due. `stamp`: how
/// it says who that was.
fn[U] chits(
  who : @m.Who[U],
  stamp : (@m.Columns[Chit]) -> Unit,
) -> Array[@m.Module] {
  let chit_pen : @m.Pen[Chit] = @m.pen(@m.name("Chit"), c => {
    stamp(c)
    { due: c.mutable("due", @m.opt(@m.time)), }
  })
  let chit : @m.Entity[Chit] = chit_pen.entity()
  let call : @m.Interaction[Makes, Unit, U] = @m.interaction(
    "Call",
    who~,
    asks => { rows: asks.appends(count_row), },
    outcome=@m.done(),
    decide=(_, _, _) => [],
  )
  let again = @m.timer("Again", of=chit, at=c => c.due, while_=_ => @m.lit(true))
  [
    @m.module_(
      "own",
      [count_row.part(), chit.part(), call.part(), again.part()],
      wires=w => {
        w.on(count_row.born(), [
          @m.at(count_row, _ => @m.own_row(), (_, _) => {
            @m.always(chit_pen.births(_ => [chit.f.due.to(None)]))
          }),
        ])
        w.on(again.due(), [
          @m.at(chit, _ => @m.own_row(), (_, _) => {
            @m.always(chit_pen.births(_ => [chit.f.due.to(None)]))
          }),
        ])
      },
    ),
  ]
}

///|
test "a row that a rule makes is stamped only where one of that kind calls" {
  let of = (modules : Array[@m.Module]) => {
    @app.check_all([bookings, desk, ..modules])
    .filter(f => f.check == "C15")
    .map(f => f.what)
  }
  let nobody = "stamps the caller as User, and own: Again due#1 makes such a row: it is done too where nobody calls. Use may_caller, or make it only where a User calls"
  let always = (c : @m.Columns[Chit]) => ignore(c.caller("by_id", user.name))
  // By a person, and by somebody who acts for one.
  @debug.assert_eq(of(chits(person, always)), [nobody])
  @debug.assert_eq(of(chits(teammate, always)), [nobody])
  @debug.assert_eq(of(chits(staff, always)), [
    "stamps the caller as User, and own: Count born#1 makes such a row: Call, which leads to it, is not only for User. Use may_caller, or make it only where a User calls",
    nobody,
  ])
  @debug.assert_eq(
    of(chits(@m.anyone, c => ignore(c.may_caller("by_id", user.name)))),
    [],
  )
}

///|
/// A claim of this type, asked of a person.
fn[T] claiming(ty : @m.Type[T]) -> Array[@m.Module] {
  let claim = @m.claim("shown", ty)
  let who = person.only(
    "showing",
    me => me.claim(claim).is_none().negate(),
    or_refuse=nope,
  )
  let show : @m.Interaction[Unit, Unit, User] = @m.interaction(
    "Show",
    who~,
    _ => (),
    outcome=@m.done(),
  )
  [@m.module_("own", [show.part()])]
}

///|
fn always_holds(
  id : String,
  about : String,
  live : (@m.Me[@m.Plain, Desk]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
) -> Example {
  {
    id,
    about,
    modules: sitting(me => [live(me)]),
    refused: [
      "C35 sitting: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  }
}

///|
/// This kind of caller, used by one interaction.
fn[U] used_by(who : @m.Who[U], parts : Array[@m.Part]) -> Array[@m.Module] {
  let act : @m.Interaction[Unit, Unit, U] = @m.interaction(
    "Act",
    who~,
    _ => (),
    outcome=@m.done(),
  )
  [@m.module_("own", [..parts, act.part()])]
}

///|
priv struct Place {
  n : @m.Field[Place, Int64, @m.Fixed]
  first : @m.Field[Place, @m.Id[User], @m.Link]
  second : @m.Field[Place, @m.Id[User], @m.Link]
}

///|
let place_pen : @m.Pen[Place] = @m.pen(@m.name("Place"), c => {
  n: c.col("n", @m.int),
  first: c.refers("first_id", user.name),
  second: c.refers("second_id", user.name),
})

///|
let place : @m.Entity[Place] = place_pen.entity()

///|
priv struct Firm {
  n : @m.Field[Firm, Int64, @m.Fixed]
}

///|
let firm_pen : @m.Pen[Firm] = @m.pen(@m.name("Firm"), c => {
  n: c.col("n", @m.int),
})

///|
let firm : @m.Entity[Firm] = firm_pen.entity()

///|
priv struct Guest {
  phone : @m.Field[Guest, @m.Personal[String], @m.Fixed]
  life : @m.Field[Guest, Life, @m.Staged]
}

///|
let guest_row_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  phone: c.held_by_itself(
    c.col("phone", @m.personal(@m.text(least=0, most=20))),
  ),
  life: c.erases(c.state("life", all=[On, Off], born=[On]), on=[Off]),
})

///|
let guest_row : @m.Entity[Guest] = guest_row_pen.entity()

///|
fn counter() -> @m.Who[Place] {
  @m.callers("counter", of=place)
}

///|
fn clerk(
  through~ : @m.Field[Place, @m.Id[User], @m.Link] = place.f.first,
  as_~ : @m.Who[User] = person,
) -> @m.Who[Place] {
  @m.acting("clerk", of=place, through~, as_~, live=_ => [])
}

///|
fn[A, B] under_one_name(
  differ : String,
  a : @m.Who[A],
  b : @m.Who[B],
) -> Example {
  let name = match differ {
    "kind" => "anyone"
    "through" | "below_only" | "below_waives" => "clerk"
    _ => "counter"
  }
  let one : @m.Interaction[Unit, Unit, A] = @m.interaction(
    "One",
    who=a,
    _ => (),
    outcome=@m.done(),
  )
  let two : @m.Interaction[Unit, Unit, B] = @m.interaction(
    "Two",
    who=b,
    _ => (),
    outcome=@m.done(),
  )
  {
    id: "same_name_\{differ}",
    about: "two kinds of caller that differ in this alone",
    modules: [
      @m.module_("own", [place.part(), firm.part(), one.part(), two.part()]),
    ],
    refused: ["C2 \{name}: two kinds of caller have this name: rename one"],
    listed: [],
  }
}

///|
priv struct Tally[K] {
  n : @m.Field[Tally[K], Int64, K]
}

///|
/// A row with one column, which can change.
fn[K] has_to_say(
  id : String,
  columns : (@m.Columns[Tally[K]]) -> Tally[K],
  more~ : Array[String] = [],
) -> Example {
  let row_pen : @m.Pen[Tally[K]] = @m.pen(@m.name("Tally"), columns)
  let row : @m.Entity[Tally[K]] = row_pen.entity()
  {
    id,
    about: "his own row changes, and it is not said when he no longer counts",
    modules: used_by(@m.callers("counted", of=row), [row.part()]),
    refused: [
      "C35 counted: when does a Tally no longer count? His own row changes (n): write live=.., or, if never, never_stops=why",
      ..more,
    ],
    listed: [],
  }
}

///|
priv struct Helped {
  by : @m.Field[Helped, @m.Id[Place], @m.Link]
}

///|
/// Somebody who counts as long as the one who helps him does, who is a caller nowhere else.
fn asks_of_clerk(aide : @m.Who[Place]) -> Array[@m.Module] {
  let row_pen : @m.Pen[Helped] = @m.pen(@m.name("Helped"), c => {
    by: c.refers("by_id", place.name),
  })
  let row : @m.Entity[Helped] = row_pen.entity()
  used_by(
    @m.callers("helped", of=row, live=me => [(aide.is_live(me[row.f.by]), nope)]),
    [row.part(), place.part()],
  )
}

///|
/// Somebody who may belong to a team, and somebody whose helper he is.
priv struct Clerk {
  team : @m.Field[Clerk, @m.Id[Team]?, @m.Link]
}

///|
let clerk_row_pen : @m.Pen[Clerk] = @m.pen(@m.name("Clerk"), c => {
  team: c.refers_opt("team_id", team.name),
})

///|
let clerk_row : @m.Entity[Clerk] = clerk_row_pen.entity()

///|
priv struct Helper {
  of : @m.Field[Helper, @m.Id[Clerk], @m.Link]
}

///|
let helper_row_pen : @m.Pen[Helper] = @m.pen(@m.name("Helper"), c => {
  of: c.refers("of_id", clerk_row.name),
})

///|
let helper_row : @m.Entity[Helper] = helper_row_pen.entity()

///|
/// The same clerk by name, with another type for a column of his team.
priv struct OddTeam {
  life : @m.Field[OddTeam, Int64, @m.Fixed]
}

///|
let odd_team_pen : @m.Pen[OddTeam] = @m.pen(@m.name("Team"), c => {
  life: c.col("life", @m.int),
})

///|
let odd_team : @m.Entity[OddTeam] = odd_team_pen.entity()

///|
priv struct OddClerk {
  team : @m.Field[OddClerk, @m.Id[OddTeam]?, @m.Link]
}

///|
let odd_clerk_pen : @m.Pen[OddClerk] = @m.pen(@m.name("Clerk"), c => {
  team: c.refers_opt("team_id", odd_team.name),
})

///|
let odd_clerk : @m.Entity[OddClerk] = odd_clerk_pen.entity()

///|
fn[U] calls(who : @m.Who[U]) -> Array[@m.Module] {
  let act : @m.Interaction[Unit, Unit, U] = @m.interaction(
    "Do",
    who~,
    _ => (),
    outcome=@m.done(),
  )
  [@m.module_("m", [clerk_row.part(), helper_row.part(), act.part()])]
}

///|
/// Written here: what the frozen read side has no example of, or cannot say.
let own_callers : Array[Example] = [
  // ---- a column that is always there, along a reference that may not be
  {
    id: "absent_in_live",
    about: "whether his team, if he has one, still goes on",
    modules: calls(
      @m.callers("clerk", of=clerk_row, live=me => {
        [
          (
            me[clerk_row.f.team.maybe_then(team.f.life)].known(
              x => x.among([On]),
              if_none=true,
            ),
            nope,
          ),
        ]
      }),
    ),
    refused: [],
    listed: [
      "clerk of Clerk live: me.team_id.life in ('on') (if me.team_id, me.team_id.life none: yes) else nope",
      "Helper.of_id id -> Clerk   [points at Clerk and is not stamped: see who fills it in]",
      "Do <- clerk", "nope: clerk no longer counts",
    ],
  },
  {
    id: "absent_in_only",
    about: "the same in only, one step further on",
    modules: calls(
      @m.callers(
        "helper",
        of=helper_row,
        live=_ => [],
        never_stops="a helper stays",
      ).only(
        "in_team",
        me => {
          me[helper_row.f.of.then(clerk_row.f.team.maybe_then(team.f.life))].known(
            x => x.among([On]),
            if_none=false,
          )
        },
        or_refuse=nope,
      ),
    ),
    refused: [],
    listed: [
      "helper of Helper", "  always counts, because \"a helper stays\"", "  in_team: me.of_id.team_id.life in ('on') (if me.of_id.team_id, me.of_id.team_id.life none: no) else nope",
      "Do <- helper, only in_team", "nope: is helper, and not in_team",
    ],
  },
  {
    id: "absent_and_differs",
    about: "along such a reference to a column of another type",
    modules: calls(
      @m.callers("clerk", of=odd_clerk, live=me => {
        [
          (
            me[odd_clerk.f.team.maybe_then(odd_team.f.life)].known(
              x => x.less(@m.lit(1L)),
              if_none=true,
            ),
            nope,
          ),
        ]
      }),
    ),
    refused: [
      "C2 clerk: Team.life is not as declared in its module: the type, the marks or the owner differ",
    ],
    listed: [],
  },
  {
    id: "only_twice",
    about: "narrowed twice: both hold",
    modules: calls(
      person
      .only("first", me => me[user.f.standing].among([Active]), or_refuse=nope)
      .only(
        "second",
        me => me[user.f.name].equals(@m.lit("a")),
        or_refuse=@m.refusal("not_a"),
      ),
    ),
    refused: [],
    listed: [
      "  first: me.standing in ('active') else nope", "  second: me.name = 'a' else not_a",
      "Do <- person, only first, only second", "nope: is person, and not first",
      "not_a: is person, and not second",
    ],
  },
  always_holds("holds_or", "one side of the or always holds", me => {
    me[desk_row.f.open] | @m.lit(true)
  }),
  always_holds("holds_optional", "whether the value is there or not", me => {
    me[desk_row.f.most].known(_ => @m.lit(true), if_none=true)
  }),
  always_holds("holds_not", "the opposite of what never holds", me => {
    me[desk_row.f.level].less(me[desk_row.f.level]).negate()
  }),
  always_holds("holds_choose", "both ways lead to the same", me => {
    @m.choose(me[desk_row.f.open], @m.lit(true), @m.lit(true))
  }),
  always_holds("holds_numbers", "a comparison of two written numbers", _ => {
    @m.lit(1L).at_most(@m.lit(2L))
  }),
  // ---- two kinds under one name, different in one thing each
  under_one_name("kind", @m.anyone, @m.outside("anyone")),
  under_one_name("of", counter(), @m.callers("counter", of=firm)),
  under_one_name(
    "live",
    counter(),
    @m.callers("counter", of=place, live=me => {
      [(me[place.f.n].less(@m.lit(1L)), nope)]
    }),
  ),
  under_one_name(
    "never",
    counter(),
    @m.callers("counter", of=place, never_stops="it is a counter"),
  ),
  under_one_name("through", clerk(), clerk(through=place.f.second)),
  under_one_name(
    "below_only",
    clerk(),
    clerk(
      as_=person.only(
        "ann",
        me => me[user.f.name].equals(@m.lit("Ann")),
        or_refuse=nope,
      ),
    ),
  ),
  under_one_name(
    "below_waives",
    clerk(),
    clerk(as_=person.even_if_not_live([suspended], why="to leave")),
  ),
  // ---- when he no longer counts
  has_to_say("mutable_may_change", c => { n: c.mutable("n", @m.int), }),
  has_to_say("kept_may_change", c => { n: c.kept("n", @m.int, starts=0L), }),
  has_to_say("derived_may_change", c => { n: c.derived("n", @m.int), }, more=[
    "C8 Tally.n: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
  ]),
  {
    id: "never_and_always",
    about: "said never to stop, with a condition that always holds",
    modules: used_by(
      @m.callers("counter", of=place, never_stops="it is a counter", live=_ => {
        [(@m.lit(true), nope)]
      }),
      [place.part()],
    ),
    refused: [
      "C35 counter: has live= and is also said never to stop: keep one of the two",
    ],
    listed: [],
  },
  {
    id: "erased_and_always",
    about: "a state erases him, and the condition always holds",
    modules: used_by(
      @m.callers("guest", of=guest_row, live=_ => [(@m.lit(true), nope)]),
      [guest_row.part()],
    ),
    refused: [
      "C35 guest: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
    ],
    listed: [],
  },
  {
    id: "codes_once",
    about: "a code of two conditions is told once",
    modules: used_by(
      @m.callers("sitting", of=desk_row, live=me => {
        [
          (me[desk_row.f.open], nope),
          (me[desk_row.f.level].more(@m.lit(0L)), nope),
        ]
      }).even_if_not_live([suspended], why="to leave"),
      [desk_row.part()],
    ),
    refused: [
      "C35 sitting: even_if_not_live names suspended, which is no code of live=; live= has: nope",
    ],
    listed: [],
  },
  // ---- what is asked of somebody else, or on the way to him
  {
    id: "is_live_below",
    about: "asks whether somebody counts whose layer below has to show a claim",
    modules: {
      let below = person.only(
        "shown",
        me => me.claim(second_factor).known(x => x, if_none=false),
        or_refuse=nope,
      )
      asks_of_clerk(
        @m.acting("aide", of=place, through=place.f.first, as_=below, live=_ => {
          []
        }),
      )
    },
    refused: [
      "C40 aide: live= asks claim second_factor, which cannot be asked for somebody else: is_live cannot be used",
    ],
    listed: [],
  },
  {
    id: "only_asked_about",
    about: "a kind of caller that is only asked about is checked too",
    modules: asks_of_clerk(@m.callers("aide", of=place, never_stops=" ")),
    refused: [],
    listed: [
      "aide of Place", "  always counts, and NO REASON is given", "helped of Helped live: aide.is_live(me.by_id) else nope",
      "Place.first_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Place.second_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Act <- helped", "nope: helped no longer counts",
    ],
  },
  {
    id: "points_elsewhere",
    about: "a column on the way points at another entity in the module",
    modules: {
      let other_pen : @m.Pen[Place] = @m.pen(place.name, c => {
        n: c.col("n", @m.int),
        first: c.refers("first_id", @m.name("Slot")),
        second: c.refers("second_id", user.name),
      })
      let other : @m.Entity[Place] = other_pen.entity()
      used_by(
        @m.callers("counter", of=place, live=me => {
          [(me[place.f.first.then(user.f.standing)].among([Active]), nope)]
        }),
        [other.part()],
      )
    },
    refused: [
      "C2 Place: this entity is declared in two shapes: the one in a module is Place(n int; first_id id -> Slot; second_id id -> User), the one used is Place(n int; first_id id -> User; second_id id -> User)",
      "C2 counter: Place.first_id is not as declared in its module: the type, the marks or the owner differ",
    ],
    listed: [],
  },
  {
    id: "claim_of_nothing",
    about: "a claim no value fits",
    modules: claiming(@m.decimal(0, 0)),
    refused: [
      "C2 claim shown: decimal(0, 0) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
    listed: [],
  },
  {
    id: "claim_edit",
    about: "a claim that says nothing or something",
    modules: claiming(@m.edit(@m.int)),
    refused: [
      "C2 claim shown: edit(..) is what a payload says of a column: a column and a claim hold the value itself",
    ],
    listed: [],
  },
  {
    id: "claim_unseen_reason",
    about: "a claim whose reason is not seen",
    modules: claiming(@m.not_personal(words, why="\u{3000}")),
    refused: [],
    listed: [
      "  showing: me.claim(shown) is some else nope", "shown text(0..9) not personal (NO REASON is given)",
      "Show <- person, only showing", "nope: is person, and not showing", "== let through, and why",
      "claim.shown: it is said not to be personal, and NO REASON is given",
    ],
  },
  {
    id: "never_stops_unseen",
    about: "a reason to count always that is not seen",
    modules: used_by(@m.callers("aide", of=place, never_stops="\u{200B}"), [
      place.part(),
    ]),
    refused: [],
    listed: [
      "aide of Place", "  always counts, and NO REASON is given", "Place.first_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Place.second_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Act <- aide",
    ],
  },
  {
    id: "waiver_unseen",
    about: "a reason to let through that is not seen",
    modules: used_by(person.even_if_not_live([suspended], why="\u{A0}"), []),
    refused: [],
    listed: [
      "Act <- person   [ALSO ONE WHO NO LONGER COUNTS: suspended, and NO REASON is given]",
      "suspended:", "  person has no row any more, or it leads to somebody else; also where the code is let through",
      "  person no longer counts", "== let through, and why", "Act: one who no longer counts is let through, for suspended, and NO REASON is given",
    ],
  },
  {
    id: "waived_in_a_rule",
    about: "a rule asks whether somebody counts, and lets through who does not",
    modules: [
      @m.module_("own", [], wires=w => {
        w.on(membership.born(), [
          @m.at(membership, _ => @m.own_row(), (h, _) => {
            @m.when(
              appealing.is_live(h[membership.f.user]),
              @m.skip(why="he counts"),
            ).otherwise(@m.skip(why="he does not"))
          }),
        ])
      }),
    ],
    refused: [asked_of_person("own: Membership born#1")],
    listed: [],
  },
  {
    id: "waived_in_a_query",
    about: "a query asks whether somebody counts, and lets through who does not",
    modules: {
      let his = @m.grant(
        "his",
        of=membership,
        to=person,
        allows=(m, me) => m[membership.f.user].equals(me.id()),
        shows=m => [m.user.see(), m.user.then(user.f.standing).see()],
      )
      let mates : @m.Query[Mates] = @m.query(
        "Mates",
        of=membership,
        under=[his],
        at_most=1,
        q => { id: q.id(), },
        where_=(m, _, _) => appealing.is_live(m[membership.f.user]),
      )
      [@m.module_("own", [mates.part()])]
    },
    refused: [asked_of_person("Mates")],
    listed: [],
  },
  {
    id: "waived_in_a_payload",
    about: "whose a row is goes by whether somebody counts, and lets through who does not",
    modules: {
      let leave : @m.Interaction[Leave, Unit, User] = @m.interaction(
        "Leave",
        who=person,
        i => {
          as_: i.arg_id(
            "member",
            membership.name,
            @m.mine((m, me) => {
              m[membership.f.user].equals(me.id()) &
              appealing.is_live(m[membership.f.user])
            }),
          ),
        },
        outcome=@m.done(),
      )
      [@m.module_("own", [leave.part()])]
    },
    refused: [asked_of_person("Leave.member")],
    listed: [],
  },
  {
    id: "stamped_by_a_rule",
    about: "a rule makes a row that is stamped, and whoever has set it off may be nobody of that kind",
    modules: chits(@m.anyone, c => ignore(c.caller("by_id", user.name))),
    refused: [
      "C15 Chit.by_id: stamps the caller as User, and own: Count born#1 makes such a row: Call, which leads to it, is not only for User. Use may_caller, or make it only where a User calls",
      "C15 Chit.by_id: stamps the caller as User, and own: Again due#1 makes such a row: it is done too where nobody calls. Use may_caller, or make it only where a User calls",
    ],
    listed: [],
  },
  {
    id: "appends_unlisted",
    about: "makes rows of an entity in no module",
    modules: [row_made(count_row)],
    refused: [
      "C2 Count: this entity is in no module, and is used by Act: list its part in one",
    ],
    listed: [],
  },
  {
    id: "how_sums_are_told",
    about: "the words of moments, lengths of time, numbers and choices",
    modules: sitting(me => {
      let f = desk_row.f
      [
        me[f.until].plus(@m.lit(@m.hours(36))).at_most(me.now()),
        me.now().since(me[f.until]).less(@m.lit(@m.days(30))),
        (me[f.level] + @m.lit(2L)).less(
          me[f.level] - (@m.lit(1L) - me[f.most].or(@m.lit(-5L))),
        ),
        me[f.score]
        .times(me[f.level])
        .over(@m.lit(3L), round=HalfEven, if_zero=@m.lit(@m.units(-5, scale=2)))
        .at_least(@m.lit(@m.units(1250, scale=2))),
        me[f.until].less(@m.forever()),
        me[f.most]
        .known(x => x.less(me[f.level]) & x.more(@m.lit(0L)), if_none=false)
        .negate(),
        me[f.most].known(x => x.less(me[f.level]), if_none=true).negate(),
        me[f.most].known(
          _ => me[f.most].known(x => x.less(me[f.level]), if_none=false),
          if_none=true,
        ),
        @m.choose(me[f.open], me[f.level], @m.lit(0L)).equals(@m.lit(7L)),
        me[f.most].known(x => x.less(me[f.level]) & me[f.open], if_none=false) &
        me[f.until].plus(@m.lit(@m.minutes(-90))).less(me.now()),
      ]
    }),
    refused: [],
    listed: [
      "sitting of Desk live: me.until + 1d12h <= now else nope; now - me.until < 30d else nope; me.level + 2 < me.level - (1 - me.most (if none: -5)) else nope; 12.50 <= (me.score times me.level) over 3 (half even, if zero: -0.05) else nope; me.until < forever else nope; not ((me.most < me.level and 0 < me.most) (if none: no)) else nope; not (me.most < me.level (if none: yes)) else nope; (me.most is none or me.most < me.level (if none: no)) else nope; (if me.open then me.level else 0) = 7 else nope; (me.most < me.level (if none: no) and me.open and me.until + -1h30m < now) else nope",
      "Sit <- sitting", "nope: sitting no longer counts",
    ],
  },
]

///|
priv struct Count {
  n : @m.Field[Count, Int64, @m.Kept]
}

///|
let count_row_pen : @m.Pen[Count] = @m.pen(@m.name("Count"), c => {
  n: c.kept("n", @m.int, starts=0L),
})

///|
let count_row : @m.Entity[Count] = count_row_pen.entity()

///|
priv struct Makes {
  rows : @m.Appends[Makes, Count]
}

///|
fn row_made(row : @m.Entity[Count]) -> @m.Module {
  let act : @m.Interaction[Makes, Unit, User] = @m.interaction(
    "Act",
    who=person,
    asks => { rows: asks.appends(row), },
    outcome=@m.done(),
    decide=(_, _, _) => [],
  )
  @m.module_("own", [act.part()])
}

///|
test "who comes through the door" {
  let cap = @kernel.Cap::mint()
  let door = @m.Door::new(cap)
  let other = @m.Door::new(cap)
  let until = @m.at_ms(5000L)
  let ann = door.signed_in(person, @m.Id::parse("ann"), until~, claims=[
    second_factor.claimed(true),
  ])
  // ---- one layer, with what the credentials said
  let one = ann.plan(cap)
  debug_inspect(one.kind, content="Account")
  assert_eq((one.name, one.id, one.until), ("person", "ann", Some(5000L)))
  assert_eq(one.claims.map(c => c.0), ["second_factor"])
  assert_eq(one.layers.map(l => (l.hung, l.name, l.of, l.id, l.through)), [
    (true, "person", "User", "ann", None),
  ])
  assert_eq(one.layers[0].gone.code, "suspended")
  // ---- a layer on top: the claims and the end stay
  let two = ann.acting(teammate, @m.Id::parse("m1")).plan(cap)
  assert_eq((two.name, two.id, two.until), ("teammate", "m1", Some(5000L)))
  assert_eq(two.claims, one.claims)
  assert_eq(two.layers.map(l => (l.hung, l.name, l.of, l.id, l.through)), [
    (true, "person", "User", "ann", None),
    (true, "teammate", "Membership", "m1", Some(("user_id", "person"))),
  ])
  // ---- hung as nobody declared it: the kernel refuses these when they are used
  let straight = door.signed_in(teammate, @m.Id::parse("m1"), until~).plan(cap)
  assert_eq(straight.layers.map(l => l.hung), [false])
  let on_system = door.system("tidy").acting(teammate, @m.Id::parse("m1"))
  assert_eq(on_system.plan(cap).layers.map(l => l.hung), [false])
  let on_nobody = @m.not_signed_in.acting(teammate, @m.Id::parse("m1"))
  assert_eq(on_nobody.plan(cap).layers.map(l => l.hung), [false])
  let system = door.signed_in(@m.system, @m.Id::parse("x"), until~).plan(cap)
  assert_eq(system.layers.map(l => l.hung), [false])
  let bank = door.signed_in(@m.outside("bank"), @m.Id::parse("x"), until~)
  assert_eq(bank.plan(cap).layers.map(l => l.hung), [false])
  let sideways = ann.acting(person, @m.Id::parse("bob")).plan(cap)
  assert_eq(sideways.layers.map(l => l.hung), [true, false])
  // ---- the others
  let visitor = door
    .visitor(until~, claims=[second_factor.claimed(false)])
    .plan(cap)
  debug_inspect(visitor.kind, content="Anyone")
  assert_eq((visitor.claims.length(), visitor.layers.length()), (1, 0))
  let bank = door.outside(@m.outside("bank")).plan(cap)
  debug_inspect(bank.kind, content="Outside")
  assert_eq((bank.name, bank.id, bank.until), ("bank", "bank", None))
  let task = door.system("tidy").plan(cap)
  debug_inspect(task.kind, content="System")
  assert_eq((task.name, task.id), ("system", "tidy"))
  // ---- where anyone may call, the record still says who he is
  assert_eq(ann.widen().plan(cap), one)
  // ---- the door of another application
  assert_eq(ann.came_through(door, cap), true)
  assert_eq(
    ann.widen().acting(teammate, @m.Id::parse("m1")).came_through(other, cap),
    false,
  )
  assert_eq(ann.came_through(other, cap), false)
  assert_eq(@m.not_signed_in.came_through(other, cap), true)
}

///|
/// `listing` can be asked for what is refused too, and says nothing there that is not so.
test "a kind that has not said when it stops is not said to count always" {
  let row_pen : @m.Pen[Tally[@m.Mutable]] = @m.pen(@m.name("Tally"), c => {
    n: c.mutable("n", @m.int),
  })
  let row : @m.Entity[Tally[@m.Mutable]] = row_pen.entity()
  let modules = used_by(@m.callers("counted", of=row), [row.part()])
  assert_eq(@app.listing(modules).contains("always counts"), false)
}

///|
test "what is declared cannot be added to afterwards" {
  let cap = @kernel.Cap::mint()
  let mut asks : @m.Asks[Unit, @m.Anyone]? = None
  let act : @m.Interaction[Unit, Unit, @m.Anyone] = @m.interaction(
    "Act",
    who=@m.anyone,
    a => asks = Some(a),
    outcome=@m.done(),
    decide=(_, _, _) => [],
  )
  let mut columns : @m.Columns[Firm]? = None
  let row_pen : @m.Pen[Firm] = @m.pen(@m.name("Firm"), c => {
    columns = Some(c)
    { n: c.col("n", @m.int), }
  })
  let row : @m.Entity[Firm] = row_pen.entity()
  let modules = [@m.module_("own", [row.part(), act.part()])]
  let plans = () => {
    @m.plans_of_modules(modules, cap).map(m => {
      let { name, parts, wires, derived, said, unrecorded, used, unfit, } = m
      assert_eq(unfit.length(), 0)
      @debug.to_string((name, parts, wires, derived, said, unrecorded, used))
    })
  }
  let before = plans()
  let listed = @app.listing(modules)
  ignore(asks.unwrap().appends(row))
  ignore(columns.unwrap().col("more", @m.int))
  assert_eq(plans(), before)
  assert_eq(@app.listing(modules), listed)
}

///|
priv struct Letter {
  a : @m.Field[Letter, Int64?, @m.Mutable]
  who : @m.Field[Letter, @m.Id[User], @m.Link]
  other : @m.Field[Letter, @m.Id[User]?, @m.Link]
  text : @m.Field[Letter, @m.Personal[String], @m.Fixed]
}

///|
test "each thing a reader may not know is explained where it stands, and only there" {
  let columns = (shared : Bool) => {
    @m.pen(@m.name("Letter"), (c : @m.Columns[Letter]) => {
      let who = c.refers("who_id", user.name)
      let text = c.held_by(
        c.col("text", @m.personal(@m.text(least=0, most=20))),
        who,
      )
      {
        a: c.mutable("a", @m.opt(@m.int)),
        who,
        other: c.refers_opt("other_id", user.name),
        text: if shared {
          c.shared_with(text, who)
        } else {
          text
        },
      }
    }).entity()
  }
  let letter = columns(false)
  let asked = (
    cond : (@m.Me[@m.Plain, Letter]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
  ) => {
    @app.listing(
      used_by(@m.callers("writer", of=letter, live=me => [(cond(me), nope)]), [
        letter.part(),
      ]),
    )
  }
  let plain = asked(me => me.now().less(@m.forever()))
  let none = "(if none: no): when"
  let erased = "(if erased: no): once"
  let more : @m.Expr[@m.Plain, @m.Plain, Int64] = @m.lit(1L)
  for
    c in [
      (none, asked(me => me[letter.f.a].or(more).less(more))),
      (none, asked(me => me[letter.f.a].known(x => x.less(more), if_none=true))),
      (
        none,
        asked(me => {
          me[letter.f.other.maybe_then(user.f.name)].known(
            x => x.equals(@m.lit("a")),
            if_none=false,
          )
        }),
      ),
      (
        none,
        asked(me => {
          me[letter.f.other.maybe_then(user.f.name)].known(
            x => x.equals(@m.lit("a")),
            if_none=true,
          )
        }),
      ),
      (
        erased,
        asked(me => {
          me[letter.f.text].unless_erased(
            x => x.equals(@m.lit("a")),
            if_erased=true,
          )
        }),
      ),
      (
        "shared with somebody: he",
        @app.listing([@m.module_("own", [columns(true).part()])]),
      ),
    ] {
    assert_eq((c.0, c.1.contains(c.0)), (c.0, true))
    assert_eq((c.0, plain.contains(c.0)), (c.0, false))
  }
}

///|
test "a name an author gives cannot pass for words of the listing" {
  let quiet = @m.refusal("quiet: x")
  let who = @m.callers("aide live: all", of=place, live=me => {
    [
      (me[place.f.n].less(@m.lit(1L)), quiet),
      (@m.lit("it's").equals(@m.lit("a\nb")), nope),
    ]
  })
  let listing = @app.listing(used_by(who, [place.part()]))
  assert_true(
    listing.contains(
      "\n\"aide live: all\" of Place live: me.n < 1 else \"quiet: x\"; 'it\\'s' = 'a\\nb' else nope\n",
    ),
  )
  assert_true(listing.contains(" <- \"aide live: all\"\n"))
  assert_true(
    listing.contains("\n\"quiet: x\": \"aide live: all\" no longer counts\n"),
  )
}

///|
priv struct Dials {
  dials : Array[@m.Field[Dials, Loose, @m.Staged]]
}

///|
/// Three columns of `states` states each, and a condition that holds in all of them, or that asks none.
fn dialled(states : Int32, asked~ : Bool = true) -> Array[@m.Module] {
  let all : Array[Loose] = []
  for i in 0..<states {
    all.push({ text: "s\{i}", next: [], })
  }
  let row_pen : @m.Pen[Dials] = @m.pen(@m.name("Dials"), c => {
    dials: ["a", "b", "c"].map(name => c.state(name, all~, born=all)),
  })
  let row : @m.Entity[Dials] = row_pen.entity()
  let who = @m.callers("dialled", of=row, live=me => {
    if asked {
      row.f.dials.map(dial => (me[dial].among(all), nope))
    } else {
      [(me.now().less(@m.forever()), nope)]
    }
  })
  used_by(who, [row.part()])
}

///|
test "whether a condition always holds is asked of a thousand ways, and no more" {
  assert_eq(@app.check_all(dialled(10)).map(f => "\{f}"), [
    "C35 dialled: live= holds for every one: it does not say when one no longer counts. If never, write never_stops=why",
  ])
  assert_eq(@app.check_all(dialled(11)).length(), 0)
}

///|
test "each thing about callers is explained wherever it is told" {
  let explains = (modules : Array[@m.Module], what : String) => {
    head(modules).iter().any(line => line.has_prefix(what))
  }
  let asking = (
    cond : (@m.Me[@m.Plain, Place]) -> @m.Expr[@m.Plain, @m.Plain, Bool],
  ) => {
    used_by(@m.callers("aide", of=place, live=me => [(cond(me), nope)]), [
      place.part(),
    ])
  }
  // No condition that asks the caller, no word on always counting, nothing in brackets.
  let shown = @m.claim("shown", @m.bool)
  let conditions = "Every line of a condition"
  assert_false(explains(asking(_ => @m.lit(true)), conditions))
  assert_true(
    explains(asking(me => me[place.f.n].less(@m.lit(1L))), conditions),
  )
  assert_true(explains(asking(me => me.id().equals(me.id())), conditions))
  assert_true(explains(asking(me => me.claim(shown).is_none()), conditions))
  let always = "always counts: this kind"
  assert_false(explains(asking(_ => @m.lit(true)), always))
  let silent = @m.callers("aide", of=place)
  assert_true(explains(used_by(silent, [place.part()]), always))
  let said = @m.callers("aide", of=desk_row, never_stops="a machine")
  assert_true(explains(used_by(said, [desk_row.part()]), always))
  // The three states are asked of, and then none of them.
  let remark = "What stands in square brackets"
  assert_false(explains(dialled(2), remark))
  assert_true(explains(dialled(2, asked=false), remark))
}
