// Queries, rows and callers made up at random, always the same for the same seed.

///|
priv struct Rnd {
  mut s : UInt64
}

///|
fn Rnd::next(self : Rnd, n : Int32) -> Int32 {
  self.s = self.s * 6364136223846793005UL + 1442695040888963407UL
  ((self.s >> 33) % n.to_int64().reinterpret_as_uint64()).to_int()
}

///|
fn Rnd::one(self : Rnd, percent : Int32) -> Bool {
  self.next(100) < percent
}

///|
fn[T] Rnd::pick(self : Rnd, xs : Array[T]) -> T {
  xs[self.next(xs.length())]
}

///|
/// One of its own: a declaration may be run through more than once.
fn Rnd::apart(self : Rnd) -> UInt64 {
  self.next(1000000).to_int64().reinterpret_as_uint64()
}

///|
pub(all) enum Life {
  On
  Off
}

///|
pub impl @m.Choice for Life with fn text(self) {
  match self {
    On => "on"
    Off => "off"
  }
}

///|
pub impl @m.State for Life with fn next(self) {
  match self {
    On => [Off]
    Off => []
  }
}

///|
pub struct User {
  name : @m.Field[User, String, @m.Mutable]
  life : @m.Field[User, Life, @m.Staged]
  vip : @m.Field[User, Bool, @m.Mutable]
  phone : @m.Field[User, @m.Personal[String], @m.Mutable]
  bio : @m.Field[User, @m.Personal[String], @m.Mutable]
}

///|
let user_name : @m.Name[User] = @m.name("User")

///|
let user_pen : @m.Pen[User] = @m.pen(user_name, c => {
  name: c.mutable("name", said()),
  life: c.state("life", all=[Life::On, Off], born=[On]),
  vip: c.mutable("vip", @m.bool),
  phone: c.held_by_itself(c.mutable("phone", @m.on_record(word()))),
  bio: c.held_by_itself(c.mutable("bio", @m.personal(word()))),
})

///|
let user : @m.Entity[User] = user_pen.entity()

///|
pub struct Team {
  life : @m.Field[Team, Life, @m.Staged]
  rank : @m.Field[Team, Int64, @m.Mutable]
}

///|
let team_pen : @m.Pen[Team] = @m.pen(@m.name("Team"), c => {
  life: c.state("life", all=[Life::On, Off], born=[On]),
  rank: c.mutable("rank", @m.int),
})

///|
let team : @m.Entity[Team] = team_pen.entity()

///|
pub struct Mate {
  team : @m.Field[Mate, @m.Id[Team], @m.Link]
  user : @m.Field[Mate, @m.Id[User], @m.Link]
  lead : @m.Field[Mate, Bool, @m.Mutable]
  life : @m.Field[Mate, Life, @m.Staged]
}

///|
let mate_pen : @m.Pen[Mate] = @m.pen(@m.name("Mate"), c => {
  team: c.refers("team", team.name),
  user: c.refers("user", user.name),
  lead: c.mutable("lead", @m.bool),
  life: c.state("life", all=[Life::On, Off], born=[On]),
})

///|
let mate : @m.Entity[Mate] = mate_pen.entity()

///|
pub struct Seat {
  mate : @m.Field[Seat, @m.Id[Mate], @m.Link]
  on : @m.Field[Seat, Bool, @m.Mutable]
}

///|
let seat_pen : @m.Pen[Seat] = @m.pen(@m.name("Seat"), c => {
  mate: c.refers("mate", mate.name),
  on: c.mutable("on", @m.bool),
})

///|
let seat : @m.Entity[Seat] = seat_pen.entity()

///|
pub struct Site {
  owner : @m.Field[Site, @m.Id[User], @m.Link]
  team : @m.Field[Site, @m.Id[Team]?, @m.Link]
  agent : @m.Field[Site, @m.Id[User]?, @m.Link]
  open : @m.Field[Site, Bool, @m.Mutable]
  title : @m.Field[Site, String, @m.Mutable]
  /// The last word somebody has left, which is of the owner; and there may be none.
  last : @m.Field[Site, @m.Personal[String]?, @m.Derived]
  /// Of the owner, whose phone it is; that looks go on record is only said there.
  call : @m.Field[Site, @m.Personal[String], @m.Derived]
}

///|
let site_pen : @m.Pen[Site] = @m.pen(@m.name("Site"), c => {
  owner: c.refers("owner", user.name),
  team: c.refers_opt("team", team.name),
  agent: c.refers_opt("agent", user.name),
  open: c.mutable("open", @m.bool),
  title: c.mutable("title", said()),
  last: c.derived("last", @m.opt(@m.on_record(word()))),
  call: c.derived("call", @m.personal(word())),
})

///|
let site : @m.Entity[Site] = site_pen.entity()

///|
/// `host` and `host_id` differ only in what comes after. `area` is a column of the place, and `agent`
/// is personal data of whom the place may have.
pub struct Ware {
  mate : @m.Field[Ware, @m.Id[Mate]?, @m.Link]
  place : @m.Field[Ware, @m.Id[Site], @m.Link]
  area : @m.Field[Ware, String, @m.Derived]
  agent : @m.Field[Ware, @m.Personal[String]?, @m.Derived]
  host : @m.Field[Ware, @m.Id[User], @m.Link]
  host2 : @m.Field[Ware, @m.Id[User], @m.Link]
  price : @m.Field[Ware, Int64, @m.Mutable]
  fee : @m.Field[Ware, @m.Decimal, @m.Mutable]
  tax : @m.Field[Ware, @m.Decimal, @m.Mutable]
  payout : @m.Field[Ware, Int64, @m.Mutable]
  note : @m.Field[Ware, String?, @m.Mutable]
  at : @m.Field[Ware, @m.Time, @m.Mutable]
  flag : @m.Field[Ware, Bool, @m.Mutable]
  helper : @m.Field[Ware, @m.Points[User]?, @m.Mutable]
  life : @m.Field[Ware, Life, @m.Staged]
  code : @m.Field[Ware, @m.Personal[@m.Secret[Int64]], @m.Mutable]
  contact : @m.Field[Ware, @m.Personal[String], @m.Mutable]
  memo : @m.Field[Ware, @m.Personal[String?], @m.Mutable]
}

