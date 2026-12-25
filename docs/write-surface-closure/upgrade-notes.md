# 升级说明：写入只经声明

写给使用 axiom 的应用开发者。升到含本次改动的版本，公开接口与行为有下面这些变化，各节按紧要程度排列。

一句话：应用不能再直接写库。基础事实经交互处理器或事件源写入，计算只能写 schema 里声明给它的目标。读的方法没有变，变的是 `Get` 交互读到什么（第 7.3 节）。

带 `@kernel.Cap` 参数的函数，应用调用不到：这个类型在 axiom 的内部包里，模块之外造不出它的值。

## 1. 先做：升级库里已有的数据

库里保存的几种内部格式变了，**没有随附升级工具**，要照下面的次序自己做。新版本在一个控制器里查过一次没有旧数据之后就不再查，所以旧版本的进程必须先全部停掉：此后仍在运行的旧版本再写入的旧数据，不一定会被发现。

新建的库不用做这一节。

### 1.1 次序

先在库的副本上从头到尾走一遍，再对正式的库做。

1. **停掉业务写入，等异步任务做完。** 旧版本的应用不再接收请求，只留着处理异步任务的进程，直到第 1.4 节列出的任务表里没有 `pending` 与 `success` 的行。没有这种任务表的跳过。等不完的也可以往下走，第 5 步会把任务带过去。
2. **停掉全部旧版本进程，备份。**
3. **把代码改到新版本**（第 2 至 10 节），能编译，先不启动。第 4 步要用新版本的 schema。
4. **改写旧键**：计算的状态与计时器（第 1.3 节）。做完之后，那里的两句查询都应当没有结果。序列的作用域里有很大的数的，键也变了，不用改，见第 1.3 节末尾。
5. **给任务表改名**（第 1.4 节）。必须在下一步之前。
   关系的端点改了名的（例如原来叫 `link` 的，第 7.6 节），外键列与连接表也在这时改名。
6. **PostgreSQL：把文字列改成 `COLLATE "C"`**（第 8 节）。每个库都要；没有改的，下面两步里补基线与 `setup` 都会拒绝。语句由新版本给出，照它执行：
   - 用新版本的 schema 建一个**不挂迁移钩子**的控制器，调 `controller.setup_with_mode(Attach)`。它只查、不写，报错里有全部语句；执行完再调一次，不报错就是改完了。用不用 `MigrationEngine` 都可以这样做。
   - 不用 `MigrationEngine` 的，直接启动新版本也一样：`setup()` 在建表之前拒绝，给出同样的语句。
   - 用 `MigrationEngine` 的，**直接启动不一定给语句**：清单里的模型与新版本的不同，先报 `ManifestMismatch`；有表而没有清单，先报缺基线（`MigrationBaseline`）。这两种报错里都没有语句。模型相同的才给。
   - 库里已有清单、下一步又不必补基线的，可以跳过这一步：迁移会自己改（第 8 节）。要补基线的不能跳过。
7. **补基线，再迁移**（第 1.5 节）。只有用 `MigrationEngine` 的库，或有派生值要重算（第 1.6 节）的库，有这一步。**旧版本上没有声明的计算，不先补基线，迁移会逐个要求裁定它名下的状态。**
8. **启动新版本。** 用 `MigrationEngine` 的，`setup` 应当返回 `Exact`；不用的，`setup()` 会建出缺的表。

### 1.2 每种旧数据的去处

| 旧数据 | 去处 |
|---|---|
| `_RealDictionary_` 里计算的状态，全部种类 | 改写键，值不动（1.3） |
| 已经不再声明的计算留下的状态 | 删掉（1.3） |
| 序列的计数器，作用域里有超过 2^53 的浮点数，或位数很多的 JSON 数 | 键的写法变了，不用改：从旧计数器接着发，可能跳号（1.3 末尾） |
| `_ScheduledTrigger_` 里计算设的、还没有触发的计时器 | 改写键；不再声明的计算的，删掉（1.3） |
| 名字会变的任务表 | 等任务做完；做不完的，连表改名带过去（1.4） |
| 名字不变的任务表 | 不动 |
| `__axiom_ep_settled__:` 开头的键，已经触发、取消或进了死信的计时器 | 不动 |
| 以前可能已经算错的派生值 | 能重算的，换 `version` 用迁移重算；不能重算的见 1.6 |

**不要用删掉状态代替改写。** 状态删掉之后，计算不会自己从头算起：

- `KeyedProjection` 会忘记每一行投影来自哪些来源。之后删掉其中一个来源，投影行就被删掉，尽管别的来源还在。这种计算迁移也重算不了（第 1.6 节）。
- 由数据产出行的 `Transform` 认不出已有的行。
- 序列从 `initialize_from` 或起始值重新起号，发过的号可能再发一次。
- 状态机、事件驱动的计算与应用自己存的状态，从初始值开始。

### 1.3 改写旧键

库里只要还有一行旧格式的状态，访问**任何**计算状态都会报 `StorageError::OlderInternalState`，不再声明的计算留下的行也算。旧格式的计时器不会触发：到期时报错，重试用尽后进死信；在它对应的那一行上再设或取消计时器，也报 `OlderInternalState`。查有没有：

```sql
SELECT "key" FROM "_RealDictionary_"
WHERE substr("key", 1, 8) = '__axiom_'
  AND substr("key", 1, 16) <> '__axiom_state__:'
  AND substr("key", 1, 21) <> '__axiom_ep_settled__:';

-- 有这张表的库
SELECT "trigger_key" FROM "_ScheduledTrigger_"
WHERE "trigger_kind" = 'realtime' AND "status" IN ('pending', 'leased')
  AND substr("trigger_key", 1, 18) <> 'computation_timer:';
```

新键一律由库函数算出，不要自己拼。旧键与新键的对照，`〈id〉` 是计算的 id，`〈宿主〉` 是宿主行的 id；目标是全局值时旧键在这里写 `__global__`，新键给 `host_id=None`：

| 旧键 | 新键：`@storage.internal_state_key(owner, slot)`，`owner` 除注明的以外都是计算的 id |
|---|---|
| `__axiom_agg_item__:〈id〉:〈宿主〉:〈关系行〉` | `JoinItem(host_id~, link_id~)` |
| `__axiom_sum__:〈id〉:〈宿主〉` | `Sum(host_id~)` |
| `__axiom_avg__:〈id〉:〈宿主〉` | `Average(host_id~)` |
| `__axiom_bool__:〈id〉:〈宿主〉` | `BooleanCounters(host_id~)` |
| `__axiom_ext__:〈id〉:〈宿主〉` | `Extremum(host_id~)` |
| `__axiom_sm__:〈id〉:〈宿主〉` | `StateMachine(host_id~)` |
| `__axiom_rt__:〈id〉:〈宿主〉:last`、`:next`、`:gen` | `RealTime(part~, host_id~)`，`part` 依次是 `LastTime`、`NextTime`、`Generation` |
| `__axiom_kp_key__:〈id〉:〈键的 JSON〉` | `ProjectionKey(canonical_key~)` |
| `__axiom_kp_src__:〈id〉:〈来源别名〉:〈来源行〉` | `ProjectionSource(source_alias~, source_id~)` |
| `__axiom_tf__:〈id〉:〈来源行〉` | `TransformSource(source_id~)` |
| `__axiom_tf_idx__:〈id〉` | `TransformIndex` |
| `__axiom_seq__:〈序列名〉:〈范围的 JSON〉` | `SequenceCounter(scope_json~)`，`owner` 是序列的名字 |
| 其余以 `__axiom_` 开头的，是应用自己取名的状态 | `Application(name~)`，`name` 与新代码里用的相同 |

| 旧的 `trigger_key` | 新键 |
|---|---|
| `realtime:〈id〉:〈宿主〉` | `@storage.ComputationTimer::{ computation_id, name: None, host_id }.key()` |
| 其余的，是应用自己的计算设的 | 同上，`name` 是 `Some(…)`，与新代码里 `schedule_timer` 用的相同 |

- **id 里有冒号**（例如 `global:total`），宿主行的 id 里也可能有，所以不能按冒号切，要拿已知的 id 去对。`schema.resolved_bindings()` 列出全部计算，`computation_id()` 给出 id；没有写明 `id` 的计算，两个版本的 id 相同。
- **旧版本上经 `register_computation` 登记的 handle**，旧键里是 handle 自己报的 id，新键要用 schema 里声明的 id。
- `_ScheduledTrigger_` 只改 `trigger_key`，`spec_name` 与其余各列不动。

下面这一段照上面两张表做，可以直接用。放在应用自己的升级程序里，连新版本的 schema 一起编译：

```moonbit
///|
/// `old` 可能对应的新键。`ids`：旧版本上自报 id 的计算，自报的 id → 现在的计算 id。
fn new_keys(
  schema : @axiom.Schema,
  ids : Map[String, String],
  old : String,
) -> Array[String] {
  let found : Array[String] = []
  let add = (key : String) => if !found.contains(key) { found.push(key) }
  let after = (start : String) => old.strip_prefix(start).map(s => s.to_owned())
  let host = (id : String) => if id == "__global__" { None } else { Some(id) }
  // 每个冒号处切一刀：id 里也可以有冒号
  let cuts = (text : String) => {
    let parts = text.split(":").map(s => s.to_owned()).collect()
    Array::makei(parts.length() - 1, i => {
      (parts[:i + 1].to_owned().join(":"), parts[i + 1:].to_owned().join(":"))
    })
  }
  for binding in schema.resolved_bindings() {
    let id = binding.computation_id()
    let state = (slot : @storage.InternalStateSlot) => {
      add(@storage.internal_state_key(id, slot))
    }
    if binding.spec is ScopedSequence(spec) &&
      after("__axiom_seq__:" + spec.name + ":") is Some(scope) {
      add(
        @storage.internal_state_key(
          spec.name,
          SequenceCounter(scope_json=scope),
        ),
      )
    }
    let old_ids = [id]
    for reported, now in ids {
      if now == id {
        old_ids.push(reported)
      }
    }
    for own in old_ids {
      let rest = (kind : String) => after("__axiom_" + kind + "__:" + own + ":")
      if rest("sum") is Some(h) {
        state(Sum(host_id=host(h)))
      }
      if rest("avg") is Some(h) {
        state(Average(host_id=host(h)))
      }
      if rest("bool") is Some(h) {
        state(BooleanCounters(host_id=host(h)))
      }
      if rest("ext") is Some(h) {
        state(Extremum(host_id=host(h)))
      }
      if rest("sm") is Some(h) {
        state(StateMachine(host_id=host(h)))
      }
      if rest("rt") is Some(tail) {
        for
          name, part in (
            { ":last": LastTime, ":next": NextTime, ":gen": Generation } :
            Map[String, @storage.RealTimePart]) {
          if tail.strip_suffix(name) is Some(h) {
            state(RealTime(part~, host_id=host(h.to_owned())))
          }
        }
      }
      if rest("agg_item") is Some(tail) {
        for cut in cuts(tail) {
          state(JoinItem(host_id=cut.0, link_id=cut.1))
        }
      }
      if rest("kp_key") is Some(key) {
        state(ProjectionKey(canonical_key=key))
      }
      if rest("kp_src") is Some(tail) && binding.spec is KeyedProjection(spec) {
        for source in spec.sources {
          if tail.strip_prefix(source.alias_name + ":") is Some(row) {
            state(
              ProjectionSource(
                source_alias=source.alias_name,
                source_id=row.to_owned(),
              ),
            )
          }
        }
      }
      if rest("tf") is Some(row) {
        state(TransformSource(source_id=row))
      }
      if old == "__axiom_tf_idx__:" + own {
        state(TransformIndex)
      }
      if after("realtime:" + own + ":") is Some(h) {
        add(
          @storage.ComputationTimer::{
            computation_id: id,
            name: None,
            host_id: host(h),
          }.key(),
        )
      }
    }
  }
  found
}

///|
/// 改写库里全部旧键。`decided`：由人定的键，旧键 → 新键，`None` 是删掉。
/// 有定不下来的就什么都不改，把它们连同可能的新键交回。
/// 库里没有 `_ScheduledTrigger_` 表时给 `timers=false`。
async fn rewrite_keys(
  db : &@axiom.DatabaseDriver,
  schema : @axiom.Schema,
  ids : Map[String, String],
  decided : Map[String, String?],
  timers~ : Bool = true,
) -> Array[(String, Array[String])] {
  let d = db.dialect()
  let undecided : Array[(String, Array[String])] = []
  let work : Array[(String, String, String?)] = []
  for
    table, query in {
      "_RealDictionary_": "SELECT \"key\" AS \"k\" FROM \"_RealDictionary_\" WHERE substr(\"key\", 1, 8) = '__axiom_' AND substr(\"key\", 1, 16) <> '__axiom_state__:' AND substr(\"key\", 1, 21) <> '__axiom_ep_settled__:'",
      "_ScheduledTrigger_": "SELECT \"trigger_key\" AS \"k\" FROM \"_ScheduledTrigger_\" WHERE \"trigger_kind\" = 'realtime' AND \"status\" IN ('pending', 'leased') AND substr(\"trigger_key\", 1, 18) <> 'computation_timer:'",
    } {
    if table == "_ScheduledTrigger_" && !timers {
      continue
    }
    for row in db.query(query, []) {
      guard row.get("k") is Some(Text(old)) else { continue }
      match (decided.get(old), new_keys(schema, ids, old)) {
        (Some(choice), _) => work.push((table, old, choice))
        (None, [key]) => work.push((table, old, Some(key)))
        (None, keys) => undecided.push((old, keys))
      }
    }
  }
  if !undecided.is_empty() {
    return undecided
  }
  let tx = db.begin_transaction(Serializable)
  errdefer db.rollback(tx)
  for item in work {
    let (table, old, choice) = item
    let column = if table == "_RealDictionary_" {
      "\"key\""
    } else {
      "\"trigger_key\""
    }
    let _ = match choice {
      Some(key) =>
        tx.execute(
          "UPDATE \"\{table}\" SET \{column} = \{d.placeholder(1)} WHERE \{column} = \{d.placeholder(2)}",
          [Text(key), Text(old)],
        )
      None =>
        tx.execute(
          "DELETE FROM \"\{table}\" WHERE \{column} = \{d.placeholder(1)}",
          [Text(old)],
        )
    }
  }
  db.commit(tx)
  []
}
```

例如：

```moonbit
let left = rewrite_keys(
  db,
  schema,
  // 旧版本上自报 id 为 my-total 的 handle，现在声明的 id 是 orderTotal
  { "my-total": "orderTotal" },
  {
    // 应用自己取名的状态与计时器
    "__axiom_visits": Some(@storage.internal_state_key("visits", Application(name="visits"))),
    "remind:o1": Some(
      @storage.ComputationTimer::{ computation_id: "reminder", name: Some("remind"), host_id: Some("o1") }.key(),
    ),
    // 不再声明的计算留下的
    "__axiom_avg__:Order.oldMean:o1": None,
  },
)
```

交回的不是空的，就是有的键定不下来，这时库没有改动。没有可能的新键的，是应用自己的状态、自报 id 的计算，或不再声明的计算；多于一个的，是宿主行或计算的 id 里有冒号：用 `@storage.decode_internal_state_key`（计时器用 `@storage.ComputationTimer::from_key`）读出每个候选里的宿主，留下真的存在的那一个。逐个定下来，写进 `ids` 或 `decided`，再跑一次。

以前的迁移与异步回写（`async_return`）弄丢的计时器不会补上，要等宿主行下次更新，或换计算的 `version` 重算。

**序列的计数器：作用域里有很大的数、或位数很多的数时，键变了，但不用改。** 只有 `ScopedSequence` 的作用域有一项的类型是 `Float` 或 `Json` 的受影响：

- **`Json`**（OOS-167）：以前里面的数先变成浮点数再写进键，`{"n": 9007199254740992}` 与 `{"n": 9007199254740993}` 共用一个计数器。现在按写下的数分开，各有各的计数器。换了键的，是有效数字超过 15 位、与以前键里的数不是同一个的数，不论大小（`0.10000000000000000001` 以前与 `0.1` 同一个键），以及超出浮点数范围的数（`1e400`）。
- **`Float` 与 `Json`**：绝对值在 2^53 与 2^65 之间的浮点数，更早的版本写成最短的文本，例如 1152921504606846976 写成 `1152921504606847000`；现在写它本身。

别的键与以前逐字相同。换了键的作用域第一次用到时，框架读它以前的键，**从旧计数器的值接着发**；派发、预留、`setup()` 与迁移的起算（`ScopedSequenceSeedMode::Max`）都是，两种库都一样。`Replace` 照旧只看行里的号。旧的计数器留着，不要删。

- 用 `reserve_sequence_range` 预留、没有写进行里的号，也不会再发一次：旧计数器记着。
- **先把旧版本的进程全部停掉，再启动新版本。** 旧计数器只在新键第一次建计数器时读一次。此后旧版本若还在发号，它走的仍是旧键，新版本看不见，同一组就会重号。
- **旧版本停掉之后，可能跳号，不会重号。** 旧计数器是几组共用的，分出来的每一组都从它现在的值往后发。例如旧计数器到 3，两组的下一个都是 4；其中一组发到 10 之后，第一次用到的另一组从 11 开始。
- 新建的库也一样：`…993` 一组第一次发号时，若 `…992` 一组已经发到 5，就从 6 开始，不从 1 开始。框架分不出那个计数器是哪个版本写的。
- 分开之后，两组会各自发出相同的号，例如都有 4。目标列上另有唯一约束、而约束里没有作用域这一列的，会冲突，先核对。以前已经发出的号不变。

`KeyedProjection` 的键列是这样的浮点数时，内部状态的键也变了，但不用改：在 SQLite 上用旧版本造的库试过，升级后加、删、改来源，投影行与一直用旧版本时相同。

### 1.4 异步计算的任务表

只涉及目标是几列（`Properties`）的异步计算。旧表名用声明里的列序，新表名用按字母排过序的，所以**声明的列不是字母序的，就要改名**。写明了 `task_record_name` 的不用改名。

以声明成 `[nb, name]` 的为例。先看任务做完没有：

```sql
SELECT count(*) FROM "_AsyncTask_Order_nb_name" WHERE "status" IN ('pending', 'success');
```

然后不论是否等到零，都改名（新名字可以用 `engine.task_table_name(计算 id)` 得到）：

```sql
ALTER TABLE "_AsyncTask_Order_nb_name" RENAME TO "_AsyncTask_Order_name_nb";
```

改名之前不要让新版本在这个库上建表，否则新名字已被占用。

新鲜度策略是 `ByComputationGlobal` 的，任务行里的新鲜度键也含着列的次序。声明的列不是字母序，就一并改写，写明了 `task_record_name` 的也要：

```sql
UPDATE "_AsyncTask_Order_name_nb" SET "freshness_key" = 'Order.[name,nb]'
WHERE "freshness_key" = 'Order.[nb,name]';
```

忘了改名，旧任务就不再有人读：用 `MigrationEngine` 的，补基线与 `setup` 报 `SchemaSuperset`，写明少哪张任务表；不要照着错误里的语句建一张空的，先把旧表改名。不用的，`setup()` 建一张空的新表。

`setup()` 会给还没有值的行重新排任务，旧任务因此作废，由新的代替。旧版本每次启动也是这样。

### 1.5 补基线，再迁移

**先补基线。** 用只为升级而改的 schema（`schema`）建一个控制器（`controller`），`db` 是它用的 driver，依次调：

```moonbit
// 建旧库里缺的索引与计时器表，已有的不动
@storage.ERStorage::new(schema, db.dialect()).setup(db)
for sql in @axiom.scheduled_trigger_setup_statements(
  @storage.SchemaDialect::from_dialect(db.dialect()),
) {
  let _ = db.execute(sql, [])
}
// 库里已有发件箱、异步任务表的，再各执行一组：outbox_setup_statements(…)，
// queue_note_statements(db.dialect(), 任务表名)。用到大对象的不能省，见第 9 节
let _ = @migration.MigrationEngine::new().create_migration_baseline(controller)
```

前面几句不能省。补上声明的极值、带条件的计数、序列等，可能多要一个索引，缺了，补基线报 `SchemaSuperset`（`missing-managed-index`）。旧库没有 `_ScheduledTrigger_`、`_DispatchIdempotency_` 等框架自己的表，或它们缺列、缺索引的，补基线与 `setup` 都报 `SchemaSuperset`，附上建表的语句。

最后一句把这份 schema 记成库现在的样子，不改列，也不重算。这份 schema 与旧版本的相比，只放这些改动：

- 旧版本上没有声明的计算，补上声明；
- 同名的序列改了名（第 7 节）；
- 关系的端点改了名，库里已经照第 7.6 节改过；
- 新版本不接受的声明，去掉了。

**`version` 都不变，别的改动先不放。** 库里没有的列与换了类型的列，它报 `SchemaSuperset`；换了的 `version` 它不报错，照样记下，那个计算以后就不会重算了。

不补基线、直接迁移，要多做裁定，也容易丢东西：

- 旧版本上没有声明的计算，对迁移来说是新的。库里它名下有状态或等着的计时器时，差异里会列出 `UnclaimedComputationState`，要逐项裁定 `Keep` 或 `Discard`，没有裁定就在动手之前拒绝；由数据产出行的 `Transform` 只能选 `Discard`。照差异推荐的批准，状态机的列会被清空；要留下现有的值或行，接管一项选 `takeover-preserve-existing`，计算一项选 `StateOnly`，实体与关系上的行也可以这样留下（由数据产出行的 `Transform` 除外；`KeyedProjection` 要同时选 `Keep`）。

**再迁移。** 另改了 schema，或有第 1.6 节要重算的，才有这一步。换上完整的 schema，用 `generate_migration_diff` 列出差异，逐项定下来，`approve_migration_diff` 之后交给 `migrate`。要留意：

- 处理器登记的名字，用差异里那一项的 `data_context`，并且在调 `generate_migration_diff` 时就给它。否则试算不了，待删的行（`DestructiveScope`）列不出来：名单是空的，原因里写明；照批之后，真要删行时仍会拒绝。
- 异步计算选了 `Unchanged` 或 `StateOnly` 的，同时列出的 `AsyncCompletionHandler` 不要给，给了会报错。

schema 里有任一计算时，迁移与经 `MigrationSetupHook` 的建库会多建一张 `_ScheduledTrigger_` 表。接上已有的库与补基线也要求这张表在，即使没有声明触发器与外部过程；以前没有这两样就不要求。这是有意的：计算也会设计时器，缺了表要到第一次设的时候才失败。没有的，报错里有建表语句，或迁移一次，由迁移建上。

### 1.6 以前可能已经错了的派生值

下面几种缺陷已修，但库里的旧值不会自动改正：

- 动作或计算接住了一次写到一半的失败，又正常提交（第 4 节）。
- 计算经上下文写了行，却没有把事件交回；依赖这些行的计算没有更新。
- 任务表与某个记录、视图或字典同名（第 6 节）。
- 几列一组的异步计算，为一行当场得出结果时，删掉了其它行还没有应用的任务。
- 过滤关系的定义里写了层级条件，视图里却是全部连接；以这种视图为来源的计算都算多了（第 7.4 节）。
- SQLite 上，过滤关系的定义比较小数位不同的两个十进制列，比的是存储的整数，成员是错的（第 7.4 节）。
- 关系的端点声明在视图上，而且是一对一或多对一，对面那一侧的聚合（计数、求和等）：来源离开视图时没有减，回来时又加了一次。只有同时有别的声明要读来源的这一列时才对。关系声明在合并实体（或它的视图）上、聚合的是一个视图时也一样。
- 聚合的字段写了别的记录的列（`value_field="owner.points"`）：`Summation`、`WeightedSummation`、`Average` 一直是 0，`Min`、`Max`、`LatestBy` 一直是 null（第 7.5 节）。
- 聚合的条件里写了 `Exists`、`HierarchyMatch`，或在内存里求值时写了一边在别的记录上的 `FieldRef`（第 7.5 节）。
- 依赖了由别的行决定的视图（条件里有 `HierarchyMatch`、`Exists`、`NotExists`）的计算、发件箱与副作用（第 7.6 节）。
- 合并实体的两个输入有同名的关系端点，或一个输入的关系端点与另一个输入的属性同名：以这条关系为来源的 `Transform` 多产出行，经这个名字筛选的计数是 0（第 7.6 节）。
- 目标是几列的自定义计算与异步计算、没写依赖的异步定义，建行之后没有随依赖重算（第 5.7 节）。
- 到期触发器的目标执行了两次，或在取消之后执行（第 6 节）。这不是派生值，要按业务核对。
- 没有挂计时器引擎时设的计时器、引擎里没有定义的异步计算的任务，从来没有存下（第 5.4、6 节）。
- 已应用的异步任务又应用了一次（第 6 节）。
- 补丁把放不下的数存成了别的数（第 5.7 节）。
- 迁移重算时，目标装不下的结果被丢掉，行上留着旧值（第 5.2 节）；目标是几列的异步计算照推荐选了 `Changed`，处理器交回的值没有写（第 8 节）。

- 读一个没有写过的字典、而字典声明了 `default_value` 的计算，以前按空算（第 7.1 节）。

用到的，看有关的计算是哪一种：

| 计算 | 怎样改正 |
|---|---|
| 目标是列或全局值、由数据得出的（计数、求和、平均、`Every`、`Any`、极值、`LatestBy`、`RealTime`、由数据算的 `Custom`），以及由数据产出行的 `Transform` | 给它一个新的 `version`（字典与列上是 `computation_version`），迁移时选 `Changed`。**`version` 不变就不会重算** |
| 目标是列或全局值、由事件驱动的（状态机等） | 同上，还要给 `event_rebuild` 处理器，由它交回每一行的正确值；它交回 `None` 的行不动 |
| 目标是一列或几列的异步计算 | 同上，还要给 `async_completion` 处理器，由它交回每一行的值；目标是几列的，交回一个 JSON 对象，写明各列的值，没有写到的列不动。没有应用的任务会作废 |
| `KeyedProjection`，以及目标是实体或关系的 `Custom` | 迁移重算不了，`migrate` 报 `UnrebuildableComputation`，库不变。`KeyedProjection` 错了的行，经交互把来源行的值改成另一个，对应的投影行就会重新算出 |

### 1.7 试过什么

在 SQLite 与 PostgreSQL 上都走过（PostgreSQL 上 native 与 js 都跑，结果相同）；下面没有注明的，两种库都试过。用旧版本造库，照本节升级，再与新版本从头造的库做同样的操作，逐表比较行、派生值、状态与计时器，结果相同；只有第 1.6 节重算过的计算，状态要到下次有关的事件时才重建。

- **状态与计时器**：第 1.3 节表里的每一种，宿主行与全局值两种目标，自报 id 的、应用自己取名的、id 里有冒号的。
- **补上声明的计算**：目标是一列（应用自己的计数、状态机）、几列（自己的计数、异步）、全局值与实体（自己的计数），状态都不能由数据重算。只补基线的，与补基线之后再迁移的（改列的类型（PostgreSQL 上是可空性），加列、实体、计算与交互，换一个计数的 `version`），都走过。内置的只试了极值、带条件的计数与序列，先建索引再补基线。
- **任务表**：两列的，改名、补基线之后送达；字母序的只在 SQLite 上试过。`ByComputationGlobal` 的，PostgreSQL 上改名、改新鲜度键、补基线之后送达；SQLite 上试的是不补基线、迁移时选 `Unchanged`。三列的、写明了 `task_record_name` 的只在 SQLite 上试过，也是后一种走法。
- **PostgreSQL 上改名与 id**：任务表的约束、索引与 id 序列留着旧名字，仍属于这张表，任务的 id 接着发。之后的迁移或 `setup()` 会按新名字再建索引，与旧的重复，不影响结果。新记录的 id 从旧库最大的 `rec_` 编号之后接着发，不重复；第 1.5 节建索引与计时器表的几句重复执行，库不变。
- **重算**：第 1.6 节的各行。事件驱动的只试了状态机；由数据算的 `Custom` 只试了目标是列的。

**没有试过**：宿主是关系的计算；目标是关系的只试了应用自己的计数。PostgreSQL 上还没有试：`LatestBy` 与由数据算的 `Custom` 的重算，超过 63 字节的表名（OOS-24）。请先在副本上做。

## 2. 直接写库的代码：改成交互

| 原来 | 现在 |
|---|---|
| `Controller::create_fact`、`create_facts_batch`、`update_fact`、`delete_fact`、`create_relation`、`update_relation`、`delete_relation`、`atomic_increment`、`atomic_compare_and_set` | 声明一个交互，用 `Controller::register_action` 登记处理器，在处理器里调 `ActionWriteContext` 的同名方法，再 `dispatch` |
| `BusinessTransactionScope` 上的同样九个方法 | 在业务事务里 `scope.dispatch(…)` 上面那样的交互 |
| `ManagedRuntime::create_fact`、`create_facts_batch` | 同上，经 `ManagedRuntime::dispatch` |
| `Controller::run_in_storage_transaction` 与 `StorageTransactionScope` | `Controller::run_in_business_transaction`；写经 `dispatch`，读用作用域的读方法 |
| `TransactionalAuditContext::create_fact`、`create_facts_batch` | 审计回调只能读；要与业务写入同事务的记录，由交互处理器写，或声明成计算。回调报错仍使事务回滚。「每个事务一行汇总」目前没有声明式的写法 |
| `ERStorage` 的写方法：`create*`、`update*`、`delete*`、`upsert_by_key*`、`compare_and_set_*`、`atomic_*`、`ensure_record_by_key_in_tx`、`set_global_value*`、`lock_global_key_in_tx`、`delete_beyond_cap_window_in_tx`、幂等记录的三个方法 | 带 `Cap`，应用不能调用。改法同第一行；保留期清理用 `Controller::maintain_entity_retention` |
| `with_transaction`（根门面与 `driver` 包） | 根门面不再导出，`driver` 包的带 `Cap`。用 `run_in_business_transaction` |

`Controller::claim_idempotency_in_tx`、`propagate_mutations_in_tx`、`propagate_mutations_with_phase1_in_tx` 与 `Scheduler::new_with_schema` 是内核各包之间用的，现在带 `Cap`；`Controller::finish_idempotency_in_tx` 删去了。经 `dispatch` 写入时，幂等与传播由内核完成。

```moonbit
// 原来
let _ = ctrl.create_fact("Item", { "name": Text("a") })

// 现在：schema 里声明交互 createItem，然后
ctrl.register_action("createItem", async fn(wctx, ictx) {
  let _ = wctx.create_fact("Item", ictx.payload)
})
let _ = ctrl.dispatch("createItem", ctx)
```

为什么：直接写绕过准入条件、策略、载荷校验与事件记录，也能写到声明没有给它的列。

- 应用的测试与导入数据同样经交互。`Controller::test_writer` 只供 axiom 自己的测试，应用取不到它要的参数。
- `BusinessTransactionBoundaryCode` 少了 `NestedStorageTransaction` 与 `DispatchInNonBtTransaction` 两项，匹配它的代码要删掉这两支。

## 3. 业务事务与动作：新的拒绝

- **隔离级别要够。** 在业务事务里派发的交互需要更严的级别时，报 `RuntimeError::InsufficientIsolation(interaction~, required~, actual~, business_transaction_name~)`，什么都不执行。照 `required` 打开业务事务。登记了动作处理器的非 `Get` 交互，所需级别取全部计算绑定里最严的一级。逐项匹配 `RuntimeError` 的代码要加这一支。
  - 计划没有料到、派发途中才碰到要 `Serializable` 的计算的（例如钩子补的变更），也报这个错误，这次派发退回到它的保存点。以前在 `ReadCommitted` 下照算。在 `ReadCommitted` 的业务事务里，回调自己抛出的 `RequireSerializableRetry` 现在也换成它。
