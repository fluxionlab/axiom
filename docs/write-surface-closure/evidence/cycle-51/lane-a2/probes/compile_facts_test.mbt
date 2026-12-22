// What `Schema::compile` accepts of the declarations the allowed set of a
// computation is derived from, and what the compiled schema answers for them.
// Copy to src/zz_compile_facts_test.mbt and run it alone (facts.sh).

///|
fn cf_trig(name : String) -> @core.ComputationSpec {
  @core.ComputationSpec::Custom(
    @core.CustomComputationSpec::new(name~, event_deps=[
      @core.EventDepSpec::new("on_trig", "Trig"),
    ]),
  )
}

///|
fn cf_machine(owned : Array[String]) -> @core.ComputationSpec {
  @core.ComputationSpec::RecordStateMachine(
    @core.RecordStateMachineSpec::new(
      state_property="status",
      owned_properties=owned,
      states=[@core.StateNodeSpec::new("open"), @core.StateNodeSpec::new("done")],
      initial_state="open",
      transfers=[],
    ),
  )
}

///|
fn cf_bind(
  target : @core.BindingTarget,
  spec : @core.ComputationSpec,
  id : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(id=Some(id), target~, spec~)
}

///|
fn cf_count(
  record : String,
  property : String,
  host_property : String,
  source_property : String,
) -> @core.ComputationBinding {
  @core.ComputationBinding::new(
    id=Some("count"),
    target=@core.BindingTarget::Property(record~, property~),
    spec=@core.ComputationSpec::Count(@core.CountSpec::new(record_name="Src")),
    join_key=Some(
      @core.JoinKeySpec::equi_join([
        @core.KeyEquiJoinPair::new(host_property~, source_property~),
      ]),
    ),
    auto_create_host=true,
  )
}

///|
/// `Base(code, p, status, total)` with the filtered entity `View`; `In1`/`In2`
/// merged into `Both`; the inline relation `BaseOwner` (`Base.owner`), the
/// join-table relation `Link(p)` with the filtered relation `LinkView`, and
/// `LinkA`/`LinkB` merged into `LinkBoth`; `Src(text, peer_id)`.
fn cf_compile(
  bindings : Array[@core.ComputationBinding],
  process~ : Bool = false,
  view_props~ : Array[@core.Property] = [],
) -> Result[@core.Schema, @core.SchemaError] {
  let props = fn() -> Array[@core.Property] {
    [
      @core.Property::string("code", nullable=true),
      @core.Property::string("p", nullable=true),
      @core.Property::string("status", nullable=true),
      @core.Property::int("total", nullable=true),
      @core.Property::int("attempt", nullable=true),
    ]
  }
  let unique = fn() -> Array[@core.UniqueConstraint] {
    [
      @core.UniqueConstraint::new("u_code", ["code"]),
      @core.UniqueConstraint::new("u_p", ["p"]),
      @core.UniqueConstraint::new("u_attempt", ["attempt"]),
    ]
  }
  let link = fn(name : String, sp : String, tp : String) -> @core.Relation {
    @core.Relation::new(
      name=Some(name),
      source="Base",
      source_property=sp,
      target="Peer",
      target_property=tp,
      cardinality=@core.Cardinality::ManyToMany,
      properties=[@core.Property::string("p", nullable=true)],
    )
  }
  try
    @core.Schema::compile([
      @core.SchemaModule::new(
        "compile_facts",
        entities=[
          @core.Entity::new("Trig", properties=[@core.Property::string("mode")]),
          @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
          @core.Entity::new("Src", properties=[
            @core.Property::string("text", nullable=true),
            @core.Property::int("number", nullable=true),
          ]),
          @core.Entity::new("Base", properties=props(), constraints=unique()),
          @core.Entity::filtered(
            "View",
            base_entity="Base",
            match_exp=@core.BoolExp::atom("code", @core.MatchOp::IsNotNull),
            properties=view_props,
          ),
          @core.Entity::new("In1", properties=props(), constraints=unique()),
          @core.Entity::new("In2", properties=props(), constraints=unique()),
          @core.Entity::merged("Both", input_entities=["In1", "In2"], common_properties=props()),
        ],
        relations=[
          @core.Relation::new(
            name=Some("BaseOwner"),
            source="Base",
            source_property="owner",
            target="Peer",
            target_property="bases",
            cardinality=@core.Cardinality::ManyToOne,
          ),
          link("Link", "links", "linked"),
          @core.Relation::filtered(
            name="LinkView",
            base_relation="Link",
            source="Base",
            source_property="view_links",
            target="Peer",
            target_property="view_linked",
            cardinality=@core.Cardinality::ManyToMany,
            match_exp=@core.BoolExp::atom("p", @core.MatchOp::IsNotNull),
          ),
          link("LinkA", "links_a", "linked_a"),
          link("LinkB", "links_b", "linked_b"),
          @core.Relation::merged(
            name="LinkBoth",
            input_relations=["LinkA", "LinkB"],
            source="Base",
            source_property="links_both",
            target="Peer",
            target_property="linked_both",
            cardinality=@core.Cardinality::ManyToMany,
            common_properties=[@core.Property::string("p", nullable=true)],
          ),
        ],
        external_processes=if process {
          [
            @core.ExternalProcessSpec::new(
              name="proc",
              host_entity="Base",
              attempt_fence_property="attempt",
              outbox_topic="proc",
            ),
          ]
        } else {
          []
        },
        computation_bindings=bindings,
      ),
    ]) |> Ok
  catch {
    err => Err(err)
  }
}