///|
let ware_pen : @m.Pen[Ware] = @m.pen(@m.name("Ware"), c => {
  let host = c.refers("host", user.name)
  let host2 = c.refers("host_id", user.name)
  {
    mate: c.refers_opt("mate", mate.name),
    place: c.refers("place", site.name),
    area: c.derived("area", said()),
    agent: c.derived("agent", @m.opt(@m.on_record(word()))),
    host,
    host2,
    price: c.mutable("price", @m.int),
    fee: c.mutable("fee", @m.decimal(12, 2)),
    tax: c.mutable("tax", @m.decimal(12, 4)),
    payout: c.mutable("payout", @m.int),
    note: c.mutable("note", @m.opt(said())),
    at: c.mutable("at", @m.time),
    flag: c.mutable("flag", @m.bool),
    helper: c.mutable(
      "helper",
      @m.opt(@m.points_to(user.name, why="somebody else at any time")),
    ),
    life: c.state("life", all=[Life::On, Off], born=[On]),
    code: c.held_by(c.mutable("code", @m.personal(@m.secret(@m.int))), host),
    contact: c.shared_with(
      c.held_by(c.mutable("contact", @m.on_record(word())), host),
      host2,
    ),
    memo: c.held_by(c.mutable("memo", @m.personal(@m.opt(word()))), host),
  }
})

///|
let ware : @m.Entity[Ware] = ware_pen.entity()

///|
pub struct Tag {
  item : @m.Field[Tag, @m.Id[Ware], @m.Link]
  label : @m.Field[Tag, String, @m.Mutable]
  weight : @m.Field[Tag, Int64, @m.Mutable]
  inner : @m.Field[Tag, Bool, @m.Mutable]
}

///|
let tag_pen : @m.Pen[Tag] = @m.pen(@m.name("Tag"), c => {
  item: c.refers("item", ware.name),
  label: c.mutable("label", said()),
  weight: c.mutable("weight", @m.int),
  inner: c.mutable("inner", @m.bool),
})

///|
let tag : @m.Entity[Tag] = tag_pen.entity()

///|
pub struct Block {
  by : @m.Field[Block, @m.Id[User], @m.Link]
  of : @m.Field[Block, @m.Id[User], @m.Link]
}

///|
let block_pen : @m.Pen[Block] = @m.pen(@m.name("Block"), c => {
  by: c.refers("by", user.name),
  of: c.refers("of", user.name),
})

///|
let block : @m.Entity[Block] = block_pen.entity()

///|
fn no(code : String) -> @m.Refusal {
  @m.refusal(code)
}

///|
let left_team : @m.Refusal = no("left_team")

///|
let is_off : @m.Refusal = no("off")

///|
let second : @m.Claim[Bool] = @m.claim("second", @m.bool)

///|
let link : @m.Claim[String] = @m.claim("link", said())

///|
let one_user : @m.Who[User] = @m.callers("one_user", of=user, live=me => {
  [(me[user.f.life].among([On]), is_off)]
})

///|
let teammate : @m.Who[Mate] = @m.acting(
  "teammate",
  of=mate,
  through=mate.f.user,
  as_=one_user,
  live=me => {
    [
      (me[mate.f.life].among([On]), left_team),
      (me[mate.f.team.then(team.f.life)].among([On]), no("team_off")),
    ]
  },
)

///|
let seated : @m.Who[Seat] = @m.acting(
  "seated",
  of=seat,
  through=seat.f.mate,
  as_=teammate,
  live=me => [(me[seat.f.on], no("no_seat"))],
)

///|
/// Below, whoever is off is let through.
let old_mate : @m.Who[Mate] = @m.acting(
  "old_mate",
  of=mate,
  through=mate.f.user,
  as_=one_user.even_if_not_live([is_off], why="he may look back"),
  live=me => [(me[mate.f.life].among([On]), left_team)],
)

///|
/// Below, only some.
let vip_mate : @m.Who[Mate] = @m.acting(
  "vip_mate",
  of=mate,
  through=mate.f.user,
  as_=vips,
  live=me => [(me[mate.f.life].among([On]), left_team)],
)

///|
let vips : @m.Who[User] = one_user.only(
  "vips",
  me => me[user.f.vip],
  or_refuse=no("vip_only"),
)

///|
let cheap : @m.Condition[Ware] = @m.condition("cheap", of=ware, r => {
  r[ware.f.price].at_most(@m.lit(2)) & r[ware.f.life].among([On])
})

///|
let teamed : @m.Condition[Site] = @m.condition("teamed", of=site, p => {
  p[site.f.team.maybe_then(team.f.life)].known(
    x => x.among([On]),
    if_none=false,
  )
})

///|
let titled : @m.Condition[Site] = @m.condition("titled", of=site, p => {
  p[site.f.title].contains(@m.lit("b"))
})

///|
let place_open : @m.Grant[Site] = @m.grant(
  "place_open",
  of=site,
  to=@m.anyone,
  allows=(p, _) => p[site.f.open] & p.holds(teamed).negate(),
  shows=p => [p.title.see()],
)

///|
let place_own : @m.Grant[Site] = @m.grant(
  "place_own",
  of=site,
  to=vips,
  allows=(p, me) => p[site.f.owner].equals(me.id()),
  shows=p => [p.title.see()],
)

///|
let place_team : @m.Grant[Site] = @m.grant(
  "place_team",
  of=site,
  to=teammate,
  allows=(p, me) => {
    p[site.f.team].known(t => t.equals(me[mate.f.team]), if_none=false)
  },
  shows=p => [p.title.see()],
)

