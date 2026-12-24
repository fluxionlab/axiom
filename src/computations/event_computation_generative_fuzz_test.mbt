///|
/// Event-Driven Computation Generative Fuzz Contract Suite:
/// Deterministic Event-Driven Computation Generative Fuzz Suite.
///
/// Generates randomized event-driven computation schemas per seed:
///   - Multi-node `StateMachine`s (`Property` on `EvA` & `EvB`, plus `Global` dict `g_sm`)
///     across BOTH `Name` (state string) and `Counter` (`compute_value` dynamic `last + 1L`
///     with persisted `current_state` decoupled from output value, including self-loops &
///     multi-hop graphs) triggered by `InteractionEvent`, `HostCreate`, `HostUpdate(keys)`,
///     `HostDelete`, `LinkCreate`, and `LinkDelete` (including cascade link deletes).
///   - Multi-scope `ScopedSequence`s on `EvA` (composite `ScalarScope` + randomized
///     `initial_value`, `step`, and `match_exp` filter without burning numbers) and `EvB`
///     (`RefScope` to `EvOrg` + `ScalarScope` + `match_exp`), plus downstream `Summation`.
///   - `EventTrack` `Transform` derived entities (`EvDerived0` ALWAYS exercising overlapping
///     `event_deps` deduplication to single invocation, plus `EvDerived1` across interaction/
///     link/delete triggers, array returns, and conditional empty-array skips) with chained
///     downstream `Count` & `Summation`.
///   - Mixed randomized operations (`create_fact`, `update_fact`, `delete_fact`,
///     `create_relation`, `delete_relation`, `Controller.dispatch` with valid payload ref,
///     guarded bogus ref rejecting with `AdmissionDenied`, plain interaction, and
///     intentional transaction rollback via `ActionFailed`).
///
/// Reconciles EVERY step against an **Independent Pure In-Memory Event-Folding Oracle**
/// (self-verifying base rows + links + every SM property/global value + every ScopedSequence
/// value + every EventTrack Transform multiset + every chained downstream aggregation).

///|
priv enum EvTriggerKind {
  Interaction(String)
  HostCreate(Bool) // hot_only
  HostUpdate(Bool) // hot_only (trigger_keys = ["kind"])
  HostDelete
  LinkCreate
  LinkDelete
}

///|
priv enum EvSmFlavor {
  Name
  Counter
}

///|
priv struct EvTransferDesc {
  current : String
  next : String
  trigger : EvTriggerKind
}

///|
priv struct EvSmDesc {
  cell : String
  is_global : Bool
  host_entity : String
  prop_or_dict : String
  flavor : EvSmFlavor
  states : Array[String]
  initial_state : String
  transfers : Array[EvTransferDesc]
}

///|
priv struct EvSeqDesc {
  name : String
  host_entity : String
  prop_name : String
  use_ref_org : Bool
  use_tier : Bool
  initial_value : Int64
  step : Int64
  match_mode : Int32 // 0: None, 1: kind == "hot", 2: score >= 30
}

///|
priv struct EvTransformDesc {
  cell : String
  derived_entity : String
  cb_name : String
  host_entity : String
  deps : Array[EvTriggerKind]
  array_return : Bool
  skip_on_cold : Bool
  is_link_family : Bool
  is_interaction_family : Bool
  count_dict : String
  sum_dict : String?
}

///|
priv struct EventFuzzDecls {
  sms : Array[EvSmDesc]
  seqs : Array[EvSeqDesc]
  transforms : Array[EvTransformDesc]
}

///|
priv enum EventFuzzFault {
  NoFault
  CorruptMissingTransition
  CorruptStaleCounterState
  CorruptDuplicateEventDepFire
  CorruptSequenceCollision
  CorruptSequenceMatchExpBurn
  CorruptChainedCountDrift
}

///|
priv struct EvBaseRow {
  id : String
  mut label : String
  mut kind : String
  region : String
  tier : String
  org_id : String
  mut score : Int64
}

///|
priv struct EvModelEvent {
  kind : @core.MutationEventKind
  record_name : String
  record_id : String
  changed_keys : Array[String]
  interaction_name : String
  payload_target_id : String
  label : String
  row_kind : String
  score : Int64
  source_id : String
  target_id : String
}

///|
priv struct EventFuzzModel {
  decls : EventFuzzDecls
  orgs : Map[String, String] // id -> code
  rows_a : Map[String, EvBaseRow]
  rows_b : Map[String, EvBaseRow]
  links : Map[String, (String, String)] // link_id -> (a_id, b_id)
  sm_prop_state : Map[String, Map[String, String]] // cell -> host_id -> state
  sm_prop_val_str : Map[String, Map[String, String]]
  sm_prop_val_int : Map[String, Map[String, Int64]]
  sm_global_state : Map[String, String]
  sm_global_val_str : Map[String, String]
  sm_global_val_int : Map[String, Int64]
  seq_counters : Map[String, Int64] // seq_name|scope -> last allocated
  seq_values : Map[String, Map[String, Int64?]] // seq_name -> host_id -> val?
  tf_outputs : Map[String, Array[(String, String, Int64)]] // cell -> (src_label, via, ev_score)
}

///|
fn ev_trigger_family_key(t : EvTriggerKind) -> String {
  match t {
    EvTriggerKind::Interaction(name) => "ix:" + name
    EvTriggerKind::HostCreate(_) => "host_create"
    EvTriggerKind::HostUpdate(_) => "host_update"
    EvTriggerKind::HostDelete => "host_delete"
    EvTriggerKind::LinkCreate => "link_create"
    EvTriggerKind::LinkDelete => "link_delete"
  }
}

///|
fn ev_is_link_trigger(t : EvTriggerKind) -> Bool {
  match t {
    EvTriggerKind::LinkCreate | EvTriggerKind::LinkDelete => true
    _ => false
  }
}

///|
fn gen_prop_trigger(rng : CompFuzzRng, host_entity : String) -> EvTriggerKind {
  match rng.next_int(5) {
    0 =>
      if host_entity == "EvA" {
        EvTriggerKind::Interaction(rng.pick(["EvIxA0", "EvIxA1"]))
      } else {
        EvTriggerKind::Interaction("EvIxB0")
      }
    1 => EvTriggerKind::HostCreate(rng.chance(1, 2))
    2 => EvTriggerKind::HostUpdate(rng.chance(1, 2))
    3 => EvTriggerKind::LinkCreate
    _ => EvTriggerKind::LinkDelete
  }
}

///|
fn gen_global_trigger(rng : CompFuzzRng, host_entity : String) -> EvTriggerKind {
  match rng.next_int(6) {
    0 =>
      if rng.chance(1, 2) {
        EvTriggerKind::Interaction("EvIxPlain")
      } else if host_entity == "EvA" {
        EvTriggerKind::Interaction(rng.pick(["EvIxA0", "EvIxA1"]))
      } else {
        EvTriggerKind::Interaction("EvIxB0")
      }
    1 => EvTriggerKind::HostCreate(rng.chance(1, 2))
    2 => EvTriggerKind::HostUpdate(rng.chance(1, 2))
    3 => EvTriggerKind::HostDelete
    4 => EvTriggerKind::LinkCreate
    _ => EvTriggerKind::LinkDelete
  }
}

