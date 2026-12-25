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
  priv interactions : Array[@plan.InteractionPlan]
  /// Every use of a kind of caller, the layers below and those `is_live` asks about included.
  priv used : Array[@plan.WhoPlan]
  /// The first use of each name.
  priv kinds : Array[@plan.WhoPlan]
}

///|
fn World::new(modules : Array[@plan.ModulePlan]) -> World {
  let entities : Array[@plan.EntityPlan] = []
  let by_name : Map[String, @plan.EntityPlan] = Map([])
  let interactions : Array[@plan.InteractionPlan] = []
  for m in modules {
    for p in m.parts {
      match p {
        Entity(e) => {
          entities.push(e)
          if !by_name.contains(e.name) {
            by_name[e.name] = e
          }
        }
        Interaction(i) => interactions.push(i)
      }
    }
  }
  let used = interactions.map(i => i.who.needed()).flatten()
  let kinds : Array[@plan.WhoPlan] = []
  for w in used {
    if !kinds.iter().any(k => k.name == w.name) {
      kinds.push(w)
    }
  }
  { entities, by_name, interactions, used, kinds, }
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
pub let rules : Array[Rule] = [..declared, ..calling]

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
