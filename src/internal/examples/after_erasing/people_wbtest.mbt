///|
enum Presence {
  Here
  Left
}

///|
impl @m.Choice for Presence with fn text(self) {
  match self {
    Here => "here"
    Left => "left"
  }
}

///|
impl @m.State for Presence with fn next(self) {
  match self {
    Here => [Left]
    Left => []
  }
}

///|
enum Going {
  Asking
  Unclear
  Went
  Stayed
}

///|
impl @m.Choice for Going with fn text(self) {
  match self {
    Asking => "asking"
    Unclear => "unclear"
    Went => "went"
    Stayed => "stayed"
  }
}

///|
impl @m.State for Going with fn next(self) {
  match self {
    Asking => [Unclear, Went, Stayed]
    Unclear => [Went, Stayed]
    Went => []
    Stayed => []
  }
}

///|
let words : @m.Type[@m.Personal[String]] = @m.personal(
  @m.text(least=1, most=80),
)

///|
let may_words : @m.Type[@m.Personal[String?]] = @m.personal(
  @m.opt(@m.text(least=1, most=80)),
)

///|
struct Guest {
  name : @m.Field[Guest, @m.Personal[String?], @m.Mutable]
  latest : @m.Field[Guest, @m.Personal[String]?, @m.Derived]
  presence : @m.Field[Guest, Presence, @m.Staged]
  /// He may be asked himself.
  going : @m.Field[Guest, Going, @m.Staged]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(@m.name("Guest"), c => {
  name: c.held_by_itself(c.mutable("name", may_words)),
  latest: c.held_by_itself(c.derived("latest", @m.opt(words))),
  presence: c.erases(c.state("presence", all=[Here, Left], born=[Here]), on=[
    Left,
  ]),
  going: c.state("going", all=[Asking, Unclear, Went, Stayed], born=[Asking]),
})

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
/// What is kept of him, in a column of every kind that may hold something personal, and in a key that is kept beside the
/// row for as long as the same may be told again.
struct Note {
  guest : @m.Field[Note, @m.Id[Guest], @m.Link]
  nr : @m.Field[Note, Int64, @m.Fixed]
  fixed : @m.Field[Note, @m.Personal[String], @m.Fixed]
  changed : @m.Field[Note, @m.Personal[String?], @m.Mutable]
  filled : @m.Field[Note, @m.Personal[String?], @m.Kept]
  copied : @m.Field[Note, @m.Personal[String?], @m.Derived]
  going : @m.Field[Note, Going, @m.Staged]
  rings : @m.Field[Note, @m.Time?, @m.Mutable]
  nr_of_rings : @m.Field[Note, Int64, @m.Kept]
}

///|
let note_taken : @m.Refusal = @m.refusal("note_taken")

///|
let note_pen : @m.Pen[Note] = @m.pen(
  @m.name("Note"),
  c => {
    let whose = c.refers("guest_id", guest.name)
    {
      guest: whose,
      nr: c.col("nr", @m.int),
      fixed: c.held_by(c.col("fixed", words), whose),
      changed: c.held_by(c.mutable("changed", may_words), whose),
      filled: c.held_by(
        c.kept("filled", may_words, starts=@m.Personal::of(None)),
        whose,
      ),
      copied: c.held_by(c.derived("copied", may_words), whose),
      going: c.state("going", all=[Asking, Unclear, Went, Stayed], born=[Asking]),
      rings: c.mutable("rings", @m.opt(@m.time)),
      nr_of_rings: c.kept("nr_of_rings", @m.int, starts=0L),
    }
  },
  keys=n => [@m.key([n.fixed.col()], or_refuse=note_taken, replays=true)],
)

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
/// A rule writes into it what it has read elsewhere.
struct Copy {
  guest : @m.Field[Copy, @m.Id[Guest], @m.Link]
  says : @m.Field[Copy, @m.Personal[String], @m.Fixed]
}

///|
let copy_pen : @m.Pen[Copy] = @m.pen(@m.name("Copy"), c => {
  let whose = c.refers("guest_id", guest.name)
  { guest: whose, says: c.held_by(c.col("says", words), whose), }
})

///|
let copy : @m.Entity[Copy] = copy_pen.entity()

///|
let gone : @m.Refusal = @m.refusal("gone")

///|
let not_yet : @m.Refusal = @m.refusal("not_yet")

///|
struct Leaves {
  guest : @m.Field[Leaves, @m.Id[Guest], @m.Told]
}

///|
let leaves : @m.Interaction[Leaves, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => { guest: i.arg_id("guest_id", guest.name, @m.anyones()), },
)

///|
fn leaves_rules(
  i : Leaves,
  _ : @m.Me[Leaves, @m.System],
) -> Array[@m.Step[Leaves]] {
  [
    @m.at(guest, e => @m.by_id(e[i.guest], missing=@m.refuse(gone)), (g, _) => {
      @m.always(
        guest_pen.apply(
          g.moves(guest.f.presence, from=[Here], to=Left, or_refuse=gone),
        ),
      )
    }),
  ]
}