///|
fn gen_event_fuzz_decls(rng : CompFuzzRng) -> EventFuzzDecls {
  let sms : Array[EvSmDesc] = []

  // Helper to build a conflict-free random property StateMachine
  let build_prop_sm = fn(
    host_entity : String,
    prop_name : String,
    flavor : EvSmFlavor,
  ) -> EvSmDesc {
    let state_cnt = 2 + rng.next_int(3) // 2..4 states
    let states : Array[String] = []
    for i = 0; i < state_cnt; i = i + 1 {
      states.push("s" + i.to_string())
    }
    let transfers : Array[EvTransferDesc] = []
    let used : Map[String, Bool] = Map([])
    // Guarantee at least one transition out of s0 via Interaction so every SM is reachable
    let ix0 = if host_entity == "EvA" { "EvIxA0" } else { "EvIxB0" }
    let first_tr = EvTriggerKind::Interaction(ix0)
    transfers.push({ current: "s0", next: "s1", trigger: first_tr, })
    used.set("s0|" + ev_trigger_family_key(first_tr), true)
    // For Counter flavor, also add a self-loop or 2nd hop from s1 to exercise persisted current_state!
    if flavor is EvSmFlavor::Counter {
      let next2 = if state_cnt >= 3 { "s2" } else { "s1" }
      let tr2 = if host_entity == "EvA" {
        EvTriggerKind::Interaction("EvIxA1")
      } else {
        EvTriggerKind::LinkCreate
      }
      transfers.push({ current: "s1", next: next2, trigger: tr2, })
      used.set("s1|" + ev_trigger_family_key(tr2), true)
    }
    let extra = 2 + rng.next_int(4)
    for _t = 0; _t < extra; _t = _t + 1 {
      let cur = rng.pick(states)
      let nxt = if flavor is EvSmFlavor::Counter && rng.chance(1, 3) {
        cur // self-loop on Counter flavor!
      } else {
        let others : Array[String] = []
        for s in states {
          if s != cur {
            others.push(s)
          }
        }
        rng.pick(others)
      }
      let tr = gen_prop_trigger(rng, host_entity)
      let fkey = cur + "|" + ev_trigger_family_key(tr)
      if !used.contains(fkey) {
        used.set(fkey, true)
        transfers.push({ current: cur, next: nxt, trigger: tr, })
      }
    }
    {
      cell: "sm:" + host_entity + "." + prop_name,
      is_global: false,
      host_entity,
      prop_or_dict: prop_name,
      flavor,
      states,
      initial_state: "s0",
      transfers,
    }
  }

  // Always generate BOTH Counter and Name property SMs across EvA & EvB
  let a_is_counter = rng.chance(1, 2)
  sms.push(
    build_prop_sm(
      "EvA",
      "sm_a0",
      if a_is_counter {
        EvSmFlavor::Counter
      } else {
        EvSmFlavor::Name
      },
    ),
  )
  sms.push(
    build_prop_sm(
      "EvB",
      "sm_b0",
      if a_is_counter {
        EvSmFlavor::Name
      } else {
        EvSmFlavor::Counter
      },
    ),
  )
  if rng.chance(1, 2) {
    sms.push(
      build_prop_sm(
        "EvA",
        "sm_a1",
        if rng.chance(1, 2) {
          EvSmFlavor::Counter
        } else {
          EvSmFlavor::Name
        },
      ),
    )
  }

  // Global StateMachine (order-independent: never mixes HostDelete with LinkDelete/LinkCreate)
  {
    let g_host = if rng.chance(1, 2) { "EvA" } else { "EvB" }
    let g_flavor = if rng.chance(1, 2) {
      EvSmFlavor::Counter
    } else {
      EvSmFlavor::Name
    }
    let g_states = if rng.chance(1, 2) {
      ["g0", "g1"]
    } else {
      ["g0", "g1", "g2"]
    }
    let g_transfers : Array[EvTransferDesc] = []
    let g_used : Map[String, Bool] = Map([])
    let mut has_host_del = false
    let mut has_link = false
    let g_cnt = 2 + rng.next_int(4)
    for _t = 0; _t < g_cnt; _t = _t + 1 {
      let cur = rng.pick(g_states)
      let others : Array[String] = []
      for s in g_states {
        if s != cur {
          others.push(s)
        }
      }
      let nxt = rng.pick(others)
      let tr = gen_global_trigger(rng, g_host)
      if tr is EvTriggerKind::HostDelete && has_link {
        continue
      }
      if ev_is_link_trigger(tr) && has_host_del {
        continue
      }
      let fkey = cur + "|" + ev_trigger_family_key(tr)
      if g_used.contains(fkey) {
        continue
      }
      g_used.set(fkey, true)
      if tr is EvTriggerKind::HostDelete {
        has_host_del = true
      }
      if ev_is_link_trigger(tr) {
        has_link = true
      }
      g_transfers.push({ current: cur, next: nxt, trigger: tr, })
    }
    if g_transfers.length() == 0 {
      g_transfers.push({
        current: "g0",
        next: "g1",
        trigger: EvTriggerKind::Interaction("EvIxPlain"),
      })
    }
    sms.push({
      cell: "gsm:g_sm",
      is_global: true,
      host_entity: g_host,
      prop_or_dict: "g_sm",
      flavor: g_flavor,
      states: g_states,
      initial_state: "g0",
      transfers: g_transfers,
    })
  }

  // ScopedSequence declarations (both ScalarScope on EvA and RefScope+ScalarScope on EvB)
  let init_choices : Array[Int64] = [1L, 10L, 100L, -5L]
  let step_choices : Array[Int64] = [1L, 2L, 5L]
  let seq_a : EvSeqDesc = {
    name: "ev_seq_a",
    host_entity: "EvA",
    prop_name: "seq_a",
    use_ref_org: false,
    use_tier: rng.chance(1, 2),
    initial_value: rng.pick(init_choices),
    step: rng.pick(step_choices),
    // Ensure match_exp is active on majority of seeds (mode 1 or 2) so skip-without-burn is exercised heavily!
    match_mode: match rng.next_int(4) {
      0 => 0
      1 | 2 => 1
      _ => 2
    },
  }
  let seq_b : EvSeqDesc = {
    name: "ev_seq_b",
    host_entity: "EvB",
    prop_name: "seq_b",
    use_ref_org: true,
    use_tier: false,
    initial_value: rng.pick(init_choices),
    step: rng.pick(step_choices),
    match_mode: rng.next_int(3),
  }
  let seqs = [seq_a, seq_b]

  // EventTrack Transform declarations:
  // EvDerived0 ALWAYS has overlapping event_deps (two overlapping Create or two overlapping Update(keys)
  // specs) to strictly stress overlapping event_deps deduplication to a single callback invocation!
  let transforms : Array[EvTransformDesc] = []
  let tf0_is_update = rng.chance(1, 3)
  let tf0_deps : Array[EvTriggerKind] = if tf0_is_update {
    [EvTriggerKind::HostUpdate(false), EvTriggerKind::HostUpdate(false)]
  } else {
    [EvTriggerKind::HostCreate(false), EvTriggerKind::HostCreate(false)]
  }
  transforms.push({
    cell: "tf:EvDerived0",
    derived_entity: "EvDerived0",
    cb_name: "ev_tf_0",
    host_entity: "EvA",
    deps: tf0_deps,
    array_return: rng.chance(1, 2),
    skip_on_cold: rng.chance(1, 2),
    is_link_family: false,
    is_interaction_family: false,
    count_dict: "g_tf0_cnt",
    sum_dict: Some("g_tf0_sum"),
  })

  // EvDerived1 covers linkCreate / linkDelete / interaction / hostDelete
  let tf1_mode = rng.next_int(4)
  let (tf1_host, tf1_deps, tf1_link, tf1_ix) = match tf1_mode {
    0 => ("EvA", [EvTriggerKind::LinkCreate], true, false)
    1 => ("EvA", [EvTriggerKind::LinkDelete], true, false)
    2 =>
      (
        "EvA",
        [
          EvTriggerKind::Interaction("EvIxA0"),
          EvTriggerKind::Interaction("EvIxPlain"),
        ],
        false,
        true,
      )
    _ => ("EvB", [EvTriggerKind::HostDelete], false, false)
  }
  transforms.push({
    cell: "tf:EvDerived1",
    derived_entity: "EvDerived1",
    cb_name: "ev_tf_1",
    host_entity: tf1_host,
    deps: tf1_deps,
    array_return: rng.chance(1, 3),
    skip_on_cold: !tf1_link && !tf1_ix && rng.chance(1, 2),
    is_link_family: tf1_link,
    is_interaction_family: tf1_ix,
    count_dict: "g_tf1_cnt",
    sum_dict: None,
  })

  { sms, seqs, transforms, }
}

///|
fn ev_trigger_to_sm_transfer(
  tr : EvTransferDesc,
  sm : EvSmDesc,
) -> @core.StateTransferSpec {
  let host_endpoint = if sm.host_entity == "EvA" {
    "source_id"
  } else {
    "target_id"
  }
  match tr.trigger {
    EvTriggerKind::Interaction(ix_name) =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record=@core.interaction_event_entity_name,
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=Some(
          @core.BoolExp::atom(
            "interaction_name",
            @core.MatchOp::eq(Json::string(ix_name)),
          ),
        ),
        target_id_path=if sm.is_global { "id" } else { "payload.target_id" },
      )
    EvTriggerKind::HostCreate(hot_only) =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record=sm.host_entity,
        trigger_mutation=@core.MutationEventKind::Create,
        trigger_match=if hot_only {
          Some(
            @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot"))),
          )
        } else {
          None
        },
        target_id_path="id",
      )
    EvTriggerKind::HostUpdate(hot_only) =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record=sm.host_entity,
        trigger_mutation=@core.MutationEventKind::Update,
        trigger_keys=["kind"],
        trigger_match=if hot_only {
          Some(
            @core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot"))),
          )
        } else {
          None
        },
        target_id_path="id",
      )
    EvTriggerKind::HostDelete =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record=sm.host_entity,
        trigger_mutation=@core.MutationEventKind::Delete,
        target_id_path="id",
      )
    EvTriggerKind::LinkCreate =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record="EvRelAB",
        trigger_mutation=@core.MutationEventKind::Create,
        target_id_path=if sm.is_global { "id" } else { host_endpoint },
      )
    EvTriggerKind::LinkDelete =>
      @core.StateTransferSpec::new(
        current=tr.current,
        next=tr.next,
        trigger_record="EvRelAB",
        trigger_mutation=@core.MutationEventKind::Delete,
        target_id_path=if sm.is_global { "id" } else { host_endpoint },
      )
  }
}

