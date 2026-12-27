// One thing brings about many, and each of those something of its own: one way after the other in which a
// rule can come by the row it is about, or leave something behind.

///|
/// What the items of a room are to come to. Each has a rule of its own that follows.
enum Way {
  Idle
  /// The card the item points at is ended. A timer was running for it.
  Follows
  /// The locker with the word of the item is ended.
  Keys
  /// The tally of the item is made, or added to.
  Makes
  /// The same, by two rules: whichever comes first makes it.
  Shares
  /// A slip is made, numbered within the room: all in one group.
  Alike
  /// A stub is made, numbered within the card: each in a group of its own.
  Apart
  /// A line is written to the card, which shows the latest.
  Tells
  /// A seat is taken at the card, which counts them and lets only so many in.
  Sits
  /// An errand is sent out.
  Sends
  /// The guest of the item leaves, and what is his is erased.
  Erases
  /// The card shows its picture no more, and nothing else does.
  Drops
  /// The stacks of the item are taken away, and their leaves with them.
  Removes
  /// The last two lines of the card are taken away, which shows the one before.
  Unsays
  /// A sheet is made and numbered, and a label for the number it was given, which nobody knows beforehand.
  Labels
  /// A docket is made, numbered and stamped with the time; then a stamp for its number, and then a proof for
  /// that. Two more locks, each only known when it has been asked what time it is.
  Stamps
  /// A token is made, one after the other by the weight of the tag of the item. What it is asked by its state,
  /// by its check and by the order goes by the tag, which nothing else has read.
  Weighs
}

///|
impl @m.Choice for Way with fn text(self) {
  match self {
    Idle => "idle"
    Follows => "follows"
    Keys => "keys"
    Makes => "makes"
    Shares => "shares"
    Alike => "alike"
    Apart => "apart"
    Tells => "tells"
    Sits => "sits"
    Sends => "sends"
    Erases => "erases"
    Drops => "drops"
    Removes => "removes"
    Unsays => "unsays"
    Labels => "labels"
    Stamps => "stamps"
    Weighs => "weighs"
  }
}

///|
let ways : Array[Way] = [
  Follows,
  Keys,
  Makes,
  Shares,
  Alike,
  Apart,
  Tells,
  Sits,
  Sends,
  Erases,
  Drops,
  Removes,
  Unsays,
  Labels,
  Stamps,
  Weighs,
]

///|
impl @m.State for Way with fn next(self) {
  if self is Idle {
    ways
  } else {
    []
  }
}

///|
let every_way : Array[Way] = [Idle, ..ways]

///|
struct Room {
  marks : @m.Field[Room, Int64, @m.Derived]
  way : @m.Field[Room, Way, @m.Staged]
}

///|
let room_pen : @m.Pen[Room] = @m.pen(@m.name("Room"), c => {
  marks: c.derived("marks", @m.int),
  way: c.state("way", all=every_way, born=[Idle]),
})

///|
let room : @m.Entity[Room] = room_pen.entity()

///|
struct Mark {
  room : @m.Field[Mark, @m.Id[Room], @m.Link]
  way : @m.Field[Mark, Way, @m.Fixed]
}

///|
let mark_pen : @m.Pen[Mark] = @m.pen(@m.name("Mark"), c => {
  room: c.refers("room_id", room.name),
  way: c.col("way", @m.one_of(every_way)),
})

///|
let mark : @m.Entity[Mark] = mark_pen.entity()

///|
struct Guest {
  number : @m.Field[Guest, Int64, @m.Fixed]
  name : @m.Field[Guest, @m.Personal[String], @m.Fixed]
  state : @m.Field[Guest, Phase, @m.Staged]
}

///|
let guest_pen : @m.Pen[Guest] = @m.pen(
  @m.name("Guest"),
  c => {
    number: c.col("number", @m.int),
    name: c.held_by_itself(
      c.col("name", @m.personal(@m.text(least=1, most=200))),
    ),
    state: c.erases(c.state("state", all=[Open, Done, Ended], born=[Open]), on=[
      Done,
    ]),
  },
  keys=g => [@m.key([g.number.col()], or_refuse=over)],
)

///|
let guest : @m.Entity[Guest] = guest_pen.entity()

///|
let picture_type : @m.Type[@m.Blob] = @m.not_personal(
  @m.blob,
  why="a picture of a thing",
)

///|
struct Tag {
  title : @m.Field[Tag, String, @m.Fixed]
  weight : @m.Field[Tag, Int64, @m.Fixed]
}

///|
let tag_pen : @m.Pen[Tag] = @m.pen(@m.name("Tag"), c => {
  title: c.col("title", plain(1, 200)),
  weight: c.col("weight", @m.int),
})

///|
let tag : @m.Entity[Tag] = tag_pen.entity()

///|
struct Card {
  tag : @m.Field[Card, @m.Id[Tag], @m.Link]
  title : @m.Field[Card, String, @m.Fixed]
  due : @m.Field[Card, @m.Time, @m.Fixed]
  picture : @m.Field[Card, @m.Blob?, @m.Mutable]
  last : @m.Field[Card, String?, @m.Derived]
  seats : @m.Field[Card, Int64, @m.Derived]
  state : @m.Field[Card, Phase, @m.Staged]
}

///|
let card_pen : @m.Pen[Card] = @m.pen(@m.name("Card"), c => {
  tag: c.refers("tag_id", tag.name),
  title: c.col("title", plain(1, 200)),
  due: c.col("due", @m.time),
  picture: c.mutable("picture", @m.opt(picture_type)),
  last: c.derived("last", @m.opt(plain(1, 200))),
  seats: c.derived("seats", @m.int),
  state: c.state("state", all=[Open, Done, Ended], born=[Open]),
})

///|
let card : @m.Entity[Card] = card_pen.entity()

///|
let card_lapses : @m.Timer[Card] = @m.timer(
  "CardLapses",
  of=card,
  at=x => x.due,
  while_=x => x[card.f.state].among([Open]),
)

///|
fn[V] on_card_lapses(
  x : @m.Host[Card, V],
  _ : @m.Event[Card, V],
) -> @m.Cases[Card, V] {
  goes(card_pen, x, card.f.state, Done)
}

