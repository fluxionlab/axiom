# 键交还的东西，动作只说「办完了」时丢掉了

```escaped-defect
issue: #63
tier: full
mechanism: error-classification
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 94aefd17782eafc61a8687ea1e96e698e9b53fa2
```

- 现象：键写了 `replays=true` 与 `gives_back=[..]`，同一件事再说一次应当交还那一行里的那几列。动作的结果写成 `done()` 时，`Done::given` 总是 None，没有任何提示。结果写成某个实体的状态时是对的。
- 根因：`given` 只带了格，没带是哪一行。门面靠结果那一行去认它属于哪个实体；`done()` 没有结果那一行，就当没有。
- 修复：`Outcome.given` 改为连同行号一起带（`(RowKey, Cells)?`），门面按这个行号认实体，不再借结果。同一结构里别的字段（生出的行、版本）本来就带行号。
- 最近的现有测试：`src/internal/engine/replay_test.mbt`：动作的结果都是那一行的状态，`done()` 一种没有。
- 逃逸类别与子类：B1 缺维度。缺的是动作的结果写成哪一种：`gives_back` 与 `done()` 各有例子，没有放在一起过。
- 类别整改：逐个看过 `Outcome` 与 `Done` 上从结果借实体的地方，只有这一处；并按程序列出声明用的函数与可选参数，没有派发过的补例子（`src/internal/examples/seldom`）。
- 新增测试：`src/internal/examples/writes/given_back_wbtest.mbt`，结果写成 `done()` 与写成状态并排各跑一遍，两种数据库。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes f263dff8 'a key hands back*'`，native 与 js 都是 red [test-failure]，SQLite 与 PostgreSQL 各红一条；修复提交上绿。
