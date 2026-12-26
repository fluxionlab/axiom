# 大对象没有行引用了还留着，或者别的行还在用就删掉了

```escaped-defect
issue: #27
tier: full
mechanism: transaction-boundary
module: storage, runtime, async_computations, migration
lanes: facade-e2e, contract, wbtest, pg
status: closed
fix-commit: ff297a27
```

本条关闭写面关闭任务账本的 OOS-54、OOS-65 与 OOS-135，也是 issue 27 的两点。

## Escaped defect

- 症状：列声明了 `ExternalBlobRef`，长内容存在外部存储里。
  - 留下来的：删行、换成别的值、置空、级联、保留期、计算重写之后，内容还在；事务回滚、行已经在而没有写入、没有行符合条件时，刚存进去的内容也还在；遥测的载荷存进去以后，从来没有行引用它。
  - 删错的：两行内容相同就共用一个地址，擦除一个人，另一个人的内容也没了。
  - 找不回来的：擦除提交之后外部存储一时不通，待删的名单只在内存里，进程一断开就永远留下（OOS-135）。
  - 外部存储停着，写入也失败。
- 证据（测试输出，修复之前，SQLite，native 与 js 相同）：`deleted: 1 held, 0 left, 0 gone; 0 held, 1 left, 0 gone`（删行之后留下一份）；`erased, there: …; 1 held, 0 left, 1 gone`（擦除之后，另一个人的行指着已经没有的内容）。
- 层：storage（什么时候交给外部存储，地址怎样起）、runtime（什么时候删）。
- 根因（机制，而不是看得见的失败）：外部存储不在事务里，而内核在事务中间就交内容，又没有任何地方记着「哪些内容交出去了、谁还要用」。能删的只有擦除那一处，它凭内存里的名单删，不问别的行。地址是内容的摘要，所以不同的行会指着同一份。
- 最近的现有测试（路径；没有则写「无」和应负责的 lane）：`src/runtime/v21_erase_subject_compliance_test.mbt` 的 `erase_subject ExternalBlobRef post-commit reclamation, rollback preservation, and PiiErasureHookContext`，只查擦除，两个人的内容各不相同，外部存储总在。
- 逃逸证明：`bash scripts/escape-proof.sh --target <native|js> src/runtime fd955cda 'erase_subject ExternalBlobRef*(SQLite)'`，在停在 `fd955cda` 的工作树里跑 → `ESCAPE-PROOF: green`，两个目标都是。
- 逃逸类别与子类：B1 缺维度。
- 类别依据：没有把「内容怎样变成没有行引用」「几行引用同一份」「外部存储什么时候不通、进程在哪一步断开」列成维度。
- 要补的覆盖（层、推导方法、目标文件）：
  - `src/large_objects_test.mbt`，两种库：十三种不再引用的写法、七种白写的写法、几行共用、四种表里的副本、两种擦除乘存储通与不通、与删除交错的写入。每一格都用同一个判定：行里引用的与外部存储里有的，最后完全一样。
  - `src/large_objects_kept_or_broken_off_test.mbt`，两种库：发件箱与计时器的每种状态乘删除与擦除；死信重发时读到什么；上传到一半、删除之前、删除之后而没有记下时断开，再由另一个进程接手；存储丢了内容；一边删一边写新引用，二十轮。
  - `src/large_objects_in_queues_test.mbt`，两种库：五种做后台那一步的进程（引擎全挂、只挂一个、都没挂、schema 不声明队列）乘两种队列；下一个版本不再声明发件箱而条目还没办完；引擎没挂时的擦除，删不掉的怎样报；旧版本建的队列表，列与记录对不上的表，只记了一部分列的表，已经不在的表；应用自己的队列里没有状态的条目、不是文字的载荷、一条里套着的四个引用；PostgreSQL 上不在 `public` 里的表。
  - `src/large_objects_written_otherwise_test.mbt`，两种库：十二种写法乘七个去处；240 个随机造的值（转义、嵌套、去处都随机），只是一个引用而且去处声明过的必须收，别的必须拒，存下来的用另写的读法找出引用，断言都还读得到；`Bytes` 列的引用在发件箱与计时器里。
  - `src/large_objects_in_events_test.mbt`，两种库：事件的载荷引用着、别的行放开了；事件存在应用自己的实体里、又有按个数的保留期；字典的三种写法都拒绝。
  - `src/large_objects_of_an_earlier_version_test.mbt`，两种库：旧地址的内容，三种类型的列原样写回，换成别的内容或写进别的列；擦除计入剩余并说出地址。
  - `src/large_objects_report_test.mbt`：存储拒绝时说的话会带出来，里面恰好是那份内容的换掉。
  - `src/async_computations/external_blobs_refused_wbtest.mbt`：发件箱的两列、计时器新建与改载荷、异步任务的输入与结果，URI 照写的存下，带转义的拒绝。
  - `src/async_computations/external_blobs_in_use_test.mbt`：框架每张表的登记清单，对着 `framework_table_names` 核，队列表逐列写明会不会有引用。加一张框架表或给队列加一列，测试就失败。加一种条目状态时，`is_finished` 是穷尽匹配，编译器会要求写明它算不算办完；办完的一种还要写进它上面的 `statuses`，漏了不会误删，只是引用它的内容一直留着。
  - `src/async_computations/external_blobs_in_use_test.mbt`、`src/migration/external_blobs_wbtest.mbt`、`src/storage/external_blobs_of_two_models_test.mbt`：异步任务、迁移、新旧两个版本的进程同时在。
  - `src/storage/external_blob_uris_held_test.mbt`，两种库：一段文字里有几个引用、引用在套着的文字里、不完整的引用，一次查一个与一次查八个。