///|
/// The columns by the names the shows have, and the way to each.
fn columns() -> Map[String, @m.See[Ware]] {
  let f = ware.f
  let agent = f.place.then(site.f.agent)
  {
    "price": f.price.see(),
    "at": f.at.see(),
    "fee": f.fee.see(),
    "tax": f.tax.see(),
    "area": f.area.see(),
    "agent": f.agent.see(),
    "last": f.place.then(site.f.last).see(),
    "call": f.place.then(site.f.call).see(),
    "payout": f.payout.see(),
    "note": f.note.see(),
    "flag": f.flag.see(),
    "life": f.life.see(),
    "helper": f.helper.see(),
    "host": f.host.see(),
    "place": f.place.see(),
    "code": f.code.see(),
    "contact": f.contact.see(),
    "memo": f.memo.see(),
    "title": f.place.then(site.f.title).see(),
    "name1": f.host.then(user.f.name).see(),
    "name2": f.host2.then(user.f.name).see(),
    "phone1": f.host.then(user.f.phone).see(),
    "phone2": f.host2.then(user.f.phone).see(),
    "phone3": agent.maybe_then(user.f.phone).see(),
    "bio1": f.host.then(user.f.bio).see(),
    "bio3": agent.maybe_then(user.f.bio).see(),
    "bio4": f.helper.maybe_now_then(user.f.bio).see(),
    "live1": f.host.then(user.f.life).see(),
    "mate": f.mate.see(),
    "mate_life": f.mate.maybe_then(mate.f.life).see(),
    "mate_team": f.mate.maybe_then(mate.f.team).maybe_then(team.f.life).see(),
    "mate_user": f.mate.maybe_then(mate.f.user).maybe_then(user.f.life).see(),
    "mate_vip": f.mate.maybe_then(mate.f.user).maybe_then(user.f.vip).see(),
  }
}

///|
fn[U] Policies::add(
  self : Policies,
  name : String,
  to : @m.Who[U],
  shows : Array[String],
  allows : (@m.Line[Ware, @m.Reader], @m.Me[@m.Reader, U]) -> @m.Expr[
    Ware,
    @m.Reader,
    Bool,
  ],
) -> Unit {
  let grant = @m.grant(name, of=ware, to~, allows~, shows=_ => {
    let all = columns()
    ["price", "at", ..shows].map(c => all[c])
  })
  self.0.push((grant, shows))
}

///|
priv struct Policies(Array[(@m.Grant[Ware], Array[String])])

///|
/// Twenty policies: open, his own, of the row above, of fewer, with one let through, by a reference
/// that changes, one and two layers up, by what the credentials say, with blocks, asking whether
/// somebody else counts, for the system. Each with the names of what it shows, but for `price` and
/// `at`, which all of them do.
let grants : Array[(@m.Grant[Ware], Array[String])] = {
  let f = ware.f
  let out = Policies([])
  out.add(
    "pub",
    @m.anyone,
    [
      "area", "bio4", "bio3", "bio1", "title", "flag", "place", "live1", "mate",
      "mate_life", "mate_team", "mate_user", "mate_vip", "host", "phone3", "fee",
      "agent", "last", "call",
    ],
    (r, _) => {
      r[f.place.then(site.f.open)] &
      r[f.place.then(site.f.team).maybe_then(team.f.life)].known(
        x => x.among([On]),
        if_none=true,
      )
    },
  )
  out.add(
    "host",
    one_user,
    [
      "bio4", "phone3", "bio3", "bio1", "memo", "note", "life", "code", "contact",
      "phone1", "phone2", "place", "live1", "mate", "mate_life", "mate_team", "mate_user",
      "mate_vip", "host", "fee", "tax", "agent",
    ],
    (r, me) => r[f.host].equals(me.id()),
  )
  out.add(
    "host2",
    one_user,
    [
      "phone3", "bio3", "bio1", "memo", "payout", "code", "contact", "name1", "name2",
      "live1", "mate", "mate_life", "mate_team", "mate_user", "mate_vip", "tax",
    ],
    (r, me) => r[f.host2].equals(me.id()),
  )
  out.add(
    "owner",
    one_user,
    [
      "area", "bio4", "phone3", "bio3", "bio1", "memo", "payout", "contact", "code",
      "title", "place", "live1", "mate", "mate_life", "mate_team", "mate_user", "mate_vip",
      "host", "fee", "tax", "last", "call",
    ],
    (r, me) => r[f.place.then(site.f.owner)].equals(me.id()),
  )
  out.add(
    "vip",
    vips,
    [
      "bio4", "phone3", "bio3", "bio1", "payout", "note", "place", "live1", "mate",
      "mate_life", "mate_team", "mate_user", "mate_vip", "host", "fee", "agent",
      "last", "call",
    ],
    (_, _) => @m.lit(true),
  )
  out.add(
    "left",
    one_user.even_if_not_live([is_off], why="he may see his own"),
    ["code", "contact"],
    (r, me) => r[f.host].equals(me.id()),
  )
  out.add("helper", one_user, ["note", "payout", "helper"], (r, me) => {
    r[f.helper].known(h => h.points_at(me.id()), if_none=false)
  })
  out.add(
    "team",
    teammate,
    ["memo", "payout", "life", "contact", "tax", "agent", "last"],
    (r, me) => {
      r[f.place.then(site.f.team)].known(
        t => t.equals(me[mate.f.team]),
        if_none=false,
      )
    },
  )
  out.add(
    "lead",
    teammate
    .even_if_not_live([left_team], why="there is something to hand over")
    .only("leads", me => me[mate.f.lead], or_refuse=no("lead_only")),
    [
      "bio4", "memo", "note", "code", "life", "place", "live1", "mate", "mate_life",
      "mate_team", "mate_user", "mate_vip", "fee", "tax",
    ],
    (r, me) => {
      r[f.place.then(site.f.team)].known(
        t => t.equals(me[mate.f.team]),
        if_none=false,
      ) |
      r[f.host].equals(me[mate.f.user])
    },
  )
  out.add("old", old_mate, ["code", "contact", "flag"], (r, me) => {
    r[f.host].equals(me[mate.f.user])
  })
  out.add("seat", seated, ["flag", "contact", "code"], (r, me) => {
    r[f.place.then(site.f.team)].known(
      t => t.equals(me[seat.f.mate.then(mate.f.team)]),
      if_none=false,
    ) |
    r[f.host].equals(me[seat.f.mate.then(mate.f.user)])
  })
  out.add("by_link", @m.anyone, ["note"], (r, me) => {
    me
    .claim(link)
    .known(t => r[f.note].known(n => n.equals(t), if_none=false), if_none=false)
  })
  out.add(
    "unblocked",
    one_user,
    [
      "flag", "live1", "mate", "mate_life", "mate_team", "mate_user", "mate_vip",
      "host",
    ],
    (r, me) => {
      r
      .has(block, b => {
        (b[block.f.by].equals(r[f.host]) & b[block.f.of].equals(me.id())) |
        (b[block.f.of].equals(r[f.host]) & b[block.f.by].equals(me.id()))
      })
      .negate() &
      r[f.life].among([On])
    },
  )
  out.add(
    "second",
    one_user.only(
      "passed_second",
      me => me.claim(second).known(x => x, if_none=false),
      or_refuse=no("second_factor"),
    ),
    ["payout", "flag"],
    (r, _) => r[f.price].less(@m.lit(2)),
  )
  out.add("host_live", one_user, ["flag", "life"], (r, _) => {
    one_user.is_live(r[f.host]) & r[f.flag]
  })
  out.add("same_team", one_user, ["note"], (r, me) => {
    r.has(mate, a => {
      a[mate.f.user].equals(r[f.host]) &
      a[mate.f.team.then(team.f.rank)].at_least(@m.lit(1)) &
      r.has(mate, b => {
        b[mate.f.user].equals(me.id()) & b[mate.f.team].equals(a[mate.f.team])
      })
    })
  })
  out.add("via_place", @m.anyone, ["area", "title", "place", "live1"], (r, _) => {
    r.visible_at(f.place, [place_open, place_team])
  })
  out.add("via_place2", one_user, ["life", "tax"], (r, me) => {
    r.holds(cheap) &
    (r.visible_at(f.place, [place_own, place_team]) | r[f.host].equals(me.id()))
  })
  out.add("via_place3", one_user, ["area", "title", "bio3", "life"], (r, _) => {
    r.holds(cheap) & r.visible_at(f.place, [place_own, place_team])
  })
  out.add(
    "robot",
    @m.system,
    [
      "memo", "payout", "contact", "place", "live1", "mate", "mate_life", "mate_team",
      "mate_user", "mate_vip", "host", "fee", "tax",
    ],
    (r, _) => r[f.at].at_most(r.now()),
  )
  out.0
}

