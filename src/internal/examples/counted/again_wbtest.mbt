// Many rows are told once more, all by one decision, and among them some that say something else than what is there.
// Each is held against its own row, as that one was at the moment it was born, whatever has become of it since: the
// first of them, in the order they are handed over, that says something else is refused by its own key, and nothing
// is done. Where none does, those that are there are let be, and those that are not are made.

///|
struct Purse {
  state : @m.Field[Purse, Phase, @m.Staged]
}

///|
let purse_pen : @m.Pen[Purse] = @m.pen(@m.name("Purse"), c => {
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let purse : @m.Entity[Purse] = purse_pen.entity()

///|
/// What bills and coins have in common.
struct Paid {
  purse : @m.Field[Paid, @m.Id[Purse], @m.Link]
  payer : @m.Field[Paid, @m.Id[Patron], @m.Link]
  number : @m.Field[Paid, Int64, @m.Fixed]
  note : @m.Field[Paid, String, @m.Fixed]
  words : @m.Field[Paid, @m.Personal[String], @m.Fixed]
  tips : @m.Field[Paid, Int64, @m.Mutable]
  at : @m.Field[Paid, @m.Time, @m.Fixed]
}

///|
fn paid(name : String, no : @m.Refusal) -> @m.Pen[Paid] {
  @m.pen(
    @m.name(name),
    c => {
      let payer = c.refers("payer_id", patron.name)
      {
        purse: c.refers("purse_id", purse.name),
        payer,
        number: c.col("number", @m.int),
        note: c.col("note", plain(1, 200)),
        words: c.held_by(
          c.col("words", @m.personal(@m.text(least=1, most=200))),
          payer,
        ),
        tips: c.mutable("tips", @m.int),
        at: c.col("at", @m.time),
      }
    },
    keys=c => {
      [@m.key([c.purse.col(), c.number.col()], replays=true, or_refuse=no)]
    },
  )
}

///|
let bill_pen : @m.Pen[Paid] = paid("Bill", over)

///|
let coin_pen : @m.Pen[Paid] = paid("Coin", full)

///|
struct Opens_purse {
  many : @m.Field[Opens_purse, Int64, @m.Told]
  rows : @m.Appends[Opens_purse, Purse]
  payers : @m.Appends[Opens_purse, Patron]
}

///|
/// A purse, and so many who pay into it.
let opens_purse : @m.Interaction[Opens_purse, Unit, @m.System] = @m.interaction(
  "OpensPurse",
  who=@m.system,
  outcome=@m.done(),
  i => {
    many: i.arg("many", @m.int),
    rows: i.appends(purse),
    payers: i.appends(patron),
  },
  decide=(_, args, i) => {
    let out = [purse_pen.row(i.rows, [purse.f.state.born(Open)])]
    for _ in 0L..<args[i.many] {
      out.push(
        patron_pen.row(i.payers, [
          patron.f.name.to(@m.Personal::of("Bea")),
          patron.f.state.born(Open),
        ]),
      )
    }
    out
  },
)

///|
struct Pays {
  purse : @m.Field[Pays, @m.Id[Purse], @m.Told]
  payers : @m.Field[Pays, Array[@m.Id[Patron]], @m.Told]
  numbers : @m.Field[Pays, Array[Int64], @m.Told]
  /// Nought where it is a coin.
  bill : @m.Field[Pays, Array[Int64], @m.Told]
  notes : @m.Field[Pays, Array[String], @m.Told]
  words : @m.Field[Pays, Array[String], @m.Told]
  tips : @m.Field[Pays, Array[Int64], @m.Told]
  counts : @m.Field[Pays, Bool, @m.Told]
  there : @m.ProtectsSet[Pays, Paid, Purse]
  bills : @m.Appends[Pays, Paid]
  coins : @m.Appends[Pays, Paid]
}

///|
/// Bills and coins, each stamped with the moment. `counts`: the note says as well how many bills there were.
let pays : @m.Interaction[Pays, Unit, @m.System] = @m.interaction(
  "Pays",
  who=@m.system,
  outcome=@m.done(),
  i => {
    purse: i.arg_id("purse_id", purse.name, @m.anyones()),
    payers: i.arg_ids(
      "payer_ids",
      patron.name,
      @m.anyones().on_its_own(why="whoever wants to may pay"),
    ),
    numbers: i.arg("numbers", @m.list(@m.int)),
    bill: i.arg("bill", @m.list(@m.int)),
    notes: i.arg("notes", @m.list(plain(1, 200))),
    words: i.arg("words", @m.list(plain(1, 200))),
    tips: i.arg("tips", @m.list(@m.int)),
    counts: i.arg("counts", @m.bool),
    there: i.protects_set(
      bill_pen.entity(),
      within=b => b.purse,
      may_grow="it adds to them itself",
      b => [b.number.col()],
    ),
    bills: i.appends(bill_pen.entity()),
    coins: i.appends(coin_pen.entity()),
  },
  decide=(ctx, args, i) => {
    let there = ctx.all(i.there, args[i.purse]).length()
    let more = if args[i.counts] { " after \{there}" } else { "" }
    let now = ctx.now()
    args[i.numbers].mapi((n, number) => {
      let (pen, rows) = if args[i.bill][n] == 1L {
        (bill_pen, i.bills)
      } else {
        (coin_pen, i.coins)
      }
      let f = pen.entity().f
      pen.row(rows, [
        f.purse.to(args[i.purse]),
        f.payer.to(args[i.payers][n]),
        f.number.to(number),
        f.note.to("\{args[i.notes][n]}\{more}"),
        f.words.to(@m.Personal::of(args[i.words][n])),
        f.tips.to(args[i.tips][n]),
        f.at.to(now),
      ])
    })
  },
)

///|
struct Meddles {
  purse : @m.Field[Meddles, @m.Id[Purse], @m.Told]
  number : @m.Field[Meddles, Int64, @m.Told]
}

///|
fn meddles(name : String) -> @m.Interaction[Meddles, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    purse: i.arg_id("purse_id", purse.name, @m.anyones()),
    number: i.arg("number", @m.int),
  })
}

