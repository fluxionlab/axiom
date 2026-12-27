// What another system writes of somebody, who he is being told by an item of it or found by a key of his:
// refused and kept, it is his, and goes with him when he is erased.

///|
struct Writer {
  number : @m.Field[Writer, Int64, @m.Fixed]
  phone : @m.Field[Writer, @m.Personal[String?], @m.Mutable]
  words : @m.Field[Writer, @m.Personal[String?], @m.Mutable]
  presence : @m.Field[Writer, Presence, @m.Staged]
}

///|
let words : @m.Type[@m.Personal[String?]] = @m.personal(
  @m.opt(@m.text(least=1, most=50)),
)

///|
let writer_pen : @m.Pen[Writer] = @m.pen(
  @m.name("Writer"),
  c => {
    number: c.col("number", @m.int),
    phone: c.held_by_itself(c.mutable("phone", words)),
    words: c.held_by_itself(c.mutable("words", words)),
    presence: c.erases(
      c.state("presence", all=[Presence::Here, Left], born=[Presence::Here]),
      on=[Presence::Left],
    ),
  },
  keys=m => {
    [
      // For its sake it is kept beside the row what was in it when it was born.
      @m.key(
        [m.number.col()],
        or_refuse=@m.refusal("number_taken"),
        replays=true,
      ),
      @m.key([m.phone.col()], or_refuse=@m.refusal("phone_taken")),
    ]
  },
)

///|
let writer : @m.Entity[Writer] = writer_pen.entity()

///|
let nobody_there : @m.Refusal = @m.refusal("nobody_there")

///|
/// How the letter tells who has written it.
struct Posted {
  digests : @m.Digests[Posted]
  letter : @m.Field[Posted, Int64, @m.Told]
  writer : @m.Field[Posted, @m.Id[Writer], @m.Told]
  number : @m.Field[Posted, Int64, @m.Told]
  phone : @m.Field[Posted, @m.Personal[String?], @m.Told]
  /// Nobody has it.
  other : @m.Field[Posted, Int64, @m.Told]
  /// Of the one that is named, of the one with the number, of the one with the telephone, and of the one with
  /// the other number.
  named : @m.Field[Posted, @m.Personal[String?], @m.Told]
  numbered : @m.Field[Posted, @m.Personal[String?], @m.Told]
  rung : @m.Field[Posted, @m.Personal[String?], @m.Told]
  loose : @m.Field[Posted, @m.Personal[String?], @m.Told]
  early : @m.Field[Posted, Bool, @m.Told]
}

///|
let letter : @m.Interaction[Posted, Unit, @m.System] = @m.interaction(
  "Letter",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let who = i.arg_id("writer_id", writer.name, @m.anyones())
    let number = i.arg("number", @m.int)
    let other = i.arg("other", @m.int)
    let phone = i.arg("phone", words)
    let by_phone = (item : @m.Field[Posted, @m.Personal[String?], @m.Told]) => {
      i.held_by_one(item, writer, by=m => [m.phone.told_by(phone)])
    }
    {
      digests: i.digests(@m.digest_key("told")),
      letter: i.arg("letter", @m.int),
      writer: who,
      number,
      other,
      phone: by_phone(phone),
      named: i.held_by(i.arg("named", words), who),
      numbered: i.held_by_one(i.arg("numbered", words), writer, by=m => {
        [m.number.told_by(number)]
      }),
      rung: by_phone(i.arg("rung", words)),
      loose: i.held_by_one(i.arg("loose", words), writer, by=m => {
        [m.number.told_by(other)]
      }),
      early: i.arg("early", @m.bool),
    }
  },
  once=@m.reported(i => [i.letter.col()]),
)