///|
test "compile facts" {
  let prop = fn(record : String, property : String) {
    @core.BindingTarget::Property(record~, property~)
  }
  let e = fn(name : String) { @core.BindingTarget::Entity(name) }
  let r = fn(name : String) { @core.BindingTarget::Relation(name) }
  let show = fn(
    label : String,
    result : Result[@core.Schema, @core.SchemaError],
    ask : Array[(String, String)],
  ) {
    let text = match result {
      Err(err) => "rejected: " + @debug.to_string(err).replace_all(old="\n", new="")
      Ok(s) =>
        "accepted" +
        ask
        .map(fn(q) {
          " derived(" + q.0 + "." + q.1 + ")=" + s.is_derived_field(q.0, q.1).to_string()
        })
        .join("")
    }
    println(label + " => " + text)
  }
  let whole = fn(target : @core.BindingTarget) { cf_bind(target, cf_trig("w"), "w") }
  let own = fn(target : @core.BindingTarget) { cf_bind(target, cf_trig("o"), "o") }
  show("control: no binding", cf_compile([]), [])
  show("Entity(View), Base.p owned", cf_compile([whole(e("View")), own(prop("Base", "p"))]), [("View", "p"), ("Base", "p")])
  show("Entity(Base), View.p owned", cf_compile([whole(e("Base")), own(prop("View", "p"))]), [("View", "p"), ("Base", "p")])
  show("Entity(View), Entity(Base)", cf_compile([whole(e("View")), own(e("Base"))]), [])
  show("Entity(View) alone", cf_compile([whole(e("View"))]), [])
  show("Entity(Both), In1.p owned", cf_compile([whole(e("Both")), own(prop("In1", "p"))]), [("Both", "p"), ("In1", "p"), ("In2", "p")])
  show("Entity(In1), Both.p owned", cf_compile([whole(e("In1")), own(prop("Both", "p"))]), [("Both", "p"), ("In1", "p"), ("In2", "p")])
  show("Entity(Both), Entity(In1)", cf_compile([whole(e("Both")), own(e("In1"))]), [])
  show("Relation(LinkView), Link.p owned", cf_compile([whole(r("LinkView")), own(prop("Link", "p"))]), [("LinkView", "p"), ("Link", "p")])
  show("Relation(LinkBoth), LinkA.p owned", cf_compile([whole(r("LinkBoth")), own(prop("LinkA", "p"))]), [("LinkBoth", "p"), ("LinkA", "p"), ("LinkB", "p")])
  show("Relation(LinkA), LinkBoth.p owned", cf_compile([whole(r("LinkA")), own(prop("LinkBoth", "p"))]), [("LinkBoth", "p"), ("LinkA", "p"), ("LinkB", "p")])
  show("Relation(BaseOwner)", cf_compile([whole(r("BaseOwner"))]), [])
  show("Property(Base.owner), the foreign key", cf_compile([own(prop("Base", "owner"))]), [])
  show("Properties(Base.[p,owner])", cf_compile([own(@core.BindingTarget::Properties(record="Base", properties=["p", "owner"]))]), [])
  show("Property(Base.id)", cf_compile([own(prop("Base", "id"))]), [])
  show("machine owns the foreign key", cf_compile([cf_bind(prop("Base", "status"), cf_machine(["owner"]), "m")]), [("Base", "owner")])
  show("machine owns an undeclared column", cf_compile([cf_bind(prop("Base", "status"), cf_machine(["nope"]), "m")]), [])
  show("machine owns a column another binding owns", cf_compile([cf_bind(prop("Base", "status"), cf_machine(["p"]), "m"), own(prop("Base", "p"))]), [])
  show("machine owns a column a view binding owns", cf_compile([cf_bind(prop("Base", "status"), cf_machine(["p"]), "m"), own(prop("View", "p"))]), [("Base", "p")])
  show("machine owns the fence of a process", cf_compile([cf_bind(prop("Base", "status"), cf_machine(["attempt"]), "m")], process=true), [("Base", "attempt")])
  show("Property(Base.attempt), the fence of a process", cf_compile([own(prop("Base", "attempt"))], process=true), [("Base", "attempt")])
  show("Property(View.p) and Property(Base.p)", cf_compile([whole(prop("View", "p")), own(prop("Base", "p"))]), [("Base", "p")])
  show("Property(Both.p) and Property(In1.p)", cf_compile([whole(prop("Both", "p")), own(prop("In1", "p"))]), [("In1", "p")])
  show("auto host: Base.total by code", cf_compile([cf_count("Base", "total", "code", "text")]), [("Base", "total")])
  show("auto host: Base.total by its own column", cf_compile([cf_count("Base", "total", "total", "number")]), [])
  show("auto host: View.total by code", cf_compile([cf_count("View", "total", "code", "text")]), [("View", "total")])
  show("auto host: In1.total by code", cf_compile([cf_count("In1", "total", "code", "text")]), [("In1", "total")])
  show("auto host: Both.total by code", cf_compile([cf_count("Both", "total", "code", "text")]), [("Both", "total")])
  show("auto host: Base.total by p, Base.p owned", cf_compile([cf_count("Base", "total", "p", "text"), own(prop("Base", "p"))]), [("Base", "p")])
  show("auto host: Base.total by p, View.p owned", cf_compile([cf_count("Base", "total", "p", "text"), own(prop("View", "p"))]), [("Base", "p")])
  show("auto host: View.total by p, Base.p owned", cf_compile([cf_count("View", "total", "p", "text"), own(prop("Base", "p"))]), [("View", "p"), ("Base", "p")])
  show("auto host: Base.total by attempt, the fence", cf_compile([cf_count("Base", "total", "attempt", "number")], process=true), [("Base", "attempt")])
  show("auto host: Base.total by id", cf_compile([cf_count("Base", "total", "id", "text")]), [])
  // The filtered entity declares columns of its own name for the base's.
  let view_props = [@core.Property::string("p", nullable=true), @core.Property::int("total", nullable=true)]
  show("View declares p: Entity(Base), View.p owned", cf_compile([whole(e("Base")), own(prop("View", "p"))], view_props~), [("View", "p"), ("Base", "p")])
  show("View declares p: Property(View.p) and Property(Base.p)", cf_compile([whole(prop("View", "p")), own(prop("Base", "p"))], view_props~), [("View", "p"), ("Base", "p")])
  show("View declares p: Entity(View), Base.p owned", cf_compile([whole(e("View")), own(prop("Base", "p"))], view_props~), [])
  show("View declares total: auto host View.total by code", cf_compile([cf_count("View", "total", "code", "text")], view_props~), [("View", "total"), ("Base", "total")])
  show("View declares p: auto host Base.total by p, View.p owned", cf_compile([cf_count("Base", "total", "p", "text"), own(prop("View", "p"))], view_props~), [("Base", "p")])
}