///|
fn build_sm_spec(sm : EvSmDesc) -> @core.StateMachineSpec {
  let nodes : Array[@core.StateNodeSpec] = []
  for s in sm.states {
    match sm.flavor {
      EvSmFlavor::Name => nodes.push(@core.StateNodeSpec::new(s))
      EvSmFlavor::Counter =>
        nodes.push(
          @core.StateNodeSpec::new(s, compute_value_name=Some("ev_sm_counter")),
        )
    }
  }
  let transfers = sm.transfers.map(fn(tr) { ev_trigger_to_sm_transfer(tr, sm) })
  @core.StateMachineSpec::new(
    states=nodes,
    initial_state=sm.initial_state,
    transfers~,
  )
}

///|
fn build_seq_spec(seq : EvSeqDesc) -> @core.ScopedSequenceSpec {
  let scope : Array[@core.ScopedSequenceScopeItem] = []
  if seq.use_ref_org {
    scope.push(
      @core.ScopedSequenceScopeItem::RefScope(
        name="org",
        base_entity="EvOrg",
        path="org",
      ),
    )
    scope.push(
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="kind",
        scalar_type=@core.ScalarType::String,
        path="kind",
      ),
    )
  } else {
    scope.push(
      @core.ScopedSequenceScopeItem::ScalarScope(
        name="region",
        scalar_type=@core.ScalarType::String,
        path="region",
      ),
    )
    if seq.use_tier {
      scope.push(
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="tier",
          scalar_type=@core.ScalarType::String,
          path="tier",
        ),
      )
    }
  }
  let match_exp : @core.BoolExp? = match seq.match_mode {
    1 =>
      Some(@core.BoolExp::atom("kind", @core.MatchOp::eq(Json::string("hot"))))
    2 =>
      Some(@core.BoolExp::atom("score", @core.MatchOp::gte(Json::number(30.0))))
    _ => None
  }
  @core.ScopedSequenceSpec::new(
    name=seq.name,
    scope~,
    match_exp~,
    initial_value=seq.initial_value,
    step=seq.step,
    allow_manual_value=false,
  )
}

///|
fn ev_trigger_to_event_dep(
  dep_name : String,
  t : EvTriggerKind,
  host_entity : String,
) -> @core.EventDepSpec {
  match t {
    EvTriggerKind::Interaction(_) =>
      @core.EventDepSpec::new(
        dep_name,
        @core.interaction_event_entity_name,
        mutation_type=@core.MutationEventKind::Create,
      )
    EvTriggerKind::HostCreate(_) =>
      @core.EventDepSpec::new(
        dep_name,
        host_entity,
        mutation_type=@core.MutationEventKind::Create,
      )
    EvTriggerKind::HostUpdate(_) =>
      @core.EventDepSpec::new(
        dep_name,
        host_entity,
        mutation_type=@core.MutationEventKind::Update,
        keys=["kind"],
      )
    EvTriggerKind::HostDelete =>
      @core.EventDepSpec::new(
        dep_name,
        host_entity,
        mutation_type=@core.MutationEventKind::Delete,
      )
    EvTriggerKind::LinkCreate =>
      @core.EventDepSpec::new(
        dep_name,
        "EvRelAB",
        mutation_type=@core.MutationEventKind::Create,
      )
    EvTriggerKind::LinkDelete =>
      @core.EventDepSpec::new(
        dep_name,
        "EvRelAB",
        mutation_type=@core.MutationEventKind::Delete,
      )
  }
}

