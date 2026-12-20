///|
priv enum ColType {
  TInt
  TText
  TBool
}

///|
/// Who is allowed to set a column.
/// - `ByDecision`: supplied once by the opaque decision when it appends the row; immutable after.
/// - `ByRule`: only white-box rules declared on entities may write it.
#derive(Eq)
priv enum Owner {
  ByDecision
  ByRule
}

///|
priv struct Col {
  name : String
  ty : ColType
  nullable : Bool
  owner : Owner
  /// Value materialised at birth for rule-owned columns.
  initial : @driver.SqlValue
}

///|
fn col_decided(name : String, ty : ColType, nullable~ : Bool = false) -> Col {
  { name, ty, nullable, owner: ByDecision, initial: @driver.SqlValue::Null, }
}

///|
fn col_ruled(
  name : String,
  ty : ColType,
  initial : @driver.SqlValue,
  nullable~ : Bool = false,
) -> Col {
  { name, ty, nullable, owner: ByRule, initial, }
}

///|
/// State graph declared on the entity. The state column is rule-owned; a decision may only pick
/// one of `birth_states` when it appends the row.
priv struct StateGraph {
  column : String
  states : Array[String]
  birth_states : Array[String]
}

///|
/// A rule-owned flag declared to gate every rule on this entity that is triggered by one of
/// `triggers`: each such rule must re-assert the flag in a guard (checked by `Model::compile`).
priv struct Gate {
  column : String
  triggers : Array[String]
}

///|
priv struct EntityDecl {
  name : String
  table : String
  cols : Array[Col]
  /// Natural key (identity). Appending a row whose key already exists is a replay, not a fact.
  unique_key : Array[String]
  state_graph : StateGraph?
  gates : Array[Gate]
  /// Foreign keys `(column, referenced entity)`.
  references : Array[(String, String)]
  indexes : Array[Array[String]]
}

///|
fn EntityDecl::new(
  name : String,
  table : String,
  cols : Array[Col],
  unique_key~ : Array[String] = [],
  state_graph~ : StateGraph? = None,
  gates~ : Array[Gate] = [],
  references~ : Array[(String, String)] = [],
  indexes~ : Array[Array[String]] = [],
) -> EntityDecl {
  { name, table, cols, unique_key, state_graph, gates, references, indexes, }
}

///|
fn EntityDecl::col(self : EntityDecl, name : String) -> Col? {
  for cdecl in self.cols {
    if cdecl.name == name {
      return Some(cdecl)
    }
  }
  None
}

///|
/// Which host rows a rule applies to.
priv enum Target {
  /// One host row whose id is carried by the trigger row. With `birth=true` the host row is
  /// created with its declared initial values when absent (birth-or-transition by key).
  ById(event_col~ : String, birth~ : Bool)
  /// Every host row with `host.<host_fk> = event.<event_key>` that satisfies `where_`.
  /// `anchor` names the entity whose row (id = `event.<event_key>`) serialises the set.
  SetWhere(
    host_fk~ : String,
    event_key~ : String,
    where_~ : @core.ScalarExpr,
    anchor~ : String,
  )
}

///|
/// A guard that aborts the whole interaction with a declared business code when it is false.
/// There is no silent skip.
priv struct Guard {
  cond : @core.ScalarExpr
  code : String
}

///|
/// White-box birth of a row from closed expressions over host, host_after and event.
priv struct Birth {
  entity : String
  id : @core.ScalarExpr
  values : Array[(String, @core.ScalarExpr)]
}

///|
/// White-box lifecycle rule, declared on the host entity it mutates.
priv struct Rule {
  name : String
  host : String
  trigger : String
  when_ : @core.ScalarExpr?
  target : Target
  missing_code : String
  guards : Array[Guard]
  patch : Array[(String, @core.ScalarExpr)]
  write_back : Array[(String, @core.ScalarExpr)]
  births : Array[Birth]
}

///|
fn Rule::new(
  name : String,
  host~ : String,
  trigger~ : String,
  target~ : Target,
  when_~ : @core.ScalarExpr? = None,
  missing_code~ : String = "",
  guards~ : Array[Guard] = [],
  patch~ : Array[(String, @core.ScalarExpr)] = [],
  write_back~ : Array[(String, @core.ScalarExpr)] = [],
  births~ : Array[Birth] = [],
) -> Rule {
  {
    name,
    host,
    trigger,
    when_,
    target,
    missing_code,
    guards,
    patch,
    write_back,
    births,
  }
}

