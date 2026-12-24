// The ways out that the refusal of two processes of one state names
// (`src/core/processes_over_together_test.mbt`): in each of them both handlers are called, and what
// both answer is written. So they are where neither moves the state, or only by a failure, which are
// accepted as they are. There the interaction a process names does not keep it from starting, which
// is why naming two is no way out.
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
    let is_kind = fn(path : String) {
      Some(@axiom.BoolExp::atom(path, @axiom.MatchOp::eq(Json::string(kind))))
    }
    match way {
      "conditions" => is_kind("kind")
      "conditions over a relation" => is_kind("owner.kind")
      _ => None
    }
  }
  let second_state = if way == "own states" { "other_st" } else { "st" }
  let still = way == "neither moves it, each names an interaction"
  let results = fn(column : String, state_column : String, state : String) {
    let own = [tpo_set(column, "yes")]
    if !still && way != "only a failure moves it" {
      own.push(tpo_set(state_column, state))
    }
    own
  }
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
        @axiom.Entity::new("Owner", properties=[@axiom.Property::string("kind")]),
      ],
      relations=[
        @axiom.Relation::new(
          name=Some("Owns"),
          source="Job",
          source_property="owner",
          target="Owner",
          target_property="jobs",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @axiom.Interaction::public(
          name="Queue",
          action=@axiom.Action::new("queue"),
        ),
        @axiom.Interaction::public(
          name="Other",
          action=@axiom.Action::new("other"),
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
          trigger_interaction_names=if still { ["Queue"] } else { [] },
          on_completed=results("scanned", "st", "scanned"),
          on_failed=[tpo_set("st", "failed")],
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
          trigger_interaction_names=if still { ["Other"] } else { [] },
          on_completed=results("sent", second_state, "sent"),
          on_failed=[tpo_set(second_state, "failed")],
        ),
      ],
    ),
  ])
}

///|
async test "two processes of one state: each way out has both handlers called" {
  for
    way in [
      "conditions", "own states", "one after the other", "conditions over a relation",
      "only a failure moves it", "neither moves it, each names an interaction",
    ] {
    css_on_both("tpo", async fn(db) {
      let rt = @axiom.new_managed_controller(tpo_schema(way), db)
      rt.controller.register_action("Queue", async fn(w, _c) {
        for kind in ["scan", "send"] {
          let owner = @axiom.SqlValue::Text("of \{kind}")
          let _ = w.create_fact(
            "Owner",
            Map([("id", owner), ("kind", @axiom.SqlValue::Text(kind))]),
          )
          let _ = w.create_fact(
            "Job",
            Map([
              ("id", @axiom.SqlValue::Text(kind)),
              ("kind", @axiom.SqlValue::Text(kind)),
              ("owner", owner),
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
      let (wanted, written) = if way.has_prefix("conditions") {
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