///|
fn build_event_fuzz_schema(decls : EventFuzzDecls) -> @core.Schema raise Error {
  let org = @core.Entity::new("EvOrg", properties=[
    @core.Property::string("code"),
  ])

  let props_a : Array[@core.Property] = [
    @core.Property::string("label"),
    @core.Property::string("kind"),
    @core.Property::string("region"),
    @core.Property::string("tier"),
    @core.Property::int(
      "score",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
    ),
  ]
  let props_b : Array[@core.Property] = [
    @core.Property::string("label"),
    @core.Property::string("kind"),
    @core.Property::string("region"),
    @core.Property::int(
      "score",
      default_value=Some(@core.DefaultValueSpec::literal(Json::number(7.0))),
    ),
  ]

  for seq in decls.seqs {
    let p = @core.Property::int(
      seq.prop_name,
      nullable=true,
      computation=Some(
        @core.ComputationSpec::ScopedSequence(build_seq_spec(seq)),
      ),
    )
    if seq.host_entity == "EvA" {
      props_a.push(p)
    } else {
      props_b.push(p)
    }
  }

  let dictionaries : Array[@core.RealDictionary] = []
  for sm in decls.sms {
    let spec = @core.ComputationSpec::StateMachine(build_sm_spec(sm))
    if sm.is_global {
      let st = match sm.flavor {
        EvSmFlavor::Name => @core.ScalarType::String
        EvSmFlavor::Counter => @core.ScalarType::Int
      }
      dictionaries.push(
        @core.RealDictionary::new(sm.prop_or_dict, st, computation=Some(spec)),
      )
    } else {
      let p = match sm.flavor {
        EvSmFlavor::Name =>
          @core.Property::string(
            sm.prop_or_dict,
            nullable=true,
            computation=Some(spec),
          )
        EvSmFlavor::Counter =>
          @core.Property::int(
            sm.prop_or_dict,
            nullable=true,
            computation=Some(spec),
          )
      }
      if sm.host_entity == "EvA" {
        props_a.push(p)
      } else {
        props_b.push(p)
      }
    }
  }

  let ent_a = @core.Entity::new("EvA", properties=props_a)
  let ent_b = @core.Entity::new("EvB", properties=props_b)
  let entities : Array[@core.Entity] = [org, ent_a, ent_b]

  for tf in decls.transforms {
    let event_deps : Array[@core.EventDepSpec] = []
    for i = 0; i < tf.deps.length(); i = i + 1 {
      event_deps.push(
        ev_trigger_to_event_dep(
          "dep" + i.to_string(),
          tf.deps[i],
          tf.host_entity,
        ),
      )
    }
    let derived = @core.Entity::new(
      tf.derived_entity,
      properties=[
        @core.Property::string("src_label"),
        @core.Property::string("via"),
        @core.Property::int("ev_score"),
      ],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::EventTrack(
            event_deps=ReadOnlyArray::from_array(event_deps),
          ),
          callback_name: tf.cb_name,
          async_config: None,
        }),
      ),
    )
    entities.push(derived)
    dictionaries.push(
      @core.RealDictionary::new(
        tf.count_dict,
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name=tf.derived_entity),
          ),
        ),
      ),
    )
    match tf.sum_dict {
      Some(sd) =>
        dictionaries.push(
          @core.RealDictionary::new(
            sd,
            @core.ScalarType::Int,
            computation=Some(
              @core.ComputationSpec::Summation({
                record_name: tf.derived_entity,
                property_name: None,
                value_field: "ev_score",
                match_exp: None,
                attribute_query: ["ev_score"],
                callback_name: None,
              }),
            ),
          ),
        )
      None => ()
    }
  }

  // Downstream Summation over EvA.seq_a
  dictionaries.push(
    @core.RealDictionary::new(
      "g_seq_a_sum",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Summation({
          record_name: "EvA",
          property_name: None,
          value_field: "seq_a",
          match_exp: None,
          attribute_query: ["seq_a"],
          callback_name: None,
        }),
      ),
    ),
  )

  let rel_b_org = @core.Relation::new(
    name=Some("EvBOrg"),
    source="EvB",
    source_property="org",
    target="EvOrg",
    target_property="bs",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_ab = @core.Relation::new(
    name=Some("EvRelAB"),
    source="EvA",
    source_property="links",
    target="EvB",
    target_property="links",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let cond_a = @core.Conditions::single(
    @core.Condition::new(
      "check_eva_exists",
      handler_name=Some("check_eva_exists"),
    ),
  )
  let cond_b = @core.Conditions::single(
    @core.Condition::new(
      "check_evb_exists",
      handler_name=Some("check_evb_exists"),
    ),
  )
  let payload_a = @core.Payload::new([
    @core.PayloadItem::new(
      "target_id",
      @core.PayloadItemType::EntityRef("EvA"),
      is_ref=true,
      required=true,
    ),
  ])
  let payload_b = @core.Payload::new([
    @core.PayloadItem::new(
      "target_id",
      @core.PayloadItemType::EntityRef("EvB"),
      is_ref=true,
      required=true,
    ),
  ])
  let interactions : Array[@core.Interaction] = [
    @core.Interaction::new(
      name="EvIxA0",
      action=@core.Action::new("evIxA0"),
      payload=Some(payload_a),
      conditions=Some(cond_a),
    ),
    @core.Interaction::new(
      name="EvIxA1",
      action=@core.Action::new("evIxA1"),
      payload=Some(payload_a),
      conditions=Some(cond_a),
    ),
    @core.Interaction::new(
      name="EvIxB0",
      action=@core.Action::new("evIxB0"),
      payload=Some(payload_b),
      conditions=Some(cond_b),
    ),
    @core.Interaction::new(
      name="EvIxPlain",
      action=@core.Action::new("evIxPlain"),
    ),
    @core.Interaction::new(
      name="EvIxAbort",
      action=@core.Action::new("evIxAbort"),
    ),
  ]

  @core.Schema::new(
    entities~,
    relations=[rel_b_org, rel_ab],
    dictionaries~,
    interactions~,
  )
}

///|
fn build_event_fuzz_callbacks(
  decls : EventFuzzDecls,
) -> @computations.ComputationCallbacks {
  let cbs = @computations.ComputationCallbacks::new()
  cbs.register_state_value("ev_sm_counter", fn(prev_val, _ev) {
    match comp_fuzz_sql_int_opt(prev_val) {
      Some(n) => @driver.SqlValue::Int(n + 1L)
      None => @driver.SqlValue::Int(1L)
    }
  })
  for tf in decls.transforms {
    let tf_desc = tf
    cbs.register_transform_event(tf_desc.cb_name, fn(_ctx, ev) {
      let rec_opt = match ev.record {
        Some(r) => Some(r)
        None => ev.old_record
      }
      let (src_label, ev_score, row_kind) = match rec_opt {
        Some(rec) =>
          if tf_desc.is_link_family {
            let sid = comp_fuzz_sql_text(rec.get("source_id"))
            let tid = comp_fuzz_sql_text(rec.get("target_id"))
            (sid + ">" + tid, 1L, "")
          } else if tf_desc.is_interaction_family {
            let ixn = comp_fuzz_sql_text(rec.get("interaction_name"))
            if ixn != "EvIxA0" && ixn != "EvIxPlain" {
              return []
            }
            (ixn, 5L, "")
          } else {
            (
              comp_fuzz_sql_text(rec.get("label")),
              comp_fuzz_sql_int_opt(rec.get("score")).unwrap_or(0L),
              comp_fuzz_sql_text(rec.get("kind")),
            )
          }
        None => ("", 0L, "")
      }
      if tf_desc.skip_on_cold && row_kind == "cold" {
        return []
      }
      if tf_desc.array_return {
        [
          @computations.TransformRowOutput::entity(
            Map([
              ("src_label", @driver.SqlValue::Text(src_label)),
              ("via", @driver.SqlValue::Text("a")),
              ("ev_score", @driver.SqlValue::Int(ev_score)),
            ]),
          ),
          @computations.TransformRowOutput::entity(
            Map([
              ("src_label", @driver.SqlValue::Text(src_label)),
              ("via", @driver.SqlValue::Text("b")),
              ("ev_score", @driver.SqlValue::Int(ev_score + 1L)),
            ]),
          ),
        ]
      } else {
        [
          @computations.TransformRowOutput::entity(
            Map([
              ("src_label", @driver.SqlValue::Text(src_label)),
              ("via", @driver.SqlValue::Text("single")),
              ("ev_score", @driver.SqlValue::Int(ev_score)),
            ]),
          ),
        ]
      }
    })
  }
  cbs
}

///|
fn EventFuzzModel::new(decls : EventFuzzDecls) -> EventFuzzModel {
  let sm_prop_state : Map[String, Map[String, String]] = Map([])
  let sm_prop_val_str : Map[String, Map[String, String]] = Map([])
  let sm_prop_val_int : Map[String, Map[String, Int64]] = Map([])
  let sm_global_state : Map[String, String] = Map([])
  let sm_global_val_str : Map[String, String] = Map([])
  let sm_global_val_int : Map[String, Int64] = Map([])
  for sm in decls.sms {
    if sm.is_global {
      sm_global_state.set(sm.cell, sm.initial_state)
      match sm.flavor {
        EvSmFlavor::Name => sm_global_val_str.set(sm.cell, sm.initial_state)
        EvSmFlavor::Counter => sm_global_val_int.set(sm.cell, 1L)
      }
    } else {
      sm_prop_state.set(sm.cell, Map([]))
      sm_prop_val_str.set(sm.cell, Map([]))
      sm_prop_val_int.set(sm.cell, Map([]))
    }
  }
  let seq_values : Map[String, Map[String, Int64?]] = Map([])
  for seq in decls.seqs {
    seq_values.set(seq.name, Map([]))
  }
  let tf_outputs : Map[String, Array[(String, String, Int64)]] = Map([])
  for tf in decls.transforms {
    tf_outputs.set(tf.cell, [])
  }
  {
    decls,
    orgs: Map([]),
    rows_a: Map([]),
    rows_b: Map([]),
    links: Map([]),
    sm_prop_state,
    sm_prop_val_str,
    sm_prop_val_int,
    sm_global_state,
    sm_global_val_str,
    sm_global_val_int,
    seq_counters: Map([]),
    seq_values,
    tf_outputs,
  }
}

///|
fn ev_model_trigger_matches(
  t : EvTriggerKind,
  ev : EvModelEvent,
  host_entity : String,
) -> Bool {
  match t {
    EvTriggerKind::Interaction(ix_name) =>
      ev.record_name == @core.interaction_event_entity_name &&
      ev.kind == @core.MutationEventKind::Create &&
      ev.interaction_name == ix_name
    EvTriggerKind::HostCreate(hot_only) =>
      ev.record_name == host_entity &&
      ev.kind == @core.MutationEventKind::Create &&
      (!hot_only || ev.row_kind == "hot")
    EvTriggerKind::HostUpdate(hot_only) =>
      ev.record_name == host_entity &&
      ev.kind == @core.MutationEventKind::Update &&
      ev.changed_keys.contains("kind") &&
      (!hot_only || ev.row_kind == "hot")
    EvTriggerKind::HostDelete =>
      ev.record_name == host_entity &&
      ev.kind == @core.MutationEventKind::Delete
    EvTriggerKind::LinkCreate =>
      ev.record_name == "EvRelAB" && ev.kind == @core.MutationEventKind::Create
    EvTriggerKind::LinkDelete =>
      ev.record_name == "EvRelAB" && ev.kind == @core.MutationEventKind::Delete
  }
}

///|
fn EventFuzzModel::fold_event(self : EventFuzzModel, ev : EvModelEvent) -> Unit {
  // 1. Fold StateMachines
  for sm in self.decls.sms {
    if sm.is_global {
      let cur_state = self.sm_global_state
        .get(sm.cell)
        .unwrap_or(sm.initial_state)
      for tr in sm.transfers {
        if tr.current != cur_state {
          continue
        }
        if !ev_model_trigger_matches(tr.trigger, ev, sm.host_entity) {
          continue
        }
        self.sm_global_state.set(sm.cell, tr.next)
        match sm.flavor {
          EvSmFlavor::Name => self.sm_global_val_str.set(sm.cell, tr.next)
          EvSmFlavor::Counter => {
            let prev = self.sm_global_val_int.get(sm.cell).unwrap_or(1L)
            self.sm_global_val_int.set(sm.cell, prev + 1L)
          }
        }
        break
      }
    } else {
      let states = self.sm_prop_state.get(sm.cell).unwrap()
      let val_strs = self.sm_prop_val_str.get(sm.cell).unwrap()
      let val_ints = self.sm_prop_val_int.get(sm.cell).unwrap()
      for tr in sm.transfers {
        if !ev_model_trigger_matches(tr.trigger, ev, sm.host_entity) {
          continue
        }
        let target_id = match tr.trigger {
          EvTriggerKind::Interaction(_) => ev.payload_target_id
          EvTriggerKind::LinkCreate | EvTriggerKind::LinkDelete =>
            if sm.host_entity == "EvA" {
              ev.source_id
            } else {
              ev.target_id
            }
          _ => ev.record_id
        }
        match states.get(target_id) {
          None => continue
          Some(cur_st) =>
            if cur_st == tr.current {
              states.set(target_id, tr.next)
              match sm.flavor {
                EvSmFlavor::Name => val_strs.set(target_id, tr.next)
                EvSmFlavor::Counter => {
                  let prev = val_ints.get(target_id).unwrap_or(1L)
                  val_ints.set(target_id, prev + 1L)
                }
              }
              break
            }
        }
      }
    }
  }

  // 2. Fold EventTrack Transforms (deduplicated: at most ONE fire per (transform, event)!)
  for tf in self.decls.transforms {
    let mut hit = false
    for dep in tf.deps {
      if ev_model_trigger_matches(dep, ev, tf.host_entity) {
        hit = true
        break
      }
    }
    if !hit {
      continue
    }
    if tf.skip_on_cold &&
      !tf.is_link_family &&
      !tf.is_interaction_family &&
      ev.row_kind == "cold" {
      continue
    }
    let (src_label, ev_score) = if tf.is_link_family {
      (ev.source_id + ">" + ev.target_id, 1L)
    } else if tf.is_interaction_family {
      (ev.interaction_name, 5L)
    } else {
      (ev.label, ev.score)
    }
    let out = self.tf_outputs.get(tf.cell).unwrap()
    if tf.array_return {
      out.push((src_label, "a", ev_score))
      out.push((src_label, "b", ev_score + 1L))
    } else {
      out.push((src_label, "single", ev_score))
    }
  }
}

///|
fn ev_seq_matches_row(seq : EvSeqDesc, row : EvBaseRow) -> Bool {
  match seq.match_mode {
    1 => row.kind == "hot"
    2 => row.score >= 30L
    _ => true
  }
}

///|
fn ev_seq_scope_key(seq : EvSeqDesc, row : EvBaseRow) -> String {
  if seq.use_ref_org {
    seq.name + "|org=" + row.org_id + "|kind=" + row.kind
  } else if seq.use_tier {
    seq.name + "|region=" + row.region + "|tier=" + row.tier
  } else {
    seq.name + "|region=" + row.region
  }
}

///|
fn EventFuzzModel::register_create(
  self : EventFuzzModel,
  entity : String,
  row : EvBaseRow,
) -> Unit {
  if entity == "EvA" {
    self.rows_a.set(row.id, row)
  } else {
    self.rows_b.set(row.id, row)
  }
  // Phase A: allocate ScopedSequence (if matching match_exp) & initialize property StateMachines
  for seq in self.decls.seqs {
    if seq.host_entity != entity {
      continue
    }
    let vals = self.seq_values.get(seq.name).unwrap()
    if ev_seq_matches_row(seq, row) {
      let sk = ev_seq_scope_key(seq, row)
      let next_val = match self.seq_counters.get(sk) {
        Some(prev) => prev + seq.step
        None => seq.initial_value
      }
      self.seq_counters.set(sk, next_val)
      vals.set(row.id, Some(next_val))
    } else {
      vals.set(row.id, None)
    }
  }
  for sm in self.decls.sms {
    if sm.is_global || sm.host_entity != entity {
      continue
    }
    self.sm_prop_state.get(sm.cell).unwrap().set(row.id, sm.initial_state)
    match sm.flavor {
      EvSmFlavor::Name =>
        self.sm_prop_val_str.get(sm.cell).unwrap().set(row.id, sm.initial_state)
      EvSmFlavor::Counter =>
        self.sm_prop_val_int.get(sm.cell).unwrap().set(row.id, 1L)
    }
  }
  // Phase B: fold Create event
  self.fold_event({
    kind: @core.MutationEventKind::Create,
    record_name: entity,
    record_id: row.id,
    changed_keys: [],
    interaction_name: "",
    payload_target_id: "",
    label: row.label,
    row_kind: row.kind,
    score: row.score,
    source_id: "",
    target_id: "",
  })
}

///|
fn EventFuzzModel::register_update(
  self : EventFuzzModel,
  entity : String,
  id : String,
  new_label : String?,
  new_kind : String?,
  new_score : Int64?,
) -> Unit {
  let row_opt = if entity == "EvA" {
    self.rows_a.get(id)
  } else {
    self.rows_b.get(id)
  }
  let row = match row_opt {
    Some(r) => r
    None => return
  }
  let changed : Array[String] = []
  match new_label {
    Some(v) =>
      if row.label != v {
        row.label = v
        changed.push("label")
      }
    None => ()
  }
  match new_kind {
    Some(v) =>
      if row.kind != v {
        row.kind = v
        changed.push("kind")
      }
    None => ()
  }
  match new_score {
    Some(v) =>
      if row.score != v {
        row.score = v
        changed.push("score")
      }
    None => ()
  }
  self.fold_event({
    kind: @core.MutationEventKind::Update,
    record_name: entity,
    record_id: id,
    changed_keys: changed,
    interaction_name: "",
    payload_target_id: "",
    label: row.label,
    row_kind: row.kind,
    score: row.score,
    source_id: "",
    target_id: "",
  })
}

///|
fn EventFuzzModel::register_delete(
  self : EventFuzzModel,
  entity : String,
  id : String,
) -> Unit {
  let row_opt = if entity == "EvA" {
    self.rows_a.get(id)
  } else {
    self.rows_b.get(id)
  }
  let row = match row_opt {
    Some(r) => r
    None => return
  }
  // Remove host row & property SM/sequence state BEFORE folding events so deleted host skips link-delete SM transitions
  if entity == "EvA" {
    self.rows_a.remove(id)
  } else {
    self.rows_b.remove(id)
  }
  for sm in self.decls.sms {
    if sm.is_global || sm.host_entity != entity {
      continue
    }
    self.sm_prop_state.get(sm.cell).unwrap().remove(id)
    self.sm_prop_val_str.get(sm.cell).unwrap().remove(id)
    self.sm_prop_val_int.get(sm.cell).unwrap().remove(id)
  }
  for seq in self.decls.seqs {
    if seq.host_entity != entity {
      continue
    }
    self.seq_values.get(seq.name).unwrap().remove(id)
  }

  // Cascade link deletes in sorted `link_id` order (matches ERStorage::delete_in_tx_with_ledger)
  let dying_links : Array[(String, String, String)] = []
  self.links.each(fn(lid, endpoints) {
    let touches = if entity == "EvA" {
      endpoints.0 == id
    } else {
      endpoints.1 == id
    }
    if touches {
      dying_links.push((lid, endpoints.0, endpoints.1))
    }
  })
  dying_links.sort_by(fn(a, b) { a.0.compare(b.0) })
  for item in dying_links {
    let (lid, sid, tid) = item
    self.links.remove(lid)
    self.fold_event({
      kind: @core.MutationEventKind::Delete,
      record_name: "EvRelAB",
      record_id: lid,
      changed_keys: [],
      interaction_name: "",
      payload_target_id: "",
      label: "",
      row_kind: "",
      score: 0L,
      source_id: sid,
      target_id: tid,
    })
  }
  self.fold_event({
    kind: @core.MutationEventKind::Delete,
    record_name: entity,
    record_id: id,
    changed_keys: [],
    interaction_name: "",
    payload_target_id: "",
    label: row.label,
    row_kind: row.kind,
    score: row.score,
    source_id: "",
    target_id: "",
  })
}

///|
fn EventFuzzModel::register_link_create(
  self : EventFuzzModel,
  link_id : String,
  source_id : String,
  target_id : String,
) -> Unit {
  self.links.set(link_id, (source_id, target_id))
  self.fold_event({
    kind: @core.MutationEventKind::Create,
    record_name: "EvRelAB",
    record_id: link_id,
    changed_keys: [],
    interaction_name: "",
    payload_target_id: "",
    label: "",
    row_kind: "",
    score: 0L,
    source_id,
    target_id,
  })
}

///|
fn EventFuzzModel::register_link_delete(
  self : EventFuzzModel,
  link_id : String,
) -> Unit {
  match self.links.get(link_id) {
    None => ()
    Some((sid, tid)) => {
      self.links.remove(link_id)
      self.fold_event({
        kind: @core.MutationEventKind::Delete,
        record_name: "EvRelAB",
        record_id: link_id,
        changed_keys: [],
        interaction_name: "",
        payload_target_id: "",
        label: "",
        row_kind: "",
        score: 0L,
        source_id: sid,
        target_id: tid,
      })
    }
  }
}

///|
fn EventFuzzModel::register_dispatch(
  self : EventFuzzModel,
  interaction_name : String,
  payload_target_id : String,
) -> Unit {
  self.fold_event({
    kind: @core.MutationEventKind::Create,
    record_name: @core.interaction_event_entity_name,
    record_id: "",
    changed_keys: [],
    interaction_name,
    payload_target_id,
    label: "",
    row_kind: "",
    score: 0L,
    source_id: "",
    target_id: "",
  })
}

///|
async fn assert_event_model_reconciled(
  ctrl : @runtime.Controller,
  drv : &@driver.DatabaseDriver,
  model : EventFuzzModel,
  fault : EventFuzzFault,
  step_ctx : String,
) -> Unit raise Error {
  let rows_a = ctrl.find_records("EvA")
  let rows_b = ctrl.find_records("EvB")
  let links = ctrl.find_relations("EvRelAB")
  let dicts = fetch_dict_map(drv)
  let mismatches : Array[String] = []

  // 1. Self-verify base rows & links against model
  if rows_a.length() != model.rows_a.length() {
    mismatches.push(
      "EvA.count: db=" +
      rows_a.length().to_string() +
      " model=" +
      model.rows_a.length().to_string(),
    )
  }
  if rows_b.length() != model.rows_b.length() {
    mismatches.push(
      "EvB.count: db=" +
      rows_b.length().to_string() +
      " model=" +
      model.rows_b.length().to_string(),
    )
  }
  if links.length() != model.links.length() {
    mismatches.push(
      "EvRelAB.count: db=" +
      links.length().to_string() +
      " model=" +
      model.links.length().to_string(),
    )
  }

  let a_by_id : Map[String, @storage.Record] = Map([])
  for r in rows_a {
    let rid = r.id().unwrap_or("")
    a_by_id.set(rid, r)
    match model.rows_a.get(rid) {
      None => mismatches.push("EvA[" + rid + "] missing in model")
      Some(mr) =>
        if comp_fuzz_sql_text(r.get("label")) != mr.label ||
          comp_fuzz_sql_text(r.get("kind")) != mr.kind ||
          comp_fuzz_sql_int_opt(r.get("score")).unwrap_or(-999L) != mr.score {
          mismatches.push("EvA[" + rid + "] base fields diverge from model")
        }
    }
  }
  let b_by_id : Map[String, @storage.Record] = Map([])
  for r in rows_b {
    let rid = r.id().unwrap_or("")
    b_by_id.set(rid, r)
    match model.rows_b.get(rid) {
      None => mismatches.push("EvB[" + rid + "] missing in model")
      Some(mr) =>
        if comp_fuzz_sql_text(r.get("label")) != mr.label ||
          comp_fuzz_sql_text(r.get("kind")) != mr.kind ||
          comp_fuzz_sql_int_opt(r.get("score")).unwrap_or(-999L) != mr.score {
          mismatches.push("EvB[" + rid + "] base fields diverge from model")
        }
    }
  }

  // 2. Reconcile all StateMachines (Property & Global, Name & Counter flavors)
  for sm in model.decls.sms {
    if sm.is_global {
      let mut actual = dicts.get(sm.prop_or_dict)
      let expected = match sm.flavor {
        EvSmFlavor::Name =>
          @driver.SqlValue::Text(
            model.sm_global_val_str.get(sm.cell).unwrap_or(sm.initial_state),
          )
        EvSmFlavor::Counter =>
          @driver.SqlValue::Int(
            model.sm_global_val_int.get(sm.cell).unwrap_or(1L),
          )
      }
      if fault is EventFuzzFault::CorruptMissingTransition &&
        sm.flavor is EvSmFlavor::Name {
        actual = Some(@driver.SqlValue::Text(sm.initial_state))
      } else if fault is EventFuzzFault::CorruptStaleCounterState &&
        sm.flavor is EvSmFlavor::Counter {
        actual = Some(@driver.SqlValue::Int(1L))
      }
      if !comp_fuzz_sql_eq(actual, Some(expected)) {
        mismatches.push(
          sm.cell +
          ": actual=" +
          comp_fuzz_sql_fmt(actual) +
          " model=" +
          comp_fuzz_sql_fmt(Some(expected)),
        )
      }
    } else {
      let host_map = if sm.host_entity == "EvA" { a_by_id } else { b_by_id }
      let exp_strs = model.sm_prop_val_str.get(sm.cell).unwrap()
      let exp_ints = model.sm_prop_val_int.get(sm.cell).unwrap()
      host_map.each(fn(rid, rec) {
        let mut actual = rec.get(sm.prop_or_dict)
        let expected = match sm.flavor {
          EvSmFlavor::Name =>
            @driver.SqlValue::Text(
              exp_strs.get(rid).unwrap_or(sm.initial_state),
            )
          EvSmFlavor::Counter =>
            @driver.SqlValue::Int(exp_ints.get(rid).unwrap_or(1L))
        }
        if fault is EventFuzzFault::CorruptMissingTransition &&
          sm.flavor is EvSmFlavor::Name {
          actual = Some(@driver.SqlValue::Text(sm.initial_state))
        } else if fault is EventFuzzFault::CorruptStaleCounterState &&
          sm.flavor is EvSmFlavor::Counter {
          actual = Some(@driver.SqlValue::Int(1L))
        }
        if !comp_fuzz_sql_eq(actual, Some(expected)) {
          mismatches.push(
            sm.cell +
            "[" +
            rid +
            "]: actual=" +
            comp_fuzz_sql_fmt(actual) +
            " model=" +
            comp_fuzz_sql_fmt(Some(expected)),
          )
        }
      })
    }
  }

  // 3. Reconcile all ScopedSequence allocations & downstream g_seq_a_sum
  let mut ref_seq_a_sum : Int64 = 0L
  for seq in model.decls.seqs {
    let host_map = if seq.host_entity == "EvA" { a_by_id } else { b_by_id }
    let exp_map = model.seq_values.get(seq.name).unwrap()
    host_map.each(fn(rid, rec) {
      let mut actual = rec.get(seq.prop_name)
      let exp_opt = exp_map.get(rid).unwrap_or(None)
      let expected : @driver.SqlValue = match exp_opt {
        Some(n) => {
          if seq.name == "ev_seq_a" {
            ref_seq_a_sum = ref_seq_a_sum + n
          }
          @driver.SqlValue::Int(n)
        }
        None => @driver.SqlValue::Null
      }
      if fault is EventFuzzFault::CorruptSequenceCollision {
        match actual {
          Some(@driver.SqlValue::Int(n)) =>
            actual = Some(@driver.SqlValue::Int(n + 1L))
          _ => ()
        }
      } else if fault is EventFuzzFault::CorruptSequenceMatchExpBurn {
        match actual {
          None | Some(@driver.SqlValue::Null) =>
            actual = Some(@driver.SqlValue::Int(999L))
          _ => ()
        }
      }
      if !comp_fuzz_sql_eq(actual, Some(expected)) {
        mismatches.push(
          "seq:" +
          seq.host_entity +
          "[" +
          rid +
          "]." +
          seq.prop_name +
          ": actual=" +
          comp_fuzz_sql_fmt(actual) +
          " model=" +
          comp_fuzz_sql_fmt(Some(expected)),
        )
      }
    })
  }
  let act_seq_a_sum = dicts.get("g_seq_a_sum")
  if !comp_fuzz_sql_eq(
      act_seq_a_sum,
      Some(@driver.SqlValue::Int(ref_seq_a_sum)),
    ) {
    mismatches.push(
      "dict.g_seq_a_sum: actual=" +
      comp_fuzz_sql_fmt(act_seq_a_sum) +
      " model=Int(" +
      ref_seq_a_sum.to_string() +
      ")",
    )
  }

  // 4. Reconcile all EventTrack Transform derived rows & chained Count / Summation
  for tf in model.decls.transforms {
    let db_rows = ctrl.find_records(tf.derived_entity)
    let act_tuples : Array[String] = []
    for r in db_rows {
      let sl = comp_fuzz_sql_text(r.get("src_label"))
      let via = comp_fuzz_sql_text(r.get("via"))
      let sc = comp_fuzz_sql_int_opt(r.get("ev_score")).unwrap_or(0L)
      act_tuples.push(sl + "|" + via + "|" + sc.to_string())
    }
    if fault is EventFuzzFault::CorruptDuplicateEventDepFire &&
      act_tuples.length() > 0 {
      act_tuples.push(act_tuples[0])
    }
    let exp_rows = model.tf_outputs.get(tf.cell).unwrap()
    let exp_tuples : Array[String] = []
    let mut exp_sum : Int64 = 0L
    for er in exp_rows {
      exp_tuples.push(er.0 + "|" + er.1 + "|" + er.2.to_string())
      exp_sum = exp_sum + er.2
    }
    let s_act = comp_fuzz_sort_strings(act_tuples)
    let s_exp = comp_fuzz_sort_strings(exp_tuples)
    if s_act != s_exp {
      mismatches.push(
        tf.cell +
        " multiset: actual=[" +
        s_act.join(", ") +
        "] model=[" +
        s_exp.join(", ") +
        "]",
      )
    }
    let mut act_cnt = dicts.get(tf.count_dict)
    if fault is EventFuzzFault::CorruptChainedCountDrift {
      match comp_fuzz_sql_int_opt(act_cnt) {
        Some(n) => act_cnt = Some(@driver.SqlValue::Int(n + 1L))
        None => ()
      }
    }
    let exp_cnt = exp_rows.length().to_int64()
    if !comp_fuzz_sql_eq(act_cnt, Some(@driver.SqlValue::Int(exp_cnt))) {
      mismatches.push(
        "dict." +
        tf.count_dict +
        ": actual=" +
        comp_fuzz_sql_fmt(act_cnt) +
        " model=Int(" +
        exp_cnt.to_string() +
        ")",
      )
    }
    match tf.sum_dict {
      Some(sd) => {
        let act_sum = dicts.get(sd)
        if !comp_fuzz_sql_eq(act_sum, Some(@driver.SqlValue::Int(exp_sum))) {
          mismatches.push(
            "dict." +
            sd +
            ": actual=" +
            comp_fuzz_sql_fmt(act_sum) +
            " model=Int(" +
            exp_sum.to_string() +
            ")",
          )
        }
      }
      None => ()
    }
  }

  if mismatches.length() > 0 {
    fail(step_ctx + " EVENT-ORACLE MISMATCH: " + mismatches.join(" | "))
  }
}

///|
async fn run_event_fuzz_seed(
  backend_name : String,
  seed : Int32,
  drv : &@driver.DatabaseDriver,
  fault : EventFuzzFault,
) -> Int32 raise Error {
  let rng = CompFuzzRng::new(seed)
  let decls = gen_event_fuzz_decls(rng)
  // Every seed executes 30..45 random steps (strictly within 30..60 requirement)
  let ops_count = 30 + rng.next_int(16)
  let schema = build_event_fuzz_schema(decls)
  let callbacks = build_event_fuzz_callbacks(decls)
  let registry = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let ctrl = @runtime.Controller::new(schema, drv, registry~)

  // Register payload-existence admission guard Conditions for EvIxA0/EvIxA1/EvIxB0
  ctrl.register_condition("check_eva_exists", async fn(cctx) {
    let tid = comp_fuzz_sql_text(cctx.interaction_ctx.payload.get("target_id"))
    if tid.length() == 0 {
      return false
    }
    cctx.find_one(
      "EvA",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    )
    is Some(_)
  })
  ctrl.register_condition("check_evb_exists", async fn(cctx) {
    let tid = comp_fuzz_sql_text(cctx.interaction_ctx.payload.get("target_id"))
    if tid.length() == 0 {
      return false
    }
    cctx.find_one(
      "EvB",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(tid)),
    )
    is Some(_)
  })

  // Rollback interaction: creates a matching EvA (would burn ScopedSequence, trigger HostCreate SM & Transform) then aborts!
  ctrl.register_action("EvIxAbort", async fn(wctx, ictx) {
    let region = comp_fuzz_sql_text(ictx.payload.get("region"))
    let tier = comp_fuzz_sql_text(ictx.payload.get("tier"))
    let _ = wctx.create_fact(
      "EvA",
      Map([
        ("label", @driver.SqlValue::Text("aborted_a")),
        ("kind", @driver.SqlValue::Text("hot")),
        (
          "region",
          @driver.SqlValue::Text(
            if region.length() > 0 {
              region
            } else {
              "us"
            },
          ),
        ),
        (
          "tier",
          @driver.SqlValue::Text(if tier.length() > 0 { tier } else { "pro" }),
        ),
        ("score", @driver.SqlValue::Int(99L)),
      ]),
    )
    raise @runtime.RuntimeError::ActionFailed(
      interaction="EvIxAbort",
      message="intentional rollback probe in event_computation_generative_fuzz",
    )
  })

  ctrl.setup()

  let model = EventFuzzModel::new(decls)
  let op_log : Array[String] = []
  let make_ctx = fn(step : Int32, label : String) -> String {
    "[" +
    backend_name +
    " event-comp-fuzz seed=" +
    seed.to_string() +
    " step=" +
    step.to_string() +
    " (" +
    label +
    ")] recent_ops=" +
    comp_fuzz_recent_ops(op_log, 8)
  }

  // Reconcile initial empty state right after setup
  assert_event_model_reconciled(
    ctrl,
    drv,
    model,
    fault,
    make_ctx(0, "after_setup"),
  )

  // Seed 2 Orgs so EvB RefScope always has valid targets
  let org_ids : Array[String] = []
  for oi = 0; oi < 2; oi = oi + 1 {
    let code = if oi == 0 { "ORG_US" } else { "ORG_EU" }
    let orec = ctrl
      .test_writer(@test_support.TestCap::mint())
      .create_fact("EvOrg", Map([("code", @driver.SqlValue::Text(code))]))
    let oid = orec.id().unwrap()
    org_ids.push(oid)
    model.orgs.set(oid, code)
  }

  let a_ids : Array[String] = []
  let b_ids : Array[String] = []
  let link_entries : Array[(String, String, String)] = [] // (link_id, a_id, b_id)

  let remove_str = fn(arr : Array[String], target : String) {
    let mut i = 0
    while i < arr.length() {
      if arr[i] == target {
        let _ = arr.remove(i)
      } else {
        i = i + 1
      }
    }
  }

  let regions = ["us", "eu", "ap"]
  let tiers = ["pro", "free"]
  let kinds = ["hot", "cold"]
  let score_pool : Array[Int64] = [5L, 15L, 30L, 60L, 95L]

  let mut executed : Int32 = 0
  for step = 1; step <= ops_count; step = step + 1 {
    let op_code = if step == 1 {
      0 // create EvA
    } else if step == 2 {
      1 // create EvB
    } else if step == 3 {
      6 // dispatch EvIxA0
    } else {
      rng.next_int(14)
    }

    let mut op_desc = "noop"
    if op_code == 0 ||
      (op_code == 2 && a_ids.length() < 4) ||
      a_ids.length() == 0 {
      // Create EvA (exercises ScopedSequence ScalarScope + match_exp + HostCreate SM + overlapping EventTrack Transform!)
      let lbl = "a_" + step.to_string()
      let kind = rng.pick(kinds)
      let region = rng.pick(regions)
      let tier = rng.pick(tiers)
      let use_default_score = rng.chance(1, 3)
      let score = if use_default_score { 7L } else { rng.pick(score_pool) }
      let fields : Map[String, @driver.SqlValue] = Map([
        ("label", @driver.SqlValue::Text(lbl)),
        ("kind", @driver.SqlValue::Text(kind)),
        ("region", @driver.SqlValue::Text(region)),
        ("tier", @driver.SqlValue::Text(tier)),
      ])
      if !use_default_score {
        fields.set("score", @driver.SqlValue::Int(score))
      }
      let created = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("EvA", fields)
      let aid = created.id().unwrap()
      a_ids.push(aid)
      model.register_create("EvA", {
        id: aid,
        label: lbl,
        kind,
        region,
        tier,
        org_id: "",
        score,
      })
      op_desc = "create_EvA(" +
        aid +
        "," +
        kind +
        "," +
        region +
        "/" +
        tier +
        ")"
      executed = executed + 1
    } else if op_code == 1 ||
      (op_code == 3 && b_ids.length() < 4) ||
      b_ids.length() == 0 {
      // Create EvB (exercises ScopedSequence RefScope+ScalarScope + HostCreate SM)
      let lbl = "b_" + step.to_string()
      let kind = rng.pick(kinds)
      let region = rng.pick(regions)
      let org_id = rng.pick(org_ids)
      let use_default_score = rng.chance(1, 3)
      let score = if use_default_score { 7L } else { rng.pick(score_pool) }
      let fields : Map[String, @driver.SqlValue] = Map([
        ("label", @driver.SqlValue::Text(lbl)),
        ("kind", @driver.SqlValue::Text(kind)),
        ("region", @driver.SqlValue::Text(region)),
        ("org", @driver.SqlValue::Text(org_id)),
      ])
      if !use_default_score {
        fields.set("score", @driver.SqlValue::Int(score))
      }
      let created = ctrl
        .test_writer(@test_support.TestCap::mint())
        .create_fact("EvB", fields)
      let bid = created.id().unwrap()
      b_ids.push(bid)
      model.register_create("EvB", {
        id: bid,
        label: lbl,
        kind,
        region,
        tier: "",
        org_id,
        score,
      })
      op_desc = "create_EvB(" + bid + "," + kind + ",org=" + org_id + ")"
      executed = executed + 1
    } else if op_code == 4 || op_code == 5 {
      // Update EvA or EvB (label/kind/score -> exercises HostUpdate SM & overlapping EventTrack Transform; ScopedSequence MUST remain immutable!)
      let is_a = rng.chance(1, 2)
      let target_id = if is_a { rng.pick(a_ids) } else { rng.pick(b_ids) }
      let entity = if is_a { "EvA" } else { "EvB" }
      let patch : Map[String, @driver.SqlValue] = Map([])
      let mut new_lbl : String? = None
      let mut new_kind : String? = None
      let mut new_score : Int64? = None
      if rng.chance(3, 4) {
        let k = rng.pick(kinds)
        patch.set("kind", @driver.SqlValue::Text(k))
        new_kind = Some(k)
      }
      if rng.chance(1, 2) {
        let l = "u_" + step.to_string()
        patch.set("label", @driver.SqlValue::Text(l))
        new_lbl = Some(l)
      }
      if rng.chance(1, 2) {
        let sc = rng.pick(score_pool)
        patch.set("score", @driver.SqlValue::Int(sc))
        new_score = Some(sc)
      }
      if patch.length() == 0 {
        let k = rng.pick(kinds)
        patch.set("kind", @driver.SqlValue::Text(k))
        new_kind = Some(k)
      }
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .update_fact(
          entity,
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(target_id)),
          patch,
        )
      model.register_update(entity, target_id, new_lbl, new_kind, new_score)
      op_desc = "update_" + entity + "(" + target_id + ")"
      executed = executed + 1
    } else if op_code == 6 || op_code == 7 {
      // Dispatch valid ref-payload interaction (EvIxA0, EvIxA1, or EvIxB0)
      let choice = rng.next_int(3)
      if choice < 2 {
        let ix = if choice == 0 { "EvIxA0" } else { "EvIxA1" }
        let aid = rng.pick(a_ids)
        let _ = ctrl.dispatch(
          ix,
          @runtime.InteractionContext::new(
            payload=Map([("target_id", @driver.SqlValue::Text(aid))]),
          ),
        )
        model.register_dispatch(ix, aid)
        op_desc = "dispatch(" + ix + "," + aid + ")"
      } else {
        let bid = rng.pick(b_ids)
        let _ = ctrl.dispatch(
          "EvIxB0",
          @runtime.InteractionContext::new(
            payload=Map([("target_id", @driver.SqlValue::Text(bid))]),
          ),
        )
        model.register_dispatch("EvIxB0", bid)
        op_desc = "dispatch(EvIxB0," + bid + ")"
      }
      executed = executed + 1
    } else if op_code == 8 {
      // Dispatch plain interaction (no payload)
      let _ = ctrl.dispatch("EvIxPlain", @runtime.InteractionContext::new())
      model.register_dispatch("EvIxPlain", "")
      op_desc = "dispatch(EvIxPlain)"
      executed = executed + 1
    } else if op_code == 9 {
      // Dispatch bogus ref -> Condition MUST reject with AdmissionDenied and ZERO events/transitions!
      let ix = rng.pick(["EvIxA0", "EvIxA1", "EvIxB0"])
      let bogus = "bogus_" + step.to_string()
      let mut denied = false
      try {
        let _ = ctrl.dispatch(
          ix,
          @runtime.InteractionContext::new(
            payload=Map([("target_id", @driver.SqlValue::Text(bogus))]),
          ),
        )
      } catch {
        @runtime.RuntimeError::AdmissionDenied(..) => denied = true
        err => raise err
      }
      assert_true(
        denied,
        msg=make_ctx(step, "bogus_ref") + " bogus ref was NOT rejected",
      )
      op_desc = "dispatch_bogus_denied(" + ix + ")"
      executed = executed + 1
    } else if op_code == 10 {
      // Create EvRelAB link (or if already exists, dispatch EvIxA1)
      let aid = rng.pick(a_ids)
      let bid = rng.pick(b_ids)
      let mut exists = false
      for le in link_entries {
        if le.1 == aid && le.2 == bid {
          exists = true
          break
        }
      }
      if !exists {
        let lrec = ctrl
          .test_writer(@test_support.TestCap::mint())
          .create_relation("EvRelAB", aid, bid)
        let lid = lrec.id().unwrap()
        link_entries.push((lid, aid, bid))
        model.register_link_create(lid, aid, bid)
        op_desc = "link_AB(" + aid + "->" + bid + ")"
      } else {
        let _ = ctrl.dispatch(
          "EvIxA1",
          @runtime.InteractionContext::new(
            payload=Map([("target_id", @driver.SqlValue::Text(aid))]),
          ),
        )
        model.register_dispatch("EvIxA1", aid)
        op_desc = "dispatch(EvIxA1," + aid + ")"
      }
      executed = executed + 1
    } else if op_code == 11 && link_entries.length() > 0 {
      // Delete EvRelAB link
      let idx = rng.next_int(link_entries.length())
      let (lid, aid, bid) = link_entries[idx]
      let _ = ctrl
        .test_writer(@test_support.TestCap::mint())
        .delete_relation("EvRelAB", aid, bid)
      let _ = link_entries.remove(idx)
      model.register_link_delete(lid)
      op_desc = "unlink_AB(" + aid + "->" + bid + ")"
      executed = executed + 1
    } else if op_code == 12 && (a_ids.length() > 1 || b_ids.length() > 1) {
      // Delete EvA or EvB (tests cascade LinkDelete + HostDelete folding!)
      let del_a = if a_ids.length() > 1 && b_ids.length() > 1 {
        rng.chance(1, 2)
      } else {
        a_ids.length() > 1
      }
      if del_a {
        let aid = rng.pick(a_ids)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "EvA",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(aid)),
          )
        remove_str(a_ids, aid)
        let mut j = 0
        while j < link_entries.length() {
          if link_entries[j].1 == aid {
            let _ = link_entries.remove(j)
          } else {
            j = j + 1
          }
        }
        model.register_delete("EvA", aid)
        op_desc = "delete_EvA(" + aid + ")"
      } else {
        let bid = rng.pick(b_ids)
        let _ = ctrl
          .test_writer(@test_support.TestCap::mint())
          .delete_fact(
            "EvB",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bid)),
          )
        remove_str(b_ids, bid)
        let mut j = 0
        while j < link_entries.length() {
          if link_entries[j].2 == bid {
            let _ = link_entries.remove(j)
          } else {
            j = j + 1
          }
        }
        model.register_delete("EvB", bid)
        op_desc = "delete_EvB(" + bid + ")"
      }
      executed = executed + 1
    } else {
      // Intentional transaction rollback via EvIxAbort (zero leaked sequence numbers, zero SM drift, zero Transform rows!)
      let region = rng.pick(regions)
      let tier = rng.pick(tiers)
      let mut aborted = false
      try {
        let _ = ctrl.dispatch(
          "EvIxAbort",
          @runtime.InteractionContext::new(
            payload=Map([
              ("region", @driver.SqlValue::Text(region)),
              ("tier", @driver.SqlValue::Text(tier)),
            ]),
          ),
        )
      } catch {
        @runtime.RuntimeError::ActionFailed(..) => aborted = true
        err => raise err
      }
      assert_true(
        aborted,
        msg=make_ctx(step, "abort_rollback") + " EvIxAbort must fail",
      )
      op_desc = "dispatch_abort_rollback(" + region + "/" + tier + ")"
      executed = executed + 1
    }

    op_log.push(step.to_string() + ":" + op_desc)
    assert_event_model_reconciled(
      ctrl,
      drv,
      model,
      fault,
      make_ctx(step, op_desc),
    )
  }

  executed
}

