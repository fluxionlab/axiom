// 9007199254740992 and 9007199254740993 are one float, and two numbers of JSON: a comparison of
// stored JSON and the scope of a sequence tell them apart, and take 1.0 for 1.
//
// Every scenario runs on SQLite and on PostgreSQL.

///|
fn jna_schema() -> @core.Schema raise Error {
  let doc = @json.parse("{\"n\":9007199254740993}", preserve_number_repr=true)
  @core.Schema::compile([
    @core.SchemaModule::new(
      "jna",
      entities=[
        @core.Entity::new("Row", properties=[
          @core.Property::json("j"),
          @core.Property::string("name", nullable=true),
          @core.Property::int(
            "no",
            nullable=true,
            computation=Some(
              ScopedSequence(
                @core.ScopedSequenceSpec::new(name="no", scope=[
                  ScalarScope(name="j", scalar_type=Json, path="j"),
                ]),
              ),
            ),
          ),
        ]),
      ],
      dictionaries=[
        ..Array::makei(7, i => @core.RealDictionary::new("set\{i}", Json)),
        @core.RealDictionary::new("scalar", Json),
        @core.RealDictionary::new("list", Int, collection=true),
        @core.RealDictionary::new("words", String),
        @core.RealDictionary::new("amount", Float),
        @core.RealDictionary::new(
          "default",
          Json,
          default_value=Some(@core.DefaultValueSpec::literal(doc)),
        ),
      ],
      interactions=[
        @core.Interaction::public(name="Do", action=@core.Action::new("Do")),
      ],
    ),
  ])
}

///|
async test "JSON is compared before it is set by the exact amount of its numbers" {
  let doc = (n : String) => @driver.SqlValue::Text("{\"a\":[1],\"n\":\{n}}")
  // What is stored, what is expected, and whether that is the same.
  let cases = [
    ("9007199254740993", "9007199254740992", false),
    ("9007199254740992", "9007199254740993", false),
    ("9007199254740993", "9007199254740993.0", true),
    ("0.1", "0.10000000000000000001", false),
    ("0.1", "1e-1", true),
    ("1180591620717411303424", "1180591620717411303425", false),
    ("0", "-0.0", true),
  ]
  let schema = jna_schema()
  css_on_both("jna_compare", async fn(db) {
    let ctrl = @computations.new_controller(schema, db)
    let wrong : Array[String] = []
    ctrl.register_action("Do", async fn(writer, _) {
      for i, one in cases {
        let (stored, expected, is_same) = one
        let row = writer.create_fact("Row", { "j": doc(stored) }).id().unwrap()
        let _ = writer.atomic_compare_and_set(
          GlobalKey("set\{i}"),
          Null,
          doc(stored),
        )
        for
          target in [
            @storage.AtomicTarget::RecordField(
              entity="Row",
              record_id=row,
              property="j",
            ),
            GlobalKey("set\{i}"),
          ] {
          if writer.atomic_compare_and_set(target, doc(expected), doc("7")) !=
            is_same {
            wrong.push("\{stored}, expected \{expected}")
          }
        }
      }
      // JSON that is no object and no list is JSON as well; a text is not.
      let row = writer.create_fact("Row", { "j": Text("1.0") }).id().unwrap()
      for key in ["scalar", "list", "words"] {
        let stored : @driver.SqlValue = Text(
          if key == "list" {
            "[1.0]"
          } else {
            "1.0"
          },
        )
        let _ = writer.atomic_compare_and_set(GlobalKey(key), Null, stored)
      }
      for
        one in [
          (
            @storage.AtomicTarget::RecordField(
              entity="Row",
              record_id=row,
              property="j",
            ),
            "1",
            true,
          ),
          (GlobalKey("scalar"), "2", false),
          (GlobalKey("scalar"), "1", true),
          (GlobalKey("list"), "[1]", true),
          (GlobalKey("words"), "1", false),
        ] {
        let (target, expected, is_same) = one
        if writer.atomic_compare_and_set(target, Text(expected), Text(expected)) !=
          is_same {
          wrong.push("\{@debug.to_string(target)}, expected \{expected}")
        }
      }
      let of_default = (n : String) => @driver.SqlValue::Text("{\"n\":\{n}}")
      // An integer is stored in a dictionary of floats as it is.
      let amount = @storage.AtomicTarget::GlobalKey("amount")
      let _ = writer.atomic_compare_and_set(
        amount,
        Null,
        Int(9007199254740993L),
      )
      if writer.atomic_compare_and_set(
          amount,
          Float(9007199254740992.0),
          Int(7L),
        ) {
        wrong.push("an integer, expected the float nearest to it")
      }
      let _ = writer.atomic_compare_and_set(
        amount,
        Int(9007199254740993L),
        Int(7L),
      )
      if !writer.atomic_compare_and_set(amount, Float(7.0), Int(8L)) {
        wrong.push("7, expected 7.0")
      }
      if writer.atomic_compare_and_set(
          GlobalKey("default"),
          of_default("9007199254740992"),
          of_default("7"),
        ) {
        wrong.push("default, expected 992")
      }
      if !writer.atomic_compare_and_set(
          GlobalKey("default"),
          of_default("9007199254740993"),
          of_default("7"),
        ) {
        wrong.push("default, expected 993")
      }
    })
    ctrl.setup()
    let done = ctrl.dispatch("Do", @runtime.InteractionContext::new())
    assert_true(done.error is None)
    assert_eq(wrong, [])
  })
}