///|
let tips_it : @m.Interaction[Meddles, Unit, @m.System] = meddles("TipsIt")

///|
let takes_it : @m.Interaction[Meddles, Unit, @m.System] = meddles("TakesIt")

///|
let purses : @m.Module = @m.module_(
  "purses",
  [
    purse.part(),
    patron.part(),
    bill_pen.entity().part(),
    coin_pen.entity().part(),
    opens_purse.part(),
    pays.part(),
    tips_it.part(),
    takes_it.part(),
    leaves.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    let through = (
      by : @m.Interaction[Meddles, Unit, @m.System],
      pen : @m.Pen[Paid],
      does : (@m.Host[Paid, Meddles]) -> @m.Cases[Paid, Meddles],
    ) => {
      let one = pen.entity()
      w.when_asked(by, (i, _) => {
        [
          @m.each(
            one,
            within=one.f.purse,
            of=e => e[i.purse],
            missing=not_found,
            where_=(x, e) => x[one.f.number].equals(e[i.number]),
            (x, _) => does(x),
          ),
        ]
      })
    }
    for pen in [bill_pen, coin_pen] {
      let tips = pen.entity().f.tips
      through(tips_it, pen, x => {
        @m.always(pen.apply(x.set(tips, x[tips] + @m.lit(1L))))
      })
      through(takes_it, pen, x => @m.always(pen.apply(x.remove())))
    }
    w.when_asked(leaves, (i, _) => {
      [
        @m.at(
          patron,
          e => @m.by_id(e[i.patron], missing=@m.refuse(not_found)),
          (x, _) => goes(patron_pen, x, patron.f.state, Done),
        ),
      ]
    })
  },
)

///|
/// What is told of a row once more, held against what was told of it when it was born.
#derive(Eq, @debug.Debug)
priv enum Told_ {
  Same
  OtherNote
  OtherWords
  /// What it was given, and one more: where somebody has added one since, it is what is there now.
  OtherTips
}

///|
/// What has become of it since.
#derive(Eq, @debug.Debug)
priv enum Since {
  LetBe
  Tipped
  Taken
  /// Whose it is has gone, and what is his is erased.
  Erased_
}

///|
#derive(Eq, @debug.Debug)
priv struct Row_ {
  bill : Bool
  /// At the first or the second moment, with what is said of it now and what has become of it; none where it is told
  /// for the first time.
  was : (Bool, Told_, Since)?
}

///|
/// The first that is not told as it was, if there is one: that is by which key, and nothing is done.
fn refused_by(rows : Array[Row_]) -> String {
  for row in rows {
    match row.was {
      None | Some((_, _, Taken)) | Some((_, Same, LetBe | Tipped)) => ()
      // What is erased cannot be held against anything.
      _ =>
        return if row.bill {
          "over at Bill.key(purse_id, number)"
        } else {
          "full at Coin.key(purse_id, number)"
        }
    }
  }
  ""
}

