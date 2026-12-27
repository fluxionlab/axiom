// Ported from the examples of the frozen read side. What each is refused with was changed from its
// words by a table, not written anew.

///|
struct Ls10aF {
  owner : @m.Field[Ls10aF, @m.Id[User], @m.Stamped]
  x : @m.Field[Ls10aF, Int64, @m.Fixed]
}

///|
let ls10a_f__pen : @m.Pen[Ls10aF] = @m.pen(@m.name("F"), c => {
  owner: c.caller("owner", user.name),
  x: c.col("x", @m.int),
})

///|
let ls10a_f_ : @m.Entity[Ls10aF] = ls10a_f__pen.entity()

///|
let ls10a_m_ : @m.Module = @m.module_("m", [ls10a_f_.part()])

///|
struct Ls10bF {
  owner : @m.Field[Ls10bF, @m.Id[User], @m.Link]
  x : @m.Field[Ls10bF, Int64, @m.Fixed]
}

///|
let ls10b_f__pen : @m.Pen[Ls10bF] = @m.pen(@m.name("F"), c => {
  owner: c.refers("owner", user.name),
  x: c.col("x", @m.int),
})

///|
let ls10b_f_ : @m.Entity[Ls10bF] = ls10b_f__pen.entity()

///|
let ls10b_m_ : @m.Module = @m.module_("m", [ls10b_f_.part()])

///|
struct Lv9aLost {
  by : @m.Field[Lv9aLost, @m.Id[User], @m.Link]
  tel : @m.Field[Lv9aLost, @m.Personal[String?], @m.Mutable]
}

///|
let lv9a_lost_pen : @m.Pen[Lv9aLost] = @m.pen(@m.name("Lost"), c => {
  let by = c.refers("by_id", user.name)
  {
    by,
    tel: c.held_by(
      c.mutable("tel", @m.personal(@m.opt(@m.text(least=0, most=200)))),
      by,
    ),
  }
})

///|
let lv9a_lost : @m.Entity[Lv9aLost] = lv9a_lost_pen.entity()

///|
let lv9a_m_ : @m.Module = @m.module_("m", [lv9a_lost.part()])

///|
struct Lv9bLost {
  by : @m.Field[Lv9bLost, @m.Id[User]?, @m.Link]
  tel : @m.Field[Lv9bLost, @m.Personal[String?], @m.Mutable]
}

///|
let lv9b_lost_pen : @m.Pen[Lv9bLost] = @m.pen(@m.name("Lost"), c => {
  let by = c.refers_opt("by_id", user.name)
  {
    by,
    tel: c.held_by(
      c.mutable("tel", @m.personal(@m.opt(@m.text(least=0, most=200)))),
      by.present(),
    ),
  }
})

///|
let lv9b_lost : @m.Entity[Lv9bLost] = lv9b_lost_pen.entity()

///|
let lv9b_m_ : @m.Module = @m.module_("m", [lv9b_lost.part()])

///|
struct U34xN2 {
  to : @m.Field[U34xN2, @m.Id[User], @m.Link]
  body : @m.Field[U34xN2, @m.Personal[String], @m.Mutable]
  plain : @m.Field[U34xN2, String, @m.Mutable]
}

///|
let u34x_n2_pen : @m.Pen[U34xN2] = @m.pen(@m.name("N2"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    body: c.held_by(
      c.mutable("body", @m.personal(@m.text(least=0, most=200))),
      to,
    ),
    plain: c.mutable(
      "plain",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="the example holds nothing about people",
      ),
    ),
  }
})

///|
let u34x_n2 : @m.Entity[U34xN2] = u34x_n2_pen.entity()

///|
let u34x_m_ : @m.Module = @m.module_("m", [u34x_n2.part()])

///|
struct U44xN2 {
  to : @m.Field[U44xN2, @m.Id[User], @m.Link]
  body : @m.Field[U44xN2, @m.Personal[String], @m.Mutable]
  plain : @m.Field[U44xN2, String, @m.Mutable]
}

