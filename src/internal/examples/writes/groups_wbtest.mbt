// Columns that are declared together and copied together, a reference to one of several kinds of row,
// and somebody who has left how to reach him without an account.

///|
struct Address {
  city : @m.Field[Address, String, @m.Fixed]
  line : @m.Field[Address, @m.Personal[String], @m.Fixed]
  bell : @m.Field[Address, @m.Personal[String?], @m.Fixed]
  code : @m.Field[Address, @m.Secret[String]?, @m.Fixed]
  floor : @m.Field[Address, Int64, @m.Fixed]
}

///|
let bad_address : @m.Refusal = @m.refusal("bad_address")

///|
let parcel_gone : @m.Refusal = @m.refusal("parcel_gone")

///|
let address : @m.Group[Address] = @m.group(
  "Address",
  c => {
    city: c.col("city", public_(@m.text(least=1, most=80))),
    line: c.col("line", @m.personal(@m.text(least=1, most=200))),
    bell: c.col("bell", @m.personal(@m.opt(@m.text(least=1, most=20)))),
    code: c.col("code", public_(@m.opt(@m.secret(@m.text(least=1, most=20))))),
    floor: c.col("floor", @m.int),
  },
  checks=a => {
    [@m.check(h => h[a.floor].at_least(@m.lit(-5)), or_refuse=bad_address)]
  },
)

///|
struct Parcel {
  buyer : @m.Field[Parcel, @m.Id[User], @m.Stamped]
  to : @m.Placed[Parcel, Address, @m.Mutable]
}

///|
let parcel_pen : @m.Pen[Parcel] = @m.pen(@m.name("Parcel"), c => {
  let buyer = c.caller("buyer", user.name)
  { buyer, to: c.mutable_group("to", address).held_by(buyer), }
})

///|
let parcel : @m.Entity[Parcel] = parcel_pen.entity()

///|
struct Redirect {
  parcel : @m.Field[Redirect, @m.Id[Parcel], @m.Link]
  by : @m.Field[Redirect, @m.Id[User], @m.Stamped]
  before : @m.Placed[Redirect, Address, @m.Fixed]
  to : @m.Placed[Redirect, Address, @m.Fixed]
}

///|
let redirect_pen : @m.Pen[Redirect] = @m.pen(@m.name("Redirect"), c => {
  let by = c.caller("by", user.name)
  {
    parcel: c.refers("parcel_id", parcel.name),
    by,
    before: c.group("before", address).held_by(by),
    to: c.group("to", address).held_by(by),
  }
})

///|
let redirect : @m.Entity[Redirect] = redirect_pen.entity()

///|
struct SendParcel {
  to : @m.Placed[SendParcel, Address, @m.Told]
  parcels : @m.Appends[SendParcel, Parcel]
}

///|
let send_parcel : @m.Interaction[SendParcel, Unit, User] = @m.interaction(
  "SendParcel",
  who=me,
  outcome=@m.done(),
  i => { to: i.group("to", address), parcels: i.appends(parcel), },
  decide=(_, a, i) => {
    [parcel_pen.row(i.parcels, parcel.f.to.from(a.whole(i.to)))]
  },
)

///|
struct SendElsewhere {
  parcel : @m.Field[SendElsewhere, @m.Id[Parcel], @m.Told]
  to : @m.Placed[SendElsewhere, Address, @m.Told]
}

///|
let send_elsewhere : @m.Interaction[SendElsewhere, Unit, User] = @m.interaction(
  "SendElsewhere",
  who=me,
  outcome=@m.done(),
  i => {
    parcel: i.arg_id(
      "parcel",
      parcel.name,
      @m.mine((p, me) => p[parcel.f.buyer].equals(me.id())),
    ),
    to: i.group("to", address),
  },
)

///|
fn send_elsewhere_rules(
  i : SendElsewhere,
  _ : @m.Me[SendElsewhere, User],
) -> Array[@m.Step[SendElsewhere]] {
  [
    @m.at(parcel, e => @m.by_id(e[i.parcel], missing=@m.refuse(parcel_gone)), (
      p,
      e,
    ) => {
      @m.always(
        parcel_pen.apply(
          p.takes(parcel.f.to, e.whole(i.to), except=[
            @m.left_out(address.f.code, why="the old one still opens it"),
          ]),
          more=[
            redirect_pen.born(after => {
              [
                redirect.f.parcel.from(p.id()),
                ..redirect.f.before.from(p.whole(parcel.f.to)),
                ..redirect.f.to.from(after.whole(parcel.f.to)),
              ]
            }),
          ],
        ),
      )
    }),
  ]
}

