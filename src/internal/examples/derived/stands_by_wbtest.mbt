// Rows that are there as long as others are, where several rules of one dispatch have a hand in it: who is on record
// for it, whose key it is, and what comes too late. Nothing above such a row counts it here, so whatever is held is
// held for the row itself.

///|
/// There is only one of a number.
struct Hall {
  no : @m.Field[Hall, Int64, @m.Fixed]
  phase : @m.Field[Hall, Phase, @m.Staged]
}

///|
let hall : @m.Entity[Hall] = @m.entity(
  @m.name("Hall"),
  c => {
    no: c.col("no", @m.int),
    phase: c.state("phase", all=[In, Out], born=[In]),
  },
  keys=h => [@m.key([h.no.col()], or_refuse=taken)],
)

///|
struct Song {
  hall : @m.Field[Song, @m.Id[Hall], @m.Link]
  night : @m.Field[Song, Int64, @m.Mutable]
  length : @m.Field[Song, Int64, @m.Fixed]
}

///|
let song : @m.Entity[Song] = @m.entity(@m.name("Song"), c => {
  hall: c.refers("hall_id", hall.name, on_remove=RemoveToo),
  night: c.mutable("night", @m.int),
  length: c.col("length", @m.int),
})

///|
struct Night {
  hall : @m.Field[Night, @m.Id[Hall], @m.Link]
  night : @m.Field[Night, Int64, @m.Fixed]
  songs : @m.Field[Night, Int64, @m.Derived]
  length : @m.Field[Night, Int64, @m.Derived]
}

///|
let night : @m.Entity[Night] = @m.projection(
  @m.name("Night"),
  of=song,
  many="songs",
  (g, songs) => {
    hall: g.by_ref("hall_id", song.f.hall),
    night: g.by("night", song.f.night),
    songs,
    length: g.derived("length", @m.int),
  },
)

///|
struct Notice {
  hall : @m.Field[Notice, @m.Id[Hall], @m.Link]
  night : @m.Field[Notice, Int64, @m.Fixed]
}

///|
let notice : @m.Entity[Notice] = @m.entity(@m.name("Notice"), c => {
  hall: c.refers("hall_id", hall.name, on_remove=RemoveToo),
  night: c.col("night", @m.int),
})

///|
let over : @m.Refusal = @m.refusal("over", status=409)

///|
struct Stages {
  hall : @m.Field[Stages, @m.Id[Hall], @m.Told]
  no : @m.Field[Stages, Int64, @m.Told]
  night : @m.Field[Stages, Int64, @m.Told]
}

///|
fn[V] song_of(
  x : @m.Expr[Hall, V, @m.Id[Hall]],
  night : @m.Expr[Hall, V, Int64],
  length : Int64,
) -> @m.Then[Hall, V] {
  does_(
    @m.born(song, _ => {
      [
        song.f.hall.from(x),
        song.f.night.from(night),
        song.f.length.from(@m.lit(length)),
      ]
    }),
  )
}

///|
/// That a night has been seen.
fn[V] noticed(x : @m.Host[Night, V]) -> @m.Then[Night, V] {
  does_(
    @m.born(notice, _ => {
      [
        notice.f.hall.from(x[night.f.hall]),
        notice.f.night.from(x[night.f.night]),
      ]
    }),
  )
}

