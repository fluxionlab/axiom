# What is kept of a row went by more than the row

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check
lanes: wbtest, pg
status: closed
fix-commit: 9e456438f53ec87aa58243816b9e9b98c89a9e4a
```

## Escaped defect

- 症状：派生列（`count`、`sum`、`latest`、`earliest`）与行的检查，只在写那一行时算一次、查一次，结果就留着。它们凭的东西若不写那一行也会变，留着的就悄悄成了错的。下面几种都能打开，没有任何提示：
  1. 合计的筛选写 `谁.is_live(引用列)`，而 `live=` 凭那个人的一列。那一列后来变了，合计不变；`live=` 凭设置的，换了设置再打开也不变；
  2. 合计的筛选写「某一列不晚于现在」。时间过去了，合计不变。`received()`、`now(even_late=)`、`newborn()` 同样打得开；
  3. 行的检查写 `is_live`、时间、是不是刚生的；
  4. 行的检查沿引用读上面一行会变的列。上面那一行改了以后没有人再问这一行。
- 证据：都在 SQLite 与 PostgreSQL 上跑过，两边相同。第 1 种：那一列依次是 5、2、9，小于 3 才算数，合计一直是 1，应当是 0、1、0。第 4 种：检查「不超过上面的上限」，上限从 5 改成 1，照样完成，存着的行是 4。
- 影响：合计悄悄留下错的数；检查说的「任何时候都成立」不成立。
- 层：打开时的检查（`src/internal/check`）。
- 根因：两条检查各挑出一种已知不行的：一条找沿引用读的列，只看合计；一条找设置。两条都不进 `is_live` 问的条件，也没有一处说明什么才行，所以没有想到的就都放行。
- 修复：`src/internal/check/own_row.mbt` 反过来说什么才行，对表达式的每一种逐种写出，没有兜底的分支，新加一种而没有写就编译不过。
  - 合计：只准凭来源那一行自己的列与写明的值；
  - 行的检查：另外准凭所引用的行出生以后不再变的列，因为它变不了。会被擦除的个人数据列算会变；
  - `is_live`：问的就是这一行自己（`who` 就是这个实体），并且 `live=` 只凭上面这些，才行；问别人的一律拒绝，那个人变了这一行不会再算；
  - 时间、设置、摘要的键一律拒绝；
  - `lookup` 照旧：它不留着，每次读都现查。
  拒绝的话说得出凭的是什么、那是什么时候变的。行的检查还说怎样改写：只要写的那一刻成立，就写进写它的规则，带拒绝码；要一直成立，改上面那一列的规则也问一次。
- 个人数据被擦除也是一种「变」。来源那一行自己的个人数据列被擦除时，那一行在同一次派发里被写，合计跟着变，所以准凭；上面一行的列被擦除时，下面的行没有被写，所以不准。前一种有例子：`a total and a check of a row that go by the row alone stay right`，后一种：`own_row_wbtest.mbt`「a column above that is erased one day」。
- 最近的现有测试：`each is opened, or refused with exactly these words`，里面有设置直接写在筛选、有名字的条件、取值与次序里的，没有写在 `is_live` 里的，也没有时间。
- 逃逸证明：在 `4b9af9f4` 上用它自己的测试跑 `moon test --target native src/internal/examples/checks` → 通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：例子列了「写在哪里」，没有列「凭的是什么」：这一行自己的列、所引用的行、别人算不算数、设置、时间。
- 类别普查（凭什么 × 写在合计与检查的哪里，两个方向在 `src/internal/examples/checks/own_row_wbtest.mbt` 里相乘，逐格核对拒绝的话）：

  | 凭什么 | 合计 | 行的检查 |
  |---|---|---|
  | 自己的列、自己的 id、自己的引用 | 准 | 准 |
  | 所引用的行出生以后不再变的列 | 拒绝（原来就拒绝） | 准 |
  | 所引用的行会变的、算出来的、会被擦除的列 | 拒绝（原来就拒绝） | added |
  | 现在、现在（`even_late=`）、收到的时间 | added | added |
  | 是不是刚生的 | added | added |
  | 设置、摘要的键 | 原来就拒绝 | 原来就拒绝 |
  | 别人算不算数，凭他的列、设置、时间 | added | added |
  | 自己算不算数，凭自己存着的列 | 打得开，而这一次修完仍会错：求值看错了行，见 `2026-12-26-a-row-as-it-was-was-asked-about-as-it-is.md`；没有当成凭那些列，见 `2026-12-26-that-a-row-still-counts-was-not-seen-to-go-by-its-columns.md`。两处修完才准 | 同左 |
  | 自己算不算数，凭自己算出来的列（查上来的、合计） | added，拒绝 | 准，后一篇修完才对 |
  | 自己算不算数，凭设置、时间、上面的列、别人、代谁行事 | added | added |

  合计的位置有八处：算上哪些（`count`、`sum`、`latest`、`earliest`）、取什么值与按什么次序（`latest`、`earliest`）。`sum` 加的只能是一列，写不出别的。
- 照拒绝的话改写以后的样子：`what a check of the row cannot ask of the row above is asked at both ends, and holds ever after`，两头都拦得住，两头同时来也只成一个，两种数据库。
- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/checks 4b9af9f4 'what is kept goes by*'` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/checks/own_row_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。

## 更正

这一篇只管「什么打得开」。当时写成「准」的那一格（自己算不算数，凭自己的列）只在每次改一行、又另有一个直接写列的合计时试过，单独用时不对，后面两篇补上。写明关门的集合也只能凭那一行自己，当时没有列进来，见 `2026-12-26-a-row-came-in-behind-a-door-that-was-shut.md`。
