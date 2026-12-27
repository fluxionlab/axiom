// Rows that do not overlap: what of it can be declared, and how it is listed.

///|
priv struct Berth {
  slot : @m.Field[Berth, @m.Id[Slot], @m.Link]
  note : @m.Field[Berth, Json, @m.Fixed]
  code : @m.Field[Berth, @m.Secret[String], @m.Fixed]
  above : @m.Field[Berth, Int64, @m.Derived]
  from : @m.Field[Berth, @m.Time, @m.Mutable]
  until : @m.Field[Berth, @m.Time?, @m.Mutable]
  day : @m.Field[Berth, @m.Date?, @m.Mutable]
  state : @m.Field[Berth, Loose, @m.Staged]
}

///|
let berth_taken : @m.Refusal = @m.refusal("berth_taken", status=409)

///|
fn berths(apart : (Berth) -> Array[@m.Apart[Berth]]) -> Array[@m.Module] {
  let berth = @m.pen(
    @m.name("Berth"),
    c => {
      let berth : Berth = {
        slot: c.refers("slot_id", slot.name),
        note: c.col("note", @m.not_personal(@m.json, why="a plan of it")),
        code: c.col("code", @m.secret(words)),
        above: c.derived("above", @m.int),
        from: c.mutable("from", @m.time),
        until: c.mutable("until", @m.opt(@m.time)),
        day: c.mutable("day", @m.opt(@m.date)),
        state: c.state("state", all=[from_on, lost], born=[from_on]),
      }
      berth
    },
    apart~,
  ).entity()
  [
    @m.module_("m", [berth.part()], wires=w => {
      w.compute(berth.f.above, @m.lookup(berth.f.slot.then(slot.f.price)))
    }),
  ]
}

///|
let lost : Loose = { text: "lost", next: [], }

///|
fn berth_refused(
  id : String,
  about : String,
  apart : (Berth) -> Array[@m.Apart[Berth]],
  until : String,
  why : String,
) -> Example {
  refused(id, about, berths(apart), [
    "C71 Berth, no two overlap from from to \{until}: \{why}",
  ])
}

///|
let apart : Array[Example] = [
  opened(
    "no_overlap",
    "among some states only, and among all, by two columns",
    berths(b => {
      [
        @m.no_overlap(
          [b.slot.col()],
          from=b.from,
          until=b.until,
          while_=b.state.in_([from_on]),
          or_refuse=berth_taken,
        ),
        @m.no_overlap(
          [b.slot.col(), b.state.col()],
          from=b.from,
          until=b.until,
          or_refuse=berth_taken,
        ),
      ]
    }),
    [
      "Berth.above int", "Berth.code secret text(0..9)   [has no owner: nobody can see it]",
      "Berth.note json not personal (\"a plan of it\")", "Berth.state state on|lost",
      "== rows that never overlap", "Berth: from from to until, no two with the same slot_id, state, else berth_taken",
      "Berth: from from to until, no two with the same slot_id, while state = on, else berth_taken",
      "== refusals", "berth_taken:", "  a Berth overlaps with another of the same slot_id",
      "  a Berth overlaps with another of the same slot_id, state", "== declared, and NOT TOLD HERE YET",
      "Berth.above: how a derived column is computed (compute)", "== nobody has said whether it is personal",
      "Berth.code: free text, and nobody says whether it is personal: if it is, write personal(..) and held_by; if not, write not_personal(.., why=..)",
    ],
  ),
  berth_refused(
    "apart_of_nothing",
    "by no column",
    b => [@m.no_overlap([], from=b.from, until=b.until, or_refuse=berth_taken)],
    "until",
    "it is not said which rows are not to overlap: name at least one column that they have the same",
  ),
  berth_refused(
    "apart_by_json",
    "by a column that is no single value",
    b => {
      [
        @m.no_overlap(
          [b.note.col()],
          from=b.from,
          until=b.until,
          or_refuse=berth_taken,
        ),
      ]
    },
    "until",
    "note is not one value that is the same or not: name a column with an id, a text, a number or a choice",
  ),
  berth_refused(
    "apart_by_secret",
    "by a secret",
    b => {
      [
        @m.no_overlap(
          [b.code.col()],
          from=b.from,
          until=b.until,
          or_refuse=berth_taken,
        ),
      ]
    },
    "until",
    "code is secret: whoever is refused would know that somebody else has the same",
  ),
  berth_refused(
    "apart_by_what_is_above",
    "by a column that is read from the row above",
    b => {
      [
        @m.no_overlap(
          [b.above.col()],
          from=b.from,
          until=b.until,
          or_refuse=berth_taken,
        ),
      ]
    },
    "until",
    "above is read from another row and not kept in this one, so the database cannot tell by it which rows belong together",
  ),
  berth_refused(
    "apart_from_a_moment_to_a_day",
    "a moment and a day",
    b => {
      [
        @m.no_overlap(
          [b.slot.col()],
          from=b.from,
          until=b.day,
          or_refuse=berth_taken,
        ),
      ]
    },
    "day",
    "it begins with from and ends with day, and these are not of one type",
  ),
  berth_refused(
    "apart_from_itself",
    "the same column twice",
    b => {
      [
        @m.no_overlap(
          [b.slot.col()],
          from=b.from,
          until=b.from,
          or_refuse=berth_taken,
        ),
      ]
    },
    "from",
    "it begins and ends with the same column, from",
  ),
  berth_refused(
    "apart_in_no_state",
    "among no state",
    b => {
      [
        @m.no_overlap(
          [b.slot.col()],
          from=b.from,
          until=b.until,
          while_=b.state.in_([]),
          or_refuse=berth_taken,
        ),
      ]
    },
    "until",
    "while_= names no state of state, so that no row would count",
  ),
]
