# 从错误里找机密，时间是长度的平方

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: contract
status: closed
fix-commit: 97a0eccc
```

登记为 OOS-159。

- 症状：机密与错误的文字几乎全是同一个字符，各约 100 KB 与 200 KB 时，从错误里去掉机密在 js 上要 18 秒，native 2.9 秒（release）。js 是单线程，其间整个进程什么都不做。任何机密的文字列、JSON 列与字节列都会碰上，不只是大对象：使用者传一份这样的内容，碰上写失败、错误里又带着它，就会发生。
- 根因：逐个机密、从错误的每一处找起，时间是两边长度的乘积，再乘机密的个数。
- 同类，都是量出来的（js）：4000 项的 JSON 整个写进错误要 0.5 秒，4000 个小数 0.6 秒，200 个一个套一个的机密对 40 KB 的错误 12.6 秒；项数或长度加倍，时间涨三到六倍。读代码又找到一处：`params` 里许多字段名去掉机密后相同的，每个都从 2 编起。
- 修复：
  - 所有写法放进一个自动机（Aho–Corasick，`src/internal/secret_values/search.mbt`），错误只扫一遍。同样的 100 KB 对 200 KB 现在 js 24 毫秒，native 6 毫秒；十万项的 JSON 整个写进错误，js 0.26 秒。
  - 小数按值排好序再找；相同的字段名，编号接着上一个数。
  - 读一个十进制数的时间是它长度的平方，所以 JSON 里超过 1024 个字符的文字不再当小数读。它的原文照样去掉，换一种写法的（末尾多写 `.0`）不再认得。
- 只有一处不是每个字符常数步：须按边界站的写法（数、短的词、一项一项的字节），在同一处可能有许多个套着的都结束，而一个都不成立。加起来仍与长度成正比：一个数最多一个小数点、一个指数，只跨几段数字；字节的每一项都在逗号之后开始，只会因末尾不成立，而那样这一列也就断了；短的词最多十几个字符。
- 回归测试，都在 `src/internal/secret_values`，不连数据库：
  - `to take secrets out takes as long as the texts are, and not the square of it` 与 `many names that are secrets are told apart in as many steps`：数步数，不看时间。九种内容，其中两种是上一条说的最坏的形状；长度变十倍，步数不超过十三倍。
  - `all texts are found in one pass where each is found alone`：四千组随机的短文字，与逐个机密去找的结果逐字比。
  - `a long text is looked through for more than a short one before it`：自动机随错误变长而重建。
  - `digits in JSON that are too many for a decimal are taken out as they are`：1024 与 1025 个数字，原文都去掉，只有前者还认得另一种写法。
- red-first：旧代码不数步数，没有修复前可跑，用变体代替，js 与 native 结果相同。
  - 把旧的找法放回去，每比一个字符算一步，长度从 1000 到 10000：当时的七种内容里六种红，步数是 88 到 430 倍，同一个字符的由 50 万步变成 5000 万步。第七种「一个很长的数」旧的找法也过，它只守住以后不变坏。后加的两种最坏的形状没有在旧的找法上跑过。
  - 小数改回逐个比，「许多小数」红，94 倍；字段名每次从 2 编起，字段名那条红；自动机不重建，「先短后长」那条红；去掉 1024 的上限，或超过它的不登记原文，最后一条红。
