# Custom 交互缺少处理器闭合检查

```escaped-defect
issue: #19
tier: capability
mechanism: capability-gap
module: core, runtime, facade
lanes: compile, contract, pg, facade-e2e, doc-test
status: closed
fix-commit: 8982a79
```

- 设计说明：<https://github.com/fluxionlab/axiom/issues/19#issuecomment-7868984555>
- 现状复现（最小 schema，SQLite / PostgreSQL × native / js）：`src/runtime/handler_closure_test.mbt` 中的 `issue 19 baseline: handler-less Custom dispatch is a silent no-op (sqlite + pg)`——没有处理器、没有订阅者的 `ActionKind::Custom` 交互派发成功，唯一的写入是 `_InteractionEvent_` 事件行；注册一个名字不匹配任何交互的处理器不报错。
- 新增公开接口：
  - core：`Schema::non_wildcard_subscribers_for_interaction(String) -> Array[String]`（Pass 1 在收集 `direct_subscriber_ids` 的同一处判定里记录，存于 `Schema` 私有字段；`CompiledSchemaPlan` 不变）。
  - runtime：`HandlerClosureViolationKind { MissingHandler, UnmatchedHandler }`、`HandlerClosureViolation { interaction_name, kind }`、`Controller::handler_closure_violations(ignore? : Array[String])`、`Controller::verify_handler_closure(ignore? : Array[String]) raise RuntimeError`（违规时抛已有的 `RuntimeError::Unsupported`）。
  - facade：重导出上述两个类型。
- 兼容性：只提供显式调用，`setup` / `dispatch` 不隐式检查，现有应用行为不变；`pkg.generated.mbti` 只有新增。
- 覆盖：
  - `src/core/non_wildcard_subscribers_test.mbt`（native / js / wasm-gc）：按名 RSM 转移、通配 RSM 转移与 side effect、显式与 `match_exp` 约束的 outbox、专用事件实体。
  - `src/runtime/handler_closure_test.mbt`（SQLite + PostgreSQL，native / js）：漏注册与多注册被报出、RSM 按名订阅不误报、通配订阅仍报、`Get` 与 `Create` 不在范围内、`ignore`、显式开启不影响 `setup` / `dispatch`。
  - `src/handler_closure_facade_test.mbt`（SQLite + PostgreSQL，native / js）：无处理器、被 RSM 按名订阅的 `Custom` 交互通过检查，派发后状态确实迁移。
  - `README.mbt.md` 第 4 节示例：去掉 RSM 驱动交互的空处理器，改为调用 `verify_handler_closure()`。
