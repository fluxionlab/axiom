///|
/// JS (Node 26) target file-I/O helper for atomic, cross-process race-free comparison report emission.
/// Contains zero `test` blocks so `moon test --outline` is identical across native & js.

///|
fn comparison_backend_name() -> String {
  "js"
}

///|
extern "js" fn js_cmp_exists(path : String) -> Bool =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     return fs.existsSync(p);
  #|   } catch (_) {
  #|     return false;
  #|   }
  #| }

///|
extern "js" fn js_cmp_is_file(path : String) -> Bool =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     return fs.statSync(p).isFile();
  #|   } catch (_) {
  #|     return false;
  #|   }
  #| }

///|
extern "js" fn js_cmp_read_text_tagged(path : String) -> String =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     if (!fs.statSync(p).isFile()) return "";
  #|     return "1:" + fs.readFileSync(p, "utf8");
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
extern "js" fn js_cmp_try_mkdir_exclusive(
  dir : String,
  lock_dir : String,
) -> Bool =
  #| (dir, lockDir) => {
  #|   const fs = require("node:fs");
  #|   fs.mkdirSync(dir, { recursive: true });
  #|   try {
  #|     fs.mkdirSync(lockDir);
  #|     return true;
  #|   } catch (e) {
  #|     if (e && e.code === "EEXIST") return false;
  #|     throw e;
  #|   }
  #| }

///|
extern "js" fn js_cmp_remove_file_if_exists(path : String) -> Unit =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     fs.rmSync(p, { force: true });
  #|   } catch (_) {}
  #| }

///|
extern "js" fn js_cmp_remove_dir_recursive(path : String) -> Unit =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     fs.rmSync(p, { recursive: true, force: true });
  #|   } catch (_) {}
  #| }

///|
extern "js" fn js_cmp_rename_if_exists(
  from_path : String,
  to_path : String,
) -> Bool =
  #| (fromPath, toPath) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     fs.renameSync(fromPath, toPath);
  #|     return true;
  #|   } catch (_) {
  #|     return false;
  #|   }
  #| }

///|
extern "js" fn js_cmp_mtime_ms_or_neg(path : String) -> Double =
  #| (p) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     return Math.trunc(fs.statSync(p).mtimeMs);
  #|   } catch (_) {
  #|     return -1;
  #|   }
  #| }

///|
extern "js" fn js_cmp_list_dir_joined(dir : String) -> String =
  #| (d) => {
  #|   const fs = require("node:fs");
  #|   try {
  #|     if (!fs.existsSync(d)) return "";
  #|     const entries = fs.readdirSync(d);
  #|     entries.sort();
  #|     return entries.join("\n");
  #|   } catch (_) {
  #|     return "";
  #|   }
  #| }

///|
#warnings("-unused_async")
async fn comparison_exists(path : String) -> Bool {
  js_cmp_exists(path)
}

///|
#warnings("-unused_async")
async fn comparison_is_file(path : String) -> Bool {
  js_cmp_is_file(path)
}

///|
#warnings("-unused_async")
async fn comparison_read_text_opt(path : String) -> String? {
  let tagged = js_cmp_read_text_tagged(path)
  if tagged.length() < 2 {
    None
  } else {
    Some(tagged.unsafe_substring(start=2, end=tagged.length()))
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

///|
#warnings("-unused_async")
async fn comparison_try_mkdir_exclusive(
  dir : String,
  lock_dir : String,
) -> Bool {
  js_cmp_try_mkdir_exclusive(dir, lock_dir)
}

///|
#warnings("-unused_async")
async fn comparison_remove_file_if_exists(path : String) -> Unit {
  js_cmp_remove_file_if_exists(path)
}

///|
#warnings("-unused_async")
async fn comparison_remove_dir_recursive(path : String) -> Unit nocancel {
  js_cmp_remove_dir_recursive(path)
}

///|
#warnings("-unused_async")
async fn comparison_rename_if_exists(
  from_path : String,
  to_path : String,
) -> Bool {
  js_cmp_rename_if_exists(from_path, to_path)
}

///|
#warnings("-unused_async")
async fn comparison_mtime_ms_opt(path : String) -> Int64? {
  let ms = js_cmp_mtime_ms_or_neg(path)
  if ms < 0.0 {
    None
  } else {
    Some(ms.to_int64())
  }
}

///|
#warnings("-unused_async")
async fn comparison_list_dir_sorted(dir : String) -> Array[String] {
  let joined = js_cmp_list_dir_joined(dir)
  if joined == "" {
    return []
  }
  let out : Array[String] = []
  for part in joined.split("\n") {
    let s = part.to_owned()
    if s != "" {
      out.push(s)
    }
  }
  out
}