///|
fn letter_rules(
  i : Posted,
  _ : @m.Me[Posted, @m.System],
) -> Array[@m.Step[Posted]] {
  [
    @m.at(
      writer,
      e => {
        writer_pen.or_born([writer.f.number.matches(e[i.number])], [
          writer.f.phone.from(e[i.phone]),
          writer.f.words.from(e[i.numbered]),
          writer.f.presence.born(Presence::Here),
        ])
      },
      (m, e) => {
        @m.when(e[i.early], @m.refuse(too_early)).otherwise(
          writer_pen.apply(m.set(writer.f.words, e[i.numbered])),
        )
      },
    ),
  ]
}

///|
struct Leaves {
  number : @m.Field[Leaves, Int64, @m.Told]
}

///|
let leaves : @m.Interaction[Leaves, Unit, @m.System] = @m.interaction(
  "Leaves",
  who=@m.system,
  outcome=@m.done(),
  i => { number: i.arg("number", @m.int), },
)

///|
fn leaves_rules(
  i : Leaves,
  _ : @m.Me[Leaves, @m.System],
) -> Array[@m.Step[Leaves]] {
  [
    @m.at(
      writer,
      e => {
        @m.by_key(
          [writer.f.number.matches(e[i.number])],
          missing=@m.refuse(nobody_there),
        )
      },
      (m, _) => {
        @m.always(
          writer_pen.apply(
            m.moves(
              writer.f.presence,
              from=[Presence::Here],
              to=Presence::Left,
              or_refuse=has_left,
            ),
          ),
        )
      },
    ),
  ]
}

///|
let post_room : @m.Module = @m.module_(
  "post_room",
  [
    writer.part(),
    letter.part(),
    leaves.part(),
    @m.unfinished_goes_to(@m.system).part(),
  ],
  wires=w => {
    w.when_asked(leaves, leaves_rules)
    w.when_asked(letter, letter_rules)
  },
)

///|
priv struct PostRoom {
  app : @app.App
  by : @m.By[@m.System]
  trial : @trial.Trial
}

///|
fn PostRoom::open(t : @trial.Trial) -> PostRoom {
  { app: t.app(), by: t.door().system("post"), trial: t, }
}

///|
async fn someone(t : @trial.Trial, number : Int64) -> @m.Id[Writer] {
  t.seed(writer, [
    @trial.holds(writer.f.number, number),
    @trial.holds(writer.f.phone, his(Some("phone \{number}"))),
    @trial.holds(writer.f.words, his(None)),
    @trial.holds(writer.f.presence, Presence::Here),
  ])
}

///|
fn his(text : String?) -> @m.Personal[String?] {
  @m.Personal::of(text)
}

///|
/// A letter with a word in every item, each with the number of the letter in it.
async fn PostRoom::told(
  self : PostRoom,
  nr : Int64,
  who : @m.Id[Writer],
  number : Int64,
  phone~ : String = "phone \{number}",
  early~ : Bool = true,
) -> String {
  said_by(() => {
    ignore(
      self.app.dispatch(letter, by=self.by, [
        letter.f.letter.to(nr),
        letter.f.writer.to(who),
        letter.f.number.to(number),
        letter.f.other.to(-1L),
        letter.f.phone.to(his(Some(phone))),
        letter.f.named.to(his(Some("named <\{nr}>"))),
        letter.f.numbered.to(his(Some("numbered <\{nr}>"))),
        letter.f.rung.to(his(Some("rung <\{nr}>"))),
        letter.f.loose.to(his(Some("loose <\{nr}>"))),
        letter.f.early.to(early),
      ]),
    )
  })
}

///|
async fn PostRoom::leaves(self : PostRoom, number : Int64) -> String {
  said_by(() => {
    ignore(self.app.dispatch(leaves, by=self.by, [leaves.f.number.to(number)]))
  })
}

