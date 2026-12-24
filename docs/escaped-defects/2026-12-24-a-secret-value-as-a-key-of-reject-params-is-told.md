# A secret value used as a key in the params of a refusal is told

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract
status: open
fix-commit: none
```

复查半个代理项的修复时查出，不是那次修复带来的，这里没有修。

## Escaped defect

- 症状：`ActionWriteContext::reject` 与 `RuntimeError::admission_denied` 的 `params` 里，机密的值作键名时，原样出现在交给调用方的错误里。同样的值作字符串时会抹去。
- 根因：`redact_json_secrets` 与 `redact_json_map_secrets`（`src/runtime/compliance.mbt`）按名字去掉与机密列同名的键，对字符串抹去机密的值；留下的键名不抹。
- 证据（`bd8f8d61`，SQLite，native 与 js 相同）：机密列的值是 `THE-PIN`，动作读过它之后 `reject(message="m THE-PIN", params={"THE-PIN": "v THE-PIN", "n": {"THE-PIN": 1}})`。调用方收到的 `message` 是 `m [REDACTED]`，`params` 是 `{"THE-PIN": "v [REDACTED]", "n": {"THE-PIN": 1}}`。
- 同一函数的其它用处：派发之后的上下文、保存的幂等记录、审计的上下文，键名同样不抹（只读过代码）。
- 修复时要定的：抹过之后两个键可能变成同一个。
