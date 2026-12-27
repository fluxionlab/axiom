// Whatever can carry something personal, each with a word of its own.

///|
let pin : @m.Type[@m.Personal[@m.Secret[String]]] = @m.personal(
  @m.secret(@m.text(least=1, most=80)),
)

///|
struct Line_ {
  says : @m.Field[Line_, @m.Personal[String], @m.Told]
}

///|
let line : @m.Record[Line_] = @m.record(@m.system, i => Line_::{
  says: i.arg("says", words),
})

///|
struct Takes {
  digests : @m.Digests[Takes]
  guest : @m.Field[Takes, @m.Id[Guest], @m.Told]
  nr : @m.Field[Takes, Int64, @m.Told]
  fixed : @m.Field[Takes, @m.Personal[String], @m.Told]
  lines : @m.Field[Takes, Array[@m.Args[Line_]], @m.Told]
  noted : @m.Field[Takes, @m.Personal[String?], @m.Told]
  notes : @m.Appends[Takes, Note]
}

///|
let takes : @m.Interaction[Takes, Unit, @m.System] = @m.interaction(
  "Takes",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let whose = i.arg_id("guest_id", guest.name, @m.anyones())
    {
      digests: i.digests(@m.digest_key("told")),
      guest: whose,
      nr: i.arg("nr", @m.int),
      fixed: i.held_by(i.arg("fixed", words), whose),
      lines: i.held_by(i.arg("lines", @m.list(line.ty), only_noted=true), whose),
      // Nobody says whose it is.
      noted: i.arg("noted", may_words, only_noted=true),
      notes: i.appends(note),
    }
  },
  decide=(_, args, i) => {
    [
      note_pen.row(i.notes, [
        note.f.guest.to(args[i.guest]),
        note.f.nr.to(args[i.nr]),
        note.f.fixed.to(args[i.fixed]),
        note.f.changed.to(@m.Personal::of(None)),
        note.f.going.born(Asking),
        note.f.rings.to(None),
      ]),
    ]
  },
)

///|
struct Edits {
  digests : @m.Digests[Edits]
  letter : @m.Field[Edits, Int64, @m.Told]
  note : @m.Field[Edits, @m.Id[Note], @m.Found]
  says : @m.Field[Edits, @m.Personal[String?], @m.Told]
  fills : @m.Field[Edits, @m.Personal[String?], @m.Told]
  pin : @m.Field[Edits, @m.Personal[@m.Secret[String]], @m.Told]
  rings : @m.Field[Edits, @m.Time?, @m.Told]
  refused : @m.Field[Edits, Bool, @m.Told]
}

///|
/// A report, so it is put down before anything is done.
let edits : @m.Interaction[Edits, Unit, @m.System] = @m.interaction(
  "Edits",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let of_note = i.arg_row("note_id", note.name, missing=gone)
    let whose = of_note.then(note.f.guest)
    {
      digests: i.digests(@m.digest_key("told")),
      letter: i.arg("letter", @m.int),
      note: of_note,
      says: i.held_by(i.arg("says", may_words), whose),
      fills: i.held_by(i.arg("fills", may_words), whose),
      pin: i.held_by(i.arg("pin", pin, only_noted=true), whose),
      rings: i.arg("rings", @m.opt(@m.time)),
      refused: i.arg("refused", @m.bool),
    }
  },
  once=@m.reported(i => [i.letter.col(), i.says.col()]),
)

///|
fn edits_rules(i : Edits, _ : @m.Me[Edits, @m.System]) -> Array[@m.Step[Edits]] {
  [
    @m.at(note, e => @m.by_id(e[i.note], missing=@m.refuse(gone)), (n, e) => {
      @m.when(e[i.refused], @m.refuse(not_yet)).otherwise(
        note_pen.apply(n.set(note.f.changed, e[i.says]), more=[
          n.set(note.f.filled, e[i.fills]),
          n.set(note.f.rings, e[i.rings]),
        ]),
      )
    }),
  ]
}

