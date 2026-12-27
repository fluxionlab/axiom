# 几条引用里有一条：说了可以没有的被拒，没说的反而放行

```escaped-defect
issue: #63
tier: full
mechanism: error-classification
module: engine
lanes: wbtest, pg
status: closed
fix-commit: 0a73626fe6d3c3df887f88727c2e13f202499cfe
```

- 现象：`points_to_one()` 要求几条引用里恰有一条。一条也没填的行照常提交，不出声；写了 `or_none=true`、说明可以没有的，一条也没填反而整次派发被拒。决定交出的行与规则生的行都一样。填了两条的一直是对的。
- 根因：计划里这一项是 `(Array[String], Bool)`，那个 Bool 没有名字。声明一侧写的是「可以没有」，引擎收尾时当「必须有」读，两头各猜各的。
- 修复：换成有名字的 `OneOfPlan { columns, may_be_none }`，读的地方按名字取，收尾改为 `n > 1 || (n == 0 && !may_be_none)`。
- 最近的现有测试：`src/internal/examples/writes/groups_wbtest.mbt` 的 `one of several references, and somebody without an account`：只核对编译出来的计划，没有派发过。计划里是 false，读者看不出它该读成哪一个意思。
- 逃逸类别与子类：B3 层次不对。缺的是派发这一层：计划对，读计划的地方反，只看计划的例子看不见。 声明侧按程序列出每个函数、可选参数与可选值，标出有没有派发过的例子，没有的补在 `src/internal/examples/seldom`。
- 类别整改：把不带名字的元组与没有标名字的构造参数按程序列了一遍（30 个包，47 处元组）。跨包又是 Bool 的都改成有名字的字段（`InOrder`、`LooksAt`、`Personal(on_record~)`），改时各处读法逐个对过，没有再查出反的。
- 新增测试：`src/internal/examples/writes/one_or_none_wbtest.mbt`：必须有与可以没有两种，各由决定与规则生行，填零条、一条、两条，两种数据库。
- 逃逸证明：`bash scripts/escape-proof.sh src/internal/examples/writes f263dff8 'one of several references has*'`，native 与 js 都是 red [test-failure]，SQLite 与 PostgreSQL 各红一条；修复提交上绿。