///|
/// Everything there is in this purse, by number.
async fn in_purse(yard : Yard, at : String) -> Array[(Int64, String)] {
  let out = []
  for table in ["Bill", "Coin"] {
    for
      row in yard.watched.under.query(
        "SELECT \"number\", \"id\", \"note\", \"words\", \"tips\", \"_version\", \"at\" FROM \"\{table}\" WHERE \"purse_id\" = '\{at}'",
        [],
      ) {
      guard row.get_at(0) is Some(Int(number)) else { fail("no number") }
      let cells = Array::makei(6, i => @debug.to_string(row.get_at(i + 1)))
      out.push((number, "\{table} \{cells.join(" ")}"))
    }
  }
  out.sort_by((a, b) => a.0.compare(b.0))
  out
}

///|
/// Tells these rows once more, after all that is said of them has come about. What is wrong with what has come of it;
/// nothing where it is as it has to be.
async fn told_again(yard : Yard, rows : Array[Row_]) -> String {
  let system = yard.door.system("the yard")
  let born = yard.does(opens_purse, system, [
      opens_purse.f.many.to(rows.length().to_int64()),
    ]).born
  let at = born[0].id
  let payers = born[1:].map(r => r.id)
  let pays = async fn(some : Array[Int32], again : Bool) {
    let told = (n : Int32, one : Told_) => {
      again && rows[n].was is Some((_, it, _)) && it == one
    }
    let one = (n : Int32, other : Told_, name : String) => {
      if told(n, other) {
        "another"
      } else {
        "\{name} \{n}"
      }
    }
    yard.does(pays, system, [
      pays.f.purse.to(@m.Id::parse(at)),
      pays.f.payers.to(some.map(n => @m.Id::parse(payers[n]))),
      pays.f.numbers.to(some.map(n => n.to_int64())),
      pays.f.bill.to(some.map(n => if rows[n].bill { 1L } else { 0L })),
      pays.f.notes.to(some.map(n => one(n, OtherNote, "note"))),
      pays.f.words.to(some.map(n => one(n, OtherWords, "words"))),
      pays.f.tips.to(some.map(n => if told(n, OtherTips) { 6L } else { 5L })),
      pays.f.counts.to(false),
    ])
  }
  let all = Array::makei(rows.length(), i => i)
  for later in [false, true] {
    let some = all.filter(n => rows[n].was is Some((l, _, _)) && l == later)
    if !some.is_empty() {
      ignore(pays(some, false))
    }
  }
  for n, row in rows {
    let meddles = async fn(by : @m.Interaction[Meddles, Unit, @m.System]) {
      ignore(
        yard.does(by, system, [
          by.f.purse.to(@m.Id::parse(at)),
          by.f.number.to(n.to_int64()),
        ]),
      )
    }
    match row.was {
      Some((_, _, Tipped)) => meddles(tips_it)
      Some((_, _, Taken)) => meddles(takes_it)
      Some((_, _, Erased_)) =>
        ignore(
          yard.does(leaves, system, [
            leaves.f.patron.to(@m.Id::parse(payers[n])),
          ]),
        )
      None | Some((_, _, LetBe)) => ()
    }
  }
  let before = in_purse(yard, at)
  let tells = async fn() {
    try ignore(pays(all, true)) catch {
      @run.Stop::Refused(why, at=place, ..) => "\{why.code} at \{place}"
      error => raise error
    } noraise {
      _ => ""
    }
  }
  let end = tells()
  let after = in_purse(yard, at)
  if @env.get_env_var("AXIOM_AGAIN_SAID") is Some(_) {
    println(
      "SAID \{@debug.to_string(rows)}: \{end} \{after.map(r => r.1.split(" ").to_array()[0]).join(" ")}",
    )
  }
  let expect = refused_by(rows)
  if end != expect {
    return "it ends with '\{end}' and not with '\{expect}'"
  }
  if end != "" {
    return if after == before { "" } else { "it is refused, and not as it was" }
  }
  if after.map(r => r.0) != all.map(n => n.to_int64()) {
    return "not each is there once: \{@debug.to_string(after)}"
  }
  for n, row in rows {
    if row.was is (None | Some((_, _, Taken))) {
      let note = @debug.to_string(
        Some(
          @driver.SqlValue::Text(
            if row.was is Some((_, OtherNote, _)) {
              "another"
            } else {
              "note \{n}"
            },
          ),
        ),
      )
      if !after[n].1.contains(note) {
        return "a new one is not as it is told: \{after[n].1}"
      }
    } else if !before.contains(after[n]) {
      return "one that was there is not as it was: \{after[n].1}"
    }
  }
  // And once more: now all of them are there.
  let rest = rows.map(r => {
    ..r,
    was: r.was.map(w => (w.0, w.1, if w.2 is Taken { LetBe } else { w.2 })),
  })
  let end = tells()
  if end != "" || in_purse(yard, at) != after {
    return "told a third time it ends with '\{end}', \{@debug.to_string(rest)}"
  }
  ""
}

