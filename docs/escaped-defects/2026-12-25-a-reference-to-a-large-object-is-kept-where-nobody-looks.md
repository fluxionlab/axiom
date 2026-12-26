# 大对象的引用写进没有声明的列，内核就认不出来

```escaped-defect
issue: #27
tier: full
mechanism: compile-validation
module: core, storage
lanes: compile, facade-e2e
status: closed
fix-commit: f7ce6abf
```

本条关闭写面关闭任务账本的 OOS-134。

## Escaped defect

- 症状：`Lookup` 把声明了 `ExternalBlobRef` 的列抄进一个普通列，抄过去的是一段描述，不是内容；动作把读回来的描述写进普通列、JSON 列也一样。读的人看到一段 `{"__axiom_blob_ref__":true,…}`，内核则不知道那里有一个引用：原来那一行删掉，内容就可能被删，副本指着没有的东西。
- 证据（测试输出，修复之前，native 与 js 相同）：`compiled`，应为 `Lookup copies 'Source.text', which is declared ExternalBlobRef, into 'Host.copy', which is not`；写进普通列与 JSON 列的两种都是 `written`，应为 `refused`。
- 层：core（编译时能看出的）、storage（写入时）。
- 根因（机制，而不是看得见的失败）：`ExternalBlobRef` 只管「写进这一列的长内容存到哪里」，没有人管它的描述又被写到哪里。
- 修了两次：`ff297a27` 只拒绝了 `Lookup`，写入时一律报错；`f7ce6abf` 补上其余编译时看得出的抄法。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：无；应由 `compile` 与 `facade-e2e` 负责。
- 逃逸证明（escape-proof 命令与结果）：不适用，没有相近的测试。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试里引用只出现在声明了它的列。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/core/external_content_copies_test.mbt`：逐个看 `ComputationSpec` 与补丁算式的每一种，凡是把一列原样抄出去的各一格，乘「目标声明了、没有声明」。
  - `src/core/open_schema_compile_test.mbt` 的 `a Lookup copies an ExternalBlobRef property only into another one`。
  - `src/large_objects_test.mbt` 的 `large objects: a field that is not declared for it refers to none` 与 `large objects: a computation copies a reference only into a field that is declared for it`。
- 类别普查（修复后）：

  | 引用从哪里来 | 状态 |
  |---|---|
  | `Lookup` 的投影；`Min`、`Max`、`LatestBy` 的取值列，沿关系取的也算 | 目标没有声明的，编译拒绝；目标是字典的一律拒绝 |
  | 状态机补丁里的 `HostField`、`EventPath`（触发行的列、事件的载荷项）、`Scalar` 的列、`If` 与 `Coalesce` 的各支 | 同上 |
  | 计时器与外部过程的补丁，写法同上 | 同上 |
  | 经视图或合并实体读、写 | 同上，按各层合起来的声明看 |
  | `Transform`、`KeyedProjection`、`StateMachine`、`RealTime`、`Custom`、字典的计算：值由回调给出 | 编译时看不出，写入时报 `InvalidRecord` |
  | 外部过程的结果（`OutcomePath`） | 同上 |
  | 计数、求和、平均、`Every`、`Any`、`ScopedSequence` | 给出的是数或真假，不抄 |
  | 动作、客户端载荷，写进普通列 | 写入时报 `InvalidRecord` |
  | 嵌在 JSON 列里 | 同上 |
  | 应用自己拼的、登记里没有的 | 同上 |
  | 登记里有、正在删的 | 报 `RetryableConflict`，派发自动重试 |

- 现在的做法：引用只能写进声明了 `ExternalBlobRef` 的列，而且要在登记里。写的事务锁住那条登记。
- 没有查的：引用若来自客户端的载荷，内核只核它在登记里，不核这个人能不能碰它。写进升级说明第 9 节。
- red-first 证明，测试文件放进停在 `fd955cda` 的工作树里再跑，`<t>` 是 native 与 js：
  - `bash scripts/escape-proof.sh --target <t> src/core fd955cda 'what is declared ExternalBlobRef is copied*'` → `ESCAPE-PROOF: red [test-failure]`，两个目标都是；十四种抄法全是 `compiles`。
  - `bash scripts/escape-proof.sh --target <t> src/core fd955cda 'a Lookup copies*'` → `ESCAPE-PROOF: red [test-failure]`，两个目标都是。
  - 写入时的那两条在 `src/large_objects_test.mbt`：`bash scripts/escape-proof.sh --target <t> src fd955cda 'large objects:*'` → `ESCAPE-PROOF: red [test-failure]`，两个目标都是；18 条里 16 条失败，这两条都在内。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
