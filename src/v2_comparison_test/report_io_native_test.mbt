///|
/// Native target file-I/O helper for atomic, race-free comparison report emission.
/// Contains zero `test` blocks so `moon test --outline` is identical across native & js.

///|
fn comparison_backend_name() -> String {
  "native"
}

///|
async fn comparison_read_text_opt(path : String) -> String? {
  if !@fs.exists(path) {
    return None
  }
  Some(@fs.read_text(path))
}

///|
async fn comparison_write_text_atomic(
  dir : String,
  final_path : String,
  tmp_path : String,
  content : String,
) -> Unit {
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  @fs.write_text(
    tmp_path,
    content,
    create_mode=@fs.CreateMode::CreateOrTruncate,
  )
  @fs.rename(tmp_path, final_path, replace=true)
}
