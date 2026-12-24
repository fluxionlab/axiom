# A secret value used as a key in the params of a refusal is told

```escaped-defect
issue: #23
tier: full
mechanism: admission-policy
module: runtime
lanes: contract
status: closed
fix-commit: dbbc8d0f
```

复查半个代理项的修复时查出，不是那次修复带来的；清洗合成一份时修好，见 `2026-12-25-a-secret-in-json-in-a-text-is-stored.md`。

## Escaped defect

- 症状：`ActionWriteContext::reject` 与 `RuntimeError::admission_denied` 的 `params` 里，机密的值作键名时，原样出现在交给调用方的错误里。同样的值作字符串时会抹去。
- 根因：`redact_json_secrets` 与 `redact_json_map_secrets`（`src/runtime/compliance.mbt`）按名字去掉与机密列同名的键，对字符串抹去机密的值；留下的键名不抹。
- 证据（`bd8f8d61`，SQLite，native 与 js 相同）：机密列的值是 `THE-PIN`，动作读过它之后 `reject(message="m THE-PIN", params={"THE-PIN": "v THE-PIN", "n": {"THE-PIN": 1}})`。调用方收到的 `message` 是 `m [REDACTED]`，`params` 是 `{"THE-PIN": "v [REDACTED]", "n": {"THE-PIN": 1}}`。
- 同一函数的其它用处：派发之后的上下文、保存的幂等记录、审计的上下文，键名同样不抹。修复之前实测：交回的上下文与 `_DispatchIdempotency_.context_json` 里都有。
- 现在的做法：键名里的机密值也抹去。抹过之后与别的键同名的，后面加编号（`[REDACTED] 2`），两个字段都留着。
- red-first 证明（修复后；命令与结果）：`src/secrets_in_what_is_stored_test.mbt` 的 `secrets in what is stored: a secret that is the name of a field`，与上面那张卡片同一次运行。
