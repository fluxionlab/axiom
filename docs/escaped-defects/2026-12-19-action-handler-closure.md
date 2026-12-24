# Custom 交互缺少处理器闭合检查

```escaped-defect
issue: #19
tier: capability
mechanism: capability-gap
module: core, runtime, facade
lanes: compile, contract, pg, facade-e2e, doc-test
status: closed
fix-commit: 24c022b
```

- 设计说明：<https://github.com/fluxionlab/axiom/issues/19#issuecomment-7868984555>（复核后的补充见同一 issue 的后续评论）
- 现状复现（最小 schema，SQLite / PostgreSQL × native / js）：`src/runtime/handler_closure_test.mbt` 中的 `issue 19 baseline: handler-less Custom dispatch is a silent no-op (sqlite + pg)`——没有处理器、没有订阅者的 `ActionKind::Custom` 交互派发成功，唯一的写入是 `_InteractionEvent_` 事件行；注册一个名字不匹配任何交互的处理器不报错。
- 新增公开接口：
  - core：`Schema::non_wildcard_subscribers_for_interaction(String) -> Array[String]`（Pass 1 在收集 `direct_subscriber_ids` 的同一处判定里记录，存于 `Schema` 私有字段；`CompiledSchemaPlan` 不变）。
  - runtime（`register_post_commit` / `register_after_dispatch` 钩子视为已处理，并对其名字做 `UnmatchedHandler` 检查，名字可以是交互或 `EventSource`）：`HandlerClosureViolationKind { MissingHandler, UnmatchedHandler }`、`HandlerClosureViolation { interaction_name, kind }`、`Controller::handler_closure_violations(ignore? : Array[String])`、`Controller::verify_handler_closure(ignore? : Array[String]) raise RuntimeError`（违规时抛已有的 `RuntimeError::Unsupported`）。
  - facade：重导出上述两个类型。
- 兼容性：只提供显式调用，`setup` / `dispatch` 不隐式检查，现有应用行为不变；`pkg.generated.mbti` 只有新增。
- 复核修正：首版把挂在业务记录上、列出 `interaction_names` 的 `OutboxSpec` 和 `host_entity` 为业务实体的 `ExternalProcessSpec` 计为具名订阅，漏报了没有处理器的交互（它们只在交互改动这些记录时触发）。现在只计入消费交互事件行的订阅者。`bash scripts/escape-proof.sh core 8982a79 'non_wildcard*'` 与 `bash scripts/escape-proof.sh src/runtime 8982a79 'issue 19: business*'` 在首版提交上均为 `ESCAPE-PROOF: red [test-failure]`，在修正后为绿。
- 覆盖：
  - `src/core/non_wildcard_subscribers_test.mbt`（native / js / wasm-gc）：按名 RSM 转移、通配 RSM 转移与 side effect、显式与 `match_exp` 约束的 outbox、专用事件实体、业务记录上的 outbox / external process 不计入、`Transform` `interaction_names`、OR / NOT 表达式。
  - `src/runtime/handler_closure_test.mbt`（SQLite + PostgreSQL，native / js）：漏注册与多注册被报出、RSM 按名订阅不误报、通配订阅仍报、`Get` 与 `Create` 不在范围内、`ignore`、显式开启不影响 `setup` / `dispatch`；业务记录上的 outbox / external process 点名的无处理器交互被报出、只靠 post-commit / after-dispatch 钩子的交互不报、钩子名不匹配交互或 `EventSource` 时报出、`auto_erase_subject` 豁免。
  - `src/handler_closure_facade_test.mbt`（SQLite + PostgreSQL，native / js）：无处理器、被 RSM 按名订阅的 `Custom` 交互通过检查，派发后状态确实迁移。
  - `README.mbt.md` 第 4 节示例：去掉 RSM 驱动交互的空处理器，改为调用 `verify_handler_closure()`。
- 后续（OOS-100，`2026-12-24-a-handler-under-a-name-nobody-has.md`）：名字对不上的处理器在登记时就拒绝，`UnmatchedHandler` 随之删除；`MissingHandler` 仍是显式调用。
