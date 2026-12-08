///|
/// White-box invariant test for Invariant #3 (Subscription-Relevance Symmetry)
/// and Invariant #2 (No Bare-Record Keys on Qualified `PropertyDep`), directly
/// comparing `collect_data_dep_sources` against `classify_data_dep_event_impact`
/// using the exact key-emission rules of `Scheduler::collect_event_source_keys`.

///|
fn wb_scheduler_event_keys(
  event : @storage.RecordMutationEvent,
) -> Array[String] {
  let keys : Array[String] = []
  let add = fn(k : String) -> Unit { if !keys.contains(k) { keys.push(k) } }
  add(event.record_name)
  add("entity:" + event.record_name)
  add("relation:" + event.record_name)
  if event.record_name == @runtime.real_dictionary_table_name {
    add("global:" + event.record_id)
    add("dict:" + event.record_id)
    add(event.record_id)
  }
  for k in event.changed_keys {
    add(event.record_name + "." + k)
    add("property:" + event.record_name + "." + k)
  }
  match event.kind {
    @core.MutationEventKind::Create =>
      match event.record {
        Some(rec) =>
          rec.fields.each(fn(k, _v) {
            add(event.record_name + "." + k)
            add("property:" + event.record_name + "." + k)
          })
        None => ()
      }
    @core.MutationEventKind::Delete =>
      match event.old_record {
        Some(rec) =>
          rec.fields.each(fn(k, _v) {
            add(event.record_name + "." + k)
            add("property:" + event.record_name + "." + k)
          })
        None => ()
      }
    _ => ()
  }
  keys
}

///|
fn wb_has_key_intersection(
  subscribed : Array[String],
  emitted : Array[String],
) -> Bool {
  for s in subscribed {
    if emitted.contains(s) {
      return true
    }
  }
  false
}

