// Personal data another system tells: whose it can be said to be, and how that is listed.

///|
priv struct Pupil {
  number : @m.Field[Pupil, Int64, @m.Fixed]
  school : @m.Field[Pupil, @m.Id[Slot], @m.Link]
  name : @m.Field[Pupil, @m.Personal[String], @m.Mutable]
  state : @m.Field[Pupil, Loose, @m.Staged]
}

///|
priv struct Report {
  digests : @m.Digests[Report]
  number : @m.Field[Report, Int64, @m.Told]
  school : @m.Field[Report, @m.Id[Slot], @m.Told]
  pupil : @m.Field[Report, @m.Id[Pupil], @m.Told]
  words : @m.Field[Report, @m.Personal[String], @m.Told]
}

///|
/// A pupil has his number for himself among those of his school, and only while he is there.
fn reports(
  whose : (@m.Asks[Report, @m.System], @m.Entity[Pupil], Report) -> Unit,
  once~ : @m.OnceFor[Report] = @m.reported(r => [r.number.col()]),
  erases~ : Array[Loose] = [lost],
) -> Array[@m.Module] {
  let pupil_pen : @m.Pen[Pupil] = @m.pen(
    @m.name("Pupil"),
    c => {
      number: c.col("number", @m.int),
      school: c.refers("school_id", slot.name),
      name: c.held_by_itself(c.mutable("name", @m.personal(words))),
      state: c.erases(
        c.state("state", all=[from_on, lost], born=[from_on]),
        on=erases,
      ),
    },
    keys=p => {
      [
        @m.key(
          [p.school.col(), p.number.col()],
          while_=p.state.in_([from_on]),
          or_refuse=berth_taken,
        ),
      ]
    },
  )
  let pupil : @m.Entity[Pupil] = pupil_pen.entity()
  let report : @m.Interaction[Report, Unit, @m.System] = @m.interaction(
    "Report",
    who=@m.system,
    outcome=@m.done(),
    i => {
      let r : Report = {
        digests: i.digests(@m.digest_key("told")),
        number: i.arg("number", @m.int),
        school: i.arg_id("school_id", slot.name, @m.anyones()),
        pupil: i.arg_id(
          "pupil_id",
          pupil.name,
          @m.anyones().on_its_own(why="he may be of another school"),
        ),
        words: i.arg("words", @m.personal(words)),
      }
      whose(i, pupil, r)
      r
    },
    once~,
  )
  [@m.module_("m", [pupil.part(), report.part()])]
}

///|
/// By his number in his school, while he is there.
fn by_number(
  i : @m.Asks[Report, @m.System],
  pupil : @m.Entity[Pupil],
  r : Report,
) -> Unit {
  ignore(
    i.held_by_one(
      r.words,
      pupil,
      by=p => [p.number.told_by(r.number), p.school.told_by(r.school)],
      while_=p => p.state.in_([from_on]),
    ),
  )
}

///|
let reported : Array[Example] = [
  opened(
    "reported_named",
    "the item that says who he is",
    reports((i, _, r) => ignore(i.held_by(r.words, r.pupil))),
    [
      "== callers", "system", "Pupil.name text(0..9) personal of Pupil(id)", "Pupil.state state on|lost erases on lost",
      "== personal data that is reported, and whose it is", "Report.words: of Pupil(pupil_id)",
      "Pupil: state = lost   [no rule brings one there, so nothing does]", "== interactions",
      "Report <- system", "  school_id: Slot, anyone's", "  pupil_id: Pupil, anyone's, on its own because \"he may be of another school\"",
      "== refusals", "berth_taken: another Pupil has the same school_id, number, while state = on",
      "== declared, and NOT TOLD HERE YET", "Pupil: a key that holds in some states only (while_=)",
      "Report: digests its decision makes (digests)", "Report: that the same thing is done once (once=)",
    ],
  ),
  opened(
    "reported_found",
    "a key of his, two columns of it and in some states",
    reports(by_number),
    [
      "== callers", "system", "Pupil.name text(0..9) personal of Pupil(id)", "Pupil.state state on|lost erases on lost",
      "== personal data that is reported, and whose it is", "Report.words: of the Pupil whose number is number and school_id is school_id",
      "Pupil: state = lost   [no rule brings one there, so nothing does]", "== interactions",
      "Report <- system", "  school_id: Slot, anyone's", "  pupil_id: Pupil, anyone's, on its own because \"he may be of another school\"",
      "== refusals", "berth_taken: another Pupil has the same school_id, number, while state = on",
      "== declared, and NOT TOLD HERE YET", "Pupil: a key that holds in some states only (while_=)",
      "Report: digests its decision makes (digests)", "Report: that the same thing is done once (once=)",
    ],
  ),
  opened(
    "reported_nobodys",
    "nobody says whose it is",
    reports((_, _, _) => ()),
    [
      "== callers", "system", "Pupil.name text(0..9) personal of Pupil(id)", "Pupil.state state on|lost erases on lost",
      "== personal data that is reported, and whose it is", "Report.words: NOBODY'S   [nobody says whose it is: while it is not done, erasing somebody does not reach it, and it is told of among what is unfinished until it is closed (held_by, held_by_one)]",
      "Pupil: state = lost   [no rule brings one there, so nothing does]", "== interactions",
      "Report <- system", "  school_id: Slot, anyone's", "  pupil_id: Pupil, anyone's, on its own because \"he may be of another school\"",
      "== refusals", "berth_taken: another Pupil has the same school_id, number, while state = on",
      "== declared, and NOT TOLD HERE YET", "Pupil: a key that holds in some states only (while_=)",
      "Report: digests its decision makes (digests)", "Report: that the same thing is done once (once=)",
    ],
  ),
  refused(
    "held_by_no_key",
    "more than one pupil may have the number",
    reports((i, pupil, r) => {
      ignore(
        i.held_by_one(r.words, pupil, by=p => [p.number.told_by(r.number)]),
      )
    }),
    [
      "C18 Report.words: is held by the Pupil with (number), which is not one of its keys: more than one could have the same",
    ],
  ),
  refused(
    "item_held_twice",
    "named, and found besides",
    reports((i, pupil, r) => {
      ignore(i.held_by(r.words, r.pupil))
      by_number(i, pupil, r)
    }),
    [
      "C18 Report.words: is said to be of two people. It is of one, and is erased with that person: keep one of held_by and held_by_one",
    ],
  ),
  refused(
    "nothing_personal_in_item",
    "a number is nobody's",
    reports((i, _, r) => {
      ignore(i.held_by(r.words, r.pupil))
      ignore(i.held_by(r.number, r.pupil))
    }),
    [
      "C18 Report.number: is said to be somebody's, and nothing in it is personal: write personal(..), or take held_by away",
    ],
  ),
  refused(
    "found_and_not_reported",
    "not kept before it is done",
    reports(by_number, once=@m.once_per(r => [r.number.col()])),
    [
      "C18 Report.words: says by which key whoever it is of is found (held_by_one), and that is asked of what is kept before it is done: write once=reported(..), or let the payload name him and write held_by",
    ],
  ),
]
