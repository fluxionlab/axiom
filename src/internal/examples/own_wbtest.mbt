///|
/// States that say whatever a test wants of them: what each is stored as, and where it goes on to.
priv struct Loose {
  text : String
  next : Array[String]
}

///|
impl @m.Choice for Loose with fn text(self) {
  self.text
}

///|
impl @m.State for Loose with fn next(self) {
  self.next.map(text => { text, next: [], })
}

///|
priv struct One[T, K] {
  one : @m.Field[One[T, K], T, K]
}

///|
/// An entity `X` with a single column, in a module of its own.
fn[T, K] only(
  column : (@m.Columns[One[T, K]]) -> @m.Field[One[T, K], T, K],
) -> Array[@m.Module] {
  let x = @m.pen(@m.name("X"), c => { one: column(c), }).entity()
  [@m.module_("m", [x.part()])]
}

///|
fn graph(
  all : Array[Loose],
  born : Array[Loose],
  erases? : Array[Loose],
) -> Array[@m.Module] {
  only(c => {
    let state = c.state("state", all~, born~)
    match erases {
      Some(on) => c.erases(state, on~)
      None => state
    }
  })
}

///|
let on : Loose = { text: "on", next: ["off"], }

///|
let off : Loose = { text: "off", next: [], }

///|
fn refused(
  id : String,
  about : String,
  modules : Array[@m.Module],
  words : Array[String],
) -> Example {
  { id, about, modules, refused: words, listed: [], }
}

///|
priv struct Paper {
  by : @m.Field[Paper, @m.Id[User], @m.Stamped]
  to : @m.Field[Paper, @m.Id[Unit], @m.Once]
  text : @m.Field[Paper, @m.Personal[String], @m.Fixed]
}

///|
/// A text held by who wrote it and shared with whom `to` leads to.
fn shared(
  to : (@m.Columns[Paper]) -> @m.Field[Paper, @m.Id[Unit], @m.Once],
) -> Array[@m.Module] {
  let paper = @m.pen(@m.name("Paper"), c => {
    let by = c.caller("by", user_name)
    let to = to(c)
    let text = c.col("text", @m.personal(@m.text(least=0, most=200)))
    { by, to, text: c.shared_with(c.held_by(text, by), to), }
  }).entity()
  [@m.module_("m", [paper.part()])]
}

///|
/// A shop as an author has it in hand: whose it is never changes.
priv struct OtherShop {
  owner : @m.Field[OtherShop, @m.Id[User], @m.Stamped]
}

///|
/// Another declaration under the name of an entity that is there.
let other_shop_pen : @m.Pen[OtherShop] = @m.pen(@m.name("Shop"), c => {
  owner: c.caller("owner", user_name),
})

///|
let other_shop : @m.Entity[OtherShop] = other_shop_pen.entity()

///|
/// The entity that is in the module, where a shop belongs to whoever runs it now.
priv struct Shop {
  owner : @m.Field[Shop, @m.Points[User], @m.Derived]
}

///|
let shop_pen : @m.Pen[Shop] = @m.pen(@m.name("Shop"), c => {
  owner: c.derived("owner", @m.points_to(user_name, why="who runs it now")),
})

///|
let shop : @m.Entity[Shop] = shop_pen.entity()

///|
priv struct Note {
  shop : @m.Field[Note, @m.Id[OtherShop], @m.Link]
  text : @m.Field[Note, @m.Personal[String], @m.Fixed]
}

///|
let note_pen : @m.Pen[Note] = @m.pen(@m.name("Note"), c => {
  let shop = c.refers("shop_id", other_shop.name)
  {
    shop,
    text: c.held_by(
      c.col("text", @m.personal(@m.text(least=0, most=200))),
      shop.then(other_shop.f.owner),
    ),
  }
})

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
priv struct Bare {
  title : @m.Field[Bare, Int64, @m.Fixed]
}

