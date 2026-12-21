# 写入口人口：M-02 之后新增的公开符号（REQ-01）

本文件登记 M-02 之后新增的公开符号，表头与 `population.md` 第 3 节相同，编号接在 HX-126 之后（设计契约 1 B (5)，复评 c25）。`population.md` 不改。契约 1 B (5) 的取数命令同时检索 `population.md` 与本文件；M-07 第 (2) 步重新派生时，本文件的行按新增行处理。

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| HX-127 | M-03 第 (2) 步新增 | `Controller::storage` | `src/runtime/pkg.generated.mbti:439`（定义 `src/runtime/controller.mbt:1469`） | 交出句柄：returns（`@storage.ERStorage`） | 本项关闭（处置：加闸） | 取代 HX-053（公开字段 `Controller.storage`，该字段改为私有）。设计 D-03：`Controller.storage` 改为私有字段，另设带 `@kernel.Cap` 参数的访问器，M-03 第 (2) 步。加闸由契约 1 B (3) 判定。 |
