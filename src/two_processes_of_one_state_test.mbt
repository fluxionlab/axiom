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

///|
fn tpo_is(column : String, op : @axiom.MatchOp) -> @axiom.BoolExp {
  @axiom.BoolExp::atom(column, op)
}

///|
/// A process that starts from "queued" and writes `results` when it is done.
fn tpo_process(
  name : String,
  condition : @axiom.BoolExp?,
  results : Array[@axiom.FieldPatchSpec],
) -> @axiom.ExternalProcessSpec {
  @axiom.ExternalProcessSpec::new(
    name~,
    host_entity="Job",
    attempt_fence_property="\{name}s",
    outbox_topic=name,
    state_property=Some("st"),
    trigger_state=Some("queued"),
    trigger_match=condition,
    on_completed=results,
  )
}

///|
/// Two jobs: "without" has no line, "with" has a big one. `lines`, `big_lines`, `any_line` and
/// `phase` are computed of them. Gives which handlers were called, and the jobs after it, once every
/// process that was started has been applied.
async fn tpo_jobs(
  db : &@axiom.DatabaseDriver,
  processes : Array[@axiom.ExternalProcessSpec],
) -> String {
  let state = @axiom.DefaultValueSpec::literal(Json::string("queued"))
  let of_job = (property : String, spec : @axiom.ComputationSpec) => {
    @axiom.ComputationBinding::new(
      target=Property(record="Job", property~),
      spec~,
    )
  }
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "tpo_jobs",
      entities=[
        @axiom.Entity::new("Line", properties=[@axiom.Property::boolean("big")]),
        @axiom.Entity::new(
          "Job",
          properties=[
            @axiom.Property::string("st", default_value=Some(state)),
            @axiom.Property::int("lines"),
            @axiom.Property::int("big_lines"),
            @axiom.Property::boolean("any_line"),
            @axiom.Property::string("phase"),
            ..["scan", "send", "publish"].map(name => {
              @axiom.Property::int("\{name}s", nullable=true)
            }),
            ..["scanned", "sent"].map(name => {
              @axiom.Property::string(name, nullable=true)
            }),
          ],
        ),
      ],
      relations=[
        @axiom.Relation::new(
          name=Some("Has"),
          source="Line",
          source_property="job",
          target="Job",
          target_property="its_lines",
          cardinality=ManyToOne,
        ),
      ],
      interactions=[
        @axiom.Interaction::public(
          name="Queue",
          action=@axiom.Action::new("queue"),
        ),
      ],
      computation_bindings=[
        of_job(
          "lines",
          Count(
            @axiom.CountSpec::new(
              record_name="Line",
              property_name=Some("its_lines"),
            ),
          ),
        ),
        of_job(
          "big_lines",
          Count(
            @axiom.CountSpec::new(
              record_name="Line",
              property_name=Some("its_lines"),
              match_exp=Some(
                tpo_is("big", @axiom.MatchOp::eq(Json::boolean(true))),
              ),
            ),
          ),
        ),
        of_job(
          "any_line",
          Any(
            @axiom.AnySpec::new(
              record_name="Line",
              property_name=Some("its_lines"),
            ),
          ),
        ),
        of_job(
          "phase",
          StateMachine(
            @axiom.StateMachineSpec::new(
              initial_state="empty",
              states=[
                @axiom.StateNodeSpec::new("empty"),
                @axiom.StateNodeSpec::new("filled"),
              ],
              transfers=[
                @axiom.StateTransferSpec::new(
                  current="empty",
                  next="filled",
                  trigger_record="Line",
                  target_id_path="record.job",
                ),
              ],
            ),
          ),
        ),
      ],
      external_processes=processes,
    ),
  ])
  let rt = @axiom.new_managed_controller(schema, db)
  rt.controller.register_action("Queue", async fn(w, _c) {
    for id in ["with", "without"] {
      let _ = w.create_fact("Job", Map([("id", @axiom.SqlValue::Text(id))]))
    }
    let _ = w.create_fact(
      "Line",
      Map([
        ("job", @axiom.SqlValue::Text("with")),
        ("big", @axiom.SqlValue::Bool(true)),
      ]),
    )
  })
  let worker = rt.new_worker()
  let calls : Array[String] = []
  for process in processes {
    worker.register_external_process_handler(process.name, c => {
      calls.push("\{process.name} \{c.record_id}")
      Completed(Map([]))
    })
  }
  rt.setup()
  let _ = rt.dispatch("Queue", @axiom.InteractionContext::new())
  for _ in 0..<4 {
    let report = worker.poll_outbox_once()
    assert_eq(report.outbox_errors, [])
    for outcome in report.external_process_outcomes {
      assert_true(outcome is Applied(..), msg=@debug.to_string(outcome))
    }
  }
  calls.sort_by((a, b) => a.lexical_compare(b))
  let jobs = rt
    .find_records("Job")
    .map(job => {
      let told = ["id", "st", "scanned", "sent"].map(column => {
        match job.get(column) {
          Some(Text(text)) => text
          _ => "-"
        }
      })
      told.join(" ")
    })
  jobs.sort_by((a, b) => a.lexical_compare(b))
  "\{calls.join(", ")} | \{jobs.join(", ")}"
}

///|
/// `publish` ends the state, and starts when the results of the two others are there.
async test "two processes of one state: one waits for the results of the others and ends it" {
  let there = (column : String) => tpo_is(column, IsNotNull)
  let scan = tpo_process("scan", None, [tpo_set("scanned", "yes")])
  let send = tpo_process("send", None, [tpo_set("sent", "yes")])
  let publish = tpo_process(
    "publish",
    Some(And(there("scanned"), there("sent"))),
    [tpo_set("st", "done")],
  )
  for processes in [[scan, send, publish], [publish, send, scan]] {
    css_on_both("tpo_wait", async fn(db) {
      assert_eq(
        tpo_jobs(db, processes),
        "publish with, publish without, scan with, scan without, send with, send without | with done yes yes, without done yes yes",
      )
    })
  }
}

///|
/// Both end the state. No job meets both conditions, which only the computations know.
async test "two processes of one state: computed columns keep them apart" {
  let number = (n : Int32) => Json::number(n.to_double())
  for
    way in [
      (
        "a count and whether there is any",
        tpo_is("lines", @axiom.MatchOp::gt(number(0))),
        tpo_is("any_line", @axiom.MatchOp::eq(Json::boolean(false))),
      ),
      (
        "a count and a count of some",
        tpo_is("big_lines", @axiom.MatchOp::gt(number(0))),
        tpo_is("lines", @axiom.MatchOp::eq(number(0))),
      ),
      (
        "a count is never below zero",
        tpo_is("lines", @axiom.MatchOp::ne(number(0))),
        tpo_is("lines", @axiom.MatchOp::lte(number(0))),
      ),
      (
        "a state machine has two states",
        tpo_is("phase", @axiom.MatchOp::ne(Json::string("empty"))),
        tpo_is("phase", @axiom.MatchOp::ne(Json::string("filled"))),
      ),
    ] {
    let ends = (column : String) => {
      [tpo_set(column, "yes"), tpo_set("st", "done")]
    }
    css_on_both("tpo_computed", async fn(db) {
      assert_eq(
        tpo_jobs(db, [
          tpo_process("scan", Some(way.1), ends("scanned")),
          tpo_process("send", Some(way.2), ends("sent")),
        ]),
        "scan with, send without | with done yes -, without done - yes",
        msg=way.0,
      )
    })
  }
}
