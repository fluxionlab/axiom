# 从错误里找机密，时间是长度的平方

```escaped-defect
issue: #23
tier: lightweight
mechanism: admission-policy
module: runtime
lanes: contract
status: closed
fix-commit: 9525dcea
```

登记为 OOS-159。

- 症状：机密与错误的文字几乎全是同一个字符，各约 100 KB 与 200 KB 时，从错误里去掉机密在 js 上要 18 秒，native 2.9 秒（release）。js 是单线程，其间整个进程什么都不做。任何机密的文字列、JSON 列与字节列都会碰上，不只是大对象：使用者传一份这样的内容，碰上写失败、错误里又带着它，就会发生。
- 根因：逐个机密、从错误的每一处找起，时间是两边长度的乘积，再乘机密的个数。
- 同类，都是量出来的（js）：4000 项的 JSON 整个写进错误要 0.5 秒，4000 个小数 0.6 秒，200 个一个套一个的机密对 40 KB 的错误 12.6 秒；项数或长度加倍，时间涨三到六倍。读代码又找到一处：`params` 里许多字段名去掉机密后相同的，每个都从 2 编起。
- 修复（`src/internal/secret_values/search.mbt`）：
  - 给错误的文字建后缀自动机，每个机密的每种写法在上面走一遍，走不通就停，什么都不留。占的内存跟着错误的长度，不跟着机密有多少：节点每个字符不到两个。每个节点只记在这里结束、站得住的最长的那个机密，所以查每一处是常数步，不管有多少个套着。
  - 错误超过 512 K 个字符的分段找，每段 512 K，与前一段重叠一半，占的内存因此有上限；比半段还长的机密，开头在错误里的才单独找（KMP）。
  - `params` 的所有字段名与文字合在一起只找一次。逐个找的话，每一个都要把全部机密走一遍。文字本身是 JSON 的，先清洗里面一层。
  - 小数按值排好序再找；相同的字段名，编号接着上一个数。
  - 读一个十进制数的时间是它长度的平方，所以 JSON 里超过 1024 个字符的文字不再当小数读。它的原文照样去掉，换一种写法的（末尾多写 `.0`）不再认得。
- 现在的数（release，量的时候机器忙，同一项前后差到三倍）：100 KB 对 200 KB，js 约 50 到 190 毫秒，native 约 15 毫秒；十万项的 JSON 整个写进错误，js 不到 1 秒。1 MB 的错误，js 约 1 秒，native 约 0.4 秒；js 上 30 MB 的错误也能找完。
- **与长度之和成正比，有两处例外**，都只在错误超过 512 K 个字符时：每一段都要把机密走一遍；比半段还长、开头又在错误里的机密，每个都把错误走一遍。
- **第一次的改法（`97a0eccc`）内存没有上限，没有进 `main`。** 它把所有机密的所有写法建成一棵树：动作读出 8000 行、每行 1 KB 的机密字节列，再报一句 9 KB 的错误，js 就因内存不足退出。它给小数排序时也没有想到 `NaN`：机密里有一个，错误里别的数就会全被抹去，或者该抹的留着。两处都由独立检查找出。现在同样的 8000 行，进程最多 577 MB；9 万行 32 字节的，与更早的做法时间相同。
- 回归测试，都在 `src/internal/secret_values`，不连数据库：
  - `to take secrets out takes as long as the texts are, and not the square of it`、`many names that are secrets are told apart in as many steps`、`many strings of JSON are looked through as one, each for itself`：数步数，不看时间。长度变十倍，步数不超过十三倍。
  - `what is kept to look through an error grows with the error, and not with the secrets`：10 行与 2000 行机密，节点数相同；每个字符不超过四个（字节的列表另找一次）。
  - `all texts are found in one pass where each is found alone`：八千组随机的短文字，与逐个机密去找的结果逐字比，后四千组每段只有几个字符。
  - `a number is found near one of many as it is near each, also next to none`：四千组随机的小数，夹着 `NaN`、无穷与四百位的整数，与逐个比的结果相同。`what is not a number, or is too large for one, takes no other number with it`：它们在前、在中、在后各一次。
  - `a long text is looked through for more than a short one before it`；`digits in JSON that are too many for a decimal are taken out as they are`：1024 与 1025 个数字，原文都去掉，只有前者还认得另一种写法。
- red-first：旧代码不数步数，没有修复前可跑，用变体代替。除分段的四种只在 native 上跑过，其余 js 与 native 结果相同。
  - 在 `97a0eccc` 上把旧的找法放回去，每比一个字符算一步，长度从 1000 到 10000：当时的七种内容里六种红，步数是 88 到 430 倍。第七种「一个很长的数」旧的找法也过，它只守住以后不变坏。小数改回逐个比，「许多小数」红；字段名每次从 2 编起，字段名那条红；去掉 1024 的上限，或超过它的不登记原文，最后一条红。
  - 在现在的代码上：每个走不通的机密按长度算节点，节点那条红；字段名与文字逐个找，两条红；`NaN` 照样登记，两条红。无穷登记与否没有差别：太大的数读不成 `Double`。
  - 分段：接缝漏一处、不看段后的一个字符、每段的结尾都算、不找比半段长的，随机那条都红。