///|
/// Declared read of the opaque decision.
priv enum GuardRead {
  /// Guarding read of specific columns of one row. The framework re-asserts it before the
  /// interaction's writes are applied (re-run of the decision when stale).
  Fenced(entity~ : String, columns~ : Array[String])
  /// Declared as not influencing what the interaction writes. Not verifiable by the compiler.
  Advisory(entity~ : String)
}

///|
priv struct InteractionDecl {
  name : String
  /// Entities the decision may append rows to. Its complete write footprint.
  appends : Array[String]
  guard_reads : Array[GuardRead]
  /// Typed business outcomes the decision may return. All of them commit.
  outcomes : Array[String]
  /// Business abort codes the decision itself may raise.
  decision_aborts : Array[String]
  /// Business abort codes raised by rules reachable from `appends`.
  rule_aborts : Array[String]
}

///|
priv struct Model {
  entities : Array[EntityDecl]
  rules : Array[Rule]
  interactions : Array[InteractionDecl]
}

///|
fn Model::entity(self : Model, name : String) -> EntityDecl? {
  for e in self.entities {
    if e.name == name {
      return Some(e)
    }
  }
  None
}

///|
fn Model::interaction(self : Model, name : String) -> InteractionDecl? {
  for i in self.interactions {
    if i.name == name {
      return Some(i)
    }
  }
  None
}

///|
fn refs_of(e : @core.ScalarExpr) -> Array[String] {
  let out : Array[String] = []
  expr_refs(e, out)
  out
}

///|
fn guards_mention(rule : Rule, reference : String) -> Bool {
  for g in rule.guards {
    if refs_of(g.cond).contains(reference) {
      return true
    }
  }
  false
}

///|
/// `true` when a row born with these values provably does not satisfy `when_`: the condition
/// requires `event.<col> = <literal>` (possibly inside a conjunction) and the birth assigns a
/// different literal to that column.
fn birth_cannot_fire(
  when_ : @core.ScalarExpr,
  values : Array[(String, @core.ScalarExpr)],
) -> Bool {
  match when_ {
    @core.ScalarExpr::And(a, b) =>
      birth_cannot_fire(a, values) || birth_cannot_fire(b, values)
    @core.ScalarExpr::Compare(
      op=@core.ScalarCompareOp::Eq,
      lhs=@core.ScalarExpr::Column(name),
      rhs=@core.ScalarExpr::StringLit(required),
    ) => {
      let (ns, col) = split_ref(name)
      if ns != "event" {
        return false
      }
      for v in values {
        if v.0 == col {
          match v.1 {
            @core.ScalarExpr::StringLit(assigned) => return assigned != required
            _ => return false
          }
        }
      }
      false
    }
    _ => false
  }
}

///|
/// Rules that a row of `entity` can fire, followed through the rows those rules give birth to.
/// With `literal_aware`, a rule whose `when_` is provably false for a born row (see
/// `birth_cannot_fire`) is not followed. Returns the rules and the entities born on the way.
fn Model::cascade(
  self : Model,
  roots : Array[String],
  literal_aware : Bool,
) -> (Array[Rule], Array[String]) {
  let seen : Array[String] = []
  let queue : Array[(String, String, Array[(String, @core.ScalarExpr)]?)] = []
  for e in roots {
    queue.push((e, "appended:" + e, None))
  }
  let out : Array[Rule] = []
  let born : Array[String] = []
  while queue.length() > 0 {
    let (e, key, values) = queue.remove(0)
    if seen.contains(key) {
      continue
    }
    seen.push(key)
    for r in self.rules {
      if r.trigger != e {
        continue
      }
      if literal_aware &&
        values is Some(vals) &&
        r.when_ is Some(w) &&
        birth_cannot_fire(w, vals) {
        continue
      }
      let mut known = false
      for o in out {
        if o.name == r.name {
          known = true
        }
      }
      if !known {
        out.push(r)
      }
      for idx = 0; idx < r.births.length(); idx = idx + 1 {
        let b = r.births[idx]
        if !born.contains(b.entity) {
          born.push(b.entity)
        }
        queue.push((b.entity, "born:\{r.name}#\{idx}", Some(b.values)))
      }
    }
  }
  (out, born)
}

