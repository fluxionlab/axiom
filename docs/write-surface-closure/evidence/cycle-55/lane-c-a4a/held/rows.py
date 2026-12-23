# TR-014, adjudicated and then held back (proposal.md, section 3). The entry has the form of a generator input and uses the names defined in
# classified.d/c55-a4a.py; the generator does not read this file. Not true as it stands: a definition registered from
# `DatabaseDriver::capabilities`, which src/async_computations/engine.mbt:1699 calls between the admission (:1698) and the loop (:1703),
# is cleaned without having been admitted. Decide on that first, then write the first sentence and the one on the task table again.
ROWS.update({
    'TR-014': (_G, 'AsyncComputationEngine::cleanup_async_tasks', _CLS,
        _A + _E + '本行（`src/async_computations/engine.mbt:1671`–`:1754`）先把全部条目与所给控制器的 schema 的声明准入（`:1697`、`:1698`），再为每个条目各开一个框架事务（`:1710`），在里面调 `cleanup_single_task_table_in_tx`（`:1714`、`:1366`；AD-008）。'
        '本行自己的写集：条目的任务表，变更是删行，按数据库能否锁行走两种写法之一（`:1503`、`:1523`）。' + _PIN +
        '删的是状态在调用方所给清单里的行（`:1429`），其中新鲜度键下还有 `pending` 或 `success` 的行的不删（`:1407`、`:1441`、`:1447`）。清单为空或含非终态时报错（`:1682`、`:1694`），之后用的是核对时抄下的一份（`:1690`）。清单用来选行。'
        '删了行的条目还引出不在本行的写：一是把每个删掉的任务行作为删除事件交给 `Controller::propagate_mutations_in_tx`（`:1575`，TR-124），事件的记录名是任务表名、id 是任务 id（`:1550`），由它们选定下游；'
        '二是把控制器的存储与本事务经上下文交给调用方的回调（`:1561`、`:1562`、`:1569`），这两个字段是 HX-001 与 HX-002；交出内核的事务属 OOS-03。' + _FW + _PA),
})
