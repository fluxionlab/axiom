# 复评 c36 的核验（第 37 圈）

读的是任务分支 `36c619f`（工作树干净）。暂存只用本角色的子目录。改写前的快照是 `evidence/snapshots/review-c36/`。

## 文件

| 文件 | 内容 |
|---|---|
| `01-p1-edge-table-staleness.txt` | `stale_check.py` 对 P1 的两张输入表（`evidence/cycle-6/derive/` 的 `sink-encl.tsv`，`all-edges2.tsv` 的被调与调用两侧）：`0a81e35` 上全部对得上（正对照），`36c619f` 上 75、87、76 个声明过期，退出码 1 |
| `stale_check.py` | 上述门禁：每个记录的声明，其 `文件:行` 在给定提交上须含记录的声明名。第一稿只认三列的表，对 `all-edges2.tsv` 报格式错误；改为也认 `文件:行` 一列的写法后重跑 |
| `census.sh`、`03-census.txt` | 本次用到的取数，逐节带命令：铸造点、根包测试的铸造与第 (3) 步两个符号的 13 处及其所在顶层项、R-07 触发单元、`attach`、README 直写、基线 `.controller.` 直写文件、N-25 的调用方、设计大小 |
| `encl.py`、`02-mint-site-enclosing.tsv` | 1344 处测试铸造点各自所在的顶层项。局限：只认顶层项，回调体（如 `encap_prop_custom_cb`）认不出，所以不用作「是否在回调体里」的检测器，只作普查 |
| `04-review-frequency.md` | 负责人问的复评频率：逐次分类、判断、余下复评圈数 |

## 核对的要点与结果

1. **R-07 两种读法的分辨力。** 第 36 圈两份判定里的 21 处：按本次释义触发 1 个单元（根包 `src/v2_patch_and_rsm_contracts_test.mbt:1448`，在 Custom 回调体里，`set_internal_state` 是被测对象）；按宽义 0 个。根包里 `set_internal_state` 的测试调用只有这 1 处（`03` 第 4 节）。
2. **第 (3) 步两个符号的 13 处**（`03` 第 3 节）：8 处 `register_computation(`、5 处 `register_handle(`。原始检索里 13 行都只缩进 2 格，即顶层项的函数体；所在顶层项都是 `async test` 或 `async fn verify_*_suite`。不在回调体里。
2a. **范围裁定在全体上的结果**：第 36 圈验收者的 B 类比对（`evidence/cycle-36/acceptor/02-checks.txt` 第 289 行），自 `e225a67` 起改动或新增的文件 99 个：相同 93，不同 3（`README.mbt.md` 与 M-01 的两个第二类文件），新增 3。
3. **报告一 #1（P1 静默出错）。** 证实，而且比报告在 `777da16` 上测的 69 行更多。本提交上：`sink-encl.tsv` 140 个声明里 75 个过期；`all-edges2.tsv` 被调一侧 205 个里 87 个过期，调用一侧 232 个里 76 个过期。`0a81e35` 上三项都是 0（`01`）。
4. **报告一 #3（`attach`）。** 证实：`src/async_computations/engine.mbt:81` 仍调用 `register_computation`。
5. **报告一 #10（N-25）。** 结论是不进第 (6) 步的红测试，依据经读码重核（顾问指出第一稿只看了一跳）：
   - N-25 的列校验是 `validate_mutable_record_atomic_column`（`src/storage/atomic.mbt:107`），只被 `atomic_increment_in_tx`、`atomic_compare_and_set_in_tx` 的 `RecordField` 分支调用（`:155`、`:461`）。
   - `ComputationContext` 的原子写（TR-148、TR-149）经 `atomic_*_global_in_tx`，这两个包装把目标固定为 `AtomicTarget::GlobalKey(key)`（`:716`、`:753`），到不了 `RecordField` 分支。
   - 到达 `RecordField` 分支的非测试调用方是 `ActionWriteContext::atomic_increment`、`atomic_compare_and_set`（`src/runtime/controller.mbt:915`、`:946`），以及 `ERStorage` 已加闸的非事务形式。
   - TR-160、TR-161 的汇点 `atomic_delta_in_tx`、`compare_and_set_record_in_tx`（`src/storage/concurrency_primitives.mbt:1645`、`:85`）不用这个校验；它们的列由 D-19 的「列（含内联外键列）」覆盖。
6. **报告二第 2 节第 1、4 项。** 证实：README 非 `wctx.` 的直写 15 处；基线上含 `.controller.<直写>(` 的测试文件 4 个。
7. **B (7) 的规模。** 非测试、非内部源码的铸造点 358（`03` 第 1 节），与第 36 圈验收记录一致。
8. **设计大小**（`03` 第 9 节）：`design-d3` 52,631 字节，`review-c36` 187,157 字节。

## 未核实、沿用报告数的地方（设计里标「取数，未复跑」）

- 重叠单元 20 个、`Controller` 一侧 42 组；M-05 第二类 47 个单元、`G_seg` 248；`ManagedRuntime` 接收者 6 个测试文件：报告二。
- M-04 末要重裁的已锁定非关闭行至少 9 行：报告一 #8。
- 派生全链在改过的树上失败的两处：报告二第 2 节第 9 项。本次只核了 P1 的输入表，派生全链由 M-04 第 (2a0) 步重建时实测。
