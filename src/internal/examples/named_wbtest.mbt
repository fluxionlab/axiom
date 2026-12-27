// Ported from the examples of the frozen read side about the rows a payload names, and about records.
// Each was first run on the frozen kernel without its rules; what it said there was changed by a table,
// not written anew.

///|
struct U18A {
  s : @m.Field[U18A, @m.Id[Slot], @m.Told]
}

///|
let u18_act : @m.Interaction[U18A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.state].among([Open])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U19A {
  s : @m.Field[U19A, @m.Id[Slot], @m.Told]
}

///|
let u19_act : @m.Interaction[U19A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.owner].equals(me.id()) | s[slot.f.state].among([Open])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U20A {
  s : @m.Field[U20A, @m.Id[Slot], @m.Told]
}

///|
let u20_act : @m.Interaction[U20A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.title].equals(me[user.f.name])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U21A {
  s : @m.Field[U21A, @m.Id[Slot], @m.Told]
}

///|
let u21_act : @m.Interaction[U21A, Unit, @m.Anyone] = @m.interaction(
  "A",
  who=@m.anyone,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        @m.lit(true)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U22A {
  s : @m.Field[U22A, @m.Id[Slot], @m.Told]
}

///|
let u22_act : @m.Interaction[U22A, Unit, @m.System] = @m.interaction(
  "A",
  who=@m.system,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        @m.lit(true)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U23A {
  s : @m.Field[U23A, @m.Id[Slot], @m.Told]
}

///|
let u23_act : @m.Interaction[U23A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.owner].equals(me.id()) &
        s
        .has(block, x => {
          x[block.f.by].equals(s[slot.f.owner]) & x[block.f.of].equals(me.id())
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U23xA {
  s : @m.Field[U23xA, @m.Id[Slot], @m.Told]
}

///|
let u23x_act : @m.Interaction[U23xA, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s.has(membership, m => {
          m[membership.f.user].equals(me.id()) &
          s[slot.f.owner].equals(m[membership.f.user])
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U24A {
  s : @m.Field[U24A, @m.Id[Slot], @m.Told]
}

///|
let u24_act : @m.Interaction[U24A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s.has(membership, m => m[membership.f.user].equals(me.id()))
      }),
    ),
  },
  outcome=@m.done(),
)

///|
enum U25Side {
  Guest
  Owner
}

///|
impl @m.Choice for U25Side with fn text(self) {
  match self {
    Guest => "guest"
    Owner => "owner"
  }
}

///|
impl @m.State for U25Side with fn next(self) {
  match self {
    Guest => []
    Owner => []
  }
}

///|
struct U25A {
  s : @m.Field[U25A, @m.Id[Slot], @m.Way[U25Side]]
}

///|
let u25_act : @m.Interaction[U25A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine_by(
        (
          [] :
          Array[
            (
              U25Side,
              (@m.Line[Slot, @m.Reader], @m.Me[@m.Reader, User]) -> @m.Expr[
                Slot,
                @m.Reader,
                Bool,
              ],
            ),
          ]),
      ),
    ),
  },
  outcome=@m.done(),
)

///|
enum U26Side {
  Guest
  Owner
}

///|
impl @m.Choice for U26Side with fn text(self) {
  match self {
    Guest => "guest"
    Owner => "owner"
  }
}

///|
impl @m.State for U26Side with fn next(self) {
  match self {
    Guest => []
    Owner => []
  }
}

///|
struct U26A {
  s : @m.Field[U26A, @m.Id[Booking], @m.Way[U26Side]]
}

///|
let u26_act : @m.Interaction[U26A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine_by([
        (U26Side::Guest, (b, me) => b[booking.f.guest].equals(me.id())),
        (
          U26Side::Guest,
          (b, me) => b[booking.f.slot.then(slot.f.owner)].equals(me.id()),
        ),
      ]),
    ),
  },
  outcome=@m.done(),
)

///|
enum U27xSide {
  Guest
  Owner
}

///|
impl @m.Choice for U27xSide with fn text(self) {
  match self {
    Guest => "guest"
    Owner => "owner"
  }
}

///|
impl @m.State for U27xSide with fn next(self) {
  match self {
    Guest => []
    Owner => []
  }
}

///|
struct U27xA {
  s : @m.Field[U27xA, @m.Id[Booking], @m.Way[U27xSide]]
}

///|
let u27x_act : @m.Interaction[U27xA, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine_by([
        (U27xSide::Guest, (b, me) => b[booking.f.guest].equals(me.id())),
        (
          U27xSide::Owner,
          (b, me) => b[booking.f.slot.then(slot.f.owner)].equals(me.id()),
        ),
      ]),
    ),
  },
  outcome=@m.done(),
)

///|
struct U29A {
  s : @m.Field[U29A, @m.Id[Slot], @m.Told]
}

///|
let u29_act : @m.Interaction[U29A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => { s: c.arg_id("s", slot.name, @m.anyones()), },
  outcome=@m.done(),
)

///|
struct U58A {
  s : @m.Field[U58A, @m.Id[Slot], @m.Told]
}

///|
let u58_act : @m.Interaction[U58A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.anyones().never_mine((s, me) => {
        ignore(me)
        s[slot.f.state].among([Open])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U58xA {
  s : @m.Field[U58xA, @m.Id[Slot], @m.Told]
}

///|
let u58x_act : @m.Interaction[U58xA, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.anyones().never_mine((s, me) => s[slot.f.owner].equals(me.id())),
    ),
  },
  outcome=@m.done(),
)

///|
struct U59A {
  s : @m.Field[U59A, @m.Id[Slot], @m.Told]
}

///|
let u59_act : @m.Interaction[U59A, Unit, @m.System] = @m.interaction(
  "A",
  who=@m.system,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.anyones().never_mine((s, me) => {
        ignore(s)
        ignore(me)
        @m.lit(true)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U60A {
  b : @m.Field[U60A, @m.Id[Booking], @m.Told]
  s : @m.Field[U60A, @m.Id[Slot], @m.Told]
}

///|
let u60_act : @m.Interaction[U60A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    let b = c.arg_id("b", booking.name, @m.anyones())
    {
      b,
      s: c.arg_id(
        "s",
        slot.name,
        @m.anyones().fits(b, (_, b) => b[booking.f.price].at_least(@m.lit(1))),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct U60xA {
  b : @m.Field[U60xA, @m.Id[Booking], @m.Told]
  s : @m.Field[U60xA, @m.Id[Slot], @m.Told]
}

///|
let u60x_act : @m.Interaction[U60xA, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    let b = c.arg_id("b", booking.name, @m.anyones())
    {
      b,
      s: c.arg_id(
        "s",
        slot.name,
        @m.anyones().fits(b, (s, b) => b[booking.f.slot].equals(s.id())),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct U63A {
  s : @m.Field[U63A, Array[@m.Id[Slot]], @m.Told]
}

///|
let u63_act : @m.Interaction[U63A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => { s: c.arg_ids("s", slot.name, @m.anyones()), },
  outcome=@m.done(),
)

///|
struct U67A {
  s : @m.Field[U67A, @m.Id[Slot], @m.Told]
}

///|
let u67_act : @m.Interaction[U67A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.owner].equals(me.id()) &
        s
        .has(block, x => x[block.f.by.then(user.f.name)].equals(s[slot.f.title]))
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U68A {
  s : @m.Field[U68A, @m.Id[Slot], @m.Told]
}

///|
let u68_act : @m.Interaction[U68A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.owner].equals(me.id()) &
        s
        .has(block, x => {
          x[block.f.of].equals(me.id()) &
          x[block.f.by.then(user.f.name)].equals(s[slot.f.title])
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct U69A {
  s : @m.Field[U69A, @m.Id[Slot], @m.Told]
}

///|
let u69_act : @m.Interaction[U69A, Unit, User] = @m.interaction(
  "A",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        ignore(s)
        ignore(me)
        s[slot.f.owner].equals(me.id()) &
        s
        .has(block, x => {
          x[block.f.of].equals(me.id()) &
          s.has(membership, m => m[membership.f.user].equals(x[block.f.by]))
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct H10Addr {
  tel : @m.Field[H10Addr, @m.Personal[String], @m.Told]
}

///|
struct H10B9 {
  who : @m.Field[H10B9, @m.Id[User], @m.Link]
  a : @m.Field[H10B9, @m.Args[H10Addr], @m.Fixed]
}

///|
let h10_addr : @m.Record[H10Addr] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.personal(@m.text(least=0, most=200))),
})

///|
let h10_b9_pen : @m.Pen[H10B9] = @m.pen(@m.name("B9"), c => {
  who: c.refers("who", user.name),
  a: c.col("a", h10_addr.ty),
})

///|
let h10_b9 : @m.Entity[H10B9] = h10_b9_pen.entity()

///|
struct H11Addr {
  tel : @m.Field[H11Addr, @m.Personal[String], @m.Told]
}

///|
struct H11B9 {
  who : @m.Field[H11B9, @m.Id[User], @m.Link]
  a : @m.Field[H11B9, @m.Args[H11Addr], @m.Fixed]
}

///|
let h11_addr : @m.Record[H11Addr] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.on_record(@m.text(least=0, most=200))),
})

///|
let h11_b9_pen : @m.Pen[H11B9] = @m.pen(@m.name("B9"), c => {
  who: c.refers("who", user.name),
  a: c.col("a", h11_addr.ty),
})

///|
let h11_b9 : @m.Entity[H11B9] = h11_b9_pen.entity()

///|
struct H12Addr {
  tel : @m.Field[H12Addr, @m.Secret[String], @m.Told]
}

///|
struct H12B9 {
  who : @m.Field[H12B9, @m.Id[User], @m.Link]
  a : @m.Field[H12B9, @m.Args[H12Addr], @m.Fixed]
}

///|
let h12_addr : @m.Record[H12Addr] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.secret(@m.text(least=0, most=200))),
})

///|
let h12_b9_pen : @m.Pen[H12B9] = @m.pen(@m.name("B9"), c => {
  who: c.refers("who", user.name),
  a: c.col("a", h12_addr.ty),
})

///|
let h12_b9 : @m.Entity[H12B9] = h12_b9_pen.entity()

///|
struct H14Addr {
  tel : @m.Field[H14Addr, @m.Personal[String], @m.Told]
}

///|
struct H14B9 {
  who : @m.Field[H14B9, @m.Id[User], @m.Link]
  a : @m.Field[H14B9, Array[@m.Args[H14Addr]], @m.Fixed]
}

///|
let h14_addr : @m.Record[H14Addr] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.personal(@m.text(least=0, most=200))),
})

///|
let h14_b9_pen : @m.Pen[H14B9] = @m.pen(@m.name("B9"), c => {
  who: c.refers("who", user.name),
  a: c.col("a", @m.list(h14_addr.ty)),
})

///|
let h14_b9 : @m.Entity[H14B9] = h14_b9_pen.entity()

///|
struct H15Addr {
  tel : @m.Field[H15Addr, @m.Personal[String], @m.Told]
}

///|
struct H15B9 {
  who : @m.Field[H15B9, @m.Id[User], @m.Link]
  a : @m.Field[H15B9, @m.Personal[@m.Args[H15Addr]], @m.Fixed]
}

///|
let h15_addr : @m.Record[H15Addr] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.personal(@m.text(least=0, most=200))),
})