///|
let u44x_n2_pen : @m.Pen[U44xN2] = @m.pen(@m.name("N2"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    body: c.shared_with(
      c.held_by(c.mutable("body", @m.personal(@m.text(least=0, most=200))), to),
      to,
    ),
    plain: c.mutable(
      "plain",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="the example holds nothing about people",
      ),
    ),
  }
})

///|
let u44x_n2 : @m.Entity[U44xN2] = u44x_n2_pen.entity()

///|
let u44x_m_ : @m.Module = @m.module_("m", [u44x_n2.part()])

///|
struct Q04xT4 {
  who : @m.Field[Q04xT4, @m.Id[User], @m.Link]
  a : @m.Field[Q04xT4, String, @m.Fixed]
  b : @m.Field[Q04xT4, @m.Personal[String?], @m.Fixed]
  n : @m.Field[Q04xT4, Int64, @m.Fixed]
  ok : @m.Field[Q04xT4, Bool, @m.Fixed]
  k : @m.Field[Q04xT4, Life, @m.Fixed]
  v : @m.Field[Q04xT4, @m.Vector, @m.Fixed]
}

///|
let q04x_t4_pen : @m.Pen[Q04xT4] = @m.pen(@m.name("T4"), c => {
  let who = c.refers("who", user.name)
  {
    who,
    a: c.col(
      "a",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="a number the system gives",
      ),
    ),
    b: c.held_by(
      c.col("b", @m.personal(@m.opt(@m.text(least=0, most=200)))),
      who,
    ),
    n: c.col("n", @m.int),
    ok: c.col("ok", @m.bool),
    k: c.col("k", @m.one_of([Life::On, Off])),
    v: c.col("v", @m.vector(2)),
  }
})

///|
let q04x_t4 : @m.Entity[Q04xT4] = q04x_t4_pen.entity()

///|
let q04x_m_ : @m.Module = @m.module_("m_", [q04x_t4.part()])

///|
struct Q72xMemo {
  to : @m.Field[Q72xMemo, @m.Points[User], @m.Mutable]
}

///|
let q72x_memo_pen : @m.Pen[Q72xMemo] = @m.pen(@m.name("Memo"), c => {
  to: c.mutable(
    "to_id",
    @m.points_to(user.name, why="a transfer leaves no trace"),
  ),
})

///|
let q72x_memo : @m.Entity[Q72xMemo] = q72x_memo_pen.entity()

///|
let q72x_m_ : @m.Module = @m.module_("m_", [q72x_memo.part()])

///|
struct R23U2 {
  phone : @m.Field[R23U2, String, @m.Fixed]
}

///|
let r23_user2_pen : @m.Pen[R23U2] = @m.pen(@m.name("User"), c => {
  phone: c.col(
    "phone",
    @m.not_personal(
      @m.text(least=0, most=200),
      why="the example holds nothing about people",
    ),
  ),
})

///|
let r23_user2 : @m.Entity[R23U2] = r23_user2_pen.entity()

///|
let r23_m_ : @m.Module = @m.module_("m", [r23_user2.part()])

///|
struct U34N2 {
  to : @m.Field[U34N2, @m.Id[User], @m.Link]
  body : @m.Field[U34N2, @m.Personal[String], @m.Mutable]
  plain : @m.Field[U34N2, String, @m.Mutable]
}

///|
let u34_n2_pen : @m.Pen[U34N2] = @m.pen(@m.name("N2"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    body: c.mutable("body", @m.personal(@m.text(least=0, most=200))),
    plain: c.mutable(
      "plain",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="the example holds nothing about people",
      ),
    ),
  }
})

///|
let u34_n2 : @m.Entity[U34N2] = u34_n2_pen.entity()

///|
let u34_m_ : @m.Module = @m.module_("m", [u34_n2.part()])

