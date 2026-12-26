# The answer declared for a named row that is not there was never given

```escaped-defect
issue: #63
tier: lightweight
mechanism: error-classification
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 7cbce66cae463409ff0921596c40b2cab54e533b
```

`arg_row(.., missing=)` 写明「没有这一行时答什么」，声明清单也照着写了，引擎里却没有任何地方用它：没有这一行时，派发以应用出错告终。现在在锁内逐个核对载荷指名的行在不在，不在就答作者写的拒绝。次序是：已办过、归属、在不在、读行的 `checks`。要归属的行仍由归属那一步答 `not_found`，没有这一行与不是他的，答复完全相同。

`arg_id`、`arg_ids` 配 `anyones()` 时没有 `missing=` 可写，没有这一行时由规则的 `by_id(.., missing=)` 作答，不能在它之前抢答，所以不预先核对。规则也没有写的，原来同样以出错告终，现在答 `not_found`。没有给的可缺项不核对。

测试时还有一处误报一并去掉：可以删除的那类实体，指名的行不存在时，规则写好的答复被「没有持有这一行」的核对挡住。不存在的行不需要持有。

- 回归测试（`src/internal/examples/writes/not_there_wbtest.mbt`，两种数据库；最后一条只在 PostgreSQL 上）：
  - `anybody's row that is not there has the answer that was given for it`
  - `where nobody says what is answered it is not_found, and where a rule says it, that`
  - `a row that is taken away while it is asked for is there or is not, and nothing goes wrong`
  - `postgres: a row that was there when it was looked for, and is gone once it can be held`
  - `nobody can tell from the answer whether there is a row that is not his`：守住归属那一半，修复前已经是绿的
- red-first：`bash scripts/escape-proof.sh src/internal/examples/writes 7e3f251f '<名>'` → 前四条 `red [test-failure]`，例如 `"broken: Stub nowhere is not there" != "no_stub"`；修复后 native 与 js 都 `green`。`7e3f251f` 是修复的前一个提交，相关的几行与 `8458df52` 相同；更早的提交缺这个包的测试用导入，编译不过。