///|
async test "event_computation_generative_fuzz on SQLite (mulberry32, multi-node StateMachine name+counter + ScopedSequence + EventTrack Transform + rollback vs pure event-folding oracle)" {
  let seeds = comp_fuzz_seed_count()
  for seed = 1; seed <= seeds; seed = seed + 1 {
    let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
    defer @async.protect_from_cancel(async fn() { drv.close() })
    let executed = run_event_fuzz_seed(
      "sqlite",
      seed,
      drv,
      EventFuzzFault::NoFault,
    )
    assert_true(
      executed >= 25,
      msg="sqlite event-fuzz seed=" +
        seed.to_string() +
        " executed too few ops: " +
        executed.to_string(),
    )
  }
}

///|
async test "event_computation_generative_fuzz on PostgreSQL (mulberry32, multi-node StateMachine name+counter + ScopedSequence + EventTrack Transform + rollback vs pure event-folding oracle)" {
  let seeds = comp_fuzz_seed_count()
  @driver.with_isolated_pg_db("q04_event_fuzz", async fn(pg) {
    let drv : &@driver.DatabaseDriver = pg
    for seed = 1; seed <= seeds; seed = seed + 1 {
      comp_fuzz_reset_pg_schema(drv)
      let executed = run_event_fuzz_seed(
        "postgres",
        seed,
        drv,
        EventFuzzFault::NoFault,
      )
      assert_true(
        executed >= 25,
        msg="postgres event-fuzz seed=" +
          seed.to_string() +
          " executed too few ops: " +
          executed.to_string(),
      )
    }
  })
}

