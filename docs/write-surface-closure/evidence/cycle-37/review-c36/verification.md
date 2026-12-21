# 复评 c36 的核验（第 37 圈）

读的是任务分支 `36c619f`（工作树干净）。暂存只用本角色的子目录。改写前的快照是 `evidence/snapshots/review-c36/`。

## 文件

| 文件 | 内容 |
|---|---|
| `01-p1-edge-table-staleness.txt` | `stale_check.py` 对 P1 的输入表 `evidence/cycle-6/derive/sink-encl.tsv`：`0a81e35` 上 140/140 对得上（正对照），`36c619f` 上 75 行过期、退出码 1 |
| `stale_check.py` | 上述门禁：每行记录的 `文件:行` 在给定提交上须含记录的声明名 |
| `census.sh`、`03-census.txt` | 本次用到的取数，逐节带命令：铸造点、根包测试的铸造与第 (3) 步两个符号的 13 处及其所在顶层项、R-07 触发单元、`attach`、README 直写、基线 `.controller.` 直写文件、N-25 的调用方、设计大小 |
| `encl.py`、`02-mint-site-enclosing.tsv` | 1344 处测试铸造点各自所在的顶层项。局限：只认顶层项，回调体（如 `encap_prop_custom_cb`）认不出，所以不用作「是否在回调体里」的检测器，只作普查 |
| `04-review-frequency.md` | 负责人问的复评频率：逐次分类、判断、余下复评圈数 |

## 核对的要点与结果

1. **R-07 两种读法的分辨力。** 第 36 圈两份判定里的 21 处：按本次释义触发 1 个单元（根包 `src/v2_patch_and_rsm_contracts_test.mbt:1448`，在 Custom 回调体里，`set_internal_state` 是被测对象）；按宽义 0 个。根包里 `set_internal_state` 的测试调用只有这 1 处（`03` 第 4 节）。
2. **第 (3) 步两个符号的 13 处**（`03` 第 3 节）：8 处 `register_computation(`、5 处 `register_handle(`，所在顶层项都是 `async test` 或 `async fn verify_*_suite`，调用写在函数体里，不在回调体里。
3. **报告一 #1（P1 静默出错）。** 证实，而且比报告在 `777da16` 上测的 69 行更多：本提交上 75 行。
4. **报告一 #3（`attach`）。** 证实：`src/async_computations/engine.mbt:81` 仍调用 `register_computation`。
5. **报告一 #10（N-25）。** 不成立：原子比较并交换（RecordField 一路）的非测试调用方是 `ActionWriteContext::atomic_compare_and_set` 与 `ERStorage` 的两个已加闸的方法，不经 `ComputationContext`（`03` 第 8 节）。
6. **报告二第 2 节第 1、4 项。** 证实：README 非 `wctx.` 的直写 15 处；基线上含 `.controller.<直写>(` 的测试文件 4 个。
7. **B (7) 的规模。** 非测试、非内部源码的铸造点 358（`03` 第 1 节），与第 36 圈验收记录一致。
8. **设计大小**（`03` 第 9 节）：`design-d3` 52,631 字节，`review-c36` 187,157 字节。

## 未核实、沿用报告数的地方（设计里标「取数，未复跑」）

- 重叠单元 20 个、`Controller` 一侧 42 组；M-05 第二类 47 个单元、`G_seg` 248；`ManagedRuntime` 接收者 6 个测试文件：报告二。
- M-04 末要重裁的已锁定非关闭行至少 9 行：报告一 #8。
- 派生全链在改过的树上失败的两处：报告二第 2 节第 9 项。本次只核了 P1 的输入表，派生全链由 M-04 第 (2a0) 步重建时实测。