///|
let tag_pub : @m.Grant[Tag] = @m.grant(
  "tag_pub",
  of=tag,
  to=@m.anyone,
  allows=(t, _) => t[tag.f.inner].negate(),
  shows=t => [t.item.see(), t.label.see(), t.weight.see()],
)

///|
let tag_own : @m.Grant[Tag] = @m.grant(
  "tag_own",
  of=tag,
  to=one_user,
  allows=(t, me) => t[tag.f.item.then(ware.f.host)].equals(me.id()),
  shows=t => [t.item.see(), t.label.see(), t.weight.see(), t.inner.see()],
)

///|
let tag_team : @m.Grant[Tag] = @m.grant(
  "tag_team",
  of=tag,
  to=teammate,
  allows=(t, me) => {
    t[tag.f.item.then(ware.f.place).then(site.f.team)].known(
      x => x.equals(me[mate.f.team]),
      if_none=false,
    )
  },
  shows=t => [t.item.see(), t.label.see(), t.weight.see()],
)

///|
let tag_robot : @m.Grant[Tag] = @m.grant(
  "tag_robot",
  of=tag,
  to=@m.system,
  allows=(_, _) => @m.lit(true),
  shows=t => [t.item.see(), t.label.see(), t.weight.see()],
)

///|
/// A tag goes by the policies of its item, one of which goes by those of the place: two steps.
let tag_via : @m.Grant[Tag] = @m.grant(
  "tag_via",
  of=tag,
  to=one_user,
  allows=(t, _) => {
    t.has_visible([grants[1].0, grants[16].0], i => i.id().equals(t[tag.f.item]))
  },
  shows=t => [t.item.see(), t.label.see(), t.weight.see()],
)

///|
/// For whoever has the label already.
let tag_by_label : @m.Grant[Tag] = @m.grant(
  "tag_by_label",
  of=tag,
  to=@m.anyone,
  allows=(_, _) => @m.lit(true),
  shows=t => [t.item.see(), t.label.see()],
  only_by=t => [t.label.see()],
)

///|
/// Only there to leave rows out.
let tag_shut : @m.Grant[Tag] = @m.grant(
  "tag_shut",
  of=tag,
  to=@m.anyone,
  allows=(t, _) => t[tag.f.inner],
  shows=_ => [],
).only_to_exclude()

///|
/// What a made-up query is given. What it shows is not told here, for it is made up too.
pub struct Made {
  most : @m.Field[Made, Int64?, @m.Given]
  words : @m.Field[Made, String?, @m.Given]
  flagged : @m.Field[Made, Bool?, @m.Given]
  ids : @m.Field[Made, Array[@m.Id[Ware]], @m.Given]
  when : @m.Field[Made, @m.Time, @m.Given]
  fee : @m.Field[Made, @m.Decimal?, @m.Given]
  by : @m.Field[Made, Life, @m.Given]
}

///|
type L = @m.Line[Ware, Made]

///|
type A = @m.QueryArgs[Ware, Made]

///|
type B = @m.Expr[Ware, Made, Bool]

///|
/// The columns a query may ask because all of its policies show them, and those that some do. `leak`:
/// whether this query is to let out this thing it may not, which is written down where it says so. Every
/// query does it once at most, and most of them never. `use_`: `ok`, or it leaks.
priv struct May {
  ok : (String) -> Bool
  any : (String) -> Bool
  leak : (String) -> Bool
  use_ : (String) -> Bool
}