///|
let staged : Array[@m.Interaction[Stages, Unit, @m.System]] = {
  let one = (name, does : (Stages) -> Array[@m.Step[Stages]]) => {
    @m.interaction(
      name,
      who=@m.system,
      outcome=@m.done(),
      i => Stages::{
        hall: i.arg_id("hall_id", hall.name, @m.anyones()),
        no: i.arg("no", @m.int),
        night: i.arg("night", @m.int),
      },
      does=(i, _) => does(i),
    )
  }
  let plays = (i : Stages, length) => {
    @m.at(hall, e => @m.by_id(e[i.hall]), (x, e) => {
      @m.always(song_of(x.id(), e[i.night], length))
    })
  }
  let sees = (i : Stages) => {
    @m.each(
      night,
      within=night.f.hall,
      of=e => e[i.hall],
      missing=taken,
      where_=(_, _) => @m.lit(true),
      (x, _) => @m.always(noticed(x)),
    )
  }
  // All of the night are taken away, or are of another one from then on.
  let clears = (i : Stages, away : Bool) => {
    @m.each(
      song,
      within=song.f.hall,
      of=e => e[i.hall],
      missing=taken,
      where_=(a, e) => a[song.f.night].equals(e[i.night]),
      (x, e) => {
        @m.always(
          does_(
            if away {
              x.remove()
            } else {
              x.set(song.f.night, e[i.night] + @m.lit(10L))
            },
          ),
        )
      },
    )
  }
  // The hall of this number, or a new one, and a song in it.
  let finds = (i : Stages, length) => {
    @m.at(
      hall,
      e => @m.or_born([hall.f.no.matches(e[i.no])], [hall.f.phase.born(In)]),
      (x, e) => @m.always(song_of(x.id(), e[i.night], length)),
    )
  }
  // A song, only where the night has none.
  let fills = (i : Stages) => {
    @m.at(
      night,
      e => {
        @m.by_key(
          [night.f.hall.matches(e[i.hall]), night.f.night.matches(e[i.night])],
          missing=does_(
            @m.born(song, _ => {
              [
                song.f.hall.from(e[i.hall]),
                song.f.night.from(e[i.night]),
                song.f.length.from(@m.lit(4L)),
              ]
            }),
          ),
        )
      },
      (_, _) => @m.always(@m.skip()),
    )
  }
  let that_night = (i : Stages) => {
    @m.at(
      night,
      e => {
        @m.by_key(
          [night.f.hall.matches(e[i.hall]), night.f.night.matches(e[i.night])],
          missing=@m.skip(),
        )
      },
      (x, _) => @m.always(noticed(x)),
    )
  }
  [
    one("Plays", i => [plays(i, 3L)]),
    one("SeesAll", i => [sees(i)]),
    one("Clears", i => [clears(i, true)]),
    // First all of the night are taken away, and then one is put there.
    one("Replaces", i => {
      [
        clears(i, true).in_turn(place=0, by=(_ : @m.Event[Song, Stages]) => []),
        plays(i, 7L).in_turn(place=1, by=(_ : @m.Event[Hall, Stages]) => []),
      ]
    }),
    // Neither says which of them makes the hall.
    one("BothFind", i => [finds(i, 1L), finds(i, 2L)]),
    // Both begin with what is there: one that only looks finds nothing of the other.
    one("PlaysAndSees", i => [plays(i, 3L), that_night(i)]),
    // Both make sure of the night by the same song: whoever is second finds it there.
    one("BothFill", i => [fills(i), fills(i)]),
    // By the turn of the second there is no such night any more.
    ..[("Refills", true), ("PutsOff", false)].map(w => {
      one(w.0, i => {
        [
          clears(i, w.1).in_turn(place=0, by=(_ : @m.Event[Song, Stages]) => []),
          fills(i).in_turn(place=1, by=(_ : @m.Event[Night, Stages]) => []),
        ]
      })
    }),
    one("Shuts", i => {
      [
        @m.at(hall, e => @m.by_id(e[i.hall]), (x, _) => {
          @m.always(does_(x.moves(hall.f.phase, from=[In], to=Out)))
        }),
      ]
    }),
  ]
}

///|
struct Hands {
  hall : @m.Field[Hands, @m.Id[Hall], @m.Told]
  night : @m.Field[Hands, Int64, @m.Told]
  songs : @m.Appends[Hands, Song]
}

///|
/// A song by a decision.
let hands : @m.Interaction[Hands, Unit, @m.System] = @m.interaction(
  "Hands",
  who=@m.system,
  outcome=@m.done(),
  i => {
    hall: i.arg_id("hall_id", hall.name, @m.anyones()),
    night: i.arg("night", @m.int),
    songs: i.appends(song),
  },
  decide=(_, args, i) => {
    [
      i.songs.row([
        song.f.hall.to(args[i.hall]),
        song.f.night.to(args[i.night]),
        song.f.length.to(6L),
      ]),
    ]
  },
)

///|
/// `late`: once it is shut there is one more song. `only`: of what is staged there is nothing else.
fn halls(late : Bool, only? : Array[String]) -> @m.Module {
  @m.module_(
    "halls",
    [
      hall.part(),
      song.part(),
      night.part(),
      notice.part(),
      hands.part(),
      ..staged
      .filter(i => only is None || only.unwrap().contains(i.name))
      .map(i => i.part()),
    ],
    wires=w => {
      w.compute(
        night.f.length,
        @m.sum(
          song,
          by=@m.alike(song.f.hall.is_in(night.f.hall), more=[
            song.f.night.is_in(night.f.night),
          ]),
          value=x => x[song.f.length],
        ),
      )
      w.on(hall.f.phase.enters(Out), [
        @m.each(
          night,
          within=night.f.hall,
          of=e => e.id(),
          where_=(_, _) => @m.lit(true),
          door=@m.closed((h, _) => h[hall.f.phase].among([Out]), or_refuse=over),
          (x, _) => @m.always(noticed(x)),
        ),
      ])
      if late {
        w.on(notice.born(), [
          @m.at(hall, e => @m.by_id(e[notice.f.hall]), (x, e) => {
            @m.always(song_of(x.id(), e[notice.f.night] + @m.lit(100L), 1L))
          }),
        ])
      }
    },
  )
}