///|
struct U36N2 {
  to : @m.Field[U36N2, @m.Id[User], @m.Link]
  body : @m.Field[U36N2, @m.Personal[@m.Personal[String]?], @m.Mutable]
  plain : @m.Field[U36N2, String, @m.Mutable]
}

///|
let u36_n2_pen : @m.Pen[U36N2] = @m.pen(@m.name("N2"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    body: c.held_by(
      c.mutable(
        "body",
        @m.personal(@m.opt(@m.personal(@m.text(least=0, most=200)))),
      ),
      to,
    ),
    plain: c.mutable(
      "plain",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="the example holds nothing about people",
      ),
    ),
  }
})

///|
let u36_n2 : @m.Entity[U36N2] = u36_n2_pen.entity()

///|
let u36_m_ : @m.Module = @m.module_("m", [u36_n2.part()])

///|
struct U44N2 {
  to : @m.Field[U44N2, @m.Id[User], @m.Link]
  body : @m.Field[U44N2, @m.Personal[String], @m.Mutable]
  plain : @m.Field[U44N2, String, @m.Mutable]
}

///|
let u44_n2_pen : @m.Pen[U44N2] = @m.pen(@m.name("N2"), c => {
  let to = c.refers("to_id", user.name)
  {
    to,
    body: c.held_by(
      c.held_by(c.mutable("body", @m.personal(@m.text(least=0, most=200))), to),
      to,
    ),
    plain: c.mutable(
      "plain",
      @m.not_personal(
        @m.text(least=0, most=200),
        why="the example holds nothing about people",
      ),
    ),
  }
})

///|
let u44_n2 : @m.Entity[U44N2] = u44_n2_pen.entity()

///|
let u44_m_ : @m.Module = @m.module_("m", [u44_n2.part()])

///|
struct H13B9 {
  who : @m.Field[H13B9, @m.Id[User], @m.Link]
  a : @m.Field[H13B9, Array[@m.Personal[String]], @m.Fixed]
}

///|
let h13_b9_pen : @m.Pen[H13B9] = @m.pen(@m.name("B9"), c => {
  who: c.refers("who", user.name),
  a: c.col("a", @m.list(@m.personal(@m.text(least=0, most=200)))),
})

///|
let h13_b9 : @m.Entity[H13B9] = h13_b9_pen.entity()

///|
let h13_m_ : @m.Module = @m.module_("m_", [h13_b9.part()])

///|
struct Q04T4 {
  a : @m.Field[Q04T4, String, @m.Fixed]
  b : @m.Field[Q04T4, String?, @m.Fixed]
  d : @m.Field[Q04T4, Array[String], @m.Fixed]
  e : @m.Field[Q04T4, Json, @m.Fixed]
  g : @m.Field[Q04T4, @m.Blob, @m.Fixed]
}

///|
let q04_t4_pen : @m.Pen[Q04T4] = @m.pen(@m.name("T4"), c => {
  a: c.col("a", @m.text(least=0, most=200)),
  b: c.col("b", @m.opt(@m.text(least=0, most=200))),
  d: c.col("d", @m.list(@m.text(least=0, most=200))),
  e: c.col("e", @m.json),
  g: c.col("g", @m.blob),
})

///|
let q04_t4 : @m.Entity[Q04T4] = q04_t4_pen.entity()

///|
let q04_m_ : @m.Module = @m.module_("m_", [q04_t4.part()])

///|
struct Q08Box {
  life : @m.Field[Q08Box, Life, @m.Staged]
}

///|
let q08_box_pen : @m.Pen[Q08Box] = @m.pen(@m.name("Box"), c => {
  life: c.erases(c.state("life", all=[Life::On, Off], born=[Life::On]), on=[
    Life::Off,
  ]),
})

///|
let q08_box : @m.Entity[Q08Box] = q08_box_pen.entity()

