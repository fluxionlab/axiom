///|
/// Native target file-I/O helper for atomic, cross-process race-free comparison report emission.
/// Contains zero `test` blocks so `moon test --outline` is identical across native & js.

///|
fn comparison_backend_name() -> String {
  "native"
}

///|
async fn comparison_exists(path : String) -> Bool {
  @fs.exists(path)
}

///|
async fn comparison_is_file(path : String) -> Bool {
  try {
    if !@fs.exists(path) {
      return false
    }
    @fs.kind(path) is @fs.FileKind::Regular
  } catch {
    _ => false
  }
}

///|
async fn comparison_read_text_opt(path : String) -> String? {
  try {
    if !@fs.exists(path) {
      return None
    }
    if !(@fs.kind(path) is @fs.FileKind::Regular) {
      return None
    }
    Some(@fs.read_text(path))
  } catch {
    _ => None
  }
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

///|
async fn comparison_try_mkdir_exclusive(
  dir : String,
  lock_dir : String,
) -> Bool {
  @fs.mkdir(dir, recursive=true, allow_existing=true)
  try {
    @fs.mkdir(lock_dir, recursive=false, allow_existing=false)
    true
  } catch {
    _ => false
  }
}

///|
async fn comparison_remove_file_if_exists(path : String) -> Unit {
  @fs.remove(path, recursive=false, allow_missing=true) catch {
    _ => ()
  }
}

///|
async fn comparison_remove_dir_recursive(path : String) -> Unit nocancel {
  @fs.remove(path, recursive=true, allow_missing=true) catch {
    _ => ()
  }
}

///|
async fn comparison_rename_if_exists(
  from_path : String,
  to_path : String,
) -> Bool {
  try {
    @fs.rename(from_path, to_path, replace=true)
    true
  } catch {
    _ => false
  }
}

///|
async fn comparison_mtime_ms_opt(path : String) -> Int64? {
  try {
    let ts = @fs.mtime(path)
    Some(ts.msec())
  } catch {
    _ => None
  }
}

///|
async fn comparison_list_dir_sorted(dir : String) -> Array[String] {
  try {
    if !@fs.exists(dir) {
      return []
    }
    @fs.readdir(dir, include_hidden=true, include_special=false, sort=true)
  } catch {
    _ => []
  }
}
