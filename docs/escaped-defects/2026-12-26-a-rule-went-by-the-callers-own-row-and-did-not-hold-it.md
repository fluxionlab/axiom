# A rule went by the caller's own row and did not hold it

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: locks, engine
lanes: wbtest, pg, concurrency, fuzz
status: closed
fix-commit: 146ab402fdc1aa3275db8abbbd5c47e7d10752f3
```

## Escaped defect

- 症状：交互的规则可以读来人自己那一行的列（`me[...]`），例如把他现在的名次写到别的行上。别人正在改这一列、还没有提交时，规则不等他，按改之前的值写下去，没有任何提示。
- 证据：`67938cb2` 上，PostgreSQL：另一个连接把名次从 1 改成 9 还没有提交，这时派发一次；派发没有等，写下的是 1，应为等到提交后写 9。
- 影响：凡是规则的宿主、条件、取值、键里读到来人自己那一行会变的列的声明。只读从不改的列的不受影响。
- 层：锁计划（`src/internal/locks/lines.mbt`）。
- 根因：来人那一行平时只为「不许删」而持有，这对资格核对是够的，因为谁要写资格所看的列，谁就拿最强的锁。锁计划把这句话也用在了规则上：规则读来人的列时不再加锁。规则读的列不一定是资格所看的，写它的人只拿一般的锁，两者并不互斥。
- 修复：`Sight` 里把「读来人自己的行」的缘由单独写出来（`his`）。只有问「他算不算数」时不加；规则、载荷的核对、`needs` 读到会变的列，都要共享锁。
- 最近的现有测试：`src/internal/engine/properties_rows_test.mbt` 的 `whichever lock the plan forgets, the dispatch says so and does nothing`；以及每次测试派发时「读了会变的列而没有持有这一行」的核对（`Work::look`）。
- 逃逸证明：随机检验 `whichever way a row, a set or a value is found*` 本来就会写出这种规则，在 `67938cb2` 上跑 60 个种子是绿的。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：测试里的核对只看有没有锁，不看强弱，为「不许删」而持有的行也算数。它因此认下了每一处同类的缺口。
- 测试体系的改动：读会变的列，至少要有共享锁；问一个集合，要持有它的锚行；按键查找，要持有这个键。写严以后，随机检验的第 12 个种子就报出了这一处，其余全部例子没有再报别的。同样的核对现在在正式运行里也做，缺了就带上锁从头再来。
- 类别普查（读来人自己那一行、或顺着它往下走的每一处）：

  | 处 | 拿什么锁 | 状态 |
  |---|---|---|
  | 他算不算数（`live`、`only`）所看的本行的列 | 不许删；写这些列的（含被它问到的合计、擦除）一律拿最强的锁 | covered：`what is held by the applications the write side was settled with`（逐条列出锁与强弱） |
  | 个人数据的列参与资格 | 共享 | covered：同上 |
  | 代谁行事所沿的引用 | 引用从不改，走到的行拿共享锁 | 不适用于本行，走到的行 covered |
  | 替别人问「他还算不算数」（`is_live`） | 共享，逐层 | covered：`whether somebody counts is the same, whoever asks: he himself, a rule, a query` |
  | 载荷点名的行是不是他的（`mine`、`fits`） | 会变的列拿共享锁 | covered：`whichever lock the plan forgets*` |
  | 载荷的 `checks`、`needs` | 共享 | covered：同上 |
  | 决策读来人自己的行 | 决策里没有来人的列，只能按编号去读，与读别的行一样，拿可以改的锁 | covered：同上 |
  | 查询与策略里读来人的列 | 不拿锁：只读，不写任何东西 | 不适用 |
  | 规则 | 不许删 | added：`postgres: what a rule asks of the caller's own row is held` |

- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/situations 67938cb2 'postgres: what a rule asks*'` → `ESCAPE-PROOF: red [test-failure]`，得到 `("1", "1")`，应为 `("", "9")`：没有等，写下的是旧值。在修复提交上 → `green`。
- 最小 schema 复现：`src/internal/examples/situations/own_row_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