///|
let q08_m_ : @m.Module = @m.module_("m_", [q08_box.part()])

///|
struct Q17Ord {
  owner : @m.Field[Q17Ord, @m.Id[User], @m.Stamped]
  to : @m.Field[Q17Ord, @m.Points[User]?, @m.Mutable]
  tel : @m.Field[Q17Ord, @m.Personal[@m.Secret[String]], @m.Fixed]
}

///|
let q17_ord_pen : @m.Pen[Q17Ord] = @m.pen(@m.name("Ord"), c => {
  let owner = c.caller("owner", user.name)
  let to = c.mutable(
    "to",
    @m.opt(@m.points_to(user.name, why="written once, by whoever takes it")),
  )
  {
    owner,
    to,
    tel: c.shared_with(
      c.held_by(
        c.col("tel", @m.personal(@m.secret(@m.text(least=0, most=200)))),
        owner,
      ),
      to.written_once(),
    ),
  }
})

///|
let q17_ord : @m.Entity[Q17Ord] = q17_ord_pen.entity()

///|
let q17_m_ : @m.Module = @m.module_("m_", [q17_ord.part()])

///|
struct Q57Cust {
  nick : @m.Field[Q57Cust, @m.Personal[String], @m.Mutable]
  st : @m.Field[Q57Cust, Standing, @m.Staged]
}

///|
let q57_cust_pen : @m.Pen[Q57Cust] = @m.pen(@m.name("Cust"), c => {
  nick: c.held_by_itself(
    c.mutable("nick", @m.personal(@m.text(least=0, most=200))),
  ),
  st: c.erases(
    c.state("st", all=[Standing::Active, Suspended], born=[Standing::Active]),
    on=[Standing::Suspended],
  ),
})

///|
let q57_cust : @m.Entity[Q57Cust] = q57_cust_pen.entity()

///|
let q57_m_ : @m.Module = @m.module_("m_", [q57_cust.part()])

///|
struct Q58Cust {
  nick : @m.Field[Q58Cust, @m.Personal[String], @m.Mutable]
}

///|
let q58_cust_pen : @m.Pen[Q58Cust] = @m.pen(@m.name("Cust"), c => {
  nick: c.held_by_itself(
    c.mutable(
      "nick",
      @m.personal(@m.not_personal(@m.text(least=0, most=200), why="a remark")),
    ),
  ),
})

///|
let q58_cust : @m.Entity[Q58Cust] = q58_cust_pen.entity()

///|
let q58_m_ : @m.Module = @m.module_("m_", [q58_cust.part()])

///|
struct Q72Memo {
  to : @m.Field[Q72Memo, @m.Points[User], @m.Mutable]
}

///|
let q72_memo_pen : @m.Pen[Q72Memo] = @m.pen(@m.name("Memo"), c => {
  to: c.mutable("to_id", @m.points_to(user.name, why=" ")),
})

///|
let q72_memo : @m.Entity[Q72Memo] = q72_memo_pen.entity()

///|
let q72_m_ : @m.Module = @m.module_("m_", [q72_memo.part()])

///|
struct Q73bMemo {
  line : @m.Field[Q73bMemo, String, @m.Fixed]
}

///|
let q73b_memo_pen : @m.Pen[Q73bMemo] = @m.pen(@m.name("Memo"), c => {
  line: c.col("line", @m.not_personal(@m.text(least=0, most=200), why=" ")),
})

///|
let q73b_memo : @m.Entity[Q73bMemo] = q73b_memo_pen.entity()

///|
let q73b_m_ : @m.Module = @m.module_("m_", [q73b_memo.part()])