///|
fn some_tags(z : Rnd) -> Array[@m.Grant[Tag]] {
  z.pick([
    [tag_pub],
    [tag_own],
    [tag_team],
    [tag_pub, tag_own],
    [tag_robot],
    [tag_via],
    [tag_via, tag_pub],
    [tag_team, tag_own, tag_pub],
  ])
}

///|
fn some_places(z : Rnd) -> Array[@m.Grant[Site]] {
  z.pick([
    [place_open],
    [place_own],
    [place_open, place_team],
    [place_own, place_team, place_open],
  ])
}

///|
/// One condition.
fn atom(z : Rnd, r : L, g : A, q : Made, may : May) -> B {
  let f = ware.f
  let { ok, any, leak, use_, } = may
  let n = z.next(3).to_int64()
  let under = some_tags(z)
  let (none, gone) = (z.one(50), z.one(50))
  for _ in 0..<30 {
    match z.next(60) {
      0 => return r[f.price].at_least(@m.lit(n))
      1 => return r[f.at].at_most(r.now())
      2 => return g.if_given(q.most, v => r[f.price].at_most(v))
      3 =>
        if use_("note") {
          return r[f.note].known(x => x.contains(@m.lit("xY")), if_none=none)
        }
      4 =>
        if ok("note") {
          return g.if_given(q.words, v => r[f.note].or(@m.lit("b")).contains(v))
        }
      5 => if use_("note") { return r[f.note].is_none() }
      6 => if use_("payout") { return r[f.payout].more(@m.lit(n)) }
      7 => if use_("flag") { return r[f.flag] }
      8 =>
        if ok("flag") {
          return g.if_given(q.flagged, v => r[f.flag].equals(v))
        }
      9 => if use_("life") { return r[f.life].among([On]) }
      10 => return r.id().in_list(g[q.ids])
      11 => return r[f.at].less(g[q.when])
      12 | 13 =>
        return r.has_visible(under, t => {
          t[tag.f.item].equals(r.id()) & t[tag.f.label].equals(@m.lit("p"))
        })
      14 | 15 =>
        return r
          .count_visible(under, t => t[tag.f.item].equals(r.id()))
          .more(@m.lit(n))
      16 =>
        if any("payout") && !ok("payout") {
          return r.visible_or(f.payout, hidden=@m.lit(1)).at_least(@m.lit(n))
        }
      17 =>
        if any("flag") && !ok("flag") {
          return r.visible_or(f.flag, hidden=@m.lit(none))
        }
      18 =>
        if any("life") && !ok("life") {
          return r.visible_or(f.life, hidden=@m.named(Off)).among([Off])
        }
      19 =>
        if use_("title") {
          return r[f.place.then(site.f.title)].contains(@m.lit("b"))
        }
      20 =>
        if ok("name1") && use_("name2") {
          return r[f.host.then(user.f.name)].equals(
            r[f.host2.then(user.f.name)],
          )
        }
      21 => return (r[f.price] + r[f.price] - @m.lit(1)).equals(@m.lit(n))
      22 =>
        return g.if_given(q.most, v => {
          r[f.price].equals(v) |
          g.if_given(q.words, _ => r[f.price].equals(@m.lit(n)))
        })
      23 | 24 =>
        if use_("memo") {
          return r[f.memo].unless_erased(
            x => x.known(v => v.contains(@m.lit("x")), if_none=none),
            if_erased=gone,
          )
        }
      25 =>
        if use_("bio1") {
          return r[f.host.then(user.f.bio)].unless_erased(
            x => x.equals(@m.lit("bio-bob")).negate(),
            if_erased=gone,
          )
        }
      26 | 27 =>
        if use_("bio3") {
          return r[f.place.then(site.f.agent).maybe_then(user.f.bio)].known(
            p => p.unless_erased(x => x.contains(@m.lit("n")), if_erased=gone),
            if_none=none,
          )
        }
      28 | 29 =>
        if use_("bio4") {
          return r[f.helper.maybe_now_then(user.f.bio)].known(
            p => p.unless_erased(x => x.contains(@m.lit("n")), if_erased=gone),
            if_none=none,
          )
        }
      30 => return ratio(z, r).at_least(@m.lit(n - 1L))
      52 | 53 | 54 | 55 => {
        // Three things that are not the same: there is none, there was one, and there is.
        let (name, x) = if z.one(50) {
          ("agent", r[f.agent])
        } else {
          ("last", r[f.place.then(site.f.last)])
        }
        if use_(name) {
          return if z.one(30) {
            x.is_none()
          } else {
            x.known(
              p => p.unless_erased(x => x.contains(@m.lit("n")), if_erased=gone),
              if_none=none,
            )
          }
        }
      }
      56 | 57 =>
        if ok("mate_life") &&
          ok("mate_team") &&
          ok("mate_user") &&
          ok("mate_vip") &&
          use_("mate") {
          let who = z.pick([teammate, old_mate, vip_mate])
          return r[f.mate].known(m => who.is_live(m), if_none=none)
        }
      58 =>
        if ok("mate_life") && ok("mate_team") && ok("mate") && use_("mate_user") {
          return r[f.mate].known(
            m => r.has_visible(under, _ => teammate.is_live(m)),
            if_none=none,
          )
        }
      31 => if use_("life") { return r.holds(cheap) }
      32 => if use_("area") { return r[f.area].contains(@m.lit("A")) }
      34 => if use_("title") { return r.holds_at(f.place, titled) }
      35 | 36 =>
        if ok("fee") && use_("tax") {
          return z.pick([
            r[f.fee].equals(r[f.tax]),
            r[f.fee].less(r[f.tax]),
            (r[f.fee] + r[f.tax]).at_most(@m.lit(@m.units(30L, scale=1))),
          ])
        }
      37 | 38 =>
        if ok("fee") {
          return g.if_given(q.fee, v => r[f.fee].at_least(v))
        }
      39 =>
        // Left out by those who see it, refused to the others.
        if any("tax") {
          return g.if_given(q.fee, v => r[f.tax].at_most(v))
        }
      40 | 41 =>
        if ok("host") && use_("live1") {
          return one_user.is_live(r[f.host])
        }
      43 | 44 =>
        if use_("place") {
          return r.visible_at(f.place, some_places(z))
        }
      47 | 48 =>
        if ok("memo") {
          return r[f.memo].unless_erased(
            x => {
              g.if_given(q.words, v => x.known(t => t.contains(v), if_none=none))
            },
            if_erased=gone,
          )
        }
      49 =>
        if any("memo") {
          return g.if_given(q.words, v => {
            r[f.memo].unless_erased(
              x => x.known(t => t.contains(v), if_none=none),
              if_erased=gone,
            )
          })
        }
      50 =>
        if use_("memo") {
          return r[f.memo].unless_erased(
            x => {
              x.known(
                t => g.if_given(q.words, v => t.contains(v)),
                if_none=none,
              )
            },
            if_erased=gone,
          )
        }
      51 =>
        return r.has_visible([tag_via], t => {
          t[tag.f.item].equals(r.id()) &
          g.if_given(q.most, v => t[tag.f.weight].at_most(v))
        })
      46 =>
        if ok("host") && use_("live1") {
          return r
            .count_visible(under, t => {
              t[tag.f.item].equals(r.id()) & one_user.is_live(r[f.host])
            })
            .more(@m.lit(n))
        }
      // What not all of these policies show of a tag.
      42 =>
        if under.iter().all(p => p.plan(cap).name == "tag_own") || leak("inner") {
          return r.has_visible(under, t => {
            t[tag.f.item].equals(r.id()) & t[tag.f.inner]
          })
        }
      45 =>
        if leak("only_by") {
          return r.has_visible([tag_by_label], t => t[tag.f.item].equals(r.id()))
        }
      59 =>
        if leak("only_to_exclude") {
          return r
            .count_visible([tag_shut], t => t[tag.f.item].equals(r.id()))
            .more(@m.lit(n))
        }
      _ => if use_("helper") { return r[f.helper].is_none().negate() }
    }
  }
  r[f.price].at_least(@m.lit(n))
}

