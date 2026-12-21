# A computation's write owner was taken from what the application's handle reported, not from the schema declaration

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract, wbtest
status: closed
fix-commit: 718642133fcb9db550d8cfcfe5eff71292c0c84c
```

本条是写面关闭任务（`docs/write-surface-closure/`，下称「该任务」）的执行结论，对应设计发现 F-10 与决定 D-11 (ii)(iii)，在该任务 M-04 第 (3) 步修复。D-11 (i)（两个没有声明的注册入口加能力参数）同一提交落地，它是关闭写面，不是本条的修复。

修复与跟踪：
- 按该任务价值判断 P-13，跟踪去向是该任务的设计与评审账本，不开 issue、不在 issue 上评论。
- 同族的另一条路（异步计算定义自带的目标，设计 F-15）不在本条：它由该任务 M-04 第 (4) 步按 D-12 处理，见下文普查表。

## Escaped defect

- 症状：`ComputationContext` 的写方法（`create_owned_entity`、`update_owned_property`、`compare_and_set_owned` 等）只允许写「当前属主」的目标，属主由调度器从计算 handle 的 `target()` 取得。在修复前的代码上，应用的工厂为一条已声明的绑定构造 handle 之后，下面四种做法都能让这个属主脱离 schema 的声明，并借此写入任何声明都不覆盖的实体或列：
  1. handle 自报一个与绑定无关的常量目标：`setup` 正常结束，一个没有任何计算绑定的事实实体被写入 1 行；
  2. handle 第一次被问时报声明的目标、之后报别的目标：同样写入 1 行（调度器在初始化与传播时重新询问 `target()`）；
  3. 内核读到的 `Properties` 目标与应用共享属性数组：应用之后往数组里加一列，内核持有的属主跟着变成 `properties:Acct.[name,note]`；
  4. `build_handle_from_binding` 把用来比对的那份声明目标原样交给工厂：工厂往它的数组里加一列，返回自报同样加宽目标的 handle，校验通过，钉住的是加宽后的属主。
  另有第五处同根：`ComputationContext::with_owner_scope` 原样保存传入的目标值，调度器把同一个值又交给钩子，改动它就改动了上下文的属主。
- 证据（测试输出）：`src/runtime/computation_owner_pinning_test.mbt` 与 `src/runtime/computation_owner_scope_wbtest.mbt` 在修复前的提交 `85b5b54` 上 6 个测试 5 个失败，失败都在目标断言上：`1 != 0`（前两种做法各写入 1 行），`"properties:Acct.[name,note]" != "properties:Acct.[name]"`（第三种与 `with_owner_scope`），`"accepted with target properties:Acct.[name,note]" != "rejected"`（第四种）；对照（handle 如实报声明目标）通过。输出：`docs/write-surface-closure/evidence/cycle-41/lane-a/01-red-native.txt`、`01-red-js.txt`。设计期在模块之外的同类攻击：`docs/write-surface-closure/evidence/d1/owner-binding/01-before-fix.txt`、`evidence/d1/review-d1/owner-target-shift-outside-module.txt`、`evidence/d2/owner-pinning/02-shared-array-before-copy.txt`、`03-declared-target-widened-by-factory.txt`、`04-owner-scope-probe.txt`。
- 层：runtime（`src/runtime/protocol.mbt`）。
- 根因（机制，而不是看得见的失败）：写授权的依据（属主）来自应用代码的自报值，而且这个值既不对照声明，也不归内核所有。`ComputationRegistry::build_handle_from_binding` 把绑定的目标交给应用的工厂后直接返回工厂的 handle；`resolve_schema_handles` 把它放进调度器的列表；调度器每次需要属主时都调用这个 handle 的 `target()`（`src/runtime/scheduler.mbt` 的三处 `with_owner_scope(Some(target))`）；`with_owner_scope` 与 `ComputationContext::new` 原样保存这个值，`Properties` 的属性数组与应用共享。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：
  - `src/v2_patch_and_rsm_contracts_test.mbt` 的 `computation_context_encapsulation: unauthorized writes from Property and Entity Custom callbacks raise DerivedFieldWriteForbidden on SQLite and real PostgreSQL`：断言上下文写方法拒绝属主之外的写，但属主来自内核内置的 Custom handle，如实报告绑定目标。
  - `src/async_computations/external_process_test.mbt` 的 `ExternalProcess full lifecycle, RecordStateMachine co-ownership, …` 与 `src/async_computations/managed_effects_generative_fuzz_test.mbt` 的 `managed_effects_generative_fuzz (mulberry32, …)`：测试自定义的状态机 handle 自报的目标宽于绑定目标，测试依赖这一点通过，没有断言它应被拒绝。
  - 应负责的 lane：contract（runtime 包黑盒）与 wbtest（`with_owner_scope` 是私有函数）。
- 逃逸证明（escape-proof 命令与结果）：在只含红测试的提交 `1691678`（= `85b5b54` 加两个新测试文件）的检出上运行，三条最近的现有测试在修复前都是 green，即测试跑了但看不见：`bash scripts/escape-proof.sh src 85b5b54 'computation_context_encapsulation*'`、`bash scripts/escape-proof.sh src/async_computations 85b5b54 'ExternalProcess full lifecycle*'`、`bash scripts/escape-proof.sh src/async_computations 85b5b54 'managed_effects_generative_fuzz (mulberry32*'`，各 `Total tests: 1, passed: 1` 与 `ESCAPE-PROOF: green`（`docs/write-surface-closure/evidence/cycle-41/lane-a/06-escape-proof-nearest-tests.txt`）。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：封装测试的机制正常，断言值，也覆盖两个方言。缺的是「属主从哪里来」这一维度：已有测试的属主都来自如实报告的 handle，没有枚举「自报值与声明不符」「自报值随调用变化」「自报值与应用共享可变数组」「工厂改动收到的声明」这几种来源。两个状态机夹具反过来依赖了宽于声明的自报值。
- 要补的覆盖（层、推导方法、目标文件）：runtime 包黑盒契约测试 `src/runtime/computation_owner_pinning_test.mbt`（4 个攻击测试加 1 个对照，SQLite 内存库），白盒 `src/runtime/computation_owner_scope_wbtest.mbt`（`with_owner_scope` 的复制）。维度从「定属主的位置」的检索派生（下表）。模块之外的直接注册由编译失败对照覆盖（`docs/write-surface-closure/evidence/cycle-41/lane-a/outsider_registration.py`，输出 `04-outsider-registration-*.txt`）。两个依赖宽自报值的夹具改为如实声明它们所写的列，断言未改（该任务 `test-changes.md`「第二类」M-04 第 (3) 步一节）。
- 类别普查（修复后；B）：定属主的位置，检索命令 `git grep -nE 'active_owner\s*=|active_owner~|active_owner:|with_owner_scope\(' 718642133fcb -- 'src/**/*.mbt' ':!*_test.mbt' ':!*_wbtest.mbt'`，13 行（`docs/write-surface-closure/evidence/cycle-41/lane-a/07-owner-sites.txt`）；其中 `protocol.mbt` 的 `:176`、`:198` 是两个不带属主的派生上下文（`None`），`:144`、`:153` 是构造函数的参数与字段，其余归入下表：

  | 位置 | 属主的来源 | 状态 |
  |---|---|---|
  | `src/runtime/scheduler.mbt:1736`、`:1985`、`:2106` | 调度器列表里 handle 的 `target()`；列表来自 `resolve_schema_handles`：工厂构造的 handle 经 `build_handle_from_binding` 对照声明并包成 `PinnedHandle`，直接注册的 handle 只能经加闸的两个入口进入 | covered（`computation_owner_pinning_test.mbt` 前两个测试经调度器写入；直接注册见编译失败对照） |
  | `src/runtime/protocol.mbt:207`（字段 `:218`）`with_owner_scope` | 调用方传入的值，保存其副本 | covered（`computation_owner_scope_wbtest.mbt`） |
  | `src/runtime/protocol.mbt:138`（参数 `:144`，字段 `:153`）`ComputationContext::new` | 调用方传入的值，保存其副本；构造函数自 M-04 第 (2) 步起带 `@kernel.Cap` | covered by gate（副本没有单独的测试） |
  | `src/migration/recompute_executor.mbt:4281`、`src/migration/keyset_batch.mbt:1594`、`:1691` | `controller.resolved_handles()` 里 handle 的 `target()`，与调度器同一来源 | covered by construction（同一份已钉住的 handle 列表；没有迁移专用的测试） |
  | `src/async_computations/engine.mbt:837` `handle_async_return` | 异步计算定义自带的目标（设计 F-15） | debt：该任务 M-04 第 (4) 步，决定 D-12（定义改经按 schema 对照的注册入口，`handle_async_return` 再对照一次）；在此之前 `attach` 以一处临时铸造调用加闸的注册入口（`src/async_computations/engine.mbt:85`） |

- red-first 证明（修复后；命令与结果）：
  - `bash scripts/escape-proof.sh --target native src/runtime 85b5b54 'computation owner pinning*'` → `Total tests: 6, passed: 1, failed: 5`，`ESCAPE-PROOF: red [test-failure]`；`--target js` 同（`docs/write-surface-closure/evidence/cycle-41/lane-a/01-red-native.txt`、`01-red-js.txt`）。
  - 复跑红证明要在只含红测试的工作区上：脚本把工作区里该包的全部测试文件覆盖到修复前的检出上，而修复之后 runtime 包的其它测试给加闸的注册入口传能力实参，在 `85b5b54` 上编译不过，从修复后的树直接跑得到的是 `red [compile-failure]`。红测试单独提交为 `1691678`（= `85b5b54` 加两个新测试文件）。复跑步骤（从仓库根目录，`<scratch>` 是任一暂存目录的绝对路径）：

    ```bash
    git worktree add --detach <scratch>/red 1691678
    cd <scratch>/red && TMPDIR=<scratch> bash scripts/escape-proof.sh --target native src/runtime 85b5b54 'computation owner pinning*'
    cd - && git worktree remove --force <scratch>/red
    ```

    这 6 个测试只用 SQLite 内存库。`--target js` 用同样的步骤，检出里先要有 `node_modules`（在其中运行 `bash scripts/ensure-deps.sh`，或链接到已有的）。第 41 圈的红证明是在工作区处于 `1691678` 的状态时从本路的 worktree 直接运行的，与上面的步骤等价。
  - `bash scripts/escape-proof.sh --target native src/runtime HEAD 'computation owner pinning*'`（HEAD = `7186421`）→ `Total tests: 6, passed: 6`，`ESCAPE-PROOF: green`；`--target js` 同（`03-green-native.txt`、`03-green-js.txt`）。
  - 修复：`build_handle_from_binding` 在调用工厂之前取定声明（目标的副本，状态机还取 spec 的 `all_owned_properties()`），工厂收到另一份副本；随后读一次 handle 的 `target()`、复制，要求它等于声明的目标，或对状态机是同一记录上、每一列都属于绑定属性或 spec 声明拥有的属性的 `Properties`，否则报 `RuntimeError::Unsupported`，`setup` 失败关闭；返回模块私有的 `PinnedHandle`，它的 `target()` 每次返回所钉副本的新拷贝，`id()` 也在首次读取时钉住，其余方法转发。`ComputationContext::new` 与 `with_owner_scope` 保存属主的副本。
- 最小 schema 复现（下游报告时必填）：不适用（读码与设计期实测发现，不来自下游报告）。最小 schema 在 `computation_owner_pinning_test.mbt`：两个实体 `Acct`、`Shadow`，一条绑定在 `Shadow` 上的 Custom 计算。
- 依赖缺陷（仅 C2）：不适用。