///|
/// It waits as long as the tag of the card says so: whoever changes a card has to look there.
let card_waits : @m.Timer[Card] = @m.timer(
  "CardWaits",
  of=card,
  at=x => x.due,
  while_=x => {
    x[card.f.tag.then(tag.f.weight)].at_most(@m.lit(-1L)) &
    x[card.f.state].among([Open])
  },
)

///|
fn[V] on_card_waits(
  x : @m.Host[Card, V],
  _ : @m.Event[Card, V],
) -> @m.Cases[Card, V] {
  goes(card_pen, x, card.f.state, Done)
}

///|
struct Line {
  card : @m.Field[Line, @m.Id[Card], @m.Link]
  body : @m.Field[Line, String, @m.Fixed]
  at : @m.Field[Line, @m.Time, @m.Fixed]
}

///|
let line_pen : @m.Pen[Line] = @m.pen(@m.name("Line"), c => {
  card: c.refers("card_id", card.name),
  body: c.col("body", plain(1, 200)),
  at: c.col("at", @m.time),
})

///|
let line : @m.Entity[Line] = line_pen.entity()

///|
struct Item {
  tag : @m.Field[Item, @m.Id[Tag], @m.Link]
  room : @m.Field[Item, @m.Id[Room], @m.Link]
  card : @m.Field[Item, @m.Id[Card], @m.Link]
  guest : @m.Field[Item, @m.Id[Guest], @m.Link]
  word : @m.Field[Item, String, @m.Fixed]
  way : @m.Field[Item, Way, @m.Staged]
}

///|
let item_pen : @m.Pen[Item] = @m.pen(@m.name("Item"), c => {
  tag: c.refers("tag_id", tag.name),
  room: c.refers("room_id", room.name),
  card: c.refers("card_id", card.name),
  guest: c.refers("guest_id", guest.name),
  word: c.col("word", plain(1, 200)),
  way: c.state("way", all=every_way, born=[Idle]),
})

///|
let item : @m.Entity[Item] = item_pen.entity()

///|
struct Locker {
  word : @m.Field[Locker, String, @m.Fixed]
  state : @m.Field[Locker, Phase, @m.Staged]
}

