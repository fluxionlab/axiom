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
- 修复：所有机密的所有写法一起找，时间与两边长度之和成正比；找的时候另占的内存以错误的长度为界。读过的机密本身与它们的各种写法照旧留着，与以前一样。
  - 机密总长不超过错误的，给机密建一棵树（Aho–Corasick，`src/internal/secret_values/secret_tree.mbt`），错误扫一遍。
  - 机密更多的，反过来给错误建后缀自动机（`search.mbt`），每个机密在上面走，走不通就停，什么都不留。它每个字符要占几百字节，所以错误超过 512 K 个字符时不用它，把机密分批建树，每批总长不超过错误。
  - `params` 的所有字段名与文字合在一起只找一次。逐个找的话，每一个都要把全部机密走一遍。文字本身是 JSON 的，先清洗里面一层。
  - 小数按值排好序再找；相同的字段名，编号接着上一个数。
  - 读一个十进制数的时间是它长度的平方，所以 JSON 里超过 1024 个字符的文字不再当小数读。它的原文照样去掉，换一种写法的（末尾多写 `.0`）不再认得。
- **上面的取舍是 `384855e8` 加的。** `9525dcea` 不管找什么都给错误建自动机，错误很长而机密很短时比逐个找慢得多：随机的 10 MB 错误、一个 8 个字符的机密，js 37 秒，native 5.4 秒，而逐个找是 0.06 秒与 6 毫秒；1 MB 的错误，js 1.1 秒。交出之后自己量出来的。现在是 0.17 秒与 0.12 秒。
- 比以前少认一种：字节写成的列表（`0x4b, 0x45`），以前空白在哪里都行，现在只能在两项之间。一项被空白拆开的（`0x4 b`）不再去掉；`Debug` 不这样写。
- 现在的数（release，js；native 更快）：100 KB 对 200 KB 是 21 毫秒；十万项的 JSON 整个写进错误 0.3 秒；10 MB 的错误、一个短的机密 0.17 秒；9 万个 32 字的机密，错误 500 K 个字符 0.5 秒，600 K 个字符 1.1 秒。
- 树上沿较短的写法往回走的那一圈，不是每个字符常数步：须按边界站的写法（数、短的词、一项一项的字节），在同一处可能有许多个套着的都结束，而一个都不成立。加起来仍与长度成正比：一个数最多一个小数点、一个指数，只跨几段数字；字节的每一项都在逗号之后开始，只会因末尾不成立，而那样这一列也就断了；短的词最多十几个字符。后缀自动机上没有这一圈。
- 步数不计哈希表里的探测（`Ways`），所以「成正比」以哈希分布均匀为前提；上面的数是连探测一起量的。
- **第一次的改法（`97a0eccc`）内存没有上限，不在任何一个合入的版本里。** 它总是给机密建树，而且一次建完：动作读出 8000 行、每行 1 KB 的机密字节列，再报一句 9 KB 的错误，js 就因内存不足退出。它给小数排序时也没有想到 `NaN`：机密里有一个，错误里别的数就会全被抹去，或者该抹的留着。两处都由独立检查找出。
- 内存，js，三种做法比（后两行是回收垃圾之后仍留着的，前两栏的数由独立检查量出）：

  | 机密与错误 | 逐个找（`a56078ee`） | 只给机密建树（`97a0eccc`） | 现在 |
  |---|---|---|---|
  | 8000 行每行 1 KB 的字节列，错误 9 KB；进程占的 | 562 MB | 内存不足，退出 | 576 MB |
  | 5 份 400 KB 的文字，错误带出其中一份 | 2 MB | 194 MB | 3 MB |
  | 20 份 64 KB 的二进制，错误 400 KB | 3 MB | 1155 MB | 3 MB |

  找的过程中会高一些：后两行跑完时整个进程是 320 MB 与 461 MB，其中有还没有回收的。9 万行 32 字节、错误 179 个字符的，时间与内存都与逐个找时相当。
- 回归测试，都在 `src/internal/secret_values`，不连数据库：
  - `to take secrets out takes as long as the texts are, and not the square of it`、`many names that are secrets are told apart in as many steps`、`many strings of JSON are looked through as one, each for itself`：数步数，不看时间。长度变十倍，步数不超过十三倍。
  - `what is kept to look through an error grows with the error, and not with the secrets`：10 行与 2000 行机密，节点数相同，每个字符不到两个。
  - `to look for a few short secrets keeps as much as they are long, however long the error is`：两个短的机密，错误长两千倍，节点数不变。
  - `all texts are found in one pass where each is found alone`：八千组随机的短文字，与逐个机密去找的结果逐字比，后四千组只用分批的树。`in a long text of many letters what is found is the same, too`：六十组三千字符的，两种找法各半，也核对节点数。
  - `a number is found near one of many as it is near each, also next to none`：四千组随机的小数，夹着 `NaN`、无穷与四百位的整数，与逐个比的结果相同；它只查一个数是不是机密，不经过整段文字。`what is not a number, or is too large for one, takes no other number with it`：它们在前、在中、在后各一次，经过整段文字。
  - `a long text is looked through for more than a short one before it`；`digits in JSON that are too many for a decimal are taken out as they are`：1024 与 1025 个数字，原文都去掉，只有前者还认得另一种写法。
- red-first：旧代码不数步数，没有修复前可跑，用变体代替，js 与 native 结果相同。
  - 在 `97a0eccc` 上把旧的找法放回去，每比一个字符算一步，长度从 1000 到 10000：当时的七种内容里六种红，步数是 88 到 430 倍。第七种「一个很长的数」旧的找法也过，它只守住以后不变坏。小数改回逐个比，「许多小数」红；字段名每次从 2 编起，字段名那条红；去掉 1024 的上限，或超过它的不登记原文，最后一条红。
  - 短的机密那条放在 `9525dcea` 的代码上，js 与 native 都红（节点 162，应为 18）。
  - 在 `384855e8` 上：总是给机密建树，或分批时不分批，节点数的断言红；字段名与文字逐个找，两条红；`NaN` 照样登记，两条红；两种找法各自不看前一个字符，随机的两条都红。无穷登记与否没有差别：太大的数读不成 `Double`。
