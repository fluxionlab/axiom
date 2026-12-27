// An author may let through what the framework would stop or look at twice, without saying why. It opens as if a reason
// were given, and the listing names each of them and says that there is none.

///|
priv struct Errand {
  slot : @m.Field[Errand, @m.Id[Slot], @m.Link]
  text : @m.Field[Errand, String, @m.Mutable]
  runner : @m.Field[Errand, @m.Points[Staff], @m.Mutable]
  n : @m.Field[Errand, Int64, @m.Mutable]
  at : @m.Field[Errand, @m.Time, @m.Fixed]
  state : @m.Field[Errand, BookingState, @m.Staged]
  place : @m.Placed[Errand, Spot_, @m.Mutable]
}

///|
priv struct Spot_ {
  street : @m.Field[Spot_, Int64, @m.Fixed]
  door : @m.Field[Spot_, Int64, @m.Fixed]
}

///|
priv struct Passer {
  phone : @m.Field[Passer, @m.Personal[String], @m.Fixed]
}

///|
priv struct WasPasser {
  passer : @m.Field[WasPasser, @m.Id[Passer], @m.Link]
  user : @m.Field[WasPasser, @m.Id[User], @m.Link]
}

///|
priv struct Send {
  slot : @m.Field[Send, @m.Id[Slot], @m.Told]
  errand : @m.Field[Send, @m.Id[Errand], @m.Told]
  note : @m.Field[Send, String, @m.Told]
  place : @m.Placed[Send, Spot_, @m.Told]
  all : @m.ProtectsSet[Send, Errand, Slot]
}

///|
priv struct SeenErrand {
  errand : @m.Field[SeenErrand, @m.Id[Errand], @m.Given]
  title : @m.Field[SeenErrand, String, @m.Shown]
}

