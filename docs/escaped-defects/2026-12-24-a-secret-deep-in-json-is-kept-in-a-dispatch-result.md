# A secret more than 8 levels deep in JSON is kept with the result of a dispatch

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: facade-e2e
status: closed
fix-commit: c538a69e
```

给 JSON 规定层数上限时，查「读得太深时走别的分支」的地方查出的。

**2026-12-25 更正：`result_json` 不再按键名去掉任何东西，下面的修复对它撤回。** 它是重放交回给调用方去办事的内容，要与第一次逐字相同；普通 JSON 列里碰巧叫 `pin` 的键不是机密，去掉了，重放交回的就少了一项。机密列照旧不存。按键名去到底的做法留在 `after_dispatch` 的上下文上（`context_json`）与拒绝的 `params` 上，`src/secret_deep_in_kept_result_test.mbt` 改为在那里查每一层，同时查 `result_json` 照原样。依据与红证明见 `2026-12-25-a-value-that-is-also-a-secret-is-taken-out-of-what-is-worked-with.md`。

## Escaped defect

- 症状：带幂等键的派发，结果存进 `_DispatchIdempotency_`，机密的值要先抹去。JSON 列（或文本列里的 JSON）里与机密列同名的键，在第 9 层以下时原样存下，明文落库。
- 证据（`cb308808`）：机密列 `pin`，JSON 列里第 9 层有 `{"pin": "s3cret"}`，`result_json` 里有 `s3cret`；第 1 至 8 层没有。
- 层：runtime（`idempotency.mbt`）。
- 根因：找与抹去的三个函数到第 8 层为止，更深的答「没有机密」并原样交回。限制层数是为了不无限递归，结果把「没有看」当成了「没有」。
- 最近的现有测试：`src/runtime/v21_idempotency_replay_test.mbt`，机密都在前几层。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是层数这一维。

## 修复

看到框架读 JSON 的最大层数（520）为止（`cffb0485`；第一稿是 256，旧库里更深的值会被换掉）。文本里的 JSON 又可以套着文本，合起来仍可能更深；看不到的那一部分不存，换成一句说明。

**测试**：`src/secret_deep_in_kept_result_test.mbt`：JSON 列与文本列，第 1 至 255 层；读不出的 600 层文本。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "*kept result*"`，修复前 `cb308808`，修复后是本分支改完的代码；native 与 js 结果相同。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `kept result: a secret is left out…` | red：`("doc 9", true) != ("doc 9", false)` | green |

**类别普查。** 按机密键名抹去的其余位置：`redact_json_secrets`（派发的上下文、处理器的结果、拒绝的 `params`、发件箱）没有层数限制，到底为止。产品代码里别处的层数限制，层级查询的 `max_depth` 与提交之后派发的层数，都与机密无关。
