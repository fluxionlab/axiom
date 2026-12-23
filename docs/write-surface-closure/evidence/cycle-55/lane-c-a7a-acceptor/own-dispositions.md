# 独立裁定 · 批次 A7 第一部分，20 行

验收者 `claude-opus-5-6`。写这份文件之前没有打开 20 行的依据、`classified.d/c55-a7a.py`、提案与工作者的证据。

- 代码读 `8efac751`（`src/` 与分支顶端相同）。
- 行名取自起点 `dfa32b9e` 的 `population.md`，只取编号、来源、符号、位置四栏。
- 已读的别的材料：设计、账本、A5 第一部分的验收记录、已锁定行 AD-001、AD-004、HX-122、SC-001、SC-005、SC-007。
- 看过 `git diff --stat` 与提交标题。标题 `92008831` 写着「SC-028 的一句漏了用能力登记的 handle」。

## 先查设计点名

按行号与符号名检索设计：20 行都没有被点名删除、改为私有或加闸。

- D-11 (iv)「同类」点名 SC-018、SC-019：逐个列出参与决定写入对象的参数，各写明有没有对照。
- D-11 (ii) 把 `Scheduler` 的两个读计数方法列在 F-15 的清单里，所以 SC-041、SC-042 是人口成员，B (5) 的「非人口成员」用不上。主 agent 的那一条与设计相符。
- 「转发行」一条：SC-032 至 SC-036 只转给 SC-022、SC-025、SC-023、SC-024、SC-028，两边都在 M-04 末。

## 逐行

| 行 | 归类 | 处置 | 前提 | 主要理由 |
|---|---|---|---|---|
| SC-018 | 由声明驱动的框架写 | 不关闭 | 无 | 造内建 handle，自己不写。handle 的写都以上下文属主问规则；属主取自绑定。`join_key`、`auto_create_host` 在这个入口上没有 |
| SC-019 | 同上 | 不关闭 | 无 | 同上，另把绑定的 `join_key`、`auto_create_host` 交给 handle；建宿主行时规则按 schema 的绑定重读这两项 |
| SC-020 | 同上 | 不关闭 | 无 | 按种类取旧式工厂，调它，把结果原样交回，不固定目标与 id；要让内核运行它仍须经声明登记或带能力。非测试源码里没有调用 |
| SC-021 | 同上 | 不关闭 | 无 | 先取声明的副本，调工厂，读一次目标，对照后固定目标与 id |
| SC-022 至 SC-025 | 同上 | 不关闭 | 无 | 把应用的工厂存进注册表的四张表之一；工厂只在解析绑定时被调，结果由 SC-021 对照 |
| SC-027 | 同上 | 不关闭 | 无 | 交回直接登记的 handle 的数组副本，元素是登记时的原对象，没有固定过 |
| SC-028 | 同上 | 不关闭 | 无 | 合并登记的与工厂造的，逐个固定。三种：经声明登记的取绑定的目标与 id；带能力登记的取自报目标，id 有绑定时取绑定的；工厂造的经 SC-021 |
| SC-032 至 SC-035 | 同上 | 不关闭 | 无 | 转给 SC-022、SC-025、SC-023、SC-024，另把调度器标为要重建 |
| SC-036 | 同上 | 不关闭 | 无 | 用控制器自己的 schema 转给 SC-028 |
| SC-039、SC-040 | 同上 | 不关闭 | 无 | 函数类型的别名：工厂的签名。返回值是 handle |
| SC-041、SC-042 | 同上（AD-004 的写法） | 不关闭 | 无 | 只交回个数、id 的数组副本。归类按这些 id 所指的计算做的写。模块之外能拿到 `Scheduler`：`Controller::initialize_scheduler_only` 不带能力就交回它 |
| HX-088 | 同上 | 不关闭 | 无 | 交出发件箱引擎。它剩下的写是 TR-025 至 TR-034，十行都已裁为这一类；driver 与事务由调用方给（OOS-05、OOS-03） |

## SC-018、SC-019 的参数，自己列的一遍

「规则」是 `authorize_computation_write`（`src/runtime/write_authorization.mbt:170`）。

| 参数 | 决定什么 | 对照 |
|---|---|---|
| `target` | 写哪个记录、哪几列、哪个全局键 | 固定时与绑定对照（`src/runtime/protocol.mbt:1773`、`:1776`、`:2030`）；写时规则按属主的目标判 |
| `id` | 内部状态与计时器归谁 | 固定成绑定的 id（`:1789`、`:2039`） |
| `join_key`，或 Min、Max、LatestBy 的 `spec.join_key` | 建宿主行时的键列；此外选重算哪些宿主行 | 键列由规则按绑定对照（`write_authorization.mbt:267`–`:301`）；选行不对照，行都在目标记录里 |
| `auto_create_host` | 建不建宿主行 | 规则只看绑定的（`:270`） |
| 聚合的 `record_name`、`property_name`、`match_exp`、取值字段 | 哪些宿主行重算、写什么值 | 不对照，行与列不出目标 |
| `StateMachine` 的转移目标路径、`compute_target_name`、`compute_value_name` | 哪一行；回调经上下文写什么 | 行不对照；回调的写过规则 |
| `Transform` 的 `track`、`callback_name` | 建哪些行、交回哪些列 | 每列过规则；实体或关系名取自 `target` |
| `Lookup` 的 `projections` | 补丁的列 | 每列过规则 |
| `KeyedProjection` 的 `key_properties` | 按哪几列找行、写哪几列 | 不与绑定的比较；键列与其余列一起过规则，只能是目标实体自己的、没有别的声明拥有的、不是外键的列 |
| `RecordStateMachine` 的 `state_property`、`version_property`、`patch_fields`、回调的补丁 | 写哪几列 | 过规则；造 handle 时另有自己的检查 |
| `RecordStateMachine` 的 `owned_properties`、`fence_property`、`target_lookup_key` | 类型与读取；自己的拒绝；哪一行 | 不对照，不加宽可写的列 |
| `ScopedSequence` 的 `name`、`scope` | 计数器的名字与分组 | 名字取绑定声明的（`:77`–`:87`）；分组只在这个名字之内 |
| `RealTime` 的 `callback_name`、`next_recompute_name` | 值与到期时间 | 计时器的归属取属主 |
| `Custom` 的 `name`、`async_config` 等 | 哪组回调、交回异步与否 | 回调的写过规则 |
| `schema`、`tracer`、`callbacks` | 表的对应关系与类型、计数、应用的代码 | `schema` 不与控制器的核对（OOS-46），写到哪个对象不受影响 |

`KeyedProjection` 交一个与声明不同的 `key_properties`：读码判断写不出目标之外，能写到目标实体里声明没有点名的、也没有主人的列。用探针证实。

## 孪生行

- SC-022 与 SC-023、SC-024、SC-025：同一操作，差在存进哪张表；优先次序不同，次序可以不写。
- SC-032 与 SC-033、SC-034、SC-035：同上，差在转给哪一行。
- SC-039 与 SC-040；SC-041 与 SC-042：各差一个参数或一个返回值，成不成组看依据的文字。
