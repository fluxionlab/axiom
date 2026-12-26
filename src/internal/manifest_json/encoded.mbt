///|
/// Authoritative manifest generator version enforced on load.
pub let migration_manifest_generator_version : String = "1"

///|
pub fn opt_string_to_json(v : String?) -> Json {
  match v {
    Some(s) => Json::string(s)
    None => Json::null()
  }
}

///|
pub fn opt_json_to_json(v : Json?) -> Json {
  match v {
    Some(j) => j
    None => Json::null()
  }
}

///|
pub fn string_array_to_json(arr : ArrayView[String]) -> Json {
  Json::array(arr.map(Json::string))
}

///|
pub fn sorted_strings(arr : ArrayView[String]) -> Array[String] {
  let out = [..arr]
  out.sort()
  out
}

///|
pub fn mutation_event_kind_str(kind : @core.MutationEventKind) -> String {
  match kind {
    @core.MutationEventKind::Create => "Create"
    @core.MutationEventKind::Update => "Update"
    @core.MutationEventKind::Delete => "Delete"
    @core.MutationEventKind::Any => "Any"
  }
}

///|
pub fn managed_constraint_kind_str(
  kind : @storage.ManagedConstraintKind,
) -> String {
  match kind {
    @storage.ManagedConstraintKind::Unique => "Unique"
    @storage.ManagedConstraintKind::PartialUnique => "PartialUnique"
    @storage.ManagedConstraintKind::NonNull => "NonNull"
    @storage.ManagedConstraintKind::EntityIdentity => "EntityIdentity"
    @storage.ManagedConstraintKind::Check => "Check"
  }
}