///|
/// Which items of this letter are still there, wherever anything is kept.
async fn PostRoom::kept(self : PostRoom, nr : Int64) -> Array[String] {
  let out = []
  for item in ["named", "numbered", "rung", "loose"] {
    let places = [
      (@names.kernel_table(Personal), "value"),
      (@names.kernel_table(Received), "cells"),
      (@names.kernel_table(Event), "payload"),
      (@names.kernel_table(Change), "was"),
      (@names.kernel_table(Change), "now"),
      (@names.table("Writer"), "words"),
      (@names.table("Writer"), "_born_as"),
    ]
    let mut found = false
    for one in places {
      let (table, column) = one
      if !self.trial.under().env.driver
        .query(
          "SELECT 1 FROM \{table} WHERE CAST(\"\{column}\" AS TEXT) LIKE '%\{item} <\{nr}>%'",
          [],
        )
        .is_empty() {
        found = true
      }
    }
    if found {
      out.push(item)
    }
  }
  out
}

///|
/// What is on record of the words of writers: how often they have changed, and how often it is told what
/// they were or are.
async fn PostRoom::on_record(self : PostRoom) -> (Int32, Int32) {
  let lines = async fn(more : String) {
    self.trial.under().env.driver
    .query(
      "SELECT 1 FROM \{@names.kernel_table(Change)} WHERE \"entity\" = 'Writer' AND \"column\" = 'words'\{more}",
      [],
    )
    .length()
  }
  (
    lines(""),
    lines(" AND (\"hidden\" = 0 OR \"was\" IS NOT NULL OR \"now\" IS NOT NULL)"),
  )
}

///|
/// What is told of as nobody's, letter by letter.
async fn PostRoom::nobodys(self : PostRoom) -> Array[Array[String]] {
  self.app.unfinished(by=self.by).map(one => one.personal)
}

///|
async test "refused and kept, what is in a letter goes with whom it is of; what is nobody's is told of" {
  on_new("letters", [post_room], async fn(t) {
    let post = PostRoom::open(t)
    let ann = someone(t, 1L)
    let bob = someone(t, 2L)
    assert_eq(post.told(10L, ann, 1L), "too_early")
    // Named is the one, and the number and the telephone are those of the other.
    assert_eq(post.told(11L, bob, 1L), "too_early")
    assert_eq(post.told(12L, bob, 2L), "too_early")
    assert_eq(post.nobodys(), [["loose"], ["loose"], ["loose"]])
    assert_eq(post.leaves(1L), "done")
    assert_eq(post.kept(10L), ["loose"])
    assert_eq(post.kept(11L), ["named", "loose"])
    assert_eq(post.kept(12L), ["named", "numbered", "rung", "loose"])
    // They are told of still: they were refused, and somebody has to see to them.
    assert_eq(post.nobodys(), [["loose"], ["loose"], ["loose"]])
    assert_eq(post.leaves(2L), "done")
    assert_eq(post.kept(11L), ["loose"])
    assert_eq(post.kept(12L), ["loose"])
  })
}

///|
async test "refused before he was erased and tried once more after it, a letter is told the same without what was his" {
  on_new("letters_again", [post_room], async fn(t) {
    let post = PostRoom::open(t)
    let ann = someone(t, 1L)
    assert_eq(post.told(10L, ann, 1L), "too_early")
    assert_eq(post.leaves(1L), "done")
    guard post.app.unfinished(by=post.by) is [left] else {
      fail("one is left over")
    }
    assert_eq(said_by(() => post.app.try_again(by=post.by, left)), "too_early")
    assert_eq(post.kept(10L), ["loose"])
    // It holds up nothing.
    assert_eq(post.told(11L, ann, 2L, early=false), "done")
  })
}

///|
async test "a letter that comes when he is gone is kept without what is his" {
  on_new("letters_late", [post_room], async fn(t) {
    let post = PostRoom::open(t)
    let ann = someone(t, 1L)
    assert_eq(post.leaves(1L), "done")
    assert_eq(post.told(10L, ann, 1L), "too_early")
    // By his number he is found and has been erased. The telephone was his as well, and with it went
    // the way to him: nobody can tell any more whose the rest is, and that is told.
    assert_eq(post.kept(10L), ["rung", "loose"])
    assert_eq(post.nobodys(), [["loose", "phone", "rung"]])
  })
}