- **保存点里只用回调收到的作用域。** 在 `with_savepoint` 的回调里用外层的变量派发、开保存点或读，报 `Reentrant`。一个作用域上不能同时开两个保存点。
- **一次一件事。** 派发运行时，同一作用域上的读、另一次派发、开保存点都报 `Reentrant`；有读在运行时，派发与开保存点报 `Reentrant`。要先等前一件做完。读与读可以同时发起，但 native 的 PostgreSQL 驱动仍会拒绝同一连接上真正同时发出的第二条语句。
- **`Abort` 之下，任何一次没有成功的派发都使事务不能提交**，包括因参数不合法或上面几条而被拒绝的，接住了错误也一样。
- **过期不能再用。** 留着 `ActionWriteContext` 或业务事务的作用域，在动作、保存点或事务结束之后再调用，会报错；作用域的 `is_active` 为 `false`。读结束时它的作用域已经结束的，报 `Aborted`。
- **结束之前要等完自己启动的操作。** 动作返回时还有它启动的读写在运行，派发失败并回滚；在业务事务里，整个事务不能提交，`Continue` 之下也一样。保存点的回调结束时还有派发或保存点在运行，报 `Aborted`。
- **取消派发**（例如 `@async.with_timeout`）会回滚这次派发。PostgreSQL 的 native 上，若正等着语句的回答，会失去连接，整个事务不能提交。js 上这种等待不能取消，派发可能照常完成并返回结果。
- `ActionWriteContext::schedule_erase_subject` 现在 `raise RuntimeError`：动作结束之后再登记会报错，以前可能悄悄丢掉。
- **PostgreSQL 上，文本里有 NUL 的一律拒绝**，不论是列值、条件还是 `id`：报 `QueryFailed(sqlstate="22021")`，`native` 与 `js` 相同，什么都没有发出，事务仍然可用。以前 `native` 在 NUL 处截断，不报错，写到或读到的是另一个值。SQLite 能存 NUL，照旧。
- **要存进数据库、或拿去与库里的值比较的文本，有半个字符就拒绝**，两种库、`native` 与 `js` 都一样。半个字符是不成对的 UTF-16 代理项，多半来自按长度截断、切开了表情符号的字符串。语句或参数里有的，报 `QueryFailed(sqlstate="22021")`，什么都没有发出，事务仍然可用；存到库外的大文本报 `InvalidRecord`；要记进事件的请求内容报 `InvalidPayload`，指出是哪一项；`decode_entity_patch_json` 与 `decode_interaction_payload_json` 解码时就报 `InvalidPayload`，不等到写入；数据库的路径或地址里有的，报 `ConnectionFailed`。以前 `native` 进程直接退出，`js` 悄悄存成 `U+FFFD`；文本要写进 JSON 的，后半个字符紧挨着引号、反斜杠或换行时，`js` 的进程也会退出；文本要当作 JSON 来读的，后半个字符在字符串之外时也是。在 `js` 上靠这种替换的应用，现在会收到错误：截断时不要切开代理对，或者自己先替换（`js` 有 `toWellFormed()`）。完整的表情、中文与 `U+FFFD` 本身不受影响。以前已经换成 `U+FFFD` 的数据找不回原文。
- **`atomic_compare_and_set` 的期望值、新值或默认值里有半个字符就拒绝**，报 `QueryFailed(sqlstate="22021")`，不论比较的结果是否相等。以前对字典返回 `false`，对 JSON 列可能让进程退出。
- **读不懂的 JSON 照常报错，不再让进程退出**：翻页的游标、`@migration` 的 `migration_manifest_from_json_string`、`MigrationBatchCheckpoint::from_json_string`、`reserve_sequence_range` 的 `scope_key`，在 JSON 的字符串之外有半个字符时，与别的读不懂的文本报同样的错误。
- **错误与失败记录里的半个字符写成 `U+FFFD`**：抛出的错误，以及发件箱、定时触发器与迁移记下的失败原因。这些是说明，不是值，所以照样记下。外部过程以 `Failed` 报告的内容也按说明处理。动作与回调自己抛出的错误，框架认得的几种（`RuntimeError`、`StorageError`、`DriverError`）每个文本字段都这样换；迁移的处理器抛出的 `MigrationError` 也是。
- **外部过程的 `Completed` 回答里有半个字符的，整个拒绝**，不论在值里还是键名里，也不论声明的补丁用不用得到它：`settle_external_process` 报 `QueryFailed(sqlstate="22021")`。由后台进程的处理器交回的，算这次处理失败：`attempts` 加一，记下原因，重试用完后进死信。以前进程在记下失败之前就退出，这一条会一直重领。
- **不存的请求不因半个字符被拒绝**：交互或事件源不记事件时（例如只读的 `Get`、只发遥测的），载荷里的半个字符不妨碍派发；动作拿它去写库或查询时才拒绝。请求的 `metadata` 不存，也不核对。
- **遥测的载荷里，写不出的那一项只说明没带**：该项的值是 `{"__axiom_payload_omitted__":true}`，其余各项照常带，派发照常成功。就是这一项带半个字符的时候。声明了 `ExternalBlobRef`、超过阈值的项，遥测里只有摘要与长度（第 9 节）。读 `payload_json` 的代码要认得这两种标记。项名或 `user_id` 里的半个字符写成 `U+FFFD`。除此之外，遥测带的内容没有变。
- **字典的键，数据库不能原样存下的，访问时报 `InvalidRecord`**：PostgreSQL 上是带 NUL 的，两种库上都包括带半个代理项的。
- **JSON 套得太深就拒绝**：数组与对象最多一层套一层 256 层。以前到一两千层（`js`）或几万层（`native`）进程直接退出。JSON 列与字典的值报 `InvalidRecord`；声明为 `Json` 的载荷项报 `InvalidPayload`；外部过程的 `Completed` 报 `Storage(InvalidRecord)`，由后台进程的处理器交回的算这次处理失败，重试用完后进死信；交给 `complete_task_as_worker` 的结果也报 `Storage(InvalidRecord)`；异步任务的参数、计时器的载荷报 `ComputationFailed`；`after_dispatch` 与提交之后的处理器交回的报 `ActionFailed`；`rerun_post_commit` 的上下文报 `PostCommitRerun(InvalidInput)`。解码函数读整个 JSON 时按 520 层算，其中的值写入时再按 256 层。没有声明类型的文本不受限制，但按路径从里面取幂等键、要锁的 `id` 或要擦除的主体时，超过 520 层报 `InvalidPayload`；声明成 `String` 的列里放这样的 JSON 照样存，按路径往里取时当作取不到。拒绝的 `params` 与外部过程的 `Failed` 照样收下，256 层以下换成一句说明。
- **库里已有的、超过 256 层的 JSON 列，升级之前先找出来改浅**，不然可能起不来。只要有计算把这一列抄到别处（`Transform`、`KeyedProjection` 的回调把它放进产出的行），`setup()` 要补算这些行时报 `Storage(InvalidRecord)`，应用起不来（挂了迁移引擎、声明又没有变的启动不补算，不受影响）；重建 `Transform` 这些行的迁移也停在这里（`KeyedProjection` 的产出迁移本来就不重建，报 `UnrebuildableComputation`），不分批的库不变，分批的停在那一批，改浅之后可以接着跑；平时改这一行的别的列，引起重算的，同样被拒绝。没有计算抄它的，照旧读得出（到 520 层为止），改别的列也不受影响，发件箱、外部过程的 `input` 与触发器的载荷照样带得出（到 512 层为止）。错误写明是哪个实体的哪一行、由哪一行产出：`the JSON given for 'doc' of a row … of 'Copy' has more than 256 arrays and objects in one another; it is made of the row 'r1' of 'Src'`，要改的是后一行。把那一列改浅，或删掉那一行，就好了。每个 JSON 列查一次，把 `"Src"` 与 `"doc"` 换成自己的表与列：

  ```sql
  -- SQLite。最后一段找的是 SQLite 自己也读不出的，包括超过 1000 层的
  WITH RECURSIVE nested(id, value, depth) AS (
    SELECT "id", "doc", 1 FROM "Src"
    WHERE json_valid("doc") AND json_type("doc") IN ('array', 'object')
    UNION ALL
    SELECT nested.id, item.value, nested.depth + 1
    FROM nested, json_each(nested.value) AS item
    WHERE nested.depth < 257 AND item.type IN ('array', 'object')
  )
  SELECT DISTINCT id FROM nested WHERE depth = 257
  UNION
  SELECT "id" FROM "Src" WHERE "doc" IS NOT NULL AND NOT json_valid("doc");
  ```

  ```sql
  -- PostgreSQL
  WITH RECURSIVE nested(id, value, depth) AS (
    SELECT "id", "doc"::jsonb, 1 FROM "Src"
    WHERE jsonb_typeof("doc"::jsonb) IN ('array', 'object')
    UNION ALL
    SELECT nested.id, item.value, nested.depth + 1
    FROM nested CROSS JOIN LATERAL (
      SELECT value FROM jsonb_array_elements(
        CASE jsonb_typeof(nested.value) WHEN 'array' THEN nested.value ELSE '[]' END)
      UNION ALL
      SELECT value FROM jsonb_each(
        CASE jsonb_typeof(nested.value) WHEN 'object' THEN nested.value ELSE '{}' END)
    ) AS item
    WHERE nested.depth < 257 AND jsonb_typeof(item.value) IN ('array', 'object')
  )
  SELECT DISTINCT id FROM nested WHERE depth = 257;
  ```
- **原子增量的和超出列的范围就拒绝**，两种库都报 `InvalidRecord("the sum overflows '…'")`，什么都不写。`Int` 是 64 位，`Float` 是不能到无穷大，字典的键相同。以前 SQLite 把 `Int` 列悄悄存成浮点数；PostgreSQL 报的是数据库自己的错误。以前已经存成浮点数的要自己改回来，可以用 `typeof(列) = 'real'` 找。
- **序列看行自己带的号**（`allow_manual_value=true`）：收下 5，下一个就是 6（`step` 为 1）；以前计数器不动，会给出重复的号。同一次传播里先看带号的行，再给没有号的发号：空、2、空得到 3、2、4，以前是 1、2、2。计数器只升不降。给定的号大于等于 2^63 的（`Float` 列）报 `ComputationFailed`。库里已有的重号不会改。计数器已经落后于现有的号的，下一次建库或启动时的 `setup()` 让它跟上；挂了迁移引擎、声明又没有变的启动，或只接上库的（`attach`），不做这一步，由下一行自己带一个比现有都大的号，计数器就跟上了。作用域有一项是空的行，带号照旧收下，不动计数器；有值而编不成作用域的（例如空的引用 `id`），以前收下，现在与不带号的行一样报错。自己实现 `ComputationHandle` 的不用改，两个新方法都有默认实现：`applies_creations_first` 说明要不要先看带值的新行，默认不要；`take_in_rows` 在它答「要」、而且是事件型的计算时才调用，默认什么都不做。`setup()` 与迁移把目标里已经有值的行分批交给它，都在给没有值的行发第一个值之前；派发里，别的计算自动建出的宿主行（`auto_create_host`）已经有值的，也交给它。收到的行是单独的一份，怎么改都不影响派发结果与写进库里的值。
- **`setup()` 与迁移给已有的行发号，也守这一条**：给出的号大于这个作用域里已有的全部号。要补号的行与自带号的行混在一起时，先看完自带的，再给空的发。以前两条路都可能给出重复的号，或发完之后计数器落在后面、以后再重复。随之有几处变化：
  - 迁移时宿主里没有号的行，现在得到一个号；以前留空，或报 `InvalidApprovedDiff`。没有号、作用域又是空的行，迁移与 `setup()` 一样报错，错误里写明是哪一行。
  - 重建 `Transform` 等产出的行、而序列自己没有变的迁移，也会推进计数器，并给没有号的行发号。
  - 不符合序列 `match_exp` 的行，自带的号不算在内。
  - 迁移计划里的 `seeded_sequence_scopes` 只数这一次运行起算的作用域；中断后接着跑的，不重数以前的。
  - 公开的结构 `RecomputeExecutionOutcome` 已删，没有替代：没有公开的函数收它或交回它。
- **号用尽了报 `RuntimeError::SequenceExhausted(sequence~, scope~)`**，写明哪个序列、哪个作用域；以前是 `ComputationFailed`，`reserve_sequence_range` 也是。一行自带 9223372036854775807，同一个作用域里又有等着发号的行，`setup()` 与迁移就停在这里。
- **SQLite 上给出过的 `rec_<n>` 不再给第二次**，记录删了、进程重启了都一样，与 PostgreSQL 相同。计数存在新的一张表 `_axiom_id_seq` 里，`setup` 时自动建，按现存的记录起算；升级之前就删掉的编号无从得知。逐个核对库里有哪些表的脚本要认得它。

### 3.1 动作里的原子写

`ActionWriteContext::atomic_increment` 与 `atomic_compare_and_set` 现在与 `update_fact` 是同一种写，方法的签名不变。

- **声明拥有的目标被拒绝。** 列归计算、状态机、外部过程或定时触发器写的，全局键是某个计算的目标或以 `__axiom_` 开头的，报 `DerivedFieldWriteForbidden`，规则与 `update_fact` 相同。以前会写进去，把计算出的值改错。外部过程共同拥有的列，在 `Protected` 交互里也不能用原子写，改用条件里写明围栏或版本的 `update_fact`；用比较设置写版本列本身，可以。
- **合并实体的行，用输入实体的名字写。** `In1`、`In2` 合并成 `Both` 时，`AtomicTarget::RecordField` 的 `entity` 写 `In1`。以前只认 `Both`，现在 `Both` 被拒绝，与 `update_fact` 相同。行其实属于别的输入时，增量报 `RecordNotFound`，比较设置返回 `false`。
- **每次成功的原子写，各有一条变更事件**，读取那一列或那个全局键的计算随之更新，派发结果的 `mutations` 里也有。比较设置返回 `false` 的没有。以前没有事件，只在后面又用 `update_fact` 改同一行时，并进那一条事件里。为了补上这次更新而多写的一次 `update_fact`，可以去掉。
- **值没有变的写，列与全局键不同。** 列增量 0，或设成原来的值，仍有一条事件，`changed_keys` 为空，与 `update_fact` 相同；全局键没有事件。
- **后面没有 `update_fact` 的原子写，现在也进发件箱、重排定时触发器、运行 `RecordMutationSideEffect`。** 以前这三样都不会发生。
- **`ExternalBlobRef` 的列，比较设置现在会把长文本存到库外**，列里留下引用，与 `update_fact` 相同。再用原文去比较，得到 `false`；要用读回来的引用。
- **全局键的增量看键里原来是什么。** 浮点数加整数，得浮点数；以前丢掉原值，4.5 加 4 得 4。存的是十进制数、文本、布尔值或字节的，报 `InvalidRecord`，以前会覆盖。自定义计算的 `atomic_increment_internal_state` 也一样。
- **错误的类别变了几处。** SQLite 上十进制列的增量超出精度，现在报错，以前写进去。对不是数的列做增量，由 `InvalidRecord` 变为 `InvalidQuery`。用过滤视图的名字写，由 `UnknownEntity` 变为 `DerivedFieldWriteForbidden`。

- **没有写过的字典，从它声明的 `default_value` 算起**（没有计算的字典，第 7.1 节）。缺省 5：增量 1 得 6，以前得 1；比较设置以 5 为预期才成立，以前以空为预期。变更事件的旧值是 5，种类是 `Update`；写的就是缺省值时，存下这一行，没有事件。比较设置的 `default_value` 参数只在没有值时才用，声明了缺省的字典不会没有值，参数对它只在存着 `Null` 时有用。`Decimal` 的值按数值比：读到 `1.50`，预期写 `1.5` 也成立，以前位数不同就不成立。

因为不再合并，「先原子写、再用 `update_fact` 改同一行」的动作有两处变化：

- **发件箱按每次写各发一条**，以前合成一条。消费方要能接受多出的消息；中间那条带的是只改了一半的行。带 `match_exp` 的，按每一条各自的行判断。
- **要求两列在同一次变更里都变的条件，不再命中**，例如状态机的 `trigger_match` 同时比较两列的 `old_record` 与 `record`。要它命中，把两处改动放进同一次 `update_fact`：先用 `find_one` 加锁读出这一行，算好新值，一次写入。`trigger_keys` 是列出的列有一个变就算，不受影响，但两次写都改到所列的列时会触发两次。

### 3.2 SQLite：事务之外的语句要等事务结束

`SqliteDriver` 只有一条连接。以前一个事务开着时，别的任务直接在 driver 上执行的语句会落进这个事务，随它回滚，调用方却得到成功（OOS-56）；同时开始的第二个事务立刻被拒绝。现在它们都等前一个事务结束，先到先得，读也一样要等。PostgreSQL 没有变。

- 等满 5 秒放弃，报 `DriverError::ConnectionBusy`。那条语句没有执行，框架不替你重试，应用可以稍后重做。它是派发或业务事务的一部分时，整个已经回滚，要整个重做。从派发、业务事务与后台引擎抛出时，错误的种类都保留：`RuntimeError::Driver(ConnectionBusy(_))`、`RuntimeError::Storage(StorageError::Driver(ConnectionBusy(_)))`，后台引擎的外面再包一层 `AsyncError`。
- **事务的回调里不要直接用 driver 或外层的 `Controller`**，用回调收到的连接、作用域或上下文。以前这样写碰巧落在同一个事务里，现在会等自己的事务，5 秒后报 `ConnectionBusy`。
- 事务里不要等很慢的事情（例如网络请求）：它开着的时候，这个 driver 上别的语句都在等。
- 迁移与 `setup` 也一样排队，见第 8 节。
- **自己包装 `DatabaseDriver` 的**：框架要占着连接做完一段时，向驱动开一个事务取得连接，随即用 `TransactionConn::execute` 发一条 `ROLLBACK`；段里的 `BEGIN IMMEDIATE`、`COMMIT`、`ROLLBACK` 也是这样作为文字发出，最后以驱动的 `rollback` 结束。所以这一段在 `begin_transaction`、`commit`、`rollback` 上看起来是一个回滚了的事务，里面做的其实已经提交。按这三个方法记账、计数或发通知的，要把这些文字也算进去。会这样做的是：重建表、生成差异时的试算、`setup`。

### 3.3 幂等键：看是谁、看载荷，准入在前

以前，用过的键一命中就交回上次的结果，不看是谁，不看载荷，也不经过准入条件。现在：

- **键是各人自己的。** 同一个键，另一个 `user_id` 用是另一件事，照常准入、照常执行。带 `InternalDispatchCredential` 的，再按凭证里的调用者分：系统代一个人发的，与这个人自己发的是两件事，各算各的。一方发过、另一方用同一个键重试，会再办一次；要当同一件事的，由同一方重试。键里记的是凭证的名字（`InternalDispatchCredential::system(…)` 的参数）：名字相同就是同一个来源，改了名字算另一个，改名之前用过的键不再认。`dispatch_internal` 不给凭证时，名字都是 `internal`，这些调用共用一类键；要分开的，各给一个名字。两样都没有的，彼此算同一个，所以没有登录的调用者要用随机生成的键。外部系统的通知（事件源）键按来源算；上下文里带了 `user_id` 的，再按人分。交互与事件源共用一个命名空间时（同名的默认就是），由交互发的与由来源发的不再互相重放，带不带 `user_id` 都一样。几个交互、几个来源声明同一个命名空间的，同一个调用者仍然互相重放。
- **同一个键、载荷不同，报 `Idempotency(code=PayloadMismatch)`**，什么都不做，也不带上次的结果。以前第二笔悄悄丢掉，返回成功。重试要原样重发，载荷里不要放每次都变的东西（发送时刻、尝试次数），这些放进 `metadata`，它不比较。外部系统重发通知时会改内容的，同样处理。
- **载荷里的机密不参与比较**，否则短的机密能从摘要试出来。只差机密的两笔算同一笔：换密码这类交互，每次换一个键。不比较的与事件行里不存的相同（第 6.4 节）：载荷里声明为机密的项，与机密列同名而没有在载荷里声明的项（事件源照同名的交互的声明；没有同名交互的，是与任何机密同名的项），声明为实体或关系的项里的机密列。别的都比较，里面碰巧写着机密的值、或有与机密同名的键，也一样；因此应用自己把机密拼进普通项的，摘要里就有它（OOS-129）。**一次部署把某一列或某一项新标成机密的**，部署之前办成、部署之后才重试的，载荷其实没有变，也会报 `PayloadMismatch`：不会重复办，上次的结果没有丢，只是不再凭这个键交回。
- **重试也要过准入条件。** 条件仍然成立，照常重放。不成立、而这一笔以前确实办成了，报 `Idempotency(code=AlreadyDone)`：事情已经办成，结果不再给。常见的情形是这一笔自己改掉了条件所看的状态，例如「单子还开着才能取消」；收到它按成功处理，要看结果另外查询。条件处理函数用 `ActionRejected` 拒绝的，也一样。准入途中出的故障（`Driver`、`Storage`、`ConcurrencyConflict` 等）原样报出，不说办成过：可以重试的照常重试。不成立、以前也没办过，照原样报那个拒绝，通常是 `AdmissionDenied`。没有 `user_id` 也没有内部凭证的，一律只报那个拒绝，办成过也不说：拿着键的可能是任何人。没过准入的重试不写任何行。
- **带键的 `Get` 重放时，`data` 是空的，也不看这次的 `query`**，原来就如此。要数据的 `Get` 不要带键。
- **四个码，调用方各该怎么做**：

  | `IdempotencyErrorCode` | 意思 | 该怎么做 |
  |---|---|---|
  | `InFlight` | 同一个键的另一次还没有结束 | 稍后用同一个键、同一份载荷重发 |
  | `AlreadyDone` | 已经办成，现在不再准入，所以不给结果 | 不要重试，按成功处理；要结果就另外查询 |
  | `PayloadMismatch` | 这个键用在别的载荷上了，这一笔没有办 | 不要原样重试。真是另一件事，换一个新键；本想重试，改回第一次的载荷 |
  | `Conflict` | 声明的命名空间是空的；或自己调用 `claim_idempotency_in_tx` 时，这个键已经办成过 | 前一种改声明；后一种不要重试 |

- **到期触发器派发的，不看键**：每次到期只生效一次，由租约与同一个事务里的记号保证；租约过期再送一遍时，做过的目标不再执行。以前以行的 `id` 为键的，动作把自己改期（`defer_scheduled_trigger`）之后再也不会执行，触发器每次都报 `Rescheduled`；现在到了改定的时刻就执行。同一行重新排期之后也会再执行，以前是悄悄重放。要一行只做一次的，在触发器的 `match_exp` 或交互的条件里写明。这样派发的结果里 `outcome` 是 `None`，`_DispatchIdempotency_` 里没有它的行。
- **升级之前用过的键不再认**：旧的行没有记是谁、什么载荷。停机之前，让带键的重试都结束；升级后再用旧键重发，会再执行一次。旧的行留着无害，可以删。
- **擦除一个人时，这个人派发留下的幂等记录一并删掉。** 之后再用原来的键，会当成新的。
- `Controller::load_idempotency_in_tx`、`claim_idempotency_in_tx` 多一个可选的 `user_id`，不给就是没有人的那一份；系统与事件源派发的，它们都不碰。

## 4. 接住写失败的代码

- **一次写要么整个生效，要么一行不留。** 动作或计算接住一次失败的写之后继续，这次写不留下行，也不引起下游计算，派发可以提交，PostgreSQL 上也一样。以前 SQLite 上会留下写了一半的行，而派生值不更新。
- **并发冲突不能吞掉。** 冲突（SQLSTATE `40001`、`40P01`、`55P03`，`SQLITE_BUSY`，`RetryableWriteConflict`）与 `RequireSerializableRetry`，接住之后正常返回、`reject` 或抛别的错误，内核都照常重试整次派发；次数用完时报 `RuntimeError::TransactionRetryExhausted`。业务事务里，`40001`、`40P01`、`RetryableWriteConflict` 在这次派发的保存点上重试，其余的直接失败。
- **PostgreSQL 上，语句失败、错误被接住、又没有回滚到保存点的事务，现在提交时报错。** 以前报成功，其实什么都没有写。业务事务、普通派发里的 `before_commit` 钩子都是这样。要接住错误继续做：业务事务里，把那条语句放进 `with_savepoint`，在它外面接住。`before_commit` 钩子收到的连接没有 `with_savepoint`，在语句之前调 `tx.savepoint(名字)`，成功后调 `release_savepoint`，失败后先调 `rollback_to_savepoint` 再调 `release_savepoint`。
- 上下文里失败的**读**没有这层保护：PostgreSQL 上接住之后，事务仍不能提交。
- 撤不回去的失败写报 `RuntimeError::Driver(TransactionCapability("a write that failed could not be taken back; the transaction cannot commit"))`，接住了也不能提交。
- 同一个上下文上同时发起的操作，排队依次执行。
- **自己实现 `DatabaseDriver` 的**：现在每次写都会调用 `savepoint`、`release_savepoint`，失败时还有 `rollback_to_savepoint`；名字以 `axiom_write` 开头，释放之后会再用。`commit` 在数据库其实回滚时必须报错。不支持保存点的驱动，写会使派发失败。
- **开销**：每次写多两条语句。实测 SQLite 上一次派发最多慢约一成；PostgreSQL 上逐行写慢 16% 至 33%，批量写最多慢约 3%。逐行写很多行的，改用 `create_facts_batch`。

### 4.1 处理函数里的故障，不再当成拒绝

条件与策略处理函数里抛出的 `DriverError`、`StorageError`，以前没有包成 `RuntimeError` 的，都报成 `AdmissionDenied`，带着条件的 `violation_code`；内核自己的一些错误（`Unsupported`、`InvalidPayload`、`ActionFailed` 等）也是。现在原样报出：`RuntimeError::Driver(…)`、`RuntimeError::Storage(…)`，或那个错误本身。**应用自己的错误**（`fail("…")`，或应用声明的错误）以前也算拒绝，现在报 `RuntimeError::ActionFailed`，`message` 里写明是哪个条件。这些情形都照样不放行，只是不再说成「不准」。

- **把 `AdmissionDenied` 一律当成「没有权限」回给调用方的**，现在会收到这些故障，按服务出错处理，可以重试。
- **只有四种算拒绝，没有例外**：返回 `false`；返回 `Deny`；抛 `AdmissionDenied`；抛 `ActionRejected`。以前靠抛别的错误来拒绝的要改：自己的错误、`fail("…")`、`DecimalError`、超时、`ExternalBlobReadError::NotFound` 与 `ContentMismatch`、`RuntimeError::Unsupported` 等。不改的，调用方收到的是故障，条件上写的 `violation_code` 与 `status_hint` 也不再带出。
- 处理函数里读大对象，存储出了故障（`ExternalBlobReadError::Store`），也按里面的错误报出；动作里的以前是 `ActionFailed`。`NotFound` 与 `ContentMismatch` 报 `ActionFailed`：引用还在而内容没了、对不上，或没有配存储，都是库坏了，不是「不准」。
- 处理函数里向引擎要东西得到的 `AsyncError`，里面包着驱动、存储或内核的错误的，按里面的错误报出，条件、策略、动作、`after_dispatch`、事务内审计、业务事务的主体与异步计算都是。以前只剩名字。
- **条件的处理函数没有登记**，以前是 `AdmissionDenied`，看上去像没有权限；现在是故障，分两种：
  - `setup` 与会写的派发，在开始之前就查，先报 `RuntimeError::HandlersMissing`，一次列全缺的（第 6.5 节）。走不到条件那一步。
  - 只读执行的 `Get` 不先查，走到这个条件时报 `RuntimeError::Unsupported`，写明是哪个条件、哪个名字。只有没有执行过 `setup` 的程序才会遇到。
- 带幂等键重发时，条件里出的这些故障不再报 `AlreadyDone`，处理函数没有登记的也不报。
- 到期触发器的目标，条件里碰上 `ConnectionBusy`，不再算一次失败的尝试，与动作里碰上一样（第 6 节）：租约到期后再来，**一直忙就一直再来，不会进死信**，只在每一轮的结果里看得到。别的故障与应用自己的错误仍算一次。
- 异步计算的 `resolve_target_ids`、`compute` 与 `async_return` 里抛出的 `ConcurrencyConflict`、`InvalidPayload`、`ActionFailed`、`AdmissionDenied` 等也原样报出，以前是 `ComputationFailed`，只有错误的名字。清理任务时的 `on_tasks_deleted` 不同：仍报 `AsyncError::MaintenanceFailed`，这几种错误在里面只写名字。

## 5. 自定义计算

### 5.1 登记

| 原来 | 现在 |
|---|---|
| `Controller::register_computation(handle)`、`ComputationRegistry::register_handle(handle)` | 在 schema 里声明 `Custom` 计算，用 `ComputationCallbacks::register_custom_handlers` 登记回调，或用 `Controller::register_custom_computation_factory(名字, 工厂)`（要读绑定的用 `register_custom_computation_binding_factory`）登记工厂；名字是 `CustomComputationSpec` 的 `name` |
| 同上，handle 是异步的 | `AsyncComputationEngine::attach`；自己写的异步 handle 用 `Controller::register_declared_computation`，schema 在同一目标上要有带 `async_config` 的声明 |
| 直接造 `ComputationContext`、`Scheduler`，调 `Scheduler::initialize_all`、`propagate` 或 `Controller` 的 `propagate_mutations_*`、`run_in_retryable_framework_transaction`、`notify_before_commit_in_tx`、幂等记录的两个方法 | 都带 `Cap`；`initialize_all_with_async_hooks` 与 `propagate_with_async_hooks` 不再公开。经 `setup` 与 `dispatch` 运行计算 |
| `Controller::new(schema, driver, registry=builtin_computation_registry(schema, callbacks=…), …)`，或建好之后再 `register_builtin_computations_on_controller(controller, schema, …)` | `new_controller(schema, driver, callbacks=…, …)`，其余参数同名。控制器按自己的 schema 建内置计算，应用不再传登记表：以前不传，计算出的列一直是 `NULL`；传了按另一份 schema 建的，结果按那一份的小数位数、基数与筛选条件算；都不报错（OOS-46、OOS-117）。`Controller::new` 现在带 `Cap`；`ComputationRegistry`、`builtin_computation_registry`、`register_builtin_computations`、`register_builtin_computations_on_controller` 不再从 `axiom` 包给出。用 `new_managed_controller` 的不用改 |
| 往登记表里登记自定义计算的工厂（`register_custom_factory`、`register_custom_binding_factory`），再交给控制器 | 先建控制器，再调它的 `register_custom_computation_factory`、`register_custom_computation_binding_factory` |
| `ComputationRegistry::build_handle(id, target, spec)`、`build_handle_from_binding(id, target, binding)` | 前者已删；后者要给 `schema~`，即声明这条绑定的 schema |
| 工厂要按 schema 决定怎么算，自己留一份 schema | 控制器上的 `register_computation_schema_factory([算子名, …], schema => 工厂)`，第一个参数是一组名字，收到的是控制器的那一份 |

- 计算能写什么由 schema 里的声明定，不由 handle 自己说。工厂交回的 handle，目标要与声明相同，否则 `setup` 失败；`RecordStateMachine` 也一样，它写的列现在都在声明的目标里（第 7.1 节）。
- handle 自己报的 `id` 不再使用，一律用声明的 id。`on_async_scheduled` 钩子收到的也是声明的 id，应用按 id 分辨的代码要核对。`_ScheduledTrigger_` 的 `spec_name` 列对计算的计时器也存声明的 id。

- **内置算子的工厂，后登记的生效**，两种登记（带不带绑定）相同。以前内置登记之后再用 `register_computation_factory` 登记的，不起作用，也不报错。

### 5.2 交回结果与写入

