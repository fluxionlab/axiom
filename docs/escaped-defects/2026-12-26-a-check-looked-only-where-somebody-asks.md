# 关于登录者、凭证声明与具名条件的启动检查，只看得见写在交互里的

```escaped-defect
issue: #23
tier: full
mechanism: compile-validation
module: plan, check
lanes: wbtest, pg
status: closed
fix-commit: c995196c
```

## Escaped defect

- 症状：同一个错，写在「谁可以发起」或载荷「这一行是谁的」里会在打开时被拒绝，写在规则、外部过程、定时器、约束、派生列、查询、策略或「待处理清单给谁看」里就照样打开。例如：
  1. 规则里替别人问「他还算不算数」，而那要看登录凭证。替别人问时没有凭证，于是永远算作不算数，规则总走另一支，没有任何提示；
  2. 待处理清单给一种登录者看，他的凭证是一条记录，里面有一个「不在时怎么答」没有写的行：没有人听说，应用照样打开；
  3. 规则里生一行，要盖发起者的章，而引起它的动作谁都能发起，或是定时器到点：每次都以框架错误中止；
  4. 查询、派生列、约束里用到的实体不在任何模块里，或列的类型与声明不同；
  5. `is_live` 问的登录者自己身上写了 `even_if_not_live`：写的人以为停用的也算，它却什么也不做。这一处写在哪里都不报。
- 证据：`src/internal/examples/anywhere_wbtest.mbt` 把每一种错放进每一个位置，修复前三条测试都红；例 1、2 在 SQLite 与 PostgreSQL 上都打开成功。
- 层：新引擎的启动检查（`src/internal/check`）。
- 根因：检查所看的人口是手写的：`World::new` 只收了各交互的登录者与载荷里各行的归属条件。另有两处各自再补一点（记录错误的收集、派生的程序），补得都不全，彼此也不同。新增一个能写条件的位置时，没有任何东西提醒要接上。
- 修法：`src/internal/plan/written.mbt` 的 `all_written` 是唯一一份收集，由类型得出：每个计划结构按字段名拆开，每种表达式、类型、起因按名字列出，不写通配。`src/internal/plan/moon.pkg` 把「拆结构时漏了字段」设为编译错误，所以新增一处而不在这里说明，编译不过。所有检查只看它。
- 最近的现有测试：`src/internal/examples` 的例子，对的错的都写在交互里；`without any one of the checks …` 只核对每条检查至少有一个例子，不管例子写在哪里，修复前是绿的。
- 逃逸证明：在修复前的检出里（测试也是修复前的）跑 `bash scripts/escape-proof.sh src/internal/examples 508b4e37 'without any one of the checks*'` → `ESCAPE-PROOF: green`。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：每条检查有例子，但「错写在哪里」这个维度从来没有枚举过。
- 要补的覆盖：
  - 「每种错 × 每个位置」：表达式本身的 9 种错，放进全部能写表达式的位置；
  - 每一行在每个位置上是什么：自己的列放行，类型不同的、别的实体的、那里根本没有的行都要报；单独写一列的五处（查找列、查询给出的列、策略给出的列、策略按它问的列、代谁行事所沿的列）同样；
  - 登录者的错：仓库里每个登录者的例子，连同与别的登录者成对出现的，都换到每个会提到登录者的位置再判一遍，26 条检查各自单独报出过；
  - 只用公开接口、两种数据库：清单给谁看、规则里问凭证、规则里替别人问，三种都打不开。

## 类别普查

靠「哪里写了条件、哪里提到登录者」的检查与读取：

| 处 | 人口取自 | 状态 |
|---|---|---|
| 登录者重名、`only` 重名、凭证声明两种类型、实体两种样子、列不属于这一行、列与声明不同（`C2`） | `all_written` | covered |
| 具名条件重名、具名条件里问别的表（`C2`） | `all_written` | covered |
| 用到的实体不在任何模块里（`C2`） | `all_written` 的行、`Beside`、`HowMany`，加声明里的引用 | covered |
| 何时不再算数、放过哪些代码（`C35`）；理由为空（`C37`）；一表两种登录者（`C38`）；替别人问凭证（`C40`）；凭证里的个人数据（`C41`） | `all_written` | covered |
| `is_live` 问的登录者自己带 `even_if_not_live`（`C35`，新增） | `all_written` | covered |
| 盖章的人不在场（`C15`）：决策交出的行 | 各交互的 `appends` | covered |
| 盖章的人不在场（`C15`，新增）：规则生的行 | 每种起因的派生树 | covered |
| 声明当时就记下的错，凭证类型里的也算 | `ModulePlan::mistakes` 加 `all_written` 的凭证 | covered |
| 生成摘要要用的密钥（`digest_keys`） | `Program::expressions` | 不适用：不是启动检查的判断；读库不支持摘要 |
| 清单打印的凭证与登录者 | 清单自己收 | 不适用：不下结论 |

## Red-first

- `bash scripts/escape-proof.sh src/internal/examples 508b4e37 '*wherever*'` → `ESCAPE-PROOF: red [test-failure]`，两条都红。
- `bash scripts/escape-proof.sh src/internal/examples 508b4e37 'a column is looked for*'` → `ESCAPE-PROOF: red [test-failure]`。
- `bash scripts/escape-proof.sh src/internal/examples 508b4e37 'a row that a rule makes*'` → `ESCAPE-PROOF: red [test-failure]`。
- `bash scripts/escape-proof.sh src/internal/examples/writes 508b4e37 'none of them is opened'` → `ESCAPE-PROOF: red [test-failure]`，新加的三种在两种数据库上都打开成功。
- 四条命令在修复提交上 → `ESCAPE-PROOF: green`。
- 反证：把 `all_written` 里的每一处逐一拿掉，每一处都有测试变红。