///|
test "[Q04-C1-D1] D-C12-01 subscription-relevance symmetry across DataDepSpec & attribute_query matrix" {
  let schema = @core.Schema::new(
    entities=[
      @core.Entity::new("SymCust", properties=[
        @core.Property::string("name"),
        @core.Property::string("noise", nullable=true),
      ]),
      @core.Entity::new("SymProfile", properties=[
        @core.Property::string("label"),
        @core.Property::string("noise", nullable=true),
      ]),
      @core.Entity::new("SymOrd", properties=[
        @core.Property::string("code"),
        @core.Property::boolean("active"),
        @core.Property::string("noise", nullable=true),
      ]),
      @core.Entity::filtered(
        "SymActiveOrd",
        base_entity="SymOrd",
        match_exp=@core.BoolExp::atom(
          "active",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @core.Entity::new("SymItem", properties=[
        @core.Property::string("sku"),
        @core.Property::string("noise", nullable=true),
      ]),
      @core.Entity::new("SymEmp", properties=[
        @core.Property::string("name"),
        @core.Property::int("grace"),
      ]),
      @core.Entity::new("SymBoard", properties=[@core.Property::string("title")]),
    ],
    relations=[
      @core.Relation::new(
        name=Some("SymOrdItem"),
        source="SymOrd",
        target="SymItem",
        source_property="items",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[
          @core.Property::int("qty"),
          @core.Property::string("memo", nullable=true),
        ],
      ),
      @core.Relation::filtered(
        name="SymBigOrdItem",
        base_relation="SymOrdItem",
        source="SymOrd",
        source_property="big_items",
        target="SymItem",
        target_property="big_orders",
        cardinality=@core.Cardinality::ManyToMany,
        match_exp=@core.BoolExp::atom(
          "qty",
          @core.MatchOp::Gte(Json::number(5.0)),
        ),
      ),
      @core.Relation::new(
        name=Some("SymOrdCust"),
        source="SymOrd",
        target="SymCust",
        source_property="customer",
        target_property="orders",
        cardinality=@core.Cardinality::ManyToOne,
      ),
      @core.Relation::filtered(
        name="SymActiveOrdCust",
        base_relation="SymOrdCust",
        source="SymOrd",
        source_property="active_customer",
        target="SymCust",
        target_property="active_orders",
        cardinality=@core.Cardinality::ManyToOne,
        match_exp=@core.BoolExp::atom(
          "source.active",
          @core.MatchOp::Eq(Json::boolean(true)),
        ),
      ),
      @core.Relation::new(
        name=Some("SymOrdProfile"),
        source="SymOrd",
        target="SymProfile",
        source_property="profile",
        target_property="order",
        cardinality=@core.Cardinality::OneToOne,
        properties=[@core.Property::string("kind", nullable=true)],
      ),
      @core.Relation::new(
        name=Some("SymRelA"),
        source="SymOrd",
        target="SymItem",
        source_property="items_a",
        target_property="orders_a",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      @core.Relation::new(
        name=Some("SymRelB"),
        source="SymOrd",
        target="SymItem",
        source_property="items_b",
        target_property="orders_b",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      @core.Relation::merged(
        name="SymMergedRel",
        input_relations=["SymRelA", "SymRelB"],
        source="SymOrd",
        source_property="all_items",
        target="SymItem",
        target_property="all_orders",
        cardinality=@core.Cardinality::ManyToMany,
      ),
      @core.Relation::new(
        name=Some("SymEmpMgr"),
        source="SymEmp",
        target="SymEmp",
        source_property="mgr",
        target_property="reports",
        cardinality=@core.Cardinality::ManyToOne,
      ),
    ],
  )
  let tm = @storage.EntityToTableMap::from_schema(schema)

  // Representative real ERStorage event shapes across all entities, views,
  // JoinTable relations, InlineForeignKey relations, FilteredRelation, MergedRelation,
  // and RealDictionary.
  let mk_ent = fn(id : String) {
    @storage.Record::new(fields=Map([("id", @driver.SqlValue::Text(id))]))
  }
  let mk_jt_link = fn(id : String) {
    @storage.Record::new(
      fields=Map([
        ("id", @driver.SqlValue::Text(id)),
        ("source_id", @driver.SqlValue::Text("o1")),
        ("target_id", @driver.SqlValue::Text("i1")),
      ]),
    )
  }
  let mk_ifk_link = fn() {
    // Exact shape of ERStorage's `make_inline_link_record(sid, tid)`: NO "id" field!
    @storage.Record::new(
      fields=Map([
        ("source_id", @driver.SqlValue::Text("o1")),
        ("target_id", @driver.SqlValue::Text("c1")),
      ]),
    )
  }
  let events : Array[@storage.RecordMutationEvent] = [
    // Entity events (SymOrd, SymCust, SymProfile, SymItem, SymEmp, SymActiveOrd)
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymOrd",
      record_id="o1",
      record=Some(mk_ent("o1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymOrd",
      record_id="o1",
      old_record=Some(mk_ent("o1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrd",
      record_id="o1",
      changed_keys=["code"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrd",
      record_id="o1",
      changed_keys=["customer"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrd",
      record_id="o1",
      changed_keys=["noise"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymActiveOrd",
      record_id="o1",
      record=Some(mk_ent("o1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymActiveOrd",
      record_id="o1",
      old_record=Some(mk_ent("o1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymActiveOrd",
      record_id="o1",
      changed_keys=["code"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymCust",
      record_id="c1",
      record=Some(mk_ent("c1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymCust",
      record_id="c1",
      old_record=Some(mk_ent("c1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymCust",
      record_id="c1",
      changed_keys=["name"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymProfile",
      record_id="p1",
      record=Some(mk_ent("p1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymProfile",
      record_id="p1",
      old_record=Some(mk_ent("p1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymProfile",
      record_id="p1",
      changed_keys=["label"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymItem",
      record_id="i1",
      record=Some(mk_ent("i1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymItem",
      record_id="i1",
      old_record=Some(mk_ent("i1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymItem",
      record_id="i1",
      changed_keys=["sku"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymEmp",
      record_id="e1",
      record=Some(mk_ent("e1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymEmp",
      record_id="e1",
      old_record=Some(mk_ent("e1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymEmp",
      record_id="e1",
      changed_keys=["mgr"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymEmp",
      record_id="e1",
      changed_keys=["grace"],
    ),
    // JoinTable relation events (SymOrdItem, SymBigOrdItem, SymOrdProfile, SymMergedRel)
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymOrdItem",
      record_id="l1",
      record=Some(mk_jt_link("l1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymOrdItem",
      record_id="l1",
      old_record=Some(mk_jt_link("l1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrdItem",
      record_id="l1",
      changed_keys=["qty"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrdItem",
      record_id="l1",
      changed_keys=["memo"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymBigOrdItem",
      record_id="l1",
      record=Some(mk_jt_link("l1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymBigOrdItem",
      record_id="l1",
      old_record=Some(mk_jt_link("l1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymOrdProfile",
      record_id="lp1",
      record=Some(mk_jt_link("lp1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymOrdProfile",
      record_id="lp1",
      old_record=Some(mk_jt_link("lp1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="SymOrdProfile",
      record_id="lp1",
      changed_keys=["kind"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymMergedRel",
      record_id="lm1",
      record=Some(mk_jt_link("lm1")),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymMergedRel",
      record_id="lm1",
      old_record=Some(mk_jt_link("lm1")),
    ),
    // InlineForeignKey relation events (SymOrdCust, SymActiveOrdCust)
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymOrdCust",
      record_id="o1:c1",
      record=Some(mk_ifk_link()),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymOrdCust",
      record_id="o1:c1",
      old_record=Some(mk_ifk_link()),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="SymActiveOrdCust",
      record_id="o1:c1",
      record=Some(mk_ifk_link()),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="SymActiveOrdCust",
      record_id="o1:c1",
      old_record=Some(mk_ifk_link()),
    ),
    // Dictionary event
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name=@runtime.real_dictionary_table_name,
      record_id="g_rate",
      changed_keys=["value"],
    ),
  ]

  let cases : Array[
    (
      String,
      @runtime.ComputationTarget,
      Array[@core.DataDepSpec],
      Array[String],
      Bool,
    ),
  ] = [
    (
      "Global PropertyDep JoinTable source.code",
      @runtime.ComputationTarget::Global("g1"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(property_path="SymOrdItem.source.code"),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep JoinTable target.sku",
      @runtime.ComputationTarget::Global("g2"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(property_path="SymOrdItem.target.sku"),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep JoinTable direct qty",
      @runtime.ComputationTarget::Global("g3"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(property_path="SymOrdItem.qty"),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep FilteredRelation-JoinTable source.code",
      @runtime.ComputationTarget::Global("g4"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(
            property_path="SymBigOrdItem.source.code",
          ),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep FilteredRelation-InlineFK target.name",
      @runtime.ComputationTarget::Global("g5"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(
            property_path="SymActiveOrdCust.target.name",
          ),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep FilteredEntity+JoinTable hop profile.label",
      @runtime.ComputationTarget::Global("g6"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(
            property_path="SymActiveOrd.profile.label",
          ),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep MergedRelation source.code",
      @runtime.ComputationTarget::Global("g7"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(
            property_path="SymMergedRel.source.code",
          ),
        ),
      ],
      [],
      true,
    ),
    (
      "Global PropertyDep Entity.items.&.qty link property",
      @runtime.ComputationTarget::Global("g8"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(property_path="SymOrd.items.&.qty"),
        ),
      ],
      [],
      true,
    ),
    (
      "Property scope qualified PropertyDep JoinTable source.code",
      @runtime.ComputationTarget::Property(entity="SymBoard", property="p1"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::PropertyDep(property_path="SymOrdItem.source.code"),
        ),
      ],
      [],
      true,
    ),
    (
      "Property scope self-ref host attribute_query mgr.grace",
      @runtime.ComputationTarget::Property(entity="SymEmp", property="p_mgr"),
      [],
      ["mgr.grace"],
      false,
    ),
    (
      "Property scope relation-hosted attribute_query source.code & target.sku",
      @runtime.ComputationTarget::Property(
        entity="SymOrdItem",
        property="p_rel",
      ),
      [],
      ["source.code", "target.sku"],
      false,
    ),
    (
      "Global RecordDep FilteredRelation-InlineFK target.name",
      @runtime.ComputationTarget::Global("g_rec"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::RecordDep(
            record_name="SymActiveOrdCust",
            attribute_query=["target.name"],
            match_exp=None,
          ),
        ),
      ],
      [],
      false,
    ),
    (
      "Global DictionaryDep g_rate",
      @runtime.ComputationTarget::Global("g_dict"),
      [
        @core.DataDepSpec::new(
          "x",
          @core.DataDepKind::DictionaryDep(dictionary_name="g_rate"),
        ),
      ],
      [],
      false,
    ),
  ]

  let bare_records : Array[String] = [
    "SymOrd", "SymCust", "SymProfile", "SymItem", "SymActiveOrd", "SymOrdItem", "SymBigOrdItem",
    "SymOrdCust", "SymActiveOrdCust", "SymOrdProfile", "SymMergedRel",
  ]

  for tc in cases {
    let (label, target, deps, aq, forbid_bare_records) = tc
    let subscribed = collect_data_dep_sources(target, Some(tm), deps, aq)
    if forbid_bare_records {
      for br in bare_records {
        if subscribed.contains(br) {
          fail(
            "Invariant #2 violation in [" +
            label +
            "]: subscribed contains bare record key '" +
            br +
            "' (causes spurious cycle with sibling derived properties); subscribed=[" +
            subscribed.join(",") +
            "]",
          )
        }
      }
    }
    let host_ent = match target {
      @runtime.ComputationTarget::Property(entity~, ..) => Some(entity)
      _ => None
    }
    for ev in events {
      let impact = classify_data_dep_event_impact(
        target,
        Some(tm),
        deps,
        aq,
        ev,
      )
      if impact == DataDepEventImpact::Irrelevant {
        continue
      }
      // Phase A in Scheduler directly initializes newly created Property host rows
      // without needing data_source_subscribers routing.
      let is_phase_a_host_create = match (host_ent, impact) {
        (Some(he), DataDepEventImpact::SingleHost(_)) =>
          ev.record_name == he && ev.kind == @core.MutationEventKind::Create
        _ => false
      }
      if is_phase_a_host_create {
        continue
      }
      let emitted = wb_scheduler_event_keys(ev)
      if !wb_has_key_intersection(subscribed, emitted) {
        let kind_str = match ev.kind {
          @core.MutationEventKind::Create => "Create"
          @core.MutationEventKind::Update => "Update"
          @core.MutationEventKind::Delete => "Delete"
          @core.MutationEventKind::Any => "Any"
        }
        fail(
          "Invariant #3 symmetry violation in [" +
          label +
          "]: event (" +
          ev.record_name +
          ", kind=" +
          kind_str +
          ", changed=[" +
          ev.changed_keys.join(",") +
          "]) classified non-Irrelevant but Scheduler keys [" +
          emitted.join(",") +
          "] do NOT intersect subscribed [" +
          subscribed.join(",") +
          "]",
        )
      }
    }
  }
}