- 不再交回事件：`ComputationOutput::Mutations`、`AsyncComputeOutcome::SyncMutations`、`AsyncReturnApplyResult::Mutations` 没有载荷；`StateMutationFn` 与 `ComputationCallbacks::register_state_mutation` 的回调返回 `Unit`；`ComputationHandle::compute_batch_incremental` 返回 `Bool`，`true` 表示这一批已经处理完，`false` 表示由调度器逐个再交。原来返回 `Some(events)` 的改成 `true`，`None` 改成 `false`。
- 引起下游计算的，是存储层为实际写入记下的事件，与返回哪一种结果无关。经上下文写了行再返回 `Skip` 的，下游照样更新；用 `set_owned_global_value` 写全局值也会引起下游。值没有变就没有事件。
- 结果里有别的声明的列，或不存在的列，报 `RuntimeError::ComputationFailed`，带计算 id。计算自己调上下文的方法越出目标，报 `DerivedFieldWriteForbidden`，异步的 `async_return` 里也是。
- 目标装不下的结果报 `RuntimeError::ComputationFailed`，写明是哪个计算，运行时与迁移相同；以前有的丢掉不说。几列一组的目标交回 `Value`（只有一列的组照写），全局值交回 `RecordPatch`，实体或关系交回 `Value` 或 `RecordPatch`，`compute_full` 自己交回 `FullRecomputeFallback`，都在其中。目标是实体或关系的，经上下文写行，交回 `Mutations`。
- 异步计算交回的 `Value` 照同一张表，写不下时报的也是 `ComputationFailed`，以前是 `Unsupported`。`update_owned_property` 写的值与行上的相同时，不写，也没有事件。
- 只有目标里写明了 `_isDeleted_` 的计算，才能以它为真来删宿主行。公开函数 `is_hard_deletion_truthy` 与 `settle_deletion` 已删，没有替代：什么值算要求删行，由框架在写列的地方判断。
- **触发器的 `on_due_patches`、外部过程各步的补丁把 `_isDeleted_` 写成真，也删这一行**，与计算写它相同（第 5.7 节）。以前只写这一列，行还在；现在在同一个事务里、守卫通过之后删行，连接、级联、下游计算都照删行处理。只想做标记、行要留下的，用另一个名字的列。触发器同时有 `target_interaction` 的，行删掉之前交互照常派发一次。以前留下的「这一列为真、行还在」的行不会自己消失，要删的由动作删。
  宿主是视图时也删：补丁同时把行移出了视图的，删的是基表里的那一行。
- 序列（`ScopedSequence`）给的号，建行之后不能再改，也不能清空。
- `ScopedSequenceHandle::reserve_sequence_range*` 只接受与 schema 里声明完全相同的序列。
- `invalidate_unapplied_tasks` 在没有宿主行的目标（全局值、实体、关系）上给出一行的范围时，报 `Unsupported`；以前会删掉整张任务表。
- `ComputationContext::ensure_group_host_by_key` 与 `advance_external_process_fence` 带 `Cap`，应用调不到。按键自动建宿主行，用绑定上的 `auto_create_host`；外部过程的围栏由引擎推进。

### 5.3 计算自己的状态

`lock_internal_state`、`atomic_increment_internal_state`、`atomic_compare_and_set_internal_state` 不再收字符串键，改收 `@storage.InternalStateSlot`。应用自己取名的状态用 `Application(name~)`。读用新增的 `get_internal_state`；`get_global_value` 拒绝以 `__axiom_` 开头的键。`set_internal_state` 带 `Cap`，改用上面两个原子方法写。

```moonbit
// 原来
let _ = ctx.atomic_increment_internal_state("__axiom_my_counter", Int(1L))
// 现在
let _ = ctx.atomic_increment_internal_state(Application(name="my_counter"), Int(1L))
```

旧版要求键以 `__axiom_` 开头，所以这些行都在第 1.3 节的查询结果里，照那里改写。

键由内核加上计算的 id，两个计算用同样的名字也不会相撞，一个计算读不到别的计算的状态。

### 5.4 计时器

`ComputationContext::schedule_timer` 不再收 `TimerScheduleRequest`，改为逐项给出：

```moonbit
ctx.schedule_timer(host_id=Some(id), due_at_ms=due, name=Some("expiry"), payload_json=Some(json))
ctx.schedule_timer(host_id=Some(id), due_at_ms=0L, name=Some("expiry"), cancel=true)
```

- 目标是关系、关系存成外键（没有自己的属性，又不是多对多）时，不能给 `host_id`，设与取消都一样，否则报 `RuntimeError::Unsupported`，**整个派发回滚，以前能成功**：这种关系没有自己的行，以前计时器收下了，到期一律跳过。改成给 `None`，用 `name` 区分是哪一条连接；这样的计时器没有「连接已删就跳过」，要自己取消。PostgreSQL 上，它到期执行时若正好有事务在写同一行又重设它，数据库可能中断其中一方，按派发的重试次数重做，所以不要把 `max_retries` 设成 0。
- 触发键与记录名由内核填。同一行上的几个计时器用 `name` 区分。收到到期的触发时，用 `ctx.own_timer(trigger_key)` 认出是不是自己的、是哪一个。
- 目标是一列或几列的计算必须给 `host_id`；全局值的计算必须给 `None`，用 `name` 区分。全局值的计时器因此没有「宿主行已删就跳过」，要自己取消，或在重算时处理已不存在的行。
- 实现 `RuntimeHook::on_schedule_timer` 的钩子收到的 `TimerScheduleRequest` 多了 `computation_id`，`TimerScheduleRequest::new` 必须给它。存之前可以用 `ctx.require_own_timer(request)` 核对。
- 异步计算的 `async_return` 里设的计时器现在会触发，以前丢掉。
- **没有人存计时器时报错**，以前请求悄悄丢掉。声明了 `next_recompute_name` 的 `RealTime` 必须有人存计时器，否则 `setup` 报 `RuntimeError::KeeperMissing(computation~, work=Timers)`，库没有改动。改法是建一个 `ScheduledTriggerEngine` 并 `attach`；`new_managed_controller` 在 schema 声明了触发器、外部过程或 `RealTime` 时已经挂上。自定义计算与 `async_return` 里的 `schedule_timer`，取消也算，在运行时报同一个错误，整个事务回滚；异步任务留着，挂上引擎之后还能应用。迁移同样要求。
- 用 `SetupMode::Attach` 打开、只读不写的进程也一样要求：axiom 不知道它以后写不写。给它也挂上 `ScheduledTriggerEngine`，不调 `drain_due_triggers` 就不会执行到期的触发器；或登记一个 `keeps_timers` 返回 `true` 的钩子。
- 自己在 `on_schedule_timer` 里存计时器的钩子，要实现 `RuntimeHook::keeps_timers` 并返回 `true`。不用计时器、自己定时调 `recompute_time_dependent` 的应用，也登记一个这样回答的钩子，表明到期由自己负责。
- **同一个计算里同时设几个计时器**：控制器上只有经 `attach` 挂上的引擎时，照常排队。应用自己用 `register_hook` 登记的钩子，它的 `on_schedule_timer` 一旦让出（等待数据库或别的任务；js 上调用 `Promise::from_async` 也算），设计时器的那个计算的上下文就拒绝其它一切操作，读与已在排队的也算，直到钩子结束。改法是一个接一个地做；钩子里用它收到的那个上下文。从不让出的钩子没有影响。同一条语句可能在 PostgreSQL 上让出、在 SQLite 上不让出。

### 5.5 上下文只在回调期间有效

留着 `ComputationContext` 到回调结束之后再用，报错。回调结束时它启动的操作还在运行，派发失败，业务事务不能提交；建库与迁移里的回调相同，失败时数据不变，改正之后可以重跑。外层回调接住这个错误的，要等那个操作做完再返回；若它发生在一次写里面（例如 `on_schedule_timer` 钩子里），等完了也不能提交。

### 5.6 表名、列名与计算图

| 原来 | 现在 |
|---|---|
| `ctx.table_map()`、`ERStorage.table_map`、`Controller.storage.table_map` | `EntityToTableMap::from_schema(schema)`；计算里 `schema` 是 `ctx.schema()`，钩子里是 `storage.schema`。它要走遍整个 schema，反复用的留着 |
| `Controller::resolved_handles`、`initialize_scheduler_only`、`build_source_map` 与 `ComputationRegistry::resolve_schema_handles` 的参数 `strict` | 删去。以前默认 `false`，没有人算的计算悄悄略过；现在一律报 `HandlersMissing`，与 `strict=true` 一样拒绝，只是错误的种类不同，并一次列全 |
| `Scheduler.source_map` | `Controller::build_source_map()`，每次调用都新算一份，改它不影响内核 |

### 5.7 该算的都算，算出的数存不下就报错

- **声明了 `requires_serializable` 的计算与数据轨道的 `Transform`，从哪条路来都在 `Serializable` 下算**：异步任务送达结果、到期触发器、外部过程、擦除、`setup`、按期清理、`recompute_time_dependent`、测试写入，与派发相同。以前只有派发会抬级，PostgreSQL 上别的路同时进行时会漏算。以前可能已经算错的，照第 1.6 节处理。
  - 事务先以 `ReadCommitted` 开始，碰到这样的计算就回滚，从头以 `Serializable` 重跑：异步的 `async_return`、触发器的处理函数会多调用一次，`attempts` 为 2。它们本来就要经得起重复。
  - 派发重跑时，**动作处理函数与条件回调也会多调用一次**。两种情形：登记了处理函数、又用 `DispatchOptions` 明写 `isolation=ReadCommitted` 的；没有处理函数、计划没有料到会碰到这类计算的（这时只有条件回调）。所以 `max_retries=0` 不保证处理函数至多调用一次。处理函数里不要在事务外做事，要做的放发件箱或外部过程。
  - `setup`、`recompute_time_dependent` 与测试写入现在遇到冲突会重试，最多 5 次，用完报 `TransactionRetryExhausted`；以前直接报冲突。
  - 用 `DispatchOptions` 要了 `ReadCommitted`，而派发碰到这样的计算，以 `Serializable` 重跑，不再照要的跑。
  - 为抬级而重跑的那一次不占 `max_retries`，一次调用最多一次：`max_retries` 为 0 的照样成功。应用的回调已经在 `Serializable` 下还抛 `RequireSerializableRetry` 的，照旧计入次数，用完报 `TransactionRetryExhausted`。
  - 计划看不出会碰到这类计算的派发，也从 `ReadCommitted` 开始，再重跑一次，`attempts` 为 2：依赖写了 `interaction_name` 条件、而派发的是别的交互；依赖写成 `PropertyDep("_InteractionEvent_.…")`；异步定义或自己的工厂收听了绑定没有声明的来源。不想多跑这一次，就在绑定里用 `RecordDep` 把来源写全。
  - 这样的派发放在 `ReadCommitted` 的业务事务里，报 `InsufficientIsolation`，以前照算。把业务事务开成 `Serializable`。
  - 只要有一个这类计算收听事件行（例如带 `interaction_name` 条件、数事件行的 `Count`），同一个 schema 里往这个事件实体留下事件行的派发就都会碰到它，不是它要的交互也一样：没有登记处理函数的重跑一次，都不能放在 `ReadCommitted` 的业务事务里。登记了处理函数的一开始就是 `Serializable`，不重跑（除非明写了 `ReadCommitted`）；事件行写到别的事件实体的不受影响。只要某几个交互的，用按交互收听的事件轨道（`EventDepSpec::for_interactions`），别的交互不会唤起它。
  - 已知限度：`Custom`、`RealDictionary`、`RealTime` 与数据轨道的 `Transform` 不看依赖里 `interaction_name` 的条件，别的交互留下事件行时也重算一遍。从头算的，值不变；用 `use_last_value` 从上一次的值接着算的，会多算一次，要在计算里自己判断。声明不声明 `requires_serializable` 都一样，以前也是这样。
  - 已知限度：迁移的重算在自己的 `ReadCommitted` 批次里算，不抬级也不重跑。迁移时还有业务写入的，重算可能漏掉同时写的行；要重算这类计算，迁移期间先停掉业务写入。
  - 自己写计算的值、不经传播的框架扩展，写之前调用 `Controller::require_isolation_of`。应用用不到。
  - `CompiledSchemaPlan::max_binding_isolation` 换成 `serializable_computation_ids`，按绑定的 `id` 列出是哪几个计算；为空就相当于以前的 `ReadCommitted`。`explain()` 在每个交互后面写出 `raised_by`。
  - 自己实现 `TransactionConn` 的（例如包一层记录语句），要加 `isolation()`，转发给里面那一个。
- **目标是几列的自定义计算与异步计算，现在随依赖重算**，与一列的相同；以前只在建行时算一次。库里留着的旧值不会自己更新，照第 1.6 节处理。异步的，宿主删除后任务也按 `orphan_policy` 处置。
- **异步定义没写 `data_dep_sources` 的，照绑定声明的依赖排任务**；以前只在建行时排一次。**任务会因此变多**：来源每变一次，就给受影响的每个宿主各排一个任务，宿主越多任务越多；升级前先估一下工人跟不跟得上。写了的照写的：写了较少的是有意收窄；写了 `[]` 的，只有新的宿主行才排一次。以前靠省略来表示「不要依赖」的，改成写 `[]`。绑定只声明了事件、定义又没写时，`attach` 报 `AsyncError::InvalidConfiguration`，在定义里写明即可。
- `AsyncComputationDef` 的 `data_dep_sources` 字段变为可选。自己建 `AsyncComputationHandle` 的，`new` 多收一个 schema，并可能报 `RuntimeError::Unsupported`。
- `use_last_value` 只能用在目标是一个值的计算上：全局值，或一列。目标有两列以上，或是 `Entity`、`Relation` 时，`Schema::compile` 拒绝；以前收下，给的是空值。要上一次的值，在计算里读那一行。
- **计算把自己的 `_isDeleted_` 列写成真，就删掉那一行**，不论这个值从哪条路来：当场算出、异步任务的结果、状态机的补丁、在计算里直接调 `update_owned_property`。后几种以前只改列、行还在。以前留下的这种行，下一次写真值时删。
  - 按这一列会存成的布尔值判断：不是 0 的数（写成文本也一样）与 `"true"`、`"yes"` 这样的文本都算真。读不成布尔的文本报 `StorageError::InvalidRecord`。各条写入的路、两种库、布尔以外的各种列都相同；迁移的重算也相同，以前重算把读不成布尔的值当成假。
  - 目标是 `Entity` 或 `Relation` 的计算，建行、更新或按键写入时给自己产出的行写真值，也删那一行。
  - 行已经删掉之后再写它的列，关系与实体一样，什么也不做；`update_owned_property` 以前对关系报 `RecordNotFound`。
- **补丁算出的数不是整数，或超出 `Int64`，而列是 `Int` 时，报错，整个事务回滚。** 以前存成别的数。整数的加减乘除、取负、取绝对值与 `IncrementInt`、`AddInt`、`SubInt` 相同。要取整的，在表达式之外先算好，或把列声明成 `Decimal`。
  - 补丁里的 JSON 数按写下的文本判断：`9007199254740993.0` 收，`9007199254740992.5` 报错。用浮点数造的 `Json::number(1.0e18)` 没有文本，绝对值超过 2^53-1 时 `Schema::compile` 就拒绝（第 7 节）；改用 `@json.parse(text, preserve_number_repr=true)`，或写成字符串 `"1000000000000000000"`。
  - `Int` 与 `Float` 混算、结果写进 `Int` 列时，不能精确算出就报错。
  - 计时器与外部过程的补丁把过大的 JSON 数写进文本列、`Json` 列、加进 `Decimal` 列时，留下写的那些数字，以前先舍入；状态机写进 `Json` 列的也一样。
  - 补丁给 `Float` 列的数超出它能存的范围（`1e400`）时报错，几条路相同。
- **经过 JSON 的整数不再变成别的数。** 以前超过 2^53 的整数进事件的 `payload_json`、触发器与 outbox 的载荷时，写成浮点数的最短文本，可能是另一个整数：1152921504606846976 写成 1152921504606847000。现在写出每一位数字，`EventPath`、`target_interaction`、`target_event_source` 收到的就是行里的那个数。
  - 外部的消费者按双精度读 JSON 的，仍会舍入，要按大整数读。
  - **升级之前已经存下的载荷不会改正。** 以前读的时候再舍入一次，2^60 这样的整数碰巧读得回来；现在按写着的数字读，得到的是 1152921504606847000。载荷里有这么大的整数的，升级之前先把到期的触发器与外部过程处理完，或升级之后、处理触发器之前，把宿主的到期时刻改成另一个值，让载荷重新写一遍。（触发器的两种办法与什么都不做，都在 SQLite 上用旧版本建的库试过；外部过程没有试。）
  - 触发器的载荷里取自 `Json` 列、`Int64` 与浮点数都不能精确表示的数，`target_interaction` 收到的是 `Decimal`；交互把这一项声明为 `Float` 的，照旧是浮点数。
- **`canonical_json_stringify` 与 `sha256_canonical_json` 对三类数的结果变了**，其余的数一个字节也不变：
  - 超过 2^53、最短文本是另一个整数的，写成它本身。用浮点数造的也是：`Json::number(1152921504606846976.0)` 以前写成 `1152921504606847000`。
  - 带着原文、浮点数不能精确表示的小数，写出原文的值：`9007199254740992.5` 以前写成 `9007199254740992`。
  - 超出浮点数范围的：`1e400` 以前写成 `"[Infinity]"`，`1e-400` 以前写成 `0`。
  - 同一个数只有一种写法：`1`、`1.0`、`1e0` 都是 `1`。要留住数的每一位，用 `@json.parse(text, preserve_number_repr=true)` 解析。例外是 2^65 以上由浮点数造的：写成浮点数的最短文本，与带着全部数字的原文不同，如 2^70 写成 `1.1805916207174113e+21`，原文 `1180591620717411303424` 照写。
  - **幂等键的文本不受影响**：键是调用者给的，不经过这个函数。升级前用过的键不再认，是另一个原因，见第 3.3 节。
  - **迁移清单的哈希**只在声明里有这三类数，或声明过 `ExternalBlobRef`（第 9 节）时改变，例如列的默认值是 `9007199254740993`，或序列的 `initial_value` 是 1152921504606846976。这时 `setup` 报 `ManifestMismatch`，其余的 schema 哈希不变。默认值的，迁移一次，不用给决定。序列的，没有声明 `initializer` 时迁移不了：`migrate` 报 `UnrebuildableComputation`，自己写一个 `ScopedSequenceSeed` 也报 `InvalidApprovedDiff`，库都不变；这时用 `SetupMigrationOptions::attach(accept_model_hashes=[旧哈希])`，序号接着往下发，但库里的哈希不变，以后每次 `setup` 都要带上它。（以上在 SQLite 上用旧版本建的库试过；声明了 `initializer` 的没有试。）
- **声明里的数与载荷 JSON 里的整数，超过 2^53 的不再变成别的数。** 列的默认值（自定义类型的列也是）、部分唯一约束、带条件的索引与检查约束、读策略、按条件加的锁、视图、计时器、外部过程与 outbox 的条件，都按写下的数算；载荷的 JSON 里按路径取出的行号、幂等键、要抹除的主体也是。以前 `9007199254740993` 当成 `9007199254740992`。
  - 以前存下的值、漏掉的重复行、误启动或误结算的外部过程、误发的消息，不会自己改正。
  - 自定义类型的列，默认值写成整数的，新建一行时编解码器的 `to_db` 收到的是 `Int`；以前是 `Float`，而迁移补给旧行的一直是 `Int`。
  - **计算与状态机的条件也按写下的数算**（`Count` 等聚合、`KeyedProjection`、序列、状态机的各种条件，列与 JSON 里的数都是），`Lookup` 的缺省值照写下的存。以前存下的结果不会自己改正：给计算一个新的 `version`，迁移时选 `Changed`。
  - `Lookup` 的缺省值给文本列、`Json` 列写成数的，存成 `7`，以前是 `7.0`。
  - 字典写了 `default_value`、又由 `computation_bindings` 绑了 `Min`／`Max` 的，没有行可算时给出写下的数；`Json` 的字典以前给出的是浮点数，文本的字典写成数的不再编译（第 7.1 节）。`Json` 的字典，缺省写成字符串或布尔值的，给出 JSON 的写法（`"a"` 带引号，`true` 是文字），以前是 `a` 与布尔值。
  - 没有改的：异步任务新旧比较用的键、状态机按 JSON 里的数找目标行、重建处理器交回的 JSON 数，超过 2^53 的仍会舍入。写成字符串就没有这个问题。
  - 有两种条件编译得过，却从来不起作用，这次没有改，请不要用：交互的条件取载荷的 JSON 里面（`payload.doc.n`），`eq` 总不成立、`ne` 总成立；计时器与外部过程的条件取本行 `Json` 列的里面（`j.n`），写那一行时报 `UnknownRelation`。outbox 与计算的条件可以这样写。
  - **幂等键取自载荷 JSON 里的整数、又超过 2^53 的**：以前相邻的两个键会混同，后一个请求不执行。现在分得开。升级前用过的键本来就一律不再认，见第 3.3 节。
  - 部分唯一约束或检查约束里有这么大的数时，库里的定义还是旧的，迁移会列出来，要求批准重建（部分唯一约束在 SQLite 上试过）；不用 `MigrationEngine` 的，自己删掉旧索引，`setup()` 再建。
  - 带条件的索引（`IndexSpec` 的 `where_clause`）里有这么大的数的，也一样：库里仍是旧的条件，唯一的那种会放过重复的行。声明没有变，所以 `setup()` 照常通过，不会提醒；要自己调一次 `generate_migration_diff`，差异里有一项 `index:<表>.<索引>`，不用另给决定，`migrate` 就重建它。已经有重复行的，建不成，迁移报错，索引与各行的数据都不变；先处理重复的行（两种库都试过）。
- **两个索引的条件只差一个 2^53 以上的相邻整数的，现在两个都建**（OOS-161）。例如同一组列上的 `IndexSpec` 或 `UniqueConstraint`，一个的 `where_clause` 是 `n = 9007199254740992`，另一个的 `IndexSpec` 是 `n = 9007199254740993`。以前当成同一个，后一个不建，也不报错；是唯一索引的，它该拒绝的重复行都写得进去。声明不用改，库要迁移一次：
  - 用 `MigrationEngine` 的，升级后 `setup` 报 `ManifestMismatch`。`generate_migration_diff` 里有一项 `index:<表>.<索引>`，是 `Added`；不用另给决定，`migrate` 就建它。不用的，`setup()` 直接建。
  - 已经有重复行的唯一索引建不成，两种办法都报 `UniqueViolation`，索引不建，行不动。先处理重复的行，再迁移或再启动。（在 SQLite 上用旧版本建的库试过；没有重复行、只调 `setup()` 的一种没有单独试。）
  - 条件相同、只是数的写法不同的（`9007199254740993` 与 `9007199254740993.0`），仍算一个，只建一个。
- **outbox 的条件与 JSON 里的对象或数组相比的，里面的数也按精确值比**（OOS-161）：`j.part` 等于 `{"n": 9007199254740993}` 的条件，以前遇到 `{"n": 9007199254740992}` 也发消息，现在不发。已经发出的不会收回。
- **比较并写入（`atomic_compare_and_set`），JSON 里的数按精确值比**（OOS-166）。库里是 `{"n": 9007199254740993}`、预期写成 `{"n": 9007199254740992}` 的，以前当成相符，把别人写的值盖掉；现在返回 `false`，不写。JSON 的列、`Json` 的字典与字典的缺省值都是。`Json` 的字典里存的不是对象或数组时，以前按文本比：存 `1.0`、预期 `1` 不相符；现在与 JSON 的列一样，按 JSON 比，相符。有一点仍与列不同：字典里以 `Int(5)`、`Float(1.5)` 写进的数存成数，不是 JSON 文本，预期给 `Text("5")`、`Text("1.5")` 不相符；预期要用写入时的那种值。`1` 与 `1.0`、键的先后不同，仍算相符。字典里存的是整数、预期写成浮点数的，也按精确值比：存 `9007199254740993`、预期 `9007199254740992.0`，以前相符，现在不符。以前盖掉的值不会回来。
- **两个外部过程的 `trigger_match` 在 `Decimal` 列上按写下的数比**（OOS-161），不再先变成浮点数。
  - 以前误拒的现在编译通过：同一状态触发的两个过程，条件是 `== 9007199254740992` 与 `== 9007199254740993`，或 `== 0.1` 与 `== 0.10000000000000000001`，没有一行同时满足，以前报 `InvalidExternalProcess`。
  - 以前放过的现在拒绝：两个条件都是 `== 9007199254740995`，同一行会同时满足，以前因为数太大看不出，编译通过，运行时后办的一个悄悄不办。改法见第 7.6 节。
- **差异里的二级索引改为与库里实际的比。** 以前只比新旧两份清单，手工改过或删掉的索引不会列出来。现在列成 `Changed` 或 `Added`，迁移照声明重建。条件里的数按大小比，不看写法：`1e25` 与 PostgreSQL 存回来的 `10000000000000000000000000` 是同一个数；以前这样的部分唯一约束与检查约束每次都列为 `Changed`。PostgreSQL 上有这种条件索引（`IndexSpec`）的库，以前任何迁移都以 `SchemaSuperset`（`different-managed-index`）失败，哪怕改的是不相干的东西；现在能走完，不用先做什么。
  - 检查约束里的整数运算（加、减、乘、除、取负、取绝对值）越出 64 位时，两种库都报 `CheckConstraintViolation`，那一行写不进去。以前先回绕再比较，有的放过、有的拒绝：`n * 4 >= 0` 遇到 2^62，以前存得进，现在拒绝；`n + 1 > 0` 遇到最大的整数，以前也拒绝。不必算的部分不算：`n < 100 OR n * n > 0` 左边成立就不看右边。例外：整数列乘以写成 `4.0` 或 `Decimal` 4 的，越界时 PostgreSQL 仍报 `DriverError::QueryFailed`（22003），那一行同样写不进去；写成整数 `4` 就报 `CheckConstraintViolation`。绕过框架直接写库、或迁移给已有的行加约束时，由库自己算：PostgreSQL 报 `bigint out of range`（22003），SQLite 改用浮点数接着算。
  - `Float` 列上带条件的约束或索引，条件里的数按浮点数写，与查询相同；其中很大的整数（试过 2^60）建索引的语句写法变了，迁移会列出来，要你同意重建。SQLite 上旧语句写的是另一个整数，值正好等于边界的行以前没有拦住，重建时可能因此报重复。
  - 给文本列的默认值写成数的，SQLite 上存成 `7`；以前新建的行存成 `7.0`，与迁移补上的不同。`Json` 列的也变了：以前新建的行存 `7.0`、`1.5`，现在照写下的存 `7`、`1.50`。按文本比较这一列的，要留意。
- **自动给的 id 用到头时报错**：最后一个是 `rec_9223372036854775806`，之后报 `StorageError::InvalidRecord`，一行也不建。只有应用自己给过接近这个号的 id 才会遇到。
- `Controller::erase_subject` 的主体列是 `Int` 时，主体号只认规范的整数写法：`7` 认，`+7`、`07` 不认，一行也不动。以前过大的主体号会抹掉别人的行。

## 6. 引擎、钩子与后台进程

- **`AsyncComputationEngine` 一律用 `attach`**，它不再实现 `AsyncTaskLifecycleHook`，不能交给 `register_async_hook`。`attach` 现在 `raise AsyncError`：任务表与 schema 里别的表、记录、视图、字典或框架表同名时拒绝。遇到这种情形，给任务表换名（`task_record_name`）并迁移，以前可能算错的派生值照第 1.6 节处理。
- 每个异步定义，在 schema 里要有目标相同、异步配置也相同的声明，否则 `setup`、送达结果与清理都会报错。一个计算只能有一个异步定义，两个引擎各持一个也不行，报 `DuplicateComputation`。
- **引擎的 schema 要与控制器的相同**（各自编译的、内容相同的也算）。不同时，`setup`、每次提交与擦除报 `RuntimeError::Unsupported`；`ManagedWorker` 的轮询、`drain_due_triggers`、`settle_external_process` 报 `AsyncError::InvalidConfiguration`，不认领。以前按引擎的那一份写。用自由函数 `drain_due_triggers` 处理挂着这种引擎的控制器时，触发器的尝试次数会被用完。
- 用 `attach` 而不用 `register_hook`。同一个引擎直接登记到两个声明不同的控制器，两边都会拒绝。
- 应用的钩子若把调用转给一个引擎，要把新增的 `on_registered` 也转过去（`RuntimeHook` 与 `PiiErasureHook` 都有，带默认实现）。应用自己实现 `AsyncTaskLifecycleHook` 来存异步任务的，要实现新增的 `keeps_tasks_of`，对自己存任务的目标返回 `true`；同一个目标有两个钩子这样回答时，报 `DuplicateComputation`。
- **没有人存的异步输出报错**，以前任务悄悄丢掉、列留空。计算声明成异步，而控制器上没有挂它的定义，每个会写的入口都在写之前报 `HandlersMissing`，三种计算一样，登记了处理函数的也不例外（第 6.5 节）；`migrate` 不排任务，不查，而 `MigrationEngine::setup`（安装）与 `Controller::setup` 一样查。自己的工厂或处理函数交回 `AsyncScheduled` 或计划 `Async`，而计算没有声明成异步的，派发时报 `RuntimeError::KeeperMissing(computation~, work=AsyncTasks)`。用普通钩子的 `on_async_scheduled` 自己存任务的，要实现 `RuntimeHook::keeps_tasks_of`，这时不用挂定义。
- 把调用转给别的钩子的，`keeps_timers` 与 `keeps_tasks_of` 也要转过去。
- **异步任务只收一次结果**：`complete_task_as_worker` 只改待办的任务，别的返回 0。以前已应用的任务可以改回 `success`，再应用一次。工人自己写任务表的，`UPDATE` 要带上 `status = 'pending'`，并看改了几行。
- **到期触发器的每个目标最多提交一次。** 以前执行者中途失去租约或消失，`target_interaction`、`target_event_source` 会执行两次，取消或作废之后也可能执行。现在核对、执行、记下都在目标自己的事务里。要知道的几点：
  - `cancel_trigger` 返回 `true`：这次到期此后不再写任何东西；有几个目标时，已提交的留下。返回 `false`：已经执行完，或没有这一条。
  - PostgreSQL 上，取消一条正在执行的触发器、改它的宿主，要等执行者那个事务结束。**所以目标的处理函数里不要从另一条连接取消自己的触发器或改自己的宿主，会永远等下去**；经动作的写上下文改宿主没有问题，要改期用 `defer_scheduled_trigger`。
  - 没有写的目标（只读的 `Get`、不落库又没有幂等键的事件源），取消之后仍可能调用处理函数，执行者消失时也可能多调用一次。
  - 目标提交之后、提交后动作（`post_commit`）之前进程消失，动作不会自动补做，与普通派发相同。用 `Controller::rerun_post_commit` 补，现在也认事件源名。
  - 前一个目标自己换了宿主的 fence 或删了宿主，后一个目标照常执行；换了 fence 的，`on_due_patches` 也照常做，以前跳过。这只在宿主因此不再到期、或不再符合 `match_exp` 时成立。**宿主仍到期、仍符合的，换 fence 就是重新排上**：后一个目标与补丁这一次都不做，下一次从第一个目标做起；每次都这样换，后面的就一直轮不到。要一次做完，就在同一次写里清掉到期时刻，或让宿主离开 `match_exp`。
  - 上面这种重新排上的，`drain_due_triggers` 报 `Rescheduled`，`next_due_at_ms` 可以是已经过去的时刻；以前没有任何结果。重新排上又在同一个目标里作废的，报 `StaleFenceSkipped`。
  - 记下一次失败时又出错（例如连接断开）的，这一条报 `FailedRetry`，`error` 里写明没能记下，`attempts` 不变，`next_due_at_ms` 是租约到期的时间；它留在 `leased`，到期之后由下一次执行接着做。这一批里别的照常处理，已经触发的照实报。以前 `drain_due_triggers` 报错返回，前面已经触发的也就看不到。任务被取消的，仍然抛出。**一直记不下来的，`attempts` 一直不变，这一条不会进死信，每次租约到期都再执行一次**；要按 `error` 报警，不能只等死信。
  - 做了一半的触发器，剩下的步骤在新版本的声明里去掉了的，下一次执行时标 `fired`，不再做别的。
- **`OutboxEngine::fail_outbox` 只接受已交给控制器的引擎**，否则报 `AsyncError::InvalidConfiguration`，条目不变。只有 driver 的后台进程，要先用同一份 schema 建一个控制器，再 `attach`。
- SQLite 上，后台进程的语句等别的事务等满 5 秒时（`ConnectionBusy`，第 3.2 节），`ManagedWorker` 的这一轮不抛错，写进报告的 `outbox_errors` 或新增的 `trigger_errors`；条目与计时器不算失败一次，租约到期后再认领。其余几点：
  - 已经做成、却没能记下来的，会再做一次：发件箱与外部过程的处理器，以及计时器派发的交互或事件源。这一点与进程中途退出时相同，它们本来就要经得起重复。
  - 这一轮不会停下，接着处理下一条，下一条也可能等满 5 秒。
  - 处理器自己在事务的回调里直接用了 driver 时，每次都报 `ConnectionBusy`，所以它永远不会进死信，只会一轮一轮出现在报告里。报告里反复是同一条，就查它的处理器。
  - 计时器的结果是 `FailedRetry`，`attempts` 不变，`next_due_at_ms` 是租约到期的时间。直接调用 `drain_due_triggers`、`claim_outbox_batch` 的，认领时遇到它仍会抛出，自己的循环要接住。自己逐个字段构造 `ManagedWorkerTickReport` 的，要加上 `trigger_errors`。
