# 运行期复评 c16 · 核验记录

运行的树：本分支 `8406973` 的干净克隆，放在评审会话的临时目录，用完删除。`src/` 与 `0a81e35` 相同，即基线 `e225a67` 加 M-01 第 4 步的删除；D-03、D-04、D-11、D-12、D-13 都没有落地。探针只在 SQLite 上、`--target native` 运行：被测的都是写方法与存储层的代码路径，守卫是发 SQL 之前的内存检查，与方言无关。探针源码 `probes.mbt`（运行时放在 `src/` 下作根包黑盒测试，不入库），输出 `probes-output-native.txt`。

## 1. 先核对的事项

- **复评 c14 的三条预期**（第 16 圈验收者已核对）：第 1 条命中，第 2 条未命中，第 3 条命中。本次复核同意。复核的内容：`population.md` 中「未归类」299 行（`grep -E '^\| [A-Z]{2}-[0-9]+ ' population.md | awk -F'|' '$7 ~ /未归类/' | wc -l`）；`evidence/cycle-16/acceptance/03-verification.md` 第 1 节的 hunk 核对。
- **本圈的两条偏离**：
  - 工作者在重跑日志里隐去了处置计数一段，做法同第 5、6 步；验收者在克隆上照录，计数与第 14 圈相同。目的满足。
  - 验收者在提交独立裁定之前读了 `D` 上的 `population.md` 与提交标题。`D` 上的两栏是工作者开工前已锁定的行，标题只透露组名。目的满足。
- **第 16 圈验收者的两句结论被本次推翻**（第 4 节）：「已锁定的 TR-151 不受影响」，以及定向扫查中对 TR-152、TR-153「依据成立」的判断。两处都是双方一致的结论，所以工作者与验收者一致不等于正确。

## 2. N-21：`ensure_group_host_by_key`（TR-158）执行层面的事实

- **源码。** `src/runtime/protocol.mbt:767`–`:806`。守卫只要求 `active_owner` 是宿主实体上的某个 `Property`。键列 `key_properties` 与取值 `fields` 都由调用方给出，不对照绑定的 `auto_create_host` 或 `KeyEquiJoin`。随后 `ensure_entity_row_by_key_in_tx`（`src/runtime/row_insert.mbt:147`）在宿主实体里新建行。宿主实体按编译规则是具体的非派生实体（`src/core/compile.mbt:1436`–`:1500`）。设计 F-10 把它列为「在方法体开头校验所写对象是当前属主的目标」，与源码不符。
- **E1（应用自己的处理函数直接调用）。** 一条 `Custom` 绑定声明在普通事实实体 `PHost` 的单个属性 `tag` 上，没有 `auto_create_host`。它的处理函数调用 `ctx.ensure_group_host_by_key("PHost", ["k"], {k: "rogue-key", note: "rogue-note"})` 被接受，`PHost` 多出一行，`note` 列由调用方任选。对照：同一处理函数调用 `create_owned_entity("PHost", …)` 被 `DerivedFieldWriteForbidden` 拒绝。
- **E4（内建 handle 带着应用编造的绑定参数）。** 声明的绑定同样是 `PHost4.tag` 上的 `Custom`，没有 `auto_create_host`。应用为它注册的工厂调用公开的 `build_computation_handle_from_binding`，传入一条自己编造的绑定：`Count`、`KeyEquiJoin(k ← hk)`、`auto_create_host=true`，目标与声明相同。`Src4` 新建一行之后，`PHost4` 被建出 1 行（`k = "zzz"`）。对照：同一工厂、编造的绑定去掉 `auto_create_host`，0 行。
- **对落地之后的推断（读码，未执行）。** D-11 校验的是 handle 自报的 `target()` 落在声明之内；E4 里 handle 的目标等于声明的目标，所以 D-11 落地后这条路仍通。只给 TR-158 加闸也关不住 E4：内建的 `Count` 在 `computations` 包内调用它，能力在模块内铸造。这是 R-07 预登记的分支——`target()` 之外的自报值参与写入授权——的第一个实例。
- **结论。** TR-158 现在是一处不透明写：应用可以经它在普通事实实体里新建任意的行与列。按 P-4 补充结论二、五、七，它在本项关闭。要成立的不变量写进设计 D-11 (iv)。TR-158 归「内核跨包管道」并加闸：`auto_create_host` 只能声明在内建的分组聚合上，模块之外没有正当调用方，它因包边界而公开。加闸管模块之外，不变量管内核自己的调用。

## 3. 卡片 1：存储删除的级联可达（E2）

