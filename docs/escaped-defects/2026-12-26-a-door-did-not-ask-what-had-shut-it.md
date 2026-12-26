# 选行时拿起因与那一行相比，门关上以后就没有再问

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check
lanes: wbtest, pg
status: closed
fix-commit: a79c7a0656cc3fb7c305cece18a6f26c64964504
```

## Escaped defect

- 声明：`each(..)` 写了 `door=closed(..)`，选行的条件里有一项同时说到起因与那一行，例如「这一行的数小于这次派发带来的数」。
- 症状：门关上以后，把一行改得小于那个数，答「办成了」。这一行进了组，没有人处理它，也没有提示。条件写常数时，同样的改动以写明的码拒绝。打开时两种都不提示。
- 层：打开时的检查。
- 根因：行被写时要再问一次它进没进组。那时起因已经不在，凡提到起因的整项都先去掉。去掉以后剩下的条件，这一行改之前就成立，于是当成「原来就在里面」放行。
- 修复：打开时拒绝。写明关门的集合，选行的条件里不许有一项既说到起因又说到那一行；话里说出是起因的哪一项，并让人把相比的那个数存成那一行自己的列，或写明门还开着。
- 照旧的：只说到那一行的一项；只说到起因的一项，对所有的行都一样。后者不成立时，这一次没有行被处理，而门照样关上，再要进来的以写明的码拒绝。
- 不建议的改法：选行时不设条件、在做什么里再用 `when` 略过。那样「全部的行」都在组里，后来改得符合的行不算进来，仍旧没有人处理。话里因此没有提它。
- 最近的现有测试：`src/internal/examples/writes/several_refused_wbtest.mbt`，选行只凭那一行的状态。
- 逃逸证明：该文件在 `98a84966` 上通过。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：选行的例子里没有「一项里既有起因又有那一行」。
- 类别普查：

  | 选行的一项 | 写明关门 | 门还开着 |
  |---|---|---|
  | 那一行的列比常数、比自己的另一列 | added，准 | 准 |
  | 只说起因的一项 | added，准 | 准 |
  | 那一行的列比起因的一项 | added，拒绝 | added，准 |
  | 「那一行怎样，或者起因怎样」 | added，拒绝 | added，准 |
  | 「那一行自己还算数，或者起因怎样」 | added，拒绝 | added，准 |
  | 那一行就是起因点名的那一个 | added，拒绝 | added，准 |
- red-first 证明：`AXIOM_LAYERS=1 bash scripts/escape-proof.sh src/internal/examples/writes 98a84966 'who is behind a door that is shut*'` → `red [test-failure]`；修复后 `green`。
- 最小 schema 复现：`src/internal/examples/writes/behind_doors_wbtest.mbt`。
- 依赖缺陷（仅 C2）：不适用。
