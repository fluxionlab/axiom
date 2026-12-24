///|
/// Lifecycle hook used in end-to-end tests to verify `on_setup`, `before_commit`,
/// and `after_commit` isolation across committed and rolled-back transactions.
priv struct E2eLifecycleHook {
  mut setup_count : Int32
  mut before_commit_count : Int32
  mut after_commit_count : Int32
  committed_event_ids : Array[String]
}

///|
fn E2eLifecycleHook::new() -> E2eLifecycleHook {
  {
    setup_count: 0,
    before_commit_count: 0,
    after_commit_count: 0,
    committed_event_ids: [],
  }
}

///|
impl @runtime.RuntimeHook for E2eLifecycleHook with fn on_setup(
  self,
  _storage,
  _driver,
) {
  self.setup_count = self.setup_count + 1
}

///|
impl @runtime.RuntimeHook for E2eLifecycleHook with fn before_commit(
  self,
  _tx,
  _events,
) {
  self.before_commit_count = self.before_commit_count + 1
}

///|
impl @runtime.RuntimeHook for E2eLifecycleHook with fn after_commit(
  self,
  event_id,
  _events,
) {
  self.after_commit_count = self.after_commit_count + 1
  self.committed_event_ids.push(event_id)
}

///|
impl @runtime.RuntimeHook for E2eLifecycleHook with fn on_async_scheduled(
  _self,
  _ctx,
  _cid,
  _target,
  _record_id,
  _payload,
) {
  ()
}

///|
/// Downstream computation handle mounted after `Count` and `StateMachine` in Kahn
/// topological order so mid-computation failures happen *after* upstream derived
/// writes have already executed inside the same database transaction.
priv struct FaultInjectingAuditHandle {
  handle_id : String
  target_scope : @runtime.ComputationTarget
  mut fail_on_publish : Bool
}

