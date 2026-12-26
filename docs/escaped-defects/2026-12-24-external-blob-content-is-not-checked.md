# The content of an external blob is handed out without a look at its descriptor

```escaped-defect
issue: #23
tier: full
mechanism: value-codec
module: storage, runtime
lanes: contract, facade-e2e
status: closed
fix-commit: a0c1643b
```

写面关闭那一项登记的 OOS-17。

## Escaped defect

- 症状：`ExternalBlobRef` 的列只存描述，内容在应用给的大对象存储里。存储里的内容坏了、被换了，或者存储自己算出的摘要与内容不符，`read_external_blob` 照样交出内容，不报错。
- 证据（`cb308808`）：改掉一个字节，读出来的就是改过的；存储把另一个摘要写进描述，照样存下。
- 层：storage；runtime 存请求内容时走同样的两步。
- 根因：描述里有 `sha256` 与 `byte_length`，两头都没有拿它们与内容核对。读的时候直接返回 `get` 的字节；存的时候原样收下 `put` 给的描述。
- 最近的现有测试：`src/storage/external_blob_read_test.mbt`、`src/runtime/external_blob_read_test.mbt`，在 `cb308808` 上全部通过。用的存储都是对的，读到的与存进去的总是一样。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：测试机制正常，缺的是「存储给出别的内容或别的描述」这一维。

## 修复

- 读：内容的长度与摘要要与描述相同，不同就报 `ExternalBlobReadError::ContentMismatch`，带描述与实际的长度、摘要，不带内容。
- 存：新的 `ERStorage::put_external_blob` 核对存储返回的描述，不符报 `InvalidRecord`，什么都不写。写列（两处）与存请求内容（一处）都用它。只在读时核对，会让一个摘要算错的存储把什么都存进去，之后一条也读不出来。

- 之后存的那一头改了：描述由框架自己算，存储的 `put` 不再返回它，也就答不错。`put_external_blob` 与第二条测试随之删去；读的那一头不变。

**测试**：`src/external_blob_content_test.mbt`；`src/storage/external_blob_read_test.mbt` 的 `…tells what the store holds instead of the content`。

**red-first 证明**

命令是 `bash scripts/escape-proof.sh --target <t> src <ref> "external blob:*"`，修复前 `cb308808`，修复后是本分支改完的代码；native 与 js 结果相同。

| 测试 | 修复前 | 修复后 |
|---|---|---|
| `external blob: content that is not…` | red：`handed out: one byte is another` | green |
| `external blob: a descriptor that is not…` | red：`stored by Text: another digest` | green |

**类别普查。** 产品代码里调大对象存储的全部位置：`get` 一处（`read_external_blob`），`put` 三处，都改了；`delete` 不涉及内容。

**开销**：每 MiB 多算一次摘要，native 发布构建 3.7 毫秒、调试构建 16 毫秒，js 16 毫秒。
