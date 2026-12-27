///|
struct Bin {
  zone : @m.Field[Bin, @m.Zone, @m.Mutable]
  spot : @m.Field[Bin, @m.Vector, @m.Fixed]
  photo : @m.Field[Bin, @m.Blob?, @m.Fixed]
  next : @m.Field[Bin, @m.Points[Bin]?, @m.Fixed]
}

///|
let bin_name : @m.Name[Bin] = @m.name("Bin")

///|
let bin_pen : @m.Pen[Bin] = @m.pen(bin_name, c => {
  zone: c.mutable("zone", @m.time_zone),
  spot: c.col("spot", @m.vector(3)),
  photo: c.col("photo", @m.opt(@m.blob)),
  next: c.col("next", @m.opt(@m.points_to(bin_name))),
})

///|
let bin : @m.Entity[Bin] = bin_pen.entity()

///|
struct Puts {
  zone : @m.Field[Puts, @m.Zone, @m.Told]
  spot : @m.Field[Puts, @m.Vector, @m.Told]
  photo : @m.Field[Puts, @m.Blob?, @m.Told]
  /// What only points at a row is named by the id of the row.
  next : @m.Field[Puts, @m.Id[Bin]?, @m.Told]
  bins : @m.Appends[Puts, Bin]
}

///|
let puts : @m.Interaction[Puts, Unit, @m.System] = @m.interaction(
  "Puts",
  who=@m.system,
  outcome=@m.done(),
  i => {
    zone: i.arg("zone", @m.time_zone),
    spot: i.arg("spot", @m.vector(3)),
    photo: i.arg("photo", @m.opt(@m.blob)),
    next: i.arg_id_opt("next", bin.name, @m.anyones()),
    bins: i.appends(bin),
  },
  decide=(_, a, i) => {
    [
      bin_pen.row(i.bins, [
        bin.f.zone.to(a[i.zone]),
        bin.f.spot.to(a[i.spot]),
        bin.f.photo.to(a[i.photo]),
        bin.f.next.to(a[i.next].map(id => id.pointer())),
      ]),
    ]
  },
)

///|
struct Moves {
  bin : @m.Field[Moves, @m.Id[Bin], @m.Told]
  zone : @m.Field[Moves, @m.Zone, @m.Told]
}

///|
let moves : @m.Interaction[Moves, Unit, @m.System] = @m.interaction(
  "Moves",
  who=@m.system,
  outcome=@m.done(),
  i => {
    bin: i.arg_id("bin", bin.name, @m.anyones()),
    zone: i.arg("zone", @m.time_zone),
  },
)

///|
struct Seen {
  of_ : @m.Field[Seen, @m.Id[Bin], @m.Given]
  id : @m.Field[Seen, @m.Id[Bin], @m.Shown]
  zone : @m.Field[Seen, @m.Zone, @m.Shown]
  spot : @m.Field[Seen, @m.Vector, @m.Shown]
  photo : @m.Field[Seen, @m.Blob?, @m.Shown]
  next : @m.Field[Seen, @m.Points[Bin]?, @m.Shown]
}

///|
let seen : @m.Query[Seen] = @m.query(
  "seen",
  of=bin,
  under=[
    @m.grant("all_bins", of=bin, to=@m.system, allows=(_, _) => @m.lit(true), shows=b => {
      [b.zone.see(), b.spot.see(), b.photo.see(), b.next.see()]
    }),
  ],
  at_most=1,
  q => {
    of_: q.arg_id("of", bin.name),
    id: q.id(),
    zone: q.shows("zone", bin.f.zone),
    spot: q.shows("spot", bin.f.spot),
    photo: q.shows("photo", bin.f.photo),
    next: q.shows("next", bin.f.next),
  },
  where_=(b, q, s) => b.id().equals(q[s.of_]),
)

///|
let store_room : @m.Module = @m.module_(
  "store_room",
  [bin.part(), puts.part(), moves.part(), seen.part()],
  wires=w => {
    w.when_asked(moves, (i, _) => {
      [
        @m.at(bin, e => @m.by_id(e[i.bin]), (b, e) => {
          @m.always(bin_pen.apply(b.set(bin.f.zone, e[i.zone])))
        }),
      ]
    })
  },
)

///|
struct Shelf {
  there : Map[String, Bytes]
}

///|
impl @app.BlobStore for Shelf with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @app.BlobStore for Shelf with fn get(self, key) {
  self.there.get(key)
}

///|
impl @app.BlobStore for Shelf with fn delete(self, key) {
  self.there.remove(key)
}