///|
async test "event_computation_generative_fuzz bad-truth sensitivity qualification (missing transition, stale counter state, duplicate event-dep fire, sequence collision, match_exp burn, chained count)" {
  let faults : Array[(String, EventFuzzFault)] = [
    ("corrupt_missing_transition", EventFuzzFault::CorruptMissingTransition),
    ("corrupt_stale_counter_state", EventFuzzFault::CorruptStaleCounterState),
    (
      "corrupt_duplicate_event_dep_fire",
      EventFuzzFault::CorruptDuplicateEventDepFire,
    ),
    ("corrupt_sequence_collision", EventFuzzFault::CorruptSequenceCollision),
    (
      "corrupt_sequence_match_exp_burn",
      EventFuzzFault::CorruptSequenceMatchExpBurn,
    ),
    ("corrupt_chained_count_drift", EventFuzzFault::CorruptChainedCountDrift),
  ]
  for entry in faults {
    let (fname, fault) = entry
    let mut caught = false
    let mut err_msg = ""
    for seed = 1; seed <= 8 && !caught; seed = seed + 1 {
      let drv : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
      try {
        let _ = run_event_fuzz_seed("sqlite-bad-truth", seed, drv, fault)
      } catch {
        err => {
          caught = true
          err_msg = err.to_string()
        }
      }
      drv.close()
    }
    assert_true(
      caught,
      msg="bad-truth fault '" +
        fname +
        "' was NOT caught by event_computation_generative_fuzz",
    )
    assert_true(
      err_msg.contains("seed=") && err_msg.contains("step="),
      msg="bad-truth fault '" +
        fname +
        "' error lacked seed=/step= context: " +
        err_msg,
    )
  }
}