- `Controller::driver`、`Controller::read_replica_driver` 带 `Cap`，`Controller.storage` 不再是公开字段。需要 driver 的代码留着自己建控制器时用的那一个；读数据用 `Controller` 的读方法。要传 `ERStorage` 的（例如 `reserve_sequence_range`），用 `ERStorage::new(schema, dialect)` 自己建一个，它只能读与建表。
- 钩子收到的事件是副本，改它不再影响内核；钩子收到的目标、工厂收到的声明是只读的。

### 6.1 载荷只读，交给应用的值是它自己的

**载荷与 `metadata` 在派发开始时取一份副本，之后谁也改不了。** `InteractionContext` 只能用 `InteractionContext::new` 造，参数照旧是 `Map`；它的两个字段从 `Map[String, SqlValue]` 换成只读的 `InteractionFields`。放行时看的、动作用的、冲突之后重试用的、记进事件行的，因此是同一份。以前条件、动作或调用者手里的 `Map` 改了载荷，这几处就各用各的：按旧值放行、照新值写入，事件行上记的又是另一个。

| 原来 | 现在 |
|---|---|
| `ctx.payload.get("x")`、`contains`、`length`、`is_empty`、`keys`、`each`、`for name, value in ctx.payload` | 照旧 |
| 把 `ctx.payload` 当 `Map` 传，例如 `writer.create_fact("Doc", ctx.payload)` | `ctx.payload.to_map()`，每次给一份新的 |
| `ctx.payload["x"]`，以及上一行没有列出的 `Map` 方法 | 先 `to_map()` |
| 条件、策略或钩子里 `ctx.payload.set(…)` | 编译不过。要用算出来的值，在动作里算；要给后面的步骤看，由 `after_dispatch` 返回 |
| `{ ..ctx, payload }`、`{ user_id, payload, metadata }` | `InteractionContext::new(user_id=…, payload=…, metadata=…)` |

**应用的函数各自拿到什么，改了会怎样。** 「自己的一份」指这个函数独有：改它，别的函数、调用者与内核都看不到。

| 函数 | 拿到的 | 含机密列吗 | 改了会怎样 |
|---|---|---|---|
| 条件、策略处理器 | `interaction_ctx` | 载荷照原样 | 改不了 |
| 动作 | `InteractionContext` | 载荷照原样 | 改不了 |
| `register_after_dispatch` | 事件：自己的一份；返回的 `Map` 收进 `after_dispatch_context` | 含：在事务之内 | 没有影响。以前下一个处理函数看到改过的 |
| 事务内的审计回调 | `deltas`、`interaction_names`、`event_ids`：自己的一份 | 不含，`interaction_ctx.payload` 里也不含 | 没有影响。以前下一个回调看到改过的 |
| `before_commit` | 事件：自己的一份 | 含：在事务之内 | 没有影响 |
| `after_commit` | 事件：自己的一份 | **不含** | 没有影响。以前几个钩子与提交后的步骤共用一份 |
| `register_post_commit` | 事件与 `after_dispatch_context`：自己的一份 | 不含，`interaction_ctx.payload` 里也不含；应用自己换名放进上下文的除外（第 6.4 节） | 没有影响。以前清空事件，副作用就不运行；写保留键，计时器就改期 |
| 副作用处理器 | 事件：自己的一份 | 不含 | 没有影响 |
| 擦除钩子 `on_erase_subject_with_context` | `before_snapshots`：自己的一份 | 含：在事务之内 | 没有影响。以前下一个钩子看到改过的 |
| `cleanup_async_tasks` 的 `on_tasks_deleted` | `deleted_tasks` | 任务的参数与结果照原样 | 没有影响。以前清空它，报告的 `removed` 变成 0 |
| `dispatch`、`run_in_business_transaction` 的调用者 | `DispatchResult`：自己的一份 | 不含 | 没有影响。以前在业务事务里改它，提交后的步骤看到改过的 |

要改的代码：

- **靠改 `mutations` 或 `after_dispatch_context` 影响后面步骤的，不再起作用。** 要不要做某个副作用，由它自己的处理函数决定；要传给提交后处理函数的内容，由 `after_dispatch` 返回。
- **`after_commit` 处处都不带机密列。** 保留期清理、任务清理与异步结果交付这几处以前带。需要机密值的，在动作或 `before_commit` 里取。
- **推迟计时器只有一个办法：动作里的 `defer_scheduled_trigger`。** 保留键 `scheduled_trigger_defer_due_at_key`、`extract_deferred_trigger_due_at_ms` 与 `@runtime.deferred_trigger_due_at_ms` 已删去，结果里改看 `DispatchResult.scheduled_trigger_deferred_to_ms : Int64?`。这个字段只说明动作要了什么，改它不改计时器。逐个字段构造 `DispatchResult` 的测试要加上它。
- `Controller::redact_mutation_events` 与 `Controller::notify_after_commit` 应用不能再调用。凡是交给应用的提交后事件都已去掉机密列，通知钩子由内核做。
- 传给 `claim_outbox_batch` 的 `topics`、两个清理方法的 `statuses`、`DispatchOptions` 里的 `query` 与 `retry_backoff_ms`，以及读方法的条件、查询树、排序、聚合与 `hydrate_lookups` 的查法，都在调用开始时取副本，排队等前一个操作之前就取好；调用没有返回时改它们，这一次不受影响。以前动作里的读要等前一个操作结束才取，条件处理函数改了 `query`，`Get` 返回的行和列就跟着变。

### 6.2 提交之后的错误

**已经提交的，就报成已经提交；提交之后的错误另外写出来，后面的步骤照常做。** 提交之后的错误有两种：`after_commit` 报错，一个钩子报错，后面的钩子照样收到通知；擦除之后从外部存储删大对象失败，其余的对象照样去删，没有删掉的由后台接着办（第 9 节）。

| 操作 | 提交之后出错，以前 | 现在 |
|---|---|---|
| `dispatch`、`dispatch_event_source`、业务事务 | 抛出，看上去像没有提交；提交后处理函数与副作用不运行 | 照常返回，错误在 `post_commit_phase.failures` 里，`name` 是 `"after_commit"` 或 `"external_blob_delete"`；提交后的步骤照常运行 |
| `drain_due_triggers` | 有的写成 `FailedRetry`，有的整条不见 | 照实报 `Fired` 等，错误在每种结果新增的 `post_commit_failures` 里。开了 `run_retention_after_dispatch` 的，派发之后那次清理的错误也在里面；清理本身失败的，`name` 是 `"entity_retention"` |
| `cleanup_async_tasks` | 这张表算作失败 | 照常报告，错误在 `AsyncCleanupTableReport.post_commit_failures` |
| `maintain_entity_retention` | 停在这一批，后面的不清理 | 清理完，错误在 `RetentionReport.post_commit_failures`。清理本身中途失败、而前面的批次已经提交的，抛出 `RuntimeError::RetentionIncomplete(report~, error~)`：`report` 是已经删掉的，不会撤回；抛出别的错误，就是一行也没有删 |
| `erase_subject` | 抛出 | 照常报告，错误在 `SubjectErasureReport.post_commit_failures` |
| `handle_async_return`、`settle_external_process` | 抛出钩子自己的错误。`ManagedWorker` 因此把条目记为失败，之后再调用外部处理函数 | 照常返回 `Applied`，错误在它新增的 `post_commit_failures` 里；`ManagedWorker` 确认条目，报告的 `external_process_outcomes` 里看得到 |
| 后台工人（`ManagedWorker`）：外部过程已经结算，或 `register_outbox_handler` 的处理函数已经做完，而条目确认不了 | 记为一次失败的尝试 | 不算失败：`outbox_errors` 里写明，条目的 `id` 在新增的 `outbox_unacknowledged` 里；条目留在租约里，租约到期后再领一次。这一次尝试已经了结的外部过程，那时直接确认，不再调用处理函数；`register_outbox_handler` 的处理函数会再调用一次 |
| 后台工人：条目的失败记不下来；计时器的锁释放不了；`tick_once` 里计时器那一半出错 | 抛出，这一轮已经做完的整份报告丢失 | 照常返回报告，错误在 `outbox_errors` 或 `trigger_errors` 里 |
| `recompute_time_dependent`，以及 axiom 自己测试用的 `TestWriter` | 抛出钩子自己的错误 | 抛出 `RuntimeError::AfterCommitFailed(operation~, failures~)`：已经提交，**不要重做** |

**外部过程的处理函数，已经了结的尝试不再调用。** 了结是指：已经结算（办成、失败、取消、到期），被新的一次尝试取代，宿主行已删，或宿主已离开进行中的状态。以前调用之前不查，条目再领一次就再调用一次：处理函数第二次报错的，共调用 7 次，条目进死信，而宿主行早已是办成的状态。用 `register_outbox_handler` 处理外部过程的主题的，也一样。

- 还会再调用的，只有调用过而尚未了结的：处理函数没有做完就中断，它的回答没有结算成，或它回答的是 `Started`。这时对方可能已经收到过请求。**会花钱或不能重做的，把 `record_id` 与 `attempt_fence` 作为幂等键交给对方。**
- 第一次领到条目时已经了结的（例如排队时宿主就被取消或删除），处理函数一次也不调用，以前会调用。要在这时做清理的，改在取消或删除它的动作里做。
- **同一宿主上由同一个状态触发的几个外部过程**，先办的一个改了这个状态，其余的就算了结，处理函数不会被调用，报告只写 `AlreadySettled`；以前每个都调用。从声明上看得出两个会一同开始、而一个在开始或办成时改状态的，现在编译就拒绝（第 7.1 节，那里有改法）；其余的编译通过，还会这样：失败、过期、取消时才改状态的，状态由处理函数的回答决定的，条件要经关系才知道、或写在声明自己写的列上的。
- 读不出是否了结的（库出错，或 `_RealDictionary_` 里的记录不是认得的写法），不调用处理函数，不算失败，条目留在租约里，`outbox_errors` 里写明；记录认不得的，写出它的键。这个过程的超时计时器也停在那里，`attempts` 不增加，每一轮的 `FailedRetry` 里写出同一个键。把那一行改对，两边都会接着做。直接调用 `settle_external_process` 遇到后一种，报 `ComputationFailed`，以前当成没有结算。

**没有删掉的大对象，每个地址一条**：`name` 是 `"external_blob_delete"`，`message` 里写明地址与存储报的错。这只是告诉你此刻还没有删掉：待删的名单在库里，`Controller::maintain_external_blobs` 会办到删掉为止（第 9 节），应用不用自己去删。

**遥测送不出去的，也报出来。** `TelemetrySink::emit` 抛出的错误以前丢掉，现在写进这次派发的 `post_commit_phase.failures`，`name` 是 `"telemetry"`；计时器派发的，在 `DrainTriggerOutcome` 的 `post_commit_failures` 里。派发照样办成，提交后的步骤照常运行。

- 只读的 `Get` 与什么都不存的事件源，`post_commit_phase.status` 以前总是 `NotRun`，现在遥测失败时是 `Failed`，数据照常返回。
- **看到 `Failed` 就重跑提交后处理的（`rerun_post_commit`），先看 `failures` 的 `name`**：只有 `"telemetry"` 的不要重跑，处理函数已经做完了，重跑也不会补发遥测。
- 业务事务里只读的 `Get`，遥测的错误仍然不报：业务事务的结果里没有它的位置。

**提交之后任务才被取消的，没有报告。** 例如 `@async.with_timeout` 在提交与返回之间到时：调用方得不到结果，而库里已经提交；没有轮到的钩子收不到 `after_commit`；没有删掉的大对象不报出，但仍由后台删掉。超时之后不要当成没有做，要查库，或带着同一个幂等键再派发一次。

要改的代码：

- **靠派发或 `erase_subject` 抛错得知 `after_commit` 或删除大对象失败的，改看 `post_commit_phase.failures` 与 `SubjectErasureReport.post_commit_failures`。** 有擦除要求的，擦除的那一刻内容是否已经不在，看 `SubjectErasureReport.external_blobs_left`：是 0 就都删掉了。
- 逐项匹配 `RuntimeError` 的加上 `AfterCommitFailed` 与 `RetentionIncomplete`；逐个字段构造或匹配 `DrainTriggerOutcome`、`SettleOutcome::Applied`、`AsyncCleanupTableReport`、`RetentionReport`、`SubjectErasureReport` 的，加上 `post_commit_failures`（匹配时写 `..` 的不用改）。
- `AsyncReturnOutcome::Applied` 现在带 `post_commit_failures~`：匹配写 `Applied(..)`，`== Applied` 改成 `is Applied(..)`。
- 靠 `ManagedWorker` 的 `poll_outbox_once`、`poll_triggers_once`、`tick_once` 抛错得知库出了问题的，也要看报告里的 `outbox_errors` 与 `trigger_errors`。`outbox_errors` 里有没办成的，也有不必再办而没有确认的；要区分的，看 `outbox_unacknowledged`。后一种的文字写明是处理函数已经办完，还是早已了结、这一轮没有调用处理函数。自己逐个字段构造 `ManagedWorkerTickReport` 的，要加上它。释放计时器的锁时连接已经断开的，`trigger_errors` 里写明；锁随连接结束，下一轮照常触发，不用处理。**自己实现或包装 `AdvisoryLockHandle` 的，`release` 失败时必须结束那条连接，不能还回池子**：还回去，锁就一直被占着，之后各轮只报 `triggers_skipped_due_to_lock`，计时器不再触发。
- 租约已被别的执行者接手的触发器，在 `drain_due_triggers` 里没有结果，它前一步提交之后的错误也就不出现。

### 6.3 错误里的机密，与存下的错误

**存下的错误只有类别与代码，没有原文。** `_Outbox_.last_error` 与 `_ScheduledTrigger_.last_error` 仍是一段 JSON，内容变了：

| 键 | 内容 |
|---|---|
| `kind` | 哪一种错误，例如 `ActionRejected`、`UniqueConstraintViolation`、`QueryFailed`；不是内核的错误一律是 `ApplicationError` |
| `code` | 只在有的时候才写：SQLSTATE、schema 里声明的 `violation_code`、内核自己的错误代码（例如 `VersionConflict`） |
| `code_not_stored` | `true`：错误带着代码，但它不是上面那几种，没有存。没有 `code` 也没有这一项的，是错误本来就没有代码 |
| `attempt`、`failed_at_ms`、`lease_owner` | 第几次、什么时刻、哪个执行者，与以前相同 |

以前的 `message` 没有了；`code` 不再有应用自己起的代码（`w.reject(code=…)`、`fail_outbox` 的 `error_code`），因为它可以是任何文字；这时写 `code_not_stored: true`，看到它就去查当场的日志。**要按代码区分失败的（例如「余额不足」不必再投），在当场的调用方处理**：发件箱的处理函数里接住错误，或看 `drain_due_triggers` 的结果。将来业务码由声明给出，那时再存。已经存下的旧行不改，里面仍可能有明文，要清就自己清。原文只交给当场的调用者：`ManagedWorker` 每一轮的报告（`outbox_errors`、`trigger_errors`）与 `drain_due_triggers` 的结果。**靠查这两列排查故障的，改为在当场把报告写进日志**；这些文字里可能有处理函数自己写进去的机密，写日志之前自己去掉。

`DrainTriggerOutcome` 的 `FailedRetry`、`MovedToDeadLetter` 里，`error` 以前是同一段 JSON，现在是错误的文字，去掉了宿主行的机密值；`OutboxFailOutcome::MovedToDeadLetter` 的 `last_error` 是存下的那段 JSON。

`fail_outbox` 改收错误本身：

| 原来 | 现在 |
|---|---|
| `outbox.fail_outbox(driver, id, worker, "文字", error_code=Some("X"), secret_values=[…])` | `outbox.fail_outbox(driver, id, worker, err)`，`err` 是接住的那个错误。手上只有文字的，用 `Failure::Failure("文字")`，存下的是 `ApplicationError` |

它不再读宿主行，所以宿主行读不到时也记得下这次失败。以前在 PostgreSQL 上记不下来，这一条会一直重投，进不了死信。

**所有入口抛出的错误都去掉已知的机密值**，不再只是派发与业务事务：`erase_subject`、`maintain_entity_retention`、`handle_async_return`、`settle_external_process`、`recompute_time_dependent` 与测试写入，包括 `before_commit` 的拒绝。机密列是整数、浮点数、小数、JSON 或字节的，也认得；数按数值认，同一个数写成 `100000000000000000000`、`1e+20`、`1.0E20` 都去掉（OOS-158），四舍五入到不足 15 位的认不出；小数用 `@debug.to_string` 打出来的写法（`98765.40` 打成 `unscaled: 9876540`）也认得；计算用 `aggregate` 读到的机密列，分组的值与最大、最小、合计、平均也算见过的；载荷里实体的机密列也算。错误文字里原来能看到的这些值，现在是 `[REDACTED]`；测试若比较整段文字，照此改。**不到四位的整数认不准**：它单独成词时在文字里抹去，紧贴着字母（`x123`）的留着；在拒绝的 `params` 里作为 JSON 的数时也留着，不与正常的 `5` 混淆。 错误里运行时给的名字也去，以前原样带出：`ConcurrencyConflict` 与 `PostCommitRerun` 的 `record_id`，业务事务的名字，`TransactionRetryExhausted` 与 `AfterCommitFailed` 的 `operation`（里面有记录的 id）。拿它们去找那一行的，id 里不要含机密。

**处理函数经上下文读到的行，其中的机密写进错误时都会去掉**（OOS-154）。以前条件、策略、动作与业务事务用 `find_records`、`find_one`、`find_relations`、`find_page` 读到的行才算数；`after_dispatch`、审计回调、提交后处理函数与副作用读到的一概不算，错误里、触发器的失败里与 `post_commit_phase.failures` 里都是明文。现在这几处用同样的方法读到的行也都算。用 `aggregate` 读到的与按机密列排序的分页游标里的仍不算，见第 11 节。只影响错误的文字：读到的行、交回的上下文与存下的内容都没有变。

**处理函数里读大对象，改用上下文的 `read_external_blob(descriptor)`**，不要用 `Controller::read_external_blob`。条件、动作、`after_dispatch`、审计、业务事务、提交后处理函数、副作用、计算与 `on_tasks_deleted` 的上下文都有，参数与报的错相同。描述符来自机密列的，内容写进错误时会去掉；经 `Controller` 读的认不出来，会原样带出。**超过 65536 字节的只认整段的文字**：把其中一项或一段写进错误的，或内容是二进制的，去不掉，不要这样写。schema 里有机密的，读出的内容不论机密与否都留在内存里，到派发或整个业务事务结束，同一个描述符只留一份；一次派发里要读许多大对象的，留意内存。

`cleanup_async_tasks` 的 `on_tasks_deleted` 里读行，用上下文新加的 `find_one`、`find_records`、`find_relations`；仍用 `ctx.tx` 或 `ctx.storage` 读到的机密，写进错误会带出。`AsyncCleanupHookContext` 有了私有字段，不能再用字面量自己造一个（例如在测试里直接调用回调），改经 `cleanup_async_tasks` 调用。

### 6.4 存下与交出的内容

**拿去办事的内容只按声明去掉机密列；`after_dispatch` 的上下文按键名去；按值抹去的只剩错误、失败记录与日志。** 以前几处都按值抹：机密列里是 `2026` 或 `stripe`，同一行别的列、行的 id 里的 `2026`、`stripe` 也变成 `[REDACTED]`，发出去的、重放交回的就悄悄错了。

| 哪里 | 以前 | 现在 |
|---|---|---|
| 发件箱（`payload_json`、`old_record_json`）、计时器的载荷、外部过程的命令 | 这一行的机密列不发；它们的值从别的列里抹去；JSON 里与任何机密列同名的键去掉 | 只去掉这一行的机密列，别的列一字不改，见下 |
| 存下的派发结果（`_DispatchIdempotency_.result_json`）与重放交回的 `mutations` | 机密列不存；它们的值与 JSON 里同名的键也去掉，重放与第一次可能不同 | 只去掉机密列。重放交回的与第一次逐字相同 |
| `after_dispatch` 的上下文：交回调用方的、提交后处理函数收到的、存下的（`context_json`）、重放交回的 | 对象里与机密列或机密载荷项同名的键去掉，文本里的留着；机密的值抹去；几处不一定相同 | 同名的键在任何一层都去掉，文本里是 JSON 的也一样；别的不改。四处是同一份 |
| 提交后处理函数与副作用处理函数交回的值 | 同上 | 同上：只按键名去 |
| 事件行（`_InteractionEvent_.payload_json`）与遥测里的载荷，声明为实体或关系的项（`EntityRef`、`RelationRef`） | 整项原样存 | 去掉它的机密列，并沿声明的关系逐层去：`owner.cards[].pin` 也去。关系的机密列写在对端实体里的（`cards[].phrase`）、写在 `&` 或 `link` 下面的（`cards[].&.phrase`），都去；对端实体自己也声明了同名列的，写在实体里的算实体的列，照它的声明。列表里的每一个、文本里的 JSON、声明了 `is_ref=true` 却传来整个对象的，都一样。视图与它的实体、合并实体与它的输入是同一张表的几个名字：关系声明在哪一个上，载荷项用哪一个名字，都去。同一张表的两个视图各有一条同名的关系，只有一条的目标把那一列标为机密的，两条都去 |
| 提交后处理函数与审计回调收到的 `interaction_ctx.payload` | 与任何机密同名的项都去掉，这次派发里声明为普通的也去；实体里的机密列照给 | 与事件行相同：这次交互里声明为普通的项照给，没有声明、只与别的交互的机密项同名的也照给；事件源照同名的交互的声明；没有同名交互的，没有人声明它的载荷，它的项仍按名字去 |
| 没有声明结构的 JSON 与文本载荷项、幂等键 | 原样 | 不变，里面与机密列同名的键也留着 |
| 拒绝的 `params` | 同名的键去掉，文本里的留着；机密的值抹去 | 它说的是错误，两样都做，任何一层都去；机密值作键名的，键名也写成 `[REDACTED]`，因此同名的后面加编号 |

**应用自己把机密放到别处的，框架不替你去掉**（OOS-129）：

- 写进普通文本列、没有声明结构的 JSON 或幂等键的，照原样存、照原样发。**把那一列也标成机密**，或改用声明为带机密列的实体。
- 在 `after_dispatch` 里换个名字交回的，例如 `{"held": 令牌}`，原样交给调用方，也原样存进库。不要交回；非交回不可的，用机密列的名字，它就会被去掉。
- 反过来，上下文里正常的键碰巧与某个机密列同名的（例如某个实体有机密列叫 `code`），也一起去掉。要留的，换个名字。
- 上下文里的文本若是超过 520 层的 JSON，找不到底，整段换成 `[too deep to be searched for secrets]`。

**声明为实体或关系的载荷项，读不懂的不收。** 内容以 `{`、`[` 或 `"` 开头却不是合法的 JSON（例如多一个逗号）、超过 520 层，或者是字节的，派发报 `RuntimeError::InvalidPayload`，写明是哪一项，不带原文；交互、业务事务里的派发与 `dispatch_event_source` 都查。以前照收，原文连同机密一起存进事件行。只查自己或沿关系能走到机密列的实体与关系；普通的 id 照收。**id 本身以这三个字符开头的，现在也被拒绝**，例如 `{3F2504E0-4F89-11D3-9A0C-0305E82C3301}`、`[old] 7`：换成不带括号的写法，或把这一项声明为普通文本（`Scalar(String)`）。

**从事件行读机密的计算不能编译**，见第 7 节。回调自己从 `payload_json` 里取的，编译时看不见，取到的是没有：不要当作空值去算。

存下的载荷，最外层：

- 交互的没有变：声明为机密的项，或没有声明而与机密列同名的项，不存；声明了而没有写敏感度的算普通项，照存。
- **事件源有同名的交互的，现在照那个交互的声明**，与经交互派发时完全相同。以前总是按名字去，声明为普通的项碰巧与别的交互的机密项同名（例如 `token`），也悄悄不存，现在会存下，也进幂等键的比较。
- 事件源没有同名的交互的，没有变：与任何机密同名的项不存，别的整项照存，里面有机密也看不出来。要去掉实体里的机密列，声明一个同名的交互，把那一项声明为 `EntityRef`。

**存下与发出的会比以前多。** 多出来的有两种，升级之前各查一遍：

1. JSON 列里与机密同名的键。以前不论在哪一层、是不是同一个实体，都悄悄去掉；`payload_fields`、`input_projection` 里经过这种键的路径（例如 `doc.code`）悄悄跳过。现在都照原样。
2. 普通列里含有同一行机密值的文字，例如 `note` 里写着这一行的令牌。以前换成 `[REDACTED]`，现在照原样。

会多出来的列：

- `_Outbox_` 的 `payload_json` 与 `old_record_json`，也就是发件箱的处理函数收到的 `payload` 与 `old_record`；外部过程的命令也在 `payload_json` 里，处理函数收到的是 `input`；
- `_ScheduledTrigger_` 的 `payload_json`，它又是计时器所派发的交互或事件源的载荷，因此也进 `_InteractionEvent_.payload_json`；
- `_DispatchIdempotency_` 的 `result_json`。

订阅事件行（`_InteractionEvent_`）的发件箱也一样：没有声明结构的 JSON 载荷项里同名的键，以前在发出的那一份里去掉，现在照发。

第一种，对每个声明了发件箱、计时器或外部过程的实体，以及带幂等键的操作会写的实体，查它的每个 JSON 列。`pin|code` 换成 schema 里全部机密列与机密载荷项的名字，`Card`、`doc` 换成自己的表与列；有订阅事件行的发件箱的，再查一遍 `_InteractionEvent_` 的 `payload_json`：

```sql
-- PostgreSQL；文本里的 JSON，不论套了几层，都查得到
SELECT "id" FROM "Card" WHERE "doc"::text ~ '"(pin|code)\\*"\s*:';
-- SQLite；每个名字写一对条件，第二个查的是文本里的 JSON
SELECT "id" FROM "Card" WHERE "doc" LIKE '%"pin"%' OR "doc" LIKE '%\"pin\"%';
```

SQLite 的这一句**查不出套了两层以上的文本**（文本里的 JSON，里面又有一段文本是 JSON）。有这种内容的，改用 `"doc" LIKE '%pin%'`：不会漏，但多出来的要自己看。

第二种，对同样的实体，每个机密列配每个普通的文本列与 JSON 列查一遍：

```sql
-- PostgreSQL
SELECT "id" FROM "Card" WHERE position("pin"::text IN "note"::text) > 0 AND "pin"::text <> '';
-- SQLite
SELECT "id" FROM "Card" WHERE instr("note", "pin") > 0 AND "pin" <> '';
```

机密列里是整数或很短的，会查出碰巧相同的，自己看。查出来的，若不是机密，不用管，处理函数从此收得到它；**确实是机密的，那一列也标成 `Secret`，或把机密从里面挪走**。

动作收到的载荷、应用自己的列不受影响。已经存下的旧行不改，里面的 `[REDACTED]` 也还在：`_DispatchIdempotency_` 的旧行可以按 `created_at` 删去，删了之后同一个键会重新执行。

### 6.5 按名字登记的处理器

以前名字拼错、忘了登记，大多不报错：派发返回成功，什么也没做（OOS-117）。现在：

**登记时拒绝 schema 里没有的名字**，报 `RuntimeError::UnknownHandlerName(kind~, name~, similar~)`，`similar` 是相近的已声明名字。这些登记函数因此都 `raise RuntimeError`，在不能抛错的函数里调用的，要给那个函数加上 `raise`。

| 登记 | 名字要是 |
|---|---|
| `register_action` | 一个交互 |
| `register_condition`、`register_policy_condition` | 某个交互的条件或策略里写的 `handler_name` |
| `register_after_dispatch`、`register_post_commit` | 一个交互或事件源 |
| `register_side_effect_handler` | 某个副作用的 `handler_name`，含先用 `register_record_mutation_side_effect` 另加的 |
| `register_record_mutation_side_effect` | `record_name` 是一个实体、关系，或交互事件的记录名；自己的名字不能与已有的副作用相同（报 `Unsupported`），以前后一个被丢掉 |
| `register_computation_factory` 与它的几种变体 | 一个算子的种类 |
| `register_custom_computation_factory`、`…_binding_factory` | 某个 `Custom` 计算的 `name` |
| `ComputationCallbacks` 里字典的增量函数、事件变换的目标行函数 | 某个计算的 `callback_name`，或同名的主函数也登记了。`setup` 时查。其余的回调名没有用到不报错：一份回调可以给几个 schema 用 |
| `ManagedWorker::register_outbox_handler`、`ignore_topic` | 某个投递或外部过程的 topic（报 `AsyncError::InvalidConfiguration`） |

- 已经不再声明的 topic，发件箱里还有没发完的条目时，新版本没有地方登记它的处理器：先用旧版本发完，再升级。
- 只读执行的 `Get` 没有提交，给它登记 `register_post_commit` 报 `Unsupported`；以前收下，从不运行。用 `register_after_dispatch`。

**缺的处理器在写任何东西之前拒绝**，报 `RuntimeError::HandlersMissing(needed_by~, missing~)`：`needed_by` 是要用它们的那个入口，`missing` 一次列全。`setup` 查全部；没有执行过 `setup` 的程序，每个会写的入口自己查（下一节）。所以**处理器要在 `setup` 之前登记完**。查这些：

- 条件、策略、副作用点名的处理器没有登记。没有执行过 `setup` 就做只读执行的 `Get`，不在这里查，走到缺处理器的条件时报 `Unsupported`（第 4.1 节）。
- 声明的计算没有人算：`Custom` 既没有工厂，也没有回调；异步的计算没有挂定义（下一节）。
- 计算点名的回调没有登记。以前有的在 `setup`、有的到派发才报 `ComputationFailed`。
- 外部过程与发件箱主题的处理器：只由 `ManagedWorker` 的轮询查。以前缺了报 `InvalidConfiguration`，现在同在这份清单里；`verify_topic_closure()` 仍报 `InvalidConfiguration`。关掉 `require_topic_closure` 时，一个主题上有几个外部过程的，仍要登记全：轮询这个主题会认领它们全部的条目，以前没登记的那个被计成失败，直到进死信。
- `Ephemeral` 的交互（不是 `Get`）什么也不会留下：没有动作、`after_dispatch` 与提交后处理器，没有条件，不擦除数据，应用也没有登记 `RuntimeHook`。

**没有动作处理器的其他交互照旧接受**：只靠计算、投递或外部过程的，或只为留一行事件记录的，都是正当写法，从声明上与忘了登记分不清。要查这一种，登记完之后调 `Controller::verify_handler_closure()`。它不再报 `UnmatchedHandler`，这一种已经在登记时拒绝。

#### 每种程序各要登记什么

以前一个后台程序可以只登记自己用到的处理器，不调 `setup`。现在它要登记齐**它自己会执行的那些**，缺了整个调用报错。这时没有认领任何一行，不计重试次数，外部过程的处理器也没有运行；补上登记之后，同一批照常办。

先看是哪种程序，再按它实际调用的入口核对下一张表：

| 程序 | 要登记 | 不用登记 |
|---|---|---|
| 网页进程：`setup`、`dispatch` | 动作、条件、策略条件、`after_dispatch`、提交后处理器、副作用；计算的工厂与回调；异步计算的定义 | 外部过程与发件箱主题的处理器；取任务用的密钥 |
| 后台工作者：`tick_once` | 每个外部过程与发件箱主题的处理器，或 `ignore_topic`；计算的工厂与回调；异步计算的定义；有触发器派发交互或事件源的，再加网页进程的那些 | 没有这种触发器的，动作与条件等都不用 |
| 取异步任务的程序 | 异步计算的定义；计算的工厂与回调，因为送回结果会写数据 | 动作与条件等，除非它也派发 |
| 迁移程序：`migrate` | 计算的工厂与回调，不含异步计算的；`MigrationHandlers` | 其余都不用 |
| 安装：`MigrationEngine::setup`、`Controller::setup` | 与网页进程相同 | 同网页进程 |
| 只读的程序：`find_*`、`count`、只读执行的 `Get` | 什么都不用，也不要调 `setup` | |