///|
struct Room {
  app : @app.App
  by : @m.By[@m.System]
}

///|
async fn with_room(f : async (Room) -> Unit) -> Unit {
  // Told first, as what is wrong is not seen in the error of `open`.
  @debug.assert_eq(@app.check_all([store_room]), [])
  let shelf : Shelf = { there: Map([]), }
  let (app, door) = @app.App::open(
    [store_room],
    store=@app.sqlite(":memory:"),
    blobs=shelf,
  )
  f({ app, by: door.system("the keeper"), })
  app.close()
}

///|
/// Puts a bin there as whoever is outside asks for it: with a payload that is text all through. `other`: what is not
/// as it is in any bin.
async fn Room::puts(self : Room, other : Map[String, Json]) -> @m.Got[Seen] {
  let payload : Map[String, Json] = {
    "zone": "Asia/Tokyo",
    "spot": [1, 0, 0],
    "photo": null,
    "next": null,
  }
  for name, value in other {
    payload[name] = value
  }
  let text = Json::object(payload).stringify()
  let done = self.app.dispatch(puts, by=self.by, puts.decode(@json.parse(text)))
  self.sees(done.born(bin)[0])
}

///|
async fn Room::sees(self : Room, id : @m.Id[Bin]) -> @m.Got[Seen] {
  self.app.ask(seen, by=self.by, [seen.f.of_.to(id)]).rows[0]
}

///|
async test "the id of a row goes on as text, and the text names the row in the next dispatch" {
  with_room(async fn(room) {
    let one = room.puts({})
    let two = room.puts({})
    let text = one[seen.f.id].text()
    assert_true(@m.Id::parse(text) == one[seen.f.id])
    // In JSON, and by an application that reads the text itself.
    ignore(
      room.app.dispatch(
        moves,
        by=room.by,
        moves.decode({ "bin": Json::string(text), "zone": "Europe/Paris" }),
      ),
    )
    assert_eq(room.sees(@m.Id::parse(text))[seen.f.zone].text(), "Europe/Paris")
    assert_eq(room.sees(two[seen.f.id])[seen.f.zone].text(), "Asia/Tokyo")
  })
}

///|
async test "what points at a row goes on as text, and comes back pointing at the same" {
  with_room(async fn(room) {
    let first = room.puts({})
    let second = room.puts({ "next": Json::string(first[seen.f.id].text()) })
    guard second[seen.f.next] is Some(at) else { fail("it points at none") }
    let third = room.puts({ "next": Json::string(at.text()) })
    assert_true(third[seen.f.next] == Some(at))
    assert_true(third[seen.f.next] == Some(first[seen.f.id].pointer()))
    assert_eq(at.text(), first[seen.f.id].text())
  })
}

///|
async test "a time zone goes on as its name, and comes back the same" {
  with_room(async fn(room) {
    let zone = room.puts({ "zone": "America/New_York" })[seen.f.zone]
    assert_eq(zone.text(), "America/New_York")
    @debug.assert_eq(
      room.puts({ "zone": Json::string(zone.text()) })[seen.f.zone],
      zone,
    )
    @debug.assert_eq(@m.zone(zone.text()), zone)
  })
}

///|
async test "a vector goes on as its numbers, and comes back with every digit" {
  with_room(async fn(room) {
    let of_ : Array[Double] = [0.1, -1.0 / 3.0, 1.0e-20]
    let told : Json = Json::array(of_.map(x => Json::number(x)))
    let spot = room.puts({ "spot": told })[seen.f.spot]
    @debug.assert_eq(spot, @m.Vector::new(of_))
    let again = room.puts({ "spot": spot.to_json() })[seen.f.spot]
    @debug.assert_eq(again, spot)
    assert_eq(again.to_json(), spot.to_json())
  })
}

///|
async test "a large object goes on as its key, its size and its kind, and comes back the same with what is in it" {
  with_room(async fn(room) {
    let handed_in = room.app.put(by=room.by, b"a face", media_type="image/png")
    let one = room.puts({ "photo": handed_in.to_json() })
    guard one[seen.f.photo] is Some(photo) else { fail("there is none") }
    guard photo.to_json() is Object(told) else { fail("it is no object") }
    assert_eq(told.keys().collect(), ["key", "size", "media"])
    assert_eq(told["size"], 6)
    assert_eq(told["media"], "image/png")
    let again = room.puts({ "photo": photo.to_json() })
    @debug.assert_eq(again[seen.f.photo], Some(handed_in))
  })
}
