# 两种声明写与不写结果一样，说明里却说要写

```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: model, plan
lanes: wbtest, compile
status: closed
fix-commit: f06257d2cb47b90f57665f8b6a86692cc9989134
```

- 现象：`done(ignoring=..)` 的说明写着，造的行能生在几个状态时，要在这里写明不告诉调用者的是哪一个；不写也照样打开。`See::even_if_hidden(..)` 的说明写着，那边的策略可能不让他看这一行，这里照样给他看；不写也照样给他看。
- 根因：两项都只存进计划，没有一条检查问有没有写，查询与派发也不看。待审的人以为写了的才是，没写的那些没有任何提示。
- 修复：删去这两项声明，由待审清单自己认出并逐条列，不拒绝。`f06257d2` 删 `ignoring`，`even_if_hidden` 在它之前的 `fae51f64` 里删。
- 回归测试：`src/internal/examples/let_in/state_untold_wbtest.mbt` 的一条，`src/internal/examples/let_in/shown_there_wbtest.mbt` 的两条，都是该列的列出、不该列的不列。旧写法编译不过，守在 `scripts/must-not-compile/src/refused/old_ways.mbt`。
- red-first：没有同一条测试的先红后绿，因为修复把声明删掉了。修复以前的证据：在应用这一面的普查里，把 `ignoring` 收到的东西丢掉，`src/internal/examples/seldom` 全绿；对 `even_if_hidden` 同样做，`src/internal/examples/let_in` 全绿。
- 判别力：把 `even_if_hidden` 换成的那一节改坏两处，`shown_there_wbtest.mbt` 都变红。