///|
struct Visitor {
  phone : @m.Field[Visitor, @m.Personal[String], @m.Fixed]
}

///|
let visitor_pen : @m.Pen[Visitor] = @m.pen(@m.name("Visitor"), c => {
  phone: c.held_by_itself(
    c.col("phone", @m.personal(@m.text(least=1, most=200))),
  ),
})

///|
let visitor : @m.Entity[Visitor] = visitor_pen.entity()

///|
enum Claimed {
  Mine
  TakenBack
}

///|
impl @m.Choice for Claimed with fn text(self) {
  match self {
    Mine => "mine"
    TakenBack => "taken_back"
  }
}

///|
impl @m.State for Claimed with fn next(self) {
  match self {
    Mine => [TakenBack]
    TakenBack => []
  }
}

///|
struct WasMe {
  left : @m.Field[WasMe, @m.Id[Visitor], @m.Link]
  user : @m.Field[WasMe, @m.Id[User], @m.Stamped]
  state : @m.Field[WasMe, Claimed, @m.Staged]
}

///|
let was_me_pen : @m.Pen[WasMe] = @m.pen(
  @m.name("WasMe"),
  c => {
    left: c.refers("visitor_id", visitor.name),
    user: c.caller("user_id", user.name),
    state: c.state("state", all=[Mine, TakenBack], born=[Mine]),
  },
  keys=w => {
    [
      @m.key(
        [w.left.col()],
        while_=w.state.in_([Mine]),
        or_refuse=already_known,
      ),
    ]
  },
)

///|
let was_me : @m.Entity[WasMe] = was_me_pen.entity()

///|
let already_known : @m.Refusal = @m.refusal("already_known")

///|
let by_phone : @m.Contact[Visitor] = @m.contact(
  visitor,
  same_as=was_me,
  left=w => w.left,
  account=w => w.user,
  while_=w => w.state.in_([Mine]),
)

///|
/// About a parcel, or about somebody who has asked after one.
struct Note {
  by : @m.Field[Note, @m.Id[User], @m.Stamped]
  about : @m.OneOf[Note]
  parcel : @m.Field[Note, @m.Id[Parcel]?, @m.Picked]
  visitor : @m.Field[Note, @m.Id[Visitor]?, @m.Picked]
}

///|
let noted_already : @m.Refusal = @m.refusal("noted_already")

///|
let note_pen : @m.Pen[Note] = @m.pen(
  @m.name("Note"),
  c => {
    let about = c.points_to_one()
    {
      by: c.caller("by", user.name),
      about,
      parcel: about.refers("parcel_id", parcel.name),
      visitor: about.refers("visitor_id", visitor.name, on_remove=RemoveToo),
    }
  },
  keys=n => n.about.keys(per=[n.by.col()], or_refuse=noted_already),
)

///|
let note : @m.Entity[Note] = note_pen.entity()

///|
struct Ask {
  visitor : @m.Field[Ask, @m.Id[Visitor], @m.Told]
  parcel : @m.Field[Ask, @m.Id[Parcel], @m.Told]
  notes : @m.Appends[Ask, Note]
}

///|
/// Two notes: the decision hands over the one about the visitor, a rule makes the one about the parcel.
let ask : @m.Interaction[Ask, Unit, User] = @m.interaction(
  "Ask",
  who=me,
  outcome=@m.done(),
  i => {
    visitor: i.arg_id("visitor", visitor.name, @m.anyones()),
    parcel: i.arg_id("parcel", parcel.name, @m.anyones()),
    notes: i.appends(note),
  },
  decide=(_, a, i) => {
    [note_pen.row(i.notes, note.f.about.to(note.f.visitor, a[i.visitor]))]
  },
)

///|
fn ask_rules(i : Ask, _ : @m.Me[Ask, User]) -> Array[@m.Step[Ask]] {
  [
    @m.at(parcel, e => @m.by_id(e[i.parcel], missing=@m.refuse(parcel_gone)), (
      p,
      _,
    ) => {
      @m.always(note_pen.births(_ => note.f.about.from(note.f.parcel, p.id())))
    }),
  ]
}

///|
let parcels : @m.Module = @m.module_(
  "parcels",
  [
    user.part(),
    parcel.part(),
    redirect.part(),
    visitor.part(),
    was_me.part(),
    by_phone.part(),
    note.part(),
    send_parcel.part(),
    send_elsewhere.part(),
    ask.part(),
  ],
  wires=w => {
    w.when_asked(ask, ask_rules)
    w.when_asked(send_elsewhere, send_elsewhere_rules)
  },
)

