///|
fn[T] public_(ty : @m.Type[T]) -> @m.Type[T] {
  @m.not_personal(ty, why="the form says to write nothing about people")
}

///|
struct User {
  name : @m.Field[User, @m.Personal[String], @m.Fixed]
}

///|
let user_pen : @m.Pen[User] = @m.pen(@m.name("User"), c => {
  name: c.held_by_itself(c.col("name", @m.personal(@m.text(least=1, most=200)))),
})

///|
let user : @m.Entity[User] = user_pen.entity()

///|
let me : @m.Who[User] = @m.callers(
  "member",
  of=user,
  never_stops="nobody is ever shut out",
)

///|
enum SlotState {
  Open
  Closed
}

///|
impl @m.Choice for SlotState with fn text(self) {
  match self {
    Open => "open"
    Closed => "closed"
  }
}

///|
impl @m.State for SlotState with fn next(self) {
  match self {
    Open => [Closed]
    Closed => []
  }
}

///|
enum BookingState {
  Held
  Declined
  Cancelled
}

///|
impl @m.Choice for BookingState with fn text(self) {
  match self {
    Held => "held"
    Declined => "declined"
    Cancelled => "cancelled"
  }
}

///|
impl @m.State for BookingState with fn next(self) {
  match self {
    Held => [Cancelled]
    Declined | Cancelled => []
  }
}

///|
struct Slot {
  owner : @m.Field[Slot, @m.Id[User], @m.Stamped]
  title : @m.Field[Slot, String, @m.Mutable]
  note : @m.Field[Slot, String?, @m.Mutable]
  capacity : @m.Field[Slot, Int64, @m.Fixed]
  taken : @m.Field[Slot, Int64, @m.Derived]
  state : @m.Field[Slot, SlotState, @m.Staged]
}

///|
let slot_pen : @m.Pen[Slot] = @m.pen(@m.name("Slot"), c => {
  owner: c.caller("owner", user.name),
  title: c.mutable("title", public_(@m.text(least=1, most=200))),
  note: c.mutable("note", public_(@m.opt(@m.text(least=1, most=200)))),
  capacity: c.col("capacity", @m.int),
  taken: c.derived("taken", @m.int),
  state: c.state("state", all=[Open, Closed], born=[Open]),
})

///|
let slot : @m.Entity[Slot] = slot_pen.entity()

///|
struct Booking {
  slot : @m.Field[Booking, @m.Id[Slot], @m.Link]
  guest : @m.Field[Booking, @m.Id[User], @m.Stamped]
  state : @m.Field[Booking, BookingState, @m.Staged]
}

///|
let booking_pen : @m.Pen[Booking] = @m.pen(
  @m.name("Booking"),
  c => {
    slot: c.refers("slot_id", slot.name),
    guest: c.caller("guest", user.name),
    state: c.state("state", all=[Held, Declined, Cancelled], born=[
      Held,
      Declined,
    ]),
  },
  keys=b => {
    [
      @m.key(
        [b.slot.col(), b.guest.col()],
        while_=b.state.in_([Held]),
        or_refuse=already_booked,
      ),
    ]
  },
  gates=b => {
    [
      @m.gate(
        b.state,
        Held,
        h => {
          let { state, taken, capacity, .. } = slot.f
          h[b.slot.then(state)].among([Open]) &
          h[b.slot.then(taken)].at_most(h[b.slot.then(capacity)])
        },
        or_refuse=slot_closed,
      ),
    ]
  },
)

///|
let booking : @m.Entity[Booking] = booking_pen.entity()

///|
let no_slot : @m.Refusal = @m.refusal("slot_not_found", status=404)

///|
let slot_closed : @m.Refusal = @m.refusal("slot_closed", status=409)

///|
let bad_capacity : @m.Refusal = @m.refusal("bad_capacity", status=422)

///|
let already_booked : @m.Refusal = @m.refusal("already_booked", status=409)

///|
struct Join {
  name : @m.Field[Join, @m.Personal[String], @m.Told]
  users : @m.Appends[Join, User]
}

///|
let join : @m.Interaction[Join, Unit, @m.Anyone] = @m.interaction(
  "Join",
  who=@m.anyone,
  outcome=@m.done(),
  i => {
    name: i.arg("name", @m.personal(@m.text(least=1, most=200))),
    users: i.appends(user),
  },
  decide=(_, args, i) => [user_pen.row(i.users, [user.f.name.to(args[i.name])])],
)

///|
struct AddSlots {
  titles : @m.Field[AddSlots, Array[String], @m.Told]
  capacity : @m.Field[AddSlots, Int64, @m.Told]
  slots : @m.Appends[AddSlots, Slot]
  bad_capacity : @m.Refuses[AddSlots]
}