///|
async test "of nobody there is, it is nobody's, whichever way he is told" {
  on_new("letters_nobody", [post_room], async fn(t) {
    let post = PostRoom::open(t)
    let nobody = @m.Id::parse("nobody")
    assert_eq(post.told(10L, nobody, 7L), "too_early")
    assert_eq(post.nobodys(), [["loose", "named", "numbered", "phone", "rung"]])
    assert_eq(post.kept(10L), ["named", "numbered", "rung", "loose"])
  })
}

///|
async test "once it is done, his is kept with it until he is erased, and nobody's is not" {
  on_new("letters_done", [post_room], async fn(t) {
    let post = PostRoom::open(t)
    let ann = someone(t, 1L)
    assert_eq(post.told(10L, ann, 1L, early=false), "done")
    // This one brings him with it.
    assert_eq(post.told(11L, ann, 5L, early=false), "done")
    // Told once more, it is the same.
    assert_eq(post.told(10L, ann, 1L, early=false), "done")
    assert_eq(post.kept(10L), ["named", "numbered", "rung"])
    assert_eq(post.kept(11L), ["named", "numbered", "rung"])
    // Nobody there is owns what is said of him, and nothing would ever erase it.
    let nobody = @m.Id::parse("nobody")
    assert_eq(post.told(12L, nobody, 1L, early=false), "done")
    assert_eq(post.kept(12L), ["numbered", "rung"])
    assert_eq(post.nobodys(), [])
    // Of the words that went from the letter to the writer it is on record that they changed, and no more.
    let (changed, told) = post.on_record()
    assert_true(changed > 0)
    assert_eq(told, 0)
    assert_eq(post.leaves(5L), "done")
    assert_eq(post.kept(11L), ["named"])
    assert_eq(post.leaves(1L), "done")
    assert_eq(post.kept(10L), [])
    assert_eq(post.kept(11L), [])
  })
}

///|
async test "postgres: he is erased while letters of him come in, refused and done: nothing of his is left" {
  @bench.on_postgres("letters_rush", async fn(url) {
    let t = @trial.Trial::open(
      [post_room],
      store=@app.postgres(url),
      starts_at=start,
    )
    let post = PostRoom::open(t)
    // He stays: a letter with his number may name the other, whom then nothing holds but the letter.
    ignore(someone(t, 1000L))
    let mut late = 0
    for round in 0L..<40L {
      let number = round + 1L
      let who = someone(t, number)
      let said : Map[Int64, String] = Map([])
      @async.with_task_group(fn(group) {
        for k in 0L..<4L {
          group.spawn_bg(async fn() {
            @async.sleep((round * 7L + k * 13L).to_int() % 50)
            let nr = round * 10L + k
            said[nr] = post.told(
              nr,
              who,
              if k == 1L {
                1000L
              } else {
                number
              },
              early=k % 2L == 0L,
            )
          })
        }
        group.spawn_bg(async fn() {
          @async.sleep((round * 11L).to_int() % 50)
          assert_eq(post.leaves(number), "done")
        })
      })
      for k in 0L..<4L {
        let nr = round * 10L + k
        assert_eq(said[nr], if k % 2L == 0L { "too_early" } else { "done" })
        let kept = post.kept(nr)
        // The telephone leads to nobody once he is erased, and then it is told of as nobody's.
        let may = match k {
          0L | 2L => ["loose", "rung"]
          1L => ["numbered", "rung"]
          _ => []
        }
        assert_true(
          kept.iter().all(i => may.contains(i)),
          msg="letter \{nr}: \{kept.join(", ")}",
        )
        if k != 1L && kept.contains("rung") {
          late += 1
        }
      }
    }
    // Some came before and some after.
    assert_true(late > 0 && late < 80, msg="\{late}")
    for one in post.nobodys() {
      assert_true(one.contains("loose"))
    }
    t.close()
  })
}