///|
/// Rules reachable from an interaction: those triggered by an appended entity, plus those
/// triggered by rows that reachable rules give birth to.
fn Model::reachable_rules(
  self : Model,
  interaction : InteractionDecl,
  literal_aware~ : Bool = true,
) -> Array[Rule] {
  self.cascade(interaction.appends, literal_aware).0
}

///|
/// Closed-world checks. Returns every violation; an empty array means the model compiles.
///
/// `literal_aware=false` follows every rule triggered by a born entity regardless of the literal
/// values of the birth; `reassert_every=false` accepts a fenced read as re-asserted when any one
/// directly fired rule mentions the column. Both exist only to show what the precise checks buy.
fn Model::compile(
  self : Model,
  literal_aware~ : Bool = true,
  reassert_every~ : Bool = true,
  reassert_birth_states~ : Bool = false,
) -> Array[String] {
  let errs : Array[String] = []
  fn check_refs(
    model : Model,
    errs : Array[String],
    place : String,
    e : @core.ScalarExpr,
    host : String?,
    event : String?,
    allow_after : Bool,
  ) -> Unit {
    for r in refs_of(e) {
      let (ns, col) = split_ref(r)
      let owner_entity = match ns {
        "host" => host
        "host_after" => if allow_after { host } else { None }
        "event" => event
        _ => None
      }
      match owner_entity {
        None =>
          errs.push(
            "\{place}: reference '\{r}' is not available in this position",
          )
        Some(en) =>
          match model.entity(en) {
            None => errs.push("\{place}: unknown entity '\{en}'")
            Some(ent) =>
              if col != "id" && col != "version" && ent.col(col) is None {
                errs.push("\{place}: '\{r}' is not a column of \{en}")
              }
          }
      }
    }
  }

  // Rules: entities, column ownership, closed expressions.
  let written : Array[String] = []
  for r in self.rules {
    let place = "rule \{r.name}"
    let host = self.entity(r.host)
    let trig = self.entity(r.trigger)
    if host is None {
      errs.push("\{place}: unknown host entity '\{r.host}'")
    }
    if trig is None {
      errs.push("\{place}: unknown trigger entity '\{r.trigger}'")
    }
    guard host is Some(host_e) && trig is Some(trig_e) else { continue }
    match r.when_ {
      Some(w) =>
        check_refs(self, errs, place + " when", w, None, Some(r.trigger), false)
      None => ()
    }
    for g in r.guards {
      check_refs(
        self,
        errs,
        place + " guard",
        g.cond,
        Some(r.host),
        Some(r.trigger),
        false,
      )
    }
    for p in r.patch {
      let (pcol, pexpr) = p
      check_refs(
        self,
        errs,
        place + " patch",
        pexpr,
        Some(r.host),
        Some(r.trigger),
        false,
      )
      match host_e.col(pcol) {
        None => errs.push("\{place}: patches unknown column \{r.host}.\{pcol}")
        Some(cd) =>
          if cd.owner != ByRule {
            errs.push(
              "\{place}: patches \{r.host}.\{pcol}, which is owned by the appending decision",
            )
          }
      }
      written.push(r.host + "." + pcol)
      check_state_literal(errs, place, host_e, pcol, pexpr)
    }
    for wb in r.write_back {
      let (wcol, wexpr) = wb
      check_refs(
        self,
        errs,
        place + " write_back",
        wexpr,
        Some(r.host),
        Some(r.trigger),
        true,
      )
      match trig_e.col(wcol) {
        None =>
          errs.push("\{place}: writes back unknown column \{r.trigger}.\{wcol}")
        Some(cd) =>
          if cd.owner != ByRule {
            errs.push(
              "\{place}: writes back \{r.trigger}.\{wcol}, which is owned by the appending decision",
            )
          }
      }
      written.push(r.trigger + "." + wcol)
      check_state_literal(errs, place, trig_e, wcol, wexpr)
    }
    for b in r.births {
      match self.entity(b.entity) {
        None =>
          errs.push("\{place}: gives birth to unknown entity '\{b.entity}'")
        Some(born) => {
          check_refs(
            self,
            errs,
            place + " birth id",
            b.id,
            Some(r.host),
            Some(r.trigger),
            true,
          )
          for v in b.values {
            let (bcol, bexpr) = v
            check_refs(
              self,
              errs,
              place + " birth",
              bexpr,
              Some(r.host),
              Some(r.trigger),
              true,
            )
            if born.col(bcol) is None {
              errs.push(
                "\{place}: birth sets unknown column \{b.entity}.\{bcol}",
              )
            }
            written.push(b.entity + "." + bcol)
          }
        }
      }
    }
    match r.target {
      ById(event_col~, ..) => {
        if event_col != "id" && trig_e.col(event_col) is None {
          errs.push(
            "\{place}: target id column \{r.trigger}.\{event_col} unknown",
          )
        }
        if r.missing_code == "" && !(r.target is ById(birth=true, ..)) {
          errs.push(
            "\{place}: a single-row target needs a business code for a missing host (no silent skip)",
          )
        }
      }
      SetWhere(host_fk~, event_key~, where_~, anchor~) => {
        check_refs(
          self,
          errs,
          place + " set predicate",
          where_,
          Some(r.host),
          Some(r.trigger),
          false,
        )
        if host_e.col(host_fk) is None {
          errs.push("\{place}: set key \{r.host}.\{host_fk} unknown")
        }
        if event_key != "id" && trig_e.col(event_key) is None {
          errs.push("\{place}: set key \{r.trigger}.\{event_key} unknown")
        }
        if r.guards.length() > 0 ||
          r.write_back.length() > 0 ||
          r.births.length() > 0 {
          errs.push(
            "\{place}: a set-target rule supports only a predicate and a patch in this prototype",
          )
        }
        // Columns of the anchor row that the set transfer itself writes: what every entering
        // path has to re-assert.
        let anchor_patched : Array[String] = []
        for other in self.rules {
          if other.trigger == r.trigger && other.host == anchor {
            for p in other.patch {
              anchor_patched.push(p.0)
            }
          }
        }
        fn reasserts(rule : Rule) -> Bool {
          for p in anchor_patched {
            if guards_mention(rule, "host." + p) {
              return true
            }
          }
          false
        }

        // The anchor row must be locked by an earlier rule fired by the same trigger row.
        let mut anchored = false
        for other in self.rules {
          if other.name == r.name {
            break
          }
          if other.trigger == r.trigger && other.host == anchor {
            match other.target {
              ById(event_col~, ..) =>
                if event_col == event_key {
                  anchored = true
                }
              _ => ()
            }
          }
        }
        if !anchored {
          errs.push(
            "\{place}: no earlier rule on anchor \{anchor} fired by \{r.trigger}; the set would be selected before its anchor row is locked",
          )
        }
        // Every way a row can enter the set must write the same anchor row. A fenced read of
        // the anchor is not enough: it only takes a share lock, which leaves no trace that a
        // Serializable set transfer on an older snapshot could conflict with.
        let creators : Array[String] = []
        for i in self.interactions {
          if i.appends.contains(r.host) {
            creators.push("interaction \{i.name}: appends")
          }
        }
        for other in self.rules {
          for birth in other.births {
            if birth.entity == r.host {
              creators.push("rule \{other.name}: gives birth to")
            }
          }
        }
        for other in self.rules {
          if other.host == r.host {
            match other.target {
              ById(birth=true, ..) =>
                errs.push(
                  "rule \{other.name}: can create \{r.host} rows by key; such rows fire no rule, so they would enter the set selected by rule \{r.name} without writing anchor \{anchor}",
                )
              _ => ()
            }
          }
        }
        let mut creation_writes_anchor = false
        let mut creation_reasserts = false
        for other in self.rules {
          if other.trigger == r.host &&
            other.host == anchor &&
            other.when_ is None {
            match other.target {
              ById(event_col~, ..) =>
                if event_col == host_fk {
                  creation_writes_anchor = true
                  if reasserts(other) {
                    creation_reasserts = true
                  }
                }
              _ => ()
            }
          }
        }
        if creation_writes_anchor && !creation_reasserts {
          for creator in creators {
            errs.push(
              "\{creator} \{r.host} rows that can enter the set selected by rule \{r.name}; the rule that writes anchor \{anchor} for a new row has no guard over what the set transfer changes on the anchor (\{anchor_patched.join(", ")})",
            )
          }
        }
        if !creation_writes_anchor {
          for creator in creators {
            errs.push(
              "\{creator} \{r.host} rows that can enter the set selected by rule \{r.name}, but no unconditional rule fired by a new \{r.host} row writes anchor \{anchor} keyed by \{r.host}.\{host_fk} (a fenced read of the anchor only takes a share lock)",
            )
          }
        }
        let pred_cols : Array[String] = []
        for pr in refs_of(where_) {
          let (ns, pc) = split_ref(pr)
          if ns == "host" {
            pred_cols.push(pc)
          }
        }
        for other in self.rules {
          if other.name == r.name || other.host != r.host {
            continue
          }
          let mut touches = false
          for p in other.patch {
            if p.0 == host_fk {
              errs.push(
                "rule \{other.name}: patches \{r.host}.\{host_fk}, the key of the set selected by rule \{r.name}; moving a row between sets is outside this prototype",
              )
            }
            if pred_cols.contains(p.0) {
              touches = true
            }
          }
          if !touches || patch_cannot_enter(where_, other.patch) {
            continue
          }
          // The anchor rule must fire first, unconditionally, and the patching rule must tie the
          // anchor id carried by the trigger row to the row's own set key.
          let mut resolves = false
          let mut tied = false
          let mut third_reasserts = false
          for third in self.rules {
            if third.name == other.name {
              break
            }
            if third.trigger == other.trigger &&
              third.host == anchor &&
              third.when_ is None {
              match third.target {
                ById(event_col~, ..) => {
                  resolves = true
                  if reasserts(third) {
                    third_reasserts = true
                  }
                  for g in other.guards {
                    let refs = refs_of(g.cond)
                    if refs.contains("host." + host_fk) &&
                      refs.contains("event." + event_col) {
                      tied = true
                    }
                  }
                }
                _ => ()
              }
            }
          }
          if !resolves {
            errs.push(
              "rule \{other.name}: patches columns of the set selected by rule \{r.name} without an earlier rule on anchor \{anchor} fired by the same trigger",
            )
          } else if !tied {
            errs.push(
              "rule \{other.name}: can move a row into the set selected by rule \{r.name}, but no guard ties host.\{host_fk} to the anchor id its trigger row carries",
            )
          } else if !third_reasserts {
            errs.push(
              "rule \{other.name}: can move a row into the set selected by rule \{r.name}; the anchor rule fired with it has no guard over what the set transfer changes on the anchor (\{anchor_patched.join(", ")})",
            )
          }
        }
      }
    }
  }

  // A rule-owned column that no rule writes is a declaration the runtime does not honour.
  for e in self.entities {
    for cd in e.cols {
      if cd.owner == ByRule && !written.contains(e.name + "." + cd.name) {
        let is_birth_state = match e.state_graph {
          Some(g) => g.column == cd.name
          None => false
        }
        if !is_birth_state {
          errs.push(
            "entity \{e.name}: rule-owned column '\{cd.name}' is written by no rule",
          )
        }
      }
    }
    // Gates: the flag must be re-asserted by every rule it is declared to gate.
    for gate in e.gates {
      for r in self.rules {
        if r.host == e.name && gate.triggers.contains(r.trigger) {
          if !guards_mention(r, "host." + gate.column) {
            errs.push(
              "rule \{r.name}: fired by \{r.trigger} on \{e.name}, which \{e.name}.\{gate.column} is declared to gate, but no guard re-asserts host.\{gate.column}",
            )
          }
        }
      }
    }
  }

  // A birth cascade must end: no entity may, through rules and births, give birth to itself.
  for e in self.entities {
    if self.cascade([e.name], literal_aware).1.contains(e.name) {
      errs.push(
        "entity \{e.name}: a row of this entity can, through rules and births, give birth to another \{e.name} row (unbounded cascade)",
      )
    }
  }

  // Interactions: footprint, guarding reads, outcome and abort closure.
  for i in self.interactions {
    let place = "interaction \{i.name}"
    for a in i.appends {
      if self.entity(a) is None {
        errs.push("\{place}: appends unknown entity '\{a}'")
      }
    }
    for gr in i.guard_reads {
      match gr {
        Advisory(entity~) =>
          if self.entity(entity) is None {
            errs.push("\{place}: advisory read of unknown entity '\{entity}'")
          }
        Fenced(entity~, columns~) => {
          guard self.entity(entity) is Some(ent) else {
            errs.push("\{place}: fenced read of unknown entity '\{entity}'")
            continue
          }
          for col in columns {
            if ent.col(col) is None {
              errs.push(
                "\{place}: fenced read of unknown column \{entity}.\{col}",
              )
            }
          }
          // A fenced read of a row that this interaction's own rules write must be re-asserted
          // by a guard of such a rule. When no directly fired rule writes the entity, the
          // framework honours the read with a share lock instead.
          let direct : Array[Rule] = []
          for r in self.rules {
            if i.appends.contains(r.trigger) && r.host == entity {
              match r.target {
                ById(..) => direct.push(r)
                SetWhere(..) => ()
              }
            }
          }
          if reassert_birth_states {
            // Opt-in check: a decision that holds a fenced read may choose the birth state of
            // a row it appends on the basis of that read, so for every birth state some rule on
            // the fenced entity must be able to fire and re-assert the choice.
            for appended in i.appends {
              guard self.entity(appended) is Some(app_e) else { continue }
              guard app_e.state_graph is Some(graph) else { continue }
              if graph.birth_states.length() < 2 {
                continue
              }
              for state in graph.birth_states {
                let mut covered = false
                for r in direct {
                  if r.trigger != appended {
                    continue
                  }
                  let fires = match r.when_ {
                    Some(w) =>
                      !birth_cannot_fire(w, [
                        (graph.column, @core.ScalarExpr::StringLit(state)),
                      ])
                    None => true
                  }
                  if fires {
                    covered = true
                  }
                }
                if !covered {
                  errs.push(
                    "\{place}: the decision can append \{appended} in birth state '\{state}' on the basis of its fenced read of \{entity}, but no rule on \{entity} fires for that state, so nothing re-asserts the choice",
                  )
                }
              }
            }
          }
          if direct.length() > 0 {
            for col in columns {
              let mut asserted = false
              let silent : Array[String] = []
              for r in direct {
                if guards_mention(r, "host." + col) {
                  asserted = true
                } else {
                  silent.push(r.name)
                }
              }
              if !asserted {
                errs.push(
                  "\{place}: fenced read of \{entity}.\{col} is not re-asserted by any guard of the rules this interaction fires on \{entity}",
                )
              } else if reassert_every && silent.length() > 0 {
                errs.push(
                  "\{place}: fenced read of \{entity}.\{col} is not re-asserted by rule(s) \{silent.join(", ")}, which this interaction can fire on \{entity}",
                )
              }
            }
          }
        }
      }
    }
    let producible : Array[String] = []
    for r in self.reachable_rules(i, literal_aware~) {
      match r.target {
        ById(birth=false, ..) => producible.push(r.missing_code)
        _ => ()
      }
      for g in r.guards {
        producible.push(g.code)
      }
    }
    for code in producible {
      if code != "" && !i.rule_aborts.contains(code) {
        errs.push(
          "\{place}: reachable rules can abort with '\{code}', which the interaction does not declare",
        )
      }
    }
    for code in i.rule_aborts {
      if !producible.contains(code) {
        errs.push(
          "\{place}: declares rule abort '\{code}', which no reachable rule can raise",
        )
      }
    }
  }
  errs
}