///|
priv struct Place_ {
  t : @trial.Trial
  id : @m.Id[Hall]
}

///|
/// A hall with a song of five in each of these nights.
async fn place(t : @trial.Trial, no : Int64, nights : Array[Int64]) -> Place_ {
  let id = t.seed(hall, [
    @trial.holds(hall.f.no, no),
    @trial.holds(hall.f.phase, In),
  ])
  for n in nights {
    ignore(
      t.seed(song, [
        @trial.holds(song.f.hall, id),
        @trial.holds(song.f.night, n),
        @trial.holds(song.f.length, 5L),
      ]),
    )
  }
  { t, id, }
}

///|
/// What is done, of which number and in which night, and what it comes to.
async fn Place_::by(
  self : Place_,
  engine : @engine.Engine,
  what : String,
  no : Int64,
  n : Int64,
) -> String {
  let cells : @plan.Cells = {
    "hall_id": Text(self.id.text(self.t.under().env.cap)),
    "no": Int(no),
    "night": Int(n),
  }
  if what == hands.name {
    cells.remove("no")
  }
  let cause : @run.Cause = Asked(
    interaction=what,
    by={
      kind: System,
      name: "system",
      id: "the office",
      claims: [],
      layers: [],
      until: None,
    },
    cells~,
    seen={},
  )
  ignore(@engine.dispatch(engine, cause)) catch {
    @run.Stop::Refused(why, ..) => return why.code
    @run.Stop::Broken(why) => return why
    error => raise error
  }
  "done"
}

///|
/// The nights there are in the hall of this number, with how many songs and how long; and those that were seen.
async fn nights(t : @trial.Trial, no : Int64) -> String {
  guard t.rows(hall).iter().find_first(h => h[hall.f.no] == no) is Some(h) else {
    return "no hall"
  }
  let all = t
    .rows(night)
    .filter(n => n[night.f.hall] == h.id())
    .map(n => "\{n[night.f.night]}: \{n[night.f.songs]} \{n[night.f.length]}")
  all.sort()
  let seen = t
    .rows(notice)
    .filter(n => n[notice.f.hall] == h.id())
    .map(n => "\{n[notice.f.night]}")
  seen.sort()
  "\{all.join(", ")} | \{seen.join(", ")}"
}

///|
/// What is on record of the nights, of each event by itself.
async fn on_record(t : @trial.Trial) -> Map[String, Array[String]] {
  let out : Map[String, Array[String]] = Map([])
  for
    row in t.under().env.driver.query(
      "SELECT \"event\", \"column\", \"what\", \"by\" FROM \"_Change_\" WHERE \"entity\" = 'Night' ORDER BY 1, 2, 3",
      [],
    ) {
    guard row.get_at(0) is Some(Text(event)) &&
      row.get_at(1) is Some(Text(column)) &&
      row.get_at(2) is Some(Text(what)) &&
      row.get_at(3) is Some(Text(by)) else {
      fail("not as it is kept")
    }
    out
    .get_or_init(event, () => [])
    .push("\{column} \{what} \{by}".trim().to_owned())
  }
  out
}

