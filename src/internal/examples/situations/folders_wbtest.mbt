// Drawers with folders, folders with sheets. What a rule may come to is told by what is declared:
// through references, past rows that nobody has read yet, and with all that goes along when a row goes.

///|
struct Drawer {
  most : @m.Field[Drawer, Int64, @m.Mutable]
}

///|
let drawer_pen : @m.Pen[Drawer] = @m.pen(@m.name("Drawer"), c => {
  most: c.mutable("most", @m.int),
})

///|
let drawer : @m.Entity[Drawer] = drawer_pen.entity()

///|
struct Folder {
  drawer : @m.Field[Folder, @m.Id[Drawer], @m.Link]
  n : @m.Field[Folder, Int64, @m.Mutable]
  sum : @m.Field[Folder, Int64, @m.Derived]
}

///|
let folder_pen : @m.Pen[Folder] = @m.pen(@m.name("Folder"), c => {
  drawer: c.refers("drawer_id", drawer.name),
  n: c.mutable("n", @m.int),
  sum: c.derived("sum", @m.int),
})

///|
let folder : @m.Entity[Folder] = folder_pen.entity()

///|
/// It goes with its folder, and with the sheet it is pinned to.
struct Sheet {
  folder : @m.Field[Sheet, @m.Id[Folder], @m.Link]
  pinned : @m.Field[Sheet, @m.Id[Sheet]?, @m.Link]
  k : @m.Field[Sheet, Int64, @m.Mutable]
  n : @m.Field[Sheet, Int64, @m.Mutable]
}

///|
let sheet_name : @m.Name[Sheet] = @m.name("Sheet")

///|
let sheet_pen : @m.Pen[Sheet] = @m.pen(
  sheet_name,
  c => {
    folder: c.refers("folder_id", folder.name, on_remove=@m.RemoveToo),
    pinned: c.refers_opt("pinned_id", sheet_name, on_remove=@m.RemoveToo),
    k: c.mutable("k", @m.int),
    n: c.mutable("n", @m.int),
  },
  keys=c => [@m.key([c.k.col()], or_refuse=no)],
)

///|
let sheet : @m.Entity[Sheet] = sheet_pen.entity()

///|
/// Somebody tidies two folders and a sheet.
struct File_ {
  one : @m.Field[File_, @m.Id[Folder], @m.Found]
  two : @m.Field[File_, @m.Id[Folder], @m.Found]
  sheet : @m.Field[File_, @m.Id[Sheet], @m.Found]
}

///|
let file_ : @m.Interaction[File_, Unit, @m.System] = @m.interaction(
  "File",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let why = "for this example"
    {
      one: i.arg_row("one", folder.name, missing=no, on_its_own=why),
      two: i.arg_row("two", folder.name, missing=no, on_its_own=why),
      sheet: i.arg_row("sheet", sheet.name, missing=no, on_its_own=why),
    }
  },
)

///|
/// Somebody puts new sheets into a folder.
struct Put_ {
  one : @m.Field[Put_, @m.Id[Folder], @m.Found]
  put : @m.Field[Put_, Array[Int64], @m.Told]
  rows : @m.Appends[Put_, Sheet]
}

///|
let put_ : @m.Interaction[Put_, Unit, @m.System] = @m.interaction(
  "Put",
  who=@m.system,
  outcome=@m.done(),
  i => {
    one: i.arg_row(
      "one",
      folder.name,
      missing=no,
      on_its_own="for this example",
    ),
    put: i.arg("put", @m.list(@m.int)),
    rows: i.appends(sheet),
  },
  decide=(_, args, i) => {
    args[i.put].map(k => {
      sheet_pen.row(i.rows, [
        sheet.f.folder.to(args[i.one]),
        sheet.f.pinned.to(None),
        sheet.f.k.to(k),
        sheet.f.n.to(1L),
      ])
    })
  },
)