///|
let ported : Array[Example] = [
  {
    id: "Ls10a",
    about: "a caller column",
    modules: [ls10a_m_],
    refused: [],
    listed: ["F.owner id -> User, stamped: who is calling"],
  },
  {
    id: "Ls10b",
    about: "whose it is, told by the payload",
    modules: [ls10b_m_],
    refused: [],
    listed: [],
  },
  {
    id: "Lv9a",
    about: "held by whom a reference fixed at birth points at",
    modules: [lv9a_m_],
    refused: [],
    listed: ["Lost.tel text(0..200)? personal of User(by_id)"],
  },
  {
    id: "Lv9b",
    about: "held by whom an optional reference points at",
    modules: [lv9b_m_],
    refused: [],
    listed: [
      "Lost.tel text(0..200)? personal of User(by_id)   [rows that point at nobody are out of reach of erasing]",
    ],
  },
  {
    id: "u34x",
    about: "personal data and whose they are",
    modules: [u34x_m_],
    refused: [],
    listed: [
      "N2.body text(0..200) personal of User(to_id)", "N2.plain text(0..200) not personal (\"the example holds nothing about people\")",
    ],
  },
  {
    id: "u44x",
    about: "held by one and shared with another",
    modules: [u44x_m_],
    refused: [],
    listed: [
      "N2.body text(0..200) personal of User(to_id) shared with User(to_id)", "N2.plain text(0..200) not personal (\"the example holds nothing about people\")",
    ],
  },
  {
    id: "q04x",
    about: "every type with what it has to say",
    modules: [q04x_m_],
    refused: [],
    listed: [
      "T4.a text(0..200) not personal (\"a number the system gives\")", "T4.b text(0..200)? personal of User(who)",
      "T4.k one of on|off",
    ],
  },
  {
    id: "q72x",
    about: "a reference that changes, and why",
    modules: [q72x_m_],
    refused: [],
    listed: [
      "Memo.to_id points -> User, MUTABLE because \"a transfer leaves no trace\"",
    ],
  },
  {
    id: "r23",
    about: "an entity declared once more, with other marks",
    modules: [r23_m_],
    refused: [
      "C2 User: two entities have this name, capitals aside: rename one",
    ],
    listed: [],
  },
  {
    id: "u34",
    about: "personal data, and not whose",
    modules: [u34_m_],
    refused: [
      "C18 N2.body: is personal: say whose it is (held_by), or erasing will not find it",
    ],
    listed: [],
  },
  {
    id: "u36",
    about: "personal inside optional",
    modules: [u36_m_],
    refused: [
      "C18 N2.body: personal and on_record go on the outside, as in personal(opt(text))",
    ],
    listed: [],
  },
  {
    id: "u44",
    about: "held_by written twice",
    modules: [u44_m_],
    refused: [
      "C18 N2.body: held_by is written twice. It is of one person, and is erased with that person; for others who may see it write shared_with",
    ],
    listed: [],
  },
  {
    id: "h13",
    about: "a list of personal texts",
    modules: [h13_m_],
    refused: [
      "C18 B9.a: personal and on_record go on the outside, as in personal(opt(text))",
    ],
    listed: [],
  },
  {
    id: "q04",
    about: "five columns of free text that say nothing",
    modules: [q04_m_],
    refused: [],
    listed: [
      "== nobody has said whether it is personal", "T4.a, T4.b, T4.d, T4.e, T4.g: free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
    ],
  },
  {
    id: "q08",
    about: "erases on an entity nothing is held by",
    modules: [q08_m_],
    refused: [
      "C18 Box.life: erases a Box, and nothing personal is held by one: say of what is his that he holds it (held_by). Something he has left as somebody else, before he had an account, goes with him when a rule brings that row into a state that erases it",
    ],
    listed: [],
  },
  {
    id: "q17",
    about: "a secret shared along a reference that is written once",
    modules: [q17_m_],
    refused: [
      "C18 Ord.tel: is secret, so shared_with only takes a reference fixed at birth, and Ord.to may change",
    ],
    listed: [],
  },
  {
    id: "q57",
    about: "erases on a state one comes back from",
    modules: [q57_m_],
    refused: [
      "C18 Cust.st: erases somebody, and yet it can go on from there: only a last state may (suspended -> active). What is erased does not come back with the person; for one who is suspended or banned use live=",
    ],
    listed: [],
  },
  {
    id: "q58",
    about: "personal and not personal",
    modules: [q58_m_],
    refused: [
      "C41 Cust.nick: is said to be personal and also not personal: keep one of personal and not_personal",
    ],
    listed: [],
  },
  {
    id: "q72",
    about: "a changing reference with an empty reason",
    modules: [q72_m_],
    refused: [],
    listed: [
      "Memo.to_id points -> User, MUTABLE and NO REASON is given", "== let through, and why",
      "Memo.to_id: it points at a User by a reference that can change, and no row tells that it has, and NO REASON is given",
    ],
  },
  {
    id: "q73b",
    about: "not personal with an empty reason",
    modules: [q73b_m_],
    refused: [],
    listed: [
      "Memo.line text(0..200) not personal (NO REASON is given)", "== let through, and why",
      "Memo.line: it is said not to be personal, and NO REASON is given",
    ],
  },
]