不管哪种程序，调 `setup` 就按网页进程那一行查全部，包括 `setup(Attach)`。

**不齐时**：整个调用报 `HandlersMissing`，写之前就停下，一次列全缺的每一个、谁声明的、用什么登记；补上再来，数据没有变。漏掉动作、`after_dispatch` 与提交后处理器的不报，因为从声明上看不出是不是忘了（`Ephemeral` 的交互例外，见上）。

| 程序调用 | 要登记 |
|---|---|
| `dispatch`、`dispatch_event_source`、业务事务里的 `dispatch` | 动作（见上）、条件、策略条件、副作用、计算的工厂与回调。副作用在派发的那个进程里运行，所以一样要登记 |
| `drain_due_triggers`、`poll_triggers_once`，schema 里有触发器写了 `target_interaction` 或 `target_event_source` | 同上，触发器的派发也是派发 |
| 同样两个，触发器都只写 `on_due_patches`，或只有外部过程的超时、`RealTime` | 计算的工厂与回调 |
| `poll_outbox_once` | 每个主题与外部过程的处理器，或 `ignore_topic`；有外部过程要办的，再加计算的工厂与回调，因为结算会写数据 |
| `tick_once` | 上面两项合起来，在两项都没有开始之前查 |
| `settle_external_process`、`handle_async_return`、`erase_subject`、`maintain_entity_retention`、`recompute_time_dependent` | 计算的工厂与回调 |
| `migrate`（不含 `dry_run`） | 计算的工厂与回调，在取锁之前查 |
| 只读：`find_*`、`count`、只读执行的 `Get` | 什么都不用；不要调 `setup`，它查全部 |

- **网页进程不用登记外部过程与发件箱主题的处理器**，它们只登记在轮询的 `ManagedWorker` 上。
- **异步计算的定义，每个会写数据的程序都要挂；取任务去做的程序才需要密钥。** `Custom`、`Transform`、`KeyedProjection` 三种一样，网页进程也要挂：`AsyncComputationEngine::register` 登记定义，再 `attach(controller)`。任务是在写数据的那个事务里由定义排进去的。没有定义时，以前有的新建宿主报 `ComputationFailed`；有的更新宿主返回成功，任务却没有排进去。现在写之前就报 `HandlersMissing`，一次列全缺哪几个定义（`kind=AsyncDefinition`，`name` 是目标，如 `Item.title`），`registered_with` 写明怎样挂。
  - 挂定义不启动取任务的循环，`AsyncComputationDef::new` 也不要密钥。`compute` 在写数据的程序里运行，只给出任务的参数，不要在里面用密钥；拿密钥去做事的是取任务的那个程序。
  - 不用挂的只有两种：应用用自己的钩子存这条计算的任务（`keeps_tasks_of` 返回 `true`），或自己给它登记了 handle（`Controller::register_declared_computation`）。
  - 另外登记了当场给出值的回调，也不能代替定义。挂了定义的，声明里点名的回调不用登记；由应用自己的钩子存任务的，仍要登记，缺了写之前就报。
  - 上表里写着「计算的工厂与回调」的入口，除 `migrate` 外都查这一条。`migrate` 不排任务，它向 `MigrationHandlers.async_completion` 要结果，所以异步计算的定义与回调都不要；`MigrationEngine::setup` 的安装走 `setup`，要定义。只读的程序不用挂。
- 主题的处理器自己又派发，而这个程序缺派发要用的处理器：这一轮到此为止，这一条与还没办的原样放回，不计次数。它是这一轮第一条的，`poll_outbox_once` 抛出这个错误；前面已经办了几条的，照常返回报告，错误在 `outbox_errors` 里，下一轮再抛。触发器同样：前面已经触发过的，这一个报成 `FailedRetry`，次数不变。
- 自己写循环、直接调 `claim_outbox_batch` 与 `settle_external_process` 的，结算报 `HandlersMissing` 时不要调 `fail_outbox`：什么都没写，条目在租约到期后会再被认领。先修好登记。
- 建议把登记写成一个函数，**用同一份 schema 的**各进程共用。用得到密钥的处理器另放一处，只在后台工作者里登记。
- **同一份登记代码不能原样给只含部分声明的控制器用**，例如测试或工具里只编译了几个模块的那种：登记它的 schema 里没有的名字，报 `UnknownHandlerName`，以前收下不管。按模块各写一个登记函数，控制器含哪些模块就调哪几个；`ComputationCallbacks` 大多不受这个限制（上面的第一张表）。

一个登记函数的样子：

```moonbit nocheck
fn register_all(app : @axiom.ManagedRuntime) -> Unit raise {
  app.controller.register_condition("may_place", may_place)
  app.controller.register_side_effect_handler("tell", tell)
  app.controller.register_action("Place", place)
  // 其余的动作、条件与副作用
}
```

## 7. schema：原来能编译、现在被拒绝的声明

`Schema::compile` 与 `Schema::new` 都查。

- **一个存储列有两个属主**：报 `DuplicateDerivedOwner`。合并实体与它的输入、视图与它的基表、同一基表的两个视图，所指的同一列算一列；两个视图的条件互斥也不行。关系存成外键时，外键列属于这条关系，不能再有计算、状态机、外部过程或触发器写它；外键列也不能同时是一个属性或另一条关系，不管由谁写（第 7.6 节）。改法：声明成两列，或去掉一个声明。
- **计算写不进去的键列**：`KeyedProjection` 的键列、`auto_create_host` 的宿主键列归别的声明所有时，报错。以前编译通过，每次写都失败。
- **重名**：同名的两个 `ScopedSequence`（旧版本上它们共用一个计数器。改了名的那个，要在第 1.3 节之后把 `internal_state_key(旧名, SequenceCounter(scope_json~))` 的每一行按新名字的键复制一份，否则从起始值重新起号，会与发过的号重复）；两条计算声明换算之后 id 相同，例如一条显式写 `X.name`，另一条在 `X.name` 上而没有写 id；`Properties` 里重复的列。
- 名字以 `__axiom_` 开头的字典。
- **点名机密列去存或去发**：发件箱的 `payload_fields`，计时器的 `payload_fields`、`due_at_property`、`fence_property`，外部过程的 `input_projection`、`attempt_fence_property`，报 `InvalidOutbox`、`InvalidScheduledTrigger`、`InvalidExternalProcess`。只看路径的第一段：JSON 列里面的键叫什么都可以。以前编译通过，列出来的机密项悄悄不见。改法：从名单里删去；收的一方需要机密的，发记录的 id，由它自己去取。
- **机密当幂等键**：交互或事件源的幂等键指向机密的载荷项、声明为实体的载荷项里的机密列，或整个带机密列的实体；没有声明的项与 `metadata` 里的项，与某个机密同名的也算。键原样存进库里，以前就这样存了明文。改法：换一个不是机密的键，例如调用方生成的请求号；是实体的，用它的 `id`；只传 id 的，声明 `is_ref=true`。
- **从事件行读没有存下的机密**：计算的触发条件、`target_id_path`、版本与围栏的路径、补丁的 `EventPath`、聚合的条件与取值列，发件箱与计时器的条件与 `payload_fields`，指向机密的载荷项（没有声明而与机密列同名的也算），或声明为实体、关系的载荷项里的机密列，沿关系走到的也算（`payload.card.owner.cards.pin`）；`EventPath` 与取值列取整个带机密列的实体也算。报 `InvalidComputation`、`InvalidOutbox` 或 `InvalidScheduledTrigger`，写出路径、哪个操作、原因与改法。机密的载荷项以前就不存，读到的是空，算出的值悄悄不对。触发器没有限定交互名的，对照每一个可能的交互与事件源：只有一部分操作里是机密的，用 `interaction_name` 限定；真要用机密算的，在动作里算好，写进机密列。
- **库里重名的表**：两个实体，或一个实体与一条关系的连接表 `rel_<关系名>`，在库里是同一个名字；与框架的表同名；以 `__axiom_` 或 `sqlite_` 开头。报 `ConflictingDeclaration` 或 `InvalidIdentifier`，写出两个声明与那张表。比较不分大小写，只看前 63 个字节，PostgreSQL 上也一样。没有自己的表的声明不占表名：过滤实体与过滤关系，并进合并表的输入，存成外键列的关系。`_InteractionEvent_` 照原样写的仍可以声明。以前它们共用一张表，行混在一起；要改名，并从旧表里把行挑出来。
- 索引、约束、序列与列的重名（例如属性 `fk_owner_id` 与关系 `owner` 的外键列）编译时看不全，由 `setup` 与迁移在第一条语句之前拒绝，报 `StorageError::Unsupported`。
- **把声明了 `ExternalBlobRef` 的列原样抄进没有声明的列**：`Lookup` 的投影，`Min`、`Max`、`LatestBy` 的取值列，状态机、计时器、外部过程的补丁里的 `HostField`、`EventPath` 与 `Scalar`。目标是字典的也一样。报 `InvalidComputation`、`InvalidScheduledTrigger` 或 `InvalidExternalProcess`，写出两边。抄过去的只是引用，以前读到的是一段描述。改法：目标也声明 `ExternalBlobRef`，或不抄内容，只存那一行的 `id`。抄的是事件载荷里的一项、几个交互里只有一部分声明了它的，在条件里用 `interaction_name` 写明不抄那几个，写成「等于」「不等于」「在（不在）其中」或再套上 `Not`、`And`、`Or` 都认得；错误里写着是哪个交互。
- **与大对象的两张新表重名**：`_ExternalBlob_`、`_ExternalBlobPlace_`，报 `ConflictingDeclaration`；与它的索引 `idx_ExternalBlob_due` 重名的，由 `setup` 与迁移拒绝。
- **`use_last_value` 用在不是一个值的目标上**：两列以上的 `Properties`、`Entity`、`Relation`（第 5.7 节）。
- **条件一个套一个超过 32 层，算式超过 100 层**：报 `NestedTooDeep(owner~, part~, limit~)`，写出是哪个声明的哪一处（第 7.7 节）。

- **声明里可能已经不是所写的那个数**：`let n : Json = 9007199254740993` 编译之后就是 `9007199254740992`，不留痕迹。绝对值超过 2^53-1 而没有原文的数，用作 `Int`、`Timestamp`、`Decimal`、文本列与自定义类型的列的默认值，或在条件里与它们比较，报错。schema 里能写数的地方都查：默认值（列、字典、`Lookup`），索引、约束与视图的条件，交互、策略、锁、outbox、计时器、外部过程、各种计算与状态机的条件，以及补丁里的数（以前写入时才报错）。条件的路径指向事件、载荷里面，看不出是哪种列的，也要原文。改用 `Json::number(9007199254740992.0, repr="9007199254740993")` 或 `@json.parse(text, preserve_number_repr=true)`。`Json` 列的默认值，里层的数也查。只有 `Float` 列不受影响：那里的数处处先读成浮点数；交给回调或编解码器的 `config`、`args` 原样给，不查。
- **同名的自定义类型声明两次，参数只差一个 2^53 以上的相邻整数的**：报 `ConflictingDeclaration(kind="CustomPropertyType")`（OOS-161）。以前当成相同，用先声明的那个，不报错。改法：把两处写成相同的，或改名。
- **自定义类型的列的默认值，既不是 64 位整数、浮点数也不能精确表示的**（`0.12345678901234567890`）：报错，写成字符串。以前先舍入。
- **`Int`、`Timestamp` 列的默认值，或让库里的行与这样的列比较的数，不是 64 位整数**（`1.5`、`9223372036854775808`）：报错。以前默认值 `1.5` 存成 `1`；条件在 PostgreSQL 上执行时才报错。`7.0`、`1e3` 是整数，照收。`Lookup` 给这样的列的缺省值也一样，以前截成整数。载荷的条件不经过库，小数照收。

删连接与级联删除不再动合并实体里别的输入的行。

### 7.1 写不成、或写了不生效的声明

以前编译通过，到建库、派发时才失败，或者一直不报错也不生效。现在编译就拒绝，错误写明是哪个声明、哪一项。

| 原来的写法 | 以前的后果 | 现在报 | 改成 |
|---|---|---|---|
| 关系的 `source` 或 `target` 是另一条关系，或关系的视图 | 存不了链接；外键指向关系的实体建不出行 | `ConflictingDeclaration(kind="Relation")` | 两端都用实体；要连到一条关系上的，把它改成实体，两端各连一条关系 |
| `RecordStateMachine` 的绑定目标里，没有它写的某一列：状态、`owned_properties`、`version_property` 或补丁里的列 | 转移报错；只缺 `version_property` 的不报错，版本一直是空，版本校验不起作用 | `InvalidComputation`，写明列与它的用处 | `target=Properties(record~, properties=ReadOnlyArray::from_array(spec.all_owned_properties()))` |
| 状态机写自己的 `fence_property` | 转移报错 | `InvalidComputation` | 围栏由另一个声明推进，见下一行；要每次转移加一的是 `version_property` |
| 触发器或状态机的 `fence_property` 是动作手写的普通列 | 漏写一处加一，过期的计时照样触发，过期的写照样通过 | 触发器报 `InvalidScheduledTrigger`，状态机报 `InvalidComputation` | 让声明拥有这一列：状态机的 `version_property`，状态机或触发器补丁里的 `FieldPatchExpr::IncrementInt`，或外部过程的 `attempt_fence_property`。声明可以写在同一条记录的另一个名字上：触发器在视图上、外部过程在基表上，算有属主；合并实体上的，要每个输入的这一列都有属主，错误写明缺的是哪个输入。删去动作里的加一；这一列从此不能手写，初始值用 `default_value` |
| 视图声明了基表没有的列，或与基表声明得不同的列 | 按它筛选报 `UnknownProperty`，在它上面的计算每次都失败；类型不同的按基表的存 | `ConflictingDeclaration(kind="Entity"` 或 `"Relation")` | 把列声明在基表上。只对视图里的行计算的，计算仍可以声明在视图上，列写成与基表相同。默认值按数的精确值比，差一个 2^53 以上的相邻整数也算不同（OOS-161） |
| `ScopedSequence` 在过滤实体、过滤关系，或输入里有过滤视图的合并记录上 | `setup` 失败 | `InvalidComputation` | 声明在基表上，编号的条件用 `match_exp` |
| 只给一个值的算子（`Count`、`Summation`、`WeightedSummation`、`Average`、`Every`、`Any`、`Min`、`Max`、`LatestBy`）的目标是整个实体或关系 | 照常建库、派发，什么都不写 | `InvalidComputation` | 目标写成一列或一个字典 |
| `RealTime` 的目标是整个实体或关系；`RealDictionary` 的目标不是它自己 `dictionary_name` 的那个字典；`Custom` 同时有 `data_deps` 与 `event_deps` | `setup` 失败 | `InvalidComputation` | 目标写成一列或那个字典；`Custom` 只留一种依赖，或拆成两条 |
| 字典的 `default_value`，而它的计算不是 `Min`、`Max`、`LatestBy` | 没有人读它：计算总会给出值 | `ConflictingDeclaration(kind="RealDictionary")` | 去掉它 |
| 字典的 `default_value` 不是这个类型的值：类型不同，`Decimal` 的位数放不下或带指数（`1e3`），`collection` 的不是数组，`null`，`NowMs`，`Bytes` 的任何字面量 | 编译通过，没有人读；`Min`、`Max`、`LatestBy` 没有行时照原样给出 | 同上 | 写成这个类型的值；`null` 去掉；随时间变的由动作写；`String`、`Id` 的写成字符串，例如 `"7"` |
| 交互的 `event_entity_name` 指向装不下事件的实体：缺 `interaction_name`、`user_id`、`payload_json`、`created_at` 之一，类型不合，`user_id` 不能为空而这个交互是触发器的 `target_interaction`，另有必填而无默认值的列，是视图或合并实体，或行、列由计算写。只查事件会留下一行的：`Ephemeral` 不查；`TelemetryStream` 与不是 `TransactionalAudit` 的 `Get`，没有别的声明用到这个事件的也不查 | 派发时失败；类型不合的，SQLite 上不报错，存成别的值 | `InvalidInteraction` | 四列依次声明为字符串、字符串、字符串或 JSON、整数或时间戳；事件用自己的实体。`user_id` 可以声明为非空，没有用户的派发就报非空的错误，什么都不写；触发器的派发永远没有用户，它的目标要让 `user_id` 可空，或另用一个事件实体 |
| `EventSource` 的事件实体是视图、合并实体，或行由计算产出；它有的事件列类型不合，或由别的声明写；`user_id` 不能为空而它是触发器的 `target_event_source`。同样只查事件会留下一行的 | 同上 | `InvalidEventSource` | 同上；事件源的实体可以没有这些列 |
| 同一宿主上两个 `ExternalProcessSpec` 的 `state_property` 与 `trigger_state` 都相同，而其中一个的 `on_started` 或 `on_completed` 把这一列改成别的值，从声明上看得出有的行会让两个都开始 | 先办的一改状态，另一个就算了结，处理函数不会被调用，结果也写不进来，报告只写 `AlreadySettled`（第 6.2 节） | `InvalidExternalProcess`：`process` 是办不成的那个，`detail` 写明另一个、是它的哪个结果、改成什么 | 见下面「同一状态触发的几个外部过程」 |
| `default_value=Some(DefaultValueSpec::NamedGenerator(名字))` | 只有迁移补旧行时用；新建的行悄悄存空 | 编译不过：这个变体已删 | `Property::string("code").backfilled_by(名字)`，函数照旧登记在 `MigrationHandlers.default_generators`。新建的行要有值的，另给 `default_value`，或由动作写 |

**没有计算的字典，`default_value` 现在生效。** 以前没有人读它，没有写过的字典读到空。现在：

- 条件、策略、动作、计算（`DictionaryDep` 与 `ComputationContext`）、回调、审计、业务事务、`Controller` 与只读副本，读到的都是缺省值。读的一方自己补缺省的，可以去掉；用「读到空」判断有没有写过的，要改，例如去掉缺省值。
- 写从缺省值算起，见第 3.1 节。写过 `Null` 的读到 `Null`，不是缺省值。
- 缺省值不存进库。改了它，没有写过的字典随之改变，写过的不变，哪怕当初写的就是旧的缺省值。迁移时，读它的计算会重算，见第 8 节。
- 写过的值没有办法删掉，所以写过的字典回不到缺省值；要用新的缺省值，由动作写成它。
- 从有计算改成没有计算的字典，留着最后算出的值，读不到缺省值。
- **改了缺省值要跑迁移。** 只跑 `setup()`、不迁移时，不报错：没有写过的字典立刻读到新的缺省值，由它算出的值还是按旧的算的，两种值并存。
- **升级本身不重算。** 声明没有变，迁移就看不出差别，原来按空算出的值还在库里，见第 1.6 节。

**同一状态触发的几个外部过程。** 三种改法，任选一种，处理函数都会被调用（`src/two_processes_of_one_state_test.mbt`，两种库）：

- **各用各的状态属性**：例如 `bill_state` 与 `notice_state`，动作在同一次写里把两个都置成开始的状态。
- **串成先后**：后一个的 `trigger_state` 写成前一个办成之后的状态。
- **用 `trigger_match` 分开**：两个的条件不能同时成立，例如一个写 `kind` 等于 `a`，另一个写等于 `b`。条件可以经关系，例如 `owner.kind`。

只有从声明上看得出两个会一同开始的才拒绝，也就是在宿主自己的列上找得到一组值，让两个的条件都成立。看不出的编译通过：经关系的条件（哪怕只有一个过程带着它，或两个写得一样）、文字比大小、两列相比，`Decimal` 以外的列与绝对值超过 2^53 的数相比（即使两个条件写得一样），以及条件用到的列由声明写（计算、外部过程、触发器），或宿主上有 `CheckConstraint` 管着（两种都不含状态那一列）。所以**一个过程等别的过程的结果、最后由它结束这个状态的，编译通过**：例如 `publish` 的 `trigger_match` 是另外两个的结果列都不为空，办成时才改状态，三个都办得成，与声明的先后无关。**这样通过的，若真有一行让两个条件同时成立，先办的一个改了状态，后办的一个就不会被调用**，它的结果列留空，发件箱里那一条照样算办完，不报错，只有那一轮的 `external_process_outcomes` 里有一条 `AlreadySettled`（OOS-153）；条件能不能同时成立，要自己核对。

只在 `on_failed`、`on_expired`、`on_cancelled` 里改状态的，编译通过：都办成时两个都会被调用；先办的一个失败、过期或取消，后办的一个就不会被调用。

两个都不改这个状态的，互不影响，照旧编译通过。一个不改、另一个在 `on_completed` 改的，仍拒绝，声明的先后不论：不改的那个先办才办得成，靠的是次序。`trigger_interaction_names` 不同不算分开：进入这个状态就触发，不看是哪个交互。宿主写成视图或合并实体、实际是同一批行的，也查。改成什么要看处理函数的回答才知道的（例如 `OutcomePath`），编译看不出，照旧通过，运行时仍会作废另一个。

**已有的库里把一列交给声明。** 围栏列照上表交给外部过程或触发器之后，迁移会去掉它的 `NOT NULL`，与新建的库相同；以前不去掉，之后每次建行都失败（OOS-99）。列原来声明为非空的，这次迁移报「与上一版不兼容」，要先停下上一版的副本再迁；原来就可空的仍兼容。旧行里的值不动。

反过来，把声明写的列交还给动作、又声明为非空的，迁移会加回 `NOT NULL`（以前漏掉）。旧行里还有空值时，迁移在动手之前拒绝，报 `RowsAgainstSchema`（第 8 节），写明哪一列、有几行、是哪些行，数据与列都不变。按下面的次序做（两库试过，`src/migration/not_null_again_wbtest.mbt`）：

1. 把这一列声明为可空，迁移一次。
2. 由动作把空值填上。
3. 改回非空，再迁移一次。

两个方向的迁移都整个在一个事务里做（第 8 节），停在半路的，列与数据都还是原样。

`backfilled_by` 只管加这一列的那次迁移里已有的行，先于 `default_value`。它存在 `Property` 与迁移清单的 `PropertyManifest` 新增的字段 `backfill_generator` 里；直接写这两个结构体的字面量的，要补上 `backfill_generator: None`，用 `Property::string(…)` 等函数或 `{ ..property, … }` 的不用改。由别的声明写的列、`identity` 的列用它，编译拒绝。迁移的清单里它单独一项 `backfill_generator`，待执行的补值里写作 `{"tag":"BackfillGenerator","name":名字}`。用过 `NamedGenerator` 的库，旧清单里那一列的默认值带 `NamedGenerator`，换成新写法之后第一次迁移会列出这一列的改动，不动数据。**这样的库若有一次没有做完的迁移，先用旧版本把它做完，再升级**：新版本里没有 `NamedGenerator`，目标模型不同，直接续跑会报 `MigrationRunConflict`。

### 7.2 声明的类型是只读的

行为与存进库里的格式都不变，写法要改；没有改的编译不过。

| 原来 | 现在 |
|---|---|
| `MatchOp::Eq(json)`、`Ne`、`Gt`、`Gte`、`Lt`、`Lte`、`In([json, …])`、`NotIn([…])` | `MatchOp::eq(json)`、`ne`、`gt`、`gte`、`lt`、`lte`、`in_([json, …])`、`not_in([…])` |
| `DefaultValueSpec::Literal(json)`、`FieldPatchExpr::Literal(json)` | `DefaultValueSpec::literal(json)`、`FieldPatchExpr::literal(json)` |
| 直接写 `HierarchyMatch(root_id=json, …)`，或在结构体字面量里给 `config`、`default_value`、`args`、`modifier` 一个 `Json` | 用构造函数，或 `JsonLiteral::new(json)` |
| 从声明里取出 JSON 再用：`match op { Eq(json) => … }` | `match op { Eq(literal) => … literal.to_json() … }`；只问是不是空值用 `is_null()` |
| 把数组变量直接放进枚举或结构体：`Properties(record~, properties=columns)`、`{ ..entity, properties }` | `properties=ReadOnlyArray::from_array(columns)`（`[..columns]` 得到的是普通数组，编译不过）。数组字面量与各个 `::new` 的参数照旧 |
| 改声明里的列表：`schema.entities.push(…)`、`entity.properties[0] = …`、`d.watched_properties[k] = …` | 编译之前改自己的数组，再用它声明 |
| `x.properties.copy()`、把声明里的列表当 `Array` 传 | `[..x.properties]`，得到自己的一份 |
| `Schema::resolved_bindings`、`outboxes`、`scheduled_triggers`、`external_processes` 交回 `Array` | 交回 `ReadOnlyArray` |
| `ComputationTarget::owned_copy()` | 删去这个调用：目标是只读的值 |
| 用 `+` 把声明里的列表与数组相接：`entity.properties + more` | `[..entity.properties, ..more]` |
| 声明里的列表与 `Array` 用 `==` 比较：`index.columns == names` | `[..index.columns] == names`。与数组字面量比较照旧 |
| `let names : Array[String] = entity.properties.map(…)` | `.map` 交回的是 `ReadOnlyArray`；要 `Array` 就写 `[..entity.properties.map(…)]` |
| 把构造函数当 `(Array[T]) -> X` 的函数值传 | 它的数组参数现在是 `ArrayView[T]`，包一层：`xs => MatchOp::in_(xs)`。直接调用、传入数组照旧 |

还有一处编译得过、行为可能不同：`AsyncComputationDef.watched_properties` 是按键排序的 `SortedMap`，遍历它的次序是键的次序，不再是写入的次序。键的次序不是字母序：短的在前，一样长才逐个比较字符，例如 `b` 在 `aa` 之前。

**为什么 `Eq(json)`、`Literal(json)` 这样的写法不能留着。** 枚举的构造不经过任何代码，写 `Eq(json)` 存下的就是应用手里的那个值，而 `Json` 的数组与对象能原地改；要取副本，就必须经过一个函数。MoonBit 的函数名用小写开头，不能与变体 `Eq` 同名，所以是 `eq`；`in` 是保留字，所以是 `in_`。变体还在，名字也没有变，匹配时照旧写 `Eq(literal)`，只是载荷成了 `JsonLiteral`。让两种写法并存做不到：`Eq` 的载荷只要还能是 `Json`，留着它的人就还能改。

### 7.3 `Get` 交互：读到什么，什么会被拒绝

到 `0e28eaad` 为止的版本，`data` 是关系或关系的视图时，策略与调用方的查询都不生效，**交回全部连接**。现在与实体同一套规则，只交回策略允许的；原来依赖全部连接的页面会变少行、变少列。升级之后核对每一个读关系的 `Get`。

没有写策略的 `Get` 也有三处变化：

- 调用方给的条件、列、排序、行数现在生效，以前写了也没有用。
- 合并实体的两个输入共用一列，而它在其中一个输入上是这条关系的外键：以前别的输入的行也当作连接交回，现在这样的声明编译不过（第 7.6 节）。
- 没有给排序时，连接按 id 的字节次序排，与实体相同。以前在 PostgreSQL 上按库的排序规则。

**关系上能写什么。** 条件与排序的路径是关系自己的列、`source_id`、`target_id`，或两端记录的 `source.…`、`target.…`，可以多跳。自对称的关系按存下的方向分 `source` 与 `target`。以外键存储的关系没有自己的 id，审计记的是 `<源 id>-><目标 id>`，以前是空的。下面几样关系上做不到，报 `InvalidQuery`：`Exists`、`NotExists`、关系自己的列上的层级条件、`Tree` 的 `relations`、`include_distance_as`、`iterative_scan`。例外：策略限了列时，`Tree` 的 `relations` 因为不在放行的列里而去掉，不报错。

**调用方不能按机密列筛选、排序**，实体与关系相同，隔着关系、写在 `Exists` 或子树里也相同。报 `AdmissionDenied`，`condition` 是 `FieldSensitivity::Secret`。要用机密列来限定行的，写进声明的 `DataPolicy.match_exp`。

**限制谁看得到哪一行，必须写在 `match_exp` 里。** 策略的 `limit`、`offset`、`orderBy` 不是权限，这一点没有变：行数取策略与调用方里较小的，但调用方给的 `offset`、`orderBy` 盖过策略的，换着给就能读遍 `match_exp` 放行的每一行。策略也只管 `data` 的行：调用方用 `Tree` 经关系走到的行不受它约束，绕一圈回到同一种记录也一样（OOS-102）。

**`attribute_query` 只管交回哪些列，不防推断。** 没有放行的普通列，调用方仍能用来筛选、排序（OOS-88）。不想被推断的列标 `Secret`。

**没有一次读能执行的策略，`Schema::compile` 拒绝**，报 `InvalidInteraction`，写明是哪个交互、`DataPolicy` 的哪一项。以前这些都编译通过，读的时候悄悄不生效或报错：

| 哪一项 | 现在合法的写法 | 常见的错 |
|---|---|---|
| `modifier` | 一个对象，只有 `limit`、`offset`（不小于 0 的整数）与 `orderBy` 或 `order_by`（二者取一）。每个排序写 `[列, 方向]`，或 `{property, direction, nulls}`，方向是 `asc` 或 `desc` | `"limit": "1"`；方向写错；多出别的键；按对多关系那一头的列排序 |
| `attribute_query` | 空的、`"*"`、`<自己或自己的基>.*` 都是不限列，与以前相同；否则逐个写列名 | `Doc` 的策略写 `Person.*`，以前等于不限列；写了没有的列 |
| `match_exp` | 列、经关系的路径，上面说的关系的限制同样适用 | 与视图的条件相同，见第 7.4 节的表 |

### 7.4 视图的条件：存储执行不了的，编译不过

过滤实体与过滤关系的定义，和策略的 `match_exp` 用同一处检查。没有一行能拿来问的条件，`Schema::compile` 现在拒绝，报 `ConflictingDeclaration`，`kind` 是 `FilteredEntity` 或 `FilteredRelation`，写明视图的名字与原因；写在策略里的报 `InvalidInteraction`。路径的第一段就不认得时，与以前一样报 `UnknownReference`；过滤关系的条件里 `source_id`、`target_id` 也还是这样，改写 `source.id`、`target.id`（策略里两种都可以）。以前编译通过，之后读这个视图必定报错，多数情形下它的基记录也一行都写不进：

| 条件 | 拒绝的写法 |
|---|---|
| 任何条件 | 路径中途没有这条关系；最后一段不是列；以外键存储的关系（没有自己的属性、也不是多对多）上写它自己的 `id` |
| `FieldRef` | 任一边是自定义类型的列；任一边经过对多的关系 |
| `Gt`、`Gte`、`Lt`、`Lte` | 与 null 比较 |
| `In`、`NotIn` | 用在自定义类型的列上 |
| 与十进制列比较 | 值不是十进制数，或超出这一列的精度与小数位 |
| `Exists`、`NotExists` | `join_pairs` 的任一边是自定义类型的列，或经过对多的关系 |
| `HierarchyMatch` | `parent_key` 不是列、是自定义类型的列、是指向别的记录的关系，或者是一条关系的视图 |

有两种写法以前能执行，现在也拒绝，因为结果本来不对：

- 过滤关系的 `FieldRef` 比较自定义类型的列。以前比的是存储的原样，不经这个类型的编解码器；过滤实体一直不支持。改法：把要比较的值另存成一个普通的列。
- 过滤实体的 `parent_key` 写关系的视图，或写指向别的记录的关系。前者走的是全部上级，不看视图的条件；后者拿别的记录的 id 当上级。改法：写指向自己的那条基关系。

这三处的条件，编译仍然看不到的只有一种：自定义类型的列与一个值比较，而登记的编解码器没有给出这个运算。它在写入或读取时报 `InvalidQuery`。

**SQLite 上，过滤关系的 `FieldRef` 比较小数位不同的两个十进制列，结果由错变对。** 以前 `Decimal(10, 2)` 的 1.50 与 `Decimal(10, 4)` 的 1.5000 不相等，2.00 小于 1.5000。过滤实体与 PostgreSQL 一直是对的。已有的库上，这种视图的成员会变，以它为来源的计算要重算（第 1.6 节）。