///|
/// `sheets`: in which folder, 0 or 1, the number, n, and the place of the one it is pinned to. The
/// first is the one that is named. `apart`: the folders are in two drawers. What is there afterwards:
/// number and n of each sheet, n and total of each folder, and the number of each drawer. With `put` sheets with these
/// numbers are put into the first folder, and nothing is tidied.
async fn files(
  name : String,
  expect : String,
  sheets : Array[(Int32, Int64, Int64, Int32?)],
  rules : (File_) -> Array[@m.Step[File_]],
  put? : Array[Int64],
  apart~ : Bool = false,
  more~ : Array[@m.Part] = [],
  tables~ : Array[(String, String)] = [
    ("Sheet", "\"k\", \"n\""),
    ("Folder", "\"n\", \"sum\""),
    ("Drawer", "\"most\", 0"),
  ],
  wires~ : (@m.Wiring) -> Unit = _ => (),
  asks~ : String = "",
) -> Unit {
  let m = @m.module_(
    "files",
    [
      drawer.part(),
      folder.part(),
      sheet.part(),
      file_.part(),
      put_.part(),
      ..more,
    ],
    wires=w => {
      w.compute(
        folder.f.sum,
        @m.sum(sheet, by=sheet.f.folder, value=x => x[sheet.f.n]),
      )
      w.when_asked(file_, (i, _) => rules(i))
      wires(w)
    },
  )
  came(name, expect, m, tables, asks~, async fn(t) {
    let first = t.seed(drawer, [@trial.holds(drawer.f.most, 0L)])
    let second = if apart {
      t.seed(drawer, [@trial.holds(drawer.f.most, 0L)])
    } else {
      first
    }
    let folders = []
    for one in [(first, 1L), (second, 2L)] {
      folders.push(
        t.seed(folder, [
          @trial.holds(folder.f.drawer, one.0),
          @trial.holds(folder.f.n, one.1),
        ]),
      )
    }
    let ids : Array[@m.Id[Sheet]] = []
    for s in sheets {
      ids.push(
        t.seed(sheet, [
          @trial.holds(sheet.f.folder, folders[s.0]),
          @trial.holds(sheet.f.pinned, s.3.map(at => ids[at])),
          @trial.holds(sheet.f.k, s.1),
          @trial.holds(sheet.f.n, s.2),
        ]),
      )
    }
    let by = t.door().system("c")
    match put {
      Some(put) =>
        ignore(
          t
          .app()
          .dispatch(put_, by~, [put_.f.one.to(folders[0]), put_.f.put.to(put)]),
        )
      None =>
        ignore(
          t
          .app()
          .dispatch(file_, by~, [
            file_.f.one.to(folders[0]),
            file_.f.two.to(folders[1]),
            file_.f.sheet.to(ids[0]),
          ]),
        )
    }
  })
}

///|
/// The folder goes, and with it all that is in it: it is there that it meets others.
fn folder_goes(
  of : @m.Field[File_, @m.Id[Folder], @m.Found],
  place : Int32?,
) -> @m.Step[File_] {
  @m.at(folder, e => @m.by_id(e[of]), (x, _) => {
    in_its_turn(
      folder_pen,
      place,
      in_its_turn(sheet_pen, place, @m.always(folder_pen.apply(x.remove()))),
    )
  })
}

///|
/// The sheet with this number is given five, where there is one.
fn gives_five(k : Int64, place : Int32?) -> @m.Step[File_] {
  @m.at(
    sheet,
    _ => {
      @m.by_key(
        [sheet.f.k.matches(@m.lit(k))],
        missing=@m.skip(why="there is none"),
      )
    },
    (x, _) => {
      in_its_turn(
        sheet_pen,
        place,
        @m.always(sheet_pen.apply(x.set(sheet.f.n, @m.lit(5L)))),
      )
    },
  )
}

