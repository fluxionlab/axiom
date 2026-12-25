// What the frozen read side tells about the rows a payload names, with nothing to do yet.

///|
pub let already_crew : @m.Refusal = @m.refusal("already_crew", status=409)

///|
pub struct Venue {
  keeper : @m.Field[Venue, @m.Points[User], @m.Mutable]
  life : @m.Field[Venue, Life, @m.Staged]
}

///|
pub let venue : @m.Entity[Venue] = @m.entity(@m.name("Venue"), c => {
  keeper: c.mutable(
    "keeper_id",
    @m.points_to(user.name, why="a transfer leaves no trace"),
  ),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub struct Crew {
  venue : @m.Field[Crew, @m.Id[Venue], @m.Link]
  user : @m.Field[Crew, @m.Id[User], @m.Link]
  life : @m.Field[Crew, Life, @m.Staged]
}

///|
pub let crew : @m.Entity[Crew] = @m.entity(
  @m.name("Crew"),
  c => {
    venue: c.refers("venue_id", venue.name),
    user: c.refers("user_id", user.name),
    life: c.state("life", all=[Life::On, Off], born=[On]),
  },
  keys=c => [@m.key([c.venue.col(), c.user.col()], or_refuse=already_crew)],
)

///|
pub(all) enum VisitState {
  Asked
  Agreed
  CalledOff
  TurnedAway
}

///|
pub impl @m.Choice for VisitState with fn text(self) {
  match self {
    Asked => "asked"
    Agreed => "agreed"
    CalledOff => "called_off"
    TurnedAway => "turned_away"
  }
}

///|
pub impl @m.State for VisitState with fn next(self) {
  match self {
    Asked => [Agreed, CalledOff, TurnedAway]
    Agreed => [CalledOff, TurnedAway]
    CalledOff => []
    TurnedAway => []
  }
}

///|
pub struct Visit {
  venue : @m.Field[Visit, @m.Id[Venue], @m.Link]
  guest : @m.Field[Visit, @m.Id[User], @m.Stamped]
  starts : @m.Field[Visit, Int64, @m.Fixed]
  state : @m.Field[Visit, VisitState, @m.Staged]
}

///|
pub let visit : @m.Entity[Visit] = @m.entity(@m.name("Visit"), c => {
  venue: c.refers("venue_id", venue.name),
  guest: c.caller("guest", user.name),
  starts: c.col("starts", @m.int),
  state: c.state(
    "state",
    all=[VisitState::Asked, Agreed, CalledOff, TurnedAway],
    born=[Asked],
  ),
})

///|
pub fn runs_it(
  v : @m.Line[Visit, @m.Reader],
  me : @m.Me[@m.Reader, User],
) -> @m.Expr[Visit, @m.Reader, Bool] {
  v[visit.f.venue.then(venue.f.life)].among([On]) &
  v.has(crew, c => {
    c[crew.f.venue].equals(v[visit.f.venue]) &
    c[crew.f.user].equals(me.id()) &
    c[crew.f.life].among([On])
  })
}

///|
pub struct Agreement {
  visit : @m.Field[Agreement, @m.Id[Visit], @m.Link]
}

///|
pub let agreement : @m.Entity[Agreement] = @m.entity(@m.name("Agreement"), c => {
  visit: c.refers("visit_id", visit.name),
})

///|
pub struct Agree {
  visit : @m.Field[Agree, @m.Id[Visit], @m.Told]
  rows : @m.Appends[Agree, Agreement]
}

///|
pub fn agree_with(
  name : String,
  whose : @m.Whose[Agree, Visit, User, @m.Told],
) -> @m.Interaction[Agree, Unit, User] {
  @m.interaction(
    name,
    who=person,
    i => {
      visit: i.arg_id("visit_id", visit.name, whose),
      rows: i.appends(agreement),
    },
    outcome=@m.done(),
    decide=(_, _, _) => [],
    does=(_, _) => [],
  )
}

///|
pub let agree : @m.Interaction[Agree, Unit, User] = agree_with(
  "Agree",
  @m.mine(runs_it),
)

///|
pub let agree_open : @m.Interaction[Agree, Unit, User] = agree_with(
  "AgreeOpen",
  @m.anyones(),
)

///|
pub(all) enum Side {
  Guest
  Keeper
  Crewman
}

///|
pub impl @m.Choice for Side with fn text(self) {
  match self {
    Guest => "guest"
    Keeper => "keeper"
    Crewman => "crew"
  }
}

///|
pub impl @m.State for Side with fn next(self) {
  match self {
    Guest => []
    Keeper => []
    Crewman => []
  }
}

///|
pub fn[I] sides() -> @m.Whose[I, Visit, User, @m.Way[Side]] {
  @m.mine_by([
    (Guest, (v, me) => v[visit.f.guest].equals(me.id())),
    (
      Keeper,
      (v, me) => {
        v[visit.f.venue.then(venue.f.keeper)].points_at(me.id()) &
        v[visit.f.venue.then(venue.f.life)].among([On])
      },
    ),
    (Crewman, runs_it),
  ])
}

///|
pub struct Drop {
  visit : @m.Field[Drop, @m.Id[Visit], @m.Way[Side]]
}

///|
pub let drop_ : @m.Interaction[Drop, Unit, User] = @m.interaction(
  "Drop",
  who=person,
  i => { visit: i.arg_id("visit_id", visit.name, sides()), },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct VisitNote {
  visit : @m.Field[VisitNote, @m.Id[Visit], @m.Link]
  by_guest : @m.Field[VisitNote, Bool, @m.Fixed]
}

///|
pub let visit_note : @m.Entity[VisitNote] = @m.entity(@m.name("Note"), c => {
  visit: c.refers("visit_id", visit.name),
  by_guest: c.col("by_guest", @m.bool),
})

///|
pub struct NoteAll {
  visits : @m.Field[NoteAll, Array[@m.Id[Visit]], @m.Way[Side]]
  rows : @m.Appends[NoteAll, VisitNote]
}

///|
pub let note_all : @m.Interaction[NoteAll, Unit, User] = @m.interaction(
  "NoteAll",
  who=person,
  i => {
    visits: i.arg_ids("visit_ids", visit.name, sides()),
    rows: i.appends(visit_note),
  },
  outcome=@m.done(),
  decide=(_, _, _) => [],
  does=(_, _) => [],
)

///|
pub struct Slip {
  venue : @m.Field[Slip, @m.Id[Venue], @m.Link]
  holder : @m.Field[Slip, @m.Id[User], @m.Link]
}

///|
pub let slip : @m.Entity[Slip] = @m.entity(@m.name("Slip"), c => {
  venue: c.refers("venue_id", venue.name),
  holder: c.refers("holder_id", user.name),
})

///|
pub struct Invite {
  venue : @m.Field[Invite, @m.Id[Venue], @m.Link]
  code : @m.Field[Invite, @m.Secret[String], @m.Fixed]
}

///|
pub let invite : @m.Entity[Invite] = @m.entity(@m.name("Invite"), c => {
  venue: c.refers("venue_id", venue.name),
  code: c.col(
    "code",
    @m.not_personal(
      @m.secret(@m.text(least=0, most=200)),
      why="the system makes it at random",
    ),
  ),
})

///|
pub struct Confirm {
  visit : @m.Field[Confirm, @m.Id[Visit], @m.Told]
}

///|
pub let confirm : @m.Interaction[Confirm, Unit, User] = @m.interaction(
  "Confirm",
  who=person,
  i => {
    visit: i.arg_id(
      "visit_id",
      visit.name,
      @m.mine(runs_it).never_mine((v, me) => v[visit.f.guest].equals(me.id())),
    ),
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct UseSlip {
  visit : @m.Field[UseSlip, @m.Id[Visit], @m.Told]
  slip : @m.Field[UseSlip, @m.Id[Slip], @m.Told]
}

///|
pub let use_slip : @m.Interaction[UseSlip, Unit, User] = @m.interaction(
  "UseSlip",
  who=person,
  i => {
    let visit_ = i.arg_id(
      "visit_id",
      visit.name,
      @m.mine((v, me) => v[visit.f.guest].equals(me.id())),
    )
    {
      visit: visit_,
      slip: i.arg_id(
        "slip_id",
        slip.name,
        @m.mine((s, me) => s[slip.f.holder].equals(me.id())).fits(visit_, (s, v) => {
          s[slip.f.venue].equals(v[visit.f.venue])
        }),
      ),
    }
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct Accept {
  invite : @m.Field[Accept, @m.Id[Invite], @m.Told]
  code : @m.Field[Accept, @m.Secret[String], @m.Told]
}

///|
pub let accept : @m.Interaction[Accept, Unit, @m.Anyone] = @m.interaction(
  "Accept",
  who=@m.anyone,
  i => {
    let code = i.arg("code", @m.secret(@m.text(least=0, most=200)))
    {
      code,
      invite: i.arg_id(
        "invite_id",
        invite.name,
        @m.by_code(invite.f.code, code),
      ),
    }
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct Sweep {
  visit : @m.Field[Sweep, @m.Id[Visit], @m.Told]
}

///|
pub let sweep : @m.Interaction[Sweep, Unit, @m.System] = @m.interaction(
  "Sweep",
  who=@m.system,
  i => { visit: i.arg_id("visit_id", visit.name, @m.anyones()), },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct Several {
  slip : @m.Field[Several, @m.Id[Slip], @m.Told]
  visits : @m.Field[Several, Array[@m.Id[Visit]], @m.Way[Side]]
}

///|
pub let several : @m.Interaction[Several, Unit, User] = @m.interaction(
  "Several",
  who=person,
  i => {
    let slip_ = i.arg_id("slip_id", slip.name, @m.anyones())
    {
      slip: slip_,
      visits: i.arg_ids(
        "visit_ids",
        visit.name,
        sides()
        .never_mine((v, me) => {
          v[visit.f.venue.then(venue.f.keeper)].points_at(me.id())
        })
        .fits(slip_, (v, s) => v[visit.f.venue].equals(s[slip.f.venue])),
        may_repeat=true,
      ),
    }
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct Barred {
  venue : @m.Field[Barred, @m.Id[Venue], @m.Link]
  user : @m.Field[Barred, @m.Id[User], @m.Link]
  life : @m.Field[Barred, Life, @m.Staged]
}

///|
pub let barred : @m.Entity[Barred] = @m.entity(@m.name("Barred"), c => {
  venue: c.refers("venue_id", venue.name),
  user: c.refers("user_id", user.name),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
pub struct Again {
  visits : @m.Field[Again, Array[@m.Id[Visit]], @m.Told]
}

///|
pub let again : @m.Interaction[Again, Unit, User] = @m.interaction(
  "Again",
  who=person,
  i => {
    visits: i.arg_ids(
      "visit_ids",
      visit.name,
      @m.mine((v, me) => {
        v[visit.f.guest].equals(me.id()) &
        v
        .has(barred, b => {
          b[barred.f.venue].equals(v[visit.f.venue]) &
          b[barred.f.user].equals(me.id()) &
          b[barred.f.life].among([On])
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub struct Pass {
  holder : @m.Field[Pass, @m.Id[User], @m.Link]
  label : @m.Field[Pass, @m.Personal[String], @m.Fixed]
}

///|
pub let pass : @m.Entity[Pass] = @m.entity(@m.name("Pass"), c => {
  let holder = c.refers("holder_id", user.name)
  {
    holder,
    label: c.held_by(
      c.col("label", @m.personal(@m.text(least=0, most=200))),
      holder,
    ),
  }
})

///|
pub struct Enter {
  passes : @m.Field[Enter, Array[@m.Id[Pass]], @m.Told]
}

///|
pub let enter_ : @m.Interaction[Enter, Unit, User] = @m.interaction(
  "Enter",
  who=person,
  i => {
    passes: i.arg_ids(
      "pass_ids",
      pass.name,
      @m.mine((p, me) => {
        p[pass.f.holder].equals(me.id()) &
        p[pass.f.label].unless_erased(
          l => l.equals(@m.lit("x")),
          if_erased=false,
        )
      }),
    ),
  },
  outcome=@m.done(),
  does=(_, _) => [],
)

///|
pub let yard : @m.Module = @m.module_("yard", [
  venue.part(),
  crew.part(),
  visit.part(),
  agreement.part(),
  visit_note.part(),
  slip.part(),
  invite.part(),
  barred.part(),
  pass.part(),
  agree.part(),
  agree_open.part(),
  drop_.part(),
  note_all.part(),
  confirm.part(),
  use_slip.part(),
  accept.part(),
  sweep.part(),
  several.part(),
  again.part(),
  enter_.part(),
])