///|
/// The first number of a scope goes on from the counter earlier versions had for it, which is that
/// of the float: 9007199254740993 begins after what 9007199254740992 is at.
async test "rows whose JSON has two numbers that are one float are numbered apart" {
  let schema = jna_schema()
  let docs = [
    "9007199254740992", "9007199254740993", "9007199254740993.0", "9007199254740992",
    "0.1", "0.10000000000000000001", "1e-1", "1180591620717411303424", "1180591620717411303425",
    "5", "5.0",
  ]
  css_on_both("jna_sequence", async fn(db) {
    let ctrl = @computations.new_controller(schema, db)
    ctrl.setup()
    let writer = ctrl.test_writer(@test_support.TestCap::mint())
    for i, doc in docs {
      let _ = writer.create_fact("Row", {
        "j": Text("{\"n\":[\{doc}]}"),
        "name": Text("\{i}"),
      })
    }
    let given : Map[String, Int64] = Map([])
    for row in ctrl.find_records("Row") {
      guard! (row.get("name"), row.get("no"))
        is (Some(Text(name)), Some(Int(no)))
      given[name] = no
    }
    let numbers = docs.mapi((i, doc) => "\{doc}: \{given["\{i}"]}")
    assert_eq(numbers, [
      "9007199254740992: 1", "9007199254740993: 2", "9007199254740993.0: 3", "9007199254740992: 2",
      "0.1: 1", "0.10000000000000000001: 2", "1e-1: 2", "1180591620717411303424: 1",
      "1180591620717411303425: 1", "5: 1", "5.0: 2",
    ])
  })
}

///|
/// The counters are stored under these: another text for a number that was told apart before would
/// begin its scope anew.
test "the scope of a sequence is written as before, but for the numbers that met in one" {
  let spec = @core.ScopedSequenceSpec::new(name="no", scope=[
    ScalarScope(name="j", scalar_type=Json, path="j"),
  ])
  let texts = []
  for
    doc in [
      "{\"bb\":1.50,\"a\":[-0,1e2,true,null,\"9007199254740993\"],\"c\":{}}", "9007199254740992",
      "9007199254740993", "1152921504606846976", "1152921504606846977", "0.1", "0.10000000000000000001",
      "1e21", "1.5e300", "1e-7", "123456789012345678", "0.30000000000000004", "1180591620717411300000",
      "1180591620717411303424",
    ] {
    texts.push(
      @computations.encode_scoped_sequence_key(spec, { "j": Text(doc) }),
    )
  }
  assert_eq(
    texts,
    [
      "{\"a\":[0,100,true,null,\"9007199254740993\"],\"c\":{},\"bb\":1.5}", "9007199254740992",
      "9007199254740993", "1152921504606846976", "1152921504606846977", "0.1", "0.10000000000000000001",
      "1e+21", "1.5e+300", "1e-7", "123456789012345678", "0.30000000000000004", "1.1805916207174113e+21",
      "1180591620717411303424",
    ].map(text => "[[\"j\",\"json\",\{text}]]"),
  )
}