///|
/// Both parts are above, below and at zero.
fn ratio(z : Rnd, r : L) -> @m.Expr[Ware, Made, Int64] {
  let f = ware.f
  let top = r[f.price] + r[f.price] + r[f.price] - @m.lit(4)
  let n = z.pick([
    r[f.price] - @m.lit(2),
    r[f.price],
    r.count_visible([tag_pub, tag_own], t => t[tag.f.item].equals(r.id())),
  ])
  top.over(
    n,
    round=z.pick([@m.Round::Down, Up, HalfEven]),
    if_zero=z.pick([@m.lit(0), r[f.price]]),
  )
}

///|
fn tree(z : Rnd, deep : Int32, leaf : () -> B) -> B {
  if deep == 0 || z.one(35) {
    return leaf()
  }
  match z.next(4) {
    0 => tree(z, deep - 1, leaf) | tree(z, deep - 1, leaf)
    1 => tree(z, deep - 1, leaf).negate()
    _ => tree(z, deep - 1, leaf) & tree(z, deep - 1, leaf)
  }
}

///|
fn[T : @m.Same] by(
  down : Bool,
  x : @m.Expr[Ware, Made, T],
) -> @m.Sort[Ware, Made] {
  if down {
    x.desc()
  } else {
    x.asc()
  }
}

///|
fn sorts(z : Rnd, r : L, may : May) -> Array[@m.Sort[Ware, Made]] {
  let f = ware.f
  let { use_: ok, any, .. } = may
  let way = [z.one(50), z.one(50)]
  let out = []
  for _ in 0..<z.next(4) {
    let down = z.pick(way)
    let of_tag = (t : @m.Other[Ware, Made, Tag]) => t[tag.f.item].equals(r.id())
    out.push(
      if z.one(20) && ok("title") {
        by(down, r[f.place.then(site.f.title)])
      } else if z.one(20) && ok("area") {
        by(down, r[f.area])
      } else if z.one(25) && ok("bio1") {
        by(down, r[f.host.then(user.f.bio)].or_erased(@m.lit("bio-c")))
      } else if z.one(25) && ok("memo") {
        by(down, r[f.memo].unless_erased(x => x.is_none(), if_erased=z.one(50)))
      } else if z.one(15) && ok("note") {
        by(down, r[f.note].or(@m.lit("m")))
      } else if z.one(12) && (may.ok)("host") && ok("live1") {
        by(down, one_user.is_live(r[f.host]))
      } else if z.one(20) && ok("fee") {
        by(down, r[f.fee])
      } else if z.one(15) {
        by(down, r.has_visible([tag_team, tag_pub], of_tag))
      } else {
        match z.next(6) {
          0 => by(down, r[f.at])
          1 => by(down, r[f.price] + r[f.price])
          2 => by(down, ratio(z, r))
          3 => by(down, r.count_visible([tag_pub, tag_own], of_tag))
          4 if ok("payout") => by(down, r[f.payout])
          4 if any("payout") =>
            by(down, r.visible_or(f.payout, hidden=@m.lit(-1)))
          _ => by(down, r[f.price])
        }
      },
    )
  }
  out
}

///|
/// How many chances to let something out are passed over, and what was let out in the end.
priv struct Leaks {
  mut chances : Int32
  mut what : String?
}

///|
fn may_of(at : Array[Int32], leaks : Leaks?) -> May {
  let ok = c => at.iter().all(k => grants[k].1.contains(c))
  let leak = what => {
    if leaks is Some(leaks) && leaks.what is None {
      leaks.chances -= 1
      if leaks.chances < 0 {
        leaks.what = Some(what)
        return true
      }
    }
    false
  }
  {
    ok,
    any: c => at.iter().any(k => grants[k].1.contains(c)),
    leak,
    use_: c => ok(c) || leak(c),
  }
}

