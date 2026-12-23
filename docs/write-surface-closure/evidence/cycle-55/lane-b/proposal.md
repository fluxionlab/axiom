# 工作者提案（第 55 圈 B 路：机密值返工，与 H-3）

本文件是改动与验证的索引。`E/` 指本目录。起点 `aa2b533`。事实只在两条台账，本文件不重复：

- 第一组：`docs/escaped-defects/2026-12-23-secret-values-known-in-a-business-transaction.md`
- 第二组：`docs/escaped-defects/2026-12-20-business-transaction-dispatch-isolation.md`

| 组 | 提交 | 内容 |
|---|---|---|
| 一：机密值 | `1975d4b` | 红测试 |
| | `a5ecbc5` | 修复：事件里的机密值在一处登记；业务事务里的派发用事务的名单 |
| | `784c8fe` | 红测试：计算在失败的那一步里写的值 |
| | `99ab94f` | 修复：失败的传播把最后一步的事件交给调用方（`scheduler.mbt`，主 agent 同意后改） |
| 二：H-3 | `642ef32` | 红测试 |
| | `aecb16b` | 修复 |
| 二：N-116 (5) | `ace75ac` | `is_hard_deletion_truthy` 合成一处 |
| 登记 | 其后的提交 | 台账、证据、提案；不改 `src/` |

两组可以分开锁定。两组都改 `controller.mbt` 与 `business_transaction.mbt`，改动点不相交。

## 1. 第一组

**收在一处。** `Controller::with_attempt_events` 建一个事件数组交给一次尝试；尝试在任何一处失败，都由它登记数组里的机密值，再脱敏错误。`execute_dispatch_attempt_in_tx`（顶层与业务事务共用）与事件源的派发都用它，各出口自己的登记删去。以后新加的出口，只要事件进了这个数组，就不用再写什么；会随失败丢掉的事件（第 1 阶段一波、擦除、传播中失败的一步）改为失败时也进数组。

**派发列出之外、沿同一性质查出并修好的**：

1. 第 1 阶段后一个钩子失败时，前一个钩子返回的事件；
2. 事件源的派发，同样两处；
3. 计算在失败的那一步里写的值。

**`scheduler.mbt` 的一处**（主 agent 同意时要求查清的）：失败之后 `events` 会比以前多出这一步的事件。读遍 `propagate_with_async_hooks` 的调用方，失败时都直接抛出，不读 `events`；`external_process.mbt` 接住后原样再抛；回滚通知只带事务号。所以除了登记机密值，没有别的变化，没有另设出口。这一条只读代码。

**行为上的变化**，都是脱敏变多：

- 业务事务里派发的 `after_dispatch_context`：返回值、重放、`_DispatchIdempotency_.context_json`，以及交给 `post_commit` 的，都按事务的名单；
- 幂等记录的 `result_json` 同样改按事务的名单，原来按这次派发自己的。

**没有接口变化。**

**没有修、照实写的**：OOS-44 的几类，按派发的界线；其余在台账普查表里标了「只读过代码」。

## 2. 第二组：H-3

`BusinessTransactionScope::dispatch` 用 `Controller::dispatch` 同一个函数（`Controller::resolve_dispatch_isolation`）求出这次派发要的隔离级，高于事务的就拒绝，在打开保存点与占用幂等键之前。次序与各入口的结论（`dispatch_internal`、保存点、嵌套的事务、`Get`、系统交互、重放）在台账的表里。

**对使用者的影响**：在 `ReadCommitted` 的业务事务里派发要 `Serializable` 的交互，原来静默按 `ReadCommitted` 执行，现在报错；写法是把业务事务开成 `Serializable`。仓库里原有的测试没有一个依赖旧行为。

## 3. 第二组：N-116 (5)

`src/runtime` 保留一份并公开，迁移引用它。`src/migration/hard_delete_output_wbtest.mbt` 原来就逐值比较迁移与调度器，取值加了 2 与 -1。规则本来相同，所以没有红的一步。

## 4. 接口文件

`git diff aa2b533 HEAD -- '*.mbti'` 只有 `src/runtime/pkg.generated.mbti` 多两项：

```
pub fn is_hard_deletion_truthy(@driver.SqlValue) -> Bool
InsufficientIsolation(interaction~ : String, required~ : @driver.IsolationLevel, actual~ : @driver.IsolationLevel, business_transaction_name~ : String)
```

后一项是 `RuntimeError` 的新一种：哪个交互、它要的隔离级、事务的隔离级、业务事务的名字。对 `RuntimeError` 逐种匹配而没有兜底分支的使用者要加一个分支。

## 5. 变体

VARIANTS

## 6. 验证

| 命令 | 结果 |
|---|---|
| `escape-proof.sh --target native\|js src/runtime <ref> 'known secret values*'` | `57e0032`：8 个测试 2 过 6 败，红；`ace75ac`：8 / 8，绿（`E/secrets/`）。`57e0032` 上通过的 2 个是原有的矩阵（`no error of a business transaction carries one`） |
| `escape-proof.sh --target native\|js src <ref> 'business transaction dispatch below the required isolation*'` | `99ab94f`：0 / 2，红；`ace75ac`：2 / 2，绿（`E/isolation/`） |
| 验收者的探针 `acceptor_probe_test.mbt.txt`，在 `a5ecbc5` 上，native 与 js | 卡片 1 的三种情形都已脱敏；余下的明文只有 OOS-44 的几类与作用域的读方法当场接住的错误（`E/secrets/acceptor-probe-a5ecbc5-*.txt`） |
| `bash scripts/ci.sh`，在 `ace75ac`（末次改 `src/`）上一次 | wasm-gc 92 / 92，native 1219 / 1219，js 1186 中 10 败，退出码不是 0。见下（`E/ci.txt`） |
| `git merge-tree`，对 lane-a、lane-a-fix、lane-c、lane-d（`849bcf5`）与任务分支 | 都没有冲突 |

**js 一段的 10 个失败**：9 个的错误就是连不上隔离 PostgreSQL（`ConnectionFailed`，或 `connect ETIMEDOUT 127.0.0.1:55439`）；第 10 个（`execution_contract_wbtest.mbt:1409`）只显示 `MigrationError.Driver`，看不到里面的原因。那一段时间里我自己的 `escape-proof.sh` 也在跑，可能加重了连接的负担。六个文件随后在同一提交上逐个单独重跑，全部通过；按派发没有整套重来。

测试数：起点 92 / 1211 / 1178，现在 92 / 1219 / 1186，native 与 js 各加 8，没有减少。

## 7. 要主 agent 定或登记的

1. **公开接口**：第 4 节的两项。
2. **台账**：H-3 一条由 `open` 转 `closed`；机密值一条的 `fix-commit` 改为第二次修复的 `99ab94f`。没有新条目。`2026-12-20-handler-dispatch-isolation.md` 的入口表加了一句指引。
3. **行号**：`controller.mbt` 有两百多行因为进了 `with_attempt_events` 的闭包而缩进改变，文档里引用这一段的行号随之失效；`Cap::mint()` 的非测试调用点在 `scheduler.mbt` 多 1 处。
4. **业务事务里没有单次派发的隔离级选项**：顶层可以用 `isolation_override` 写明取更低的，事务里没有对应的写法，只能把事务开成 `Serializable`。按 P-7 (a) 就是这样，列出供知悉。