///|
async test "what goes along with a row is told as well as the row itself" {
  let folders_and_sheets = "File#1 ; File#2: which Folder there are, which Sheet there are"
  let each_its_own : Array[(Int32, Int64, Int64, Int32?)] = [
    (0, 1L, 1L, None),
    (0, 2L, 1L, None),
    (1, 3L, 1L, None),
  ]
  files("two folders go, each with its own sheets", " |  | 0 0", each_its_own, i => {
    [folder_goes(i.one, Some(0)), folder_goes(i.two, Some(1))]
  })
  files(
    "two folders go, each with its own sheets, and nothing is said",
    "needs an order",
    each_its_own,
    i => [folder_goes(i.one, None), folder_goes(i.two, None)],
    asks=folders_and_sheets,
  )
  // The third is in the one folder and pinned to a sheet of the other. Both take it along, but not
  // the same with it, so that it has to be said who is first; it is gone either way.
  let either : Array[(Int32, Int64, Int64, Int32?)] = [
    (1, 1L, 1L, None),
    (0, 2L, 1L, None),
    (0, 3L, 1L, Some(0)),
  ]
  files(
    "a sheet that would go with either",
    "needs an order",
    either,
    i => [folder_goes(i.one, None), folder_goes(i.two, None)],
    asks=folders_and_sheets,
  )
  for one in [(0, 1), (1, 0)] {
    files(
      "a sheet that would go with either, the folders one after the other",
      " |  | 0 0",
      either,
      i => [folder_goes(i.one, Some(one.0)), folder_goes(i.two, Some(one.1))],
    )
  }
  files(
    "a folder goes, and a sheet of the other is written to",
    "2 5 | 2 5 | 0 0",
    [(0, 1L, 1L, None), (1, 2L, 1L, None)],
    i => [folder_goes(i.one, Some(0)), gives_five(2L, Some(1))],
  )
  // Eight in a line, each pinned to the one before it; only the first is in the folder that goes.
  let line : Array[(Int32, Int64, Int64, Int32?)] = Array::makei(8, i => {
    if i == 0 {
      (0, 1L, 1L, None)
    } else {
      (1, i.to_int64() + 1L, 1L, Some(i - 1))
    }
  })
  line.push((1, 9L, 1L, None))
  files("the last of eight in a line is written to", "needs an order", line, i => {
    [folder_goes(i.one, None), gives_five(8L, None)]
  })
  files(
    "one beside the line is written to, and nothing is said",
    "needs an order",
    line,
    i => [folder_goes(i.one, None), gives_five(9L, None)],
    asks="File#1 ; File#2: which Sheet there are",
  )
  files("one beside the line is written to", "9 5 | 2 5 | 0 0", line, i => {
    [folder_goes(i.one, Some(0)), gives_five(9L, Some(1))]
  })
  files("it is written to first, and then it goes", "9 1 | 2 1 | 0 0", line, i => {
    [folder_goes(i.one, Some(1)), gives_five(8L, Some(0))]
  })
  files("it has gone when it would be written to", "9 1 | 2 1 | 0 0", line, i => {
    [folder_goes(i.one, Some(0)), gives_five(8L, Some(1))]
  })
}

///|
/// The one that goes is found by its number, and leaves this number. The one pinned to it leaves its own.
async test "a sheet found by its number goes, and one pinned to it" {
  let f = sheet.f
  let goes = (place : Int32?) => {
    @m.at(
      sheet,
      _ => @m.by_key([f.k.matches(@m.lit(1L))], missing=@m.skip(why="none")),
      (x, _ : @m.Event[Sheet, File_]) => {
        in_its_turn(sheet_pen, place, @m.always(sheet_pen.apply(x.remove())))
      },
    )
  }
  let looks = (i : File_, k : Int64, place : Int32?) => {
    @m.at(
      sheet,
      e => {
        @m.by_key(
          [f.k.matches(@m.lit(k))],
          missing=sheet_pen.births(_ => {
            [
              f.folder.from(e[i.two]),
              f.pinned.from(@m.none()),
              f.k.from(@m.lit(k)),
              f.n.from(@m.lit(7L)),
            ]
          }),
        )
      },
      (_, _) => {
        in_its_turn(sheet_pen, place, @m.always(@m.skip(why="there is one")))
      },
    )
  }
  let pinned : Array[(Int32, Int64, Int64, Int32?)] = [
    (0, 1L, 1L, None),
    (0, 2L, 1L, Some(0)),
    (1, 3L, 1L, None),
  ]
  // Whether the number is that of the one that goes, of the one that goes along or of another, it is asked alike. After
  // they have gone both numbers are free, and before that there is one with each.
  for
    one in [
      (1L, "1 7, 3 1 | 1 0, 2 8 | 0 0"),
      (2L, "2 7, 3 1 | 1 0, 2 8 | 0 0"),
      (3L, "3 1 | 1 0, 2 1 | 0 0"),
    ] {
    let (k, afterwards) = one
    files(
      "number \{k} is looked for",
      "needs an order",
      pinned,
      i => [goes(None), looks(i, k, None)],
      asks="File#1 ; File#2: which Sheet there are",
    )
    files("number \{k} is looked for afterwards", afterwards, pinned, i => {
      [goes(Some(0)), looks(i, k, Some(1))]
    })
    files("number \{k} is looked for before", "3 1 | 1 0, 2 1 | 0 0", pinned, i => {
      [goes(Some(1)), looks(i, k, Some(0))]
    })
  }
}