///|
let locker_pen : @m.Pen[Locker] = @m.pen(
  @m.name("Locker"),
  c => {
    word: c.col("word", plain(1, 200)),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  keys=l => [@m.key([l.word.col()], or_refuse=over)],
)

///|
let locker : @m.Entity[Locker] = locker_pen.entity()

///|
struct Tally {
  item : @m.Field[Tally, @m.Id[Item], @m.Link]
  n : @m.Field[Tally, Int64, @m.Kept]
}

///|
let tally_pen : @m.Pen[Tally] = @m.pen(
  @m.name("Tally"),
  c => {
    item: c.refers("item_id", item.name),
    n: c.kept("n", @m.int, starts=0L),
  },
  keys=t => [@m.key([t.item.col()], or_refuse=over)],
)

///|
let tally : @m.Entity[Tally] = tally_pen.entity()

///|
struct Slip {
  room : @m.Field[Slip, @m.Id[Room], @m.Link]
  no : @m.Field[Slip, Int64, @m.Stamped]
}

///|
let slip_pen : @m.Pen[Slip] = @m.pen(@m.name("Slip"), c => {
  let room = c.refers("room_id", room.name)
  { room, no: c.sequence("no", within=[room.col()]), }
})

///|
let slip : @m.Entity[Slip] = slip_pen.entity()

///|
struct Stub {
  card : @m.Field[Stub, @m.Id[Card], @m.Link]
  no : @m.Field[Stub, Int64, @m.Stamped]
}

///|
let stub_pen : @m.Pen[Stub] = @m.pen(@m.name("Stub"), c => {
  let card = c.refers("card_id", card.name)
  { card, no: c.sequence("no", within=[card.col()]), }
})

///|
let stub : @m.Entity[Stub] = stub_pen.entity()

///|
struct Sheet {
  room : @m.Field[Sheet, @m.Id[Room], @m.Link]
  no : @m.Field[Sheet, Int64, @m.Stamped]
}

///|
let sheet_pen : @m.Pen[Sheet] = @m.pen(
  @m.name("Sheet"),
  c => {
    let room = c.refers("room_id", room.name)
    { room, no: c.sequence("no", within=[room.col()]), }
  },
  keys=s => [@m.key([s.room.col(), s.no.col()], or_refuse=over)],
)

///|
let sheet : @m.Entity[Sheet] = sheet_pen.entity()

///|
struct Label {
  room : @m.Field[Label, @m.Id[Room], @m.Link]
  no : @m.Field[Label, Int64, @m.Fixed]
  sheets : @m.Field[Label, Int64, @m.Kept]
}

///|
let label_pen : @m.Pen[Label] = @m.pen(
  @m.name("Label"),
  c => {
    room: c.refers("room_id", room.name),
    no: c.col("no", @m.int),
    sheets: c.kept("sheets", @m.int, starts=0L),
  },
  keys=l => [@m.key([l.room.col(), l.no.col()], or_refuse=over)],
)

///|
let label : @m.Entity[Label] = label_pen.entity()

///|
struct Docket {
  room : @m.Field[Docket, @m.Id[Room], @m.Link]
  no : @m.Field[Docket, Int64, @m.Stamped]
  at : @m.Field[Docket, @m.Time, @m.Fixed]
}

///|
let docket_pen : @m.Pen[Docket] = @m.pen(@m.name("Docket"), c => {
  let room = c.refers("room_id", room.name)
  { room, no: c.sequence("no", within=[room.col()]), at: c.col("at", @m.time), }
})

///|
let docket : @m.Entity[Docket] = docket_pen.entity()

///|
struct Stamp {
  room : @m.Field[Stamp, @m.Id[Room], @m.Link]
  no : @m.Field[Stamp, Int64, @m.Fixed]
}

///|
let stamp_pen : @m.Pen[Stamp] = @m.pen(
  @m.name("Stamp"),
  c => { room: c.refers("room_id", room.name), no: c.col("no", @m.int), },
  keys=s => [@m.key([s.room.col(), s.no.col()], or_refuse=over)],
)

///|
let stamp : @m.Entity[Stamp] = stamp_pen.entity()

///|
struct Proof {
  room : @m.Field[Proof, @m.Id[Room], @m.Link]
  no : @m.Field[Proof, Int64, @m.Fixed]
}

///|
let proof_pen : @m.Pen[Proof] = @m.pen(
  @m.name("Proof"),
  c => { room: c.refers("room_id", room.name), no: c.col("no", @m.int), },
  keys=s => [@m.key([s.room.col(), s.no.col()], or_refuse=over)],
)

///|
let proof : @m.Entity[Proof] = proof_pen.entity()

///|
struct Token {
  tag : @m.Field[Token, @m.Id[Tag], @m.Link]
  title : @m.Field[Token, String, @m.Derived]
  state : @m.Field[Token, Phase, @m.Staged]
}

///|
let token_pen : @m.Pen[Token] = @m.pen(
  @m.name("Token"),
  c => {
    tag: c.refers("tag_id", tag.name),
    title: c.derived("title", plain(1, 200)),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  gates=t => {
    [
      @m.gate(
        t.state,
        Open,
        h => h[t.tag.then(tag.f.weight)].at_least(@m.lit(1L)),
        or_refuse=full,
      ),
    ]
  },
  checks=t => {
    [@m.check(h => h[t.title].equals(@m.lit("a tag")), or_refuse=full)]
  },
)

///|
let token : @m.Entity[Token] = token_pen.entity()

///|
struct Seat {
  card : @m.Field[Seat, @m.Id[Card], @m.Link]
  title : @m.Field[Seat, String, @m.Derived]
  state : @m.Field[Seat, Phase, @m.Staged]
}

///|
let seat_pen : @m.Pen[Seat] = @m.pen(
  @m.name("Seat"),
  c => {
    card: c.refers("card_id", card.name),
    title: c.derived("title", plain(1, 200)),
    state: c.state("state", all=[Open, Done, Ended], born=[Open]),
  },
  keys=s => [@m.key([s.card.col()], replays=true, or_refuse=over)],
  gates=s => {
    [
      @m.gate(
        s.state,
        Open,
        h => {
          h[s.card.then(card.f.state)].among([Open]) &
          h[s.card.then(card.f.seats)].at_most(@m.lit(1L))
        },
        or_refuse=full,
      ),
    ]
  },
)

///|
let seat : @m.Entity[Seat] = seat_pen.entity()

///|
struct Errand {
  card : @m.Field[Errand, @m.Id[Card], @m.Link]
  state : @m.Field[Errand, PrintState, @m.Staged]
}

///|
let errand_pen : @m.Pen[Errand] = @m.pen(@m.name("Errand"), c => {
  card: c.refers("card_id", card.name),
  state: c.state("state", all=[Asked, Unclear, Printed, Failed], born=[Asked]),
})

///|
let errand : @m.Entity[Errand] = errand_pen.entity()

///|
fn[V] errand_ends(
  x : @m.Host[Errand, V],
  to : PrintState,
) -> @m.Cases[Errand, V] {
  @m.always(
    errand_pen.apply(
      x.moves(errand.f.state, from=[Asked, Unclear], to~, or_refuse=over),
    ),
  )
}

///|
let runner : @m.Process[Errand, Receipt] = errand_pen.process(
  "Runner",
  state=x => x.state,
  starts=[Asked],
  sends=x => {
    [
      x[errand.f.card.then(card.f.title)].sent("title"),
      x[errand.f.card.then(card.f.tag).then(tag.f.title)].sent("tag"),
    ]
  },
  retry=@m.retry(times=5, within=@m.minutes(10)),
  receipt=c => { link: c.col("link", @m.text(least=1, most=200)), },
  completed=(_, x, _) => errand_ends(x, Printed),
  failed=(x, _) => errand_ends(x, Failed),
  unknown=Unclear,
  look_up=@m.look_up_every(@m.minutes(5)),
  turned=@m.turned_only_recorded(why="somebody looks after the runner"),
)

///|
struct Stack {
  item : @m.Field[Stack, @m.Id[Item], @m.Link]
}

///|
let stack_pen : @m.Pen[Stack] = @m.pen(@m.name("Stack"), c => {
  item: c.refers("item_id", item.name),
})

///|
let stack : @m.Entity[Stack] = stack_pen.entity()

///|
/// Nothing holds a stack together here: but whoever takes one away has to be sure of that.
struct Clip {
  stack : @m.Field[Clip, @m.Id[Stack], @m.Link]
}

///|
let clip_pen : @m.Pen[Clip] = @m.pen(@m.name("Clip"), c => {
  stack: c.refers("stack_id", stack.name),
})

///|
let clip : @m.Entity[Clip] = clip_pen.entity()

///|
struct Leaf {
  stack : @m.Field[Leaf, @m.Id[Stack], @m.Link]
}

///|
let leaf_pen : @m.Pen[Leaf] = @m.pen(@m.name("Leaf"), c => {
  stack: c.refers("stack_id", stack.name, on_remove=RemoveToo),
})

///|
let leaf : @m.Entity[Leaf] = leaf_pen.entity()

///|
let told_key : @m.DigestKey = @m.digest_key("told")

///|
struct Says {
  digests : @m.Digests[Says]
  nr : @m.Field[Says, Int64, @m.Told]
  number : @m.Field[Says, Int64, @m.Told]
  words : @m.Field[Says, Array[@m.Personal[String]], @m.Told]
}

///|
/// Another system tells what somebody has said, in so many words, each of them his.
let says : @m.Interaction[Says, Unit, @m.System] = @m.interaction(
  "Says",
  who=@m.system,
  outcome=@m.done(),
  i => {
    let number = i.arg("number", @m.int)
    {
      digests: i.digests(told_key),
      nr: i.arg("nr", @m.int),
      number,
      words: i.held_by_one(
        i.arg("words", @m.list(@m.personal(@m.text(least=1, most=200)))),
        guest,
        by=g => [g.number.told_by(number)],
      ),
    }
  },
  once=@m.reported(i => [i.nr.col()]),
)

///|
struct Seats {
  cards : @m.Field[Seats, Array[@m.Id[Card]], @m.Told]
  rows : @m.Appends[Seats, Seat]
}

///|
/// A seat at each of the cards that are named. Whoever has one there keeps it.
let seats : @m.Interaction[Seats, Unit, @m.System] = @m.interaction(
  "Seats",
  who=@m.system,
  outcome=@m.done(),
  i => {
    cards: i.arg_ids(
      "card_ids",
      card.name,
      @m.anyones().on_its_own(why="nobody asks for the tag of a card here"),
    ),
    rows: i.appends(seat),
  },
  decide=(_, args, i) => {
    args[i.cards].map(at => {
      seat_pen.row(i.rows, [seat.f.card.to(at), seat.f.state.born(Open)])
    })
  },
)

///|
struct Wish {
  card : @m.Field[Wish, @m.Id[Card], @m.Found]
}

///|
/// One line of a list: the row has to be there, and something is asked of the one it points at.
let wish : @m.Record[Wish] = @m.record(
  @m.system,
  i => {
    card: i.arg_row(
      "card_id",
      card.name,
      missing=over,
      on_its_own="nobody asks for the tag of a card here",
    ),
  },
  checks=i => {
    [
      @m.check(
        x => x[i.card.then(card.f.tag).then(tag.f.weight)].at_least(@m.lit(0L)),
        or_refuse=over,
      ),
    ]
  },
)

///|
struct Wishes {
  lines : @m.Field[Wishes, Array[@m.Args[Wish]], @m.Told]
  rows : @m.Appends[Wishes, Seat]
}

///|
/// The same, each card in a line of its own that is checked.
let wishes : @m.Interaction[Wishes, Unit, @m.System] = @m.interaction(
  "Wishes",
  who=@m.system,
  outcome=@m.done(),
  i => { lines: i.arg("lines", @m.list(wish.ty)), rows: i.appends(seat), },
  decide=(_, args, i) => {
    args[i.lines].map(line => {
      seat_pen.row(i.rows, [
        seat.f.card.to(line[wish.f.card]),
        seat.f.state.born(Open),
      ])
    })
  },
)

///|
struct Turns {
  room : @m.Field[Turns, @m.Id[Room], @m.Told]
  way : @m.Field[Turns, Way, @m.Told]
  marks : @m.ProtectsSet[Turns, Mark, Room]?
}

///|
fn turns(name : String) -> @m.Interaction[Turns, Unit, @m.System] {
  @m.interaction(name, who=@m.system, outcome=@m.done(), i => {
    room: i.arg_id("room_id", room.name, @m.anyones()),
    way: i.arg("way", @m.one_of(every_way)),
    marks: None,
  })
}

///|
/// The same, but there is a decision, which has looked at the room. So all is tried once before it is done, also
/// what the rules do, and that takes statements of its own.
fn turns_tried(name : String) -> @m.Interaction[Turns, Unit, @m.System] {
  @m.interaction(
    name,
    who=@m.system,
    outcome=@m.done(),
    i => {
      room: i.arg_id("room_id", room.name, @m.anyones()),
      way: i.arg("way", @m.one_of(every_way)),
      marks: Some(
        i.protects_set(
          mark,
          within=m => m.room,
          may_grow="a room may be marked at any time",
          m => [m.way.col()],
        ),
      ),
    },
    decide=(ctx, args, i) => {
      ignore(ctx.all(i.marks.unwrap(), args[i.room]))
      []
    },
  )
}

///|
/// The room goes there at once: what follows can be told from the beginning.
let turns_at_once : @m.Interaction[Turns, Unit, @m.System] = turns(
  "TurnsAtOnce",
)

///|
/// The room is marked, and goes there because of how often it is: only the counting tells.
let turns_by_count : @m.Interaction[Turns, Unit, @m.System] = turns(
  "TurnsByCount",
)

///|
let tried_at_once : @m.Interaction[Turns, Unit, @m.System] = turns_tried(
  "TriedAtOnce",
)

///|
let tried_by_count : @m.Interaction[Turns, Unit, @m.System] = turns_tried(
  "TriedByCount",
)

///|
struct Fill {
  /// The numbers of the guests, and the words on the lockers, begin with it.
  from : @m.Field[Fill, Int64, @m.Told]
  many : @m.Field[Fill, Int64, @m.Told]
  /// When the timers of the cards go off.
  due : @m.Field[Fill, @m.Time, @m.Told]
  /// One for each card, or none at all.
  pictures : @m.Field[Fill, Array[@m.Blob], @m.Told]
  rooms : @m.Appends[Fill, Room]
  guests : @m.Appends[Fill, Guest]
  cards : @m.Appends[Fill, Card]
  items : @m.Appends[Fill, Item]
  lockers : @m.Appends[Fill, Locker]
  stacks : @m.Appends[Fill, Stack]
  leaves : @m.Appends[Fill, Leaf]
  tags : @m.Appends[Fill, Tag]
  lines : @m.Appends[Fill, Line]
}

///|
/// A room with so many items, each with a card, a guest, a locker and a stack of its own.
let fill : @m.Interaction[Fill, Unit, @m.System] = @m.interaction(
  "Fill",
  who=@m.system,
  outcome=@m.done(),
  i => {
    from: i.arg("from", @m.int),
    many: i.arg("many", @m.int),
    due: i.arg("due", @m.time),
    pictures: i.arg("pictures", @m.list(picture_type)),
    rooms: i.appends(room),
    guests: i.appends(guest),
    cards: i.appends(card),
    items: i.appends(item),
    lockers: i.appends(locker),
    stacks: i.appends(stack),
    leaves: i.appends(leaf),
    tags: i.appends(tag),
    lines: i.appends(line),
  },
  decide=(ctx, args, i) => {
    let at = room_pen.numbered(ctx, i.rooms, [room.f.way.born(Idle)])
    let out = [at.row()]
    for n in args[i.from]..<(args[i.from] + args[i.many]) {
      let t = tag_pen.numbered(ctx, i.tags, [
        tag.f.title.to("a tag"),
        tag.f.weight.to(n),
      ])
      let c = card_pen.numbered(ctx, i.cards, [
        card.f.tag.to(t.id()),
        card.f.title.to("a card"),
        card.f.picture.to(args[i.pictures].get((n - args[i.from]).to_int())),
        card.f.due.to(args[i.due]),
        card.f.state.born(Open),
      ])
      let g = guest_pen.numbered(ctx, i.guests, [
        guest.f.number.to(n),
        guest.f.name.to(@m.Personal::of("Bea")),
        guest.f.state.born(Open),
      ])
      let word = "word \{n}"
      let said = (body : String, at : Int64) => {
        line_pen.row(i.lines, [
          line.f.card.to(c.id()),
          line.f.body.to(body),
          line.f.at.to(@m.at_ms(at)),
        ])
      }
      let x = item_pen.numbered(ctx, i.items, [
        item.f.tag.to(t.id()),
        item.f.room.to(at.id()),
        item.f.card.to(c.id()),
        item.f.guest.to(g.id()),
        item.f.word.to(word),
        item.f.way.born(Idle),
      ])
      let s = stack_pen.numbered(ctx, i.stacks, [stack.f.item.to(x.id())])
      out.append([
        t.row(),
        c.row(),
        g.row(),
        said("first", 1L),
        said("then", 2L),
        said("then", 3L),
        x.row(),
        locker_pen.row(i.lockers, [
          locker.f.word.to(word),
          locker.f.state.born(Open),
        ]),
        s.row(),
        leaf_pen.row(i.leaves, [leaf.f.stack.to(s.id())]),
      ])
    }
    out
  },
)

///|
/// The room comes to the way that is asked for.
fn[V] room_goes(
  h : @m.Host[Room, V],
  way : @m.Expr[Room, V, Way],
  if_ : @m.Expr[Room, V, Bool],
) -> @m.Cases[Room, V] {
  let to = (to : Way) => {
    room_pen.apply(h.moves(room.f.way, from=[Idle], to~, or_refuse=over))
  }
  let mut cases = @m.when(if_.negate(), @m.skip(why="it is not marked"))
  for one in ways {
    cases = cases.when(way.among([one]), to(one))
  }
  cases.otherwise(@m.skip(why="it stays as it is"))
}

///|
let many_ways : @m.Module = ways_with([])

///|
/// `more`: timers there are beside the one.
fn ways_with(more : Array[@m.Timer[Card]]) -> @m.Module {
  @m.module_(
    "many_ways",
    [
      ..more.map(t => t.part()),
      room.part(),
      mark.part(),
      guest.part(),
      card.part(),
      card_lapses.part(),
      card_waits.part(),
      line.part(),
      item.part(),
      locker.part(),
      tally.part(),
      slip.part(),
      stub.part(),
      seat.part(),
      seats.part(),
      wishes.part(),
      errand.part(),
      runner.part(),
      stack.part(),
      leaf.part(),
      clip.part(),
      tag.part(),
      sheet.part(),
      label.part(),
      docket.part(),
      stamp.part(),
      proof.part(),
      token.part(),
      says.part(),
      turns_at_once.part(),
      turns_by_count.part(),
      tried_at_once.part(),
      tried_by_count.part(),
      fill.part(),
      @m.unfinished_goes_to(@m.system).part(),
    ],
    wires=w => {
      w.on(card_lapses.due(), [@m.at(card, _ => @m.own_row(), on_card_lapses)])
      w.on(card_waits.due(), [@m.at(card, _ => @m.own_row(), on_card_waits)])
      for one in more {
        w.on(one.due(), [@m.at(card, _ => @m.own_row(), on_card_lapses)])
      }
      w.compute(room.f.marks, @m.count(mark, by=mark.f.room))
      w.compute(
        card.f.last,
        @m.latest(line, by=line.f.card, value=x => x[line.f.body], order=x => {
          x[line.f.at]
        }),
      )
      w.compute(
        card.f.seats,
        @m.count(seat, by=seat.f.card, where_=x => x[seat.f.state].among([Open])),
      )
      w.compute(seat.f.title, @m.lookup(seat.f.card.then(card.f.title)))
      w.compute(token.f.title, @m.lookup(token.f.tag.then(tag.f.title)))
      w.when_asked(says, (i, _) => {
        [
          @m.at(
            guest,
            e => {
              @m.by_key(
                [guest.f.number.matches(e[i.number])],
                missing=@m.refuse(not_found),
              )
            },
            (_, _) => @m.always(@m.skip(why="it is on record")),
          ),
        ]
      })
      for by in [turns_at_once, tried_at_once] {
        w.when_asked(by, (i, _) => {
          [
            @m.at(
              room,
              e => @m.by_id(e[i.room], missing=@m.refuse(not_found)),
              (h, e) => room_goes(h, e[i.way], @m.lit(true)),
            ),
          ]
        })
      }
      for by in [turns_by_count, tried_by_count] {
        w.when_asked(by, (i, _) => {
          [
            @m.at(
              room,
              e => @m.by_id(e[i.room], missing=@m.refuse(not_found)),
              (h, e) => {
                @m.always(
                  mark_pen.births(_ => {
                    [mark.f.room.from(h.id()), mark.f.way.from(e[i.way])]
                  }),
                )
              },
            ),
          ]
        })
      }
      w.on(mark.born(), [
        @m.at(room, e => @m.by_id(e[mark.f.room]), (h, e) => {
          room_goes(h, e[mark.f.way], h[room.f.marks].at_least(@m.lit(1L)))
        }),
      ])
      for way in ways {
        w.on(room.f.way.enters(way), [
          @m.each(
            item,
            within=item.f.room,
            of=e => e.id(),
            where_=(x, _) => x[item.f.way].among([Idle]),
            door=@m.still_open(why="a room is filled once"),
            (x, _) => {
              @m.always(
                item_pen.apply(
                  x.moves(item.f.way, from=[Idle], to=way, or_refuse=over),
                ),
              )
            },
          ),
        ])
      }
      w.on(item.f.way.enters(Follows), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, _) => {
          card_pen.in_turn(goes(card_pen, c, card.f.state, Ended))
        }),
      ])
      w.on(item.f.way.enters(Keys), [
        @m.at(
          locker,
          e => {
            @m.by_key(
              [locker.f.word.matches(e[item.f.word])],
              missing=@m.refuse(not_found),
            )
          },
          (l, _) => {
            locker_pen.in_turn(goes(locker_pen, l, locker.f.state, Ended))
          },
        ),
      ])
      let tallied = (place : Int32) => {
        let step : @m.Step[Item] = @m.at(
          tally,
          e => tally_pen.or_born([tally.f.item.matches(e.id())], []),
          (t, _) => {
            tally_pen.in_turn(
              place~,
              @m.always(
                tally_pen.apply(t.set(tally.f.n, t[tally.f.n] + @m.lit(1L))),
              ),
            )
          },
        )
        step
      }
      w.on(item.f.way.enters(Makes), [tallied(0)])
      w.on(item.f.way.enters(Shares), [tallied(0), tallied(1)])
      w.on(item.f.way.enters(Alike), [
        @m.at(room, e => @m.by_id(e[item.f.room]), (h, _) => {
          slip_pen.in_turn(
            @m.always(slip_pen.births(_ => [slip.f.room.from(h.id())])),
          )
        }),
      ])
      w.on(item.f.way.enters(Apart), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, _) => {
          stub_pen.in_turn(
            @m.always(stub_pen.births(_ => [stub.f.card.from(c.id())])),
          )
        }),
      ])
      w.on(item.f.way.enters(Tells), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, e) => {
          @m.always(
            line_pen.births(_ => {
              [
                line.f.card.from(c.id()),
                line.f.body.from(@m.lit("told")),
                line.f.at.from(e.now()),
              ]
            }),
          )
        }),
      ])
      w.on(item.f.way.enters(Sits), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, _) => {
          seat_pen.in_turn(
            @m.always(
              seat_pen.births(_ => {
                [seat.f.card.from(c.id()), seat.f.state.born(Open)]
              }),
            ),
          )
        }),
      ])
      w.on(item.f.way.enters(Sends), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, _) => {
          @m.always(
            errand_pen.births(_ => {
              [errand.f.card.from(c.id()), errand.f.state.born(Asked)]
            }),
          )
        }),
      ])
      w.on(item.f.way.enters(Erases), [
        @m.at(guest, e => @m.by_id(e[item.f.guest]), (g, _) => {
          guest_pen.in_turn(goes(guest_pen, g, guest.f.state, Done))
        }),
      ])
      w.on(item.f.way.enters(Drops), [
        @m.at(card, e => @m.by_id(e[item.f.card]), (c, _) => {
          card_pen.in_turn(
            @m.always(card_pen.apply(c.set(card.f.picture, @m.none()))),
          )
        }),
      ])
      w.on(item.f.way.enters(Removes), [
        @m.each(
          stack,
          within=stack.f.item,
          of=e => e.id(),
          where_=(_, _) => @m.lit(true),
          through=leaf_pen.rows_in_turn(),
          door=@m.still_open(why="an item has its stack from the beginning"),
          // The leaves of a stack go with it.
          (s, _) => {
            stack_pen.in_turn(
              leaf_pen.in_turn(@m.always(stack_pen.apply(s.remove()))),
            )
          },
        ),
      ])
      w.on(item.f.way.enters(Unsays), [
        @m.each(
          line,
          within=line.f.card,
          of=e => e[item.f.card],
          where_=(l, _) => l[line.f.body].equals(@m.lit("then")),
          door=@m.still_open(why="more may be said"),
          (l, _) => line_pen.in_turn(@m.always(line_pen.apply(l.remove()))),
        ),
      ])
      w.on(item.f.way.enters(Labels), [
        @m.at(room, e => @m.by_id(e[item.f.room]), (h, _) => {
          sheet_pen.in_turn(
            @m.always(sheet_pen.births(_ => [sheet.f.room.from(h.id())])),
          )
        }),
      ])
      w.on(sheet.born(), [
        @m.at(
          label,
          e => {
            label_pen.or_born(
              [
                label.f.room.matches(e[sheet.f.room]),
                label.f.no.matches(e[sheet.f.no]),
              ],
              [],
            )
          },
          (l, e) => {
            label_pen.in_turn(
              by=[e[sheet.f.no].first_least()],
              @m.always(
                label_pen.apply(
                  l.set(label.f.sheets, l[label.f.sheets] + @m.lit(1L)),
                ),
              ),
            )
          },
        ),
      ])
      w.on(item.f.way.enters(Stamps), [
        @m.at(room, e => @m.by_id(e[item.f.room]), (h, e) => {
          docket_pen.in_turn(
            @m.always(
              docket_pen.births(_ => {
                [docket.f.room.from(h.id()), docket.f.at.from(e.now())]
              }),
            ),
          )
        }),
      ])
      w.on(docket.born(), [
        @m.at(room, e => @m.by_id(e[docket.f.room]), (h, e) => {
          @m.always(
            stamp_pen.births(_ => {
              [stamp.f.room.from(h.id()), stamp.f.no.from(e[docket.f.no])]
            }),
          )
        }),
      ])
      w.on(stamp.born(), [
        @m.at(room, e => @m.by_id(e[stamp.f.room]), (h, e) => {
          @m.always(
            proof_pen.births(_ => {
              [proof.f.room.from(h.id()), proof.f.no.from(e[stamp.f.no])]
            }),
          )
        }),
      ])
      w.on(item.f.way.enters(Weighs), [
        @m.at(room, e => @m.by_id(e[item.f.room]), (_, e) => {
          token_pen.in_turn(
            by=[e[item.f.tag.then(tag.f.weight)].first_least()],
            @m.always(
              token_pen.births(_ => {
                [token.f.tag.from(e[item.f.tag]), token.f.state.born(Open)]
              }),
            ),
          )
        }),
      ])
      // Whether a stub may still come to a card hangs on the tag of the card, which nobody else asks.
      w.on(card.f.state.enters(Done), [
        @m.each(
          stub,
          within=stub.f.card,
          of=e => e.id(),
          where_=(_, _) => @m.lit(true),
          door=@m.closed(
            (e, _) => {
              e[card.f.tag.then(tag.f.weight)].at_most(@m.lit(-1L)) |
              e[card.f.state].among([Done])
            },
            or_refuse=over,
          ),
          (_, _) => @m.always(@m.skip(why="it stays")),
        ),
      ])
      w.on(card.f.state.enters(Ended), [
        @m.each(
          seat,
          within=seat.f.card,
          of=e => e.id(),
          where_=(s, _) => s[seat.f.state].among([Open]),
          door=@m.closed(
            (e, _) => e[card.f.state].among([Ended]),
            or_refuse=over,
          ),
          (s, _) => seat_pen.in_turn(goes(seat_pen, s, seat.f.state, Ended)),
        ),
      ])
    },
  )
}