**过滤关系的层级条件现在生效。** 定义里写 `HierarchyMatch` 的过滤关系，以前等于没有过滤，视图里是全部连接。`parent_key` 要写成 `source.<列>` 或 `target.<列>`，即两端记录里存上级 id 的那一列；别的写法编译不过，报 `ConflictingDeclaration`；写了关系没有的列，与以前一样报 `UnknownReference`。已有的库上，这种视图的成员会变少，以它为来源的计算要重算（第 1.6 节）。祖先移动时，后代离开视图没有变更事件，实体的视图也一样；依赖这种视图的计算现在编译不过，见第 7.6 节。

### 7.5 别处的条件：在声明的地方问不了的，也编译不过

`Schema::compile` 对下面这些位置也检查条件。以前编译通过，之后 `setup` 报错，或者有关的记录每次写入、结算、派发都报错，或者条件悄悄恒不成立。报的错写明是哪一个声明。第 7.4 节表里的写法，除下面注明的以外，这些位置都拒绝：

| 位置 | 与第 7.4 节的表不同的地方 | 报错 |
|---|---|---|
| `KeyedProjection` 的来源，`RecordDep`，`ScopedSequence` 与 `ScopedSequenceInitializer` | 路径可以走进 JSON 列（`meta.tag`），也可以与 null 比大小（没有一行符合） | `InvalidComputation` |
| `Count`、`Summation`、`WeightedSummation`、`Average`、`Min`、`Max`、`LatestBy`、`Any`、`Every` | 同上 | `InvalidComputation` |
| `ScheduledTriggerSpec` 的条件，`ExternalProcessSpec` 的 `trigger_match`、`settle_host_match` | 没有不同；路径不能走进 JSON 列 | `InvalidScheduledTrigger`、`InvalidExternalProcess` |
| `OutboxSpec`、`RecordMutationSideEffect` | 只查第 7.6 节的，别的不查 | `InvalidOutbox`、`ConflictingDeclaration` |
| `MatchLock`、`HierarchyLock`，写在交互上或条件里 | 还不能用 `Contains`、`StartsWith`、`EndsWith` | `InvalidInteraction` |
| `IndexSpec`、`UniqueConstraint` 的 `where_clause` | 只能用这一行自己的列，不能经过关系，也不能走进 JSON 列；自定义类型的列可以用 `In`，也可以与列比较 | `InvalidIndex`、`InvalidConstraint` |

**计算与序列的条件，有时不交给数据库，在内存里求值。** 这时自己的列什么都能问，自定义类型的 `In` 也行；但一边在别的记录上的 `FieldRef`（例如 `title` 与 `author.team` 比较）恒不成立，计数是 0，也不报错。现在编译不过。是下面这几种情形：

- 条件里有一条路径走进 JSON 列，或有一处与 null 比大小；
- 来源是关系。两端自己的列可以比（`source.title` 与 `target.title`），再走一步的不行；
- 聚合按关系找它的行（`property_name` 或 `RelationPath`），而连接有自己的表（多对多，或关系有自己的属性），或者那条关系是过滤关系、合并关系的输入；
- `Min`、`Max`、`LatestBy` 按关系找它的行，而外键在宿主这一侧。

改法：把要比较的值另存成这一行的列，或者把条件写成过滤实体，以它为来源。

**聚合的字段不能是别的记录的列。** `Summation`、`WeightedSummation`、`Average` 的 `value_field`、`weight_field`，`Min`、`Max`、`LatestBy` 的 `value_field`、`order_field`、`tie_breaker_field`，以及带回调的聚合的 `attribute_query`，写 `owner.points` 这样经过关系的路径，现在编译不过，报 `InvalidComputation`，写明是哪一个字段。以前编译通过，却读不到值：和与平均一直是 0，最大、最小一直是 null，回调看不到这个值。只要那条记录的 id 的，不用另写属性：写 `owner`，不写 `owner.id`，外键就在这一行上（对多的关系、外键在另一头的一对一没有这种写法）。`attribute_query` 里写了 `owner.id` 的，以前会顺带把 `owner` 读出来，回调读得到；现在改写成 `owner`，回调不用改。要别的列的改法：在来源上写一个派生属性，再聚合它。例如给 `Doc` 加 `owner_points`，由 `Max` 经 `owner` 从 `User.points` 算出，`value_field` 写 `owner_points`；用户的分数改了、换了用户、删了文档，和都跟着变，写法见 `src/value_of_another_record_test.mbt`。迁移后要重算（第 1.6 节）。仍然可以写的：这一行自己的列，走进 JSON 列的路径（`meta.score`；列名恰好是 `source`、`target` 的也行），来源是关系时连接两端自己的列（`source.size`）。但编译放过不等于读得到：来源是以外键存储的关系、又写了 `property_name` 的，`source.size` 仍一直是 0 或 null；求和与平均写了来源没有的属性也不报错，一直是 0；写成 `record.size` 的，那一列改了不跟着变。这几种没有改，用到的改成来源自己的属性名。

**聚合的条件里写 `Exists` 或 `HierarchyMatch`，以前只有宿主在来源之后才建时，第一次算的数是对的**，此后来源的每次改动都当作不符合。用到的，值多半已经错了，改过之后要重算（第 1.6 节）。改法见第 7.6 节：写成过滤实体、再以它为来源，也编译不过。

还有几种写法以前不报错，现在也拒绝，因为问的不是写的那件事：

- 路径走进一列，而那一列不是 JSON，例如 `title.a`：当作没有值。
- 条件里写对多的关系的名字，例如 `readers`：在内存里求值时当作没有值，`IsNull` 总成立。
- `ExternalProcessSpec` 与 `ScheduledTriggerSpec` 的条件与 null 比大小：以前比这一行自己的列时没有一行符合，比别的记录的列时报错；在 `ExternalProcessSpec` 里外面再加 `Not` 时却成立，与计算里相反。
- `ExternalProcessSpec` 的条件拿十进制列与不是十进制数的值比较：从来不成立。
- `HierarchyLock`、`HierarchyMatch` 的 `parent_key` 写指向别的记录的关系：拿别的记录的 id 当上级。

状态机的 `trigger_match`、`host_match`、`initial_state_rules` 与 `OutboxSpec` 的条件求值的办法没有变：在内存里对事件求值，路径不通的当作没有值。

编译仍然看不到的：`IndexSpec`、`UniqueConstraint` 的 `where_clause` 用 `Contains`、`StartsWith`、`EndsWith`，在 SQLite 上 `setup` 报错；自定义类型的列与一个值比较，而编解码器没有给出这个运算。

### 7.6 三类声明不再能编译：怎样找出来，怎样改

用新版本编译一次 schema 就能找出来，不用连库：每次报一个，写明两个声明或那个视图，改好再编译，直到通过。经 `Controller::register_record_mutation_side_effect` 登记的副作用不在 schema 里，启动时才报。

**一、靠事件更新的东西，不能依赖由别的行决定的条件。** 条件里有 `HierarchyMatch`、`Exists`、`NotExists` 时，别的行一改，这一行就进出视图，而它自己没有事件。计算、发件箱、副作用、外部过程、计时器因此会悄悄留着旧值。报错里有 `depends on other rows`，写明是哪个视图的哪一段条件。

| 受影响的 | 不受影响的 |
|---|---|
| 来源、依赖或条件用到这种视图的计算、`ScheduledTriggerSpec`、`ExternalProcessSpec`、`OutboxSpec`、`RecordMutationSideEffect`；隔着别的视图、合并的输入、关系的端点或路径用到的也算 | 只读这种视图的：`Get`、策略、锁、代码里的查询 |
| 把 `Exists`、层级直接写在自己条件里的计算、外部过程、发件箱 | 直接写在 `ScheduledTriggerSpec` 自己的条件里（相关记录每变一次，会重查全部宿主，宿主行多的不要这样用）；`ScopedSequenceInitializer` |

- `Exists`、`NotExists` 的改法：把答案算成这一行的一列，再按这一列筛选。例如用户有没有有效的授权，给 `User` 加一列 `grant_level`，由 `Max` 从 `Grant` 按键相等算出，视图的条件写 `grant_level` 不是 null。两边有关系的，用经关系的 `Count`。授权建立、改走、改回、删除，这一列与视图都跟着变，写法见 `src/answer_of_other_rows_test.mbt`。
- 层级**没有**等价的计算：一行的答案要用上一行的同一列，计算会依赖自己，报 `CyclicDependency`。把根的 id 或路径存成一列，由移动行的交互连同它的后代一起写。
- `Controller::register_record_mutation_side_effect` 现在会报错（`RuntimeError::Unsupported`），调用的地方要接住或往上传。

**二、同一张表里，关系的端点名不能再是别的东西。** 合并实体的各个输入，实体与它的视图，行在同一张表里。关系的端点名若又是另一条关系的端点、或一个属性，就编译不过，报 `ConflictingDeclaration`，里面有 `their rows are in one table`。合并关系、过滤关系也一样，包括与自己的输入或基同名。两个输入各有同名的属性仍然可以。

- 意思是同一条关系的（卡片与笔记都有 `owner`）：只声明一次，写在合并实体上。视图与输入都认得它：`Card` 的条件里可以写 `owner.name`，计算的宿主可以是 `Card`，也可以只数一个人的卡片。只属于一个输入的行，建连接时仍用那一行的 id。
- 意思不同的：改一个名字。
- 已有的库：把关系从一个输入搬到合并实体上，关系的名字不变，迁移后原有的连接都在，试过。把两条关系并成一条，没有试，先在一份副本上迁移，核对连接的条数。端点或关系改名的，见下一条。

**三、关系的端点不能叫 `link`。** 声明在哪个实体、视图或合并实体上都一样，过滤关系、合并关系也一样。编译报 `InvalidIdentifier`，写明是哪条关系的 `source_property` 还是 `target_property`。沿关系走到一条记录时，`link` 指的是这条关系自己和它的列；端点也叫这个名字，载荷里连接的机密列就可能原样存进事件行。实体的普通属性叫 `link` 不受影响。

改法是给这一端换个名字，条件、路径、计算、调用方载荷里用到它的地方一起改。**关系没有写 `name` 的，同时把旧名字写上**：默认名是 `<source>_<source_property>_<target_property>_<target>`，端点换了名字，关系也就换了名字。

端点改名，不论是不是因为 `link`，库里可能也要改。下面以 `Doc.link` 改成 `Doc.owner`、另一端是 `Person.docs` 为例：

| 关系 | 库里要改的 |
|---|---|
| 多对多、有自己的属性的：连接在自己的表 `rel_<关系名>` 里 | 关系的名字不变就不用改。名字变了的：`ALTER TABLE "rel_Doc_link_docs_Person" RENAME TO "rel_<新的关系名>"` |
| 合并关系与它的输入：连接在合并关系的表里，每一行记着它是哪个输入的，记的是那条关系的名字 | 不用改，但**原来没写 `name` 的，必须写上旧名字**。没有写的，迁移与 `setup()` 都拒绝（见下） |
| 其余的：连接是一列外键，多对一、一对一的在 source 的表里，用 `source_property` 作列名；一对多的在 target 的表里，用 `target_property` | 改的是作列名的这一端：`ALTER TABLE "Doc" RENAME COLUMN "fk_link_id" TO "fk_owner_id"`。改的是另一端：不用改。关系声明在视图、或合并实体的输入上的，列在它们共用的那张表里 |

- **不用 `MigrationEngine` 的**，忘了改库时，`setup()` 报 `RuntimeError::UnclaimedRows`，写明连接在哪张表或哪一列、有几条，什么也不动。先改库，再启动。
- **用 `MigrationEngine` 的**，库里的清单是改名之前的，可以不动手改库：差异里逐条关系列出 `UnclaimedLinks`，裁定写 `RenameTo(to=新的关系名)`（关系的名字没有变的，写原来的名字），连接连同它的属性由迁移带过去。没有裁定就拒绝，什么也不动。怎样裁定见第 8 节。自己改了库的，要按第 1.5 节补基线，再迁移或启动；没有补基线的，迁移拒绝。只有库里不用改、关系的名字也没有变的，直接迁移，不问。
- 这几句放在第 1.1 节第 6 步之前执行。索引与约束留着旧名字，不影响结果；第 1.5 节的 `setup(db)` 会按新名字再建一份外键的索引。
- 名字超过 63 个字节的，库里是截短并带摘要的名字，以旧库里实际的为准。

五种关系（多对一、一对一、一对多、多对多、有属性的）× 名字写不写 × 改哪一端，按上面做了之后连接都在，也照样能写；合并关系只试了一个多对多的输入。见 `src/migration/relation_end_renamed_wbtest.mbt`。声明在视图或合并实体的输入上的关系，以及作计算来源的关系，在 SQLite 上照上面改库也都对，没有留成测试。过滤关系，以及是计算的宿主或产物的，没有试。

还有两处经引用的路径（OOS-123，没有修），编译通过，但路径那一头改了并不会重新判断，要自己避开：

- `OutboxSpec` 的 `match_exp` 对事件求值，事件里没有别的记录的列，当作没有值。写 `owner.active` 等于真的，**一次都不会发**；外面加 `Not` 的，不管那一头是什么，每次都发。改法：以过滤实体为 `source_record`，把条件写在视图里。这时：
  - 行进入视图，发 `create`，载荷是进入时的行；在视图里改这一行，发 `update`。进入与离开，不论写的是这一行还是 `owner` 那一行，都发。
  - 行离开视图，发 `delete`，载荷是**离开之前**的行。`mutation_types` 默认只有 `Create`，要知道离开，得写上 `Delete` 或 `Any`。
  - `RecordMutationSideEffect` 以视图为 `record_name` 时相同：离开收到 `Delete`，`old_record` 是离开之前的行，`record` 是 `None`。所以收到 `delete` 不等于这一行被删了。

  以上由 `src/told_of_a_view_test.mbt` 核对，两库都跑。
- `ExternalProcessSpec` 的 `trigger_match` 只在宿主自己写入时判断，`owner` 后来改了不会启动过程。

计算、过滤实体与计时器里的引用路径没有这个问题，那一头改了会跟着变。

### 7.7 条件可以多长，可以套多深

**一张名单多长都行。** 用同一个 `And` 或同一个 `Or` 连着的算一层，不论怎样连。以前在 `js` 上一百多项就使进程退出，几百项的声明还会让 `setup` 与迁移报 `InstallFailed(phase="manifest")`；为此拆短的可以改回来。同一列的许多个相等，仍以 `In`（声明里是 `MatchOp::in_`）为好：长的 `Or` 要数据库逐项判断，SQLite 上几千项的一条语句要几秒。

**套着的有上限。** `Not`、`Exists`、关系、`And` 里的 `Or`、`Or` 里的 `And`，各算一层：

| 什么 | 上限 | 超过时 |
|---|---|---|
| 声明里的条件 | 32 层 | `SchemaError::NestedTooDeep`，编译不过 |
| 声明里的算式：检查约束、字段补丁；`If` 的 `else` 里再写 `If`，每个算一层 | 100 层 | 同上 |
| 调用方随 `Get` 送来的条件 | 32 层 | `InvalidPayload` |
| `HAVING`；一次查询里关系套关系 | 32 层 | `StorageError::InvalidQuery` |
| 自己用 `find_records` 这类方法问的条件，连同它经过的各层视图的条件 | 64 层；其中从一个记录走到另一个记录的 16 次 | `StorageError::InvalidQuery` |

**一条语句的参数个数**由数据库定：SQLite 是 32766 个（Node 自带的）或 500000 个（macOS 系统的），PostgreSQL 是 65535 个。超过报 `DriverError::QueryFailed`；PostgreSQL 的 `sqlstate` 是 `54023`，语句不再发出，以前会把个数写错再发。

**清单的写法变了。** 超过 4 层的名单，在 `_MigrationManifest_` 里平铺着存。旧的清单照样读，哈希不变，不用迁移；下一次写清单时换成新的写法。换过之后，**旧版本读不懂有长名单的清单**，要退回旧版本的，先留一份 `_MigrationManifest_`。索引与约束的条件，数据库里已有的不会重建。

逐项匹配错误的代码要加 `SchemaError::NestedTooDeep(owner~, part~, limit~)`。

**新的公开接口，多数应用用不着。** 自己写代码逐项走条件的才用：

- `terms`、`fold_terms`（`BoolExp`、`Conditions`、`ScalarExpr`、`MatchExp`）：前者把连着的同一种 `And` 或 `Or` 给成一张名单，后者照原来的形状合起来。用它们代替自己往两边递归，名单再长也不会用尽栈。
- `leveled`（`BoolExp`、`ScalarExpr`、`MatchExp`）：把很长的名单对半拼，意思不变。自己把条件编译成 SQL 的才用；交给内核的不必先调用。
- `MatchExp::is_nested_too_deep`：是否超过 32 层，与内核对 `Get` 送来的条件所做的检查相同。把调用方送来的条件直接交给 `find_records` 这类方法的，可以先用它挡一下。
- `@core.MAX_NESTED_CONDITIONS`（32）、`@core.MAX_NESTED_EXPRESSIONS`（100）：上表里的两个数，自己生成声明、要事先核对的才用。

## 8. 迁移

- 重算的结果或状态映射里有别的声明的列时，迁移失败；以前照写。
- 目标里有 `_isDeleted_` 的一组属性或 `RecordStateMachine`，重算时会删行，并列进待批准的删除；以前只标记、行还在的，下一次重算时会列出来。要删行的那次输出里，别的列给了类别不对的值（例如文字列给了字节串）的，现在报 `InvalidRecord`，整次迁移退回；以前照样删行，不看别的列。
- 计算的 id 换到另一个目标，从空状态开始，应用用 `Application(name~)` 存的也清掉。删去一个计算，它名下的状态与计时器在那次迁移里一起清掉，以后同名的再声明就从空状态开始。旧版本上没有声明、现在才补上的计算，名下有状态的要裁定留还是清（第 1.5 节）；逐项匹配 `MigrationDecisionRequirement` 与 `MigrationDecision` 的代码要加 `UnclaimedComputationState`。目标没有换的重算，**不清**应用自己的状态、状态机的状态与序列的计数器；要清的自己处理。
- 没有计算的字典，`default_value` 改了、新加或去掉，或带着缺省值改了类型，读它的计算都重算，再往下依赖的也是；以前报出字典有变化，计算不动。字典写没写过不看，写过的重算出来与原来相同。迁移重算不了的（异步的，由事件驱动的，`KeyedProjection`，目标是实体或关系的 `Custom`），与它依赖的别的东西变了时一样：没有相应的处理器，迁移报错，库不变。
- 由 `Min`、`Max`、`LatestBy` 算的字典，`default_value` 改了、新加或去掉，这个计算与依赖它的都重算；以前报出字典有变化，没有行可算的字典留着旧的缺省值。
- **迁移前后的声明按数的精确值比。** `1`、`1.0`、`1e0` 仍是同一个数，对象的键不分先后。以前按浮点数比，超过 2^53 的数改成相邻的一个，例如 `9007199254740992` 改成 `9007199254740993`，差异里没有，也不重算。列与字典的缺省值、视图的条件、二级索引的条件与自定义类型的参数都是这样。
- 由数据产出行的 `Transform` 换了 id，旧行的删除要批准。由事件驱动的计算、`Custom`、`KeyedProjection` 或异步计算换成这种 `Transform`，要分两次迁移：先去掉前一个，再加新的。
- 计算接管合并实体的一个输入时，待批准的行只列这个输入的，比以前短；以前的批准要重做。
- 换了计算 id 或换了计算的列，前一个计算没有应用的异步任务会作废。
- 重算交回的值与行上的全都相同时，不再有更新事件。
- 目标是几列的异步计算，重算时逐行问 `async_completion` 处理器；以前只问一次，交回的值也不写。目标是实体或关系的，处理器自己写行，交回 `None`；交回值的，迁移报 `InvalidApprovedDiff`，以前丢掉不说。
- 由数据产出行的 `Transform`，重算时所有来源的行一起对齐：回调给的 id 在原有的行里有，就留下那一行，不管它原来属于哪个来源；两个来源对调产出的行或边，不再少一行。以前已经少了行的，给它一个新的 `version` 再迁移一次就会补上。三点要知道：
  - 目标有唯一约束，而换过来的值在中途会与还没有改的行相同时，仍报唯一冲突，迁移做不成。可以分两次迁移，第一次先换成谁都没有的值（这个办法没有试过）。
  - 回调没有给 id，或给的 id 原来没有，而这个来源在同一位置原来有一行时，就地改那一行，**沿用旧 id**，不换成回调给的。所以行的 id 可能与回调给的不同，与在空库上产出的也不同；只看 id 认内容的代码要核对。
  - 目标声明了 `identity`（自然键）的，只有自然键相同的行才留下；自然键变了，是删一行、建一行，删除列进待批准的删除。
- SQLite 上要改列的类型、可空性或检查约束时，表会重建。新表用库里原来的 `CREATE TABLE` 原文，只换要改的列的类型与 `NOT NULL`，以及框架写的检查约束；列的次序、主键、手工加的列与约束、注释都不动，每行的 `rowid` 也不变，索引与触发器照原样再建。以前 schema 之外的都会丢。带不过去的，迁移在动手之前报 `DialectCapability`（`rebuild-table`），一次列出每张表的全部原因，库不变；先去掉它们，迁移之后再加：
  - 用到要换算的列（换成 `Float`、`Decimal`，或改了小数位数）的：别的列与约束，手工建的索引，触发器与视图，别的表指向它的外键，虚拟表；用到它的视图，再被哪些视图与触发器用到，也一起列出。`SELECT *`、`NATURAL JOIN`、不列出列名的 `INSERT` 都算用到。
  - 要改的列上，除了类型、`NOT NULL` 与 `REFERENCES 表(列)`，还手工写了别的，例如 `DEFAULT`、`CHECK`、`COLLATE`。
  - 存的数会乘上倍数的列（换成 `Decimal`，或改了小数位数）带 `REFERENCES`：换算之后指向的是另一行。换成 `Float` 时值不变，照旧留下。
  - 表上有临时触发器（`CREATE TEMP TRIGGER`），不管改的是哪一列；用到要换算的列的临时视图也拒绝。只看得见迁移自己这条连接上的，别的连接上的看不见。
  - 表里有 `AUTOINCREMENT`；定义里用表自己的名字限定列（`"Item".q`）；三个行号名字（`rowid`、`_rowid_`、`oid`）都被列占了；定义不是普通的 `CREATE TABLE`。这几种不管改的是哪一列都拒绝。
- 要新建的表，库里已经有同名的表、视图或索引，而且不是上一次没有做完或放弃了的迁移建的，迁移在动手之前拒绝；以前直接用那张表，行混在一起。放弃了的迁移建的表，要与这一次会建的完全相同（列、类型、可空、默认值、约束、外键、索引、触发器），而且没有行，才接着用，否则拒绝，先把它删掉；放弃之后又手工改过的，多一列、少一条检查、多一个索引或触发器，都算不同，只有少了索引不算，迁移会补建。留着的表上要新加的列，库里已经有的，类型不同或不许空也拒绝，不管是谁加的；是放弃了的迁移加的，外键与索引还要相同，没有手工改过，而且列里没有值。要接管一张现成的表，用 `create_migration_baseline`。一个新实体也不能在同一次迁移里用上一版某个记录的表名。
- 旧版本没有做完的迁移，用旧版本做完再升级。新版本认不出它建的表，会拒绝。
- **迁移停在半路时，旧版应用什么时候接得上**（`2026-12-24-a-database-between-two-versions-is-taken-for-the-earlier-one.md`）。看的是迁移已经提交的东西里，有没有旧版会读会写的被改过。两种库相同。
  - 没有改过的：旧版应用可以重新启动、接上、读写，迁移也可以放弃。只加了表、列、索引，或只填过新加的列、新的计算与新的全局值，都算没有改过。旧版接上过之后，再跑这次迁移时从头填起，因为旧版可能又写了行。
  - 旧版已经声明、但原来没有值的全局值，被新的计算写了值，也是改过：旧版读得到它。
  - 有一种，旧版读到的其实都没有变，也会拒绝：计算换了 `version`，它留的状态重写之后与原来完全相同。框架不逐条比：状态可以一行一条，要比就得在重写前后把整份各读一遍。
  - PostgreSQL 上，整个在一个事务里做的迁移进行期间，旧版应用的 `setup` 会一直等到那个事务结束，然后按结果回答：做成了报清单不符，退回了就接上。
  - 不管从哪里接上都一样查：`MigrationEngine::setup`、挂了迁移钩子的 `Controller::setup`、没有挂的，以及 `ManagedRuntime::setup`。后两种报新增的 `RuntimeError::UnfinishedMigration`；挂了钩子的，照旧报 `RuntimeError::Unsupported`，种类在 `last_error` 里。以前只有 `MigrationEngine::setup` 查。挂了钩子的，现在也同样核对关系的索引。
  - **分批的迁移，从开始到做完，旧版应用要停着**（OOS-140，已知限度）。迁移进行当中或停下之后，旧版应用重新 `setup` 过的，会被发现：进行中的迁移在下一个事务就报 `MigrationRunConflict`，再跑时从头算。不分批的迁移也一样，在它的事务开始时查。一直开着、没有重新 `setup` 的发现不了：它在批与批之间或停下之后改了已经算过的行，新列留着按旧值算的，而迁移报成功。整个在一个事务里做的迁移（没有给 `batch_size` 的，与下面列出的那些）不受影响。
  - **正在进行的迁移不能放弃**：`discard_unfinished_migration_run` 先拿迁移锁，拿不到就报 `MigrationError::MigrationLockBusy`。租约一律按机器的时间算，不用应用给的 `Clock`：以前按它算，而 `Controller::new` 默认的时钟停在 0，正在进行的迁移照样能被放弃，进程被杀之后 30 秒也接不了手。SQLite 上写明谁持有、租约什么时候到期；PostgreSQL 上写明是哪个服务器进程，那边没有期限，会话断开就释放。以前照样放弃并返回 `true`，迁移接着跑，也报成功，新加的列有空的。进程被杀之后，SQLite 上要等租约到期（默认从最后一次续期起 30 秒）才能放弃。
  - 迁移停得太久、租约到期后被别人接管的（PostgreSQL 上是持锁的会话断了），它的下一个事务报 `MigrationLockBusy` 或 `MigrationRunConflict`，什么都不改。以前会接着写。迁移期间库换成了别的模型、运行记录没有了或已经由别人做完的，也报 `MigrationRunConflict`，写明是哪一种。
  - 旧版应用 `setup` 时迁移恰好做完的，`MigrationEngine::setup` 与挂了迁移钩子的 `Controller::setup` 报清单不符；以前报 `Exact`。没有挂迁移钩子的报 `RuntimeError::ManifestMismatch`。
  - **有没做完的迁移时，除了迁移自己，谁也不能写清单**：`create_migration_baseline`、安装（`install=true`）与公开的 `save_migration_manifest` 都报 `MigrationError::UnfinishedMigration`，什么都不改。先把迁移做完，或放弃它。以前补基线会成功：表与列在迁移一开始就建好了，看上去已经是新版本，其实值还没有填完；新版应用接上、写过之后，再跑那次迁移或放弃它，会把整列清空，也报成功。
  - 清单已经被别的办法换掉的（旧版框架补的基线、直接用 SQL 写的）：那次迁移不再接着做，报 `MigrationRunConflict`；在放弃它之前，哪个版本的 `setup` 都接不上，因为新加的列可能只填了一部分。放弃只删运行记录与日志，填过的值都留着，因为分不清哪些是应用后来写的；没填的，给那些计算新的 `version` 再迁移一次补上；带默认值或生成器的列没有计算，换 `version` 补不了，要自己用 SQL 填。那次迁移已经改过旧版读写的东西的，放弃也拒绝，只能恢复迁移之前的备份。
    - 例外是旧版框架开始的迁移：日志里没有写它改过什么，新版本接上、放弃、续跑都拒绝。做法：用原来版本的框架，**先以迁移之前的模型执行 `create_migration_baseline`，再跑那次迁移**，做得完，应用写过的行也在；不要恢复备份，那会丢掉之后写的。**不要直接再跑**：清单已经是新模型，它会报成功而什么都不补，还没有填到的新列一直空着，之后新版本也接得上。做完之后查一遍带默认值或生成器的新列：迁移停下时那一步已经做过的，应用后来写的行里这一列仍是空的，要自己用 SQL 填。
  - 清单没有了（那一行或整张表），而迁移没有做完的：什么都没改过的，放弃它，再补**迁移之前的模型**的基线，然后重新迁移（补成新模型的，新加的列全空而接得上）。补过新模型的基线、新模型的应用又写过，之后清单没有了的，放弃会把应用写进新列的值也清空，所以**放弃之前先把新列的值抄出来**。放弃只清空那次迁移已经填过的列，没填到的列里应用写的值留着，再迁移会被拒绝：新列里还有值的，用 SQL 置空，再迁移，最后把抄出来的值写回去。改过旧值的，续跑、补基线、安装、放弃与 `setup` 都拒绝，说的是同一句，出路有两条：恢复迁移之前的备份；或者把原来的清单行照原样写回去（报错里写明是哪个模型的），再跑一次迁移。以前三处互相指，没有一条走得通；整张表没了时，安装还会先建表、写值，最后才拒绝。
  - 改过的：`setup` 与 `discard_unfinished_migration_run` 都报 `MigrationError::UnfinishedMigration`，`changed` 里逐样写明改了什么：哪个已有的计算重写过值，清掉了哪个计算留的状态或计时，删掉了哪些没有生效的异步任务，或清单已经换了。以前 `setup` 报 `Exact` 而读到错值。启动时调 `setup` 的代码要准备收到它。出路是再跑一次迁移把它做完，或恢复迁移之前的备份。
  - 只有分批的迁移会停在「改过」的地方。不分批的整个在一个事务里，停下就是什么都没改。
  - 分批的迁移停下之后，用当时的批准或重新生成的差异都能接着做。重新生成的差异，不再问这次迁移自己写下的状态归谁。
  - 分批的迁移里有新加的序列，而旧版接上过：再跑时，编号从头给。以前有过同名的序列、它的计数器还在的，接着往后给，中间会空出几个号。
  - 放弃之后，新加的表与列留在库里，是空的，列都可以为空，旧版用不到它们。下一次迁移要加的与它们相同就接着用，不同就拒绝并写明。
  - 升级之前由旧版框架开始、没有做完的迁移，只要做过任何一步，`setup`、放弃与续跑都会拒绝。先用原来的版本再跑一次，做完再升级；清单已经被换成别的，要先补回迁移之前模型的基线再跑，见上面「例外」一条。第一步就失败、什么都没做成的（日志是空的），照没有改过的处理。
- **下面这些迁移整个在一个事务里做，给了 `batch_size` 也不分批**：换列的类型或可空性，加、改、去掉约束，改关系的索引，重算有唯一约束、检查约束或唯一索引管着的列。以前换类型先单独提交。大表上这个事务会长，PostgreSQL 上被改的表从头锁到尾，别的连接读它也要等；安排在停机时做。重算仍按 `batch_size` 一批一批地读，每批算完就放掉，内存不随行数涨：10 万行只加一列计算，进程最多用 27 MB，分批做是 23 MB；以前每行约多占 1.4 KB，是 155 MB。例外是一次交回全部结果的计算（例如整个实体的 `compute_full`），它交回多少就占多少，分批做也一样。
- **库里已有的行不合新规则时，迁移在动手之前报 `MigrationError::RowsAgainstSchema`**。生成差异、试跑与正式迁移都查，唯一约束、检查约束、非空、唯一索引，以及换类型时放不下的值。以前要到执行时才报 `Driver(UniqueViolation)`、`Driver(CheckViolation)`、`Driver(NotNullViolation)`、PostgreSQL 的 `22003` 或 SQLite 的 `overflow`，按这些判断的要改。
  - 建在要换类型的列上的规则，按换算之后的值查。
  - 同一次迁移还会删别的行（例如换了一个产出实体的计算）时一样查；坏行若正是这次迁移要删的，或随它们级联删掉的，不算。
  - `found` 里逐条规则写出表、列、行数、前 20 行的 `id`，与查出这些行的语句，两种库都能直接执行。库没有变，旧版应用照常用：用它改掉，再用同一份批准迁移。
  - 新规则管的列由这次迁移重算或回填的，动手之前看不出来，算完之后在同一个事务里查。不合的同样报 `RowsAgainstSchema`，只列 `id`，不给语句，因为算出来的值已经随事务退回；旧版应用照常用。改掉算它用的数，或改计算、改规则，再迁移。
  - 整数换成 `Float`，绝对值超过 2^53 的行会拒绝：浮点数存不准。以前悄悄变成近旁的数。
  - 核对之后、换算之前，别的连接又写进放不下的数的，在换算的那个事务里拒绝，整个退回。SQLite 上报 `RowsAgainstSchema`；PostgreSQL 上报 `Driver`，里面是数据库自己的错误。写进来的行不合新加的检查约束的，两种库都报 `Driver`，SQLite 上里面是 `CheckViolation`；库同样已经退回，旧版应用照常用。
  - SQLite 上给要重算的列加检查约束，而重算之前的旧值不合的，重建表时就报 `MigrationError::Driver(CheckViolation(_))`，算完会合也不行；库退回原样。分两次迁移：先让值算对，再加约束。PostgreSQL 上只看算完的值。已知限度，不修（OOS-138）。