///|
/// A query, and with `until` the wait on it. `one`: of one row, and nothing in it that is not waited
/// for. `leaks`: it may let out something, and what that was is written there.
fn made(z : Rnd, name : String, one~ : Bool, leaks? : Leaks) -> @plan.QueryPlan {
  let n = z.pick([1, 1, 2, 2, 3, 3, 4])
  let at : Array[Int32] = []
  while at.length() < n {
    let k = z.next(grants.length())
    if !at.contains(k) {
      at.push(k)
    }
  }
  let may = may_of(at, leaks)
  let choosing = z.one(20)
  let (s1, s2, s3) = (z.apart(), z.apart(), z.apart())
  let at_most = if one { 1 } else { z.next(5) + 1 }
  let whole = !one && z.one(10)
  let visible_by = if z.one(40) {
    Some([grants[z.next(grants.length())].0, grants[at[0]].0])
  } else {
    None
  }
  let plan = @m.query(
    name,
    of=ware,
    under=at.map(k => grants[k].0),
    at_most~,
    w => {
      most: w.arg("most", @m.opt(@m.int)),
      words: w.arg("words", @m.opt(word())),
      flagged: w.arg("flagged", @m.opt(@m.bool)),
      ids: w.arg_ids("ids", ware.name, visible_by?),
      when: w.arg("when", @m.time),
      fee: w.arg("fee", @m.opt(@m.decimal(12, 1))),
      by: w.arg("by", @m.one_of([Life::On, Off])),
    },
    where_=(r, g, q) => {
      let y : Rnd = { s: s2, }
      tree(y, 3, () => atom(y, r, g, q, may))
    },
    order=(r, g, q) => {
      let y : Rnd = { s: s3, }
      if choosing {
        g.choose(q.by, all=[Life::On, Off], s => {
          match s {
            // Of these he is asked when he has chosen.
            On => sorts(y, r, { ..may, use_: may.ok, })
            Off => sorts(y, r, { ..may, use_: may.ok, })
          }
        })
      } else {
        @m.sorted(sorts(y, r, may))
      }
    },
  ).plan(cap)
  let y : Rnd = { s: s1, }
  let shows : Array[@plan.ShowPlan] = [
    { name: "id", what: Id, },
    { name: "version", what: Version(None), },
  ]
  let paths = @m.grant(
      "all",
      of=ware,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=_ => columns().values().collect(),
    ).plan(cap).shows
  let mut nth = 0
  for c in columns().keys() {
    let path = paths[nth].path
    nth += 1
    if c is ("host" | "place") && (may.use_)(c) {
      shows.push({ name: "\{c}_version", what: Version(Some(path)), })
    }
    let every = c is ("price" | "at")
    let secret = path.ty.secret()
    if one && (secret || path.ty.on_record() || c == "call") {
      continue
    }
    if !every && !secret && !(may.ok)(c) && y.one(10) && (may.leak)(c) {
      shows.push({ name: c, what: Column(path, if_visible=false), })
      continue
    }
    if (every || (may.any)(c)) && y.one(if every { 90 } else { 60 }) {
      shows.push({
        name: c,
        what: Column(path, if_visible=secret || !(every || (may.ok)(c))),
      })
    }
  }
  // Told is a column worked out; there is no word for it yet, so it is taken from an order.
  if y.one(40) {
    let s = y.apart()
    let by = @m.query(
      "told",
      of=ware,
      under=[],
      at_most=1,
      w => {
        most: w.arg("most", @m.opt(@m.int)),
        words: w.arg("words", @m.opt(word())),
        flagged: w.arg("flagged", @m.opt(@m.bool)),
        ids: w.arg_ids("ids", ware.name),
        when: w.arg("when", @m.time),
        fee: w.arg("fee", @m.opt(@m.decimal(12, 1))),
        by: w.arg("by", @m.one_of([Life::On, Off])),
      },
      order=(r, _, _) => {
        @m.sorted([
          ratio({ s, }, r).asc(),
          r
          .count_visible(some_tags({ s, }), t => t[tag.f.item].equals(r.id()))
          .asc(),
          r
          .has_visible(some_tags({ s, }), t => t[tag.f.item].equals(r.id()))
          .asc(),
        ])
      },
    ).plan(cap)
    guard by.order is Sorted([ratio, tags, any]) else { abort("not sorted") }
    shows.push({ name: "ratio", what: Told(ratio.by, Int), })
    shows.push({ name: "tags", what: Told(tags.by, Int), })
    shows.push({ name: "tagged", what: Told(any.by, Bool), })
  }
  { ..plan, shows, on_record: whole, }
}

///|
/// A column that is one of the row above.
fn[E] looks_up(
  of : @m.Entity[E],
  column : String,
  see : @m.See[E],
) -> @plan.DerivedPlan {
  let path = @m.grant(
      "above",
      of~,
      to=@m.anyone,
      allows=(_, _) => @m.lit(true),
      shows=_ => [see],
    ).plan(cap).shows[0].path
  {
    entity: path.from,
    column,
    formula: Lookup(path),
    source: path.from,
    by: Refers(path.hops[0].via),
    where_: Lit(Bool(true)),
  }
}

///|
let users : Array[String] = ["ann", "bob", "cy", "di"]