- 类别普查（修复后）：内容可能还被谁用着。

  | 谁 | 状态 |
  |---|---|
  | 声明了 `ExternalBlobRef` 的列（实体、关系、合并实体的表）、事件行的载荷 | covered：删之前在库里查 |
  | 发件箱、计时器、外部过程、异步任务里没有办完的条目 | covered：办完为止都留着，死信到被清理为止。与做后台那一步的进程挂没挂引擎、声明没声明无关 |
  | 没有声明的列、字典、JSON 列、载荷项 | 写不进去：写入时报 `InvalidRecord`，不管引用怎样转义、套了几层 |
  | 声明过的列里套着的引用 | 写不进去：声明过的列里，引用只能是整个值，存成框架自己的写法 |
  | 旧版本建的队列表，库里没有记过，或少记了会有引用的列 | covered：认出来就不删，报告写明是哪张 |
  | 状态为空的条目 | covered：没有东西说它办完，算没办完 |
  | 查起来报错的队列表：载荷是 `BLOB`、`JSONB`，状态不是文字 | covered：与没有记过的一样，不删并写明；上传照做 |
  | 应用自己的队列，引用写成别的样子（斜杠带转义、百分号编码、只有数字） | covered：队列里只按 32 位十六进制数字找，宁可多留 |
  | 记下的表名、列名写错，或记过的表后来不在了 | covered：写错的当场报错；不在了的一律不删，报告写明怎样取消那条记录 |
  | 应用自己的队列 | 由应用说出来：库里的表用 `external_blob_queue_statements` 记下，别的实现 `RuntimeHook::external_blobs_in_use`，写进升级说明 |
  | 旧版本存下的内容 | 没有登记，不会删；擦除计入 `external_blobs_left` 并说出地址，写进升级说明 |