///|
test "nothing is wrong with what is declared together" {
  @debug.assert_eq(@app.check_all([parcels]), [])
}

///|
/// The column, its type, how it gets its value, whose it is, and the group it came with.
fn columns_of(name : String) -> String {
  let program = @check.program(plans([parcels]))
  guard program.entities.iter().find_first(e => e.name == name) is Some(e) else {
    "no such entity"
  }
  e.columns
  .map(c => {
    let held = c.owners.map(o => "\{o.path.text()} of \{o.path.from}")
    let ty = @debug.to_string(c.ty)
    let how = @debug.to_string(c.how)
    "\{c.name}: \{ty}, \{how}, held by [\{held.join(", ")}], \{@debug.to_string(c.group)}"
  })
  .join("\n")
}

///|
test "a group is so many columns, each with its marks" {
  inspect(
    columns_of("Parcel"),
    content=(
      #|buyer: Id("User"), Caller("User"), held by [], None
      #|to_city: NotPersonal(
      #|  Text(1, 80),
      #|  "the form says to write nothing about people",
      #|), Mutable, held by [], Some(("to", "Address"))
      #|to_line: Personal(Text(1, 200), on_record=false), Mutable, held by [buyer of Parcel], Some(("to", "Address"))
      #|to_bell: Personal(Opt(Text(1, 20)), on_record=false), Mutable, held by [buyer of Parcel], Some(("to", "Address"))
      #|to_code: NotPersonal(
      #|  Opt(Secret(Text(1, 20))),
      #|  "the form says to write nothing about people",
      #|), Mutable, held by [], Some(("to", "Address"))
      #|to_floor: Int, Mutable, held by [], Some(("to", "Address"))
    ),
  )
  inspect(
    columns_of("Redirect"),
    content=(
      #|by: Id("User"), Caller("User"), held by [], None
      #|parcel_id: Id("Parcel"), Link, held by [], None
      #|before_city: NotPersonal(
      #|  Text(1, 80),
      #|  "the form says to write nothing about people",
      #|), Fixed, held by [], Some(("before", "Address"))
      #|before_line: Personal(Text(1, 200), on_record=false), Fixed, held by [by of Redirect], Some(("before", "Address"))
      #|before_bell: Personal(Opt(Text(1, 20)), on_record=false), Fixed, held by [by of Redirect], Some(("before", "Address"))
      #|before_code: NotPersonal(
      #|  Opt(Secret(Text(1, 20))),
      #|  "the form says to write nothing about people",
      #|), Fixed, held by [], Some(("before", "Address"))
      #|before_floor: Int, Fixed, held by [], Some(("before", "Address"))
      #|to_city: NotPersonal(
      #|  Text(1, 80),
      #|  "the form says to write nothing about people",
      #|), Fixed, held by [], Some(("to", "Address"))
      #|to_line: Personal(Text(1, 200), on_record=false), Fixed, held by [by of Redirect], Some(("to", "Address"))
      #|to_bell: Personal(Opt(Text(1, 20)), on_record=false), Fixed, held by [by of Redirect], Some(("to", "Address"))
      #|to_code: NotPersonal(
      #|  Opt(Secret(Text(1, 20))),
      #|  "the form says to write nothing about people",
      #|), Fixed, held by [], Some(("to", "Address"))
      #|to_floor: Int, Fixed, held by [], Some(("to", "Address"))
    ),
  )
}

///|
test "the checks of a group hold where it is placed" {
  let program = @check.program(plans([parcels]))
  let said = []
  let look = (at : String, checks : Array[@plan.CheckPlan]) => {
    for c in checks {
      c.cond.walk(x => {
        if x is Cell(row, path) {
          said.push(
            "\{at}: \{@debug.to_string(row)} \{path.from}.\{path.text()} or \{c.or_refuse.code}",
          )
        }
      })
    }
  }
  program.limits.each(l => look(l.entity, l.checks))
  program.asks.each(a => look(a.name, a.checks))
  inspect(
    said.join("\n"),
    content=(
      #|Parcel: Host Parcel.to_floor or bad_address
      #|Redirect: Host Redirect.before_floor or bad_address
      #|Redirect: Host Redirect.to_floor or bad_address
      #|SendParcel: Host SendParcel.to_floor or bad_address
      #|SendElsewhere: Host SendElsewhere.to_floor or bad_address
    ),
  )
}

