<p align="center">
  <img src="https://raw.githubusercontent.com/fluxionlab/axiom/refs/heads/main/docs/brand/axiom.png" alt="axiom logo" width="112" height="112">
</p>

<h1 align="center">axiom</h1>

<p align="center"><strong>Say what must be true. Axiom keeps it true.</strong></p>

<p align="center">
  A backend engine for MoonBit. Declare your data and your business rules,<br>
  and it runs them as safe transactions on PostgreSQL or SQLite.
</p>

<p align="center">
  <a href="#see-it-work">See it work</a> ·
  <a href="#what-you-stop-writing">What you stop writing</a> ·
  <a href="#get-started">Get started</a> ·
  <a href="src/guide.mbt.md">Guide</a>
</p>

---

Most backend bugs are not in the hard parts. They are in the glue: the counter one endpoint forgot to update, the order that skipped a state, the retry that charged twice, the migration that left old rows wrong.

Axiom removes the glue. You write down what your data *means*, such as "used storage is the sum of the file sizes". Axiom works out the SQL, the transactions and the updates, and applies them on every write, no matter which action the write comes from.

## See it work

A workspace should always know how much storage it uses. This is the whole rule:

```mbt nocheck
///|
let used_bytes = @axiom.ComputationBinding::new(
  target=Property(record="Workspace", property="used_bytes"),
  spec=Summation(
    @axiom.SummationSpec::new(record_name="File", value_field="size_bytes"),
  ),
  join_key=Some(
    KeyEquiJoin(pairs=[
      @axiom.KeyEquiJoinPair::new(
        host_property="id",
        source_property="workspace_id",
      ),
    ]),
  ),
)
```

Upload a file and the total changes in the same transaction. It cannot drift, and the next endpoint someone adds cannot forget it.

<details>
<summary><strong>The complete program, which also runs as a test</strong></summary>

```mbt check
///|
async test "readme: a total no one has to update" {
  let workspace = @axiom.Entity::new("Workspace", properties=[
    @axiom.Property::string("name"),
    @axiom.Property::int("used_bytes", nullable=true),
  ])
  let file = @axiom.Entity::new("File", properties=[
    @axiom.Property::string("workspace_id"),
    @axiom.Property::int("size_bytes"),
  ])

  // The rule: used_bytes is the sum of the sizes of the workspace's files.
  let used_bytes = @axiom.ComputationBinding::new(
    target=@axiom.BindingTarget::Property(
      record="Workspace",
      property="used_bytes",
    ),
    spec=@axiom.ComputationSpec::Summation(
      @axiom.SummationSpec::new(record_name="File", value_field="size_bytes"),
    ),
    join_key=Some(
      @axiom.JoinKeySpec::KeyEquiJoin(pairs=[
        @axiom.KeyEquiJoinPair::new(
          host_property="id",
          source_property="workspace_id",
        ),
      ]),
    ),
  )

  // What users can do.
  let create = (action : String, entity : String) => {
    @axiom.Interaction::public(
      name=action,
      action=@axiom.Action::new(action, kind=@axiom.ActionKind::Create),
      data=Some(@axiom.Data::new(entity)),
    )
  }
  let schema = @axiom.Schema::compile([
    @axiom.SchemaModule::new(
      "storage",
      entities=[workspace, file],
      interactions=[
        create("CreateWorkspace", "Workspace"),
        create("UploadFile", "File"),
      ],
      computation_bindings=[used_bytes],
    ),
  ])
  let db = @axiom.SqliteDriver::open_memory()
  let app = @axiom.new_controller(schema, db)
  app.register_action("CreateWorkspace", async fn(write, request) {
    let _ = write.create_fact("Workspace", request.payload.to_map())
  })
  app.register_action("UploadFile", async fn(write, request) {
    let _ = write.create_fact("File", request.payload.to_map())
  })
  app.setup()

  // Upload two files and read the total.
  let id = app
    .dispatch(
      "CreateWorkspace",
      @axiom.InteractionContext::new(
        payload=Map([("name", @axiom.SqlValue::Text("Studio"))]),
      ),
    )
    .latest_record("Workspace")
    .unwrap()
    .id()
    .unwrap()
  for size in [1200L, 800L] {
    let _ = app.dispatch(
      "UploadFile",
      @axiom.InteractionContext::new(
        payload=Map([
          ("workspace_id", @axiom.SqlValue::Text(id)),
          ("size_bytes", @axiom.SqlValue::Int(size)),
        ]),
      ),
    )
  }
  let studio = app
    .find_one("Workspace", @axiom.MatchExp::Eq("id", @axiom.SqlValue::Text(id)))
    .unwrap()
  assert_eq(studio.get("used_bytes"), Some(@axiom.SqlValue::Int(2000L)))
  @axiom.close_driver(db)
}
```