///|
fn FaultInjectingAuditHandle::new(
  id : String,
  target : @runtime.ComputationTarget,
) -> FaultInjectingAuditHandle {
  { handle_id: id, target_scope: target, fail_on_publish: false, }
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn target(
  self,
) {
  self.target_scope
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn kind(
  _self,
) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn data_dep_sources(
  _self,
) {
  [
    "Post", "Post.status", "global:total_posts", "global:published_posts", "User.post_count",
    "User.published_post_count",
  ]
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Incremental([], false)
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn compute_full(
  _self,
  ctx,
  _host_id,
) {
  let posts = ctx.find_records("Post")
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(posts.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn compute_incremental(
  self,
  ctx,
  event,
  _host_id,
  _last_value,
) {
  if event.record_name == "Post" {
    match event.record {
      Some(rec) => {
        if rec.get("title") ==
          Some(@driver.SqlValue::Text("FAIL_IN_COMPUTATION")) {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="injected downstream failure after Post creation and upstream Count writes",
          )
        }
        if self.fail_on_publish &&
          rec.get("status") == Some(@driver.SqlValue::Text("published")) {
          raise @runtime.RuntimeError::ComputationFailed(
            computation=self.handle_id,
            message="injected downstream failure after StateMachine publish and upstream Count writes",
          )
        }
      }
      None => ()
    }
  }
  let posts = ctx.find_records("Post")
  @runtime.ComputationOutput::Value(
    @driver.SqlValue::Int(posts.length().to_int64()),
  )
}

///|
impl @runtime.ComputationHandle for FaultInjectingAuditHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Lightweight no-op handle for derived relations declared solely to verify
/// `DerivedFieldGuard` enforcement on inline FKs without executing external callbacks.
priv struct GuardNoopRelationHandle {
  handle_id : String
  relation_name : String
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn id(self) {
  self.handle_id
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn target(self) {
  @runtime.ComputationTarget::Relation(self.relation_name)
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn kind(_self) {
  @runtime.ComputationKind::DataBased
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn data_dep_sources(
  _self,
) {
  ["Post"]
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn event_dep_sources(
  _self,
) {
  []
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn plan_incremental(
  _self,
  _event,
) {
  @runtime.IncrementalPlan::Skip("noop guard test handle")
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn resolve_target_ids(
  _self,
  _ctx,
  _event,
) {
  []
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn compute_full(
  _self,
  _ctx,
  _host_id,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn compute_incremental(
  _self,
  _ctx,
  _event,
  _host_id,
  _last_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
impl @runtime.ComputationHandle for GuardNoopRelationHandle with fn apply_event(
  _self,
  _ctx,
  _event,
  _host_id,
  _current_value,
) {
  @runtime.ComputationOutput::Skip
}

///|
/// Builds the shared editorial publishing platform schema exercising:
/// - `User`, `Post`, `Like`, `Tag` entities
/// - `ManyToOne` (`PostAuthor`, `LikePost`, `LikeUser`) and `ManyToMany` (`PostTag`) relations
/// - `StateMachine` on `Post.status` (`draft -> pending_review -> published -> archived`,
///   and `pending_review -> rejected -> draft`)
/// - Property `Count` on `User.post_count`, `User.published_post_count`, `Post.like_count`,
///   `Post.tag_count`
/// - Global `Count` on `total_posts`, `published_posts`, `total_likes`
/// - Declarative `Interaction`s with `Payload` & `Conditions`
fn build_editorial_schema(
  include_audit_mirror~ : Bool = false,
) -> @core.Schema raise @core.SchemaError {
  let post_status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("pending_review"),
        @core.StateNodeSpec::new("rejected"),
        @core.StateNodeSpec::new("published"),
        @core.StateNodeSpec::new("archived"),
      ],
      initial_state="draft",
      transfers=[
        @core.StateTransferSpec::new(
          current="draft",
          next="pending_review",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("SubmitPost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
        @core.StateTransferSpec::new(
          current="pending_review",
          next="published",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ApprovePost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
        @core.StateTransferSpec::new(
          current="pending_review",
          next="rejected",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("RejectPost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
        @core.StateTransferSpec::new(
          current="rejected",
          next="draft",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ReopenPost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
        @core.StateTransferSpec::new(
          current="published",
          next="archived",
          trigger_record=@core.interaction_event_entity_name,
          trigger_mutation=@core.MutationEventKind::Create,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ArchivePost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
      ],
    ),
  )

  let user_post_count = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Post", property_name=Some("posts")),
  )
  let user_pub_post_count = @core.ComputationSpec::Count(
    @core.CountSpec::new(
      record_name="Post",
      property_name=Some("posts"),
      match_exp=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::eq(Json::string("published")),
        ),
      ),
    ),
  )
  let post_like_count = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Like", property_name=Some("likes")),
  )
  let post_tag_count = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Tag", property_name=Some("tags")),
  )

  let user_entity = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::string("role"),
    @core.Property::int("post_count", computation=Some(user_post_count)),
    @core.Property::int(
      "published_post_count",
      computation=Some(user_pub_post_count),
    ),
  ])
  let post_entity = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("body"),
    @core.Property::string("status", computation=Some(post_status_sm)),
    @core.Property::int("like_count", computation=Some(post_like_count)),
    @core.Property::int("tag_count", computation=Some(post_tag_count)),
  ])
  let like_entity = @core.Entity::new("Like", properties=[
    @core.Property::string("note"),
  ])
  let tag_entity = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])

  let rel_post_author = @core.Relation::new(
    name=Some("PostAuthor"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_like_post = @core.Relation::new(
    name=Some("LikePost"),
    source="Like",
    source_property="post",
    target="Post",
    target_property="likes",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_like_user = @core.Relation::new(
    name=Some("LikeUser"),
    source="Like",
    source_property="liker",
    target="User",
    target_property="likes",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let rel_post_tag = @core.Relation::new(
    name=Some("PostTag"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let dictionaries : Array[@core.RealDictionary] = [
    @core.RealDictionary::new(
      "total_posts",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
      ),
    ),
    @core.RealDictionary::new(
      "published_posts",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Post",
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("published")),
              ),
            ),
          ),
        ),
      ),
    ),
    @core.RealDictionary::new(
      "total_likes",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Like")),
      ),
    ),
  ]
  if include_audit_mirror {
    dictionaries.push(
      @core.RealDictionary::new("audit_mirror", @core.ScalarType::Int),
    )
  }

  let create_post = @core.Interaction::new(
    name="CreatePost",
    action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
        @core.PayloadItem::new(
          "author_id",
          @core.PayloadItemType::EntityRef("User"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new(
            "non_empty_title",
            predicate=Some(
              @core.BoolExp::atom(
                "payload.title",
                @core.MatchOp::ne(Json::string("")),
              ),
            ),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::new(
            "author_exists",
            handler_name=Some("author_exists"),
          ),
        ),
      ),
    ),
  )
  let edit_post = @core.Interaction::new(
    name="EditPost",
    action=@core.Action::new("editPost", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
  )
  let reassign_author = @core.Interaction::new(
    name="ReassignAuthor",
    action=@core.Action::new("reassignAuthor", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "new_author_id",
          @core.PayloadItemType::EntityRef("User"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )
  let submit_post = @core.Interaction::new(
    name="SubmitPost",
    action=@core.Action::new(
      "submitPost",
      kind=@core.ActionKind::Custom("submit"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "is_post_author",
          handler_name=Some("is_post_author"),
        ),
      ),
    ),
  )
  let approve_post = @core.Interaction::new(
    name="ApprovePost",
    action=@core.Action::new(
      "approvePost",
      kind=@core.ActionKind::Custom("approve"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("is_reviewer", handler_name=Some("is_reviewer")),
      ),
    ),
  )
  let reject_post = @core.Interaction::new(
    name="RejectPost",
    action=@core.Action::new(
      "rejectPost",
      kind=@core.ActionKind::Custom("reject"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("is_reviewer", handler_name=Some("is_reviewer")),
      ),
    ),
  )
  let reopen_post = @core.Interaction::new(
    name="ReopenPost",
    action=@core.Action::new(
      "reopenPost",
      kind=@core.ActionKind::Custom("reopen"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new(
          "is_post_author",
          handler_name=Some("is_post_author"),
        ),
      ),
    ),
  )
  let archive_post = @core.Interaction::new(
    name="ArchivePost",
    action=@core.Action::new(
      "archivePost",
      kind=@core.ActionKind::Custom("archive"),
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("is_reviewer", handler_name=Some("is_reviewer")),
      ),
    ),
  )
  let like_post = @core.Interaction::new(
    name="LikePost",
    action=@core.Action::new("likePost", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::single(
        @core.Condition::new("actor_exists", handler_name=Some("actor_exists")),
      ),
    ),
  )
  let unlike_post = @core.Interaction::new(
    name="UnlikePost",
    action=@core.Action::new("unlikePost", kind=@core.ActionKind::Delete),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "like_id",
          @core.PayloadItemType::EntityRef("Like"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )
  let tag_post = @core.Interaction::new(
    name="TagPost",
    action=@core.Action::new("tagPost", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "tag_id",
          @core.PayloadItemType::EntityRef("Tag"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )
  let untag_post = @core.Interaction::new(
    name="UntagPost",
    action=@core.Action::new("untagPost", kind=@core.ActionKind::Delete),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "tag_id",
          @core.PayloadItemType::EntityRef("Tag"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )
  let delete_post = @core.Interaction::new(
    name="DeletePost",
    action=@core.Action::new("deletePost", kind=@core.ActionKind::Delete),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )
  let create_post_and_like_fail = @core.Interaction::new(
    name="CreatePostAndLikeFail",
    action=@core.Action::new(
      "createPostAndLikeFail",
      kind=@core.ActionKind::Create,
    ),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "author_id",
          @core.PayloadItemType::EntityRef("User"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "existing_post_id",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
        @core.PayloadItem::new(
          "tag_id",
          @core.PayloadItemType::EntityRef("Tag"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
  )

  @core.Schema::new(
    entities=[user_entity, post_entity, like_entity, tag_entity],
    relations=[rel_post_author, rel_like_post, rel_like_user, rel_post_tag],
    dictionaries~,
    interactions=[
      create_post, edit_post, reassign_author, submit_post, approve_post, reject_post,
      reopen_post, archive_post, like_post, unlike_post, tag_post, untag_post, delete_post,
      create_post_and_like_fail,
    ],
  )
}

///|
fn register_editorial_handlers(controller : @runtime.Controller) -> Unit raise {
  controller.register_condition("author_exists", async fn(ctx) {
    match ctx.interaction_ctx.payload.get("author_id") {
      Some(@driver.SqlValue::Text(uid)) =>
        ctx.find_one(
          "User",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
        )
        is Some(_)
      _ => false
    }
  })
  controller.register_condition("actor_exists", async fn(ctx) {
    match ctx.interaction_ctx.user_id {
      Some(uid) =>
        ctx.find_one(
          "User",
          @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
        )
        is Some(_)
      None => false
    }
  })
  controller.register_condition("is_reviewer", async fn(ctx) {
    match ctx.interaction_ctx.user_id {
      Some(uid) =>
        match
          ctx.find_one(
            "User",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(uid)),
          ) {
          Some(u) => u.get("role") == Some(@driver.SqlValue::Text("reviewer"))
          None => false
        }
      None => false
    }
  })
  controller.register_condition("is_post_author", async fn(ctx) {
    match
      (ctx.interaction_ctx.user_id, ctx.interaction_ctx.payload.get("post_id")) {
      (Some(uid), Some(@driver.SqlValue::Text(pid))) =>
        match
          ctx.find_one(
            "Post",
            @storage.MatchExp::Eq("id", @driver.SqlValue::Text(pid)),
          ) {
          Some(post) => post.get("author") == Some(@driver.SqlValue::Text(uid))
          None => false
        }
      _ => false
    }
  })

  controller.register_action("CreatePost", async fn(wctx, ictx) {
    let rec : Map[String, @driver.SqlValue] = Map([])
    rec.set(
      "title",
      ictx.payload.get("title").unwrap_or(@driver.SqlValue::Text("")),
    )
    rec.set(
      "body",
      ictx.payload.get("body").unwrap_or(@driver.SqlValue::Text("body")),
    )
    match ictx.payload.get("author_id") {
      Some(aid) => rec.set("author", aid)
      None => ()
    }
    let _ = wctx.create_fact("Post", rec)
  })
  controller.register_action("EditPost", async fn(wctx, ictx) {
    let pid = ictx.payload.get("post_id").unwrap_or(@driver.SqlValue::Text(""))
    let title = ictx.payload.get("title").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.update_fact(
      "Post",
      @storage.MatchExp::Eq("id", pid),
      Map([("title", title)]),
    )
  })
  controller.register_action("ReassignAuthor", async fn(wctx, ictx) {
    let pid = ictx.payload.get("post_id").unwrap_or(@driver.SqlValue::Text(""))
    let new_aid = ictx.payload
      .get("new_author_id")
      .unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.update_fact(
      "Post",
      @storage.MatchExp::Eq("id", pid),
      Map([("author", new_aid)]),
    )
  })
  controller.register_action("LikePost", async fn(wctx, ictx) {
    let pid = ictx.payload.get("post_id").unwrap_or(@driver.SqlValue::Text(""))
    let uid = @driver.SqlValue::Text(ictx.user_id.unwrap_or(""))
    let note = ictx.payload.get("note").unwrap_or(@driver.SqlValue::Text("+1"))
    let _ = wctx.create_fact(
      "Like",
      Map([("post", pid), ("liker", uid), ("note", note)]),
    )
  })
  controller.register_action("UnlikePost", async fn(wctx, ictx) {
    let lid = ictx.payload.get("like_id").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.delete_fact("Like", @storage.MatchExp::Eq("id", lid))
  })
  controller.register_action("TagPost", async fn(wctx, ictx) {
    let pid = match ictx.payload.get("post_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_relation("PostTag", pid, tid)
  })
  controller.register_action("UntagPost", async fn(wctx, ictx) {
    let pid = match ictx.payload.get("post_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let tid = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.delete_relation("PostTag", pid, tid)
  })
  controller.register_action("DeletePost", async fn(wctx, ictx) {
    let pid_val = ictx.payload
      .get("post_id")
      .unwrap_or(@driver.SqlValue::Text(""))
    let pid = match pid_val {
      @driver.SqlValue::Text(s) => s
      _ => ""
    }
    let _ = wctx.delete_fact("Like", @storage.MatchExp::Eq("post", pid_val))
    let tag_links = wctx.find_relations("PostTag", source_id=Some(pid))
    for link in tag_links {
      match link.get("target") {
        Some(@driver.SqlValue::Text(tid)) => {
          let _ = wctx.delete_relation("PostTag", pid, tid)
        }
        _ => ()
      }
    }
    let _ = wctx.delete_fact("Post", @storage.MatchExp::Eq("id", pid_val))
  })
  controller.register_action("CreatePostAndLikeFail", async fn(wctx, ictx) {
    let aid = ictx.payload
      .get("author_id")
      .unwrap_or(@driver.SqlValue::Text(""))
    let existing_pid_val = ictx.payload
      .get("existing_post_id")
      .unwrap_or(@driver.SqlValue::Text(""))
    let existing_pid = match existing_pid_val {
      @driver.SqlValue::Text(s) => s
      _ => ""
    }
    let tid = match ictx.payload.get("tag_id") {
      Some(@driver.SqlValue::Text(s)) => s
      _ => ""
    }
    let _ = wctx.create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Transient Rolled-Back Post")),
        ("body", @driver.SqlValue::Text("never persisted")),
        ("author", aid),
      ]),
    )
    let _ = wctx.create_fact(
      "Like",
      Map([
        ("post", existing_pid_val),
        ("liker", aid),
        ("note", @driver.SqlValue::Text("transient like")),
      ]),
    )
    let _ = wctx.create_relation("PostTag", existing_pid, tid)
    raise @runtime.RuntimeError::ActionFailed(
      interaction="CreatePostAndLikeFail",
      message="injected mid-action failure after multi-table writes",
    )
  })
}

///|
/// Independenly invokes `CountHandle::compute_full` for every global and property
/// `Count` in the editorial schema and asserts 100% equivalence against persisted
/// `Controller` values and direct underlying storage row counts.
async fn assert_all_editorial_counts_match_full_recompute(
  schema : @core.Schema,
  driver : &@driver.DatabaseDriver,
  controller : @runtime.Controller,
) -> Unit {
  let g_total_h = @computations.CountHandle::new(
    "verify_total_posts",
    @runtime.ComputationTarget::Global("total_posts"),
    @core.CountSpec::new(record_name="Post"),
    schema=Some(schema),
  )
  let g_pub_h = @computations.CountHandle::new(
    "verify_published_posts",
    @runtime.ComputationTarget::Global("published_posts"),
    @core.CountSpec::new(
      record_name="Post",
      match_exp=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::eq(Json::string("published")),
        ),
      ),
    ),
    schema=Some(schema),
  )
  let g_likes_h = @computations.CountHandle::new(
    "verify_total_likes",
    @runtime.ComputationTarget::Global("total_likes"),
    @core.CountSpec::new(record_name="Like"),
    schema=Some(schema),
  )
  let u_posts_h = @computations.CountHandle::new(
    "verify_user_post_count",
    @runtime.ComputationTarget::Property(entity="User", property="post_count"),
    @core.CountSpec::new(record_name="Post", property_name=Some("posts")),
    schema=Some(schema),
  )
  let u_pub_h = @computations.CountHandle::new(
    "verify_user_pub_post_count",
    @runtime.ComputationTarget::Property(
      entity="User",
      property="published_post_count",
    ),
    @core.CountSpec::new(
      record_name="Post",
      property_name=Some("posts"),
      match_exp=Some(
        @core.BoolExp::atom(
          "status",
          @core.MatchOp::eq(Json::string("published")),
        ),
      ),
    ),
    schema=Some(schema),
  )
  let p_likes_h = @computations.CountHandle::new(
    "verify_post_like_count",
    @runtime.ComputationTarget::Property(entity="Post", property="like_count"),
    @core.CountSpec::new(record_name="Like", property_name=Some("likes")),
    schema=Some(schema),
  )
  let p_tags_h = @computations.CountHandle::new(
    "verify_post_tag_count",
    @runtime.ComputationTarget::Property(entity="Post", property="tag_count"),
    @core.CountSpec::new(record_name="Tag", property_name=Some("tags")),
    schema=Some(schema),
  )

  let all_posts = controller.find_records("Post")
  let all_likes = controller.find_records("Like")
  let all_users = controller.find_records("User")
  let mut raw_published_posts = 0L
  for p in all_posts {
    if p.get("status") == Some(@driver.SqlValue::Text("published")) {
      raw_published_posts = raw_published_posts + 1L
    }
  }

  let (full_total, full_pub, full_likes) : (
    @runtime.ComputationOutput,
    @runtime.ComputationOutput,
    @runtime.ComputationOutput,
  ) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
    let ctx = @runtime.ComputationContext::new(
      @kernel.Cap::mint(),
      storage=controller.storage(@kernel.Cap::mint()),
      tx~,
      now_ms=0L,
    )
    let a = @runtime.ComputationHandle::compute_full(g_total_h, ctx, None)
    let b = @runtime.ComputationHandle::compute_full(g_pub_h, ctx, None)
    let c = @runtime.ComputationHandle::compute_full(g_likes_h, ctx, None)
    (a, b, c)
  })
  assert_eq(
    full_total,
    @runtime.ComputationOutput::Value(
      @driver.SqlValue::Int(all_posts.length().to_int64()),
    ),
  )
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(all_posts.length().to_int64())),
  )
  assert_eq(
    full_pub,
    @runtime.ComputationOutput::Value(
      @driver.SqlValue::Int(raw_published_posts),
    ),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(raw_published_posts)),
  )
  assert_eq(
    full_likes,
    @runtime.ComputationOutput::Value(
      @driver.SqlValue::Int(all_likes.length().to_int64()),
    ),
  )
  assert_eq(
    controller.get_global_value("total_likes"),
    Some(@driver.SqlValue::Int(all_likes.length().to_int64())),
  )

  for u in all_users {
    let uid = u.id().unwrap()
    let (full_u_posts, full_u_pub) : (
      @runtime.ComputationOutput,
      @runtime.ComputationOutput,
    ) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=controller.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=0L,
      )
      let a = @runtime.ComputationHandle::compute_full(
        u_posts_h,
        ctx,
        Some(uid),
      )
      let b = @runtime.ComputationHandle::compute_full(u_pub_h, ctx, Some(uid))
      (a, b)
    })
    match full_u_posts {
      @runtime.ComputationOutput::Value(v) =>
        assert_eq(u.get("post_count"), Some(v))
      _ => fail("expected Value from User.post_count compute_full")
    }
    match full_u_pub {
      @runtime.ComputationOutput::Value(v) =>
        assert_eq(u.get("published_post_count"), Some(v))
      _ => fail("expected Value from User.published_post_count compute_full")
    }
  }

  for p in all_posts {
    let pid = p.id().unwrap()
    let (full_p_likes, full_p_tags) : (
      @runtime.ComputationOutput,
      @runtime.ComputationOutput,
    ) = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(tx) {
      let ctx = @runtime.ComputationContext::new(
        @kernel.Cap::mint(),
        storage=controller.storage(@kernel.Cap::mint()),
        tx~,
        now_ms=0L,
      )
      let a = @runtime.ComputationHandle::compute_full(
        p_likes_h,
        ctx,
        Some(pid),
      )
      let b = @runtime.ComputationHandle::compute_full(p_tags_h, ctx, Some(pid))
      (a, b)
    })
    match full_p_likes {
      @runtime.ComputationOutput::Value(v) =>
        assert_eq(p.get("like_count"), Some(v))
      _ => fail("expected Value from Post.like_count compute_full")
    }
    match full_p_tags {
      @runtime.ComputationOutput::Value(v) =>
        assert_eq(p.get("tag_count"), Some(v))
      _ => fail("expected Value from Post.tag_count compute_full")
    }
  }
}