///|
/// An application in which everything that takes a reason is written once, each with this one.
fn all_let_through(why : String) -> Array[@m.Module] {
  let no = @m.refusal("no")
  let spot = @m.group("Spot", c => {
    street: c.col("street", @m.int),
    door: c.col("door", @m.int),
  })
  let errand_pen : @m.Pen[Errand] = @m.pen(@m.name("Errand"), c => {
    slot: c.refers("slot_id", slot.name),
    text: c.mutable("text", @m.not_personal(@m.text(least=0, most=200), why~)),
    runner: c.mutable("runner", @m.points_to(staff_row.name, why~)),
    n: c.mutable("n", @m.int),
    at: c.col("at", @m.time),
    state: c.state("state", all=[BookingState::Paying, Held, Cancelled], born=[
      Paying,
    ]),
    place: c.mutable_group("place", spot),
  }).unrecorded(why~)
  let errand = errand_pen.entity()
  let f = errand.f
  let passer_pen : @m.Pen[Passer] = @m.pen(@m.name("Passer"), c => {
    phone: c.held_by_itself(
      c.col("phone", @m.personal(@m.text(least=1, most=200))),
    ),
  })
  let passer = passer_pen.entity()
  let nobody_pen : @m.Pen[Passer] = @m.pen(@m.name("Nobody"), c => {
    phone: c.held_by_itself(
      c.col("phone", @m.personal(@m.text(least=1, most=200))),
    ),
  })
  let nobody = nobody_pen.entity()
  let was_pen : @m.Pen[WasPasser] = @m.pen(
    @m.name("WasPasser"),
    c => {
      passer: c.refers("passer_id", passer.name),
      user: c.refers("user_id", user.name),
    },
    keys=w => [@m.key([w.passer.col()], or_refuse=no)],
  )
  let was = was_pen.entity()
  let clerk = @m.callers("clerk", of=staff_row, never_stops=why)
  let mail : @m.Claim[String] = @m.claim(
    "mail",
    @m.not_personal(@m.text(least=0, most=200), why~),
  )
  let mailed = person.only(
    "mailed",
    me => me.claim(mail).is_none().negate(),
    or_refuse=no,
  )
  let run : @m.Process[Errand, Unit] = errand_pen.process(
    "Run",
    state=e => e.state,
    starts=[Paying],
    sends=h => [h[f.n].sent("n", read_anew=why)],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=_ => (),
    completed=(_, h, _) => {
      @m.always(errand_pen.apply(h.moves(f.state, from=[Paying], to=Held)))
    },
    failed=(h, _) => {
      @m.always(errand_pen.apply(h.moves(f.state, from=[Paying], to=Cancelled)))
    },
    unknown=Cancelled,
    look_up=@m.never_look_up(why~),
    turned=@m.turned_only_recorded(why~),
    late=@m.late_only_recorded(why~),
  )
  let send : @m.Interaction[Send, Unit, User] = @m.interaction(
    "Send",
    who=mailed.even_if_not_live([suspended], why~),
    outcome=@m.done(),
    i => {
      slot: i.arg_id("slot", slot.name, @m.anyones()),
      errand: i.arg_id("errand", errand.name, @m.anyones().on_its_own(why~)),
      note: i.arg("note", @m.not_personal(@m.text(least=0, most=9), why~)),
      place: i.group("place", spot),
      all: i.protects_set(errand, within=e => e.slot, may_grow=why, e => {
        [e.n.as_read(why~)]
      }),
    },
    needs=(i, _) => {
      [
        @m.need(
          errand,
          e => @m.by_id(e[i.errand]),
          (h, _) => h[f.n].less(@m.lit(9L)),
          or_refuse=no,
          as_read=why,
        ),
      ]
    },
  )
  let look : @m.Interaction[Unit, Unit, Staff] = @m.interaction(
    "Look",
    who=clerk,
    outcome=@m.done(),
    _ => (),
  )
  let to_all : @m.Grant[Errand] = @m.grant(
    "to_all",
    of=errand,
    to=person,
    allows=(_, _) => @m.lit(true),
    shows=e => [e.slot.then(slot.f.title).see().even_if_hidden(why~)],
  )
  let one : @m.Query[SeenErrand] = @m.query(
    "one_errand",
    of=errand,
    under=[to_all],
    at_most=1,
    q => {
      errand: q.arg_id("errand", errand.name),
      title: q.shows("title", f.slot.then(slot.f.title)),
    },
    where_=(e, q, x) => e.id().equals(q[x.errand]),
  )
  [
    @m.module_(
      "errands",
      [
        user.part(),
        slot.part(),
        staff_row.part(),
        errand.part(),
        passer.part(),
        nobody.part(),
        was.part(),
        run.part(),
        send.part(),
        look.part(),
        one.part(),
        @m.unfinished_only_kept(why~).part(),
        @m.contact_without_accounts(nobody, why~).part(),
        @m.contact(
          passer,
          same_as=was,
          left=w => w.passer,
          account=w => w.user,
          on_behalf=why,
        ).part(),
      ],
      wires=w => {
        w.when_asked(send, (i, _) => {
          let each = (through : @m.Through[Errand], door, does) => {
            @m.each(
              errand,
              within=f.slot,
              of=e => e[i.slot],
              missing=no,
              where_=(_, _) => @m.lit(true),
              through~,
              door?,
              (h, _) => does(h),
            )
          }
          [
            each(@m.any_order(why~), Some(@m.still_open(why~)), h => {
              errand_pen.in_turn(
                @m.when(
                  h[f.n].less(@m.lit(3L)),
                  errand_pen.apply(h.set(f.n, @m.lit(3L))),
                ).otherwise(@m.skip(why~)),
                place=1,
              )
            })
            .as_read(f.n, why~)
            .as_read(errand, why~),
            each(@m.any_few(2, why~), None, h => {
              @m.when(h[f.at].at_most(h.now(even_late=why)), @m.skip(why~)).otherwise(
                @m.skip(why~),
              )
            }),
            @m.at(errand, e => @m.by_id(e[i.errand], missing=@m.refuse(no)), (
              h,
              e,
            ) => {
              errand_pen.in_turn(
                place=2,
                @m.always(
                  errand_pen.apply(
                    h.takes(f.place, e.whole(i.place), except=[
                      @m.left_out(spot.f.door, why~),
                    ]),
                    more=[
                      h.set(
                        f.n,
                        @m.lit(1L),
                        over=@m.over_what_came_between(why~),
                      ),
                    ],
                  ),
                ),
              )
            }),
          ]
        })
      },
    ),
  ]
}

///|
/// The lines of the listing that say why.
fn whys(modules : Array[@m.Module]) -> String {
  without_help(@app.listing(modules))
  .filter(line => line.contains("for this") || line.contains("NO REASON"))
  .join("\n")
}