///|
let h15_b9_pen : @m.Pen[H15B9] = @m.pen(@m.name("B9"), c => {
  let who = c.refers("who", user.name)
  { who, a: c.held_by(c.col("a", @m.personal(h15_addr.ty)), who), }
})

///|
let h15_b9 : @m.Entity[H15B9] = h15_b9_pen.entity()

///|
struct Q72bPr {
  to : @m.Field[Q72bPr, @m.Points[User], @m.Told]
}

///|
let q72b_pr : @m.Record[Q72bPr] = @m.record(@m.anyone, c => {
  to: c.arg("to", @m.points_to(user.name, why=" ")),
})

///|
struct Q72bMemo {
  line : @m.Field[Q72bMemo, @m.Args[Q72bPr], @m.Fixed]
}

///|
let q72b_memo_pen : @m.Pen[Q72bMemo] = @m.pen(@m.name("Memo"), c => {
  line: c.col("line", q72b_pr.ty),
})

///|
let q72b_memo : @m.Entity[Q72bMemo] = q72b_memo_pen.entity()

///|
struct Q73cNt {
  a : @m.Field[Q73cNt, String, @m.Told]
}

///|
let q73c_nt : @m.Record[Q73cNt] = @m.record(@m.anyone, c => {
  a: c.arg("a", @m.not_personal(@m.text(least=0, most=200), why=" ")),
})

///|
struct Q73cMemo {
  line : @m.Field[Q73cMemo, @m.Args[Q73cNt], @m.Fixed]
}

///|
let q73c_memo_pen : @m.Pen[Q73cMemo] = @m.pen(@m.name("Memo"), c => {
  line: c.col("line", q73c_nt.ty),
})

///|
let q73c_memo : @m.Entity[Q73cMemo] = q73c_memo_pen.entity()

///|
struct Q69dDo1 {
  t : @m.Field[Q69dDo1, @m.Points[User], @m.Told]
}

///|
let q69d_do1 : @m.Interaction[Q69dDo1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => { t: c.arg("t", @m.points_to(user.name, why="whoever it goes to")), },
  outcome=@m.done(),
)

///|
struct Q69xDo1 {
  t : @m.Field[Q69xDo1, Array[@m.Id[User]], @m.Told]
}

///|
let q69x_do1 : @m.Interaction[Q69xDo1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => { t: c.arg_ids("t", user.name, @m.anyones()), },
  outcome=@m.done(),
)

///|
struct Nl1Do1 {
  b : @m.Field[Nl1Do1, @m.Id[Booking], @m.Told]
}