</details>

## What you stop writing

| Today you maintain | With Axiom you declare |
| --- | --- |
| Counter and total updates in every handler | "This field is the count, sum, max or latest of those records" |
| Scattered `if status == …` checks | The states, and the moves allowed between them |
| An outbox table, a poller, timeouts, and guards against late callbacks | An external process with a timeout; stale results are ignored |
| Hand-written backfill scripts | The next version of the schema; Axiom migrates and backfills |
| Remembering to strip secrets and erase personal data | "This field is a secret", "this field is personal data" |
| Choosing isolation levels and indexes by hand | Usually nothing: both are inferred from your declarations |

## Built for people and for AI agents

When the rules live in one declaration, there is one place to read and one place to change. That suits a new teammate, and it suits a coding agent even better.

Before anything runs, Axiom checks the whole set of rules. Two rules that write the same field are rejected. A protected action with no access policy is rejected. A handler for something you never declared is an error that suggests the name you probably meant.

## Get started

You need the [MoonBit toolchain](https://www.moonbitlang.com/download/). Axiom is not on mooncakes.io yet, so add it to your project as a local checkout:

```bash
git clone https://github.com/fluxionlab/axiom deps/axiom
```

Create `moon.work` next to your `moon.mod`:

```text
members = [
  ".",
  "deps/axiom",
]
```

Add the dependency to `moon.mod`, and `"fluxionlab/axiom"` to the imports in your `moon.pkg`:

```text
import {
  "fluxionlab/axiom@0.1.0",
}
```

Start on SQLite, which needs no server, and move to PostgreSQL when you are ready. Your rules stay the same. The [guide](src/guide.mbt.md) covers access policies, state machines, background jobs, migrations and record IDs, each with an example you can run.

## Good to know

- Runs as a native binary, or on Node.js 26.
- Supports PostgreSQL and SQLite. MySQL is not planned.
- Axiom is the data and rules layer. Bring your own HTTP server and job runners.
- Version 0.1.0: the API can still change before 1.0. [Questions and bug reports](https://github.com/fluxionlab/axiom/issues) are welcome.

## Part of FluxionLab

One language, [MoonBit](https://www.moonbitlang.com), from the database to the screen. Each project works on its own.

| Project | What it gives you |
| --- | --- |
| [delta](https://github.com/fluxionlab/delta) | State that updates itself, for values and collections |
| [facet](https://github.com/fluxionlab/facet) | Web apps, without a virtual DOM |
| [basis](https://github.com/fluxionlab/basis) | iOS and Android apps with real native views |
| [prism](https://github.com/fluxionlab/prism) | macOS and Windows desktop apps |
| **axiom** (you are here) | Backends: declare the business rules, keep the data right |
| [layout](https://github.com/fluxionlab/layout) | Flexbox and Grid anywhere, no browser needed |
| [locus](https://github.com/fluxionlab/locus) | 2D scenes that redraw only what changed |
| [headless](https://github.com/fluxionlab/headless) | The hard logic behind lists, trees, text and popovers |
| [facet-benchmark](https://github.com/fluxionlab/facet-benchmark) | facet measured against Solid, Vue and Svelte |

## License

Apache-2.0