///|
test "nothing is wrong with the ways that are declared" {
  let cap = @kernel.Cap::mint()
  @debug.assert_eq(
    @check.findings([many_ways.plan(cap)]).map(f => {
      "\{f.check} \{f.at}: \{f.what}"
    }),
    [],
  )
}

///|
/// What the items of a room and all that hangs on them have come to.
fn room_says(id : String) -> String {
  let mine = "IN (SELECT \"id\" FROM \"Item\" WHERE \"room_id\" = '\{id}')"
  let of = (column : String) => {
    "IN (SELECT \"\{column}\" FROM \"Item\" WHERE \"room_id\" = '\{id}')"
  }
  let n = (what : String, from : String) => {
    "'; \{what} ' || (SELECT count(*) FROM \{from})"
  }
  "SELECT \"way\" || " +
  [
    n(
      "items gone there",
      "\"Item\" i WHERE i.\"room_id\" = '\{id}' AND i.\"way\" = r.\"way\"",
    ),
    n(
      "cards ended",
      "\"Card\" WHERE \"id\" \{of("card_id")} AND \"state\" = 'ended'",
    ),
    n(
      "cards told",
      "\"Card\" WHERE \"id\" \{of("card_id")} AND \"last\" = 'told'",
    ),
    n(
      "lockers ended",
      "\"Locker\" WHERE \"word\" \{of("word")} AND \"state\" = 'ended'",
    ),
    n("tallies", "\"Tally\" WHERE \"item_id\" \{mine} AND \"n\" = 1"),
    n("tallies of two", "\"Tally\" WHERE \"item_id\" \{mine} AND \"n\" = 2"),
    n("slips", "\"Slip\" WHERE \"room_id\" = '\{id}'"),
    n(
      "the last slip",
      "(SELECT 1 FROM \"Slip\" WHERE \"room_id\" = '\{id}' AND \"no\" = (SELECT count(*) FROM \"Slip\" WHERE \"room_id\" = '\{id}')) y",
    ),
    n("stubs", "\"Stub\" WHERE \"card_id\" \{of("card_id")} AND \"no\" = 1"),
    n("seats", "\"Card\" WHERE \"id\" \{of("card_id")} AND \"seats\" = 1"),
    n(
      "errands",
      "\"Errand\" WHERE \"card_id\" \{of("card_id")} AND \"state\" = 'asked'",
    ),
    n(
      "requests",
      "\"_Request_\" WHERE \"host_id\" IN (SELECT \"id\" FROM \"Errand\" WHERE \"card_id\" \{of("card_id")})",
    ),
    n(
      "guests erased",
      "\"Guest\" WHERE \"id\" \{of("guest_id")} AND \"state\" = 'done' AND \"name\" IS NULL",
    ),
    n(
      "pictures",
      "\"Card\" WHERE \"id\" \{of("card_id")} AND \"picture\" IS NOT NULL",
    ),
    n("stacks", "\"Stack\" WHERE \"item_id\" \{mine}"),
    n(
      "cards back to the first",
      "\"Card\" WHERE \"id\" \{of("card_id")} AND \"last\" = 'first'",
    ),
    n("labels", "\"Label\" WHERE \"room_id\" = '\{id}' AND \"sheets\" = 1"),
    n("proofs", "\"Proof\" WHERE \"room_id\" = '\{id}'"),
    n(
      "tokens",
      "\"Token\" WHERE \"tag_id\" \{of("tag_id")} AND \"state\" = 'open'",
    ),
    n(
      "leaves",
      "\"Leaf\" l JOIN \"Stack\" s ON s.\"id\" = l.\"stack_id\" WHERE s.\"item_id\" \{mine}",
    ),
  ].join(" || ") +
  " FROM \"Room\" r WHERE \"id\" = '\{id}'"
}

