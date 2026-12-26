# 发送时现读的项若是查找列，请求一次也不发

```escaped-defect
issue: #23
tier: full
mechanism: error-classification
module: runtime
lanes: contract, pg
status: closed
fix-commit: 82b07701
```

## Escaped defect

- 症状：付款的一列是查找列，值是收款人的名字（个人数据）。外部过程发送这一列，请求一次也没有发出去就停下，待处理的清单里写 `content_missing`，好像是名字没有了。名字一直都在。两种数据库相同。
- 层：新引擎的外发（`src/internal/outside/outgoing.mbt`）。
- 根因：查找列不存在行里，要沿引用到上一行去取。规则与查询都这样取，发送方现读时却只在行里找，找不到就当作空。
- 最近的现有测试：无。`src/internal/outside` 的测试里没有带查找列的声明；应由这个包的契约测试覆盖。
- 逃逸证明：不存在相关测试。
- 逃逸类别与子类：B1 缺维度（发送的项是哪一种列）。
- 类别依据：现读的项只试过行里存着的列。
- 为什么这时发现：取自个人数据的值改成发送时现读之后，经查找列取的也会落进来，它们原来是存在请求里、发得出去的。
- 现在的做法：发送方先把路径换成值真正所在的列，中间的引用是查找列时也换，再沿它取行。
- 补的覆盖：`src/internal/outside/taken_out_test.mbt` 里名为 `looked` 的那一项，两种数据库：照常发、擦除前后、改名、行不在了。

## 类别普查

发送时现读的一项可以是：

| 哪一种列 | 状态 |
|---|---|
| 行里存着的列；引用的行里的列 | covered（原来就对） |
| 算出来并存着的列 | covered |
| 查找列，从中取出普通值 | covered（这次修的） |
| 查找列，按个人数据原样发 | 同一处代码；修复前后各手工跑过一次（见下），没有另立测试 |
| 途中的引用本身是查找列 | 同一处代码，没有单独试 |

## Red-first

- 脚本不带 `moon.pkg`，而 `src/internal/outside/taken_out_test.mbt` 多用一个测试依赖，用脚本在 `6cbebeb7` 上只会得到 `red [compile-failure]`，不能算证明。
- 手工在 `6cbebeb7` 的检出里跑，发送的项是查找列、按个人数据原样发：断言失败，得到的是 `left` 与 `content_missing`，一次也没有发。同一条在 `82b07701` 上通过。这一条是临时加的，没有入库。
- 入库的 `looked` 一项在修复前是存在请求里的，会先红在请求里有名字，证不到这条缺陷。改用改坏来证：在修复后的代码上让发送方只在行里找，`src/internal/outside/taken_out_test.mbt` 有 6 条变红。