///|
async test "e2e vertical spine: multi-step editorial workflow (Interaction -> Event -> StateMachine + Count) with incremental trace and compute_full equivalence" {
  let schema = build_editorial_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(tracer=Some(tracer))
  let controller = @runtime.Controller::new(schema, driver, clock~, registry~)
  let hook = E2eLifecycleHook::new()
  controller.register_hook(hook)
  register_editorial_handlers(controller)

  controller.setup()
  assert_eq(hook.setup_count, 1)
  assert_eq(controller.computation_count(), 8)

  let t_total_posts = tracer.get("global:total_posts").unwrap()
  let t_pub_posts = tracer.get("global:published_posts").unwrap()
  let t_total_likes = tracer.get("global:total_likes").unwrap()
  let t_user_posts = tracer.get("User.post_count").unwrap()
  let t_user_pub = tracer.get("User.published_post_count").unwrap()
  let t_post_likes = tracer.get("Post.like_count").unwrap()
  let t_post_tags = tracer.get("Post.tag_count").unwrap()
  let t_post_sm = tracer.get("Post.status").unwrap()

  // Initial setup performs 1 full_recompute on globals and 0 on empty entity tables.
  assert_eq(t_total_posts.full_recompute_count(), 1)
  assert_eq(t_pub_posts.full_recompute_count(), 1)
  assert_eq(t_total_likes.full_recompute_count(), 1)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // 1. Bootstrap users & tags via fact storage
  let alice = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("role", @driver.SqlValue::Text("author")),
      ]),
    )
  let bob = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Bob")),
        ("role", @driver.SqlValue::Text("author")),
      ]),
    )
  let carol = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Carol")),
        ("role", @driver.SqlValue::Text("reviewer")),
      ]),
    )
  let tag_moon = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("moonbit"))]))
  let tag_sql = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("sql"))]))
  let alice_id = alice.id().unwrap()
  let bob_id = bob.id().unwrap()
  let carol_id = carol.id().unwrap()
  let tag_moon_id = tag_moon.id().unwrap()
  let tag_sql_id = tag_sql.id().unwrap()

  // Record baseline full_recompute counts after user creation (Phase A initializes each User once)
  let user_posts_full_base = t_user_posts.full_recompute_count()
  let user_pub_full_base = t_user_pub.full_recompute_count()

  // 2. Dispatch CreatePost interactions (3 posts across 2 authors)
  clock.advance(1000L)
  let first_dispatch = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Vertical Spine 101")),
        ("author_id", @driver.SqlValue::Text(alice_id)),
      ]),
    ),
  )
  clock.advance(1000L)
  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Draft Notes")),
        ("author_id", @driver.SqlValue::Text(alice_id)),
      ]),
    ),
  )
  clock.advance(1000L)
  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(bob_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Bob Announcement")),
        ("author_id", @driver.SqlValue::Text(bob_id)),
      ]),
    ),
  )
  assert_eq(hook.after_commit_count, 8)

  let posts = controller.find_records("Post")
  assert_eq(posts.length(), 3)
  let p1 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq(
        "title",
        @driver.SqlValue::Text("Vertical Spine 101"),
      ),
    )
    .unwrap()
  let p2 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Draft Notes")),
    )
    .unwrap()
  let p3 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Bob Announcement")),
    )
    .unwrap()
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()
  let p3_id = p3.id().unwrap()

  assert_eq(p1.get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(p2.get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(p3.get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  // Verify Count took Incremental branch (NEVER FullRecompute) on Post creation
  assert_eq(t_total_posts.incremental_count(), 3)
  assert_eq(t_total_posts.full_recompute_count(), 1)
  assert_eq(t_user_posts.incremental_count(), 3)
  assert_eq(t_user_posts.full_recompute_count(), user_posts_full_base)

  let post_likes_full_base = t_post_likes.full_recompute_count()
  let post_tags_full_base = t_post_tags.full_recompute_count()
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // 3. EditPost touches only `title`: filtered/relation Counts MUST Skip
  let total_inc_before_edit = t_total_posts.incremental_count()
  let pub_skip_before_edit = t_pub_posts.skip_count()
  let user_posts_skip_before_edit = t_user_posts.skip_count()
  let _ = controller.dispatch(
    "EditPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("post_id", @driver.SqlValue::Text(p1_id)),
        ("title", @driver.SqlValue::Text("Vertical Spine 101 (Revised)")),
      ]),
    ),
  )
  assert_eq(t_total_posts.incremental_count(), total_inc_before_edit)
  assert_true(t_pub_posts.skip_count() > pub_skip_before_edit)
  assert_true(t_user_posts.skip_count() > user_posts_skip_before_edit)

  // 3b. ReassignAuthor moves p2 from Alice -> Bob via ManyToOne inline FK update:
  // User.post_count MUST update both hosts incrementally without FullRecompute
  let user_posts_inc_before_reassign = t_user_posts.incremental_count()
  let _ = controller.dispatch(
    "ReassignAuthor",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([
        ("post_id", @driver.SqlValue::Text(p2_id)),
        ("new_author_id", @driver.SqlValue::Text(bob_id)),
      ]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alice_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(bob_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_true(t_user_posts.incremental_count() > user_posts_inc_before_reassign)
  assert_eq(t_user_posts.full_recompute_count(), user_posts_full_base)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // 4. Multi-step StateMachine lifecycle: draft -> pending_review -> rejected -> draft -> pending_review -> published
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )
  let _ = controller.dispatch(
    "RejectPost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("rejected")),
  )
  let _ = controller.dispatch(
    "ReopenPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let pub_inc_before_approve = t_pub_posts.incremental_count()
  let user_pub_inc_before_approve = t_user_pub.incremental_count()
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alice_id)),
    )
    .unwrap()
    .get("published_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(t_pub_posts.incremental_count() > pub_inc_before_approve)
  assert_eq(t_pub_posts.full_recompute_count(), 1)
  assert_true(t_user_pub.incremental_count() > user_pub_inc_before_approve)
  assert_eq(t_user_pub.full_recompute_count(), user_pub_full_base)
  assert_eq(t_post_sm.incremental_count(), 5)

  // Publish p3 as well
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(bob_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p3_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p3_id))]),
    ),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // 5. Likes (n:1) & Tags (n:n) add + delete down to 0, verifying pure Incremental updates
  let _ = controller.dispatch(
    "LikePost",
    @runtime.InteractionContext::new(
      user_id=Some(bob_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "LikePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "TagPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("post_id", @driver.SqlValue::Text(p1_id)),
        ("tag_id", @driver.SqlValue::Text(tag_moon_id)),
      ]),
    ),
  )
  let _ = controller.dispatch(
    "TagPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("post_id", @driver.SqlValue::Text(p1_id)),
        ("tag_id", @driver.SqlValue::Text(tag_sql_id)),
      ]),
    ),
  )

  // Hydrated tree query verifying n:1 author + n:n tags + derived counts together
  let hydrated_p1 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      query=@storage.AttributeQuery::Tree(
        fields=["id", "title", "status", "like_count", "tag_count"],
        relations=[
          @storage.RelationQuery::new("author", fields=[
            "id", "name", "post_count",
          ]),
          @storage.RelationQuery::new("tags", fields=["id", "label"]),
        ],
      ),
    )
    .unwrap()
  assert_eq(hydrated_p1.get("like_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(hydrated_p1.get("tag_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    hydrated_p1.get_related_one("author").unwrap().get("name"),
    Some(@driver.SqlValue::Text("Alice")),
  )
  assert_eq(hydrated_p1.get_related_many("tags").unwrap().length(), 2)
  assert_eq(t_post_likes.incremental_count(), 2)
  assert_eq(t_post_likes.full_recompute_count(), post_likes_full_base)
  assert_eq(t_total_likes.incremental_count(), 2)
  assert_eq(t_total_likes.full_recompute_count(), 1)
  assert_eq(t_post_tags.incremental_count(), 2)
  assert_eq(t_post_tags.full_recompute_count(), post_tags_full_base)

  // Remove all likes and one tag, checking boundary drop to 0
  let likes = controller.find_records(
    "Like",
    match_exp=@storage.MatchExp::Eq("post", @driver.SqlValue::Text(p1_id)),
  )
  assert_eq(likes.length(), 2)
  for lk in likes {
    let _ = controller.dispatch(
      "UnlikePost",
      @runtime.InteractionContext::new(
        user_id=Some(alice_id),
        payload=Map([("like_id", @driver.SqlValue::Text(lk.id().unwrap()))]),
      ),
    )
  }
  let _ = controller.dispatch(
    "UntagPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("post_id", @driver.SqlValue::Text(p1_id)),
        ("tag_id", @driver.SqlValue::Text(tag_sql_id)),
      ]),
    ),
  )
  let p1_after_unlike = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
  assert_eq(p1_after_unlike.get("like_count"), Some(@driver.SqlValue::Int(0L)))
  assert_eq(p1_after_unlike.get("tag_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    controller.get_global_value("total_likes"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(t_post_likes.incremental_count(), 4)
  assert_eq(t_post_likes.full_recompute_count(), post_likes_full_base)
  assert_eq(t_post_tags.incremental_count(), 3)
  assert_eq(t_post_tags.full_recompute_count(), post_tags_full_base)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // 6. Archive p1 (published -> archived) then delete all posts down to 0
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alice_id)),
    )
    .unwrap()
    .get("published_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  for pid in [p3_id, p1_id, p2_id] {
    let _ = controller.dispatch(
      "DeletePost",
      @runtime.InteractionContext::new(
        user_id=Some(carol_id),
        payload=Map([("post_id", @driver.SqlValue::Text(pid))]),
      ),
    )
  }

  assert_eq(controller.find_records("Post").length(), 0)
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(t_total_posts.incremental_count(), 6)
  assert_eq(t_total_posts.full_recompute_count(), 1)
  assert_eq(t_pub_posts.full_recompute_count(), 1)
  assert_eq(t_total_likes.full_recompute_count(), 1)
  assert_eq(t_user_posts.full_recompute_count(), user_posts_full_base)
  assert_eq(t_user_pub.full_recompute_count(), user_pub_full_base)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // Verify _InteractionEvent_ ledger matches exact committed dispatch count (23 dispatches; +5 bootstrap create_fact commits)
  let events = controller.find_records(@core.interaction_event_entity_name)
  assert_eq(events.length(), 23)
  let first_event = controller
    .find_one(
      @core.interaction_event_entity_name,
      @storage.MatchExp::Eq(
        "id",
        @driver.SqlValue::Text(first_dispatch.event_id),
      ),
    )
    .unwrap()
  assert_eq(
    first_event.get("interaction_name"),
    Some(@driver.SqlValue::Text("CreatePost")),
  )
  assert_eq(first_event.get("user_id"), Some(@driver.SqlValue::Text(alice_id)))
  assert_eq(
    first_event.get("created_at"),
    Some(@driver.SqlValue::Int(1700000001000L)),
  )
  match first_event.get("payload_json") {
    Some(@driver.SqlValue::Text(raw_json)) => {
      let parsed = @json.parse(raw_json)
      match parsed {
        Object(obj) => {
          assert_eq(obj.get("title"), Some(Json::string("Vertical Spine 101")))
          assert_eq(obj.get("author_id"), Some(Json::string(alice_id)))
        }
        _ => fail("expected JSON object in _InteractionEvent_.payload_json")
      }
    }
    _ => fail("expected Text payload_json on _InteractionEvent_")
  }
  assert_eq(hook.after_commit_count, 28)
  assert_eq(hook.committed_event_ids.length(), 28)
  driver.close()
}

