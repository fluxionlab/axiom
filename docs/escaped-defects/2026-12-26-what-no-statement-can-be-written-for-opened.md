# An application opened with conditions no statement can be written for, and every dispatch broke

```escaped-defect
issue: #63
tier: lightweight
mechanism: compile-validation
module: app, read
lanes: wbtest, pg
status: closed
fix-commit: d5e5c7a7502c0a1548e4ca68183f3c508a6adad9
```

谁算数（`live`）、哪些行是我的（`mine`）、策略、查询与等待里的条件要拼成 SQL。条件里用了拼不出来的东西（设置、收到的时刻、日历运算、最近的那一个等）时，应用照常打开，之后每次派发或提问都中止。本来有一个收集「还做不到的」的函数，但它已经是空的。

修复：打开时用以后真正拼 SQL 的那些函数，把应用会用到的每条语句各拼一次，拼不出来就拒绝，写明是哪个声明、哪一处、用了什么。没有另写一份「哪些不支持」的清单，所以读侧多支持一种、少支持一种，这里都不用改（`src/internal/read/unwritten.mbt`）。

- 回归测试：`src/internal/examples/writes/declared_wbtest.mbt` 的 `what the database cannot be asked refuses the application, wherever it is asked`（`live`、`mine`、策略、查询、次序、等待、最近的一个 × 四种写不出来的东西，两种数据库）；同一文件的 `none of what the listing leaves out keeps an application from being opened` 看住不误拒
- red-first（`AXIOM_LAYERS=1`）：`bash scripts/escape-proof.sh src/internal/examples/writes 8458df52 'what the database cannot be asked*'` → `ESCAPE-PROOF: red [test-failure]`，逐个列出打开了的；修复后 → `ESCAPE-PROOF: green`