///|
/// Everything that can be with one row.
fn rows_there_are() -> Array[Row_] {
  let out = []
  for bill in [true, false] {
    out.push({ bill, was: None, })
    for later in [false, true] {
      for told in [Told_::Same, OtherNote, OtherWords, OtherTips] {
        for since in [Since::LetBe, Tipped, Taken, Erased_] {
          out.push({ bill, was: Some((later, told, since)), })
        }
      }
    }
  }
  out
}

///|
fn again_number(name : String, otherwise : Int32) -> Int32 raise {
  match @env.get_env_var(name) {
    Some(text) => @string.parse_int(text)
    None => otherwise
  }
}

///|
/// `AXIOM_AGAIN_EACH`: 1 for all pairs there are, otherwise every so many-th. `AXIOM_AGAIN_MANY`: how many are made
/// up at random beside, from `AXIOM_AGAIN_FIRST` on, of up to six rows. `AXIOM_AGAIN_SAID`: tells what came of each.
async test "of many that are told once more the first that says something else is refused" {
  let each = again_number("AXIOM_AGAIN_EACH", 37)
  let many = again_number("AXIOM_AGAIN_MANY", 60)
  let first = again_number("AXIOM_AGAIN_FIRST", 1)
  let one = rows_there_are()
  let all : Array[Array[Row_]] = []
  let mut i = 0
  for a in one {
    for b in one {
      if i % each == 0 {
        all.push([a, b])
      }
      i += 1
    }
  }
  for seed in first..<(first + many) {
    let mut state = 88172645463325252UL ^
      ((seed + 1).to_uint64() * 2654435761UL)
    let random = (below : Int32) => {
      state = state ^ (state << 13)
      state = state ^ (state >> 7)
      state = state ^ (state << 17)
      ((state >> 11) % below.to_uint64()).to_int()
    }
    for _ in 0..<5 {
      ignore(random(2))
    }
    // Often only one or two of them say something else: where all do, the first of them is the first of all.
    let odd = random(4)
    all.push(
      Array::makei(1 + random(6), _ => {
        let row = one[random(one.length())]
        if row.was is Some((later, _, Erased_)) && random(4) > odd {
          { ..row, was: Some((later, Same, Tipped)), }
        } else if row.was is Some((later, _, since)) && random(4) > odd {
          { ..row, was: Some((later, Same, since)), }
        } else {
          row
        }
      }),
    )
  }
  on_both(under => Yard::open(under, purses, []), async fn(yard) {
    let wrong = []
    let mut done = 0
    for rows in all {
      if refused_by(rows) == "" {
        done += 1
      }
      let why = told_again(yard, rows)
      if why != "" {
        wrong.push("\{@debug.to_string(rows)}: \{why}")
      }
    }
    // Both have come about often enough.
    assert_true(done * 8 > all.length() && done * 8 < all.length() * 7)
    if @env.get_env_var("AXIOM_AGAIN_EACH") is Some(_) {
      println("AGAIN \{all.length()}, done \{done}, wrong \{wrong.length()}")
    }
    assert_true(
      wrong.is_empty(),
      msg="\{wrong.length()} of \{all.length()}:\n\{wrong[:wrong.length().min(4)].to_owned().join("\n")}",
    )
  })
}

///|
/// What the decision says goes by how many there are, which is another number the second time.
async test "a decision that says something else now is refused as well" {
  on_both(under => Yard::open(under, purses, []), async fn(yard) {
    let system = yard.door.system("the yard")
    let born = yard.does(opens_purse, system, [opens_purse.f.many.to(2L)]).born
    let ids = born[1:].map(r => @m.Id::parse(r.id))
    let pays = async fn() {
      yard.does(pays, system, [
        pays.f.purse.to(@m.Id::parse(born[0].id)),
        pays.f.payers.to(ids),
        pays.f.numbers.to([1L, 2L]),
        pays.f.bill.to([1L, 0L]),
        pays.f.notes.to(["one", "two"]),
        pays.f.words.to(["one", "two"]),
        pays.f.tips.to([5L, 5L]),
        pays.f.counts.to(true),
      ])
    }
    ignore(pays())
    let end = try pays() catch {
      @run.Stop::Refused(why, at=place, ..) => "\{why.code} at \{place}"
      error => raise error
    } noraise {
      _ => "done"
    }
    assert_eq(end, "over at Bill.key(purse_id, number)")
  })
}
