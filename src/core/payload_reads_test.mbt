// A computation that declares to read in the row of an event what is not stored there does not
// compile. It would find nothing, and what it derives would be wrong with nobody told.

///|
let prt_event : String = @core.interaction_event_entity_name

///|
fn prt_named(name : String) -> @core.BoolExp {
  @core.BoolExp::atom("interaction_name", @core.MatchOp::eq(Json::string(name)))
}

///|
/// The error of compiling `spec` as the computation of `Board.seen`, or "compiles". `Board` can be
/// the state machine instead.
fn prt_told(
  spec : @core.ComputationSpec,
  on_board~ : Bool = false,
  sources~ : Array[String] = [],
) -> String {
  let secret = @core.FieldSensitivity::Secret
  let text = @core.PayloadItemType::Scalar(String)
  let operation = fn(
    name : String,
    items : Array[@core.PayloadItem],
  ) -> @core.Interaction {
    @core.Interaction::internal(
      name~,
      action=@core.Action::new(name, kind=Custom(name)),
      payload=Some(@core.Payload::new(items)),
    )
  }
  let board = [
    @core.Property::string("label", nullable=true),
    @core.Property::string("state", nullable=true),
    @core.Property::int("version", nullable=true),
  ]
  try
    @core.Schema::compile([
      @core.SchemaModule::new(
        "prt",
        entities=[
          @core.Entity::new("Card", properties=[
            @core.Property::string("title"),
            @core.Property::string("pin", sensitivity=secret),
            @core.Property::json("doc", nullable=true),
            // The relation has a secret one of this name.
            @core.Property::string("token", nullable=true),
          ]),
          @core.Entity::filtered(
            "OpenCard",
            base_entity="Card",
            match_exp=@core.BoolExp::atom(
              "title",
              @core.MatchOp::eq(Json::string("open")),
            ),
          ),
          @core.Entity::new(
            "Board",
            properties=[
              ..board,
              @core.Property::int(
                "seen",
                nullable=true,
                computation=if on_board { None } else { Some(spec) },
              ),
            ],
          ),
        ],
        relations=[
          @core.Relation::new(
            name=Some("Holds"),
            source="Board",
            source_property="cards",
            target="Card",
            target_property="board",
            cardinality=ManyToMany,
            properties=[
              @core.Property::string("why", nullable=true),
              @core.Property::string("token", nullable=true, sensitivity=secret),
            ],
          ),
        ],
        interactions=[
          operation("Put", [
            @core.PayloadItem::new("board", text),
            @core.PayloadItem::new("code", text, sensitivity=secret),
            @core.PayloadItem::new("card", EntityRef("Card")),
            @core.PayloadItem::new("view", EntityRef("OpenCard")),
            @core.PayloadItem::new(
              "cards",
              EntityRef("Card"),
              is_collection=true,
            ),
            @core.PayloadItem::new("hold", RelationRef("Holds")),
            @core.PayloadItem::new("card_id", EntityRef("Card"), is_ref=true),
            @core.PayloadItem::new("free", Scalar(Json)),
          ]),
          operation("Say", [
            @core.PayloadItem::new("board", text),
            @core.PayloadItem::new("code", text),
          ]),
          @core.Interaction::internal(
            name="Bare",
            action=@core.Action::new("Bare", kind=Custom("Bare")),
          ),
        ],
        computation_bindings=if on_board {
          [
            @core.ComputationBinding::new(
              id=Some("board"),
              target=Properties(
                record="Board",
                properties=match spec {
                  RecordStateMachine(machine) =>
                    ReadOnlyArray::from_array(machine.all_owned_properties())
                  _ => []
                },
              ),
              spec~,
            ),
          ]
        } else {
          []
        },
        event_sources=sources.map(name => {
          @core.EventSource::new(name, prt_event)
        }),
      ),
    ])
  catch {
    InvalidComputation(detail~, ..) => detail
    err => "ANOTHER ERROR " + Debug::to_repr(err).to_string()
  } noraise {
    _ => "compiles"
  }
}