///|
let own : Array[Example] = [
  // ---- states
  refused(
    "stored_twice",
    "two states with one text",
    graph([on, off, off], [on]),
    [
      "C1 X.state: two states are both stored as off: give each a text of its own",
    ],
  ),
  refused("no_birth", "no state to begin with", graph([on, off], []), [
    "C1 X.state: there is no state to be born in: name at least one in born=",
  ]),
  refused("not_listed", "a state all= forgets", graph([on], [on]), [
    "C1 X.state: it can come to state off, which all= does not list",
  ]),
  refused(
    "not_reached",
    "a state nothing leads to",
    graph([on, off, { text: "lost", next: ["off"], }], [on]),
    ["C1 X.state: nothing leads to state lost"],
  ),
  refused(
    "erases_none",
    "erases= without a state",
    graph([on, off], [on], erases=[]),
    ["C18 X.state: erases names no state: write one that can be reached"],
  ),
  refused(
    "erases_elsewhere",
    "erases on a state that is none of its own",
    graph([on, off], [on], erases=[{ text: "gone", next: [], }]),
    [
      "C18 X.state: erases on gone, which is no state of it: write one that can be reached",
      "C18 X.state: erases a X, and nothing personal is held by one",
    ],
  ),
  // ---- names and types
  refused(
    "unregistered",
    "a reference to an entity no module has",
    only(c => c.refers("to_id", (@m.name("Nowhere") : @m.Name[Bare]))),
    [
      "C2 Nowhere: this entity is in no module, and is used by X.to_id: list its part in one",
    ],
  ),
  refused("named_id", "a column called id", only(c => c.col("ID", @m.int)), [
    "C2 X.ID: every row has an id already: give the column another name",
  ]),
  refused("named_badly", "a name with a dot", only(c => c.col("a.b", @m.int)), [
    "C2 X.a.b: will not do as a name: letters, digits and _ only, a letter first",
  ]),
  refused(
    "column_twice",
    "two columns whose names differ in capitals",
    only(c => {
      ignore(c.col("title", @m.int))
      c.col("Title", @m.int)
    }),
    ["C2 X.Title: two columns have this name, capitals aside: rename one"],
  ),
  refused(
    "optional_twice",
    "optional inside optional",
    only(c => c.col("n", @m.opt(@m.opt(@m.int)))),
    [
      "C2 X.n: is optional twice, and an empty value inside could not be told from none: write opt once",
    ],
  ),
  refused(
    "secret_of_none",
    "a secret that may be empty, the other way round",
    only(c => {
      c.mutable(
        "pin",
        @m.secret(
          @m.opt(@m.not_personal(@m.text(least=1, most=9), why="a code")),
        ),
      )
    }),
    [
      "C2 X.pin: a secret that may be empty is written opt(secret(..)): of secret(opt(..)) no rule could empty it",
    ],
  ),
  refused(
    "personal_apart_and_kept",
    "personal data inside optional, in a column that is kept",
    only(c => {
      c.held_by_itself(
        c.mutable("tel", @m.opt(@m.personal(@m.text(least=1, most=9)))),
      )
    }),
    [
      "C18 X.tel: personal and on_record go on the outside, as in personal(opt(text))",
    ],
  ),
  refused(
    "personal_apart_twice",
    "computed personal data that is optional outside and inside",
    only(c => {
      c.held_by_itself(
        c.derived("tel", @m.opt(@m.personal(@m.opt(@m.text(least=1, most=9))))),
      )
    }),
    [
      "C2 X.tel: is optional twice, and an empty value inside could not be told from none: write opt once",
      "C8 X.tel: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
    ],
  ),
  refused(
    "no_text",
    "a text that is longer than it may be",
    only(c => {
      c.col("code", @m.not_personal(@m.text(least=9, most=2), why="a code"))
    }),
    [
      "C2 X.code: no text has at least 9 and at most 2 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    ],
  ),
  refused(
    "no_decimal",
    "more digits than are kept",
    only(c => c.col("price", @m.decimal(20, 2))),
    [
      "C2 X.price: decimal(20, 2) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
  ),
  refused(
    "named_by_digit",
    "a name that begins with a digit",
    only(c => c.col("2nd", @m.int)),
    [
      "C2 X.2nd: will not do as a name: letters, digits and _ only, a letter first",
    ],
  ),
  refused(
    "named_at_length",
    "a name of 64 letters",
    only(c => {
      c.col(
        "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn", @m.int,
      )
    }),
    [
      "C2 X.nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn: the name is longer than 63 characters",
    ],
  ),
  refused(
    "edit_in_column",
    "a change kept in a column",
    only(c => c.col("n", @m.edit(@m.int))),
    [
      "C2 X.n: edit(..) is what a payload says of a column: a column and a claim hold the value itself",
    ],
  ),
  refused(
    "empty_text",
    "a text of no characters",
    only(c => {
      c.col("code", @m.not_personal(@m.text(least=0, most=0), why="a code"))
    }),
    [
      "C2 X.code: no text has at least 0 and at most 0 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    ],
  ),
  refused(
    "less_than_no_text",
    "fewer than no characters",
    only(c => {
      c.col("code", @m.not_personal(@m.text(least=-1, most=2), why="a code"))
    }),
    [
      "C2 X.code: no text has at least -1 and at most 2 characters: least= is 0 or more, and most= is 1 or more and no less than least=",
    ],
  ),
  refused(
    "digits_after_the_point",
    "more digits after the point than in all",
    only(c => c.col("price", @m.list(@m.decimal(2, 3)))),
    [
      "C2 X.price: decimal(2, 3) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
  ),
  refused(
    "less_than_no_digits",
    "fewer than no digits after the point",
    only(c => c.col("price", @m.decimal(2, -1))),
    [
      "C2 X.price: decimal(2, -1) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
  ),
  refused(
    "no_digits",
    "no digits",
    only(c => c.col("price", @m.decimal(0, 0))),
    [
      "C2 X.price: decimal(0, 0) cannot be kept: 1 to 18 digits, and no more of them after the point than there are",
    ],
  ),
  refused(
    "no_vector",
    "a vector without a dimension",
    only(c => c.col("near", @m.vector(0))),
    ["C2 X.near: a vector of 0 numbers holds nothing: it takes at least 1"],
  ),
  refused(
    "no_choice",
    "a choice of nothing",
    only(c => c.col("kind", @m.one_of(([] : Array[Loose])))),
    [
      "C2 X.kind: there is nothing to choose from: one_of names at least one value",
    ],
  ),
  refused(
    "same_choice",
    "two choices with one text",
    only(c => c.col("kind", @m.one_of([off, off]))),
    [
      "C2 X.kind: two choices are both stored as off: give each a text of its own",
    ],
  ),
  refused(
    "starts",
    "born with a value that is too long",
    only(c => {
      c.kept(
        "code",
        @m.not_personal(@m.text(least=1, most=2), why="a code"),
        starts="abc",
      )
    }),
    [
      "C2 X.code: starts= is a value the column does not take: it takes text of at most 2 characters",
    ],
  ),
  refused(
    "tail_length",
    "the last nine characters",
    only(c => {
      let phone = c.held_by_itself(
        c.col("phone", @m.personal(@m.text(least=0, most=20))),
      )
      c.tail("tail", of=phone, keep=9)
    }),
    ["C2 X.tail: a tail column keeps 1 to 4 characters"],
  ),
  refused(
    "tail_held",
    "whose the last characters are, said again",
    only(c => {
      let phone = c.held_by_itself(
        c.col("phone", @m.personal(@m.text(least=0, most=20))),
      )
      c.held_by_itself(c.tail("tail", of=phone, keep=4))
    }),
    [
      "C18 X.tail: is his whose phone is, and is erased with it: take held_by away here",
    ],
  ),
  refused(
    "owner_by_no_reference",
    "the way to the owner goes along a column that is not there",
    [
      {
        let shop_pen : @m.Pen[Bare] = @m.pen(@m.name("Shop"), c => {
          title: c.col("title", @m.int),
        })
        let shop : @m.Entity[Bare] = shop_pen.entity()
        @m.module_("m", [shop.part(), note.part()])
      },
    ],
    ["C2 Note.text: Shop.owner is not a column that points at User"],
  ),
  refused(
    "owner_as_not_declared",
    "whose it is changes in the module, and not in the declaration in hand",
    [@m.module_("m", [shop.part(), note.part()])],
    [
      "C8 Shop.owner: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
      "C2 Note.text: Shop.owner is not as declared in its module: the type, the marks or the owner differ",
    ],
  ),
  // ---- whose the data are, and who may see them too
  refused(
    "shared_derived",
    "shared along a reference that is computed",
    shared(c => {
      c
      .derived("to", @m.points_to(user_name, why="who asked last"))
      .written_once()
    }),
    [
      "C8 Paper.to: is derived, and nothing computes it: say how in the wires of a module, with compute(..), or leave it out",
      "C18 Paper.text: shared_with goes by Paper.to, which is derived and changes along with other rows: several people in turn would see it, and none on record. Only one fixed at birth will do, or one written once (written_once)",
    ],
  ),
  refused(
    "shared_not_optional",
    "shared along a reference that is there from birth and changes",
    shared(c => {
      c.mutable("to", @m.points_to(user_name, why="passed on")).written_once()
    }),
    [
      "C18 Paper.text: shared_with goes by Paper.to, which may change. Only one written once will do: optional, and none at birth",
    ],
  ),
  {
    id: "shared_once",
    about: "the same along one that is absent at birth",
    modules: shared(c => {
      c
      .mutable("to", @m.opt(@m.points_to(user_name, why="told once")))
      .written_once()
    }),
    refused: [],
    listed: [
      "Paper.by id -> User, stamped: who is calling", "Paper.text text(0..200) personal of User(by) shared with User(to)",
      "Paper.to points? -> User, MUTABLE because \"told once\"",
    ],
  },
]
