///|
/// Unified read-only query capability shared across `Controller`, `ManagedRuntime`,
/// `ConditionCheckContext`, `ActionWriteContext`, `AfterDispatchContext`,
/// `BusinessTransactionScope`, `SideEffectContext`, and `PostCommitContext`.
///
/// Allows domain helpers and policy predicates to be written once as generic
/// `async fn[R : RecordReader]` or trait-object `async fn(&RecordReader)` functions
/// without duplicating boilerplate across runtime contexts, while preserving every
/// concrete type's inherent methods (including optional default arguments).
pub(open) trait RecordReader {
  async fn find_one(
    Self,
    String,
    @storage.MatchExp,
    query~ : @storage.AttributeQuery,
  ) -> @storage.Record? raise RuntimeError
  async fn find_records(
    Self,
    String,
    match_exp~ : @storage.MatchExp,
    query~ : @storage.AttributeQuery,
  ) -> Array[@storage.Record] raise RuntimeError
  async fn find_page(
    Self,
    String,
    match_exp~ : @storage.MatchExp,
    query~ : @storage.AttributeQuery,
    order_by~ : Array[@storage.OrderBy],
    page~ : @storage.PageRequest,
    include_total~ : Bool,
  ) -> @storage.PageResult raise RuntimeError
  async fn find_relations(
    Self,
    String,
    source_id~ : String?,
    target_id~ : String?,
  ) -> Array[@storage.Record] raise RuntimeError
  async fn count(Self, String, match_exp~ : @storage.MatchExp) -> Int64 raise RuntimeError
  async fn aggregate(Self, String, @storage.AggregateRequest) -> Array[
    @storage.AggregateRow,
  ] raise RuntimeError
  async fn get_global_value(Self, String) -> @driver.SqlValue? raise RuntimeError
  fn now_ms(Self) -> Int64
}