///|
/// `Board` as a state machine that moves when one of the operations called `by` comes, or any.
fn prt_machine(
  by~ : String?,
  target~ : String = "payload.board",
  takes~ : String = "payload.board",
  version? : String,
  match_exp? : @core.BoolExp,
) -> @core.ComputationSpec {
  RecordStateMachine(
    @core.RecordStateMachineSpec::new(
      state_property="state",
      states=[@core.StateNodeSpec::new("new"), @core.StateNodeSpec::new("old")],
      initial_state="new",
      owned_properties=["state", "label"],
      version_property=if version is Some(_) { Some("version") } else { None },
      transfers=[
        @core.RecordStateTransferSpec::new(
          current="new",
          next="old",
          trigger_record=prt_event,
          target_id_path=target,
          trigger_match=match (by.map(prt_named), match_exp) {
            (Some(a), Some(b)) => Some(And(a, b))
            (a, None) => a
            (None, b) => b
          },
          version_guard=match version {
            Some(path) => RequirePath(path)
            None => Inherit
          },
          patch_fields=[
            @core.FieldPatchSpec::new(property="label", expr=EventPath(takes)),
          ],
        ),
      ],
    ),
  )
}

///|
fn prt_missing(path : String, operation : String, why : String) -> String {
  "'\{path}' is not in the event of '\{operation}', where it would be read: \{why}, and is not stored with it. Use an item that is not secret and does not have the name of a secret, or a column that an action writes"
}

///|
fn prt_check(cases : Array[(String, String, String)]) -> Unit raise {
  assert_eq(
    cases.map(one => "\{one.0}: \{one.1}").join("\n"),
    cases.map(one => "\{one.0}: \{one.2}").join("\n"),
  )
}

///|
test "a computation cannot read a secret in an event" {
  let item = "'code' is secret, or has the name of a secret"
  let put = prt_named("Put")
  let atom = (key : String) => {
    @core.BoolExp::atom(key, @core.MatchOp::eq(Json::string("x")))
  }
  let machine = (path : String) => {
    prt_told(prt_machine(by=Some("Put"), takes=path), on_board=true)
  }
  prt_check([
    (
      "an item",
      machine("payload.code"),
      prt_missing("payload.code", "Put", item),
    ),
    (
      "a field of an entity",
      machine("record.payload.card.pin"),
      prt_missing("record.payload.card.pin", "Put", "'card.pin' is secret"),
    ),
    (
      "a field of a view",
      machine("payload.view.pin"),
      prt_missing("payload.view.pin", "Put", "'view.pin' is secret"),
    ),
    (
      "a field of a relation",
      machine("payload.hold.token"),
      prt_missing("payload.hold.token", "Put", "'hold.token' is secret"),
    ),
    (
      "in the column",
      machine("payload_json.card.pin"),
      prt_missing("payload_json.card.pin", "Put", "'card.pin' is secret"),
    ),
    (
      "a field of an entity in another one",
      machine("payload.card.board.cards.pin"),
      prt_missing(
        "payload.card.board.cards.pin", "Put", "'card.board.cards.pin' is secret",
      ),
    ),
    (
      "a field of the relation between them",
      machine("payload.card.board.token"),
      prt_missing(
        "payload.card.board.token", "Put", "'card.board.token' is secret",
      ),
    ),
    (
      "a field of the relation between them, by itself",
      machine("payload.card.board.link.token"),
      prt_missing(
        "payload.card.board.link.token", "Put", "'card.board.link.token' is secret",
      ),
    ),
    (
      "a field of an end of a relation",
      machine("payload.hold.target.pin"),
      prt_missing(
        "payload.hold.target.pin", "Put", "'hold.target.pin' is secret",
      ),
    ),
    (
      "a field of an entity of which only the id is declared",
      machine("payload.card_id.pin"),
      prt_missing("payload.card_id.pin", "Put", "'card_id.pin' is secret"),
    ),
    (
      "all of an entity in another one",
      machine("payload.card.board"),
      prt_missing("payload.card.board", "Put", "'card.board.token' is secret"),
    ),
    (
      "all of an entity",
      machine("payload.card"),
      prt_missing("payload.card", "Put", "'card.pin' is secret"),
    ),
    (
      "all of a list",
      machine("payload.cards"),
      prt_missing("payload.cards", "Put", "'cards.pin' is secret"),
    ),
    (
      "the id of the row",
      prt_told(
        prt_machine(by=Some("Put"), target="payload.code"),
        on_board=true,
      ),
      prt_missing("payload.code", "Put", item),
    ),
    (
      "the version",
      prt_told(
        prt_machine(by=Some("Put"), version="payload.card.pin"),
        on_board=true,
      ),
      prt_missing("payload.card.pin", "Put", "'card.pin' is secret"),
    ),
    (
      "a condition",
      prt_told(
        prt_machine(by=Some("Put"), match_exp=atom("payload.card.pin")),
        on_board=true,
      ),
      prt_missing("payload.card.pin", "Put", "'card.pin' is secret"),
    ),
    (
      "of any operation",
      prt_told(prt_machine(by=None, takes="payload.code"), on_board=true),
      prt_missing("payload.code", "Put", item),
    ),
    (
      "of one that declares nothing",
      prt_told(prt_machine(by=Some("Bare"), takes="payload.pin"), on_board=true),
      prt_missing(
        "payload.pin", "Bare", "'pin' is secret, or has the name of a secret",
      ),
    ),
    (
      "of an event source",
      prt_told(
        prt_machine(by=Some("told"), takes="payload.pin"),
        on_board=true,
        sources=["told"],
      ),
      prt_missing(
        "payload.pin", "told", "'pin' is secret, or has the name of a secret",
      ),
    ),
    (
      "of an event source, whose interaction declares the item",
      prt_told(
        prt_machine(by=Some("Put"), takes="payload.code"),
        on_board=true,
        sources=["Put"],
      ),
      prt_missing("payload.code", "Put", item),
    ),
    (
      "a count",
      prt_told(
        Count(
          @core.CountSpec::new(
            record_name=prt_event,
            match_exp=Some(And(put, atom("payload.card.pin"))),
          ),
        ),
      ),
      prt_missing("payload.card.pin", "Put", "'card.pin' is secret"),
    ),
  ])
}