///|
async test "whoever has a hand in it is on record, and whoever comes too late is refused" {
  on_each("derived_stands_by", [halls(true)], async fn(t) {
    let mut no = 0L
    // In a hall of its own with these nights: what it says, what is there then, and who is on record.
    let comes = async fn(
      what : String,
      had : Array[Int64],
      n : Int64,
      said : String,
      there : String,
      record : Array[String],
    ) {
      no += 1L
      let p = place(t, no, had)
      let before = on_record(t)
      let is_ = p.by(t.under(), what, no, n)
      let now = on_record(t)
        .iter()
        .filter(one => !before.contains(one.0))
        .flat_map(one => one.1.iter())
        .collect()
      assert_eq((what, is_, nights(t, no), now), (what, said, there, record))
    }
    comes("Plays", [], 1L, "done", "1: 1 3 | ", ["born [[\"Plays#1\",0]]"])
    comes("Plays", [1L], 1L, "done", "1: 2 8 | ", [
      "length changed [[\"Plays#1\",0]]", "songs changed [[\"Plays#1\",0]]",
    ])
    // Neither of the two that go takes the night along by itself. Both together do.
    comes("Clears", [1L, 1L, 2L], 1L, "done", "2: 1 5 | ", [
      "removed [[\"Clears#1\",0]]", "hall_id removed [[\"Clears#1\",0]]", "length removed [[\"Clears#1\",0]]",
      "night removed [[\"Clears#1\",0]]", "songs removed [[\"Clears#1\",0]]",
    ])
    // It has gone and come again: it has only changed, by the one and by the other.
    comes("Replaces", [1L, 2L], 1L, "done", "1: 1 7, 2: 1 5 | ", [
      "length changed [[\"Replaces#1\",0],[\"Replaces#2\",0]]",
    ])
    // Whichever of the two makes the night, it is one.
    comes("BothFind", [1L], 2L, "done", "1: 1 5, 2: 2 3 | ", [
      "born [[\"BothFind#1\",0],[\"BothFind#2\",0]]",
    ])
    comes("PlaysAndSees", [2L], 1L, "done", "1: 1 3, 2: 1 5 | ", [
      "born [[\"PlaysAndSees#1\",0]]",
    ])
    comes("Refills", [1L, 2L], 1L, "done", "1: 1 4, 2: 1 5 | ", [
      "length changed [[\"Refills#1\",0],[\"Refills#2\",0]]",
    ])
    comes("BothFill", [1L], 1L, "done", "1: 1 5 | ", [])
    comes("BothFill", [], 1L, "done", "1: 1 4 | ", [
      "born [[\"BothFill#1\",0],[\"BothFill#2\",0]]",
    ])
    comes("PutsOff", [1L], 1L, "done", "1: 1 4, 11: 1 5 | ", [
      "born [[\"PutsOff#1\",0]]", "length changed [[\"PutsOff#1\",0],[\"PutsOff#2\",0]]",
    ])
    comes("Refills", [2L], 1L, "done", "1: 1 4, 2: 1 5 | ", [
      "born [[\"Refills#2\",0]]",
    ])
    // For every night that is seen there is one more, and by then the hall is shut.
    comes("Shuts", [1L], 0L, "over", "1: 1 5 | ", [])
    comes("Shuts", [], 0L, "done", " | ", [])
    // Seen, and the hall is open: one more night.
    comes(
      "SeesAll",
      [1L, 2L],
      0L,
      "done",
      "1: 1 5, 2: 1 5, 101: 1 1, 102: 1 1 | 1, 2",
      [
        "born [[\"halls: Notice born#1\",0]]", "born [[\"halls: Notice born#1\",0]]",
      ],
    )
    // In a hall that is not there yet.
    let p = place(t, 1000L, [])
    assert_eq(p.by(t.under(), "BothFind", 1001L, 1L), "done")
    assert_eq(nights(t, 1001L), "1: 2 3 | ")
  })
}

///|
async test "where the hall is shut one more of a night that is there is let be, and a new night is not" {
  on_each("derived_stands_shut", [halls(false)], async fn(t) {
    let p = place(t, 1L, [1L])
    assert_eq(p.by(t.under(), "Shuts", 1L, 0L), "done")
    for one in [(1L, "done", "1: 2 11 | 1"), (2L, "over", "1: 2 11 | 1")] {
      let said = try
        t
        .app()
        .dispatch(hands, by=t.door().system("the office"), [
          hands.f.hall.to(p.id),
          hands.f.night.to(one.0),
        ])
      catch {
        error => told_of(error)
      } noraise {
        _ => "done"
      }
      assert_eq((said, nights(t, 1L)), (one.1, one.2))
    }
  })
}

///|
async test "whoever goes through all of a set and whoever puts the first of a kind into it come one after the other" {
  @bench.on_postgres("derived_stands_by_at_once", async fn(url) {
    // Nobody goes through the songs, and the hall itself is not asked for: it is for its nights that it is held.
    let t = @trial.Trial::open(
      [halls(false, only=["SeesAll"])],
      store=@app.postgres(url),
      starts_at=start,
    )
    let mut no = 0L
    for
      one in [
        ("SeesAll", "Hands", "1: 1 5, 2: 1 6 | 1"),
        ("Hands", "SeesAll", "1: 1 5, 2: 1 6 | 1, 2"),
      ] {
      no += 1L
      let p = place(t, no, [1L])
      let (a, b, waited) = two_at_once(t, e => p.by(e, one.0, no, 2L), e => {
        p.by(e, one.1, no, 2L)
      })
      assert_eq(
        (one.0, a, b, waited, nights(t, no)),
        (one.0, "done", "done", true, one.2),
      )
    }
    t.close()
  })
}