- **关系的基数与对称，迁移之后与直接建的库一样有唯一索引守着**（`2026-12-24-a-migration-leaves-a-relation-without-its-rules.md`）。以前迁移新加的对称关系、合并关系，以及改了基数或对称的关系，索引会缺、会多或内容不对。
  - 升级后，`setup` 会比较关系的索引，清单相同（`Exact`）时也比。以前的迁移留下的库缺了哪条，报 `SchemaSuperset`，写明是哪个关系的哪条规则。迁移到同一个 schema 就补上。库里手工建的唯一索引，若会拒绝 schema 允许的连接，`setup` 也报 `SchemaSuperset` 并写出名字，以前能启动：先把它删掉，或把关系声明成它所代表的基数。安装时索引的名字被别的东西占了，也这样报。
  - 库里已有的连接违反新规则时，迁移在动手之前报 `MigrationError::DuplicateRelationLinks`，按规则列出是哪几条（每条规则最多列 20 组）；一端的行由这次迁移重算的，也在动手之前查。只有连接本身由这次迁移重算的，算完之后才在同一个事务里查，报同一种错误，库退回原样，旧版应用照常用。框架不挑留哪一条：用旧版应用删掉多余的，再迁移。直接用 SQL 删也行，但依赖这些连接的计算不会知道，要给它们新的 `version` 重算。
  - 以前的迁移留下的库，缺了规则而且已经有重复的，升级后 `setup` 与迁移都会拒绝。最好在升级之前用应用删掉多余的；已经升级的，用 SQL 删。
  - 框架在别的声明下建的、现在不要的索引，迁移会删，差异里逐条列出。手工建的唯一索引，若会拒绝 schema 允许的连接，迁移拒绝并写出名字；带条件的（`WHERE`）与不唯一的不管。
  - 索引的名字被库里别的东西占了，迁移在动手之前拒绝；以前不建也不报。
- SQLite 重建表用的影子表 `__axiom_shadow_<表>`，库里已经有的，迁移拒绝；以前把它删掉。
- **处理器收到的 `controller` 只经这次迁移的事务读**，两种库相同（`2026-12-24-a-migration-handler-reads-beside-its-migration.md`）：
  - PostgreSQL 上，单事务的迁移里，处理器现在读得到这次迁移已写的内容，以前读不到；读被这次迁移锁住的表也不再一直等。读失败时，迁移的事务也跟着失败，不能接住错误接着做。
  - 会写或会开事务的（派发、业务事务、擦除、保留期清理、`setup`、重跑提交后的回调等）立刻报 `DriverError::TransactionCapability`。SQLite 上本来就拒绝大部分；PostgreSQL 上以前能成，而且单独提交：迁移回滚时它仍留着，续跑时再写一次。改法：要写进行里的，由处理器交回；要派发或擦除的，等迁移完成之后再做。
  - 迁移的事务结束之后，留下来的 `controller` 不能再用。
- **SQLite 上，迁移、`setup` 与别的任务轮流用这条连接**（`2026-12-24-another-task-comes-between-statements-that-are-one-whole.md`）。PostgreSQL 没有变。
  - 迁移的每条语句、每个事务之间，别的任务等着的语句与事务会插进来，包括分批迁移的批与批之间。不想让它们写，就在迁移时停掉它们。
  - 中间不会插进来的：一个事务之内；要重建表的迁移，从关掉外键、开始事务到外键重新打开，重算也在里面；生成差异时的试算；要安装时的整个 `setup`，从核对清单、建表、钩子的 `on_setup`、算初始值到写下清单（`MigrationEngine::setup` 与挂了迁移钩子的 `Controller::setup`；接上已有的库时不占，没有挂钩子的 `Controller::setup` 也不占）。这几段占着连接，超过 5 秒时，别的任务会得到 `ConnectionBusy`。
  - 安装时，`RuntimeHook`、`AsyncTaskLifecycleHook` 的 `on_setup` 与 `SetupAcceptanceHook` 的 `after_setup` 要用传进来的 driver。用自己手里的那个 driver 或 `Controller`，等的就是这次安装自己，5 秒后报 `ConnectionBusy`，安装失败。传进来的 driver 也不要留着：安装结束之后用它会报错。
  - `SetupAcceptanceHook` 又多了一个方法 `setup_begins`，有默认实现，可以不写。每次 `setup` 最先调用它，告诉钩子这次有没有要求 `ignore_unsupported_index_methods`。迁移引擎的钩子照它核对：以前只看引擎自己的开关，`setup_with_mode(…, ignore_unsupported_index_methods=true)` 略过的索引会被报成缺少。
  - `SetupAcceptanceHook` 多了一个方法 `before_install`，有默认实现，可以不写。SQLite 上，占住连接之后、建第一张表之前问一次；要保证「看过之后没有别人动过」的检查，放在这里。PostgreSQL 上不调用。
  - 新增 `Controller::setup_on(cap, driver, mode)`，要 `Cap`：与 `setup_with_mode` 相同，只是语句经给它的 driver 执行，供已经占着连接的框架代码用。应用照旧用 `setup` 或 `setup_with_mode`。
  - 迁移、生成差异与 `setup` 自己等满 5 秒时报 `ConnectionBusy`，种类保留在 `MigrationError::Driver`、`Storage` 或 `Runtime` 里，不再是 `InstallFailed`、`QueryFailed` 或 `MigrationLockBusy`；挂了迁移钩子的 `Controller::setup` 报 `RuntimeError::Driver(ConnectionBusy(_))`，不再是 `Unsupported`。那条语句没有执行，用同一份批准重跑，从停下的地方接着做；迁移锁已经释放，不用等 30 秒。
  - 释放迁移锁也要等连接，最多等两次、共约 10 秒，与租约多长无关。仍等不到时，迁移照常返回它的结果，数据库里的租约留着，到期（默认从最后一次续期起 30 秒）之前，下一次迁移报 `MigrationLockBusy`，错误里写明谁持有、什么时候到期。迁移被取消时也会释放完再结束。
  - `generate_migration_diff` 在连接只读时报 `DriverError::QueryFailed`，在数据库文件被另一个进程或另一个 driver 占着写时报 `DriverError::RetryableConflict`，都在 `MigrationError::Driver` 里；以前不报，交回待删的行不准的差异。要在能写的连接上生成差异。
  - 重建表之后外键打不开时，迁移报错，这个 driver 已经关闭，要重新打开；以前不报。
- 迁移里别的驱动、存储与运行时错误，以前有些变成 `MigrationError::Driver(QueryFailed(_))` 里的一段文字，现在保留原来的种类，两种库相同。按那段文字判断的要改。
- 两个不同的模型同时 `setup`（`install=true`）同一个库：同一个 SQLite driver 上只有一个装好，另一个报 `ManifestMismatch`，一张表也没有建；以前两个都报装好，表可能是对方的。没有挂迁移钩子的 `Controller::setup` 不写清单，两个都不挂的分不出来，不要这样做。PostgreSQL 上写清单之前也多核对一次，但核对与写入之间仍有空档，两个都装好的可能还在，不要这样做。
- **PostgreSQL 上，文字列一律是 `text COLLATE "C"`，要在列上明写。** 查询一直按字节次序比较与排序，以前列与索引却是库的默认规则；默认不是 C 的库（例如 `en_US.utf8`），文字的范围、排序与按 id 翻页都用不上索引，要读整张表。结果没有错。规则只有一条：声明里的文字列、连接表的列，与框架自己的表（发件箱、计时器、任务表、迁移的几张控制表等）全都算；库的默认恰好是 C 的，也要明写。应用自己另建的表与列不管。

  **自定义类型的列由应用自己负责。** 类型（`postgres_type`）是应用写的，框架照写的建，不核对、也不改它的排序规则。`postgres_type` 是 `TEXT` 的，在 PostgreSQL 上按库的默认规则排序与比大小，在 SQLite 上按字节次序，**两种库的次序可能不同**。

  **已有的库都不合这条规则，要先改。** 没有改的，`setup`（包括只接上库的、不挂迁移钩子的、`install=true` 遇到同一个模型的）与 `create_migration_baseline` 都会拒绝，什么也不动，错误里一次列出全部不符的列与要执行的语句。挂了迁移钩子或经 `MigrationEngine::setup` 的，模型与清单不同、或没有清单时，先报 `ManifestMismatch`、`MigrationBaseline`，里面没有语句。改法有两种，任选一种：

  - **执行语句。** 停掉写入，照第 1.1 节第 6 步取得语句，执行，再启动。
  - **经迁移。** 库里已有清单的，`generate_migration_diff` 把它列成 `MigrationChange::TextCollation`，每张表一步，写明是哪几列；模型没有别的改动也列。批准之后由 `migrate` 在最前面执行，每张表一个事务，中断了从没有做完的表接着做。批准之后、迁移之前手工执行过语句的，同一份批准仍然有效。

  两种做法都会**锁住那张表，并重建有这些列的索引**，外键与检查约束也重新核对，大表要算好时间。有视图或写明了列的触发器用到这些列时，PostgreSQL 不让改，先去掉，改完再建。清单里多了 `text_collation` 一项，不算在 `modelHash` 里；逐项匹配 `MigrationChange` 的代码要加 `TextCollation`，直接写出 `CatalogColumn`、`MigrationManifest` 或 `MigrationSchemaPlan` 的值的代码，要补上新字段。
- 两个 `RealTime` 互换目标，选 `state-only` 或 `unchanged` 时计时不会接着走，选 `changed`。
- **没有挂迁移钩子的 `Controller::setup` 也看清单**（`2026-12-25-a-setup-without-the-engine-takes-another-model-for-its-own.md`）。库里有清单而与控制器的 schema 不同，报 `RuntimeError::ManifestMismatch(declared_model_hash~, database_model_hash~, message~)`，什么都不改；以前照样接上，按自己的模型建表、重算。没有清单的库照旧。要做的：先用 `MigrationEngine` 迁移；用了函数版本（`function_versions`）或要接上相容版本的，挂上 `MigrationEngine::as_setup_hook`。自己实现 `SetupAcceptanceHook` 而且自己比对清单的，实现 `reads_manifest` 返回 `true`，框架就不再比；默认是 `false`。
- **安装不再用别人的表**（`2026-12-25-an-installation-takes-tables-it-did-not-make.md`）。`install=true` 时，要建的名字已被库里的表、视图或索引占着的，建表之前就报 `Storage(Unsupported(_))`，写明是哪些，什么都不改；以前直接用它。要接管已有的表，用 `create_migration_baseline`。
  - 装到一半停下的，再装一次照旧接着做；这期间换成表不同的模型，或去补基线，报 `InstallFailed`。旧版框架装到一半的库，新版分不出是谁的表，会拒绝：清空重装，或用原来的版本装完。
  - 装完会再看一遍表、列、索引与约束，有建不成的报 `SchemaSuperset`。以前约束的名字被占了也报成功。
- **框架自己的表，`setup` 也看**（`2026-12-25-a-migration-makes-the-framework-tables-with-less.md`）。清单相同（`Exact`）时，缺表、缺列都报 `SchemaSuperset`，附上建表与建索引的语句，一次给全。以前的版本迁移出来的 `_RealDictionary_` 可能只有三列，会被报出来，每一列附上 `ALTER TABLE … ADD COLUMN` 的语句，照着执行；要迁移的，迁移自己补上。只有每一行都要有值的列补不上，迁移在动手之前拒绝，写明要等条目办完、去掉那张表。
- **待删的行列全了**（`2026-12-25-a-migration-deletes-rows-it-did-not-ask-about.md`）。`DestructiveScope` 现在也列跟着删的：依赖它的子记录、连接表上的行，每个记录一项，各要批准。以前不列，照批就删了。自动批准的脚本会看到更多项。
  - `CascadeDeletionScopeResult` 已删，没有代替的类型。会删哪些行，看差异里的 `DestructiveScope`。
  - 状态图去掉了状态、去向还没有定的，按「去向为空」试算；原因里写着。定的去向不同、会多删的，`migrate` 报错并列出。
- **去掉或改名的声明还有没办完的事时，迁移在动手之前拒绝**（`2026-12-25-a-migration-leaves-work-nobody-takes-up.md`）。看的是 `OutboxSpec`、`ScheduledTriggerSpec` 与 `ExternalProcessSpec` 三种，报 `MigrationError::UnfinishedWork(found~, message~)`，逐个声明写出各有几条；以前不提，那些行就没有人办了。
  - 最简单的是让旧版先办完，再迁移。迁移已经开始、停在半路的，只要旧版还接得上（本节「迁移停在半路时」一条），也可以这样做。
  - 不要了的，在差异的裁定里写 `UnfinishedWork(…, decision=Discard)`：发件成为 `dead_letter`，计时器成为 `cancelled`，行不删。
  - 换了名字的，写 `HandOver(to=新名字)`：这个声明的行全部改到新名字下，连同计时器的键、外部过程的结算记号与命令里的 `process_name`。结算记号里没有宿主，只改记录在这个宿主的表里的；宿主已经删掉的，与别的应用在别的宿主上同名过程的，留在旧名字下。两边的记录编号也相同的分不出来，会一起改，而且不迁移时它们本来就共用一个记号（OOS-173）。要在同一个实体上；外部过程的状态列与围栏列、触发器的围栏列也要相同，不同的只能先办完或丢弃。发件的载荷不改写，新的处理函数要读得懂旧的。新的键已被别的行占着的（新名字以前用过），移交报 `InvalidApprovedDiff` 并退回，改为丢弃，或让旧版先办完。
  - 每个裁定办了几条，在 `MigrationPlan.unfinished_work` 里，也在 `_MigrationOpLog_` 里，`op_key` 以 `unfinished-work:` 开头。逐个字段构造 `MigrationPlan` 的要加上这个字段。
  - 发件按主题认：改了 `OutboxSpec` 的名字而主题没变，不算没有人接。名字没变而主题变了的，移交给自己。
  - 已经被工人领走、还没有交回结果的外部过程也算一条。它没有行在等，丢弃时只记条数：宿主留在当时的状态，之后交回的结果没有声明可认，会报错；要改宿主的状态，由应用自己改。
  - 要去掉的声明不看宿主还在不在：宿主已删、到时也只会跳过的计时器同样要裁定。
  - 批准之后又新增的，在换清单的那个事务里查出来，整个退回；重新生成差异，裁定之后接着做。PostgreSQL 上，这个事务从头到尾锁着两张表不让别人写。
- **`setup` 旁边有没有声明可认的行时，也拒绝**，三条路都一样：`MigrationEngine::setup`、挂了迁移钩子的与没有挂的 `Controller::setup`；没有挂的报新增的 `RuntimeError::UnfinishedWork(found~, message~)`。`ManagedRuntime::setup` 就是 `Controller::setup`。以前的迁移留下过这种行的库，宿主实体还在的，升级之后会在这里报出来。先看这些行是谁的：同一个库里还有别的应用时，可能是它的。是自己的，用 `MigrationEngine` 迁移到同一个模型，差异里会问，裁定之后就接得上；没有清单的库先补基线（第 1.5 节）。
  - 只看宿主是自己的实体或关系的行：`setup` 看本模型里有的，迁移再加上清单里有过的。别的宿主上的行放过，不报也不改。
  - **已知限度**：两个应用都有同名的宿主，分不出是谁的，会报出来，不要照着丢弃，要分开放。反过来，没有清单的库里，本应用以前的版本留在已经去掉的实体上的行，也不报。

  升级之前可以先查有没有，再对照声明：

  ```sql
  SELECT "spec_name", "source_record", "topic", COUNT(*) FROM "_Outbox_"
  WHERE "status" IN ('pending', 'leased') GROUP BY "spec_name", "source_record", "topic";
  SELECT "spec_name", "host_entity", "trigger_kind", COUNT(*) FROM "_ScheduledTrigger_"
  WHERE "status" IN ('pending', 'leased') AND "trigger_kind" <> 'realtime'
  GROUP BY "spec_name", "host_entity", "trigger_kind";
  ```

- **关系换了名字，原有的连接要人定**（`2026-12-25-links-under-another-name-read-as-none.md`）。连接凭名字认关系：连接表、外键列、合并表里的 `__type` 都从关系名来，没写 `name` 的从端点名来。旧清单里有、新声明里没有哪条关系会读到的连接，差异里逐条关系列出 `UnclaimedLinks`，写明在哪里、几条、能给谁；没有裁定，在动手之前报 `MigrationError::UnclaimedLinks(found~, message~)`。以前合并关系的输入改名，迁移报成功，经新名字读到 0 条；连接有自己的表的，一律挡住。
  - 要留着旧名字的，在新声明里写上 `name=旧名字`，就不问了。改的若是外键那一端的名字，`name` 管不到列名，仍要裁定。
  - 改了名的，写 `RenameTo(to=新名字)`。两条关系除了名字与端点名都要相同（两端的实体、基数、属性）；连接连同它的属性过去，旧表或旧列随即删掉。由连接算的值不变。
  - 不要了的，写 `Discard(entries=条数)`，条数要与库里的相同。连接删掉，两端的行留着，由连接算的值重算。
  - 批准之后旧版又写了连接的：移交的一并过去；丢弃的条数对不上，整个退回，重新生成差异。
  - 由计算产出的关系、另有关系以它为一端的关系，改名仍然挡住。
  - 名字没变而存法变了的（例如 n:n 改成 n:1）、合并关系改成普通关系或反过来，挡住，要换一个名字。合并实体的输入改名也挡住。
  - 每个裁定办了几条，在 `MigrationPlan.unclaimed_links` 里。逐个字段构造 `MigrationPlan` 的要加上这个字段。
  - **关系换上的端点名原来是另一条关系的，挡住**，报 `PhysicalLayoutChange`：两条关系互换名字、互换一端的名字，或换上一条已经删掉的关系的端点名。连接是跟着关系的名字走，还是跟着端点名走，没有依据。以前写了 `name` 的 n:n 报成功，连接各读成对方的；n:1 照差异裁定之后，同一条连接两边都读得到。换一个没有用过的端点名，或先迁移一次、去掉占着那个名字的关系，再改名。
    - 端点在哪个实体上，看的是行：一条在实体上、另一条在它的视图上，或一条在合并实体上、另一条在它的输入上，都算同一处。
    - 同一个合并实体的两个输入没有共同的行，写了 `name`、连接有自己的表的可以互换；连接存成外键列的挡住，因为两个输入共用一张表的列。
  - 关系的外键列换了、旧列由一条新关系接着用的，连接只留在裁定给的那一条里，以前两条都读得到。
- **关系的两端对调，有连接的一律挡住**，写没写 `name`、哪一种基数都一样，报 `PhysicalLayoutChange`。例如自连的关系原来是 `parent` 到 `child`，新声明写成 `child` 到 `parent`。以前照差异给的 `RenameTo` 裁定，或写了 `name` 而问都不问，迁移报成功，每条连接都反了。哪一端写在前面没有别的意思，照原来的次序写回去就行；报错里写着原来的次序。
  - 没有连接的不挡，照新的声明重建。只有写了 `name` 的 1:1 从另一端声明仍挡住（`record physical table changed`）：外键列要换到另一张表。批准之后旧版又写了连接的，最后一个事务查出来，整个退回。
  - 旧名字还在的，只看它自己的两端，同一次迁移里新加的关系用了它让出的端点名不算对调。旧名字不在了、而新加的关系从另一端用了它的端点名，分不出是对调还是另一条关系，有连接时挡住；真是另一条关系的，分两次迁移：先去掉旧的（连接在那一次裁定丢弃），再加新的。
  - 写了 `name` 的 n:1 从另一端声明（成为 1:n）照旧可以：外键还在同一列，读出来不变。对称的关系不分两端，不受影响。
  - **两端在同一张表上的关系，两个端点名一次都换成新的，也挡住**，包括自连的、一端是实体而另一端是它的视图的、两端是同一个合并实体的两个输入的：分不清哪个新名字是原来的哪一端。分两次迁移，一次换一个。没有写 `name` 的、与存成外键列的，照旧列出 `UnclaimedLinks` 来问，理由里写明原来从哪端到哪端的连接会成为从哪端到哪端，裁定之前要核对。
- **关系的一端换成另一个实体，原有的连接要人定。** 名字没变的也算。差异里列出 `UnclaimedLinks`：不要了的写 `Discard(entries=条数)`，另有一条关系接着用这些连接的写 `RenameTo`。以前写了 `name` 的 n:n 换了端点，迁移不提，报成功，连接读成 0 条，新连接因外键还指着旧表而写不进去。
  - 没有连接的，不问，表或列照新的一端重建。
  - 由计算产出的、合并关系与它的输入、另有关系以它为一端的，挡住：换一个名字，或把两端改回去。写了 `name` 的 n:1 换了实体，外键列还是同一列，也照旧挡住。
  - 换成原实体的视图的，连接照旧读得到，不问。
  - **已知限度**：一端从合并实体的一个输入换成同一个合并实体的另一个输入，迁移认不出来：两个输入在同一张表里。迁移报成功，原有的连接经新的一端读不到，一直如此（OOS-172），随合并实体收回。不要这样改，或先用旧版把连接删掉。
- **没有清单的库，`setup` 与补基线遇到没有人认领的连接也拒绝。** 看的是三处：声明里没有的 `rel_*` 连接表里有行、而且至少有一端是声明里的表，实体的表上声明里没有的 `fk_*` 列里有值，合并表里有不属于任何输入的 `__type`（合并实体的表同样看）。没有挂迁移钩子的 `Controller::setup` 报 `RuntimeError::UnclaimedRows(found~, message~)`，补基线报 `MigrationError::UnclaimedLinks`。先按旧名字补基线（第 1.5 节），再迁移到新名字。
  - 每次这样的 `setup` 都要把合并表读一遍，表大时会慢；有清单的库不读。
  - 名字没变而两端换成了别的实体的，也拒绝：看外键指着的表是不是声明里的那一张。自连的关系两端对调，外键指着的还是同一张表；写了 `name`、连接有自己的表的（n:n，以及带属性的 n:1 与 1:1）、合并关系的输入，没有清单就看不出对调，也看不出两条这样的关系互换了名字或端点名。有清单时都挡住。
  - 同一个库里并排放着两个不相干的模型，互不影响：两端都不是自己的表的连接表不算。共用一张实体表的，另一个模型的连接会被报出来，要分开放。
  - **已知限度：实体或属性改名，库里没有清单，又不挂迁移钩子，`setup` 分不出是改名还是新加，不报错，读到的是空**，旧的表与列都还在。改名之前，先用旧声明补基线存下清单（第 1.5 节），或者先挂上迁移钩子；有了清单，改名会报出来。
- **全局值改了名字，旧值留在 `_RealDictionary_` 的旧名字下，要自己搬。** 迁移不提这件事，报成功；没有清单的 `setup` 与补基线也不报。经新名字读到的是空，或新声明的缺省值。有清单而没有迁移的 `setup` 会拒绝，但那只说明声明变了。
  - 以前已经这样迁移过的库，清单里没有旧名字了，查合并表：

  ```sql
  SELECT "__type", COUNT(*) FROM "rel_合并关系的名字" GROUP BY "__type";
  ```

- **挡住的改动先报**。差异里有怎样裁定都做不成的改动时，`migrate` 先报它，不先要别的裁定。

- **清单的类型搬到了包 `fluxionlab/axiom/manifest`**，`@axiom` 与 `@migration` 照旧转出类型。要读字段或逐个字段构造的，`moon.pkg` 里加上这个包。`MigrationManifest::from_json` 与 `from_json_string` 改成 `@migration` 的函数 `migration_manifest_from_json` 与 `migration_manifest_from_json_string`。
- **默认值生成器收到的行没有机密列**（声明为 `Secret` 的）。靠它们算出新列的，改由应用在迁移之后写进去。重算计算的处理器收到的行没有变，仍带机密列。
- **生成器与处理器交回的值，要是那一列的类别**，否则迁移报 `MigrationError::Storage(InvalidRecord(_))`，只写哪一列、要什么类别，不带值。以前 SQLite 上给整数、时间、小数以外的数、布尔或 JSON 列一段别的文字，照收并报成功，列里就是那段文字；PostgreSQL 报数据库的错误。以前在 SQLite 上这样迁移过的库，要自己查那些列。照收的写法：

  | 列 | 收 |
  |---|---|
  | `Int`、时间 | 整数；写成整数的文字或小数：收 `5`，不收 `5.0`；没有小数部分的浮点 |
  | `Float`、`Decimal` | 整数、浮点、小数；写成十进制数的文字 |
  | `Bool` | 布尔、整数 |
  | `Json` | 是 JSON 的文字；数与布尔 |
  | `String` | 除字节以外的 |
  | `Bytes` | 字节 |

- **`_MigrationRunState_.error_message` 只记哪一种错误与代码**，格式与第 6.3 节的 `kind`、`code`、`code_not_stored` 相同，不再是原文。原文照旧抛给执行迁移的一方，要留就在那里写日志。已经存下的旧行不改。
- 状态机的状态列是机密时，迁移报的非法状态写成 `[REDACTED]`；处理器交回的坏 JSON 与坏小数，错误里不再引原文。

- **PostgreSQL 上，应用自己的 schema 是连接的 `current_schema()`**，即 `search_path` 里第一个存在、有权用的（`2026-12-25-an-application-in-a-schema-of-its-own-is-looked-for-in-public.md`）。建表、查表、列、索引、约束、序列、排序规则都只认它。以前建表照 `search_path`，查却只查 `public`。用 `public` 的不受影响，什么也不用做。
  - 几份应用可以放在同一个库里，各占一个 schema，互不影响，包括安装、迁移与计时器的锁。迁移与计时器的锁在 `public` 里的键不变；别的 schema 的键由原来的键与 schema 的名字算出，所以**表不在 `public` 的应用，升级时新旧两个版本的进程不要同时迁移、同时跑计时器**：它们拿的不是同一把锁。自己给了 `trigger_advisory_lock_key` 的，照给的用，几份应用要给不同的。
  - `search_path` 后面还列着别的 schema 的（例如 `app, public`），那里的同名表不当成自己的：不读来当清单，也不改、不删。自定义类型与扩展（例如装在 `public` 的向量）仍照 `search_path` 找，所以要用它们的，`public` 照样列在后面。
  - **自己的 schema 里缺一张表、而 `search_path` 后面的 schema 里有同名的，附着、迁移报 `Storage(Unsupported(_))`**，列出是哪几张；框架的表还写出建它的语句（`2026-12-25-a-table-missing-in-the-own-schema-is-another-applications.md`）。以前不报，读写会落到后面那一张上：没有声明计时器的应用，`ManagedWorker` 会取走旁边那份应用到期的计时器，直到它们成了 `dead_letter`；没有挂引擎的发件箱会收下旁边的消息。后面没有同名的，照旧不多要求任何表。
    - `search_path` 后面还有别的 schema 时，安装与迁移总会建 `_Outbox_` 与 `_ScheduledTrigger_`，不论模型声明没声明。后面没有别的 schema 的（只写自己的 schema，或只写 `public`），不多建。
    - **旧版本装的库可能没有这两张表。** 旁边已有别的应用的，附着时会拒绝：照报错里的语句建，或迁移一次。旁边还没有的，附着照常；之后才在旁边装别的应用，或才把别的 schema 加进 `search_path`，正在跑的进程不会知道，所以装之前先补上这两张表。
    - 用不着后面那些 schema 的，**`search_path` 只写自己的 schema 最稳妥**。扩展与自定义类型可以装在单独的 schema 里（例如 `app, extensions`），不必为了它们把别的应用所在的 `public` 列在后面。用这样的 `search_path` 装的库，模型没有声明的也没有那两张队列表；以后要在后面加上别的 schema，先照上一条补表。
    - 自己实现 `AsyncTaskLifecycleHook`、另有任务表的，实现 `task_tables` 报出表名与建表语句，才会一并核对；不实现的，照旧。
    - 自己实现 `SetupAcceptanceHook`、交回 `Handled` 或 `SkipInit` 的，附着时也核对。
  - **一个应用的所有连接要用同一个 `search_path`。** 设在连接地址里（`?options=-c%20search_path%3Dapp`）、角色上（`ALTER ROLE … SET`）或库上（`ALTER DATABASE … SET`）。只在一个会话里执行 `SET` 不算：连接池里别的连接、拿锁的连接看不到它。照前三种设的，语句超时、连接断了重连、`RESET`、`DISCARD ALL` 之后仍是同一个 schema，因为会话的缺省值就是它。只读副本的连接也要这样设，框架不核对它的 schema。
  - `search_path` 里一个存在的 schema 都没有时，迁移引擎与附着报 `QueryFailed`（`3F000`），写明是哪个 `search_path`；以前当成空库。框架不替你建 schema。没有挂迁移引擎的 `setup` 也一样，都在建表之前。
  - **自己的 schema 里没有框架的表，而 `search_path` 后面的 schema 里有，附着、迁移、补基线、不写明安装的 `setup` 报 `Storage(Unsupported(_))`，什么都不建。** 常见的是默认的 `"$user", public`：表都在 `public` 里，后来有人建了一个与用户同名的 schema，「自己的」就变成了它。处理办法是把 `search_path` 写成 `public`。真要在旁边另装一份的，把自己的 schema 写在 `search_path` 最前面，用 `install=true`（写在迁移引擎的 `setup` 或 `as_setup_hook` 的选项里）或 `setup_with_mode(Install)`；自己实现 `SetupAcceptanceHook`、由钩子决定安装的，实现 `installs` 返回 `true`；自己的 schema 只是靠 `"$user"` 得来的，写明安装也不行；已经写明在 `"$user"` 之前的（例如 `axiom, "$user", public`）可以。
  - 表不在 `public` 的库，以前用 `MigrationEngine` 附着时查到的是空的，或是 `public` 里别人的表；升级之后查到的是自己的，清单与表对不上的会照实报出来，照第 1.5 节补基线或迁移。不挂迁移钩子的 `setup` 也看得到那里的清单与没办完的事。
- **一个库只归一种引擎。** 库里有名为 `_Engine_` 的表时，那是下一代引擎的库：`setup`（安装、附着，挂不挂迁移引擎都一样）、补基线、比较、迁移（`dry_run` 也是）都报 `Storage(Unsupported(_))`，什么都不写（`2026-12-25-a-database-of-the-next-engine-is-not-written.md`）。PostgreSQL 上只看自己的 schema，旁边的 schema 里有没有不影响。因此实体、关系不能再用 `_Engine_`（不分大小写）作表名，编译时报 `ConflictingDeclaration`。

## 9. 大对象与擦除

**合并实体与合并关系：`Secret`、`Pii`、`ExternalBlobRef` 标在哪里都对每个输入的行生效。** 几个输入共用一张表，标在合并者自己的属性或 `common_properties` 上的，以前有几处不认：

| 标的 | 以前 | 现在 |
|---|---|---|
| `Secret` | 发件箱的载荷带出原值；有一个输入是视图时，`Get` 读输入也交回原值，还能按它筛选。标在一个输入上、合并者有视图作输入时，别的输入的同名列也交回。载荷里的记录（`EntityRef`、`RelationRef`）是没有标的那个输入时，这一列照样存进事件行、写进错误 | 都抹去，都不能用来筛选；载荷里的也去掉，幂等键不比较它（第 3.3、6.4 节）。发件箱、计时器、外部过程的字段与幂等键指名这一列的，编译不过，哪怕自己的实体没有标：错误里写的是自己的名字，例如 `'Note.token' is secret`，标记在同一张表的另一个记录上 |
| `Pii` | `erase_subject` 一行也不擦，报告里是 0 行 | 每个输入的行都擦。标在一个输入上的，仍只管那个输入的行 |
| `ExternalBlobRef` | 有一个输入是视图时，大的值留在行里，没有外存 | 都外存；几处上限不同时取最小的 |

