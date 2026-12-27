// Personal data another system answers: whose it can be said to be, and how that is listed.

///|
priv struct Person {
  name : @m.Field[Person, @m.Personal[String], @m.Mutable]
  state : @m.Field[Person, Loose, @m.Staged]
}

///|
priv struct Inquiry {
  person : @m.Field[Inquiry, @m.Id[Person], @m.Link]
  state : @m.Field[Inquiry, Loose, @m.Staged]
}

///|
let asked_now : Loose = { text: "asked", next: ["told", "silent"], }

///|
let told_us : Loose = { text: "told", next: [], }

///|
let silent : Loose = { text: "silent", next: [], }

///|
priv struct Answer {
  person : @m.Field[Answer, @m.Id[Person], @m.Link]
  inquiry : @m.Field[Answer, @m.Id[Inquiry], @m.Link]
  words : @m.Field[Answer, @m.Personal[String], @m.Fixed]
}

///|
fn answers(
  whose : (
    @m.Receipt[Inquiry, Answer],
    @m.Entity[Inquiry],
    @m.Entity[Person],
    Answer,
  ) -> Unit,
  more~ : Array[@m.Part] = [],
) -> Array[@m.Module] {
  let person_pen : @m.Pen[Person] = @m.pen(@m.name("Person"), c => {
    name: c.held_by_itself(c.mutable("name", @m.personal(words))),
    state: c.erases(c.state("state", all=[from_on, lost], born=[from_on]), on=[
      lost,
    ]),
  })
  let person = person_pen.entity()
  let inquiry_pen : @m.Pen[Inquiry] = @m.pen(@m.name("Inquiry"), c => {
    person: c.refers("person_id", person.name),
    state: c.state("state", all=[asked_now, told_us, silent], born=[asked_now]),
  })
  let inquiry = inquiry_pen.entity()
  let why = "for this example"
  let inquire : @m.Process[Inquiry, Answer] = inquiry_pen.process(
    "Inquire",
    state=x => x.state,
    starts=[asked_now],
    sends=x => [x[inquiry.f.state].sent("state")],
    retry=@m.retry(times=2, within=@m.minutes(1)),
    receipt=c => {
      let r = Answer::{
        person: c.refers("person_id", person.name),
        inquiry: c.refers("inquiry_id", inquiry.name),
        words: c.col("words", @m.personal(words)),
      }
      whose(c, inquiry, person, r)
      r
    },
    completed=(_, x, _) => {
      @m.always(
        inquiry_pen.apply(
          x.moves(inquiry.f.state, from=[asked_now], to=told_us),
        ),
      )
    },
    failed=(x, _) => {
      @m.always(
        inquiry_pen.apply(x.moves(inquiry.f.state, from=[asked_now], to=silent)),
      )
    },
    unknown=silent,
    look_up=@m.never_look_up(why~),
    turned=@m.turned_only_recorded(why~),
    late=@m.late_only_recorded(why~),
  )
  [
    @m.module_(
      "m",
      [
        person.part(),
        inquiry.part(),
        inquire.part(),
        @m.unfinished_goes_to(@m.system).part(),
        ..more,
      ],
    ),
  ]
}

///|
let answered : Array[Example] = [
  opened(
    "answered_named",
    "an item of the answer says who he is",
    answers((c, _, _, r) => ignore(c.held_by(r.words, r.person))),
    [
      "== callers", "system", "Inquiry.state state asked|told|silent", "Person.name text(0..9) personal of Person(id)",
      "Person.state state on|lost erases on lost", "== personal data that is answered, and whose it is",
      "Inquire.words: of Person(person_id)", "Person: state = lost   [no rule brings one there, so nothing does]",
      "== what may still come later", "Inquire: an answer that comes when another rule has taken the Inquiry on is only kept, for somebody to look at, because \"for this example\"",
      "== let through, and why", "Inquire: an answer that says the opposite of the one before it is only kept, because \"for this example\"",
      "Inquire: the other side is never asked what became of a request, because \"for this example\"",
      "== declared, and NOT TOLD HERE YET", "Inquire: a process", "m: where goes what could not be done (unfinished_..)",
    ],
  ),
  opened(
    "answered_through",
    "a row the answer names is his",
    answers((c, inquiry, _, r) => {
      ignore(c.held_by(r.words, r.inquiry.then(inquiry.f.person)))
    }),
    [
      "== callers", "system", "Inquiry.state state asked|told|silent", "Person.name text(0..9) personal of Person(id)",
      "Person.state state on|lost erases on lost", "== personal data that is answered, and whose it is",
      "Inquire.words: of Person(inquiry_id.person_id)", "Person: state = lost   [no rule brings one there, so nothing does]",
      "== what may still come later", "Inquire: an answer that comes when another rule has taken the Inquiry on is only kept, for somebody to look at, because \"for this example\"",
      "== let through, and why", "Inquire: an answer that says the opposite of the one before it is only kept, because \"for this example\"",
      "Inquire: the other side is never asked what became of a request, because \"for this example\"",
      "== declared, and NOT TOLD HERE YET", "Inquire: a process", "m: where goes what could not be done (unfinished_..)",
    ],
  ),
  opened(
    "answered_host",
    "the row it was sent for is his",
    answers((c, inquiry, _, r) => {
      ignore(c.held_by_host(r.words, inquiry.f.person))
    }),
    [
      "== callers", "system", "Inquiry.state state asked|told|silent", "Person.name text(0..9) personal of Person(id)",
      "Person.state state on|lost erases on lost", "== personal data that is answered, and whose it is",
      "Inquire.words: of Person(person_id)", "Person: state = lost   [no rule brings one there, so nothing does]",
      "== what may still come later", "Inquire: an answer that comes when another rule has taken the Inquiry on is only kept, for somebody to look at, because \"for this example\"",
      "== let through, and why", "Inquire: an answer that says the opposite of the one before it is only kept, because \"for this example\"",
      "Inquire: the other side is never asked what became of a request, because \"for this example\"",
      "== declared, and NOT TOLD HERE YET", "Inquire: a process", "m: where goes what could not be done (unfinished_..)",
    ],
  ),
  refused(
    "answered_nobodys",
    "nobody says whose it is",
    answers((_, _, _, _) => ()),
    [
      "C18 Inquire.words: is personal, and an answer is kept until it is done, and longer where it cannot be done: say whose it is, or erasing will not find it there. Where the answer names him, receipt=c => .. c.held_by(c.col(..), who); where the Inquiry it was sent for does, c.held_by_host(c.col(..), its reference to him); where that Inquiry is he, c.held_by_itself(c.col(..))",
    ],
  ),
  refused(
    "answer_held_twice",
    "he is named, and the row it was sent for is his besides",
    answers((c, inquiry, _, r) => {
      ignore(c.held_by(r.words, r.person))
      ignore(c.held_by_host(r.words, inquiry.f.person))
    }),
    [
      "C18 Inquire.words: is said to be of two people. It is of one, and is erased with that person: keep one of held_by, held_by_host and held_by_itself",
    ],
  ),
  refused(
    "personal_setting",
    "every event that goes by it would keep it",
    answers((c, _, _, r) => ignore(c.held_by(r.words, r.person)), more=[
      @m.setting("signed_by", @m.personal(words)).part(),
    ]),
    [
      "C18 the setting signed_by: is personal, and a setting is nobody's: every event that goes by it would keep it, and erasing would not find it there. Keep it in a column of whomever it is of, or write not_personal(.., why=..)",
    ],
  ),
]
