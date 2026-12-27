///|
/// An application is opened where it is said of all its rules which is first. Whoever may open it otherwise, for a test
/// of the framework, has something that no application can come by.
pub async fn opens(
  modules : Array[@m.Module],
  store : @app.Store,
  at : @m.Time,
) -> Unit {
  ignore(@trial.Trial::open(modules, store~, starts_at=at))
  let any = @kernel.Cap::for_what_is_unsaid() //! 4037
  ignore(@trial.Trial::open_as(modules, any, store~, starts_at=at))
  let made : @trial.Trial = @trial.Trial::open_as(
    modules,
    ForWhatIsUnsaid, //! 4037
    store~,
    starts_at=at,
  )
}