///|
/// The folder goes and the sheet in it goes along, so that the number of the sheet is free. It is nobody's
/// then: the folder, by whose going it came free, does not get it, and what is done to the sheet with this
/// number is not done to the folder, which has a column `n` as well.
async test "a row by whose going a number comes free is not the one that has it then" {
  files(
    "the drawer is told what the folder had",
    " | 2 0 | 1 0",
    [(0, 8L, 1L, None)],
    i => {
      [
        folder_goes(i.one, Some(1)),
        gives_five(8L, Some(2)),
        @m.at(drawer, e => @m.by_id(e[i.two.then(folder.f.drawer)]), (x, e) => {
          // It goes by a folder, and the first takes one away: afterwards there is none to read of.
          folder_pen.in_turn(
            place=0,
            @m.always(
              drawer_pen.apply(x.set(drawer.f.most, e[i.one.then(folder.f.n)])),
            ),
          )
        }),
      ]
    },
  )
}

///|
async test "how far a rule reaches does not hang on what has been read already" {
  let f = drawer.f
  let marks = (
    of : (@m.Event[Drawer, File_]) -> @m.Expr[Drawer, File_, @m.Id[Drawer]],
    n : Int64,
    place : Int32?,
  ) => {
    @m.at(drawer, e => @m.by_id(of(e)), (x, _) => {
      in_its_turn(
        drawer_pen,
        place,
        @m.always(drawer_pen.apply(x.set(f.most, @m.lit(n)))),
      )
    })
  }
  // The folder of the sheet is read by nobody else.
  let both = (i : File_, first : Int32?, second : Int32?) => {
    [
      marks(e => e[i.one.then(folder.f.drawer)], 3L, first),
      marks(
        e => e[i.sheet.then(sheet.f.folder).then(folder.f.drawer)],
        4L,
        second,
      ),
    ]
  }
  let one : Array[(Int32, Int64, Int64, Int32?)] = [(1, 1L, 1L, None)]
  for apart in [true, false] {
    let how = if apart { "another one" } else { "the same" }
    files(
      "the drawer of the folder the sheet is in is \{how}, and nothing is said",
      "needs an order",
      one,
      i => both(i, None, None),
      apart~,
      asks="File#1 ; File#2: Drawer.most",
    )
  }
  files(
    "the drawer of the folder the sheet is in is another one",
    "1 1 | 1 0, 2 1 | 3 0, 4 0",
    one,
    i => both(i, Some(0), Some(1)),
    apart=true,
  )
  files(
    "it is the same, and the sheet's is last",
    "1 1 | 1 0, 2 1 | 4 0",
    one,
    i => both(i, Some(0), Some(1)),
  )
  files(
    "it is the same, and the sheet's is first",
    "1 1 | 1 0, 2 1 | 3 0",
    one,
    i => both(i, Some(1), Some(0)),
  )
}