///|
/// Long after anything here is done.
let far_off : Int64 = 3_000_000_000_000L

///|
/// A new room with so many items, and the number their guests and words begin with.
async fn Yard::filled(
  self : Yard,
  many : Int32,
  due~ : Int64 = far_off,
  pictures~ : Array[@m.Blob] = [],
) -> (Array[@plan.RowKey], Int64) {
  self.keys += 1
  let from = self.keys.to_int64() * 1_000_000L
  let born = self.does(fill, self.door.system("the yard"), [
      fill.f.from.to(from),
      fill.f.many.to(many.to_int64()),
      fill.f.due.to(@m.at_ms(due)),
      fill.f.pictures.to(pictures),
    ]).born
  (born, from)
}

///|
/// What the room has come to, each part with a `;` after it.
async fn Yard::room(self : Yard, id : String) -> String {
  guard self.watched.under.query(room_says(id), []) is [row] &&
    row.get_at(0) is Some(Text(says)) else {
    fail("the room is gone")
  }
  "\{says};"
}

///|
/// A room with so many items goes this way. What was sent for it, and what it has come to.
async fn Yard::goes_way(
  self : Yard,
  by : @m.Interaction[Turns, Unit, @m.System],
  way : Way,
  many : Int32,
) -> (Array[Sent], String) {
  let pictures = []
  if way is Drops {
    for _ in 0..<many {
      let kept = @land.put_blob(
        self.engine.env,
        self.engine.tables,
        by=None,
        media="image/png",
        b"\x01\x02",
      )
      pictures.push(@m.Blob::of(kept, self.cap))
    }
  }
  let at = self.filled(many, pictures~).0[0].id
  (self.watched.during(() => self.turns(by, at, way)), self.room(at))
}

