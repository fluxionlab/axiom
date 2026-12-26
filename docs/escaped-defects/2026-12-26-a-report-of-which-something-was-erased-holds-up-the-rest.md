# 收下的消息里有一项后来被擦除，就一直办不成，还挡住后面的

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime
lanes: wbtest, pg
status: closed
fix-commit: 2e40ac95
```

## Escaped defect

- 症状：外部报来的消息先收下再办。消息里某一项是某人的个人数据（`held_by`），那个人在它办成之前被擦除，这一项从收件行里清掉。之后这条消息每次都以框架错误中止，隔一分钟再试，直到放弃；这期间收到得更晚的消息都不办，调用方得到 `kept_waiting`。那个人先被擦除、消息后到，也一样。两种数据库相同。
- 层：新引擎的派发（`src/internal/engine/payload.mbt`）。
- 根因：载荷的核对把「清掉了」当成「不是这个类型的值」。收下的消息是唯一会带着清掉的项进来的载荷，核对时没有区分。
- 最近的现有测试：`src/internal/outside/receive_wbtest.mbt` 的 `an answer that comes after somebody was erased is kept without what is his`。它的派发是替身，只记下交给它的内容，看不见真的派发会中止。
- 逃逸类别与子类：A4 失真替身。
- 补的覆盖：`src/internal/examples/writes/reported_of_guests_wbtest.mbt`，用公开接口与真的派发，两种数据库：先拒绝、再擦除、再试一次；擦除之后才到；其后的另一条照常办成。

## 类别普查

带着清掉的项进入派发的只有两处：

| 入口 | 状态 |
|---|---|
| 外部报来的消息（`Reported`） | covered |
| 外部过程的答复（`Completed`） | 派发不核对答复的类型，原来就照办；covered（同一个 `receive_wbtest` 用例） |

调用方直接派发的载荷带不进清掉的项，仍当作类型不对。

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 8940c428 '*report of*'` → `ESCAPE-PROOF: red [test-failure]`，3 条全部失败，两条红在 `"kept_waiting" != "too_early"`。（测试取自 `d0f40e51`）
- 同一命令在 `2e40ac95` 上，这两条通过；在 `9a8b9826` 上 → `ESCAPE-PROOF: green`。