///|
/// `true` when a patch provably leaves the set predicate false: the predicate requires
/// `host.<col> = <literal>` (possibly inside a conjunction) and the patch assigns a different
/// literal to that column. Such a rule can only take rows out of the set, never into it.
fn patch_cannot_enter(
  where_ : @core.ScalarExpr,
  patch : Array[(String, @core.ScalarExpr)],
) -> Bool {
  match where_ {
    @core.ScalarExpr::And(a, b) =>
      patch_cannot_enter(a, patch) || patch_cannot_enter(b, patch)
    @core.ScalarExpr::Compare(
      op=@core.ScalarCompareOp::Eq,
      lhs=@core.ScalarExpr::Column(name),
      rhs=@core.ScalarExpr::StringLit(required),
    ) => {
      let (ns, col) = split_ref(name)
      if ns != "host" {
        return false
      }
      for p in patch {
        if p.0 == col {
          match p.1 {
            @core.ScalarExpr::StringLit(assigned) => return assigned != required
            _ => return false
          }
        }
      }
      false
    }
    _ => false
  }
}

///|
fn check_state_literal(
  errs : Array[String],
  place : String,
  ent : EntityDecl,
  col : String,
  e : @core.ScalarExpr,
) -> Unit {
  match ent.state_graph {
    Some(g) =>
      if g.column == col {
        match e {
          @core.ScalarExpr::StringLit(s) =>
            if !g.states.contains(s) {
              errs.push(
                "\{place}: sets \{ent.name}.\{col} to undeclared state '\{s}'",
              )
            }
          _ =>
            errs.push(
              "\{place}: state column \{ent.name}.\{col} must be assigned a declared state literal",
            )
        }
      }
    None => ()
  }
}