///|
/// The rows of a world, some of them erased and some about to be.
fn world_of(z : Rnd, program : @plan.Program) -> World {
  let rows : Map[String, Map[String, @plan.Cells]] = Map([])
  for e in program.entities {
    rows[e.name] = Map([])
  }
  let life = (on : Int32) => {
    @plan.Value::Text(if z.one(on) { "on" } else { "off" })
  }
  let int = (n : Int32) => @plan.Value::Int(n.to_int64())
  let maybe = (none : Int32, v : () -> String) => {
    if z.one(none) {
      @plan.Value::Null
    } else {
      Text(v())
    }
  }
  for x in users {
    rows["User"][x] = {
      "name": Text(z.pick(["n", "nn", "M"])),
      "life": life(70),
      "vip": Bool(z.one(50)),
      "phone": Text("tel-" + x),
      "bio": Text("bio-" + x),
    }
  }
  for x in ["t1", "t2"] {
    rows["Team"][x] = { "life": life(75), "rank": int(z.next(3)) }
  }
  for k in 0..<5 {
    rows["Mate"]["m\{k}"] = {
      "team": Text(z.pick(["t1", "t2"])),
      "user": Text(users[k % 4]),
      "lead": Bool(z.one(50)),
      "life": life(75),
    }
  }
  for k in 0..<4 {
    rows["Seat"]["s\{k}"] = {
      "mate": Text("m\{if z.one(75) { k } else { z.next(5) }}"),
      "on": Bool(z.one(75)),
    }
  }
  for x in ["p1", "p2", "p3"] {
    rows["Site"][x] = {
      "owner": Text(z.pick(users)),
      "team": maybe(30, () => z.pick(["t1", "t2"])),
      "agent": maybe(40, () => z.pick(users)),
      "open": Bool(z.one(65)),
      "title": Text(z.pick(["a", "B", "ab", "b", "é", "Z"])),
      "last": maybe(40, () => z.pick(["n", "last", "No"])),
    }
  }
  for k in 0..<z.next(13) {
    let id = "i\{k}"
    rows["Ware"][id] = {
      "mate": maybe(30, () => "m\{z.next(5)}"),
      "place": Text(z.pick(["p1", "p2", "p3"])),
      "host": Text(z.pick(users)),
      "host_id": Text(z.pick(users)),
      "price": int(z.next(4)),
      "fee": int(z.pick([0, 50, 100, 150])),
      "tax": int(z.pick([0, 5000, 10000, 15000, 150])),
      "payout": int(z.next(4)),
      "note": maybe(20, () => z.pick(["b", "aa", "xy", "Xyz", "O'k"])),
      "at": int(z.next(5)),
      "flag": Bool(z.one(50)),
      "helper": maybe(40, () => z.pick(users)),
      "life": life(70),
      "code": int(100 + k),
      "contact": Text("c-" + id),
      "memo": maybe(40, () => z.pick(["ax", "b", "X"])),
    }
    for j in 0..<z.next(4) {
      rows["Tag"]["\{id}t\{j}"] = {
        "item": Text(id),
        "label": Text(z.pick(["p", "q"])),
        "weight": int(z.next(4)),
        "inner": Bool(z.one(40)),
      }
    }
  }
  for k in 0..<z.next(5) {
    rows["Block"]["b\{k}"] = {
      "by": Text(z.pick(users)),
      "of": Text(z.pick(users)),
    }
  }
  let world : World = { program, rows, erasing: [], now: z.next(5).to_int64(), }
  if z.one(60) {
    for _ in 0..<(z.next(2) + 1) {
      let who = z.pick(users)
      // Half of the time it has not come to an end: what stood there still does.
      if z.one(50) {
        world.erasing.push({ kind: "User", id: who, })
      } else {
        world.erase(who)
      }
    }
  }
  world
}

///|
fn World::erase(self : World, who : String) -> Unit {
  for e in self.program.entities {
    for id, row in self.rows[e.name] {
      for c in e.columns {
        let his = c.owners
          .iter()
          .any(o => {
            !o.shared &&
            (try! self.walk({ entity: e.name, id: Some(id), }, o.path)) ==
            Text(who)
          })
        // There is no erasing what never was.
        let nothing = c.ty is Opt(_) && row.get(c.name) is (None | Some(Null))
        if c.ty.personal() && his && !nothing {
          row[c.name] = Gone
        }
      }
    }
  }
}

///|
/// Not signed in, with a link, the system, himself, one layer up, two layers up; with ids that are
/// his, are somebody else's, or are nobody's. Most of the time it is somebody a policy of the query
/// is for.
fn somebody_calls(z : Rnd, under : Array[@plan.PolicyPlan]) -> @plan.ByPlan {
  let claims : Array[@m.Claimed] = []
  if z.one(50) {
    claims.push(try! second.claimed(z.one(70)))
  }
  if z.one(40) {
    claims.push(try! link.claimed(z.pick(["b", "xy"])))
  }
  let way = if z.one(60) {
    match z.pick(under).who {
      { kind: Anyone, .. } => z.next(2)
      { kind: System, .. } => 2
      { name: "teammate", .. } => 6
      { name: "old_mate", .. } => 8
      { name: "seated", .. } => 10
      _ => 3
    }
  } else {
    z.next(11)
  }
  let own = z.one(80)
  let at_seat = z.next(4)
  let nth = if way > 9 && own { at_seat } else { z.next(6) }
  let me = if z.one(5) {
    "nobody"
  } else if way >= 6 && way != 9 && own {
    users[nth % 4]
  } else {
    z.pick(users)
  }
  let until = @m.at_ms(1000L)
  let by = door.signed_in(one_user, @m.Id::parse(me), until~, claims~)
  let m : @m.Id[Mate] = @m.Id::parse("m\{nth}")
  match way {
    0 => @m.not_signed_in.plan(cap)
    1 => door.visitor(until~, claims~).plan(cap)
    2 => door.system("job").plan(cap)
    3 | 4 | 5 => by.plan(cap)
    6 | 7 => by.acting(teammate, m).plan(cap)
    8 => by.acting(old_mate, m).plan(cap)
    9 => by.widen().plan(cap)
    _ =>
      by
      .acting(teammate, m)
      .acting(seated, @m.Id::parse("s\{at_seat}"))
      .plan(cap)
  }
}

///|
fn some_arguments(z : Rnd) -> @plan.Cells {
  let maybe = (v : () -> @plan.Value) => {
    if z.one(50) {
      @plan.Value::Null
    } else {
      v()
    }
  }
  {
    "most": maybe(() => Int(z.next(3).to_int64())),
    "words": maybe(() => Text(z.pick(["X", "a", "b", "'"]))),
    "flagged": maybe(() => Bool(z.one(50))),
    "ids": Many(Array::makei(z.next(9), _ => Text("i\{z.next(13)}"))),
    "when": Int(z.next(5).to_int64()),
    "fee": maybe(() => Int(z.next(20).to_int64())),
    "by": Text(z.pick(["on", "off"])),
  }
}
