// An action writes facts. A column or a row that belongs to a computation is
// refused before anything is written, whichever method of the action's write
// context is asked. `create_fact` and `update_fact` have their cells in other
// files; here are the methods that write a batch, delete, or write a link.
// Every case runs on SQLite and on PostgreSQL.

///|
/// `Src.own` and `Lk.tagged` belong to computations that never write them. The
/// rows of `Made` belong to one that makes a row for every `Src`, the links of
/// `Kept` to one that links every `Src` to the peer `one`.
async fn adg_controller(
  driver : &@driver.DatabaseDriver,
) -> @runtime.Controller raise Error {
  let never = fn(id : String, record : String) {
    @core.ComputationBinding::new(
      id=Some(id),
      target=Property(record~, property=id),
      spec=Custom(@core.CustomComputationSpec::new(name="t")),
    )
  }
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "adg",
      entities=[
        @core.Entity::new("Src", properties=[
          @core.Property::string("peer"),
          @core.Property::string("own", nullable=true),
        ]),
        @core.Entity::new("Peer", properties=[@core.Property::string("label")]),
        @core.Entity::new("Made", properties=[@core.Property::string("name")]),
      ],
      relations=[
        @core.Relation::new(
          name=Some("Lk"),
          source="Src",
          source_property="peers",
          target="Peer",
          target_property="sources",
          cardinality=ManyToMany,
          properties=[
            @core.Property::string("code", nullable=true),
            @core.Property::string("tagged", nullable=true),
          ],
        ),
        @core.Relation::new(
          name=Some("Kept"),
          source="Src",
          source_property="kept",
          target="Peer",
          target_property="keepers",
          cardinality=ManyToMany,
        ),
      ],
      interactions=[
        @core.Interaction::public(
          name="Act",
          action=@core.Action::new("Act", kind=Custom("Act")),
        ),
      ],
      computation_bindings=[
        never("own", "Src"),
        never("tagged", "Lk"),
        @core.ComputationBinding::new(
          id=Some("made"),
          target=Entity("Made"),
          spec=Transform(
            @core.TransformSpec::new(
              track=DataTrack(record_name="Src", attribute_query=["peer"]),
              callback_name="rows",
            ),
          ),
        ),
        @core.ComputationBinding::new(
          id=Some("kept"),
          target=Relation("Kept"),
          spec=Transform(
            @core.TransformSpec::new(
              track=DataTrack(record_name="Src", attribute_query=["peer"]),
              callback_name="links",
            ),
          ),
        ),
      ],
    ),
  ])
  let cbs = rcl_callbacks()
  cbs.register_transform_data("rows", (_ctx, _row) => {
    [EntityRow(Map([("name", rcl_text("made"))]))]
  })
  cbs.register_transform_data("links", (_ctx, row) => {
    let source_id = row.id().unwrap_or("")
    [RelationLink(source_id~, target_id="one", properties=Map([]))]
  })
  let ctrl = @runtime.Controller::new(
    schema,
    driver,
    registry=@computations.builtin_computation_registry(
      schema,
      callbacks=Some(cbs),
    ),
  )
  ctrl.setup()
  let tw = ctrl.test_writer(@test_support.TestCap::mint())
  for id in ["one", "two"] {
    let _ = tw.create_fact(
      "Peer",
      Map([("id", rcl_text(id)), ("label", rcl_text(id))]),
    )
  }
  let _ = tw.create_fact(
    "Src",
    Map([("id", rcl_text("s")), ("peer", rcl_text("p"))]),
  )
  let _ = tw.create_relation(
    "Lk",
    "s",
    "one",
    properties=Map([("code", rcl_text("c"))]),
  )
  ctrl
}

///|
/// Each write also has something the action may write, so that only the part
/// that belongs to a computation is a reason to refuse it. Shown are what was
/// refused, then `peer/own` of the sources, `code/tagged` of the links, the
/// names in `Made` and the number of links in `Kept`.
async test "an action that writes to what belongs to a computation is refused" {
  let ways : Array[
    (String, async (@runtime.ActionWriteContext) -> Unit raise Error, String),
  ] = [
    (
      "create_facts_batch",
      async fn(w) {
        let _ = w.create_facts_batch("Src", [
          Map([("peer", rcl_text("n"))]),
          Map([("peer", rcl_text("n")), ("own", rcl_text("forged"))]),
        ])
      },
      "Src.own",
    ),
    (
      "delete_fact",
      async fn(w) {
        let _ = w.delete_fact("Made", Eq("name", rcl_text("made")))
      },
      "Made.*",
    ),
    (
      "create_relation",
      async fn(w) {
        let _ = w.create_relation(
          "Lk",
          "s",
          "two",
          properties=Map([
            ("code", rcl_text("n")),
            ("tagged", rcl_text("forged")),
          ]),
        )
      },
      "Lk.tagged",
    ),
    (
      "update_relation",
      async fn(w) {
        let link = w.find_relations("Lk")[0]
        let _ = w.update_relation(
          "Lk",
          link.id().unwrap_or(""),
          Map([("code", rcl_text("n")), ("tagged", rcl_text("forged"))]),
        )
      },
      "Lk.tagged",
    ),
    (
      "delete_relation",
      async fn(w) { let _ = w.delete_relation("Kept", "s", "one") },
      "Kept.*",
    ),
  ]
  let actual : Array[String] = []
  let wanted : Array[String] = []
  for way in ways {
    let (name, write, refused) = way
    actual.push(
      name +
      ": " +
      rcl_on_both("adg", async fn(driver) {
        let ctrl = adg_controller(driver)
        ctrl.register_action("Act", async fn(w, _ctx) { write(w) })
        let outcome = try {
          let _ = ctrl.dispatch("Act", @runtime.InteractionContext::new())
          "written"
        } catch {
          @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
            "refused \{entity}.\{field}"
          err => @debug.to_string(err)
        }
        let show = fn(rows : Array[@storage.Record], columns : Array[String]) {
          let shown = rows.map(r => {
            columns
            .map(c => r.get(c).bind(@driver.SqlValue::as_text).unwrap_or("-"))
            .join("/")
          })
          shown.sort()
          shown.join(" ")
        }
        [
          outcome,
          show(ctrl.find_records("Src"), ["peer", "own"]),
          show(ctrl.find_relations("Lk"), ["code", "tagged"]),
          show(ctrl.find_records("Made"), ["name"]),
          ctrl.find_relations("Kept").length().to_string(),
        ].join(" | ")
      }),
    )
    wanted.push("\{name}: refused \{refused} | p/- | c/- | made | 1")
  }
  assert_eq(actual.join("\n"), wanted.join("\n"))
}
