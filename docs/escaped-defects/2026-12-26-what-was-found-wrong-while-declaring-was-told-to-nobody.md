# What was found wrong while something was declared was told to nobody, and rules were never done

```escaped-defect
issue: #63
tier: full
mechanism: compile-validation
module: check, plan, model
lanes: wbtest, pg, ci-gate
status: closed
fix-commit: 8940c428aa944848e3701d082c1ca92c331096c1
```

## Escaped defect

- 症状：在一个模块里用 `when_asked` 给别的模块的交互（或哪个模块都没有放的交互）绑规则，应用照常打开，派发返回成功，绑的规则从来不执行。另有两种记下了却没有人听的错：分组里放了不能放的列或引用，说一组列是某人的而里面没有个人数据；还有记录（载荷、列、答复、查询、设置、凭证的类型）里查出的任何错。
- 证据：在 `8458df52` 上，`none of them is opened` 失败，第一行是 `SQLite, rules for an interaction of another module: done`；另一条测试逐个列出没有报出来的。
- 层：plan（错误存在哪里），check（谁来报），model（在哪里记下）。
- 根因：声明时就能看出的错先记下来，打开时再报。报的一侧手写了要听的代号，记的一侧用的代号更多；记录里存的那一份根本没有人读。
- 修复：代号清单删掉，记下的一律报。错误的种类是一个枚举，记的地方一处一种；计划里新加一处存错误的字段而没有读，编译不过。
- 最近的现有测试：`src/internal/examples/examples_wbtest.mbt` 的 `without any one of the checks some example is not refused as it should be`。
- 逃逸证明：在 `8458df52` 的检出上原样跑这条测试，绿。
- 逃逸类别与子类：A5 判定器缺口。
- 类别依据：它从登记的检查出发逐条核对，没有登记的看不到，与被测的代码漏的是同一处。
- 测试体系的修复：要有例子的种类取自枚举本身，不取自清单；`scripts/ci.sh` 核对两个记错的地方不共用一种。
- 类别普查：全部种类与全部存放处见 `src/internal/examples/unfit_wbtest.mbt`（每种一个）与 `src/internal/examples/writes/unfit_wbtest.mbt`（各存放处），都是 covered。外部过程请求项与查询结果项的类型也会查，没有单独的例子。
- red-first 证明（`AXIOM_LAYERS=1`；前一条不用数据库，后一条两种都试）：`bash scripts/escape-proof.sh src/internal/examples/writes 8458df52 'whatever is wrong where*'` 与 `'none of them is opened'` → 都是 `red [test-failure]`；修复后都是 `green`。
- 最小 schema 复现：在测试文件里。
- 依赖缺陷（仅 C2）：不适用。