**只标在过滤视图上的，不再能编译**（第 7.1 节：视图的列要与基声明得相同，标记也算）。`Secret`、`ExternalBlobRef` 以前这样标，只管经这个视图读的。改法是标在基的属性上，视图不必再写这一列，写就写成相同的。这样对基实体也生效：`Get` 基实体不再交回机密列，按它筛选报 `AdmissionDenied`；大的值写入时外存，读到的是它的描述，用 `Controller::read_external_blob` 取原文。只在视图里藏起一列，没有这种写法。

**`Pii`、`SecretPii` 标在视图上、而基上没有完全相同的标记，编译不过**，报 `ConflictingDeclaration`，写明两边各标了什么：擦除按基的行、照基上的标记进行。改成标在基的属性上；视图再写这一列的，要与基完全相同。

- 基上没有标、或标的是另一个主体的，以前 `erase_subject` 不照视图上的标记擦，也不报错：**执行过的擦除要重做一遍**。
- 基标 `SecretPii` 而视图标 `Pii`（或反过来），主体相同的；视图的基是合并实体，标记写在它的各个输入上、没有写在它自己上的：以前擦得到，现在也编译不过，因为两边写得不一样。把两边改成相同，或从视图里去掉这一列；擦除不用重做。只标了一部分输入的，没有标的那些输入的行以前没有擦。

升级之后：

- 用过合并者上的 `Pii` 的，**以前执行过的擦除要重做一遍**，那些行没有擦。
- 发件箱里已有的载荷、已经投递出去的，带着原值的要自己处理。
- 已经留在行里的大值不会自动搬走，读出来照旧；下一次写这一列时才外存。
- `Secret` 与 `ExternalBlobRef` 按列算：输入 `One` 上标了，输入 `Two` 的同名列也算。

| 原来 | 现在 |
|---|---|
| `Controller::set_blob_store`、`ERStorage::set_blob_store` | 构造时给：`new_controller(…, blob_store=Some(store))`、`ERStorage::with_blob_store(…)` |
| `controller.blob_store()`、`storage.blob_store()`、`ensure_blob_store()` 之后自己读 | `Controller::read_external_blob(descriptor)` 或 `ERStorage::read_external_blob(driver, descriptor)`；没有内容报 `ExternalBlobReadError::NotFound(uri~)`，存储自己报错为 `Store(err)`，内容的长度或 sha256 与描述不符为 `ContentMismatch(…)` |
| `ERStorage::read_external_blob(descriptor)` | 多了第一个参数 `driver`：还没有上传的内容在库里。要先 `setup`，否则报 `Store(err)` |
| `Controller::notify_pii_erasure_hooks_in_tx`、`notify_pii_erasure_hooks_with_context_in_tx` | 前者已删，后者带 `Cap`。用 `Controller::erase_subject`，动作里用 `schedule_erase_subject`；它们会通知全部擦除钩子 |
| `ExternalBlobStore::put(self, data) -> ExternalBlobDescriptor` | `put(self, uri, data) -> Unit`：地址由框架起，照给的地址存，以后按它读、按它删 |

### 9.1 假名化已删，只剩删行

`PiiErasureMode::Pseudonymize(…)` 与 `AutoEraseMode::Pseudonymize(…)` 没有了，用到的地方编译不过。擦除一个人只有一种做法：`Erase`，主体的行整行删掉，连接、发件箱里他的消息、事件行与幂等记录一并删掉。计时器载荷里他的数据还会留着（OOS-42），以前假名化会换掉，换成 `Erase` 之后要自己处理。

| 原来 | 现在 |
|---|---|
| `erase_subject(kind, id, Pseudonymize(token))`、`schedule_erase_subject` 同 | `erase_subject(kind, id, Erase)` |
| `AutoEraseSubjectSpec::new(…, mode=AutoEraseMode::Pseudonymize(token))` | 不写 `mode`，默认就是 `Erase`。声明变了，清单也变，库要迁移一次；表不变 |
| `SubjectErasureReport.fact_rows_pseudonymized` | 没有了，看 `fact_rows_erased` |
| 擦除钩子里按 `mode` 分两支 | 只剩一支 |

**换之前先看清要删掉什么。** 假名化留下行、只换掉标了 `Pii` 的列；`Erase` 删掉整行，没有标的列也一起没有：

- 行要留着的（例如订单要对账），把个人数据挪到另一个实体里，留下的实体上不标 `Pii`。擦除时只删装个人数据的那一行。
- **一行里有两个人的数据的**（例如一笔转账记着双方的邮箱）：
  - 现在擦除其中一个，**整行删掉**，另一个人的数据也没有了。报告的 `fact_rows_erased` 里算一行。
  - 要留下这一行的，等新引擎的擦除：它按列清，只清被擦的那个人的列，行与另一个人的列都留着。
  - 在那之前，应用可以把两个人的个人数据分到各自的行里，擦除时只删他自己的那一行。
  - 另一个人的大对象也随行放开，没有别的行引用的，提交之后一起删掉（第 9.2 节）。要留的，先读出来存到别处。
- 由这些行算出的计数与合计会跟着减，以前假名化不减。

订阅 `Update` 的 `OutboxSpec`，以前假名化时会给下游再发一条换过名的消息，看起来像一次业务更新；现在不给被擦的行发消息；别的行因为计数、合计变了，订阅它们的照样发。要让下游知道这次擦除的，在擦除返回之后由应用自己通知。

以前假名化过的行照旧留着，不用处理。要删的，再用原来的主体号 `Erase` 一次。当时连主体号那一列也标了 `Pii` 的，那一列已经是假名，这样找不到，由应用按行的 id 自己删。**不要拿假名作主体号去擦**：假名常是同一段固定的文字，用过它的人会一起被删，文字里提到这个词的别人的事件行与待发消息也会被删，找不回来。可空的自定义类型列（例如向量）里，假名化写进去的是文字，不是空（OOS-86），读它的代码会解不开，要改成空。

### 9.2 大对象存储

**长内容先随事务存进库，提交之后才交给外部存储。** 以前在事务里就交出去，回滚之后内容留在存储里，没有人找得到。现在内容与引用它的行一起提交、一起撤回；提交之后立刻上传，传完库里的那一份就清掉。上传不成的留在库里，之后再传，这期间照样读得到。**写入因此不再依赖外部存储**：存储停着，写入照常成功。

**不再有行引用的内容，会从外部存储删掉。** 删行、级联、保留期、换成别的值、擦除、计算重写，都一样。待删的名单与那次写入在同一个事务里落库；删之前先查还有没有别的行引用它，有就不删。以前只有擦除会删，名单只在内存里，存储一时不通就永远留下；内容相同的两行共用一个地址，擦除一个人会删掉另一个人还在用的内容。

要做的：

- **声明过 `ExternalBlobRef` 的库要迁移一次。** 清单现在记着哪些列会存到库外，旧清单里没有，所以 `setup` 报 `ManifestMismatch`。用 `generate_migration_diff` 与 `migrate` 迁移一次，没有要给的决定（0 个），数据不动。没有声明过的不受影响。
- **要有人定时做后台那一步。** 用 `ManagedWorker` 的，`tick_once` 已经包括，报告在 `external_blobs` 与 `external_blob_errors` 里；有队列没有记过、查不成，因而一律不删时，原因也在 `external_blob_errors` 里。没有工人的，定时调用 `Controller::maintain_external_blobs()`，它返回上传了几个、删了几个、还剩几个、哪些没办成。`ManagedWorker` 每轮最多办 100 个，`external_blobs.left` 是还剩的；一次删了很多行的，要几轮才办完，等不及的自己多调用几次，或给 `batch_size`。不调用的：普通删行留下的内容一直不删，上传失败的内容一直留在库里。擦除不等后台：提交之后立刻删，删不掉的才留给后台。
- **用 `MigrationEngine` 的，附着时现在查框架自己的表齐不齐。** 缺了表或列，`setup` 报 `SchemaSuperset`，写明要执行的建表语句，照着执行一次再附着；附着不替你建。以前不查，用到时才失败。会碰到的是由旧版本迁移出来的库：旧版本的迁移不建 `_DispatchIdempotency_`，建的 `_RealDictionary_` 只有三列。`_ExternalBlob_`、`_ExternalBlobPlace_` 只有声明了大对象、或给了大对象存储的才要求。schema 声明了异步计算的，它的任务表也要在（改了名的先改名，见第 1.4 节）。声明了大对象、或给了大对象存储的，库里已有而没有记过的队列表也算缺，错误里一并写明补记的语句，照着执行一次就补齐。补基线也这样查。真正执行了改动的 `migrate` 会把这些补齐。
- **排队的条目里还有引用的，内容留着**，直到条目办完；死信也算，因为它还可能重发。发件箱、计时器、外部过程、异步计算的表，都在建表时记进库里：哪几列会有引用，哪些状态算办完。所以做后台那一步的控制器不必挂上这些引擎，它的 schema 不声明它们也一样，不会误删。
- **自己另有队列、把引用存在里面的，要告诉框架**，否则条目没办完，内容就可能删了。队列是库里的一张表、状态在 `status` 列的，建表时一并执行 `external_blob_queue_statements(dialect, 表, 列, finished=办完的状态)`，此后哪个进程来删都查得到。视图也可以。其中一条语句读一次这张表的 `status` 与这几列，表名、列名写错的当场报错，什么也不记，所以要放在建表之后。查找只看地址末尾的 32 位十六进制数字，斜杠、前缀写成什么样都认得；数字本身要照原样写。记过的表后来不在了，不当成条目已办完：一律不删，`queues_not_known` 写明怎么办。**表改了名的，先对新表名执行 `external_blob_queue_statements`，再执行写明的那条 `DELETE`**；次序反了，中间做的那一步会把没办完的条目引用的内容删掉。表不会回来了的，直接执行 `DELETE`。存引用的列改了名、删了的也一样：先对现在的列执行 `external_blob_queue_statements`，再执行写明的、只去掉旧列那一行的 `DELETE`；应用自己的队列不用删表。PostgreSQL 上等锁超时会让那一轮整个失败，什么也不删，下一轮照常。状态列与存引用的列都要是文字（`TEXT`）：PostgreSQL 上的 `JSONB`、枚举，SQLite 上存成字节的，查不了，那时一律不删，`queues_not_known` 写明是哪张表、为什么，上传照常。状态为空的条目算没办完。别的队列，实现 `RuntimeHook::external_blobs_in_use`；它只在登记了这个钩子的控制器上算数，做后台那一步的控制器都要登记。
- **旧库里的队列表要补记一次。** 旧版本建的表没有记过。后台那一步认得出它们（`_Outbox_`、`_ScheduledTrigger_`，以及列是异步任务表的那几列的表，不管叫什么），没有记过、少记了会有引用的列，或记的列与表对不上时，不再有行引用的内容一律不删，`ExternalBlobReport::queues_not_known` 写明是哪张表；上传与擦除照常。补法：挂着那种引擎 `setup()` 一次；用 `MigrationEngine` 附着到已有清单的库时 `setup` 不写库，没有记过的会以 `SchemaSuperset` 拒绝附着，照错误里的语句执行一次即可，也可以自己对那张表执行 `queue_note_statements(dialect, 表名)`；真正执行了改动的 `migrate` 会顺带记下库里所有的队列表，schema 不再声明的也记。表里缺了会有引用的列的，是别的版本建的表，`setup` 不会加列，到补记那一步当场报错：条目办完之后删掉这张表，再 `setup`。
- **自己执行 `compile_outbox_ddl`、`compile_scheduled_trigger_ddl` 建表的**，改用 `outbox_setup_statements`、`scheduled_trigger_setup_statements`：同样的建表语句，加上把这张表记进库里的那一条。引擎的 `setup` 与迁移已经改了。
- **死信要定时清理**：用 `OutboxEngine::cleanup_terminal_entries`（默认只清已确认的，死信要写明 `statuses=[DeadLetter]`）与 `ScheduledTriggerEngine::cleanup_terminal_triggers`。不清理的，它引用的内容一直留着。
- **擦除不等排队的条目。** 擦除放开的内容，只要没有别的行引用就删，条目与死信里还有引用也删。处理函数到时用 `read_external_blob` 读，得到 `ExternalBlobReadError::NotFound`：内容已经删了，重试也不会有，照「已删除」处理并确认条目，不要当作空内容，也不要报错让它重试到底。
- **擦除当场整表扫描一次**，查还有没有别的行引用它放开的内容，再删。表里有一百万个引用时是 0.1 到 1.3 秒（见下表），算在 `erase_subject` 与会擦除的派发的时间里，在提交之后。
- **没办成的写明了原因**：`ExternalBlobFailure.message` 是错误的种类加存储自己说的话，例如 `InvalidRecord: the store is away`；其中恰好是那份内容的，换成 `[REDACTED]`。存储只说出内容的一部分时认不出来，自己实现的存储不要把内容写进错误。
- **带幂等键的派发存下的结果不算引用。** 结果里带着引用的，原来那一行删了、内容也删了之后，重放得到的还是那段描述，去读报 `NotFound`。
- **自己实现 `ExternalBlobStore` 的，改 `put` 的签名。** `put` 与 `delete` 都可能对同一个地址再来一次：同一个地址再 `put` 时内容相同；`delete` 不在的地址不算错，返回 `false`。它们在事务之外调用。
- **地址变了**：以前是内容的摘要，现在是随机的，看不出内容，也不再去重。摘要仍在描述符的 `sha256` 里。拿地址比较内容是否相同的，改比 `sha256`。
- **引用只能写进声明了 `ExternalBlobRef` 的列。** 把读回来的描述符写进普通列、JSON 列或全局字典，报 `InvalidRecord`；声明里看得出要把这种列原样抄进普通列的，编译不过，两边都声明才行（第 7 节）；回调给出的，写入时报 `InvalidRecord`。要抄的是内容本身的，先用 `read_external_blob` 读出来。应用自己拼的、库里没有的引用，也报 `InvalidRecord`；正在删除的，报 `RetryableConflict`，派发会自动重试。读已提交之下还有一种：读到引用之后、写副本之前，那一行与内容都已经删完，报的也是 `InvalidRecord`，不自动重试，因为登记里已经没有它，与应用自己拼的分不出来。重新读那一行，它已经不在或换了值；要避开的，读的时候锁住那一行。
- **引用只能是整个值，不能套在别的东西里。** 声明过的列与载荷项，值恰好是一个描述符的照收，存成框架自己的写法：写进去的若有多余空格、`\/` 或 `\u002f`，读回来与写进去的文字不同，内容相同。描述符套在对象、数组、另一段 JSON 文字里，或前后有别的字的，一律报 `InvalidRecord`；没有声明的列、字典、载荷项也报，不管引用写成什么样。以前这些有的照存，删了原来那一行，内容就没了。一行要引用几份内容的，用几个列，或另立一个实体。
- **异步任务的输入与结果、计时器的载荷里，引用可以套着，但 URI 要照读到的原样写**，带 `\/`、`\u002f` 的报 `InvalidRecord`。自己用 SQL 往任务表写结果的工人，不经这道检查：有些语言的 JSON 库默认把 `/` 写成 `\/`，要关掉。
- **`Bytes` 列里的引用，在发件箱、计时器、外部过程的载荷里，和 `encode_record_json` 给出的 JSON 里，都是描述符的文字**，与文本列一样；以前前者是一串数字，后者是十六进制。`decode_entity_fields_json` 等解码认得它。内容没有存到库外的，写法不变。
- **旧版本存进去的，自己找一遍**：在文本与 JSON 列里找含 `__axiom_blob_ref__` 而整个值不是描述符的行。旧地址的引用升级之后照样读得到，框架不会删它们的内容；要让框架管起来，读出原文，写进声明过的列。
- **引用从客户端的载荷进来的，要自己核这个人能不能碰它。** 内核只核它在登记里。拿到别人的引用、把它写进自己的行，就读得到那份内容。写入模型会补上这一条。
- **还没有提交的长内容，用上下文的 `read_external_blob` 读得到，用 `Controller::read_external_blob` 读不到。** 上下文的方法经它所在的事务读库；`Controller` 的在事务之外读，在 SQLite 上事务开着时报 `ConnectionBusy`。动作、业务事务与计算的上下文与它们别的读方法受一样的限制：已经结束的，或正在它的一次写里运行回调的，报 `Store(Driver(TransactionCapability(_)))`。
- **不再声明一列为 `ExternalBlobRef`**，要先用旧的 schema 把这一列里的引用换掉：把 `max_inline_bytes` 调大，重新写入原文。还有引用时，`migrate` 报 `InvalidApprovedDiff`，写明是哪一列。改这个声明算 schema 的改动，要迁移；只改 `max_inline_bytes` 不算。
- **遥测里不再有引用**：超过阈值的项写成 `{"__axiom_payload_large__":true,"sha256":…,"byte_length":…}`。以前为它存下的内容没有任何行引用，谁也找不到。
- 逐个字段构造 `SubjectErasureReport`、`ManagedWorkerTickReport` 与 `PropertyManifest` 的，分别加上 `external_blobs_left`、`external_blobs` 与 `external_blob_errors`、`external_blob`。
- **旧版本存下的内容，框架不会替你删。** 旧地址（`axiom-blob://sha256/…`）没有登记，照样读得到，但删行、擦除都不会带走它。擦除把它放开时，`external_blobs_left` 计入它，`post_commit_failures` 写出地址，由你自己去存储里删；内容相同的行共用一个旧地址，删之前先查还有没有别的行。整行读出来再写回去照常成功；抄进别的列报 `InvalidRecord`。写回时要在那张表里查一遍有没有这个旧地址，表大的会慢，重新写过原文的就不查了。能重建的库就重建；不能的，用新版本把原文重新写一遍，再自己清空旧的存储。

**代价**：长内容现在进出库各一次。每次写入（含提交之后交给存储）的毫秒数，九次的中位数，release 构建，外部存储在内存里，网络的时间另算；机器忙的时候会多出一倍：

| 内容 | SQLite native | SQLite js | PostgreSQL native | PostgreSQL js | 作比较：同样的内容写进普通列（SQLite native／js） | 同左（PostgreSQL native／js） |
|---|---|---|---|---|---|---|
| 1 KB | 1 | 2 | 5 | 6 | 0／1 | 1／1 |
| 1 MB | 7 | 36 | 23 | 69 | 2／3 | 5／6 |
| 10 MB | 73 | 249 | 189 | 770 | 16／13 | 37／47 |

后台删内容之前，要查还有没有行引用它，是整表扫描，一轮一次，每段文字只看一遍，几乎不随这一轮删几个增长。表里有一百万个引用时，删 1 个与删 100 个的一轮各要多少毫秒：

| 引用在哪里 | SQLite native | SQLite js | PostgreSQL native | PostgreSQL js |
|---|---|---|---|---|
| 声明了 `ExternalBlobRef` 的列 | 132／197 | 163／261 | 368／209 | 387／194 |
| 事件行的载荷 | 768／917 | 1124／1338 | 1206／565 | 1320／491 |

PostgreSQL 上删 1 个的那一轮先跑，表还没有进缓存，所以比后跑的删 100 个慢。SQLite 上这段时间里别的写入要等。没有要删的就不扫：同样的表旁边，写入一个新的大内容仍是 1 到 4 毫秒。

读内容时核对长度与 SHA-256，不符的报 `ContentMismatch`。描述符由框架自己算，应用写的存储不再给。旧版本里算法不同而存下的描述，读出来也报 `ContentMismatch`，要先按内容重算列里的描述。没有给大对象存储时自动用的 `InMemoryBlobStore` 只在进程里，重启之后内容就没有了；要留下内容的，构造时给自己的存储。

## 10. 新增、可以不管的

- 逐项匹配错误的代码要加：`IdempotencyErrorCode::PayloadMismatch`、`IdempotencyErrorCode::AlreadyDone`（第 3.3 节）、`ExternalBlobReadError::ContentMismatch(…)`、`RuntimeError::UnfinishedMigration(…)` 与 `RuntimeError::ManifestMismatch(…)`、`RuntimeError::UnfinishedWork(…)`、`MigrationError::UnfinishedWork(…)`、`MigrationDecisionRequirement::UnfinishedWork(…)`、`RuntimeError::UnclaimedRows(…)`、`MigrationError::UnclaimedLinks(…)`、`MigrationDecisionRequirement::UnclaimedLinks(…)`（第 8 节）、`RuntimeError::InsufficientIsolation`、`RuntimeError::AfterCommitFailed(operation~, failures~)` 与 `RuntimeError::RetentionIncomplete(report~, error~)`（第 6.2 节）、`RuntimeError::KeeperMissing(computation~, work~)`、`RuntimeError::UnknownHandlerName(kind~, name~, similar~)` 与 `RuntimeError::HandlersMissing(_)`（第 6.5 节）、`RuntimeError::SequenceExhausted(sequence~, scope~)`、`StorageError::OlderInternalState(key~, message~)`、`DriverError::ConnectionBusy(_)`（第 3.2 节）。
- 编译结果多了几个字段，供内核自己用：`InteractionExecutionPlan` 与 `EventSourceExecutionPlan` 的 `payload_secrets`，`CompiledSchemaPlan` 的 `secret_records`。逐个字段构造或匹配这三个类型的要加上；从 `Schema::compile` 取得的不用改。
- 带幂等键的派发存下的结果，现在只去掉机密列（第 6.4 节）。旧行里 JSON 第 9 层以下与机密列同名的键，以前没有抹去；已经存下的不会改，介意的删掉这些行。
- 十进制数放不下时，错误只写精度与列名，不再带出那个值：它可能由库里的机密值算出。
- 业务事务报出的错误里，事务已经知道的机密值都会抹去，以前有几种情形漏掉。动作给原子写的机密值，也同样从派发的错误里抹去。
- `ComputationTarget::host_columns` 给出一个目标写哪个记录的哪几列；全局值、`Entity`、`Relation` 没有。自己实现 `ComputationHandle` 的，可以实现 `needs_keeper`，说明这个计算要有人存计时器（`KeptWork::Timers`）还是异步任务（`KeptWork::AsyncTasks`），`setup` 就会核对；默认是 `None`。
- 读取策略用：`DataPolicy::read_modifier` 把 `modifier` 解成 `DataPolicyModifier`（排序是 `DataPolicyOrder`），写错时说明原因。
- 读关系用：`ERStorage::find_relations`、`find_relations_in_tx` 多了可选参数 `match_exp`、`query`、`modifier`，不给时与以前相同；`@storage.inline_link_key` 给出以外键存储的一条连接的键。
- 查询声明用：`Schema::untold_changes_of(名字)` 说明一个记录为什么不能被依赖（第 7.6 节），可以依赖时是 `None`；`ComputationBinding::computation_id`、`Schema::accepts_manual_value`、`canonical_target_properties`、`ComputationContext::declared_sequence`。
- 读方法的参数类型多了取副本的方法 `detached`：`MatchExp`、`AttributeQuery`、`Modifier`、`OrderBy`、`AggregateRequest`、`EquiJoinLookupSpec` 与 `DispatchOptions`。内核在调用开始时用它，应用不必自己调用。
- 其余新增的公开类型与函数（`Schema::entity_tables`、`Relation::ends`、`RelationEnd`、`ComputationOwner`、`ComputationWriteRequest`、`InternalStateFamily`、`task_table_collision`、`table_name_key`、`Relation::has_join_table` 等）供 axiom 的各个包之间使用，应用不需要。
- `DatabaseCatalog` 多了一个私有字段，不能再直接写出它的值；用 `introspect_database_catalog` 取得。

## 11. 前提与已知限度

**编译好的 schema 不能再改动。** 「内核只写声明过的目标」以内核读到的那份 schema 为准。内核用的就是交给它的那一份，`ctx.schema()` 与 `storage.schema` 交出的也是它；它和声明里的列表现在都是 `ReadOnlyArray`，JSON 是只读的 `JsonLiteral`，构造函数收下普通数组与 JSON 时取副本。所以下表里的改动，直接改写的编译不过，改自己留着的数组、`Map`、JSON 或改自己的副本，内核都照声明的做（两库、native 与 js，`src/schema_handed_out_changed_test.mbt` 与 `src/schema_given_arrays_changed_test.mbt`）。声明的写法因此有几处要改，见第 7.2 节。

**管不到的是应用自己的函数。** schema 里只有数据，凡是写函数的地方，声明只写名字，函数另外登记：条件与策略的处理器、动作、副作用、计算的回调与工厂、异步定义的 `compute` 与 `async_return`、自定义属性类型的编解码。所以下面几件事，「编译之后不能再改」都不保证：

- 函数里读了会变的东西（应用的变量、缓存、开关），它的回答就跟着变。例如条件处理器查一个应用自己的名单，往名单里加一个人，这个人就被放行。要由内核保证的规则，写成声明里的条件（`predicate`），不要写在处理器里。
- 同一个名字再登记一次，`register_condition`、`register_policy_condition`、`register_action` 与 `ComputationCallbacks` 的登记函数以后一个为准。登记在启动时做完，之后不要再做。
- `Controller::register_record_mutation_side_effect` 登记的副作用不在 schema 里，随时能加。

**故意绕过类型系统的也不在保证之内。** 应用自己声明 `%identity` 一类的内建，把 `ReadOnlyArray` 强转成可变的 `FixedArray`，就能改到内核用的那一份，编译器不拦。

到 `79a9b9ce` 为止的版本没有这一条（OOS-09），那时改了的后果是：

| 编译之后改了什么 | 到 `79a9b9ce` 为止的后果 |
|---|---|
| 自己绑定的 `spec`，换成别的绑定的序列 | 同一次运行里就能改那个序列的计数器 |
| 自己绑定的 `target`，改成别的实体 | 当时与下一次派发都拒绝；`Controller::reset_scheduler()` 之后接受，行写进那个实体 |
| 互换两个实体的名字 | 没有影响，行仍写进原来的表 |
| 给别的实体的列加 `NowMs` 默认值 | 内核给新行填上这一列 |
| 加一个指向别的实体的 `RecordStateMachine` 绑定 | 新行的这一列写入初始状态 |
| 给别的实体加 `retention` | 调 `maintain_entity_retention()` 时删掉它的行 |
| 清空 `policy_bindings` | 原来拒绝的受保护交互被放行 |
| 往准入条件 `In` 的名单里加一个值（只要留着写声明时的那个数组） | 原来拒绝的调用者被放行 |
| 清空 `side_effects` | 副作用不再运行 |
| 交互计划的 `persist_interaction_event` 改成 `false` | 照常写，不留事件行 |
| 交互计划的 `execution_mode` 改成 `ReadOnlyQuery` | `dispatch` 正常返回，动作的写没有落库 |
| 登记过的异步定义的 `data_dep_sources` 或 `watched_properties` | 该排的任务不排 |

其它限度：

- **约束写在视图上不起作用，也不报错**（OOS-131）。`UniqueConstraint`、`CheckConstraint`、`NonNullConstraint` 声明在过滤实体或过滤关系上，编译通过，违反它的行照样写得进去。**不要以为它们在生效**：声明在基表上；只想约束视图里的行的，在基表上写 `CheckConstraint`，表达式是「不满足视图的条件，或满足约束」；只在视图里唯一的，在基表上写带 `where_clause` 的 `UniqueConstraint`，条件与视图的相同。`IndexSpec(unique=true)` 写在视图上则相反，管的是整张基表，视图之外的行重复也拒绝。以前也是这样。
- 触发器与外部过程写的、删的行，不通知 `RecordMutationSideEffect`（OOS-132）；动作写的才通知。要跟着做的，用 `OutboxSpec`，它两种都收得到。以前也是这样。
- 还有几种写了不起作用而编译通过的（OOS-133）：不是 `Get` 的交互上的 `Data.policy`；既没有目标又没有补丁的 `ScheduledTriggerSpec`；`trigger_match` 里拿不存在的交互名来比较；没有任何依赖的 `Custom`；目标是实体或关系、没有一个状态给出 `compute_value_name` 的 `StateMachine`。
- 钩子收到的事务连接与 driver、应用自己建的 driver，都能执行任意 SQL，内核管不住（OOS-03、OOS-05）。迁移处理器交回什么值，内核也不核对依据（OOS-02）。
- `dispatch_event_source` 不经准入条件、策略与载荷校验，调用之前自己核对（OOS-01）；只拒绝读不懂的实体与关系（第 6.4 节）。
- 发件箱与外部过程的条件里写引用路径（`owner.active`），那一行改了不会重新判断，也不报错（OOS-123，第 7.6 节）。
- 关系的一端声明为过滤实体时，那一端离开视图之后，读这条关系仍交回它的连接（OOS-105）。
- **迁移给合并实体的 `common_properties` 加一个带默认值的属性，已有的行不补值，也不报错**（OOS-156）：读出来是空，声明为 `nullable=false` 的也一样；新建的行有默认值。改成把这个属性写在**每个输入**上，类型与默认值相同，已有的行就都有值；`common_properties` 上同时写着也可以。只写在一个输入上的，别的输入的行仍是空。见 `src/migration/default_on_each_input_wbtest.mbt`。以前也是这样。
- 没有挂迁移钩子的 `Controller::setup` 不留清单，库里已经有同名的表就直接用它，不核对是谁的，也不核对关系的唯一索引建成了没有；挂了的会核对（第 8 节）。
- 有些计算，迁移重算不了：`KeyedProjection`，以及目标是实体或关系的 `Custom`。换了它们的 `version`，`migrate` 报 `UnrebuildableComputation`，给了 `event_rebuild` 处理器也一样；库不变，但这次迁移整个做不成。所以不要给它们换 `version`。回调的写法要变时，迁移里选 `Unchanged` 或 `StateOnly`，已有的行不变，此后的事件按新写法算；已有的行也要变的，另声明一个目标不同的计算（OOS-31）。
- SQLite 上，迁移重建一张表时，schema 之外的东西要么原样留下，要么在动手之前拒绝，见第 8 节。以前的版本已经丢掉的，要从备份取。
- 运行时一个事件只重算一个来源。两个来源的 `Transform` 先后更新、各自换成对方的行时，会少一行；目标有 `identity` 而一个来源改了自然键时，报 `cannot mutate immutable identity property`（OOS-82）。给它一个新的 `version` 迁移一次会重新对齐。
- 以前的版本上，放弃过一次已经换了列类型的迁移的，库里的数可能已经是错的（SQLite 上换成 `Decimal` 时 `7` 成了 `700`），运行记录也没有了，框架认不出来，要从备份恢复（OOS-93，第 8 节）。
- PostgreSQL 上标着 `INVALID` 的索引（例如 `CREATE INDEX CONCURRENTLY` 中途失败留下的），`setup` 与迁移都当作有。
- 库迁移之后仍在运行的旧控制器不会被挡住（OOS-27）。它按旧声明再写进的发件与计时器，要到下一次 `setup` 才报出来。
- 去掉一个异步计算时，它没有做完的任务迁移不提（OOS-121 里没有做的一种）。
- `setup` 查不出工人已经领走、没有行在等的外部过程：旧声明的样子已经不在了。迁移时查得出。
- 同一进程对同一个文件只开一个 `SqliteDriver`。开两个时，一个有事务开着，另一个开始事务或写入会停住整个线程约 5 秒，然后报 `RetryableConflict`（OOS-72）。
- 机密值在下面几处仍会原样出现：条件、策略、动作、`after_dispatch`、审计、业务事务、提交后处理函数与副作用用 `aggregate` 读到的，与按机密列排序的分页游标里的，又写进错误的（OOS-40、OOS-44；读到的行，包括 `find_relations` 读到的关系自己的列，都会去掉，见第 6.3 节）；处理函数不经它收到的上下文、直接用 `Controller` 的读方法（`read_external_blob` 也是）读到，又写进错误的；动作或计算把它写进普通列、`after_dispatch` 换个名字交回的（OOS-41、OOS-87、OOS-129；第 6.4 节）；`before_commit` 钩子自己用事务连接读到的，`on_tasks_deleted` 用 `ctx.tx`、`ctx.storage` 读到的，又写进错误的；机密的大对象超过 65536 字节，只把其中一段写进错误的，或内容是二进制的；迁移的生成器与处理器自己写进错误的，以及数据库报给执行迁移的一方的错误。

句末括注的 `OOS-` 编号见 [`write-surface-closure-review.md`](write-surface-closure-review.md)。
