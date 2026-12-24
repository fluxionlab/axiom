// What runs an asynchronous computation again is said twice: by its binding in the schema and by its
// definition in the engine. A definition that leaves it out goes by the whole declaration; one that
// writes it is taken at its word, also where it writes less, or nothing.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
/// The changes of `asd_steps` after which the computation is to have run.
priv struct AsdCase {
  name : String
  target : @core.BindingTarget
  spec : @core.ComputationSpec
  /// What the definition writes, and what that comes to.
  written : Array[(Array[String]?, Array[String])]
}

///|
fn asd_cases() -> Array[AsdCase] {
  let async_config = Some(@core.AsyncConfig::new())
  [
    {
      name: "custom",
      target: Property(record="Host", property="made"),
      spec: Custom(
        @core.CustomComputationSpec::new(
          name="made",
          attribute_query=["text"],
          data_deps=[
            @core.DataDepSpec::new(
              "src",
              RecordDep(
                record_name="Src",
                attribute_query=["name"],
                match_exp=None,
              ),
            ),
          ],
          async_config~,
        ),
      ),
      written: [
        (None, ["host made", "host changed", "source made", "source changed"]),
        (Some(["Host.text"]), ["host made", "host changed"]),
        (Some([]), ["host made"]),
      ],
    },
    {
      name: "transform",
      target: Entity("Made"),
      spec: Transform(
        @core.TransformSpec::new(
          track=DataTrack(record_name="Src", attribute_query=["name"]),
          callback_name="made",
          async_config~,
        ),
      ),
      written: [(None, ["source made", "source changed"]), (Some([]), [])],
    },
    {
      name: "projection",
      target: Entity("Made"),
      spec: KeyedProjection(
        @core.KeyedProjectionSpec::new(
          sources=[
            @core.KeyedProjectionSourceSpec::new(
              alias_name="src",
              record_name="Src",
              attribute_query=["name"],
            ),
          ],
          key_properties=["name"],
          callback_name="made",
          async_config~,
        ),
      ),
      written: [(None, ["source made", "source changed"]), (Some([]), [])],
    },
  ]
}

///|
/// A controller that is set up, with an engine whose definition has `sources`; `ran` is called when
/// it computes. Only with `builtin` does the controller know how to make the built-in computations.
async fn asd_start(
  db : &@driver.DatabaseDriver,
  target : @core.BindingTarget,
  spec : @core.ComputationSpec,
  sources : Array[String]?,
  ran : () -> Unit,
  builtin~ : Bool = true,
) -> @runtime.Controller raise Error {
  let schema = @core.Schema::compile([
    @core.SchemaModule::new(
      "asd",
      entities=[
        @core.Entity::new("Host", properties=[
          @core.Property::string("text"),
          @core.Property::string("made", nullable=true),
        ]),
        @core.Entity::new("Src", properties=[@core.Property::string("name")]),
        @core.Entity::new("Made", properties=[@core.Property::string("name")]),
      ],
      computation_bindings=[
        @core.ComputationBinding::new(id=Some("made"), target~, spec~),
      ],
    ),
  ])
  let ctrl = @runtime.Controller::new(
    schema,
    db,
    @kernel.Cap::mint(),
    registry=if builtin {
      @computations.builtin_computation_registry()
    } else {
      @runtime.ComputationRegistry::new()
    },
  )
  let on = @runtime.ComputationTarget::of_binding_target(target)
  let compute : async (@runtime.ComputationContext, String?) -> @async_computations.AsyncComputeOutcome = (
    _ctx,
    _host,
  ) => {
    ran()
    Async(args=Json::null(), freshness_key=None)
  }
  let async_return : async (@async_computations.AsyncReturnContext, Json?, Json) -> @async_computations.AsyncReturnApplyResult = (
    _ctx,
    _result,
    _args,
  ) => NoOp
  let engine = @async_computations.AsyncComputationEngine::new()
  engine.register(
    match sources {
      None =>
        @async_computations.AsyncComputationDef::new(
          "made",
          on,
          compute~,
          async_return~,
        )
      Some(named) =>
        @async_computations.AsyncComputationDef::new(
          "made",
          on,
          data_dep_sources=named,
          compute~,
          async_return~,
        )
    },
  )
  engine.attach(ctrl)
  ctrl.setup()
  ctrl
}

///|
/// Makes a host and a source and changes both; says after which of these `ran` was set.
async fn asd_steps(
  ctrl : @runtime.Controller,
  ran : Ref[Bool],
) -> Array[String] raise Error {
  let writer = ctrl.test_writer(@test_support.TestCap::mint())
  let after = []
  let note = (step : String) => {
    if ran.val {
      after.push(step)
    }
    ran.val = false
  }
  ran.val = false
  let _ = writer.create_fact(
    "Host",
    Map([("id", css_text("h")), ("text", css_text("a"))]),
  )
  note("host made")
  let _ = writer.update_fact(
    "Host",
    Eq("id", css_text("h")),
    Map([("text", css_text("b"))]),
  )
  note("host changed")
  let _ = writer.create_fact(
    "Src",
    Map([("id", css_text("s")), ("name", css_text("a"))]),
  )
  note("source made")
  let _ = writer.update_fact(
    "Src",
    Eq("id", css_text("s")),
    Map([("name", css_text("b"))]),
  )
  note("source changed")
  after
}

///|
async fn asd_check(left_out : Bool, builtin~ : Bool = true) -> Unit raise Error {
  for case in asd_cases() {
    for entry in case.written {
      let (sources, expected) = entry
      if (sources is None) != left_out {
        continue
      }
      css_on_both("asd_" + case.name, async fn(db) {
        let ran = Ref(false)
        let ctrl = asd_start(
          db,
          case.target,
          case.spec,
          sources,
          () => ran.val = true,
          builtin~,
        )
        assert_eq(
          (case.name, sources, asd_steps(ctrl, ran)),
          (case.name, sources, expected),
        )
      })
    }
  }
}

///|
async test "a definition that leaves its sources out is run by all its binding declares" {
  asd_check(true)
}

///|
/// The declaration tells it by itself: the application need not register how the computation would
/// be made were it not asynchronous.
async test "what a binding declares is known without a factory for its computation" {
  asd_check(true, builtin=false)
}

///|
async test "a definition that writes fewer sources than are declared, or none, is run by those" {
  asd_check(false)
}

///|
/// An asynchronous computation follows data, not events, so events do not say what runs it again.
async test "a definition without sources is refused where its binding declares events only" {
  let event_deps = [@core.EventDepSpec::new("src", "Src")]
  let async_config = Some(@core.AsyncConfig::new())
  let cases : Array[(@core.BindingTarget, @core.ComputationSpec)] = [
    (
      Property(record="Host", property="made"),
      Custom(
        @core.CustomComputationSpec::new(
          name="made",
          event_deps~,
          async_config~,
        ),
      ),
    ),
    (
      Entity("Made"),
      Transform(
        @core.TransformSpec::new(
          track=EventTrack(event_deps=ReadOnlyArray::from_array(event_deps)),
          callback_name="made",
          async_config~,
        ),
      ),
    ),
  ]
  for case in cases {
    let (target, spec) = case
    css_on_both("asd_events", async fn(db) {
      let refused = css_outcome(async fn() raise Error {
        let _ = asd_start(db, target, spec, None, () => ())
      })
      assert_true(refused.contains("data_dep_sources"))
      assert_true(refused.contains("events only"))
      let _ = asd_start(db, target, spec, Some([]), () => ())
    })
  }
}
