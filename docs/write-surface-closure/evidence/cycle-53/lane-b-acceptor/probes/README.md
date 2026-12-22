# 探针

每个 `.mbt.txt` 去掉 `.txt` 后放进 `edb1d33` 检出的 `src/migration/`，用 `moon test --target native <各文件>` 或 `--target js` 合成一次调用。它们只打印，不断言；用到本路测试文件里的辅助函数。两个目标的输出（排序后）逐行相同，存在 `output.txt`。

| 文件 | 行首 | 试的是什么 |
|---|---|---|
| `zz_ba_rsm` | `ZBA` | 状态机的 handle 报出的列与声明的不同时，运行时与迁移各写什么 |
| `zz_bb` | `BB1` | 批准 `StateOnly` 之后更新来源、再重建 |
| | `BB2` | 同一（id，目标）上，状态机换成别的计算再换回来；中间去掉再声明 |
| | `BB3` | 作用在实体、关系上的 `Custom` 与 `KeyedProjection` 改版本 |
| | `BB4` | 交回的输出种类与目标不相配，或给 `Skip`；整体与分批；换 id 与不换 |
| | `BB5` | 有旧格式的键时换 id 或改版本 |
| | `BB6` | 记录的身份改变：列出的、删掉的是不是全部行；少批准一行 |
| `zz_bc` | `BC1` | `_isDeleted_` 在实体、关系、视图的目标里：列给审批的与实际删的 |
| | `BC2` | 换 id 的 `Transform` 作用在多对多、外键内联、对称的关系上 |
| | `BC3` | 目标是一列、两列的属性组与单个属性时交回 `Value` |
| `zz_bd` | `BD1` | 数据来源 → 事件来源 → 行全部没有了 → 数据来源 |
| | `BD2` | 同一条记录上两个计算对调各自的列 |
| `zz_be` | `BE1` | 普通的改版本，两个来源对调产出的行；中间删掉行与不删 |
| `zz_bf` | `BF1` | 来源在按事件产出的期间被删 |
| `zz_bg` | `BG1` | 换 id 时，前一个 `Transform` 的记录读不懂 |
| | `BG2` | 计算第一次落到某个目标，三种决定各一次，别处留有同 id 的状态 |
| | `BG3` | 以整数、布尔、空给出 `_isDeleted_` |
| `zz_bh` | `BH1` | 目标含 `_isDeleted_` 而一行都不删，或 diff 时模拟做不了 |
| `zz_bi` | `BI1` | 另一个 id 的记录里写着应用的行 |
| `zz_bj`、`zz_bj_fix` | `BJ1` | 目标是视图自己声明的列；这两个文件不依赖本路的测试，可以放到基线上 |

除 `zz_bj` 外，各文件共用 `zz_bb`、`zz_bc` 里的辅助函数，要一起放。`BC1` 的「view set」只交回 `_isDeleted_`，因为没有计算能写视图自己的列（`BJ1`）。`view-columns-2b96e69.txt` 是 `BJ1` 在基线上的输出。

`before-fix.txt`：`zz_bb`、`zz_bd`、`zz_be`、`zz_bf`、`zz_bg` 在 `248dadb` 的产品代码（状态与行的修复之前）配 `edb1d33` 的测试文件上的输出。`rsm-2b96e69.txt`：`zz_ba_rsm` 在基线上的输出。`zz_c51_migration_owner`（复评 c51 的探针）在 `edb1d33` 上的输出在 `c51-migration-owner.txt`。