///|
async test "e2e vertical spine: three-way single-transaction atomic rollback (condition, action, computation) and post-rollback Count zero-drift" {
  let schema = build_editorial_schema(include_audit_mirror=true)
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700001000000L)
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(tracer=Some(tracer))
  let controller = @runtime.Controller::new(schema, driver, clock~, registry~)
  let audit_handle = FaultInjectingAuditHandle::new(
    "global:audit_mirror",
    @runtime.ComputationTarget::Global("audit_mirror"),
  )
  controller.register_computation(@kernel.Cap::mint(), audit_handle)
  let hook = E2eLifecycleHook::new()
  controller.register_hook(hook)
  register_editorial_handlers(controller)

  controller.setup()

  let alice = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("role", @driver.SqlValue::Text("author")),
      ]),
    )
  let carol = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Carol")),
        ("role", @driver.SqlValue::Text("reviewer")),
      ]),
    )
  let tag_moon = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("moonbit"))]))
  let alice_id = alice.id().unwrap()
  let carol_id = carol.id().unwrap()
  let tag_moon_id = tag_moon.id().unwrap()

  // Seed baseline: 1 draft post with 1 like
  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Baseline Post")),
        ("author_id", @driver.SqlValue::Text(alice_id)),
      ]),
    ),
  )
  let p1 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Baseline Post")),
    )
    .unwrap()
  let p1_id = p1.id().unwrap()
  let _ = controller.dispatch(
    "LikePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(hook.after_commit_count, 5)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // Capture exact pre-failure snapshot
  let snap_users = controller.find_records("User")
  let snap_posts = controller.find_records("Post")
  let snap_likes = controller.find_records("Like")
  let snap_tags = controller.find_relations("PostTag")
  let snap_events = controller.find_records(@core.interaction_event_entity_name)
  let snap_total_posts = controller.get_global_value("total_posts")
  let snap_pub_posts = controller.get_global_value("published_posts")
  let snap_total_likes = controller.get_global_value("total_likes")
  let snap_audit = controller.get_global_value("audit_mirror")
  let snap_after_commit = hook.after_commit_count

  // Failure Path (a1): Condition BoolExp predicate denial (empty title)
  let mut denied_pred = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(
        user_id=Some(alice_id),
        payload=Map([
          ("title", @driver.SqlValue::Text("")),
          ("author_id", @driver.SqlValue::Text(alice_id)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      denied_pred = condition == "non_empty_title"
    _ => ()
  }
  assert_true(denied_pred)

  // Failure Path (a2): Condition async handler denial (non-reviewer approving)
  let mut denied_handler = false
  try {
    let _ = controller.dispatch(
      "ApprovePost",
      @runtime.InteractionContext::new(
        user_id=Some(alice_id),
        payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      denied_handler = condition == "is_reviewer"
    _ => ()
  }
  assert_true(denied_handler)

  // Assert exact snapshot preserved after both admission denials
  assert_eq(controller.find_records("User"), snap_users)
  assert_eq(controller.find_records("Post"), snap_posts)
  assert_eq(controller.find_records("Like"), snap_likes)
  assert_eq(controller.find_relations("PostTag"), snap_tags)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name),
    snap_events,
  )
  assert_eq(controller.get_global_value("total_posts"), snap_total_posts)
  assert_eq(controller.get_global_value("published_posts"), snap_pub_posts)
  assert_eq(controller.get_global_value("total_likes"), snap_total_likes)
  assert_eq(controller.get_global_value("audit_mirror"), snap_audit)
  assert_eq(hook.after_commit_count, snap_after_commit)

  // Failure Path (b): Mid-action failure after multi-table fact + relation writes
  let mut saw_action_fail = false
  try {
    let _ = controller.dispatch(
      "CreatePostAndLikeFail",
      @runtime.InteractionContext::new(
        user_id=Some(alice_id),
        payload=Map([
          ("author_id", @driver.SqlValue::Text(alice_id)),
          ("existing_post_id", @driver.SqlValue::Text(p1_id)),
          ("tag_id", @driver.SqlValue::Text(tag_moon_id)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(interaction~, ..) =>
      saw_action_fail = interaction == "CreatePostAndLikeFail"
    _ => ()
  }
  assert_true(saw_action_fail)
  assert_eq(controller.find_records("User"), snap_users)
  assert_eq(controller.find_records("Post"), snap_posts)
  assert_eq(controller.find_records("Like"), snap_likes)
  assert_eq(controller.find_relations("PostTag"), snap_tags)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name),
    snap_events,
  )
  assert_eq(controller.get_global_value("total_posts"), snap_total_posts)
  assert_eq(controller.get_global_value("published_posts"), snap_pub_posts)
  assert_eq(controller.get_global_value("total_likes"), snap_total_likes)
  assert_eq(controller.get_global_value("audit_mirror"), snap_audit)
  assert_eq(hook.after_commit_count, snap_after_commit)

  // Failure Path (c1): Mid-computation failure AFTER upstream Count writes inside tx
  let mut saw_comp_fail_create = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(
        user_id=Some(alice_id),
        payload=Map([
          ("title", @driver.SqlValue::Text("FAIL_IN_COMPUTATION")),
          ("author_id", @driver.SqlValue::Text(alice_id)),
        ]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(computation~, ..) =>
      saw_comp_fail_create = computation == "global:audit_mirror"
    _ => ()
  }
  assert_true(saw_comp_fail_create)
  assert_eq(controller.find_records("User"), snap_users)
  assert_eq(controller.find_records("Post"), snap_posts)
  assert_eq(controller.find_records("Like"), snap_likes)
  assert_eq(controller.find_relations("PostTag"), snap_tags)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name),
    snap_events,
  )
  assert_eq(controller.get_global_value("total_posts"), snap_total_posts)
  assert_eq(controller.get_global_value("published_posts"), snap_pub_posts)
  assert_eq(controller.get_global_value("total_likes"), snap_total_likes)
  assert_eq(controller.get_global_value("audit_mirror"), snap_audit)
  assert_eq(hook.after_commit_count, snap_after_commit)

  // Failure Path (c2): Submit p1, then fail mid-computation AFTER StateMachine + filtered Count wrote
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let snap_before_pub_fail_posts = controller.find_records("Post")
  let snap_before_pub_fail_users = controller.find_records("User")
  let snap_before_pub_fail_events = controller.find_records(
    @core.interaction_event_entity_name,
  )
  let snap_before_pub_fail_commits = hook.after_commit_count
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )

  audit_handle.fail_on_publish = true
  let mut saw_comp_fail_pub = false
  try {
    let _ = controller.dispatch(
      "ApprovePost",
      @runtime.InteractionContext::new(
        user_id=Some(carol_id),
        payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::ComputationFailed(computation~, ..) =>
      saw_comp_fail_pub = computation == "global:audit_mirror"
    _ => ()
  }
  assert_true(saw_comp_fail_pub)
  // StateMachine transition, published_posts, User.published_post_count, and _InteractionEvent_ ALL rolled back!
  assert_eq(controller.find_records("Post"), snap_before_pub_fail_posts)
  assert_eq(controller.find_records("User"), snap_before_pub_fail_users)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name),
    snap_before_pub_fail_events,
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(hook.after_commit_count, snap_before_pub_fail_commits)

  // Post-rollback zero-drift proof: subsequent valid dispatches after all rollbacks MUST read
  // the true persisted baseline via Incremental (not stale in-memory cache) and match compute_full.
  audit_handle.fail_on_publish = false
  let t_total_posts = tracer.get("global:total_posts").unwrap()
  let t_pub_posts = tracer.get("global:published_posts").unwrap()
  let t_user_posts = tracer.get("User.post_count").unwrap()
  let t_user_pub = tracer.get("User.published_post_count").unwrap()

  let total_full_before = t_total_posts.full_recompute_count()
  let pub_full_before = t_pub_posts.full_recompute_count()
  let user_posts_full_before = t_user_posts.full_recompute_count()
  let user_pub_full_before = t_user_pub.full_recompute_count()
  let total_inc_before = t_total_posts.incremental_count()
  let pub_inc_before = t_pub_posts.incremental_count()
  let user_posts_inc_before = t_user_posts.incremental_count()
  let user_pub_inc_before = t_user_pub.incremental_count()

  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Post After Rollbacks")),
        ("author_id", @driver.SqlValue::Text(alice_id)),
      ]),
    ),
  )
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )

  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  let alice_after = controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(alice_id)),
    )
    .unwrap()
  assert_eq(alice_after.get("post_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    alice_after.get("published_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_true(t_total_posts.incremental_count() > total_inc_before)
  assert_eq(t_total_posts.full_recompute_count(), total_full_before)
  assert_true(t_pub_posts.incremental_count() > pub_inc_before)
  assert_eq(t_pub_posts.full_recompute_count(), pub_full_before)
  assert_true(t_user_posts.incremental_count() > user_posts_inc_before)
  assert_eq(t_user_posts.full_recompute_count(), user_posts_full_before)
  assert_true(t_user_pub.incremental_count() > user_pub_inc_before)
  assert_eq(t_user_pub.full_recompute_count(), user_pub_full_before)
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)

  // Delete published p1 (also deletes its Like) and verify counts converge cleanly
  let _ = controller.dispatch(
    "DeletePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("total_likes"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)
  driver.close()
}

///|
async test "e2e vertical spine: unidirectional data flow DerivedFieldGuard across direct writes, actions, derived entities, and derived relation inline FKs" {
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("published"),
      ],
      initial_state="draft",
      transfers=[
        @core.StateTransferSpec::new(
          current="draft",
          next="published",
          trigger_record=@core.interaction_event_entity_name,
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("PublishPost")),
            ),
          ),
          target_id_path="payload.post_id",
        ),
      ],
    ),
  )
  let user_post_count = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Post", property_name=Some("posts")),
  )
  let user_entity = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int("post_count", computation=Some(user_post_count)),
  ])
  let post_entity = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", computation=Some(status_sm)),
  ])
  let tag_entity = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  // Derived entity (FilteredEntity)
  let published_post_view = @core.Entity::filtered(
    "PublishedPost",
    base_entity="Post",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::eq(Json::string("published")),
    ),
  )

  let rel_author = @core.Relation::new(
    name=Some("PostAuthor"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Derived ManyToOne relation (inline FK on Post.primary_reviewer)
  let rel_derived_reviewer = @core.Relation::new(
    name=Some("PostPrimaryReviewer"),
    source="Post",
    source_property="primary_reviewer",
    target="User",
    target_property="reviewed_posts",
    cardinality=@core.Cardinality::ManyToOne,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "id",
        ]),
        callback_name: "assign_primary_reviewer",
        async_config: None,
      }),
    ),
  )
  // Derived OneToMany relation (inline FK on Post.featured_owner)
  let rel_derived_featured_owner = @core.Relation::new(
    name=Some("UserFeaturedPosts"),
    source="User",
    source_property="featured_posts",
    target="Post",
    target_property="featured_owner",
    cardinality=@core.Cardinality::OneToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "id",
        ]),
        callback_name: "assign_featured_owner",
        async_config: None,
      }),
    ),
  )
  // Derived ManyToMany relation (join table)
  let rel_base_tag = @core.Relation::new(
    name=Some("PostTag"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let rel_derived_featured_tag = @core.Relation::filtered(
    name="PostFeaturedTag",
    base_relation="PostTag",
    source="Post",
    source_property="featured_tags",
    target="Tag",
    target_property="featured_in",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::True,
  )

  let tamper_prop_action = @core.Interaction::new(
    name="TamperPropAction",
    action=@core.Action::new("tamperPropAction", kind=@core.ActionKind::Update),
  )
  let tamper_fk_action = @core.Interaction::new(
    name="TamperDerivedFkAction",
    action=@core.Action::new(
      "tamperDerivedFkAction",
      kind=@core.ActionKind::Create,
    ),
  )
  let publish_post = @core.Interaction::new(
    name="PublishPost",
    action=@core.Action::new(
      "publishPost",
      kind=@core.ActionKind::Custom("publish"),
    ),
  )

  let schema = @core.Schema::new(
    entities=[user_entity, post_entity, tag_entity, published_post_view],
    relations=[
      rel_author, rel_derived_reviewer, rel_derived_featured_owner, rel_base_tag,
      rel_derived_featured_tag,
    ],
    interactions=[tamper_prop_action, tamper_fk_action, publish_post],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let registry = @computations.builtin_computation_registry()
  let controller = @runtime.Controller::new(schema, driver, registry~)
  // Provide explicit no-op handles for the mock Transform relations declared solely
  // to test DerivedFieldGuard on inline FKs (preventing unregistered-callback fail-fast
  // once built-in Transform factories are registered).
  let noop_reviewer : GuardNoopRelationHandle = {
    handle_id: "relation:PostPrimaryReviewer",
    relation_name: "PostPrimaryReviewer",
  }
  let noop_featured : GuardNoopRelationHandle = {
    handle_id: "relation:UserFeaturedPosts",
    relation_name: "UserFeaturedPosts",
  }
  controller.register_computation(@kernel.Cap::mint(), noop_reviewer)
  controller.register_computation(@kernel.Cap::mint(), noop_featured)

  controller.register_action("TamperPropAction", async fn(wctx, ictx) {
    // First perform a valid fact write to prove full rollback on subsequent guard violation
    let _ = wctx.create_fact(
      "User",
      Map([("name", @driver.SqlValue::Text("TransientUserShouldRollback"))]),
    )
    let pid = ictx.payload.get("post_id").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.update_fact(
      "Post",
      @storage.MatchExp::Eq("id", pid),
      Map([("status", @driver.SqlValue::Text("published"))]),
    )
  })
  controller.register_action("TamperDerivedFkAction", async fn(wctx, ictx) {
    let uid = ictx.payload.get("user_id").unwrap_or(@driver.SqlValue::Text(""))
    let _ = wctx.create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Forged Reviewer FK")),
        ("primary_reviewer", uid),
      ]),
    )
  })

  controller.setup()

  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let u1_id = u1.id().unwrap()
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Legitimate Post")),
        ("author", @driver.SqlValue::Text(u1_id)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Tag", Map([("label", @driver.SqlValue::Text("axiom"))]))
  let t1_id = t1.id().unwrap()

  // Snapshot before tamper attempts
  let users_before = controller.find_records("User")
  let posts_before = controller.find_records("Post")
  let events_before = controller.find_records(
    @core.interaction_event_entity_name,
  )

  // 1. Direct create_fact on derived property `Post.status`
  let mut err1 = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Post",
        Map([
          ("title", @driver.SqlValue::Text("Forged Status")),
          ("status", @driver.SqlValue::Text("published")),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err1 = entity == "Post" && field == "status"
    _ => ()
  }
  assert_true(err1)

  // 2. Direct update_fact on derived property `Post.status` and `User.post_count`
  let mut err2a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
        Map([("status", @driver.SqlValue::Text("published"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err2a = entity == "Post" && field == "status"
    _ => ()
  }
  assert_true(err2a)

  let mut err2b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "User",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
        Map([("post_count", @driver.SqlValue::Int(999L))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err2b = entity == "User" && field == "post_count"
    _ => ()
  }
  assert_true(err2b)

  // 3. Interaction action tampering derived property rolls back earlier fact write + event
  let mut err3 = false
  try {
    let _ = controller.dispatch(
      "TamperPropAction",
      @runtime.InteractionContext::new(
        user_id=Some(u1_id),
        payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err3 = entity == "Post" && field == "status"
    _ => ()
  }
  assert_true(err3)

  // 4. Direct create_fact & delete_fact on derived entity `PublishedPost`
  let mut err4a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "PublishedPost",
        Map([("title", @driver.SqlValue::Text("Fake View Row"))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err4a = entity == "PublishedPost" && field == "*"
    _ => ()
  }
  assert_true(err4a)

  let mut err4b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .delete_fact("PublishedPost", @storage.MatchExp::All)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err4b = entity == "PublishedPost" && field == "*"
    _ => ()
  }
  assert_true(err4b)

  // 5. Direct writes and action writes targeting derived relation inline FKs (`ManyToOne` & `OneToMany`)
  let mut err5a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_fact(
        "Post",
        Map([
          ("title", @driver.SqlValue::Text("Bad FK")),
          ("primary_reviewer", @driver.SqlValue::Text(u1_id)),
        ]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err5a = entity == "Post" && field == "primary_reviewer"
    _ => ()
  }
  assert_true(err5a)

  let mut err5b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .update_fact(
        "Post",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
        Map([("featured_owner", @driver.SqlValue::Text(u1_id))]),
      )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err5b = entity == "Post" && field == "featured_owner"
    _ => ()
  }
  assert_true(err5b)

  let mut err5c = false
  try {
    let _ = controller.dispatch(
      "TamperDerivedFkAction",
      @runtime.InteractionContext::new(
        user_id=Some(u1_id),
        payload=Map([("user_id", @driver.SqlValue::Text(u1_id))]),
      ),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err5c = entity == "Post" && field == "primary_reviewer"
    _ => ()
  }
  assert_true(err5c)

  // 6. Direct create_relation & delete_relation on derived ManyToMany relation
  let mut err6a = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .create_relation("PostFeaturedTag", p1_id, t1_id)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err6a = entity == "PostFeaturedTag" && field == "*"
    _ => ()
  }
  assert_true(err6a)

  let mut err6b = false
  try {
    let _ = controller
      .test_writer(@test_support.TestCap::mint())
      .delete_relation("PostFeaturedTag", p1_id, t1_id)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      err6b = entity == "PostFeaturedTag" && field == "*"
    _ => ()
  }
  assert_true(err6b)

  // All 9 tamper attempts left the database and event table completely unchanged
  assert_eq(controller.find_records("User"), users_before)
  assert_eq(controller.find_records("Post"), posts_before)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name),
    events_before,
  )
  driver.close()
}

///|
async test "e2e vertical spine: StateMachine illegal transition rejection, non-matching trigger isolation, and duplicate trigger idempotency" {
  let schema = build_editorial_schema()
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(tracer=Some(tracer))
  let controller = @runtime.Controller::new(schema, driver, registry~)
  register_editorial_handlers(controller)

  controller.setup()

  let alice = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("role", @driver.SqlValue::Text("author")),
      ]),
    )
  let carol = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Carol")),
        ("role", @driver.SqlValue::Text("reviewer")),
      ]),
    )
  let alice_id = alice.id().unwrap()
  let carol_id = carol.id().unwrap()

  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([
        ("title", @driver.SqlValue::Text("Guarded Post")),
        ("author_id", @driver.SqlValue::Text(alice_id)),
      ]),
    ),
  )
  let p1 = controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("title", @driver.SqlValue::Text("Guarded Post")),
    )
    .unwrap()
  let p1_id = p1.id().unwrap()
  assert_eq(p1.get("status"), Some(@driver.SqlValue::Text("draft")))

  let t_sm = tracer.get("Post.status").unwrap()
  let sm_inc_0 = t_sm.incremental_count()
  let sm_skip_0 = t_sm.skip_count()

  // 1. Illegal jumps from `draft`: ApprovePost, ArchivePost, ReopenPost must be rejected/skipped
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ReopenPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(t_sm.incremental_count(), sm_inc_0)
  assert_true(t_sm.skip_count() > sm_skip_0)

  // 2. Non-matching trigger interaction (`LikePost` with same `post_id`) and nonexistent `post_id`
  let _ = controller.dispatch(
    "LikePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text("nonexistent_post_id"))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  assert_eq(t_sm.incremental_count(), sm_inc_0)

  // 3. Valid draft -> pending_review -> published
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  // Illegal ArchivePost from pending_review must be ignored
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )

  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // 4. Duplicate/backward triggers on `published` must NOT revert status or double-count
  let sm_inc_at_pub = t_sm.incremental_count()
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      user_id=Some(alice_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "RejectPost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(t_sm.incremental_count(), sm_inc_at_pub)

  // 5. Archive and confirm terminal state refuses ApprovePost / SubmitPost
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  let _ = controller.dispatch(
    "ApprovePost",
    @runtime.InteractionContext::new(
      user_id=Some(carol_id),
      payload=Map([("post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_all_editorial_counts_match_full_recompute(schema, driver, controller)
  driver.close()
}

///|
async test "e2e vertical spine: scope boundary typed errors for reserved unimplemented capabilities" {
  // 1. Live PostgresDriver::open rejects invalid configuration with typed DriverError::ConnectionFailed
  //    and SQLite capability guard rejects unsupported FOR UPDATE with DriverError::TransactionCapability
  let mut saw_pg_conn_err = false
  try {
    let _ = @driver.PostgresDriver::open(
      "postgresql://axiom:axiom@127.0.0.1:55439/axiom_default",
      max_connections=0,
    )
  } catch {
    @driver.DriverError::ConnectionFailed(msg) =>
      saw_pg_conn_err = msg.contains("max_connections")
    _ => ()
  }
  assert_true(saw_pg_conn_err)

  let mut saw_sqlite_for_update_err = false
  @driver.DriverCapability::sqlite().check_for_update() catch {
    @driver.DriverError::TransactionCapability(_) =>
      saw_sqlite_for_update_err = true
    _ => ()
  }
  assert_true(saw_sqlite_for_update_err)

  // 2. Empty ComputationRegistry rejects unregistered ComputationSpec operators with typed RuntimeError::Unsupported
  let empty_registry = @runtime.ComputationRegistry::new()
  let reserved_specs : Array[(String, @core.ComputationSpec)] = [
    (
      "sum",
      @core.ComputationSpec::Summation({
        record_name: "Item",
        property_name: None,
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
    (
      "wsum",
      @core.ComputationSpec::WeightedSummation({
        record_name: "Item",
        property_name: None,
        weight_field: "weight",
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
    (
      "avg",
      @core.ComputationSpec::Average({
        record_name: "Item",
        property_name: None,
        value_field: "amount",
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
    (
      "every",
      @core.ComputationSpec::Every({
        record_name: "Item",
        property_name: None,
        match_exp: None,
        attribute_query: [],
        callback_name: None,
        not_empty: false,
      }),
    ),
    (
      "any",
      @core.ComputationSpec::Any({
        record_name: "Item",
        property_name: None,
        match_exp: None,
        attribute_query: [],
        callback_name: None,
      }),
    ),
    (
      "transform",
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Item", attribute_query=[
          "id",
        ]),
        callback_name: "tx_cb",
        async_config: None,
      }),
    ),
    (
      "realtime",
      @core.ComputationSpec::RealTime({
        data_deps: [],
        attribute_query: [],
        callback_name: "rt_cb",
        next_recompute_name: None,
      }),
    ),
    (
      "scoped_seq",
      @core.ComputationSpec::ScopedSequence(
        @core.ScopedSequenceSpec::new(name="invoice_seq", scope=[]),
      ),
    ),
    (
      "dict_comp",
      @core.ComputationSpec::RealDictionary({
        dictionary_name: "k",
        data_deps: [],
        callback_name: "dict_cb",
      }),
    ),
    (
      "custom_comp",
      @core.ComputationSpec::Custom({
        name: "my_custom",
        data_deps: [],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        async_config: Some(@core.AsyncConfig::new()),
        config: None,
      }),
    ),
  ]

  for pair in reserved_specs {
    let (label, spec) = pair
    let mut saw_unsupported = false
    try {
      let _ = empty_registry.build_handle_from_binding(
        "reserved_" + label,
        @runtime.ComputationTarget::Global(label),
        @core.ComputationBinding::new(
          target=@core.BindingTarget::Global(label),
          spec~,
        ),
        schema=@core.Schema::new(),
      )
    } catch {
      @runtime.RuntimeError::Unsupported(_) => saw_unsupported = true
      _ => ()
    }
    assert_true(saw_unsupported)
  }

  // 3. Controller::build_source_map rejects schema operator lacking a registered factory with RuntimeError::HandlersMissing
  let sum_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("Order", properties=[@core.Property::int("amount")]),
    ],
    dictionaries=[
      @core.RealDictionary::new(
        "total_amount",
        @core.ScalarType::Int,
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "Order",
            property_name: None,
            value_field: "amount",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
    ],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let registry = @runtime.ComputationRegistry::new()
  let controller = @runtime.Controller::new(sum_schema, driver, registry~)
  let mut saw_missing_factory = false
  try {
    let _ = controller.build_source_map()
  } catch {
    @runtime.RuntimeError::HandlersMissing(
      [{ kind: ComputationFactory, name: "Summation", .. }],
    ) => saw_missing_factory = true
    _ => ()
  }
  assert_true(saw_missing_factory)
  driver.close()
}