- **schema。** `Mirror` 是 `Custom` 实体绑定拥有的派生实体。普通事实实体 `Dep` 经 `MirrorDep`（一对多，`is_target_reliance=true`）依赖 `Mirror`。普通事实实体 `RefE` 经 `RefMirror`（多对一，外键在 `RefE` 上）引用 `Mirror`。`Schema::compile` 接受。
- **运行。** 计算经 `delete_owned_entity("Mirror", …)` 删掉它的行。之后 `Dep` 从 1 行变为 0 行，`MirrorDep` 1 条变 0 条，`RefMirror` 1 条变 0 条。`RefE` 的行还在，外键被置空。
- **结论。** 第 16 圈卡片 1 的「可达性没有执行验证」由此闭合：计算拥有的实体可以做 reliance 的源端，删除会删掉别的普通事实实体的行并改写其列。被波及的对象与变更种类由 schema 声明（关系的 reliance、基数与布局）静态确定，调用方只选根行。按 P-1 口径 (a) 仍是声明驱动，归类标签不变，写集须写出这些对象。它们是根行生命周期的后果，与经交互删除同一行的效果相同。编译器不对级联建模已登记为 OOS-06。

## 4. 新事实：实体属主经内联外键写别的关系（E3）

- **schema。** `Own` 是 `Custom` 实体绑定拥有的派生实体。两条多对一关系的外键都放在 `Own` 上：`OwnW` 没有任何计算绑定；`OwnW2` 是另一条 `Custom` 绑定的声明目标 `BindingTarget::Relation("OwnW2")`。`Schema::compile` 接受。
- **运行。** `Own` 的计算调用 `create_owned_entity("Own", {code, w: <W 的 id>})`，被接受，`OwnW` 多出 1 条连接。调用 `create_owned_entity("Own", {code, w2: <W 的 id>})`，同样被接受，`OwnW2` 多出 1 条连接，而 `OwnW2` 的声明写者是另一条计算。对照：只写 `code` 的一行不产生任何连接。
- **它为什么不同于第 3 节。** 级联里被波及的对象由 schema 选。这里写哪条关系、连到哪一行，由计算在补丁里任选，而所写关系不在属主的声明目标里。连接表布局下，同一个实体属主无法经实体补丁写这条关系的连接；只因为布局是内联外键，它就可以写。写入权限不应随物理布局而变。
- **已有结论足以定案，不需要新的范围判定。** `BindingTarget` 把关系作为独立的目标种类（`Entity`、`Relation`、`Property`、`Properties`、`Global`），关系的连接是 `Relation` 目标的对象。P-4 补充结论七定下：计算的输出只能改动它声明的目标，本项关闭。因此两种情形都越出声明目标，(b) 还破坏了 `OwnW2` 的唯一写者。按缺陷处理，先红后绿。
- **全树对照。** 在克隆上让 `create_owned_entity`、`update_owned_entity`、`upsert_owned_entity_by_key` 遇到补丁含宿主为该实体的内联外键属性时报错（`inline-fk-rejection-instrumentation.diff`），运行 `moon test --target native` 全量（含 PostgreSQL）：844 个测试全部通过，其中 840 个是既有测试，4 个是本次探针。被拒的只有 E3 的两次写（`inline-fk-rejection-full-native.txt`）。所以没有既有测试或内建计算依赖经实体补丁写内联外键。js 目标没有运行。
- **执行范围。** 只执行了 `create_owned_entity`。`update_owned_entity`、`upsert_owned_entity_by_key` 与 `SyncEntityRecords` 也会这样写，是读码推断，未执行：三者都把补丁或记录原样交给存储层，存储层按 `fk_property` 识别内联外键。D-13 (iv) 要求它们各交一条红测试。
- **受影响的已锁定行。** TR-151 `create_owned_entity`、TR-152 `update_owned_entity`、TR-153 `upsert_owned_entity_by_key` 的依据都写「列……都在该实体之内」，与事实不符。三行重开，标签不变，依据加一条前提（设计 D-13 (iv)）。

## 5. 同一机制的累计

所写对象宽于守卫或依据所指的对象。这一机制已经出现在：

- B-01 至 D-12 的属主自报，属主宽于声明；
- N-08 的硬删除豁免；
- N-16 的大对象存储；
- N-21 的 TR-158；
- 第 16 圈卡片 1 的级联，涉及 TR-154、TR-164；
- 本次 E3，涉及 TR-151 至 TR-153。

TR-164 从第 6 圈锁到第 16 圈。TR-151 至 TR-153 在第 16 圈由双方一致判为成立。逐行读方法体的做法在首验拦不住这一类，原因是每一行只读到它直接调用的存储方法名，存储方法另外写什么不在任何一行的视野里。

修正是结构性的：给存储写方法一次性派生「除点名的记录之外还写什么、由哪条声明或哪个调用方参数决定」，作为单一权威。保留行的写集引用它，已锁定的保留行据此定向扫查。写进设计第 6 节 M-02 第 7 步返工与契约 1 C 类。

## 6. 估算

见设计第 7 节。判断上限按第 6 节的预登记规则回到 12。M-02 已用第 6–17 圈共 12 圈。剩余按 12 个判断、30 行重估，另加返工与写集派生一步、退回两圈：27 圈。M-04 加 D-11 (iv) 与 D-13 (iv) 的红转绿一步，由 6 圈改为 8 圈。`C` 由 74 改为 84。