///|
async test "a row found by its key is read through, though it has been made or given the key just now" {
  let f = sheet.f
  let told = (k : Int64, place : Int32?) => {
    @m.at(
      sheet,
      _ => {
        @m.by_key(
          [f.k.matches(@m.lit(k))],
          missing=@m.skip(why="there is none"),
        )
      },
      (x, _) => {
        in_its_turn(
          sheet_pen,
          place,
          @m.always(
            sheet_pen.apply(
              x.set(f.n, x[f.folder.then(folder.f.n)].times(@m.lit(10L))),
            ),
          ),
        )
      },
    )
  }
  let one : Array[(Int32, Int64, Int64, Int32?)] = [(0, 1L, 1L, None)]
  files(
    "it is made in the second folder, and is told what that one has",
    "1 1, 9 20 | 1 1, 2 20 | 0 0",
    one,
    i => {
      [
        @m.at(folder, e => @m.by_id(e[i.two]), (x, _) => {
          in_its_turn(
            sheet_pen,
            Some(0),
            @m.always(
              sheet_pen.births(_ => {
                [
                  f.folder.from(x.id()),
                  f.pinned.from(@m.none()),
                  f.k.from(@m.lit(9L)),
                  f.n.from(@m.lit(0L)),
                ]
              }),
            ),
          )
        }),
        told(9L, Some(1)),
      ]
    },
  )
  files(
    "it is given the number, and is told what its folder has",
    "2 1, 9 20 | 1 1, 2 20 | 0 0",
    [(1, 1L, 1L, None), (0, 2L, 1L, None)],
    i => {
      [
        @m.at(sheet, e => @m.by_id(e[i.sheet]), (x, _) => {
          in_its_turn(
            sheet_pen,
            Some(0),
            @m.always(sheet_pen.apply(x.set(f.k, @m.lit(9L)))),
          )
        }),
        told(9L, Some(1)),
      ]
    },
  )
}

///|
/// What is noted of a folder: which one of its folder, and what it says.
struct Label {
  folder : @m.Field[Label, @m.Id[Folder], @m.Link]
  says : @m.Field[Label, Int64, @m.Fixed]
  no : @m.Field[Label, Int64, @m.Stamped]
}

///|
let label_pen : @m.Pen[Label] = @m.pen(@m.name("Label"), c => {
  let folder = c.refers("folder_id", folder.name)
  {
    folder,
    says: c.col("says", @m.int),
    no: c.sequence("no", within=[folder.col()]),
  }
})

///|
let label : @m.Entity[Label] = label_pen.entity()

///|
/// When a rule about a sheet that another sheet has caused has its turn.
type InTurn_ = (@m.Event[Sheet, Sheet], @m.Cases[Sheet, Sheet]) -> @m.Cases[
  Sheet,
  Sheet,
]

///|
async test "what is made where there is no row to be about goes by what has caused it" {
  // Of each sheet that is put in a label is made, because it is pinned to nothing, or because there is
  // no sheet with the number a hundred higher.
  let noted = (e : @m.Event[Sheet, Sheet]) => {
    label_pen.births(_ => {
      [label.f.folder.from(e[sheet.f.folder]), label.f.says.from(e[sheet.f.k])]
    })
  }
  let nobody = (turn : InTurn_) => {
    @m.at(sheet, e => @m.by_maybe(e[sheet.f.pinned], none=noted(e)), (_, e) => {
      turn(e, @m.always(@m.skip(why="it is pinned")))
    })
  }
  let missing = (turn : InTurn_) => {
    @m.at(
      sheet,
      e => {
        @m.by_key(
          [sheet.f.k.matches(e[sheet.f.k] + @m.lit(100L))],
          missing=noted(e),
        )
      },
      (_, e) => turn(e, @m.always(@m.skip(why="there is one"))),
    )
  }
  for one in [("nobody", nobody), ("missing", missing)] {
    let (what, step) = one
    let run = async fn(name : String, expect : String, turn : InTurn_) {
      files(
        "\{what}: \{name}",
        expect,
        [(0, 1L, 1L, None)],
        _ => [],
        put=[8L, 7L],
        more=[label.part()],
        tables=[("Label", "\"no\", \"says\"")],
        wires=w => w.on(sheet.born(), [step(turn)]),
      )
    }
    run("two causes, two numbers in one folder", "needs an order", (_, cases) =>
      cases)
    run("the one with the lesser number is first", "1 7, 2 8", (e, cases) => {
      label_pen.in_turn(place=0, by=[e[sheet.f.k].first_least()], cases)
    })
  }
}

///|
/// What the decision hands over is there before any rule has its turn, and no rule can be put before it or after it.
async test "a folder does not go in the request that puts sheets into another" {
  files(
    "the second goes, and one is put into the first",
    "needs an order",
    [(1, 1L, 1L, None)],
    _ => [],
    put=[8L],
    wires=w => {
      w.when_asked(put_, (i, _) => {
        [
          @m.at(folder, e => @m.by_id(e[i.one]), (x, _) => {
            @m.always(folder_pen.apply(x.remove()))
          }),
        ]
      })
    },
    asks="Put#1 ; what the decision hands over: which Sheet there are",
  )
}
