///|
/// Something in the declarations that cannot stand.
#derive(Eq, Debug)
pub struct Finding {
  /// Which kind of mistake; the documents tell each by it.
  check : String
  at : String
  what : String
}

///|
/// All that was declared, looked up by name.
pub struct World {
  priv entities : Array[@plan.EntityPlan]
  priv by_name : Map[String, @plan.EntityPlan]
  priv interactions : Array[@plan.AskPlan]
  /// Every entity as somebody had it in hand, with what he used it for.
  priv in_hand : Array[(String, @plan.EntityPlan)]
  /// Every use of a kind of caller, the layers below and those `is_live` asks about included.
  priv used : Array[@plan.WhoPlan]
  /// The first use of each name.
  priv kinds : Array[@plan.WhoPlan]
  /// Every item of every payload, those in records included, with the interaction.
  priv items : Array[(String, @plan.PlacedPlan)]
  /// Every condition there is. Whatever is told of conditions goes through this, so that a new place to
  /// write one in is looked at by all of it.
  priv places : Array[Place]
}

///|
/// Where a condition stands: what it is told by, the entity of the row it is about, where there is
/// one, and who `me` is.
priv struct Place {
  at : String
  cond : @plan.Ast
  line : String
  me : @plan.WhoPlan
}

///|
fn World::new(modules : Array[@plan.ModulePlan]) -> World {
  let entities : Array[@plan.EntityPlan] = []
  let by_name : Map[String, @plan.EntityPlan] = Map([])
  let interactions : Array[@plan.AskPlan] = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e, _) => {
          entities.push(e)
          if !by_name.contains(e.name) {
            by_name[e.name] = e
          }
        }
        Interaction(i) => interactions.push(i)
      }
    }
  }
  let used = interactions.map(i => i.needed()).flatten()
  let kinds : Array[@plan.WhoPlan] = []
  for w in used {
    if !kinds.iter().any(k => k.name == w.name) {
      kinds.push(w)
    }
  }
  let items = interactions.map(i => i.placed().map(p => (i.name, p))).flatten()
  let places : Array[Place] = []
  for u in used {
    u
    .terms()
    .each(t => places.push({ at: u.name, cond: t.cond, line: "", me: u, }))
  }
  for i in interactions {
    for n in i.named() {
      for way in n.whose.ways() {
        places.push({
          at: "\{i.name}.\{n.at}",
          cond: way.1,
          line: n.whose.to,
          me: n.who,
        })
      }
    }
  }
  {
    entities,
    by_name,
    interactions,
    in_hand: modules.map(m => m.used).flatten(),
    used,
    kinds,
    items,
    places,
  }
}

///|
/// Every use of a condition with a name, those inside another one included.
fn World::conditions(self : World, visit : (@plan.HeldPlan) -> Unit) -> Unit {
  for p in self.places {
    p.cond.walk(x => if x is Held(h) { visit(h) })
  }
}

///|
/// One sentence an application can be refused with. `run` gives where it is so and the sentence.
pub struct Rule {
  id : String
  code : String
  priv run : (World) -> Array[(String, String)]
}

///|
/// Every check there is.
pub let rules : Array[Rule] = [..declared, ..calling, ..named]

///|
/// What is wrong, each thing told once. `without` leaves rules out by their id: a test does so to
/// see that every rule is needed.
pub fn findings(
  modules : Array[@plan.ModulePlan],
  without~ : Array[String] = [],
) -> Array[Finding] {
  let world = World::new(modules)
  let out : Array[Finding] = []
  for rule in rules {
    if without.contains(rule.id) {
      continue
    }
    for found in (rule.run)(world) {
      // A name may break the line where it is not checked yet.
      let finding : Finding = {
        check: rule.code,
        at: @text.one_line(found.0),
        what: @text.one_line(found.1),
      }
      if !out.contains(finding) {
        out.push(finding)
      }
    }
  }
  out
}