///|
/// Convenience generic helper calling `RecordReader::find_one` with optional default `query`.
pub async fn[R : RecordReader] read_one(
  reader : R,
  entity_name : String,
  match_exp : @storage.MatchExp,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> @storage.Record? raise RuntimeError {
  reader.find_one(entity_name, match_exp, query~)
}

///|
/// Convenience generic helper calling `RecordReader::find_records` with optional defaults.
pub async fn[R : RecordReader] read_records(
  reader : R,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
) -> Array[@storage.Record] raise RuntimeError {
  reader.find_records(entity_name, match_exp~, query~)
}

///|
/// Convenience generic helper calling `RecordReader::find_page` with optional defaults.
pub async fn[R : RecordReader] read_page(
  reader : R,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
  query~ : @storage.AttributeQuery = @storage.AttributeQuery::All,
  order_by~ : Array[@storage.OrderBy] = [],
  page~ : @storage.PageRequest,
  include_total~ : Bool = false,
) -> @storage.PageResult raise RuntimeError {
  reader.find_page(
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
/// Convenience generic helper calling `RecordReader::find_relations` with optional defaults.
pub async fn[R : RecordReader] read_relations(
  reader : R,
  relation_name : String,
  source_id~ : String? = None,
  target_id~ : String? = None,
) -> Array[@storage.Record] raise RuntimeError {
  reader.find_relations(relation_name, source_id~, target_id~)
}

///|
/// Convenience generic helper calling `RecordReader::count` with optional default `match_exp`.
pub async fn[R : RecordReader] read_count(
  reader : R,
  entity_name : String,
  match_exp~ : @storage.MatchExp = @storage.MatchExp::All,
) -> Int64 raise RuntimeError {
  reader.count(entity_name, match_exp~)
}

///|
pub impl RecordReader for Controller with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  Controller::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for Controller with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  Controller::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for Controller with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  Controller::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for Controller with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  Controller::find_relations(self, relation_name, source_id~, target_id~)
}

///|
pub impl RecordReader for Controller with fn count(
  self,
  entity_name,
  match_exp~,
) {
  Controller::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for Controller with fn aggregate(
  self,
  entity_name,
  request,
) {
  Controller::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for Controller with fn get_global_value(self, key) {
  Controller::get_global_value(self, key)
}

///|
pub impl RecordReader for Controller with fn now_ms(self) {
  Controller::now_ms(self)
}

///|
pub impl RecordReader for ConditionCheckContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  ConditionCheckContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for ConditionCheckContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  ConditionCheckContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for ConditionCheckContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  ConditionCheckContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for ConditionCheckContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  ConditionCheckContext::find_relations(
    self,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub impl RecordReader for ConditionCheckContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  ConditionCheckContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for ConditionCheckContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  ConditionCheckContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for ConditionCheckContext with fn get_global_value(
  self,
  key,
) {
  ConditionCheckContext::get_global_value(self, key)
}

///|
pub impl RecordReader for ConditionCheckContext with fn now_ms(self) {
  ConditionCheckContext::now_ms(self)
}

///|
pub impl RecordReader for ActionWriteContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  ActionWriteContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for ActionWriteContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  ActionWriteContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for ActionWriteContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  ActionWriteContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for ActionWriteContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  ActionWriteContext::find_relations(
    self,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub impl RecordReader for ActionWriteContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  ActionWriteContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for ActionWriteContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  ActionWriteContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for ActionWriteContext with fn get_global_value(self, key) {
  ActionWriteContext::get_global_value(self, key)
}

///|
pub impl RecordReader for ActionWriteContext with fn now_ms(self) {
  ActionWriteContext::now_ms(self)
}

///|
pub impl RecordReader for AfterDispatchContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  AfterDispatchContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for AfterDispatchContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  AfterDispatchContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for AfterDispatchContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  AfterDispatchContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for AfterDispatchContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  AfterDispatchContext::find_relations(
    self,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub impl RecordReader for AfterDispatchContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  AfterDispatchContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for AfterDispatchContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  AfterDispatchContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for AfterDispatchContext with fn get_global_value(
  self,
  key,
) {
  AfterDispatchContext::get_global_value(self, key)
}

///|
pub impl RecordReader for AfterDispatchContext with fn now_ms(self) {
  AfterDispatchContext::now_ms(self)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  BusinessTransactionScope::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  BusinessTransactionScope::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  BusinessTransactionScope::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for BusinessTransactionScope with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  BusinessTransactionScope::find_relations(
    self,
    relation_name,
    source_id~,
    target_id~,
  )
}

///|
pub impl RecordReader for BusinessTransactionScope with fn count(
  self,
  entity_name,
  match_exp~,
) {
  BusinessTransactionScope::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn aggregate(
  self,
  entity_name,
  request,
) {
  BusinessTransactionScope::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn get_global_value(
  self,
  key,
) {
  BusinessTransactionScope::get_global_value(self, key)
}

///|
pub impl RecordReader for BusinessTransactionScope with fn now_ms(self) {
  BusinessTransactionScope::now_ms(self)
}

///|
pub impl RecordReader for SideEffectContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  SideEffectContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for SideEffectContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  SideEffectContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for SideEffectContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  SideEffectContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for SideEffectContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  SideEffectContext::find_relations(self, relation_name, source_id~, target_id~)
}

///|
pub impl RecordReader for SideEffectContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  SideEffectContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for SideEffectContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  SideEffectContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for SideEffectContext with fn get_global_value(self, key) {
  SideEffectContext::get_global_value(self, key)
}

///|
pub impl RecordReader for SideEffectContext with fn now_ms(self) {
  SideEffectContext::now_ms(self)
}

///|
pub impl RecordReader for PostCommitContext with fn find_one(
  self,
  entity_name,
  match_exp,
  query~,
) {
  PostCommitContext::find_one(self, entity_name, match_exp, query~)
}

///|
pub impl RecordReader for PostCommitContext with fn find_records(
  self,
  entity_name,
  match_exp~,
  query~,
) {
  PostCommitContext::find_records(self, entity_name, match_exp~, query~)
}

///|
pub impl RecordReader for PostCommitContext with fn find_page(
  self,
  entity_name,
  match_exp~,
  query~,
  order_by~,
  page~,
  include_total~,
) {
  PostCommitContext::find_page(
    self,
    entity_name,
    match_exp~,
    query~,
    order_by~,
    page~,
    include_total~,
  )
}

///|
pub impl RecordReader for PostCommitContext with fn find_relations(
  self,
  relation_name,
  source_id~,
  target_id~,
) {
  PostCommitContext::find_relations(self, relation_name, source_id~, target_id~)
}

///|
pub impl RecordReader for PostCommitContext with fn count(
  self,
  entity_name,
  match_exp~,
) {
  PostCommitContext::count(self, entity_name, match_exp~)
}

///|
pub impl RecordReader for PostCommitContext with fn aggregate(
  self,
  entity_name,
  request,
) {
  PostCommitContext::aggregate(self, entity_name, request)
}

///|
pub impl RecordReader for PostCommitContext with fn get_global_value(self, key) {
  PostCommitContext::get_global_value(self, key)
}

///|
pub impl RecordReader for PostCommitContext with fn now_ms(self) {
  PostCommitContext::now_ms(self)
}
