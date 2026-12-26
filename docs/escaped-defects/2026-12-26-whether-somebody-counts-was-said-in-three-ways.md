# 「某人还算不算数」有三份说法，规则、查询与本人来时答案不同

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: plan, engine, read
lanes: wbtest, pg, fuzz
status: closed
fix-commit: d070f051
```

## Escaped defect

- 症状：`Who::is_live` 替别人问「这个人还算不算数」，说明写着与他自己来时问的一样，包括 `only`。实际上：
  1. 规则里问，不问 `only`：不合条件的人仍判算数，规则走错分支、写错列，没有任何提示；
  2. 规则与查询里问，下面那一层声明了 `even_if_not_live` 放过的代码仍然算在内：他自己来能办成，别人问却说他不算数；放过的那一条如果要问登录凭证，启动检查 `C40` 按「放过的不算」放行，运行时却照样问，而替别人问时没有凭证，于是总是不算数。
- 证据：同一个人、同一种登录者，分别由他自己来、由规则问、由查询问，修复前八种情形里四种对不上，SQLite 与 PostgreSQL 相同。例如「只要其中一部分人，而他不是」：他自己来被拒绝（`weak`），规则写 `counts`，查询不给出这一行。
- 层：新引擎的计划（`src/internal/plan`）与读它的两处。
- 根因：算不算数的定义写了三份。`WhoPlan::counted_by`（锁与 `C40` 用）是对的：`live` 加 `only`，减去下面各层放过的代码；引擎的 `Eyes::is_live` 自己写了一份，只问 `live`；读库的 `Print::counts` 自己写了一份，不减放过的代码。
- 修法：`WhoPlan::counted_by_layer` 按层给出「哪一层、要问什么」，`counted_by` 是它的合并；引擎与读库都照它问，不再各写一份。本人来时问的是 `WhoPlan::asked`，下面各层与它是同一个函数。`WhoPlan::terms` 只留给拿锁与找列用，它是上界，多拿不会错。
- 最近的现有测试：
  - 规则一侧没有：`src/internal/engine` 的例子里没有带 `only` 或带 `even_if_not_live` 的 `is_live`；`src/internal/eval/eval_wbtest.mbt` 的替身自己也只问 `live`。
  - 查询一侧是 `src/internal/read/both_ways_wbtest.mbt` 的随机比对，修复前是绿的。
- 逃逸证明：用修复前的测试跑 `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/read 43b20121 'both ways*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：随机比对的参照模型 `Eye::counts` 与被测实现写着同一句「一律不放过」，而生成器从来不拿下面一层放过了什么、或只要一部分人的登录者去问 `is_live`，所以两边一起错也看不见。
- 要补的覆盖：
  - `src/internal/examples/writes/still_counts_wbtest.mbt`，只用公开接口，两种数据库：八种情形，每种都把「他自己来、规则问、查询问」放在一起比；
  - 随机比对：参照模型按层重写，生成器加进 `old_mate`（下面一层放过）与 `vip_mate`（下面一层只要一部分人）；把实现改回旧说法，两种数据库都变红；
  - `eval_wbtest` 的替身改用同一个定义。

## 类别普查

全仓说到「算不算数」要问什么的地方：

| 处 | 用什么 | 状态 |
|---|---|---|
| 规则里的 `is_live`（`engine/view.mbt`） | `counted_by_layer` | covered |
| 策略与查询里的 `is_live`（`read/caller.mbt`） | `counted_by_layer` | covered |
| 载荷「这一行是谁的」里再往下问的一层（`read/whose.mbt`） | `counted_by_layer` | 不适用：只决定要不要报「还不支持」 |
| 本人来时的准入，待处理清单的准入也走它（`read/caller.mbt`） | `asked` | covered |
| 启动检查 `C40`、载荷点名的行要拿的锁（`check/calling.mbt`、`plan/locks.mbt`） | `counted_by` | covered |
| 派发要拿的锁与外部过程要取的行（`locks/lines.mbt`、`locks/sets.mbt`、`eval/needed.mbt`） | `terms`，上界 | 不适用：多拿不改变答案 |
| 清单 | 只照声明写出 `live`、`only` 与放过的代码，不下结论 | 不适用 |
| 派发之前预见会读到什么（分层执行的那一份） | 由分层执行的改动改用 `counted_by_layer` | 同一批改动 |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 43b20121 'whether somebody counts*'` → `ESCAPE-PROOF: red [test-failure]`，四种情形对不上，两种数据库各四处。
- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/read 43b20121 'both ways*'` → `ESCAPE-PROOF: red [test-failure]`，两种数据库都是 `4 != 0`。
- 两条命令在修复提交上 → `ESCAPE-PROOF: green`。