- 现在的做法：内容连同要做的事先记进框架的表 `_ExternalBlob_`，与引用它的行同一个事务；提交之后才交给外部存储，传完清掉库里那一份。任何写入使一行不再引用，也在同一个事务里记下；后台锁住那条登记，查过没有行、没有排队的条目要用，标成正在删，提交之后才去删。写一个引用要先锁住同一条登记，所以两边只有一个能成。地址是随机的，不同的写入不共用。
- 删之前的查找是整表扫描，每段文字只看一遍，不论这一轮要查几个内容。起先对事件的载荷与排队的条目，每个内容各看一遍：事件表有一百万行时，一轮删一百个要 10 秒，SQLite 上别的写入都得等。改在 `1de315cd`。
- 排队的条目起先由引擎的钩子答：做后台那一步的控制器没有挂上某个引擎，或它的 schema 已经不声明那种队列，就没有人答，条目还要用的内容被删掉。写这个修复时只把它写成升级说明里的一条要求，那是把正确性交给了每个进程的装配。现在队列表与行里的引用用同一个办法：建表的同一组语句把哪几列会有引用、哪些状态算办完记进 `_ExternalBlobPlace_`，存储层照它自己查。引擎的 `setup` 与迁移用的是同一组语句。
- 队列表还有三处起先没有想到，修在 `5afc1444`：状态是 `NULL` 时 `NOT IN` 不成立，条目被当成办完；载荷列不是文字时那条查询报错，整步停住，连上传也不做，现在查每张表之前设一个保存点；框架的队列表只要记过一列就当成认识的，以后加一列会有引用的，旧库的记录里没有它，会误删，现在逐列核对（`queue_reference_columns`，建表的语句也用它）。
- 应用自己的队列还漏过两处，都是条目没办完就删掉内容，报告里也没有。一处是写法：查找认的是字面的 `axiom-blob://`，而条目由应用写，JSON 里的斜杠可以写成 `\/`。框架自己的写入有把关，应用的队列没有，所以队列改成只找地址里的 32 位数字。另一处是「登记里有、库里找不到的表，没有条目」这个推断：表名写错、登记的是视图时，它把「没查到」当成「没有」。现在记的时候就读一次那几列，查的时候读不到就算不认识。两处同一个根：查不到时默认可以删。判定是「没有确实查过，就不删」。
- 应用自己的队列改了表名或列名之后，报告起先教人执行 `DELETE`，把那条记录忘掉。照着做，没办完的条目还引用的内容就删掉了。现在先说用 `external_blob_queue_statements` 记下新名字，再执行 `DELETE`；也不再教人删应用自己的表。改在 `fedfbba7`。
- 数字的查找，每个内容各看一遍没办完的条目，不再是一遍看完；先挑出含 32 位十六进制数字的文字，再逐个找。十万条没办完的条目、每条 1 KB、一次查一百个内容：SQLite 从 5.9 秒降到 1.5 秒，PostgreSQL 从 3.1 秒降到 0.6 秒（直接执行这条查询量的，十条里有一条带引用）。行的查找与事件载荷的查找没有改。
- 用迁移引擎升级的旧库没有 `_ExternalBlob_` 两张表，另见 `2026-12-25-a-migrated-database-lacks-tables-of-the-framework.md`。
- 引用的写法也漏过：写入时把值当 JSON 读，`\/`、`\u002f` 都认得，存的却是原文，而删前的查找只找字面的 `axiom-blob://`。于是删了原来那一行，新的一行指着已经没有的内容。套在对象或另一段 JSON 文字里的，既不登记也不加锁；`Bytes` 列的引用进发件箱时写成一串数字，也找不到。现在写入时先认清楚再存：整个值是引用的存成规范写法，此外任何地方有引用就拒绝；查找因此不用改。随机的那条测试是这一类的判定，不靠列出写法；它还查出一处相反的错：标记的键名里带转义的引用，本该收而被拒。修在 `1783ef32` 与 `ac39c4fa`。
- 擦除另有一条：它放开的内容只看别的行，不看排队的条目，否则一条没人办的死信能让该删的内容一直留着。登记里记下是擦除放开的，另一个进程接手时也一样。正在删的，读取一律答 `NotFound`，不管外部存储还有没有。这一条与死信的处理修在 `4045bd49`。
- red-first 证明：在 `fd955cda` 上只换上那两个测试文件。`fd955cda` 只改了 `ExternalBlobStore::put` 的签名、加了一个什么也不做的后台方法，内容怎样存、什么时候删与以前相同，这样测试才能编译。SQLite，native 与 js：17 条里 15 条失败，都红在断言上；通过的两条是「副本留着它」与「存储丢了内容」，以前就对。正式的一次连着 SQLite 与 PostgreSQL：`bash scripts/escape-proof.sh --target native|js src fd955cda 'large objects:*'` → 两个目标都是 `Total tests: 18, passed: 2, failed: 16.`、`ESCAPE-PROOF: red [test-failure]`；多出的一条是「计算只能抄进声明过的列」。
- 排队的条目与引用的写法，另在 `af1a508c` 上证明（那时上面两个文件已经转绿），连着 SQLite 与 PostgreSQL，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`：
  - `src af1a508c 'in a queue:*'`：5 条里 4 条失败；通过的一条是「擦除不等排队的条目」，以前就对。
  - `src af1a508c 'written otherwise:*'`：3 条全失败。240 个随机值里 189 个该拒而存下了。
  - `src/async_computations af1a508c '*external content*'`：4 条全失败。
  - `src/migration af1a508c 'external contents and migration: the queues*'`：1 条，失败。
- 旧地址的内容、存储说的话、条件里的交互名、存下的失败的种类，修在 `243239fb` 与 `67827d77`，在并入后的 `4a6593d5` 上证明，native 与 js：`src 4a6593d5 'an earlier version:*'`、`src 4a6593d5 'large objects: what the store says*'`、`src/core 4a6593d5 'a condition on the name of the interaction*'`、`src/async_computations 4a6593d5 'a stored failure says which*'`。
- 上面说的队列表三处，在 `7ef73654` 上证明：`src 7ef73654 'in a queue:*'`，native 与 js 都是 `Total tests: 9, passed: 5, failed: 4.`、`ESCAPE-PROOF: red [test-failure]`。「与记录对不上的表」「没有状态的条目」「查不成的表」是这三处；第四条「旧版本建的队列表」红在另一处：`_ExternalBlobPlace_` 的文字列没有写排序规则，PostgreSQL 上第二次 `setup` 被 `require_text_collation` 拒绝。那是并入 `main` 时带进来的，也修在 `5afc1444`，没有发布过。「一条里几个引用」等五条以前就对。
- 应用自己的队列那两处，修在 `6df085c8`，在 `5d5be9b6` 上证明，连着 SQLite 与 PostgreSQL：
  - `src 5d5be9b6 'in a queue:*'`，native 与 js 都是 `Total tests: 12, passed: 6, failed: 6.`、`ESCAPE-PROOF: red [test-failure]`。新写的三条是「写成别的样子的引用」「登记的是视图」「登记时名字写错」；原有的三条红在「表不在了」那一步，以前算没有条目，现在一律不删并写明。
  - `src 5d5be9b6 'large objects: a worker tells which*'`，js：1 条，失败，`ESCAPE-PROOF: red [test-failure]`。
- 改名那一处，在 `1e4fa899` 上证明，连着 SQLite 与 PostgreSQL：`src 1e4fa899 'in a queue: what the report*'`，native 与 js 都是 `ESCAPE-PROOF: red [test-failure]`。测试照报告里的话逐条执行，再看没办完的条目引用的内容还在不在。
- 下面几条守的是本来就对的行为，在 `4a6593d5` 上是绿的，所以用弄坏代码的办法看它们会不会红（SQLite，js，都红在断言上）：
  - 不把事件载荷里的引用记成 `in_event`，「事件的载荷留着它」失败；
  - `may_refer_to_external_blobs` 不问是不是事件表，「超过个数的事件放开它们的」失败：事件存在应用自己的实体里、又有按个数的保留期时，这些行会被一条语句直接删掉，放开了什么没有人记，内容一直留着。这个判断守的就是这一处；
  - 字典的写入、比较后写入各去掉检查，「字典的条目不引用」都失败；
  - 不查队列表，「下一个版本没有发件箱」失败。
  - 状态为空的不算没办完，「没有状态的条目」失败；框架的队列只要记过一列就算认识，「与记录对不上的表」失败。
- 最小 schema 复现（下游报告时必填）：不适用。
- 依赖缺陷（仅 C2）：不适用。
