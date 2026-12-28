///|
/// JS (Node 26) target file-I/O helper for atomic, race-free comparison report emission.
/// Contains zero `test` blocks so `moon test --outline` is identical across native & js.

///|
fn comparison_backend_name() -> String {
  "js"
}

///|
extern "js" fn js_cmp_read_text_or_empty(path : String) -> String =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     if (!fs.existsSync(p)) return "";
  #|     return fs.readFileSync(p, "utf8");
  #|   } catch (_) {
  #|     return "";
  #|   }
  #| }

///|
extern "js" fn js_cmp_write_text_atomic(
  dir : String,
  final_path : String,
  tmp_path : String,
  content : String,
) -> Unit =
  #| (dir, finalPath, tmpPath, content) => {
  #|   const fs = require("node:fs");
  #|   fs.mkdirSync(dir, { recursive: true });
  #|   fs.writeFileSync(tmpPath, content, "utf8");
  #|   fs.renameSync(tmpPath, finalPath);
  #| }

///|
#warnings("-unused_async")
async fn comparison_read_text_opt(path : String) -> String? {
  let text = js_cmp_read_text_or_empty(path)
  if text == "" {
    None
  } else {
    Some(text)
  }
}

///|
#warnings("-unused_async")
async fn comparison_write_text_atomic(
  dir : String,
  final_path : String,
  tmp_path : String,
  content : String,
) -> Unit {
  js_cmp_write_text_atomic(dir, final_path, tmp_path, content)
}