///|
fn encode_match_op(op : @core.MatchOp) -> Json {
  let obj : Map[String, Json] = Map([])
  match op {
    @core.MatchOp::Eq(v) => {
      obj.set("tag", Json::string("Eq"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Ne(v) => {
      obj.set("tag", Json::string("Ne"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Gt(v) => {
      obj.set("tag", Json::string("Gt"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Gte(v) => {
      obj.set("tag", Json::string("Gte"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Lt(v) => {
      obj.set("tag", Json::string("Lt"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::Lte(v) => {
      obj.set("tag", Json::string("Lte"))
      obj.set("value", v.to_json())
    }
    @core.MatchOp::In(vs) => {
      obj.set("tag", Json::string("In"))
      obj.set("values", Json::array([ for v in vs => v.to_json() ]))
    }
    @core.MatchOp::NotIn(vs) => {
      obj.set("tag", Json::string("NotIn"))
      obj.set("values", Json::array([ for v in vs => v.to_json() ]))
    }
    @core.MatchOp::IsNull => obj.set("tag", Json::string("IsNull"))
    @core.MatchOp::IsNotNull => obj.set("tag", Json::string("IsNotNull"))
    @core.MatchOp::Contains(s) => {
      obj.set("tag", Json::string("Contains"))
      obj.set("value", Json::string(s))
    }
    @core.MatchOp::StartsWith(s) => {
      obj.set("tag", Json::string("StartsWith"))
      obj.set("value", Json::string(s))
    }
    @core.MatchOp::EndsWith(s) => {
      obj.set("tag", Json::string("EndsWith"))
      obj.set("value", Json::string(s))
    }
  }
  Json::object(obj)
}

///|
pub fn encode_bool_exp(exp : @core.BoolExp) -> Json {
  let obj : Map[String, Json] = Map([])
  match exp {
    @core.BoolExp::True => obj.set("tag", Json::string("True"))
    @core.BoolExp::False => obj.set("tag", Json::string("False"))
    @core.BoolExp::Atom(atom) => {
      obj.set("tag", Json::string("Atom"))
      obj.set("key", Json::string(atom.key))
      obj.set("op", encode_match_op(atom.op))
    }
    @core.BoolExp::And(_, _) | @core.BoolExp::Or(_, _) => {
      let joined = JoinedJson::new(if exp is And(_, _) { "And" } else { "Or" })
      let levels = exp.fold_terms(term => joined.term(encode_bool_exp(term)), (
        left,
        right,
      ) => joined.join(left, right))
      return joined.to_json(levels)
    }
    @core.BoolExp::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_bool_exp(inner))
    }
    @core.BoolExp::FieldRef(lhs~, op~, rhs~) => {
      obj.set("tag", Json::string("FieldRef"))
      obj.set("lhs", Json::string(lhs))
      obj.set("op", Json::string(encode_scalar_compare_op(op)))
      obj.set("rhs", Json::string(rhs))
    }
    @core.BoolExp::HierarchyMatch(
      parent_key~,
      root_id~,
      direction~,
      include_self~,
      max_depth~,
    ) => {
      obj.set("tag", Json::string("HierarchyMatch"))
      obj.set("parent_key", Json::string(parent_key))
      obj.set("root_id", root_id.to_json())
      obj.set(
        "direction",
        Json::string(
          match direction {
            @core.HierarchyDirection::Descendants => "Descendants"
            @core.HierarchyDirection::Ancestors => "Ancestors"
          },
        ),
      )
      obj.set("include_self", Json::boolean(include_self))
      obj.set("max_depth", Json::number(max_depth.to_double()))
    }
    @core.BoolExp::Exists(target_entity~, join_pairs~, filter~) => {
      obj.set("tag", Json::string("Exists"))
      obj.set("target_entity", Json::string(target_entity))
      obj.set(
        "join_pairs",
        Json::array(
          [
            ..join_pairs.map(fn(p) {
              let pobj : Map[String, Json] = Map([])
              pobj.set("host_property", Json::string(p.host_property))
              pobj.set("source_property", Json::string(p.source_property))
              Json::object(pobj)
            }),
          ],
        ),
      )
      obj.set("filter", encode_bool_exp(filter))
    }
    @core.BoolExp::NotExists(target_entity~, join_pairs~, filter~) => {
      obj.set("tag", Json::string("NotExists"))
      obj.set("target_entity", Json::string(target_entity))
      obj.set(
        "join_pairs",
        Json::array(
          [
            ..join_pairs.map(fn(p) {
              let pobj : Map[String, Json] = Map([])
              pobj.set("host_property", Json::string(p.host_property))
              pobj.set("source_property", Json::string(p.source_property))
              Json::object(pobj)
            }),
          ],
        ),
      )
      obj.set("filter", encode_bool_exp(filter))
    }
  }
  Json::object(obj)
}

///|
pub fn encode_scalar_compare_op(op : @core.ScalarCompareOp) -> String {
  match op {
    @core.ScalarCompareOp::Eq => "Eq"
    @core.ScalarCompareOp::Ne => "Ne"
    @core.ScalarCompareOp::Gt => "Gt"
    @core.ScalarCompareOp::Gte => "Gte"
    @core.ScalarCompareOp::Lt => "Lt"
    @core.ScalarCompareOp::Lte => "Lte"
  }
}

///|
fn encode_admission_snapshot(snap : @core.AdmissionSnapshot) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("seal_before_conditions", Json::boolean(snap.seal_before_conditions))
  let locks : Array[(String, Json)] = [
    ..snap.locks.map(fn(lk) {
      let lobj : Map[String, Json] = Map([])
      match lk {
        @core.AdmissionLockMode::RecordLock(
          record_name~,
          id_path~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("RecordLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("id_path", Json::string(id_path))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::MatchLock(
          record_name~,
          match_exp~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("MatchLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("match_exp", encode_bool_exp(match_exp))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::HierarchyLock(
          record_name~,
          parent_key~,
          root_id_path~,
          direction~,
          include_self~,
          max_depth~,
          attribute_query~,
        ) => {
          lobj.set("tag", Json::string("HierarchyLock"))
          lobj.set("record_name", Json::string(record_name))
          lobj.set("parent_key", Json::string(parent_key))
          lobj.set("root_id_path", Json::string(root_id_path))
          lobj.set(
            "direction",
            Json::string(
              match direction {
                @core.HierarchyDirection::Descendants => "Descendants"
                @core.HierarchyDirection::Ancestors => "Ancestors"
              },
            ),
          )
          lobj.set("include_self", Json::boolean(include_self))
          lobj.set("max_depth", Json::number(max_depth.to_double()))
          lobj.set(
            "attribute_query",
            string_array_to_json(sorted_strings(attribute_query)),
          )
        }
        @core.AdmissionLockMode::RelatedRecordLock(
          child_record_name~,
          child_id_path~,
          foreign_key_field~,
          parent_record_name~,
          child_attribute_query~,
          parent_attribute_query~,
        ) => {
          lobj.set("tag", Json::string("RelatedRecordLock"))
          lobj.set("child_record_name", Json::string(child_record_name))
          lobj.set("child_id_path", Json::string(child_id_path))
          lobj.set("foreign_key_field", Json::string(foreign_key_field))
          lobj.set("parent_record_name", Json::string(parent_record_name))
          lobj.set(
            "child_attribute_query",
            string_array_to_json(sorted_strings(child_attribute_query)),
          )
          lobj.set(
            "parent_attribute_query",
            string_array_to_json(sorted_strings(parent_attribute_query)),
          )
        }
      }
      let lj = Json::object(lobj)
      (signed_text(lj), lj)
    }),
  ]
  locks.sort_by(fn(a, b) { a.0.compare(b.0) })
  obj.set("locks", Json::array(locks.map(fn(p) { p.1 })))
  Json::object(obj)
}

///|
fn encode_record_guard_spec(rg : @core.RecordGuardSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("record_name", Json::string(rg.record_name))
  obj.set("id_path", Json::string(rg.id_path))
  obj.set("not_found_code", opt_string_to_json(rg.not_found_code))
  obj.set("owner_field", opt_string_to_json(rg.owner_field))
  obj.set("forbidden_code", opt_string_to_json(rg.forbidden_code))
  Json::object(obj)
}

///|
pub fn encode_conditions(conds : @core.Conditions) -> Json {
  let obj : Map[String, Json] = Map([])
  match conds {
    @core.Conditions::Single(c) => {
      obj.set("tag", Json::string("Single"))
      obj.set("name", Json::string(c.name))
      obj.set(
        "predicate",
        match c.predicate {
          Some(p) => encode_bool_exp(p)
          None => Json::null()
        },
      )
      obj.set("handler_name", opt_string_to_json(c.handler_name))
      obj.set(
        "admission_snapshot",
        match c.admission_snapshot {
          Some(s) => encode_admission_snapshot(s)
          None => Json::null()
        },
      )
      match c.violation_code {
        Some(vc) => obj.set("violation_code", Json::string(vc))
        None => ()
      }
      match c.record_guard {
        Some(rg) => obj.set("record_guard", encode_record_guard_spec(rg))
        None => ()
      }
      match c.status_hint {
        Some(sh) => obj.set("status_hint", Json::number(sh.to_double()))
        None => ()
      }
    }
    @core.Conditions::And(_, _) | @core.Conditions::Or(_, _) => {
      let joined = JoinedJson::new(
        if conds is And(_, _) {
          "And"
        } else {
          "Or"
        },
      )
      let levels = conds.fold_terms(
        term => joined.term(encode_conditions(term)),
        (left, right) => joined.join(left, right),
      )
      return joined.to_json(levels)
    }
    @core.Conditions::Not(inner) => {
      obj.set("tag", Json::string("Not"))
      obj.set("inner", encode_conditions(inner))
    }
  }
  Json::object(obj)
}

///|
pub fn encode_outbox_spec(ob : @core.OutboxSpec) -> Json {
  let obj : Map[String, Json] = Map([])
  obj.set("name", Json::string(ob.name))
  obj.set("topic", Json::string(ob.topic))
  obj.set("source_record", Json::string(ob.source_record))
  let muts = sorted_strings([..ob.mutation_types.map(mutation_event_kind_str)])
  obj.set("mutation_types", string_array_to_json(muts))
  obj.set(
    "interaction_names",
    string_array_to_json(sorted_strings(ob.interaction_names)),
  )
  obj.set(
    "match_exp",
    match ob.match_exp {
      Some(m) => encode_bool_exp(m)
      None => Json::null()
    },
  )
  obj.set(
    "payload_fields",
    string_array_to_json(sorted_strings(ob.payload_fields)),
  )
  obj.set("include_old_record", Json::boolean(ob.include_old_record))
  obj.set("max_retries", Json::number(ob.max_retries.to_double()))
  obj.set("retry_backoff_ms", Json::string(ob.retry_backoff_ms.to_string()))
  obj.set("lease_timeout_ms", Json::string(ob.lease_timeout_ms.to_string()))
  if ob.trigger_on_enter_match {
    obj.set("trigger_on_enter_match", Json::boolean(true))
  }
  Json::object(obj)
}
