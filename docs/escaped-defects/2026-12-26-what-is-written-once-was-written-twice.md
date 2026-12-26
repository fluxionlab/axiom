# What is said to be written once was written twice

```escaped-defect
issue: #63
tier: full
mechanism: admission-policy
module: check, model
lanes: wbtest
status: closed
fix-commit: caa030b15e0f8de5cdd459ff4f73f420d200b859
```

## Escaped defect

- 症状：`shared_with(列, 引用.written_once())` 让引用指向的人也看到一列个人数据。引用是可以改的，写了 `written_once` 就是说它只写一次，于是只多一个人看到。规则没有问它还空不空就写，应用照常打开。第一次写成甲，第二次写成乙，两次派发都成功：甲看过了，乙也看得到，也没有任何提示。
- 证据：`a5cc1534` 上，两次派发都答完成，SQLite。
- 影响：每一条写这种引用而没有先问的规则。写声明的人以为框架已经查过。
- 层：打开时的检查（`src/internal/check`）。
- 根因：`Field::written_once` 的说明写着「每条写它的规则都先问它还空着，打开时检查」，而这条检查从来没有写。已有的 C18 只看引用本身：可以为空、出生时没有。
- 修复：新检查 `C18.written_twice`。每条规则的每个分支，只要写这一列（`set`、`set_if_given`、`rewrite`，写成空也算），就要在自己的 `when(..)` 条件里以「并且」的形式问这一行的这一列还空着；对许多行做事的规则，写在 `where_` 里也算，因为每一行锁住以后会再问一次。只在「或者」的一支里问的不算。拒绝的话写明是哪条规则、哪一列、怎么改。
- 有意放行的一处：造行时就把它填上。这一行此前没有给过任何人，多看到的仍然只有一个人。说明原来写「出生时没有」，一并改准。
- 最近的现有测试：`src/internal/examples` 的 `shared_once` 与 `shared_kept`，只看声明打不打得开，里面没有写它的规则。
- 逃逸证明：在 `a5cc1534` 上用它自己的测试跑 `moon test --target native src/internal/examples -F 'each example is opened*'` → 通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：例子列了引用的各种写法，没有列写它的规则。
- 类别普查（一条规则写到一列的各种途径，取自 `EffectPlan` 与 `StepPlan::branches`）：

  | 途径 | 状态 |
  |---|---|
  | `set` 写一个人 | added：`written_twice` |
  | `set` 写成空 | added：`written_twice_empty` |
  | `rewrite`，决策交出的新版本里有这一列 | added：`written_twice_rewritten` |
  | `set_if_given` | covered：C30 不许载荷带会变的引用，写不出来；检查里仍算作写 |
  | 对许多行做事 | added：`written_twice_each` |
  | 条件只在「或者」的一支里，或问的是反面 | added：`written_twice_or`、`written_twice_not` |
  | 写在后一支，只有前一支问过 | covered：`written_twice_second_branch` |
  | 问的是引用所指的另一行，直接问或写在有名字的条件里 | covered：`written_twice_above`、`written_twice_above_named` |
  | 规则写在接线处、定时器、外部过程的各种结局里 | covered：`written_twice_wired`、`written_twice_when_due`、`written_twice_answered` |
  | 造行时填上（`born`、`or_born`、决策交出的行） | 放行：`written_at_birth` |
  | `moves`、`remove` | 不写引用 |

  每个打不开的例子旁边都有一个改好以后能打开的：直接问、与别的条件并在一起问、用有名字的条件问、写在 `where_` 里问。
- red-first 证明：`bash scripts/escape-proof.sh src/internal/examples/checks a5cc1534 'each is opened*'` → `red [test-failure]`，上表六个例子都打开了；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/checks/promised_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