///|
async fn Yard::turns(
  self : Yard,
  by : @m.Interaction[Turns, Unit, @m.System],
  room : String,
  way : Way,
) -> Unit {
  ignore(
    self.does(by, self.door.system("the yard"), [
      by.f.room.to(@m.Id::parse(room)),
      by.f.way.to(way),
    ]),
  )
}

///|
/// Another system tells so many words of the guest with this number.
async fn Yard::hears(
  self : Yard,
  nr : Int64,
  number : Int64,
  many : Int32,
) -> Unit {
  guard self.reports(nr, number, many) is Done(_) else {
    fail("it was not done")
  }
}

///|
async fn Yard::reports(
  self : Yard,
  nr : Int64,
  number : Int64,
  many : Int32,
  word~ : String = "word",
) -> @outside.Heard {
  @outside.receive(
    self.engine,
    Reported(
      interaction=says.name,
      by=self.door.system("another system").plan(self.cap),
      cells=says.payload(
        [
          says.f.nr.to(nr),
          says.f.number.to(number),
          says.f.words.to(
            Array::makei(many, i => @m.Personal::of("\{word} \{i + 1}")),
          ),
        ],
        self.cap,
      ),
    ),
  )
}

///|
/// How many reports say something else than one before them.
async fn Yard::left_over(self : Yard) -> Int32 {
  self.watched.under
  .query("SELECT \"id\" FROM \"_Received_\" WHERE \"conclusion\" = 'differs'", [])
  .length()
}

