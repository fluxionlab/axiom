# 凭名字判断「还算不算数」，得出的值留在了擦除之后

```escaped-defect
issue: #63
tier: full
mechanism: admission-policy
module: plan, land, read
lanes: wbtest, pg
status: closed
fix-commit: 6b58e19d7cde0df2b99e70d89f1d6290b2418bb7
```

## Escaped defect

- 声明：某一类人还算不算数，凭他的名字（个人数据，用 `or_erased` 取出）。规则、合计或发给外部系统的内容里问 `谁.is_live(这一行)`，据此给出一个值。
- 症状，在 `98a84966` 与 `fcafc32d` 上，两种数据库相同；同样的值直接凭名字算时都没有：
  1. 这个值明文留在变更记录 `_Change_.now` 与待发的请求 `_Request_.content` 里，擦除这个人以后仍在；
  2. 有一个「最后一个」凭这个值时，擦除这个人的派发每次都以 `writes what is not held` 中止，擦除不了；
  3. 已经擦除的人名下再写一行，这个合计留下了凭他名字算出的值，直接写时是空的；
  4. 请求里只凭 `is_live` 说到这个人时，外部系统答失败，它写的话收下时没有记是谁的。等人处理的这段时间里擦除这个人，这些话仍在 `_Personal_` 里；
  5. 查询的次序凭 `is_live` 时，翻页的凭据里写着算出的真假，直接凭名字时只有那一行的编号。凭据在提问的人手里，擦除碰不到；擦除以后拿它接着翻页照样给，直接写时答 `cursor_expired`。
- 查询没有把不许看的列给出去：这一面看得进 `is_live`，`src/internal/examples/shown_wbtest.mbt` 有例子。
- 影响：擦除个人数据的承诺不成立。
- 层：`src/internal/plan/hidden.mbt`（哪些值取自个人数据）与 `src/internal/land/forgotten.mbt`（哪一行的合计抄了它）。
- 根因：前三条的两处，与 `src/internal/land/heard.mbt` 的 `whose`（失败的话是谁的）、`src/internal/read/statement.mbt` 的 `by_person`（次序凭了谁的个人数据），都按表达式里直接出现的列判断，不进 `is_live` 问的条件。
- 修复：都看得进去，各层的条件与代谁行事的引用都算。顺引用读上面一行时，引用本身若由个人数据选出，也算取自它：指到哪一行，说出的与名字一样多。
- 次序里问别的表的行、而那里凭个人数据时，两种写法都打不开。
- 最近的现有测试：`src/internal/engine/taken_out_test.mbt` 与 `src/internal/examples/writes/taken_out_wbtest.mbt`，取出个人数据的写法都是直接写。
- 逃逸证明：两个文件在 `98a84966` 上通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：例子列了「写到哪里」，没有列「经过什么取出来」。
- red-first 证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 98a84966 '<名字>'`，七条都是 `red [test-failure]`，修复后 `green`：
  - `what is taken out of a name by whether*`
  - `what whether the row counts takes out*`
  - `she can be erased where a total*`
  - `of one who is erased already a total*`
  - `what is read off a row that personal data has chosen*`
  - `what the other side says when it fails*`
  - `where a page goes on tells nothing of a name*`
- 第 4 条由 `307883a3e04a2ba87fd4a6621743145b00e480eb` 修，第 5 条由 `ea45134d07d5823bc2816b5da725a3d9d45a086a` 修，其余由 `fix-commit` 那个提交修。
- 每一处各自单独改回一次，各有变红的。
- 最小 schema 复现：`src/internal/examples/writes/taken_out_by_who_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。

## 类别普查

擦除以后，库里每张表的每一列都翻过，凭名字算出的值还在不在：

| 能存值的地方 | 擦除以后 |
|---|---|
| 名字那一列 | 没有 |
| 合计（最后一个、最早一个） | 没有，换成下一个人的 |
| 规则写进普通列的 | 仍在。这是原有的约定：那一列由规则负责 |
| 变更记录，改前与改后 | 从头到尾没有写进去，只记哪一列变了 |
| 待发的请求 | 从头到尾没有写进去，发送时现读；擦除以后不重发 |
| 外部系统答失败时说的话 | 办成了的当时就删；没有办成、等人处理的，随这个人一起删 |
| 翻页的凭据（在提问的人手里） | 只有那一行的编号，从头到尾没有算出的值 |
| 定时器 | 没有自己的表，凭那一列的时刻 |