///|
struct Said {
  who : @m.Field[Said, @m.Id[Guest], @m.Link]
  says : @m.Field[Said, @m.Personal[String], @m.Fixed]
  pin : @m.Field[Said, @m.Personal[@m.Secret[String]], @m.Fixed]
  refused : @m.Field[Said, Bool, @m.Fixed]
}

///|
let asks_him : @m.Process[Note, Said] = note_pen.process(
  "AsksHim",
  state=n => n.going,
  starts=[Asking],
  sends=n => [n[note.f.fixed].sent("fixed"), n[note.f.nr].sent("nr")],
  retry=@m.retry(times=3, within=@m.minutes(5)),
  receipt=c => {
    let who = c.refers("who_id", guest.name)
    {
      who,
      says: c.held_by(c.col("says", words), who),
      pin: c.held_by(c.col("pin", pin), who),
      refused: c.col("refused", @m.bool),
    }
  },
  completed=(r, n, e) => {
    @m.when(e.answer(r.refused), @m.refuse(not_yet)).otherwise(
      note_pen.apply(
        n.moves(note.f.going, from=[Asking, Unclear], to=Went, or_refuse=gone),
      ),
    )
  },
  failed=(n, _) => {
    @m.when(n[note.f.nr].at_least(@m.lit(100L)), @m.refuse(not_yet)).otherwise(
      note_pen.apply(
        n.moves(note.f.going, from=[Asking, Unclear], to=Stayed, or_refuse=gone),
      ),
    )
  },
  unknown=Unclear,
  look_up=@m.never_look_up(why="for this example"),
  turned=@m.turned_only_recorded(why="for this example"),
)

///|
let rings : @m.Timer[Note] = @m.timer("Rings", of=note, at=n => n.rings, while_=n => {
  n[note.f.nr].at_least(@m.lit(0L))
})

///|
struct Looks {
  like : @m.Field[Looks, @m.Personal[String], @m.Given]
  fixed : @m.Field[Looks, @m.Personal[String], @m.Shown]
}

///|
/// It is put down who has looked at what.
let looks : @m.Query[Looks] = @m.query(
  "Looks",
  of=note,
  under=[
    @m.grant("all", of=note, to=@m.anyone, allows=(_, _) => @m.lit(true), shows=n => {
      [n.fixed.see(), n.nr.see()]
    }),
  ],
  at_most=9,
  q => { like: q.arg("like", words), fixed: q.shows("fixed", note.f.fixed), },
  where_=(n, a, q) => n[note.f.nr].at_least(@m.lit(0L)),
).on_record()

///|
fn latest_note() -> @m.Formula[Guest, @m.Personal[String]?, @m.Derived] {
  @m.latest_personal_opt(note, by=note.f.guest, value=n => n[note.f.changed], order=n => {
    n[note.f.nr]
  })
}

///|
fn name_of_him() -> @m.Formula[Note, @m.Personal[String?], @m.Derived] {
  @m.lookup(note.f.guest.then(guest.f.name))
}

///|
let all : @m.Module = @m.module_(
  "all",
  [
    guest.part(),
    note.part(),
    copy.part(),
    takes.part(),
    edits.part(),
    leaves.part(),
    asks_him.part(),
    rings.part(),
    looks.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.when_asked(leaves, leaves_rules)
    w.when_asked(edits, edits_rules)
    w.compute(guest.f.latest, latest_note())
    w.compute(note.f.copied, name_of_him())
    w.on(note.born(), [
      @m.at(guest, e => @m.by_id(e[note.f.guest]), (g, e) => {
        @m.always(
          copy_pen.births(_ => {
            [copy.f.guest.from(g.id()), copy.f.says.from(e[note.f.fixed])]
          }),
        )
      }),
    ])
    w.on(rings.due(), [
      @m.at(note, _ => @m.own_row(), (n, _) => {
        @m.when(n[note.f.nr].at_least(@m.lit(0L)), @m.refuse(not_yet)).otherwise(
          note_pen.apply(n.set(note.f.nr_of_rings, @m.lit(1L))),
        )
      }),
    ])
  },
)