///|
/// So many reports are told once more and otherwise, which nobody has seen to when a timer goes off: each may
/// name the row it is of.
async fn Yard::lapses_after(self : Yard, many : Int32) -> (Array[Sent], String) {
  let before = self.left_over()
  let number = self.filled(1).1
  for i in 0..<many {
    let nr = number + i.to_int64()
    self.hears(nr, number, 1)
    ignore(self.reports(nr, number, 2))
  }
  let (sent, says) = self.lapses(1, due=(self.engine.env.clock)())
  (sent, "\{says}, \{self.left_over() - before} left over")
}

///|
/// The same thing is told once more, after so many tellings that all say something else of it.
async fn Yard::said_otherwise(
  self : Yard,
  many : Int32,
) -> (Array[Sent], String) {
  let before = self.left_over()
  let number = self.filled(1).1
  self.hears(number, number, 1)
  for i in 0..<many {
    ignore(self.reports(number, number, 1, word="other \{i}"))
  }
  let sent = self.watched.during(() => {
    ignore(self.reports(number, number, 1, word="last"))
  })
  (sent, "\{self.left_over() - before} differ")
}

///|
/// So many reports and so many requests were put down as something else than what is declared now, and all of
/// them are left to somebody, who asks which.
async fn Yard::left_to_somebody(
  self : Yard,
  many : Int32,
) -> (Array[Sent], String) {
  let run = async fn(sql : String) {
    ignore(self.watched.under.execute(sql, []))
  }
  let ask = () => {
    @outside.leftovers(
      self.engine,
      by=self.door.system("the yard").plan(self.cap),
    )
  }
  let before = ask().length()
  ignore(self.said_otherwise(many - 1))
  run(
    "UPDATE \"_Received_\" SET \"conclusion\" = 'refused', \"reason\" = 'told_otherwise', \"shape\" = REPLACE(\"shape\", '\"nr\"', '\"its_nr\"') WHERE \"conclusion\" = 'differs'",
  )
  ignore(self.goes_way(turns_at_once, Sends, many))
  run(
    "UPDATE \"_Request_\" SET \"shape\" = REPLACE(\"shape\", '\"tag\"', '\"its_tag\"')",
  )
  while self.worker.deliver_round(@run.Halt::new()).did > 0 {

  }
  let mut all = []
  let sent = self.watched.during(() => all = ask())
  let of = (why : String) => all.iter().filter(l => l.why == why).count()
  (
    sent,
    "\{all.length() - before} more, \{of("told_otherwise: its_nr, nr") + of("content_otherwise: its_tag, tag") - before} of them otherwise",
  )
}