///|
let nl1_do1 : @m.Interaction[Nl1Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    b: c.arg_id(
      "b",
      booking.name,
      @m.mine((r, me) => {
        r[booking.f.guest].equals(me.id()) &
        person.is_live(r[booking.f.slot.then(slot.f.owner)])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct Nl2Do1 {
  b : @m.Field[Nl2Do1, @m.Id[Booking], @m.Told]
}

///|
let nl2_do1 : @m.Interaction[Nl2Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    b: c.arg_id(
      "b",
      booking.name,
      @m.mine((r, me) => {
        r[booking.f.guest].equals(me.id()) &
        r[booking.f.slot.then(slot.f.owner)].equals(me.id())
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct Nl3Do1 {
  b : @m.Field[Nl3Do1, @m.Id[Booking], @m.Told]
}

///|
let nl3_do1 : @m.Interaction[Nl3Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    b: c.arg_id(
      "b",
      booking.name,
      @m.mine((r, me) => {
        r[booking.f.guest].equals(me.id()) & person.is_live(r[booking.f.guest])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct Nl4Visit9 {
  m : @m.Field[Nl4Visit9, @m.Id[Membership], @m.Link]
  g : @m.Field[Nl4Visit9, @m.Id[User], @m.Link]
}

///|
let nl4_visit9_pen : @m.Pen[Nl4Visit9] = @m.pen(@m.name("Visit9"), c => {
  m: c.refers("m_id", membership.name),
  g: c.refers("g_id", user.name),
})

///|
let nl4_visit9 : @m.Entity[Nl4Visit9] = nl4_visit9_pen.entity()

///|
struct Nl4Do1 {
  b : @m.Field[Nl4Do1, @m.Id[Nl4Visit9], @m.Told]
}

///|
let nl4_do1 : @m.Interaction[Nl4Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    b: c.arg_id(
      "b",
      nl4_visit9.name,
      @m.mine((r, me) => {
        r[nl4_visit9.f.g].equals(me.id()) & teammate.is_live(r[nl4_visit9.f.m])
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct Nl5Card {
  u : @m.Field[Nl5Card, @m.Id[User], @m.Link]
  tel : @m.Field[Nl5Card, String, @m.Fixed]
}

///|
let nl5_card_pen : @m.Pen[Nl5Card] = @m.pen(@m.name("Card"), c => {
  let u = c.refers("u_id", user.name)
  {
    u,
    tel: c.col(
      "tel",
      @m.not_personal(@m.text(least=0, most=200), why="a switchboard"),
    ),
  }
})

///|
let nl5_card : @m.Entity[Nl5Card] = nl5_card_pen.entity()

///|
struct Nl5Do1 {
  a : @m.Field[Nl5Do1, @m.Id[Nl5Card], @m.Told]
  b : @m.Field[Nl5Do1, @m.Id[Nl5Card], @m.Told]
}

///|
let nl5_do1 : @m.Interaction[Nl5Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    let a = c.arg_id(
      "a",
      nl5_card.name,
      @m.mine((r, me) => r[nl5_card.f.u].equals(me.id())),
    )
    {
      a,
      b: c.arg_id(
        "b",
        nl5_card.name,
        @m.mine((r, me) => r[nl5_card.f.u].equals(me.id())).fits(a, (r, o) => {
          r[nl5_card.f.tel].equals(o[nl5_card.f.tel])
        }),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct Nl6Card {
  u : @m.Field[Nl6Card, @m.Id[User], @m.Link]
  tel : @m.Field[Nl6Card, @m.Personal[String], @m.Fixed]
}

///|
let nl6_card_pen : @m.Pen[Nl6Card] = @m.pen(@m.name("Card"), c => {
  let u = c.refers("u_id", user.name)
  {
    u,
    tel: c.held_by(c.col("tel", @m.personal(@m.text(least=0, most=200))), u),
  }
})

///|
let nl6_card : @m.Entity[Nl6Card] = nl6_card_pen.entity()

///|
struct Nl6Do1 {
  a : @m.Field[Nl6Do1, @m.Id[Nl6Card], @m.Told]
  b : @m.Field[Nl6Do1, @m.Id[Nl6Card], @m.Told]
}

///|
let nl6_do1 : @m.Interaction[Nl6Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    let a = c.arg_id(
      "a",
      nl6_card.name,
      @m.mine((r, me) => r[nl6_card.f.u].equals(me.id())),
    )
    {
      a,
      b: c.arg_id(
        "b",
        nl6_card.name,
        @m.mine((r, me) => r[nl6_card.f.u].equals(me.id())).fits(a, (r, o) => {
          r[nl6_card.f.tel].unless_erased(
            t => {
              o[nl6_card.f.tel].unless_erased(v => t.equals(v), if_erased=false)
            },
            if_erased=false,
          )
        }),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct Nl7Do1 {
  a : @m.Field[Nl7Do1, @m.Id[Slot], @m.Told]
  b : @m.Field[Nl7Do1, @m.Id[Booking], @m.Told]
}

///|
let nl7_do1 : @m.Interaction[Nl7Do1, Unit, User] = @m.interaction(
  "Do1",
  who=person,
  c => {
    let a = c.arg_id(
      "a",
      slot.name,
      @m.mine((r, me) => r[slot.f.owner].equals(me.id())),
    )
    {
      a,
      b: c.arg_id(
        "b",
        booking.name,
        @m.mine((r, me) => r[booking.f.guest].equals(me.id())).fits(a, (r, o) => {
          r[booking.f.slot].equals(o.id()) &
          o[slot.f.state].among([SlotState::Open])
        }),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct Nc13xMemo {
  to : @m.Field[Nc13xMemo, @m.Id[User], @m.Link]
  line : @m.Field[Nc13xMemo, @m.Personal[String], @m.Fixed]
}

///|
let nc13x_memo_pen : @m.Pen[Nc13xMemo] = @m.pen(@m.name("Memo"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    line: c.held_by(c.col("line", @m.on_record(@m.text(least=0, most=200))), to),
  }
})

///|
let nc13x_memo : @m.Entity[Nc13xMemo] = nc13x_memo_pen.entity()

///|
struct Nc13xMx {
  tel : @m.Field[Nc13xMx, @m.Personal[String], @m.Told]
  nick : @m.Field[Nc13xMx, @m.Personal[String], @m.Told]
  code : @m.Field[Nc13xMx, @m.Secret[String], @m.Told]
}

///|
let nc13x_mx : @m.Record[Nc13xMx] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.on_record(@m.text(least=0, most=200))),
  nick: c.arg("nick", @m.personal(@m.text(least=0, most=200))),
  code: c.arg(
    "code",
    @m.secret(@m.not_personal(@m.text(least=0, most=200), why="a code")),
  ),
})

///|
struct Nc13xDo2 {
  t : @m.Field[Nc13xDo2, @m.Args[Nc13xMx], @m.Told]
  out : @m.Appends[Nc13xDo2, Nc13xMemo]
}

///|
let nc13x_do2 : @m.Interaction[Nc13xDo2, Unit, User] = @m.interaction(
  "Do2",
  who=person,
  i => { t: i.arg("t", nc13x_mx.ty), out: i.appends(nc13x_memo), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct Nc14xMemo {
  to : @m.Field[Nc14xMemo, @m.Id[User], @m.Link]
  line : @m.Field[Nc14xMemo, @m.Personal[String], @m.Fixed]
}

///|
let nc14x_memo_pen : @m.Pen[Nc14xMemo] = @m.pen(@m.name("Memo"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    line: c.held_by(c.col("line", @m.personal(@m.text(least=0, most=200))), to),
  }
})

///|
let nc14x_memo : @m.Entity[Nc14xMemo] = nc14x_memo_pen.entity()

///|
struct Nc14xMx {
  tel : @m.Field[Nc14xMx, @m.Personal[String], @m.Told]
  nick : @m.Field[Nc14xMx, @m.Personal[String], @m.Told]
  code : @m.Field[Nc14xMx, @m.Secret[String], @m.Told]
}

///|
let nc14x_mx : @m.Record[Nc14xMx] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.on_record(@m.text(least=0, most=200))),
  nick: c.arg("nick", @m.personal(@m.text(least=0, most=200))),
  code: c.arg(
    "code",
    @m.secret(@m.not_personal(@m.text(least=0, most=200), why="a code")),
  ),
})

///|
struct Nc14xDo2 {
  t : @m.Field[Nc14xDo2, @m.Args[Nc14xMx], @m.Told]
  out : @m.Appends[Nc14xDo2, Nc14xMemo]
}

///|
let nc14x_do2 : @m.Interaction[Nc14xDo2, Unit, User] = @m.interaction(
  "Do2",
  who=person,
  i => { t: i.arg("t", nc14x_mx.ty), out: i.appends(nc14x_memo), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct Nc15Memo {
  to : @m.Field[Nc15Memo, @m.Id[User], @m.Link]
  line : @m.Field[Nc15Memo, @m.Personal[String], @m.Fixed]
}

///|
let nc15_memo_pen : @m.Pen[Nc15Memo] = @m.pen(@m.name("Memo"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    line: c.held_by(c.col("line", @m.personal(@m.text(least=0, most=200))), to),
  }
})

///|
let nc15_memo : @m.Entity[Nc15Memo] = nc15_memo_pen.entity()

///|
struct Nc15Mx {
  tel : @m.Field[Nc15Mx, @m.Personal[String], @m.Told]
  nick : @m.Field[Nc15Mx, @m.Personal[String], @m.Told]
  code : @m.Field[Nc15Mx, @m.Secret[String], @m.Told]
}

///|
let nc15_mx : @m.Record[Nc15Mx] = @m.record(@m.anyone, c => {
  tel: c.arg("tel", @m.on_record(@m.text(least=0, most=200))),
  nick: c.arg("nick", @m.personal(@m.text(least=0, most=200))),
  code: c.arg(
    "code",
    @m.secret(@m.not_personal(@m.text(least=0, most=200), why="a code")),
  ),
})

///|
struct Nc15Do2 {
  t : @m.Field[Nc15Do2, @m.Args[Nc15Mx], @m.Told]
  out : @m.Appends[Nc15Do2, Nc15Memo]
}

///|
let nc15_do2 : @m.Interaction[Nc15Do2, Unit, User] = @m.interaction(
  "Do2",
  who=person,
  i => { t: i.arg("t", nc15_mx.ty), out: i.appends(nc15_memo), },
  outcome=@m.done(),
  decide=(_, _, _) => [],
)

///|
struct E03Pass {
  on : @m.Field[E03Pass, @m.Id[Booking], @m.Link]
  to : @m.Field[E03Pass, @m.Id[User], @m.Link]
  until : @m.Field[E03Pass, @m.Time, @m.Fixed]
}

///|
let e03_pass_pen : @m.Pen[E03Pass] = @m.pen(@m.name("Pass"), c => {
  on: c.refers("on", booking.name),
  to: c.refers("to", user.name),
  until: c.col("until", @m.time),
})

///|
let e03_pass : @m.Entity[E03Pass] = e03_pass_pen.entity()

///|
struct E03A {
  s : @m.Field[E03A, @m.Id[Booking], @m.Told]
}

///|
let e03_actdo : @m.Interaction[E03A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b.has(e03_pass, p => {
          p[e03_pass.f.on].equals(b.id()) &
          p[e03_pass.f.to].equals(me.id()) &
          p[e03_pass.f.until].more(b.now())
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct E04Doc {
  step : @m.Field[E04Doc, Int64, @m.Mutable]
}

///|
let e04_doc_pen : @m.Pen[E04Doc] = @m.pen(@m.name("Doc"), c => {
  step: c.mutable("step", @m.int),
})

///|
let e04_doc : @m.Entity[E04Doc] = e04_doc_pen.entity()

///|
struct E04Turn {
  of : @m.Field[E04Turn, @m.Id[E04Doc], @m.Link]
  who : @m.Field[E04Turn, @m.Id[User], @m.Link]
  at : @m.Field[E04Turn, Int64, @m.Fixed]
}

///|
let e04_turn_pen : @m.Pen[E04Turn] = @m.pen(@m.name("Turn"), c => {
  of: c.refers("doc", e04_doc.name),
  who: c.refers("who", user.name),
  at: c.col("at", @m.int),
})

///|
let e04_turn : @m.Entity[E04Turn] = e04_turn_pen.entity()

///|
struct E04A {
  s : @m.Field[E04A, @m.Id[E04Doc], @m.Told]
}

///|
let e04_actdo : @m.Interaction[E04A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      e04_doc.name,
      @m.mine((d, me) => {
        d.has(e04_turn, t => {
          t[e04_turn.f.of].equals(d.id()) &
          t[e04_turn.f.who].equals(me.id()) &
          t[e04_turn.f.at].equals(d[e04_doc.f.step])
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
let u54_c_ : @m.Condition[Slot] = @m.condition("fresh", of=slot, s => {
  s[slot.f.state].among([Open])
})

///|
let u54_c2 : @m.Condition[Slot] = @m.condition("fresh", of=slot, s => {
  s[slot.f.state].among([Draft])
})

///|
struct U54A {
  s : @m.Field[U54A, @m.Id[Slot], @m.Told]
}

///|
let u54_actdo : @m.Interaction[U54A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s[slot.f.owner].equals(me.id()) & s.holds(u54_c_) & s.holds(u54_c2)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
let n01_c_ : @m.Condition[Slot] = @m.condition("fresh", of=slot, s => {
  s[slot.f.state].among([Open])
})

///|
struct N01A {
  s : @m.Field[N01A, @m.Id[Booking], @m.Told]
}

///|
let n01_actdo : @m.Interaction[N01A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b[booking.f.guest].equals(me.id()) &
        b.holds_at(booking.f.slot, n01_c_) &
        b.has(slot, s => s[slot.f.owner].equals(me.id()) & s.holds(n01_c_))
      }),
    ),
  },
  outcome=@m.done(),
)

///|
let n02_c_ : @m.Condition[Slot] = @m.condition("counts", of=slot, s => {
  person.is_live(s[slot.f.owner])
})

///|
struct N02A {
  s : @m.Field[N02A, @m.Id[Slot], @m.Told]
}

///|
let n02_actdo : @m.Interaction[N02A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => s[slot.f.owner].equals(me.id()) & s.holds(n02_c_)),
    ),
  },
  outcome=@m.done(),
)

///|
struct N03A {
  s : @m.Field[N03A, @m.Personal[String], @m.Told]
}

///|
let n03_actdo : @m.Interaction[N03A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg(
      "s",
      @m.personal(
        @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
      ),
    ),
  },
  outcome=@m.done(),
)

///|
struct N04A {
  s : @m.Field[N04A, String, @m.Told]
}

///|
let n04_actdo : @m.Interaction[N04A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => { s: c.arg("s", @m.not_personal(@m.text(least=0, most=200), why=" ")), },
  outcome=@m.done(),
)

///|
struct N05A {
  s : @m.Field[N05A, @m.Points[User], @m.Told]
}

///|
let n05_actdo : @m.Interaction[N05A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => { s: c.arg("s", @m.points_to(user.name, why="")), },
  outcome=@m.done(),
)

///|
struct N06Ticket {
  on : @m.Field[N06Ticket, @m.Id[Slot], @m.Link]
  code : @m.Field[N06Ticket, String, @m.Fixed]
  pin : @m.Field[N06Ticket, @m.Secret[String], @m.Fixed]
}

///|
let n06_ticket_pen : @m.Pen[N06Ticket] = @m.pen(@m.name("Ticket"), c => {
  on: c.refers("on_id", slot.name),
  code: c.col(
    "code",
    @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
  ),
  pin: c.col(
    "pin",
    @m.secret(
      @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
    ),
  ),
})

///|
let n06_ticket : @m.Entity[N06Ticket] = n06_ticket_pen.entity()

///|
struct N06A {
  s : @m.Field[N06A, @m.Id[N06Ticket], @m.Told]
  code : @m.Field[N06A, @m.Secret[String], @m.Told]
}

///|
let n06_actdo : @m.Interaction[N06A, Unit, @m.Anyone] = @m.interaction(
  "Do",
  who=@m.anyone,
  i => {
    let code = i.arg("code", @m.secret(@m.text(least=0, most=200)))
    {
      code,
      s: i.arg_id("s", n06_ticket.name, @m.by_code(n06_ticket.f.pin, code)),
    }
  },
  outcome=@m.done(),
)

///|
struct N07Ticket {
  on : @m.Field[N07Ticket, @m.Id[Slot], @m.Link]
  code : @m.Field[N07Ticket, String, @m.Fixed]
  pin : @m.Field[N07Ticket, @m.Secret[String], @m.Fixed]
}

///|
let n07_ticket_pen : @m.Pen[N07Ticket] = @m.pen(@m.name("Ticket"), c => {
  on: c.refers("on_id", slot.name),
  code: c.col(
    "code",
    @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
  ),
  pin: c.col(
    "pin",
    @m.secret(
      @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
    ),
  ),
})

///|
let n07_ticket : @m.Entity[N07Ticket] = n07_ticket_pen.entity()

///|
struct N07A {
  s : @m.Field[N07A, @m.Id[N07Ticket], @m.Told]
  code : @m.Field[N07A, String, @m.Told]
}

///|
let n07_actdo : @m.Interaction[N07A, Unit, @m.Anyone] = @m.interaction(
  "Do",
  who=@m.anyone,
  i => {
    let code = i.arg(
      "code",
      @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
    )
    {
      code,
      s: i.arg_id("s", n07_ticket.name, @m.by_code(n07_ticket.f.code, code)),
    }
  },
  outcome=@m.done(),
)

///|
struct N08Ticket {
  on : @m.Field[N08Ticket, @m.Id[Slot], @m.Link]
  code : @m.Field[N08Ticket, String, @m.Fixed]
  pin : @m.Field[N08Ticket, @m.Secret[String], @m.Fixed]
}

///|
let n08_ticket_pen : @m.Pen[N08Ticket] = @m.pen(@m.name("Ticket"), c => {
  on: c.refers("on_id", slot.name),
  code: c.col(
    "code",
    @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
  ),
  pin: c.col(
    "pin",
    @m.secret(
      @m.not_personal(@m.text(least=0, most=200), why="made by the system"),
    ),
  ),
})

///|
let n08_ticket : @m.Entity[N08Ticket] = n08_ticket_pen.entity()

///|
struct N08A {
  s : @m.Field[N08A, @m.Id[N08Ticket], @m.Told]
  code : @m.Field[N08A, @m.Secret[String], @m.Told]
}

///|
let n08_actdo : @m.Interaction[N08A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  i => {
    let code = i.arg("code", @m.secret(@m.text(least=0, most=200)))
    {
      code,
      s: i.arg_id(
        "s",
        n08_ticket.name,
        @m.by_code(n08_ticket.f.pin, code).never_mine((t, me) => {
          t[n08_ticket.f.on.then(slot.f.owner)].equals(me.id())
        }),
      ),
    }
  },
  outcome=@m.done(),
)

///|
struct N09Doc {
  by : @m.Field[N09Doc, @m.Id[User]?, @m.Link]
  n : @m.Field[N09Doc, Int64?, @m.Mutable]
}

///|
let n09_doc_pen : @m.Pen[N09Doc] = @m.pen(@m.name("Doc"), c => {
  by: c.refers_opt("by_id", user.name),
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let n09_doc : @m.Entity[N09Doc] = n09_doc_pen.entity()

///|
struct N09A {
  s : @m.Field[N09A, @m.Id[N09Doc], @m.Told]
}

///|
let n09_actdo : @m.Interaction[N09A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      n09_doc.name,
      @m.mine((d, me) => {
        d[n09_doc.f.by].known(x => x.equals(me.id()), if_none=false)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N10Doc {
  by : @m.Field[N10Doc, @m.Id[User]?, @m.Link]
  n : @m.Field[N10Doc, Int64?, @m.Mutable]
}

///|
let n10_doc_pen : @m.Pen[N10Doc] = @m.pen(@m.name("Doc"), c => {
  by: c.refers_opt("by_id", user.name),
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let n10_doc : @m.Entity[N10Doc] = n10_doc_pen.entity()

///|
struct N10A {
  s : @m.Field[N10A, @m.Id[N10Doc], @m.Told]
}

///|
let n10_actdo : @m.Interaction[N10A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      n10_doc.name,
      @m.mine((d, me) => {
        d[n10_doc.f.by].known(x => x.equals(me.id()), if_none=true)
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N11Doc {
  by : @m.Field[N11Doc, @m.Id[User]?, @m.Link]
  n : @m.Field[N11Doc, Int64?, @m.Mutable]
}

///|
let n11_doc_pen : @m.Pen[N11Doc] = @m.pen(@m.name("Doc"), c => {
  by: c.refers_opt("by_id", user.name),
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let n11_doc : @m.Entity[N11Doc] = n11_doc_pen.entity()

///|
struct N11A {
  s : @m.Field[N11A, @m.Id[N11Doc], @m.Told]
}

///|
let n11_actdo : @m.Interaction[N11A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      n11_doc.name,
      @m.mine((d, me) => {
        d[n11_doc.f.by]
        .known(x => x.equals(me.id()).negate(), if_none=true)
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N12Doc {
  by : @m.Field[N12Doc, @m.Id[User]?, @m.Link]
  n : @m.Field[N12Doc, Int64?, @m.Mutable]
}

///|
let n12_doc_pen : @m.Pen[N12Doc] = @m.pen(@m.name("Doc"), c => {
  by: c.refers_opt("by_id", user.name),
  n: c.mutable("n", @m.opt(@m.int)),
})

///|
let n12_doc : @m.Entity[N12Doc] = n12_doc_pen.entity()

///|
struct N12A {
  s : @m.Field[N12A, @m.Id[N12Doc], @m.Told]
}

///|
let n12_actdo : @m.Interaction[N12A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      n12_doc.name,
      @m.mine((d, me) => {
        d[n12_doc.f.by].known(x => x.equals(me.id()), if_none=false).negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N13A {
  s : @m.Field[N13A, @m.Id[Booking], @m.Told]
}

///|
let n13_actdo : @m.Interaction[N13A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b[booking.f.guest].equals(me.id()) |
        b[booking.f.slot.then(slot.f.owner)].equals(me.id())
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N14Seat {
  on : @m.Field[N14Seat, @m.Id[Slot], @m.Link]
  who : @m.Field[N14Seat, @m.Id[User], @m.Link]
  row : @m.Field[N14Seat, Int64, @m.Mutable]
}

///|
let n14_seat_pen : @m.Pen[N14Seat] = @m.pen(
  @m.name("Seat"),
  c => {
    on: c.refers("on_id", slot.name),
    who: c.refers("who_id", user.name),
    row: c.mutable("row", @m.int),
  },
  keys=c => [@m.key([c.on.col(), c.row.col()], or_refuse=nope)],
)

///|
let n14_seat : @m.Entity[N14Seat] = n14_seat_pen.entity()

///|
struct N14A {
  s : @m.Field[N14A, @m.Id[Slot], @m.Told]
}

///|
let n14_actdo : @m.Interaction[N14A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s.has(n14_seat, x => {
          x[n14_seat.f.on].equals(s.id()) &
          x[n14_seat.f.who].equals(me.id()) &
          x[n14_seat.f.row].equals(@m.lit(3L))
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N15Seat {
  on : @m.Field[N15Seat, @m.Id[Slot], @m.Link]
  who : @m.Field[N15Seat, @m.Id[User], @m.Link]
  row : @m.Field[N15Seat, Int64, @m.Mutable]
}

///|
let n15_seat_pen : @m.Pen[N15Seat] = @m.pen(
  @m.name("Seat"),
  c => {
    on: c.refers("on_id", slot.name),
    who: c.refers("who_id", user.name),
    row: c.mutable("row", @m.int),
  },
  keys=c => [@m.key([c.on.col(), c.who.col()], or_refuse=nope)],
)

///|
let n15_seat : @m.Entity[N15Seat] = n15_seat_pen.entity()

///|
struct N15A {
  s : @m.Field[N15A, @m.Id[Slot], @m.Told]
}

///|
let n15_actdo : @m.Interaction[N15A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s.has(n15_seat, x => {
          x[n15_seat.f.on].equals(s.id()) & x[n15_seat.f.who].equals(me.id())
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N16Seat {
  on : @m.Field[N16Seat, @m.Id[Slot], @m.Link]
  who : @m.Field[N16Seat, @m.Id[User], @m.Link]
  row : @m.Field[N16Seat, Int64, @m.Mutable]
}

///|
let n16_seat_pen : @m.Pen[N16Seat] = @m.pen(
  @m.name("Seat"),
  c => {
    on: c.refers("on_id", slot.name),
    who: c.refers("who_id", user.name),
    row: c.mutable("row", @m.int),
  },
  keys=c => [@m.key([c.on.col(), c.row.col()], or_refuse=nope)],
)

///|
let n16_seat : @m.Entity[N16Seat] = n16_seat_pen.entity()

///|
struct N16A {
  s : @m.Field[N16A, @m.Id[Slot], @m.Told]
}

///|
let n16_actdo : @m.Interaction[N16A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s.has(n16_seat, x => {
          x[n16_seat.f.on].equals(s.id()) & x[n16_seat.f.who].equals(me.id())
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N17A {
  s : @m.Field[N17A, @m.Id[Booking], @m.Told]
}

///|
let n17_actdo : @m.Interaction[N17A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b.has(slot, s => {
          s.id().equals(b[booking.f.slot]) & s[slot.f.owner].equals(me.id())
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N18A {
  s : @m.Field[N18A, @m.Id[Booking], @m.Told]
}

///|
let n18_actdo : @m.Interaction[N18A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b.has(slot, s => {
          s.id().equals(b[booking.f.slot]) &
          b.has(block, x => {
            x[block.f.by].equals(s[slot.f.owner]) &
            x[block.f.of].equals(me.id())
          })
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N19A {
  s : @m.Field[N19A, @m.Id[Slot], @m.Told]
}

///|
let n19_actdo : @m.Interaction[N19A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s.has(membership, x => x[membership.f.user].equals(s[slot.f.owner])) &
        s.has(membership, x => {
          x[membership.f.user].equals(me.id()) &
          x[membership.f.user].equals(s[slot.f.owner])
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N20Bar {
  by : @m.Field[N20Bar, @m.Id[User], @m.Link]
  n : @m.Field[N20Bar, Int64, @m.Derived]
}

///|
let n20_bar_pen : @m.Pen[N20Bar] = @m.pen(@m.name("Bar"), c => {
  by: c.refers("by_id", user.name),
  n: c.derived("n", @m.int),
})

///|
let n20_bar : @m.Entity[N20Bar] = n20_bar_pen.entity()

///|
struct N20Dot {
  on : @m.Field[N20Dot, @m.Id[N20Bar], @m.Link]
}

///|
let n20_dot_pen : @m.Pen[N20Dot] = @m.pen(@m.name("Dot"), c => {
  on: c.refers("on_id", @m.name("Bar")),
})

///|
let n20_dot : @m.Entity[N20Dot] = n20_dot_pen.entity()

///|
struct N20A {
  s : @m.Field[N20A, @m.Id[Slot], @m.Told]
}

///|
let n20_actdo : @m.Interaction[N20A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s[slot.f.owner].equals(me.id()) &
        s
        .has(n20_bar, x => {
          x[n20_bar.f.by].equals(me.id()) & x[n20_bar.f.n].more(@m.lit(0L))
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N21A {
  s : @m.Field[N21A, @m.Id[Slot], @m.Told]
}

///|
let n21_actdo : @m.Interaction[N21A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s[slot.f.owner].equals(me.id()) &
        s.has(block, x => x[block.f.of].equals(me.id())).equals(@m.lit(true))
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N22A {
  s : @m.Field[N22A, @m.Id[Slot], @m.Told]
}

///|
let n22_actdo : @m.Interaction[N22A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.mine((s, me) => {
        s
        .has(block, x => {
          x[block.f.of].equals(me.id()) & x[block.f.by].equals(s[slot.f.owner])
        })
        .negate()
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N23A {
  s : @m.Field[N23A, @m.Id[Slot], @m.Told]
}

///|
let n23_actdo : @m.Interaction[N23A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      slot.name,
      @m.anyones().never_mine((s, me) => {
        s.has(block, x => {
          x[block.f.of].equals(me.id()) & x[block.f.by].equals(s[slot.f.owner])
        })
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N24A {
  s : @m.Field[N24A, @m.Id[Booking], @m.Told]
}

///|
let n24_actdo : @m.Interaction[N24A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    s: c.arg_id(
      "s",
      booking.name,
      @m.mine((b, me) => {
        b[booking.f.guest].equals(me.id()) &
        (
          b[booking.f.slot.then(slot.f.state)].among([Open]) |
          (
            b[booking.f.slot.then(slot.f.state)].among([Draft]) &
            b[booking.f.price].at_least(@m.lit(1))
          )
        )
      }),
    ),
  },
  outcome=@m.done(),
)

///|
struct N25A {
  s : @m.Field[N25A, @m.Id[Slot], @m.Told]
  b : @m.Field[N25A, @m.Id[Booking]?, @m.Told]
}

///|
let n25_actdo : @m.Interaction[N25A, Unit, User] = @m.interaction(
  "Do",
  who=person,
  c => {
    let s = c.arg_id("s", slot.name, @m.anyones())
    {
      s,
      b: c.arg_id_opt(
        "b",
        booking.name,
        @m.mine((b, me) => b[booking.f.guest].equals(me.id())).fits(s, (b, s) => {
          b[booking.f.slot].equals(s.id()) &
          s[slot.f.owner].equals(b[booking.f.guest]).negate()
        }),
      ),
    }
  },
  outcome=@m.done(),
)

///|
let named : Array[Example] = [
  {
    id: "u18",
    about: "said to be his own, and only its state is asked",
    modules: [@m.module_("m", [u18_act.part()])],
    refused: [
      "C30 A.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "u19",
    about: "his own, or open",
    modules: [@m.module_("m", [u19_act.part()])],
    refused: [
      "C30 A.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "u20",
    about: "his own by a name and not by an id",
    modules: [@m.module_("m", [u20_act.part()])],
    refused: [
      "C30 A.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "u21",
    about: "his own, asked by somebody not signed in",
    modules: [@m.module_("m", [u21_act.part()])],
    refused: [
      "C30 A.s: asked by anyone, who has nothing of his own: mine and never_mine cannot be used",
    ],
    listed: [],
  },
  {
    id: "u22",
    about: "his own, asked by the system",
    modules: [@m.module_("m", [u22_act.part()])],
    refused: [
      "C30 A.s: asked by system, who has nothing of his own: mine and never_mine cannot be used",
    ],
    listed: [],
  },
  {
    id: "u23",
    about: "his own, and he is not blocked",
    modules: [@m.module_("m", [u23_act.part()])],
    refused: [],
    listed: [
      "A <- person", "  s: Slot, his own, else not_found", "    by mine:", "      - owner = me.id",
      "      - not has(Block x1: (x1.by = owner and x1.of_id = me.id))", "    locks: guards the set Block within by, anchor User, looks at by, of_id; Slot key share; User share",
      "not_found: A.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "u23x",
    about: "tied to him by a row of another table",
    modules: [@m.module_("m", [u23x_act.part()])],
    refused: [],
    listed: [
      "A <- person", "  s: Slot, his own, else not_found", "    by mine: has(Membership x1: (x1.user_id = me.id and owner = x1.user_id))",
      "    locks: Membership one matching row, lowest id, still that one; Membership key share; Slot key share",
      "not_found: A.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "u24",
    about: "the row of the other table is not tied to this one",
    modules: [@m.module_("m", [u24_act.part()])],
    refused: [
      "C30 A.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "u25",
    about: "no way at all",
    modules: [@m.module_("m", [u25_act.part()])],
    refused: ["C30 A.s: no way is given: nobody is tied to it"],
    listed: [],
  },
  {
    id: "u26",
    about: "two ways with one name",
    modules: [@m.module_("m", [u26_act.part()])],
    refused: ["C30 A.s, guest: this way is given twice"],
    listed: [],
  },
  {
    id: "u27x",
    about: "two ways",
    modules: [@m.module_("m", [u27x_act.part()])],
    refused: [],
    listed: [
      "A <- person", "  s: Booking, his own, else not_found", "    by guest: guest = me.id",
      "    by owner: slot_id.owner = me.id", "    locks: Booking key share; Slot key share",
      "not_found: A.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "u29",
    about: "anybody's",
    modules: [@m.module_("m", [u29_act.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  A.s: Slot", "A <- person",
      "  s: Slot, anyone's",
    ],
  },
  {
    id: "u58",
    about: "not his own, and not which are",
    modules: [@m.module_("m", [u58_act.part()])],
    refused: [
      "C30 A.s, never_mine: does not say which ones are his own: it needs an equality that leads to his id",
    ],
    listed: [],
  },
  {
    id: "u58x",
    about: "not his own",
    modules: [@m.module_("m", [u58x_act.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  A.s: Slot", "A <- person",
      "  s: Slot, anyone's, else not_found", "    never: owner = me.id", "    locks: Slot key share",
      "not_found: A.s: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "u59",
    about: "not his own, asked by the system",
    modules: [@m.module_("m", [u59_act.part()])],
    refused: [
      "C30 A.s, never_mine: does not say which ones are his own: it needs an equality that leads to his id",
      "C30 A.s: asked by system, who has nothing of his own: mine and never_mine cannot be used",
    ],
    listed: [],
  },
  {
    id: "u60",
    about: "fits another item, and never looks at it",
    modules: [@m.module_("m", [u60_act.part()])],
    refused: ["C30 A.s, fits: never looks at b: it has to tie this row to it"],
    listed: [],
  },
  {
    id: "u60x",
    about: "fits another item",
    modules: [@m.module_("m", [u60x_act.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  A.b: Booking", "  A.s: Slot",
      "A <- person", "  b: Booking, anyone's", "  s: Slot, anyone's, else not_found",
      "    fits $b: has(Booking x1: (x1.id = $b and x1.slot_id = id))", "    locks: Booking key share; Slot key share",
      "not_found: A.s: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "u63",
    about: "several rows",
    modules: [@m.module_("m", [u63_act.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  A.s: Slot", "A <- person",
      "  s: each Slot, anyone's",
    ],
  },
  {
    id: "u67",
    about: "there is none, and not in which set",
    modules: [@m.module_("m", [u67_act.part()])],
    refused: [
      "C30 A.s, mine: asks that there is no Block and does not say within which set: it needs an equality that ties one of its references to this row, to a row on the way, or to him",
      "C30 A.s, mine: asks that there is no Block, which may only go by the columns of Block itself: the anchor row does not guard a row read one step further",
    ],
    listed: [],
  },
  {
    id: "u68",
    about: "there is none, by a row one step further",
    modules: [@m.module_("m", [u68_act.part()])],
    refused: [
      "C30 A.s, mine: asks that there is no Block, which may only go by the columns of Block itself: the anchor row does not guard a row read one step further",
    ],
    listed: [],
  },
  {
    id: "u69",
    about: "there is none, by a row of yet another table",
    modules: [@m.module_("m", [u69_act.part()])],
    refused: [
      "C30 A.s, mine: asks that there is no Block, which may only go by the columns of Block itself: the anchor row does not guard a row read one step further",
    ],
    listed: [],
  },
  {
    id: "h10",
    about: "a record with personal data as a column",
    modules: [@m.module_("m", [h10_b9.part()])],
    refused: [
      "C18 B9.a: holds personal data inside, and the column as a whole is not marked: write personal(the whole type), and say whose it is with held_by",
    ],
    listed: [],
  },
  {
    id: "h11",
    about: "a record with something on record as a column",
    modules: [@m.module_("m", [h11_b9.part()])],
    refused: [
      "C18 B9.a: holds personal data inside, and the column as a whole is not marked: write personal(the whole type), and say whose it is with held_by",
    ],
    listed: [],
  },
  {
    id: "h12",
    about: "a record with a secret as a column",
    modules: [@m.module_("m", [h12_b9.part()])],
    refused: [],
    listed: [
      "B9.a secret record(tel secret text(0..200))   [has no owner: nobody can see it]",
      "B9.who id -> User   [points at User and is not stamped: see who fills it in]",
      "== nobody has said whether it is personal", "B9.a: free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
    ],
  },
  {
    id: "h14",
    about: "a list of records with personal data as a column",
    modules: [@m.module_("m", [h14_b9.part()])],
    refused: [
      "C18 B9.a: holds personal data inside, and the column as a whole is not marked: write personal(the whole type), and say whose it is with held_by",
    ],
    listed: [],
  },
  {
    id: "h15",
    about: "a record that is personal as a whole",
    modules: [@m.module_("m", [h15_b9.part()])],
    refused: [],
    listed: [
      "B9.a record(tel text(0..200) personal) personal of User(who)", "B9.who id -> User   [points at User and is not stamped: see who fills it in]",
    ],
  },
  {
    id: "q72b",
    about: "a changing reference in a record, with an empty reason",
    modules: [@m.module_("m", [q72b_memo.part()])],
    refused: [],
    listed: [
      "Memo.line record(to points -> User), and NO REASON is given", "== let through, and why",
      "Memo.line.to: it points at a User by a reference that can change, and no row tells that it has, and NO REASON is given",
    ],
  },
  {
    id: "q73c",
    about: "not personal in a record, with an empty reason",
    modules: [@m.module_("m", [q73c_memo.part()])],
    refused: [],
    listed: [
      "Memo.line record(a text(0..200) not personal (NO REASON is given)) not personal (NO REASON is given)",
      "== let through, and why", "Memo.line.a: it is said not to be personal, and NO REASON is given",
    ],
  },
  {
    id: "q69d",
    about: "takes a changing reference",
    modules: [@m.module_("m", [q69d_do1.part()])],
    refused: [
      "C30 Do1.t: names a row and does not say whose it may be, and person asks: use arg_id. A payload does not take a mutable reference: take the id of the row",
    ],
    listed: [],
  },
  {
    id: "q69x",
    about: "several rows of anybody's",
    modules: [@m.module_("m", [q69x_do1.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do1.t: User", "Do1 <- person",
      "  t: each User, anyone's",
    ],
  },
  {
    id: "nl1",
    about: "his own, and the owner along the way still counts",
    modules: [@m.module_("m", [nl1_do1.part()])],
    refused: [],
    listed: [
      "Do1 <- person", "  b: Booking, his own, else not_found", "    by mine:", "      - guest = me.id",
      "      - person.is_live(slot_id.owner)", "    locks: Booking key share; Slot share; User share",
      "not_found: Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl2",
    about: "tied to him twice",
    modules: [@m.module_("m", [nl2_do1.part()])],
    refused: [],
    listed: [
      "Do1 <- person", "  b: Booking, his own, else not_found", "    by mine:", "      - guest = me.id",
      "      - slot_id.owner = me.id", "    locks: Booking key share; Slot key share",
      "not_found: Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl3",
    about: "his own, and he still counts",
    modules: [@m.module_("m", [nl3_do1.part()])],
    refused: [],
    listed: [
      "Do1 <- person", "  b: Booking, his own, else not_found", "    by mine:", "      - guest = me.id",
      "      - person.is_live(guest)", "    locks: Booking key share; User share",
      "not_found: Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl4",
    about: "his own, and a teammate still counts",
    modules: [@m.module_("m", [nl4_visit9.part(), nl4_do1.part()])],
    refused: [],
    listed: [
      "Visit9.g_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Visit9.m_id id -> Membership   [points at Membership and is not stamped: see who fills it in]",
      "Do1 <- person", "  b: Visit9, his own, else not_found", "    by mine:", "      - g_id = me.id",
      "      - teammate.is_live(m_id)", "    locks: Membership share; Team share; User share; Visit9 key share",
      "not_found: Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl5",
    about: "fits another by a column that never changes",
    modules: [@m.module_("m", [nl5_card.part(), nl5_do1.part()])],
    refused: [],
    listed: [
      "Card.tel text(0..200) not personal (\"a switchboard\")", "Card.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do1 <- person", "  a: Card, his own, else not_found", "    by mine: u_id = me.id",
      "    locks: Card key share", "  b: Card, his own, else not_found", "    by mine: u_id = me.id",
      "    fits $a: has(Card x1: (x1.id = $a and tel = x1.tel))", "    locks: Card key share",
      "not_found:", "  Do1.a: there is no such row, or it is not his own; the answer is the same for both",
      "  Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl6",
    about: "fits another by personal data",
    modules: [@m.module_("m", [nl6_card.part(), nl6_do1.part()])],
    refused: [],
    listed: [
      "Card.tel text(0..200) personal of User(u_id)", "Card.u_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do1 <- person", "  a: Card, his own, else not_found", "    by mine: u_id = me.id",
      "    locks: Card key share", "  b: Card, his own, else not_found", "    by mine: u_id = me.id",
      "    fits $a: has(Card x1: (x1.id = $a and tel = x1.tel (if erased: no)))",
      "    locks: Card share", "not_found:", "  Do1.a: there is no such row, or it is not his own; the answer is the same for both",
      "  Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nl7",
    about: "fits another by its id and its state",
    modules: [@m.module_("m", [nl7_do1.part()])],
    refused: [],
    listed: [
      "Do1 <- person", "  a: Slot, his own, else not_found", "    by mine: owner = me.id",
      "    locks: Slot key share", "  b: Booking, his own, else not_found", "    by mine: guest = me.id",
      "    fits $a: has(Slot x1: (x1.id = $a and slot_id = x1.id and x1.state in ('open')))",
      "    locks: Booking key share; Slot share", "not_found:", "  Do1.a: there is no such row, or it is not his own; the answer is the same for both",
      "  Do1.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "nc13x",
    about: "a record of three items with different marks",
    modules: [@m.module_("m", [nc13x_memo.part(), nc13x_do2.part()])],
    refused: [],
    listed: [
      "Memo.line text(0..200) personal, on_record of User(to_id)", "Memo.to_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do2 <- person", "  appends: Memo", "== let through, and why", "Do2.t.code: it is said not to be personal, because \"a code\"",
      "== declared, and NOT TOLD HERE YET", "Do2: a decision (decide=)",
    ],
  },
  {
    id: "nc14x",
    about: "the same, next to personal data of its own",
    modules: [@m.module_("m", [nc14x_memo.part(), nc14x_do2.part()])],
    refused: [],
    listed: [
      "Memo.line text(0..200) personal of User(to_id)", "Memo.to_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do2 <- person", "  appends: Memo", "== let through, and why", "Do2.t.code: it is said not to be personal, because \"a code\"",
      "== declared, and NOT TOLD HERE YET", "Do2: a decision (decide=)",
    ],
  },
  {
    id: "nc15",
    about: "the same",
    modules: [@m.module_("m", [nc15_memo.part(), nc15_do2.part()])],
    refused: [],
    listed: [
      "Memo.line text(0..200) personal of User(to_id)", "Memo.to_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do2 <- person", "  appends: Memo", "== let through, and why", "Do2.t.code: it is said not to be personal, because \"a code\"",
      "== declared, and NOT TOLD HERE YET", "Do2: a decision (decide=)",
    ],
  },
  {
    id: "e03",
    about: "a row that lets him, until some time",
    modules: [@m.module_("m", [e03_pass.part(), e03_actdo.part()])],
    refused: [],
    listed: [
      "Pass.to id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine: has(Pass x1: (x1.on = id and x1.to = me.id and now < x1.until))",
      "    locks: Pass one matching row, lowest id, still that one; Booking key share; Pass key share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "e04",
    about: "a row that lets him while it is his turn",
    modules: [
      @m.module_("m", [e04_doc.part(), e04_turn.part(), e04_actdo.part()]),
    ],
    refused: [],
    listed: [
      "Turn.who id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Doc, his own, else not_found", "    by mine: has(Turn x1: (x1.doc = id and x1.who = me.id and x1.at = step))",
      "    locks: Turn one matching row, lowest id, still that one; Doc share; Turn key share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "u54",
    about: "two conditions with one name",
    modules: [@m.module_("m", [u54_actdo.part()])],
    refused: ["C2 fresh: two different conditions have this name: rename one"],
    listed: [],
  },
  {
    id: "n01",
    about: "one condition with a name, on two rows",
    modules: [@m.module_("m", [n01_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine:", "      - guest = me.id",
      "      - slot_id is <fresh>", "      - has(Slot x1: (x1.owner = me.id and x1 is <fresh>))",
      "    locks: Slot one matching row, lowest id, still that one; Booking key share; Slot share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n02",
    about: "a condition that asks whether somebody counts",
    modules: [@m.module_("m", [n02_actdo.part()])],
    refused: [
      "C2 condition counts: asks another table: a condition only goes by the row itself and the rows it refers to. Ask that beside it, wherever the condition is used, or write it as a policy",
    ],
    listed: [],
  },
  {
    id: "n03",
    about: "takes what is personal and is not",
    modules: [@m.module_("m", [n03_actdo.part()])],
    refused: [
      "C41 Do, parameter s: is said to be personal and also not personal: keep one of personal and not_personal",
    ],
    listed: [],
  },
  {
    id: "n04",
    about: "takes what is not personal, for an empty reason",
    modules: [@m.module_("m", [n04_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "== let through, and why", "Do.s: it is said not to be personal, and NO REASON is given",
    ],
  },
  {
    id: "n05",
    about: "takes a changing reference, for an empty reason",
    modules: [@m.module_("m", [n05_actdo.part()])],
    refused: [
      "C30 Do.s: names a row and does not say whose it may be, and person asks: use arg_id. A payload does not take a mutable reference: take the id of the row",
    ],
    listed: [],
  },
  {
    id: "n06",
    about: "whoever holds the code",
    modules: [@m.module_("m", [n06_ticket.part(), n06_actdo.part()])],
    refused: [],
    listed: [
      "Ticket.code text(0..200) not personal (\"made by the system\")", "Ticket.pin secret text(0..200) not personal (\"made by the system\")   [has no owner: nobody can see it]",
      "Do <- anyone", "  s: Ticket, whoever holds the code: pin = $code, else not_found",
      "    locks: Ticket key share", "not_found: Do.s: there is no such row, or the code is wrong; the answer is the same for both",
    ],
  },
  {
    id: "n07",
    about: "a code that is no secret",
    modules: [@m.module_("m", [n07_ticket.part(), n07_actdo.part()])],
    refused: [
      "C30 Do.s, code: the column of by_code has to be secret, and code is not: with a phone number or a name as the code, anybody could try them one by one, and nothing would be on record",
    ],
    listed: [],
  },
  {
    id: "n08",
    about: "whoever holds the code, and it is not his own",
    modules: [@m.module_("m", [n08_ticket.part(), n08_actdo.part()])],
    refused: [],
    listed: [
      "Ticket.code text(0..200) not personal (\"made by the system\")", "Ticket.pin secret text(0..200) not personal (\"made by the system\")   [has no owner: nobody can see it]",
      "Do <- person", "  s: Ticket, whoever holds the code: pin = $code, else not_found",
      "    never: on_id.owner = me.id", "    locks: Slot key share; Ticket key share",
      "not_found: Do.s: there is no such row, or the code is wrong; the answer is the same for both",
    ],
  },
  {
    id: "n09",
    about: "his own, by a reference that may be missing",
    modules: [@m.module_("m", [n09_doc.part(), n09_actdo.part()])],
    refused: [],
    listed: [
      "Doc.by_id id? -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Doc, his own, else not_found", "    by mine: by_id = me.id (if none: no)",
      "    locks: Doc key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n10",
    about: "his own, or nobody's",
    modules: [@m.module_("m", [n10_doc.part(), n10_actdo.part()])],
    refused: [
      "C30 Do.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "n11",
    about: "not so that somebody else has it",
    modules: [@m.module_("m", [n11_doc.part(), n11_actdo.part()])],
    refused: [],
    listed: [
      "Doc.by_id id? -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Doc, his own, else not_found", "    by mine: not (by_id is none or by_id != me.id)",
      "    locks: Doc key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n12",
    about: "not so that it is his",
    modules: [@m.module_("m", [n12_doc.part(), n12_actdo.part()])],
    refused: [
      "C30 Do.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "n13",
    about: "his own in either of two columns",
    modules: [@m.module_("m", [n13_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine:", "      - guest = me.id or slot_id.owner = me.id",
      "    locks: Booking key share; Slot key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n14",
    about: "the row of the other table found by a key with a column that changes",
    modules: [@m.module_("m", [n14_seat.part(), n14_actdo.part()])],
    refused: [],
    listed: [
      "Seat.who_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine: has(Seat x1: (x1.on_id = id and x1.who_id = me.id and x1.row = 3))",
      "    locks: Seat found by (on_id, row), still that one; Seat share; Slot key share",
      "nope: another Seat has the same on_id, row", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n15",
    about: "the row of the other table found by a key that never changes",
    modules: [@m.module_("m", [n15_seat.part(), n15_actdo.part()])],
    refused: [],
    listed: [
      "Seat.who_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine: has(Seat x1: (x1.on_id = id and x1.who_id = me.id))",
      "    locks: Seat found by (on_id, who_id), still that one; Seat key share; Slot key share",
      "nope: another Seat has the same on_id, who_id", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n16",
    about: "the row of the other table found by a part of its key",
    modules: [@m.module_("m", [n16_seat.part(), n16_actdo.part()])],
    refused: [],
    listed: [
      "Seat.who_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine: has(Seat x1: (x1.on_id = id and x1.who_id = me.id))",
      "    locks: Seat one matching row, lowest id, still that one; Seat key share; Slot key share",
      "nope: another Seat has the same on_id, row", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n17",
    about: "the row of the other table found by its id",
    modules: [@m.module_("m", [n17_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine: has(Slot x1: (x1.id = slot_id and x1.owner = me.id))",
      "    locks: Booking key share; Slot key share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n18",
    about: "a row by way of another row",
    modules: [@m.module_("m", [n18_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine: has(Slot x1: (x1.id = slot_id and has(Block x2: (x2.by = x1.owner and x2.of_id = me.id))))",
      "    locks: Block one matching row, lowest id, still that one; Block key share; Booking key share; Slot key share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n19",
    about: "two rows of the same table",
    modules: [@m.module_("m", [n19_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Slot, his own, else not_found", "    by mine:", "      - has(Membership x1: x1.user_id = owner)",
      "      - has(Membership x2: (x2.user_id = me.id and x2.user_id = owner))",
      "    locks: Membership one matching row, lowest id, still that one; Membership key share; Slot key share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n20",
    about: "there is none in a set seen by a derived column",
    modules: [
      @m.module_("m", [n20_bar.part(), n20_dot.part(), n20_actdo.part()], wires=w => {
        w.compute(n20_bar.f.n, @m.count(n20_dot, by=n20_dot.f.on))
      }),
    ],
    refused: [],
    listed: [
      "Bar.by_id id -> User   [points at User and is not stamped: see who fills it in]",
      "Bar.n int", "Do <- person", "  s: Slot, his own, else not_found", "    by mine:",
      "      - owner = me.id", "      - not has(Bar x1: (x1.by_id = me.id and 0 < x1.n))",
      "    locks: guards the set Bar within by_id, anchor User, looks at by_id, n [derived: whoever keeps it up to date locks the anchor row first too]; Slot key share; User share",
      "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
      "== declared, and NOT TOLD HERE YET", "Bar.n: how a derived column is computed (compute)",
    ],
  },
  {
    id: "n21",
    about: "whether there is such a row compared with yes",
    modules: [@m.module_("m", [n21_actdo.part()])],
    refused: [
      "C30 Do.s, mine: how many rows there are cannot be locked: ask it in a rule or a decision. Here only whether there is one can be asked",
    ],
    listed: [],
  },
  {
    id: "n22",
    about: "his own because he is not blocked",
    modules: [@m.module_("m", [n22_actdo.part()])],
    refused: [
      "C30 Do.s, mine: never asks who is calling: it needs an equality between an id on this row, or on a row reached by has, and his own id",
    ],
    listed: [],
  },
  {
    id: "n23",
    about: "never his own, by a row of another table",
    modules: [@m.module_("m", [n23_actdo.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.s: Slot", "Do <- person",
      "  s: Slot, anyone's, else not_found", "    never: has(Block x1: (x1.of_id = me.id and x1.by = owner))",
      "    locks: guards the set Block within of_id, anchor User, looks at by, of_id; Slot key share; User share",
      "not_found: Do.s: there is no such row, or it does not meet what is asked of a named row; the answer is the same for both",
    ],
  },
  {
    id: "n24",
    about: "a way that only a longer line tells",
    modules: [@m.module_("m", [n24_actdo.part()])],
    refused: [],
    listed: [
      "Do <- person", "  s: Booking, his own, else not_found", "    by mine:", "      - guest = me.id",
      "      - any of:", "        - slot_id.state in ('open')", "        - slot_id.state in ('draft') and 1 <= price",
      "    locks: Booking key share; Slot share", "not_found: Do.s: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
  {
    id: "n25",
    about: "his own, and the slot fits too",
    modules: [@m.module_("m", [n25_actdo.part()])],
    refused: [],
    listed: [
      "== anyone's rows, by who may name them", "person:", "  Do.s: Slot", "Do <- person",
      "  s: Slot, anyone's", "  b: Booking, his own, else not_found", "    by mine: guest = me.id",
      "    fits $s: has(Slot x1: (x1.id = $s and slot_id = x1.id and x1.owner != guest))",
      "    locks: Booking key share; Slot key share", "not_found: Do.b: there is no such row, or it is not his own; the answer is the same for both",
    ],
  },
]

///|
test "the rows a payload names, whose they are and what is locked to tell" {
  let before = without_help(@app.listing([bookings, desk]))
  let more = without_help(@app.listing([bookings, desk, yard])).filter(line => {
    line.has_prefix("== ") || !before.contains(line)
  })
  inspect(
    more.join("\n"),
    content=(
      #|== callers
      #|== claims
      #|== columns
      #|Barred.life state on|off
      #|Barred.user_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Crew.life state on|off
      #|Crew.user_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Invite.code secret text(0..200) not personal ("the system makes it at random")   [has no owner: nobody can see it]
      #|Pass.holder_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Pass.label text(0..200) personal of User(holder_id)
      #|Slip.holder_id id -> User   [points at User and is not stamped: see who fills it in]
      #|Venue.keeper_id points -> User, MUTABLE because "a transfer leaves no trace"   [points at User and is not stamped: see who fills it in]
      #|Venue.life state on|off
      #|Visit.guest id -> User, stamped: who is calling
      #|Visit.state state asked|agreed|called_off|turned_away
      #|== erased on
      #|== anyone's rows, by who may name them
      #|person:
      #|  AgreeOpen.visit_id: Visit
      #|  Several.slip_id: Slip
      #|== interactions
      #|Accept <- anyone
      #|  invite_id: Invite, whoever holds the code: code = $code, else not_found
      #|    locks: Invite key share
      #|Again <- person
      #|  visit_ids: each Visit, his own, else not_found
      #|    by mine:
      #|      - guest = me.id
      #|      - not has(Barred x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    locks: guards the set Barred within venue_id, anchor Venue, looks at life, user_id, venue_id; Venue share; Visit key share
      #|Agree <- person
      #|  visit_id: Visit, his own, else not_found
      #|    by mine:
      #|      - venue_id.life in ('on')
      #|      - has(Crew x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    locks: Crew found by (venue_id, user_id), still that one; Crew share; Venue share; Visit key share
      #|  appends: Agreement
      #|AgreeOpen <- person
      #|  visit_id: Visit, anyone's
      #|  appends: Agreement
      #|Confirm <- person
      #|  visit_id: Visit, his own, else not_found
      #|    by mine:
      #|      - venue_id.life in ('on')
      #|      - has(Crew x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    never: guest = me.id
      #|    locks: Crew found by (venue_id, user_id), still that one; Crew share; Venue share; Visit key share
      #|Drop <- person
      #|  visit_id: Visit, his own, else not_found
      #|    by guest: guest = me.id
      #|    by keeper:
      #|      - venue_id.keeper_id = me.id
      #|      - venue_id.life in ('on')
      #|    by crew:
      #|      - venue_id.life in ('on')
      #|      - has(Crew x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    locks: Crew found by (venue_id, user_id), still that one; Crew share; Venue share; Visit key share
      #|Enter <- person
      #|  pass_ids: each Pass, his own, else not_found
      #|    by mine:
      #|      - holder_id = me.id
      #|      - label = 'x' (if erased: no)
      #|    locks: Pass share
      #|NoteAll <- person
      #|  visit_ids: each Visit, his own, else not_found
      #|    by guest: guest = me.id
      #|    by keeper:
      #|      - venue_id.keeper_id = me.id
      #|      - venue_id.life in ('on')
      #|    by crew:
      #|      - venue_id.life in ('on')
      #|      - has(Crew x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    locks: Crew found by (venue_id, user_id), still that one; Crew share; Venue share; Visit key share
      #|  appends: Note
      #|Several <- person
      #|  slip_id: Slip, anyone's
      #|  visit_ids: each Visit, his own, else not_found
      #|    by guest: guest = me.id
      #|    by keeper:
      #|      - venue_id.keeper_id = me.id
      #|      - venue_id.life in ('on')
      #|    by crew:
      #|      - venue_id.life in ('on')
      #|      - has(Crew x1: (x1.venue_id = venue_id and x1.user_id = me.id and x1.life in ('on')))
      #|    never: venue_id.keeper_id = me.id
      #|    fits $slip_id: has(Slip x1: (x1.id = $slip_id and venue_id = x1.venue_id))
      #|    locks: Crew found by (venue_id, user_id), still that one; Crew share; Slip key share; Venue share; Visit key share
      #|Sweep <- system
      #|  visit_id: Visit, anyone's
      #|UseSlip <- person
      #|  visit_id: Visit, his own, else not_found
      #|    by mine: guest = me.id
      #|    locks: Visit key share
      #|  slip_id: Slip, his own, else not_found
      #|    by mine: holder_id = me.id
      #|    fits $visit_id: has(Visit x1: (x1.id = $visit_id and venue_id = x1.venue_id))
      #|    locks: Slip key share; Visit key share
      #|== refusals
      #|already_crew: another Crew has the same venue_id, user_id
      #|not_found:
      #|  Accept.invite_id: there is no such row, or the code is wrong; the answer is the same for both
      #|  Again.visit_ids: there is no such row, or it is not his own; the answer is the same for both
      #|  Agree.visit_id: there is no such row, or it is not his own; the answer is the same for both
      #|  Confirm.visit_id: there is no such row, or it is not his own; the answer is the same for both
      #|  Drop.visit_id: there is no such row, or it is not his own; the answer is the same for both
      #|  Enter.pass_ids: there is no such row, or it is not his own; the answer is the same for both
      #|  NoteAll.visit_ids: there is no such row, or it is not his own; the answer is the same for both
      #|  Several.visit_ids: there is no such row, or it is not his own; the answer is the same for both
      #|  UseSlip.slip_id: there is no such row, or it is not his own; the answer is the same for both
      #|  UseSlip.visit_id: there is no such row, or it is not his own; the answer is the same for both
      #|== declared, and NOT TOLD HERE YET
      #|Agree: a decision (decide=)
      #|AgreeOpen: a decision (decide=)
      #|NoteAll: a decision (decide=)
    ),
  )
}