///|
let add_slots : @m.Interaction[AddSlots, Unit, User] = @m.interaction(
  "AddSlots",
  who=me,
  outcome=@m.done(),
  i => {
    titles: i.arg("titles", @m.list(@m.text(least=1, most=200))),
    capacity: i.arg("capacity", @m.int),
    slots: i.appends(slot),
    bad_capacity: i.refuses(bad_capacity),
  },
  decide=(ctx, args, i) => {
    if args[i.capacity] < 1 {
      raise ctx.refuse(i.bad_capacity)
    }
    let { title, note, capacity, state, .. } = slot.f
    let room = args[i.capacity]
    args[i.titles].map(t => {
      slot_pen.row(i.slots, [
        title.to(t.trim().to_owned()),
        note.to(None),
        capacity.to(room),
        state.born(Open),
      ])
    })
  },
)

///|
fn is_owner(
  s : @m.Line[Slot, @m.Reader],
  me : @m.Me[@m.Reader, User],
) -> @m.Expr[Slot, @m.Reader, Bool] {
  s[slot.f.owner].equals(me.id())
}

///|
struct EditSlot {
  slot : @m.Field[EditSlot, @m.Id[Slot], @m.Told]
  title : @m.Field[EditSlot, @m.Edit[String], @m.Told]
  note : @m.Field[EditSlot, @m.Edit[String?], @m.Told]
}

///|
let edit_slot : @m.Interaction[EditSlot, Unit, User] = @m.interaction(
  "EditSlot",
  who=me,
  outcome=@m.done(),
  i => {
    slot: i.arg_id("slot_id", slot.name, @m.mine(is_owner)),
    title: i.arg("title", @m.edit(@m.text(least=1, most=200))),
    note: i.arg("note", @m.edit(@m.opt(@m.text(least=1, most=200)))),
  },
)

///|
fn edit_slot_rules(
  i : EditSlot,
  _ : @m.Me[EditSlot, User],
) -> Array[@m.Step[EditSlot]] {
  [
    @m.at(slot, e => @m.by_id(e[i.slot], missing=@m.refuse(no_slot)), (s, e) => {
      @m.always(
        slot_pen.apply(s.set_if_given(slot.f.title, e[i.title]), more=[
          s.set_if_given(slot.f.note, e[i.note]),
        ]),
      )
    }),
  ]
}

///|
struct Book {
  slot : @m.Field[Book, @m.Id[Slot], @m.Told]
}

///|
let book : @m.Interaction[Book, BookingState, User] = @m.interaction(
  "Book",
  who=me,
  outcome=booking.outcome(b => b.state),
  i => { slot: i.arg_id("slot_id", slot.name, @m.anyones()), },
)

///|
fn book_rules(i : Book, _ : @m.Me[Book, User]) -> Array[@m.Step[Book]] {
  [
    @m.at(slot, e => @m.by_id(e[i.slot], missing=@m.refuse(no_slot)), (s, _) => {
      let { taken, capacity, state, .. } = slot.f
      let booked = (as_ : BookingState) => {
        booking_pen.born(_ => {
          [booking.f.slot.from(s.id()), booking.f.state.born(as_)]
        })
      }
      @m.when(s[state].among([Closed]), @m.refuse(slot_closed))
      .when(s[taken].at_least(s[capacity]), slot_pen.apply(booked(Declined)))
      .otherwise(slot_pen.apply(booked(Held)))
    }),
  ]
}

///|
struct CloseSlot {
  slot : @m.Field[CloseSlot, @m.Id[Slot], @m.Told]
}

///|
let close_slot : @m.Interaction[CloseSlot, Unit, User] = @m.interaction(
  "CloseSlot",
  who=me,
  outcome=@m.done(),
  i => { slot: i.arg_id("slot_id", slot.name, @m.mine(is_owner)), },
)

///|
fn close_slot_rules(
  i : CloseSlot,
  _ : @m.Me[CloseSlot, User],
) -> Array[@m.Step[CloseSlot]] {
  [
    @m.at(slot, e => @m.by_id(e[i.slot], missing=@m.refuse(no_slot)), (s, _) => {
      @m.always(
        slot_pen.apply(
          s.moves(slot.f.state, from=[Open], to=Closed, or_refuse=slot_closed),
        ),
      )
    }),
    @m.each(
      booking,
      within=booking.f.slot,
      of=e => e[i.slot],
      where_=(b, _) => b[booking.f.state].among([Held]),
      door=@m.closed(
        (s, _) => s[slot.f.state].among([Closed]),
        or_refuse=slot_closed,
      ),
      (b, _) => {
        @m.always(
          booking_pen.apply(
            b.moves(
              booking.f.state,
              from=[Held],
              to=Cancelled,
              or_refuse=slot_closed,
            ),
          ),
        )
      },
    ),
  ]
}

///|
fn counts_taken(w : @m.Wiring) -> Unit {
  w.compute(
    slot.f.taken,
    @m.count(booking, by=booking.f.slot, where_=b => {
      b[booking.f.state].among([Held])
    }),
  )
}

///|
let bookings : @m.Module = @m.module_(
  "bookings",
  [
    user.part(),
    slot.part(),
    booking.part(),
    join.part(),
    add_slots.part(),
    edit_slot.part(),
    book.part(),
    close_slot.part(),
  ],
  wires=w => {
    w.when_asked(close_slot, close_slot_rules)
    w.when_asked(book, book_rules)
    w.when_asked(edit_slot, edit_slot_rules)
    counts_taken(w)
  },
)