///|
/// How much of what was told of guests is on record.
async fn Yard::on_record(self : Yard) -> Int32 {
  self.watched.under
  .query("SELECT \"id\" FROM \"_Personal_\" WHERE \"who\" = 'Guest'", [])
  .length()
}

///|
/// Another system tells so many words of somebody who is there.
async fn Yard::is_told(self : Yard, many : Int32) -> (Array[Sent], String) {
  let number = self.filled(1).1
  let before = self.on_record()
  let sent = self.watched.during(() => self.hears(number, number, many))
  (sent, "\{self.on_record() - before} on record")
}

///|
/// Somebody of whom so many words were told, each on its own, leaves.
async fn Yard::quits_after(self : Yard, many : Int32) -> (Array[Sent], String) {
  let (born, number) = self.filled(1)
  let before = self.on_record()
  for i in 0..<many {
    self.hears(number + i.to_int64(), number, 1)
  }
  let told = self.on_record() - before
  let sent = self.watched.during(() => {
    self.turns(turns_at_once, born[0].id, Erases)
  })
  (sent, "\{told} on record, \{self.on_record() - before} left")
}

///|
/// Seats are asked for at so many cards; `again`: once more, when all of them are there.
async fn Yard::seated(
  self : Yard,
  many : Int32,
  again~ : Bool,
) -> (Array[Sent], String) {
  let born = self.filled(many).0
  let cards = born
    .iter()
    .filter(r => r.entity == "Card")
    .map(r => (@m.Id::parse(r.id) : @m.Id[Card]))
    .collect()
  let ask = () => {
    ignore(
      self.does(seats, self.door.system("the yard"), [seats.f.cards.to(cards)]),
    )
  }
  if again {
    ask()
  }
  (self.watched.during(ask), self.room(born[0].id))
}

///|
/// Seats are asked for in so many lines, each with a check of its own.
async fn Yard::wished(self : Yard, many : Int32) -> (Array[Sent], String) {
  let born = self.filled(many).0
  let lines = born
    .iter()
    .filter(r => r.entity == "Card")
    .map(r => wish.of([wish.f.card.to(@m.Id::parse(r.id))]))
    .collect()
  let sent = self.watched.during(() => {
    ignore(
      self.does(wishes, self.door.system("the yard"), [wishes.f.lines.to(lines)]),
    )
  })
  (sent, self.room(born[0].id))
}

///|
/// The timers of so many cards go off.
async fn Yard::lapses(
  self : Yard,
  many : Int32,
  due~ : Int64 = 1_750_000_000_000L,
) -> (Array[Sent], String) {
  let born = self.filled(many, due~).0
  let halt = @run.Halt::new()
  let sent = self.watched.during(() => {
    while self.worker.due_round(halt).did > 0 {

    }
  })
  let done = self.watched.under.query(
    "SELECT c.\"id\" FROM \"Card\" c JOIN \"Item\" i ON i.\"card_id\" = c.\"id\" WHERE i.\"room_id\" = '\{born[0].id}' AND c.\"state\" = 'done'",
    [],
  )
  (sent, "\{done.length()} have lapsed")
}

///|
/// The yard in which the rooms are.
async fn Yard::of_ways(under : &@driver.DatabaseDriver) -> Yard {
  Yard::with_timers(under, 1)
}

///|
/// The same, with so many timers.
async fn Yard::with_timers(
  under : &@driver.DatabaseDriver,
  timers : Int32,
) -> Yard {
  let more = Array::makei(timers - 1, i => {
    @m.timer("CardIsLate\{i}", of=card, at=x => x.due, while_=x => {
      x[card.f.state].among([Ended])
    })
  })
  Yard::open(under, ways_with(more), [at_once(runner)], digest_keys={
    "told": b"0123456789abcdef0123456789abcdef",
  })
}