///|
test "whatever is let through is named in the listing, with its reason or that there is none" {
  @debug.assert_eq(@app.check_all(all_let_through("for this")), [])
  inspect(
    whys(all_let_through("for this")),
    content=(
      #|  always counts, because "for this"
      #|mail text(0..200) not personal ("for this")
      #|Errand.runner points -> Staff, MUTABLE because "for this"   [points at Staff and is not stamped: see who fills it in]
      #|Errand.text text(0..200) not personal ("for this")
      #|Send <- person   [ALSO ONE WHO NO LONGER COUNTS: suspended, because "for this"]   [still only mailed]
      #|  errand: Errand, anyone's, on its own because "for this"
      #|Errand: who has changed what is not kept, because "for this"
      #|Run, n: read when it is sent, at each attempt, so two attempts may differ, because "for this"
      #|Run: an answer that comes when another rule has taken the Errand on is only kept, for somebody to look at, because "for this"
      #|Send#1: a Errand may come in once all is done, and nothing is done to it, because "for this"
      #|Nobody: whoever it is never turns out to have an account, because "for this"
      #|Passer: which account he has, another says and not he himself, because "for this"
      #|Run: an answer that says the opposite of the one before it is only kept, because "for this"
      #|Run: the other side is never asked what became of a request, because "for this"
      #|Send#1: Errand.n is taken as it was before, though this may change it, because "for this"
      #|Send#1: it goes by which Errand rows were there before, though another rule may change that, because "for this"
      #|Send#1: which Errand is first is left open where they do not meet, because "for this"
      #|Send#2: 2 of the Errand rows are taken, whichever they are, because "for this"
      #|Send#2: it goes by the moment it is done, however late that is, because "for this"
      #|Send#3: place_door is not copied with the rest of its group, because "for this"
      #|Send#3: what others have made of Errand.n in between is lost, because "for this"
      #|Send.note: it is said not to be personal, because "for this"
      #|Send: Errand.n is taken as it was before, though this may change it, because "for this"
      #|Send: it goes by every Errand there is, and one that follows from it may come in, because "for this"
      #|Send: what is needed of a Errand is asked of it as it was before, though this may change it, because "for this"
      #|errands: what could not be done is only kept, and nobody is told, because "for this"
      #|to_all: slot_id.title is shown although the row it is of may be hidden from him, because "for this"
    ),
  )
  // What nobody can see is no reason, and it is let through all the same.
  for why in ["", " ", "\u{3000}\u{200B}"] {
    @debug.assert_eq(@app.check_all(all_let_through(why)), [])
    @debug.assert_eq(whys(all_let_through(why)), whys(all_let_through("")))
  }
  inspect(
    whys(all_let_through("")),
    content=(
      #|  always counts, and NO REASON is given
      #|mail text(0..200) not personal (NO REASON is given)
      #|Errand.runner points -> Staff, MUTABLE and NO REASON is given   [points at Staff and is not stamped: see who fills it in]
      #|Errand.text text(0..200) not personal (NO REASON is given)
      #|Send <- person   [ALSO ONE WHO NO LONGER COUNTS: suspended, and NO REASON is given]   [still only mailed]
      #|  errand: Errand, anyone's, on its own and NO REASON is given
      #|Errand: who has changed what is not kept, and NO REASON is given
      #|Run, n: read when it is sent, at each attempt, so two attempts may differ, and NO REASON is given
      #|Run: an answer that comes when another rule has taken the Errand on is only kept, for somebody to look at, and NO REASON is given
      #|Send#1: a Errand may come in once all is done, and nothing is done to it, and NO REASON is given
      #|Errand.runner: it points at a Staff by a reference that can change, and no row tells that it has, and NO REASON is given
      #|Errand.text: it is said not to be personal, and NO REASON is given
      #|Nobody: whoever it is never turns out to have an account, and NO REASON is given
      #|Passer: which account he has, another says and not he himself, and NO REASON is given
      #|Run: an answer that says the opposite of the one before it is only kept, and NO REASON is given
      #|Run: the other side is never asked what became of a request, and NO REASON is given
      #|Send#1: Errand.n is taken as it was before, though this may change it, and NO REASON is given
      #|Send#1: in one case it does nothing, and NO REASON is given
      #|Send#1: it goes by which Errand rows were there before, though another rule may change that, and NO REASON is given
      #|Send#1: which Errand is first is left open where they do not meet, and NO REASON is given
      #|Send#2: 2 of the Errand rows are taken, whichever they are, and NO REASON is given
      #|Send#2: in one case it does nothing, and NO REASON is given
      #|Send#2: it goes by the moment it is done, however late that is, and NO REASON is given
      #|Send#3: place_door is not copied with the rest of its group, and NO REASON is given
      #|Send#3: what others have made of Errand.n in between is lost, and NO REASON is given
      #|Send.note: it is said not to be personal, and NO REASON is given
      #|Send: Errand.n is taken as it was before, though this may change it, and NO REASON is given
      #|Send: it goes by every Errand there is, and one that follows from it may come in, and NO REASON is given
      #|Send: one who no longer counts is let through, for suspended, and NO REASON is given
      #|Send: what is needed of a Errand is asked of it as it was before, though this may change it, and NO REASON is given
      #|claim.mail: it is said not to be personal, and NO REASON is given
      #|errands: what could not be done is only kept, and nobody is told, and NO REASON is given
      #|to_all: slot_id.title is shown although the row it is of may be hidden from him, and NO REASON is given
    ),
  )
}