///|
test "the listing of what the examples stand next to" {
  inspect(
    @app.listing([bookings]),
    content=(
      #|== how to read this
      #|personal .. of somebody: his personal data, cleared when he is erased.
      #|personal, on_record: personal data too, erased with him in the same way; besides, every time somebody else sees it, that is put on record, and his own seeing it is not.
      #|secret: handed to its owner only.
      #|not personal: the author says that it is not personal data, with the reason in brackets.
      #|erased on: which state of that person sets off the erasing. NEVER ERASED by a state: none does; if only his state changes, his name and phone are still shown.
      #|What stands in square brackets is a remark of the kernel, not of the author: not always an error, but somebody should look at each one.
      #|Only what follows from the declarations and who is given what is told here. Not told are columns and references that nothing follows from, the value a column starts with, and which states a row can be born in and where each goes on to: the declarations say that.
      #|== columns
      #|Appeal.by id -> User, stamped: who is calling
      #|Appeal.text text(0..200) not personal ("the words stay when their author leaves")
      #|Block.by id -> User, stamped: who is calling
      #|Booking.door_code secret text(0..200) personal of User(guest)
      #|Booking.guest id -> User, stamped: who is calling
      #|Booking.helper points? -> Staff, MUTABLE because "who is on duty changes, and no trace of it is kept"
      #|Booking.note text(0..200)? not personal ("only the occasion; the form says to write nothing about people")
      #|Booking.state state paying|held|cancelled
      #|Deal.buyer id -> User, stamped: who is calling
      #|Finish.by id? -> User, stamped: who is calling
      #|Membership.life state on|off
      #|Message.from id -> User, stamped: who is calling
      #|Message.life state on|off
      #|Message.text text(0..200) not personal ("the words stay when their author leaves")
      #|Offer.about text(0..200) not personal ("a description for everybody to see")
      #|Offer.author id -> User, stamped: who is calling
      #|Offer.extra json not personal ("further details of what is offered")
      #|Offer.life state on|off
      #|Offer.photo blob not personal ("a picture of what is offered")
      #|Offer.title text(0..200) not personal ("a title for everybody to see")
      #|Slot.owner id -> User, stamped: who is calling
      #|Slot.state state draft|open|closed
      #|Slot.title text(0..200) not personal ("a title for everybody to see")
      #|Staff.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|Tag.label text(0..200) not personal ("a label for everybody to see")
      #|Team.life state on|off
      #|Team.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.name text(0..200) not personal ("the name they chose to show, kept to sign what they wrote")
      #|User.phone text(0..200) personal, on_record of User(id)
      #|User.standing state active|suspended
      #|== erased on
      #|User: NEVER ERASED by a state   [no state of it erases him: that takes a call to erase]
      #|
    ),
  )
}
