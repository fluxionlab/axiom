# What a declaration promises to be asked when the application is opened was asked of nobody

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check, model, plan, read
lanes: wbtest, pg
status: closed
fix-commit: 722ad0fd789ee6b31be1d3ad5737149192a2151d
```

## Escaped defect

- 症状：声明的说明里写着「不能这样写」或「打开时会说」，照样写了，应用照常打开。
  1. 派生列或行的检查用了设置。换一个设置再打开，已经存下的合计不重算，检查过的行也不再满足检查，没有任何提示；
  2. 派生列没有任何地方计算它。第一次读到那一行才中止；
  3. 写了不存在的时区。用到它的派发每次都中止；写在行的检查里，连一行也放不进去；
  4. JSON 常量写不成 JSON（NaN、半个代理对、层数太深）。常量变成空值，派发每次中止，报的是「这一列会是空的」，看不出原因。
- 证据：第 1 种在 SQLite 与 PostgreSQL 上都跑过：设置为 9 时合计是 1，改成 3 再打开仍是 1，按 3 应当是 0；检查「小于设置」的行存着 5，也还在。其余几种在 SQLite 上跑过。
- 影响：第 1 种悄悄留下错的数，其余几种把一个写声明时就能知道的错留到用户那里。
- 层：打开时的检查（`src/internal/check`）。
- 根因：说明与检查分开写，没有东西核对说明里许诺的检查真的在。
- 修复（前两种在 `caa030b1`，后两种在 `722ad0fd`）：四条检查，各一个文件：`by_setting.mbt`（后来并进 `own_row.mbt`）、`not_computed.mbt`、`zone_named.mbt`、`json_written.mbt`。后两条看的是 `all_written` 收到的全部表达式，所以写在规则、检查、派生列、查询、策略里都一样。JSON 常量把写不成的原因与它的样子一起留在计划里，拒绝时说得出是哪一处的哪个常量。
- 最近的现有测试：`without any one of the checks …`，它从检查出发，核对每条检查都有例子，看不到一条没有写出来的检查。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/checks a5cc1534 'without any one of the checks*'` → `green`。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：打开时拒绝的例子已经有一族，说明里许诺过的这几种不在其中。普查从说明的句子出发，不从已有的检查出发；句子不能由程序收集，所以逐句人工核对了一遍，结果如下。
- 类别普查（声明与计划的说明里每一句「打开时会查」「会拒绝」「必须先说明」，逐句用小例子打开一次）：

  | 说明在哪里 | 状态 |
  |---|---|
  | `Setting::now`：派生列、行的检查 | added：`count_by_a_setting`、`count_by_a_named_setting`、`last_by_a_setting`、`order_by_a_setting`、`check_by_a_setting`。这里只补了「写在哪里」；凭的是设置以外的、或经过 `is_live` 的，另记：`2026-12-26-what-is-kept-went-by-more-than-its-own-row.md` |
  | `Setting::now`：键 | 键只由列组成，写不出表达式，说明改去这一句 |
  | 派生列由谁计算（说明没有许诺，普查时看到） | added：`not_computed` |
  | `zone`：没有这个时区 | added：`zone_in_a_rule`、`zone_in_a_check`、`zone_in_a_count`、`zone_in_a_query`、`zone_in_a_policy` |
  | JSON 常量 | added：`json_of_no_number`、`json_of_half_a_letter`、`json_too_deep` |
  | `Field::written_once` | 另记：`2026-12-26-what-is-written-once-was-written-twice.md` |
  | 查询交出的列每条策略都给看 | 另记：`2026-12-26-a-query-told-what-its-policies-do-not-show.md` |
  | `Condition`、`Raw`：过滤多行只能问存着的列 | 说明过时，删去。用计数、现查的列、沿引用的条件过滤都对：`gone_through_wbtest.mbt` 让两个连接各停在中间一次，结果总是某一种先后 |
  | `each` 的 `door`：同一次派发里锚点也被改时必须说明 | 说明改准：不写就是以后还可以进。先后同上一行 |
  | 外部过程的 `late`：别的规则会带走这一行时必须说明 | 说明改准：不写就留给人看。`an answer that comes when the row has gone on, and nobody has said what for, …` 在两种数据库上证明那一行不变、待处理里多一条 |
  | 重发时可以交还哪些列（`may_replay`） | 没有人调用，删去。重发时逐列按此刻的策略判断，有一列不给看就只交回 id |
  | 按键找行用的是键、个人数据说明是谁的、会变的登录者说明何时不再算数、用到的实体在模块里、摘要不写进查询、等待的查询至多一行、设置与摘要的键给了值 | covered：都拒绝 |

- 例子自己也有写错的：14 个派生列没有人计算。9 个补上计算、改成普通列或删去；5 个的应用本来就该拒绝，只多列一句拒绝的话。
- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/checks a5cc1534 'each is opened*'` → `red [test-failure]`，上表 `added` 的例子都打开了；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/checks/promised_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