///|
test "a whole group is written column by column" {
  let program = @check.program(plans([parcels]))
  let said = []
  let cell = (c : @plan.CellPlan) => {
    let from = match c.value {
      Cell(row, path) => "\{@debug.to_string(row)} \{path.from}.\{path.text()}"
      other => @debug.to_string(other)
    }
    "  \{c.column} = \{from}"
  }
  program.steps(s => {
    for arm in s.arms {
      guard arm.then is Apply(effects) else { continue }
      for e in effects {
        match e {
          Set(c) => said.push("\{s.name} set\{cell(c)}")
          Born(entity~, cells) => {
            said.push("\{s.name} born \{entity}")
            cells.each(c => said.push(cell(c)))
          }
          _ => said.push("something else")
        }
      }
    }
  })
  inspect(
    said.join("\n"),
    content=(
      #|SendElsewhere#1 set  to_city = Event SendElsewhere.to_city
      #|SendElsewhere#1 set  to_line = Event SendElsewhere.to_line
      #|SendElsewhere#1 set  to_bell = Event SendElsewhere.to_bell
      #|SendElsewhere#1 set  to_floor = Event SendElsewhere.to_floor
      #|SendElsewhere#1 born Redirect
      #|  parcel_id = IdOf(Host)
      #|  before_city = Host Parcel.to_city
      #|  before_line = Host Parcel.to_line
      #|  before_bell = Host Parcel.to_bell
      #|  before_code = Host Parcel.to_code
      #|  before_floor = Host Parcel.to_floor
      #|  to_city = After Parcel.to_city
      #|  to_line = After Parcel.to_line
      #|  to_bell = After Parcel.to_bell
      #|  to_code = After Parcel.to_code
      #|  to_floor = After Parcel.to_floor
      #|Ask#1 born Note
      #|  parcel_id = IdOf(Host)
      #|  visitor_id = Lit(NoValue)
    ),
  )
}

///|
test "one of several references, and somebody without an account" {
  let program = @check.program(plans([parcels]))
  guard program.limits.iter().find_first(l => l.entity == "Note") is Some(l) else {
    fail("no such entity")
  }
  @debug.debug_inspect(
    (l.one_of, l.keys.map(k => k.columns), l.on_remove),
    content=(
      #|(
      #|  [{ columns: ["parcel_id", "visitor_id"], may_be_none: false }],
      #|  [["by", "parcel_id"], ["by", "visitor_id"]],
      #|  { "visitor_id": RemoveToo },
      #|)
    ),
  )
  @debug.debug_inspect(
    program.contacts,
    content=(
      #|[
      #|  {
      #|    entity: "Visitor",
      #|    same_as: "WasMe",
      #|    contact: "visitor_id",
      #|    account: "user_id",
      #|    while_: Some(("state", ["mine"])),
      #|    on_behalf: None,
      #|    never: None,
      #|  },
      #|]
    ),
  )
}

///|
/// What a decision hands over, or why it did not.
async fn handed_over(name : String, payload : @plan.Cells) -> String {
  let codes = parcels.codes(@kernel.Cap::mint())
  guard codes.get(Decide(name)) is Some(Decide(run)) else { fail("no code") }
  let r = rows()
  let given = run(r, payload) catch {
    @code.Misused(why) => return "misused: \{why}"
    e => raise e
  }
  "\{@debug.to_string(given)}\n\{r.asked.join("\n")}"
}

///|
async test "a decision copies a whole group out of the payload" {
  inspect(
    handed_over("SendParcel", {
      "to_city": Text("Rome"),
      "to_line": Text("Via Appia 1"),
      "to_bell": Null,
      "to_code": Text("1234"),
      "to_floor": Int(2),
    }),
    content=(
      #|[
      #|  Append(
      #|    entity="Parcel",
      #|    id=None,
      #|    {
      #|      "to_city": Text("Rome"),
      #|      "to_line": Text("Via Appia 1"),
      #|      "to_bell": Null,
      #|      "to_code": Text("1234"),
      #|      "to_floor": Int(2),
      #|    },
      #|  ),
      #|]
      #|took to_city
      #|took to_line
      #|took to_bell
      #|took to_code
      #|took to_floor
    ),
  )
}

///|
async test "a decision points at one kind and leaves the others empty" {
  inspect(
    handed_over("Ask", { "visitor": Text("v1"), "parcel": Text("p1") }),
    content=(
      #|[
      #|  Append(
      #|    entity="Note",
      #|    id=None,
      #|    { "visitor_id": Text("v1"), "parcel_id": Null },
      #|  ),
      #|]
      #|took visitor
    ),
  )
}
