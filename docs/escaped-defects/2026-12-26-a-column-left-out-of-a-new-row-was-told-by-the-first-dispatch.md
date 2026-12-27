# A column left out of a new row was told by the first dispatch

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check
lanes: wbtest
status: closed
fix-commit: 0d56e52d52cd32ac1b5007f3ff8234fc83ea2954
```

## Escaped defect

- 症状：规则生一行时漏写一列，应用照常打开。第一次真的生出这一行时派发才中止，报的是应用自己的错「… is not given」。可以为空的列与不可空的列都是这样。
- 证据：`or_born` 分别漏一个不可空的列、漏一个可以为空的列，两个应用都打开，派发都中止；都写上就办成。SQLite。
- 影响：写声明时就能知道的错，留到用户那里；只在少有人走到的分支里生的行，可能很久以后才发现。不会写错数据。
- 层：打开时的检查（`src/internal/check`）。
- 根因：引擎生行时逐列查过，打开时没有同样的一条。
- 修复：新检查 `C20.left_out`。每条规则的每个分支里生的行，凡是要由写规则的人给的列（出生即定的、引用、可改的、状态）都要写。可以为空的也要写：是忘了，还是就要它空，别人看不出来；要空就写 `none()`，拒绝的话里说了。框架自己写的（盖章、计数、派生、尾号）与声明里写了初值的不用给。
- 最近的现有测试：`each is opened, or refused with exactly these words`，里面没有漏写一列的例子。
- 逃逸证明：在修复的上一个提交上用它自己的测试跑 `moon test --target native src/internal/examples/checks` → 通过。
- 逃逸类别与子类：B2 缺实例。
- 类别依据：打开时拒绝的例子已经有一族，这一种不在其中。
- 类别普查（生一行的各种写法，取自 `StepPlan::branches` 与 `Program::caused`；每一种漏一个可以为空的列）：

  | 写法 | 状态 |
  |---|---|
  | 规则的分支里 `born`；后一个分支里；对许多行做事的规则里 | added：`leaves_out_empty`、`leaves_out_second_arm`、`leaves_out_each_row` |
  | `or_born` | added：`leaves_out_or_born` |
  | 没有指名、指名的不在、按键找不到时生 | added：`leaves_out_nobody`、`leaves_out_no_key` |
  | 接在别的行出生、进入状态上的规则 | added：`leaves_out_wired` |
  | 定时器；外部过程的六种结局 | added：`leaves_out_when_due`、`leaves_out_answered` |
  | 决策交出的行 | 交出哪些列要等决策跑了才知道，打开时看不到。照旧由运行时答，可空与不可空相同 |
  | 试验里建库时放的行 | 同上，放的时候当场答 |

  列的种类：可空的引用、出生即定的、可改的，不可空的出生即定的，状态，逐种各漏一次（`leaves_out_each`）；框架写的与有初值的不用给（`says_all`）。
- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/checks 93d06dac 'each is opened*'` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/checks/left_out_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
