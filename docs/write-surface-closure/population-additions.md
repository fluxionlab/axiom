# 写入口人口：M-02 之后新增的公开符号（REQ-01）

本文件登记 M-02 之后新增的公开符号，表头与 `population.md` 第 3 节相同，编号接在 HX-126 之后（设计契约 1 B (5)，复评 c25）。`population.md` 不改。契约 1 B (5) 的取数命令同时检索 `population.md` 与本文件；M-07 第 (2) 步重新派生时，本文件的行按新增行处理。

| 编号 | 来源 | 符号 | 位置 | 到达的汇点 / 交出的句柄 | 归类 | 依据 |
|---|---|---|---|---|---|---|
| HX-127 | M-03 第 (2) 步新增 | `Controller::storage` | `src/runtime/pkg.generated.mbti:439`（定义 `src/runtime/controller.mbt:1469`） | 交出句柄：returns（`@storage.ERStorage`） | 本项关闭（处置：加闸） | 取代 HX-053（公开字段 `Controller.storage`，该字段改为私有）。设计 D-03：`Controller.storage` 改为私有字段，另设带 `@kernel.Cap` 参数的访问器，M-03 第 (2) 步。加闸由契约 1 B (3) 判定。 |
| HX-128 | M-03 第 (3) 步新增 | `ExternalBlobReadError` | `src/storage/pkg.generated.mbti:83`（定义 `src/storage/blob_store.mbt:492`–`:498`）；根门面同名重导出 `src/pkg.generated.mbti:575`（按 `population.md` 第 1 节，重导出不另成行） | 无：类型，不是可调用的符号；两个变体的载荷是 `String` 与 `StorageError`，都不在句柄基础集里 | 未归类 | 派生自 HX-116、HX-118、HX-119：设计 D-16 (iii) 要求这三个访问器加闸时保留一个按描述符取载荷的只读入口，D-20 (i) 定下本类型是该入口的错误类型。处置与裁定步：见第 28 圈 A 路工作者提案「偏离」一条；按契约 1 B (5)「新符号的行」与 C 类「裁定时点」，裁定在 M-07 第 (3)–(5) 步。 |
| HX-129 | M-03 第 (3) 步新增 | `ERStorage::read_external_blob` | `src/storage/pkg.generated.mbti:300`（定义 `src/storage/blob_store.mbt:511`–`:527`） | 无：方法体只读私有字段 `blob_store` 并调 `ExternalBlobStore::get`（`:518`），不调 `put`、`delete`，不到达汇点集；返回 `Bytes`，不交出存储，签名不含 `@kernel.Cap` | 未归类 | 派生自 HX-118、HX-119（设计 D-16 (iii)、D-20 (i)(ii)）。处置与裁定步同 HX-128。 |
| HX-130 | M-03 第 (3) 步新增 | `Controller::read_external_blob` | `src/runtime/pkg.generated.mbti:407`（定义 `src/runtime/controller.mbt:1189`–`:1194`） | 无：方法体只有一句 `self.storage.read_external_blob(descriptor)`（`:1193`），即对控制器自己的 `ERStorage` 调 HX-129；返回 `Bytes`，签名不含 `@kernel.Cap` | 未归类 | 派生自 HX-116（设计 D-16 (iii)、D-20 (i)(iii)）；转发 HX-129。处置与裁定步同 HX-128。 |
