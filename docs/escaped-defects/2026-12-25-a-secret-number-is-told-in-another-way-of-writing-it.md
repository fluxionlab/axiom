# 机密的数换一种写法，错误里就去不掉

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: contract, facade-e2e, pg
status: closed
fix-commit: 5d17d5fb
```

登记为 OOS-158。

- 症状：机密的 `Float` 是 `1e20`，错误文字里写成 `1e+20`、`1.0e+20`、`1E20`，或 `1e-7` 写成 `1e-07`，照样留着。拒绝的 `params` 里作为 JSON 的数，`1E-07`、`3e+23` 也留着。
- 根因：数是按写法找的，只登记了一两种写法。同一个数谁写都不一样：SQLite 写 `1.0e+20`，PostgreSQL 与 native 写 `1e+20`，js 写 `100000000000000000000`。
- 修复（`src/internal/secret_values/numbers.mbt`）：把文字里写出的每个数读出来，按数值比，不再列写法。指数的大小写、`+`、前导零、末尾的零、`1.0` 与 `1` 都算同一个数。正负号照旧留着。
- `Float` 与 15 位有效数字以内相同的数算同一个，因为较早的 SQLite 只写 15 位。整数与小数要每一位都相同，相邻的号不会误抹；超过 15 位的，只有带指数的写法才按 15 位比。
- 独立检查又找到一处，在 `bb4bd9bd` 修了：两个机密几乎相等（`0.3` 与 `0.30000000000000004`），错误里的 `x0.29999999999999999` 两个都算，以前只看先碰到的一个；碰到的是不到四位、须单独成词的 `0.3`，就留下了。现在看完所有相近的，有一个不必单独成词就去掉。两个都是机密时，拒绝的 `params` 里作为 JSON 的数 `0.3` 因此也去掉，只有 `0.3` 是机密时照旧留着。
- 同类：`Int64`、`Decimal`、JSON 里的数与 JSON 里写成文字的小数一起改了，它们原来也去不掉带指数或多写零的写法。没有单独的大整数列，超过 `Int64` 的整数只能是 `Decimal` 或 JSON 里的数，两种都测了。按数值找的只有错误的文字与 `params`，存下与交出的内容仍按声明去掉（升级说明第 6.4 节），不受影响。
- 没有做的：四舍五入到不足 15 位的（`1.23457e+08`）、加千位分隔符的，认不出来。不到四位的数仍只在单独成词时抹去。
- 回归测试：`src/internal/secret_values/secret_values_test.mbt` 的 `a number is a secret however it is written`、`a number that is not the secret stays, also next to it`、`a number in JSON is a secret however it is written`；`src/secrets_in_errors_test.mbt` 的 `a secret number is not told, as whoever writes it`，浮点数十一个、整数两个、小数三个，各用数据库自己写的、目标自己写的与 `@debug.to_string` 的写法，浮点数再加 JSON 的。
- red-first：把 `src/internal/secret_values` 换回 `842113ea` 的，测试取自 `5d17d5fb`，js 与 native 结果相同，只跑 SQLite：第一、三条与端到端那条红，第一条试的 47 种写法里 38 种去不掉；第二条修复前后都绿，它守的是不误抹。
- `bb4bd9bd` 的测试是 `of two secrets that are nearly the same the one that stands in more places counts`，与四千组随机小数的那条（加了 `0.3`，也核对须不须单独成词）。放在修复前的代码上，js 与 native 两条都红。
