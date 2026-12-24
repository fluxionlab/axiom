// The ways out that the refusal of two processes of one state names
// (`src/core/processes_over_together_test.mbt`): in each of them both handlers are called, and what
// both answer is written.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn tpo_set(column : String, value : String) -> @axiom.FieldPatchSpec {
  @axiom.FieldPatchSpec::new(
    property=column,
    expr=@axiom.FieldPatchExpr::literal(Json::string(value)),
  )
}

///|
/// `way` is how `scan` and `send` leave each other be on the rows of `Job`.
fn tpo_schema(way : String) -> @axiom.Schema raise {
  let state = fn(name : String) {
    @axiom.Property::string(
      name,
      nullable=true,
      default_value=Some(
        @axiom.DefaultValueSpec::literal(Json::string("queued")),
      ),
    )
  }
  let of_kind = fn(kind : String) {
    if way == "conditions" {
      Some(@axiom.BoolExp::atom("kind", @axiom.MatchOp::eq(Json::string(kind))))
    } else {
      None
    }
  }
  let second_state = if way == "own states" { "other_st" } else { "st" }
  @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "tpo",
      entities=[
        @axiom.Entity::new("Job", properties=[
          state("st"),
          state("other_st"),
          @axiom.Property::string("kind"),
          @axiom.Property::string("scanned", nullable=true),
          @axiom.Property::string("sent", nullable=true),
          @axiom.Property::int("scans", nullable=true),
          @axiom.Property::int("sends", nullable=true),
        ]),
      ],
      interactions=[
        @axiom.Interaction::public(
          name="Queue",
          action=@axiom.Action::new("queue"),
        ),
      ],
      external_processes=[
        @axiom.ExternalProcessSpec::new(
          name="scan",
          host_entity="Job",
          attempt_fence_property="scans",
          outbox_topic="scan",
          state_property=Some("st"),
          trigger_state=Some("queued"),
          trigger_match=of_kind("scan"),
          on_completed=[tpo_set("scanned", "yes"), tpo_set("st", "scanned")],
        ),
        @axiom.ExternalProcessSpec::new(
          name="send",
          host_entity="Job",
          attempt_fence_property="sends",
          outbox_topic="send",
          state_property=Some(second_state),
          trigger_state=Some(
            if way == "one after the other" {
              "scanned"
            } else {
              "queued"
            },
          ),
          trigger_match=of_kind("send"),
          on_completed=[tpo_set("sent", "yes"), tpo_set(second_state, "sent")],
        ),
      ],
    ),
  ])
}

///|
async test "two processes of one state: each way out has both handlers called" {
  for way in ["conditions", "own states", "one after the other"] {
    css_on_both("tpo", async fn(db) {
      let rt = @axiom.new_managed_controller(tpo_schema(way), db)
      rt.controller.register_action("Queue", async fn(w, _c) {
        for kind in ["scan", "send"] {
          let _ = w.create_fact(
            "Job",
            Map([
              ("id", @axiom.SqlValue::Text(kind)),
              ("kind", @axiom.SqlValue::Text(kind)),
            ]),
          )
        }
      })
      let worker = rt.new_worker()
      let calls : Array[String] = []
      for name in ["scan", "send"] {
        worker.register_external_process_handler(name, c => {
          calls.push("\{name} \{c.record_id}")
          Completed(Map([]))
        })
      }
      rt.setup()
      let _ = rt.dispatch("Queue", @axiom.InteractionContext::new())
      for _ in 0..<3 {
        let report = worker.poll_outbox_once()
        assert_eq(report.outbox_errors, [])
        for outcome in report.external_process_outcomes {
          assert_true(outcome is Applied(..), msg=@debug.to_string(outcome))
        }
      }
      calls.sort()
      let of_both = ["scan scan", "scan send", "send scan", "send send"]
      let (wanted, written) = if way == "conditions" {
        (["scan scan", "send send"], 1L)
      } else {
        (of_both, 2L)
      }
      assert_eq(calls, wanted, msg=way)
      for column in ["scanned", "sent"] {
        let many = rt.count(
          "Job",
          match_exp=@axiom.MatchExp::Eq(column, @axiom.SqlValue::Text("yes")),
        )
        assert_eq(many, written, msg="\{way}: \{column}")
      }
    })
  }
}