///|
priv struct Leaky {
  by : @m.Field[Leaky, @m.Id[User], @m.Stamped]
}

///|
/// Something of somebody's that would be out of reach of erasing him, though it is said, with this reason, not to be
/// personal: in a column, in a claim and in what is asked.
fn leaks(why : String) -> Array[(String, Array[@m.Module])] {
  let words : @m.Type[String] = @m.text(least=0, most=9)
  let column = (add : (@m.Columns[Leaky]) -> Unit) => {
    let pen : @m.Pen[Leaky] = @m.pen(@m.name("Leaky"), c => {
      add(c)
      { by: c.caller("by", user.name), }
    })
    [@m.module_("m", [user.part(), pen.entity().part()])]
  }
  let asked = (add : (@m.Asks[Unit, User]) -> Unit) => {
    let one : @m.Interaction[Unit, Unit, User] = @m.interaction(
      "Do",
      who=person,
      outcome=@m.done(),
      add,
    )
    [@m.module_("m", [user.part(), one.part()])]
  }
  let claimed = (claim : @m.Type[@m.Personal[String]]) => {
    let claim = @m.claim("shown", claim)
    let some = person.only(
      "some",
      me => me.claim(claim).is_none().negate(),
      or_refuse=suspended,
    )
    let one : @m.Interaction[Unit, Unit, User] = @m.interaction(
      "Do",
      who=some,
      outcome=@m.done(),
      _ => (),
    )
    [@m.module_("m", [user.part(), one.part()])]
  }
  [
    (
      "a column, inside",
      column(c => ignore(c.col("a", @m.personal(@m.not_personal(words, why~))))),
    ),
    (
      "a column, outside",
      column(c => ignore(c.col("a", @m.not_personal(@m.personal(words), why~)))),
    ),
    (
      "a list of them",
      column(c => {
        ignore(c.col("a", @m.not_personal(@m.list(@m.personal(words)), why~)))
      }),
    ),
    (
      "what is asked",
      asked(i => ignore(i.arg("a", @m.not_personal(@m.personal(words), why~)))),
    ),
    ("a claim", claimed(@m.not_personal(@m.personal(words), why~))),
  ]
}

///|
test "what is marked as personal is not let through by saying that it is not, whether a reason is given or none" {
  let told = (why : String) => {
    leaks(why)
    .map(leak => {
      "\{leak.0}: \{@app.check_all(leak.1).map(m => "\{m}").join(" / ")}"
    })
    .join("\n")
  }
  inspect(
    told(""),
    content=(
      #|a column, inside: C18 Leaky.a: is personal: say whose it is (held_by), or erasing will not find it / C41 Leaky.a: is said to be personal and also not personal: keep one of personal and not_personal
      #|a column, outside: C41 Leaky.a: is said to be personal and also not personal: keep one of personal and not_personal
      #|a list of them: C18 Leaky.a: personal and on_record go on the outside, as in personal(opt(text))
      #|what is asked: C41 Do, parameter a: is said to be personal and also not personal: keep one of personal and not_personal
      #|a claim: C41 claim shown: is said to be personal and also not personal: keep one of the two
    ),
  )
  @debug.assert_eq(told("for this"), told(""))
}