///|
/// The control: the same computations on what is stored.
test "a computation can read in an event what is no secret" {
  let machine = (by : String?, path : String) => {
    prt_told(prt_machine(by~, takes=path), on_board=true, sources=["told"])
  }
  prt_check([
    ("an item", machine(Some("Put"), "payload.board"), "compiles"),
    (
      "a field of an entity",
      machine(Some("Put"), "payload.card.title"),
      "compiles",
    ),
    (
      "JSON in an entity",
      machine(Some("Put"), "payload.card.doc.pin"),
      "compiles",
    ),
    (
      "an entity in another one",
      machine(Some("Put"), "payload.hold.target.board.why"),
      "compiles",
    ),
    (
      "a field that is secret in the relation only",
      machine(Some("Put"), "payload.hold.source.cards.token"),
      "compiles",
    ),
    (
      "a field of the relation that is no secret",
      machine(Some("Put"), "payload.hold.source.cards.link.why"),
      "compiles",
    ),
    ("a reference", machine(Some("Put"), "payload.card_id"), "compiles"),
    ("JSON of no shape", machine(Some("Put"), "payload.free.pin"), "compiles"),
    (
      "an item that is no secret there",
      machine(Some("Say"), "payload.code"),
      "compiles",
    ),
    (
      "an item that is no secret there, of an event source",
      prt_told(
        prt_machine(by=Some("Say"), takes="payload.code"),
        on_board=true,
        sources=["Say"],
      ),
      "compiles",
    ),
    ("of any operation", machine(None, "payload.board"), "compiles"),
    (
      "the id in an entity",
      prt_told(
        prt_machine(by=Some("Put"), target="payload.card"),
        on_board=true,
      ),
      "compiles",
    ),
  ])
}
