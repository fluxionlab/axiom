# 从个人数据取出来的值，明文留在待发的请求里

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: wbtest, contract, pg
status: closed
fix-commit: 82b07701
```

## Escaped defect

- 症状：外部过程发一封信，收信人写成 `or_erased` 取出来的名字，按普通文本发。名字存进待发的请求（`_Request_` 的 `content`）。擦除这个人之后，它还在。两种数据库相同。
- 层：新引擎的派发（`src/internal/engine/landing.mbt`）与落库（`src/internal/land/record.mbt`）。
- 根因：个人数据不存进请求，发送时现读；一项算不算个人数据只看类型。取出来的值是普通类型，于是照普通值存下。
- 最近的现有测试：`src/internal/land/properties_wbtest.mbt` 的 `sqlite: a request does not keep what is somebody's`，只有类型写明是个人数据或机密的项。
- 逃逸证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/land 6cbebeb7 '*a request does not keep*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度（值的来历）。
- 类别依据：测试机制正常，只按类型枚举，没有「类型普通、值取自个人数据」。
- 现在的做法：取出来的值与个人数据同一套约定，不存，发送时现读。没有发过就被擦除的，发作者写的替代值。发过之后才被擦除的，不拿替代值顶着同一个键再发：能查询的去查询，不能的停下，记 `content_erased`。两次尝试之间源数据改过，第二次发新值；清单的「read when it is sent」一节逐项写明。
- 不在内：规则已经写进普通列的值。它在行上不随擦除而变，重发内容相同，照发，但请求里同样不存。
- 补的覆盖：`src/internal/outside/taken_out_test.mbt`；公开接口的例子在 `src/internal/examples/writes/taken_out_wbtest.mbt`。都跑两种数据库。

## 类别普查

| 情形 | 状态 |
|---|---|
| 直接取自引用的行；经算出来的列；经查找列；经规则写进的列 | covered：请求里都没有 |
| 没有发过就被擦除；发过再被擦除（能查询、不能查询） | covered |
| 两次尝试之间源数据改过；被擦除的是别人 | covered |
| 引用的行不在了 | covered：与个人数据相同。有外键挡着，测试里去掉外键才造得出 |
| 宿主行不在了 | covered：停下，与个人数据相同 |

## Red-first

- `AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 6cbebeb7 'a name that is sent as a plain value*'` → `ESCAPE-PROOF: red [test-failure]`。它先红在清单没有那一节，后面的断言没有走到。
- 脚本不带 `moon.pkg`，而 `src/internal/outside/taken_out_test.mbt` 多用一个测试依赖，用脚本在 `6cbebeb7` 上只会得到 `red [compile-failure]`，不能算证明。手工把这份测试连同 `moon.pkg` 放进 `6cbebeb7` 的检出里跑：7 条全部断言失败，失败信息是请求里有那个名字。在 `82b07701` 上 7 条都通过。
- 发过再擦除的各种情形，在修复前都先红在请求里有名字，看不出各自的行为，所以另用改坏来证：在修复后的代码上拿掉「发过之后被擦除」的判断、把它改成不论先后、不顺着算出来的列往下找、不看引用的行还在不在，各使一条测试变红。
