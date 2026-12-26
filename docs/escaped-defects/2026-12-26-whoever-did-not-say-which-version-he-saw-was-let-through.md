# Whoever did not say which version he had looked at was let through

```escaped-defect
issue: #63
tier: full
mechanism: concurrency-race
module: engine, check
lanes: wbtest, pg
status: closed
fix-commit: 197b069705727d23cdeed7f9ae8129241f6b9326
```

## Escaped defect

- 症状：载荷里的一项声明了 `seen=true`，要求调用者说明看过的是哪个版本。调用者没有说，派发不比较，照常办成，也没有任何提示。
- 证据：`f5eb6338` 上，`dispatch(use_seen, ..)` 不带 `seen`，得到 `done`，那一行已经改了。
- 影响：每一项 `seen=true`。防止覆盖别人改动的保护，只要调用者漏传一次就没有了。
- 层：engine（`src/internal/engine/step.mbt` 的 `asked`）与打开时的检查（`src/internal/check/silent.mbt`）。
- 根因：引擎只逐个核对调用者给出的版本，从来不看声明里要求了哪些。声明要求而没有给的、给了而声明没有要求的，都不会被发现。
- 修复：拿锁之前按声明核对。缺的以 `bad_value`（422）拒绝，`field` 是 `seen.<项名>`，`rule` 是 `required`，与缺必填项同一种；多出来的是应用自己的错，`Broken`。外部系统上报的交互（`once=reported(..)`）给不出版本，带这种项就永远办不成，所以打开时就拒绝。
- 最近的现有测试：`src/internal/examples/writes/check_through_wbtest.mbt` 的 `postgres: the version he has looked at is compared with that of the row as it is held`。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes f5eb6338 'postgres: the version he has looked at*'` → `green`。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：那条测试总是带着版本派发，看得见版本不对，看不见没有版本。别的例子里有两个交互声明了 `seen=true`，没有一个被派发过。
- 类别普查（声明要求调用者给的东西，没有给时怎样）：

  | 声明 | 没有给 | 状态 |
  |---|---|---|
  | 载荷的必填项，来自 JSON | `bad_value`，`required` | covered：`src/internal/given/given_test.mbt` |
  | 载荷的必填项，由应用的代码给 | `Broken` | covered：引擎的 `payload_holds` 逐项核对 |
  | 查询的参数 | `Broken` | 只读了代码，没有改 |
  | `seen=true` 的版本 | 不出声 | added：下面三条 |

- red-first 证明：`bash scripts/escape-proof.sh <包> f5eb6338 '<名>'`，三条都是 `red [test-failure]`，在目标断言；修复后 native 与 js 都 `green`。

  | 测试 | 修复前 |
  |---|---|
  | `src/internal/examples/writes/check_through_wbtest.mbt`：`whoever does not say which version he has looked at, where that is asked, is told so and nothing is done` | `done` |
  | 同上：`a version of an item that asks for none is an error of the application` | `done` |
  | `src/internal/examples/checks/checks_wbtest.mbt`：`each is opened, or refused with exactly these words`，新增的 `report_of_a_version` | 打开了 |

- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
