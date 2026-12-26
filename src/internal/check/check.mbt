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
  /// The entities the record of every dispatch goes into.
  priv audits : Array[String]
  /// The same all in one, as whoever runs it would have it, only that nothing of it is made sure of yet.
  priv program : @plan.Program
  priv caused : Array[Caused]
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
        // These are asked of `program`.
        Process(_)
        | Timer(_)
        | Setting(_)
        | Unfinished(_)
        | Query(_)
        | Wait(_)
        | Contact(_) => ()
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
  let program = declared_in(modules)
  {
    entities,
    by_name,
    interactions,
    in_hand: modules.map(m => m.used).flatten(),
    used,
    kinds,
    items,
    places,
    audits: modules.map(m => m.audits).flatten(),
    program,
    caused: caused(program),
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
/// The checks of what is said of entities, of callers and of what an interaction takes.
pub let said_rules : Array[Rule] = [..declared, ..calling, ..named, two_records]

///|
/// The checks of what is done: by rules, processes and timers, and to whom; and of what queries let out.
pub let done_rules : Array[Rule] = [..silent, ..shown]

///|
/// Every check there is.
pub let rules : Array[Rule] = [..said_rules, ..done_rules]

///|
/// Each would take the place of the other, and what one of them records would be lost.
let two_records : Rule = {
  id: "C29.two_records",
  code: "C29",
  run: w => {
    let seen : Array[String] = []
    let twice : Array[(String, String)] = []
    for name in w.audits {
      if seen.contains(name) {
        twice.push(
          (name, "two functions make the record of every dispatch in it"),
        )
      }
      seen.push(name)
    }
    twice
  },
}

///|
/// What is wrong, each thing once however many checks tell of it.
pub fn findings(modules : Array[@plan.ModulePlan]) -> Array[Finding] {
  let out : Array[Finding] = []
  for one in found_by_rule(modules) {
    for finding in one.1 {
      if !out.contains(finding) {
        out.push(finding)
      }
    }
  }
  out
}

///|
/// The ids of the checks without which something would not be told: a test sees by it that each of
/// them is needed.
pub fn only_told_by_one(modules : Array[@plan.ModulePlan]) -> Array[String] {
  let all = found_by_rule(modules)
  let out = []
  for i, one in all {
    let others = all.mapi((j, x) => if i == j { [] } else { x.1 }).flatten()
    if one.1.iter().any(f => !others.contains(f)) {
      out.push(one.0)
    }
  }
  out
}

///|
/// What each check tells, by its id, and what was wrong already where it was declared, by the id of its
/// kind. The latter goes by no list: whatever was written down is told.
fn found_by_rule(
  modules : Array[@plan.ModulePlan],
) -> Array[(String, Array[Finding])] {
  let world = World::new(modules)
  // A name may break the line where it is not checked yet.
  let finding = (check : String, at : String, what : String) => Finding::{
    check,
    at: @text.one_line(at),
    what: @text.one_line(what),
  }
  let out = rules.map(rule => {
    (rule.id, (rule.run)(world).map(f => finding(rule.code, f.0, f.1)))
  })
  let mistakes : Map[String, Array[Finding]] = Map([])
  for m in world.mistakes(modules) {
    let told = finding(m.kind.code(), m.at, m.what)
    match mistakes.get(m.kind.id()) {
      Some(all) => all.push(told)
      None => mistakes[m.kind.id()] = [told]
    }
  }
  [..out, ..mistakes.to_array()]
}

///|
/// All that was wrong already where it was declared: what the modules bring with them, and the records a
/// claim is of, for a claim is part of no module.
fn World::mistakes(
  self : World,
  modules : Array[@plan.ModulePlan],
) -> Array[@plan.Mistake] {
  let out = modules.map(m => m.mistakes()).flatten()
  let claims = self.claims()
  let see = (x : @plan.Ast) => {
    x.walk(part => {
      if part is Claim(name, ty) && !claims.contains((name, ty)) {
        claims.push((name, ty))
      }
    })
  }
  for policy in self.program.policies {
    see(policy.where_)
    for who in policy.who.needed() {
      who.terms().each(t => see(t.cond))
    }
  }
  self.program.expressions(see)
  for c in claims {
    c.1.mistakes("claim \{c.0}", out)
  }
  out
}
