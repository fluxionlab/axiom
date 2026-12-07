#include <dlfcn.h>
#include <moonbit.h>
#include <pthread.h>
#include <sqlite3.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/time.h>

typedef struct {
  int (*open_v2)(const char *, sqlite3 **, int, const char *);
  int (*close_v2)(sqlite3 *);
  int (*extended_result_codes)(sqlite3 *, int);
  int (*busy_timeout)(sqlite3 *, int);
  int (*exec)(sqlite3 *, const char *, int (*)(void *, int, char **, char **),
              void *, char **);
  int (*extended_errcode)(sqlite3 *);
  const char *(*errmsg)(sqlite3 *);
  const char *(*errstr)(int);
  int (*prepare_v2)(sqlite3 *, const char *, int, sqlite3_stmt **,
                    const char **);
  int (*finalize)(sqlite3_stmt *);
  int (*bind_null)(sqlite3_stmt *, int);
  int (*bind_int64)(sqlite3_stmt *, int, sqlite3_int64);
  int (*bind_double)(sqlite3_stmt *, int, double);
  int (*bind_text)(sqlite3_stmt *, int, const char *, int, void (*)(void *));
  int (*bind_blob)(sqlite3_stmt *, int, const void *, int, void (*)(void *));
  int (*step)(sqlite3_stmt *);
  int (*column_count)(sqlite3_stmt *);
  const char *(*column_name)(sqlite3_stmt *, int);
  int (*column_type)(sqlite3_stmt *, int);
  sqlite3_int64 (*column_int64)(sqlite3_stmt *, int);
  double (*column_double)(sqlite3_stmt *, int);
  const unsigned char *(*column_text)(sqlite3_stmt *, int);
  const void *(*column_blob)(sqlite3_stmt *, int);
  int (*column_bytes)(sqlite3_stmt *, int);
  int (*changes)(sqlite3 *);
  sqlite3_int64 (*last_insert_rowid)(sqlite3 *);
  int loaded;
} axiom_sqlite_api_t;

static axiom_sqlite_api_t g_sqlite_api;
static pthread_once_t g_sqlite_once = PTHREAD_ONCE_INIT;

static void axiom_load_sqlite_api_once(void) {
  static const char *candidates[] = {
      "/usr/lib/libsqlite3.dylib",
      "libsqlite3.dylib",
      "libsqlite3.so.0",
      "libsqlite3.so",
      NULL,
  };
  void *lib = NULL;
  for (int i = 0; candidates[i] != NULL; i++) {
    lib = dlopen(candidates[i], RTLD_LAZY | RTLD_LOCAL);
    if (lib) break;
  }
  if (!lib) {
    g_sqlite_api.loaded = 0;
    return;
  }
#define LOAD_SYM(field, sym)                                                   \
  do {                                                                         \
    *(void **)(&g_sqlite_api.field) = dlsym(lib, sym);                         \
    if (!g_sqlite_api.field) {                                                 \
      g_sqlite_api.loaded = 0;                                                 \
      return;                                                                  \
    }                                                                          \
  } while (0)

  LOAD_SYM(open_v2, "sqlite3_open_v2");
  LOAD_SYM(close_v2, "sqlite3_close_v2");
  LOAD_SYM(extended_result_codes, "sqlite3_extended_result_codes");
  LOAD_SYM(busy_timeout, "sqlite3_busy_timeout");
  LOAD_SYM(exec, "sqlite3_exec");
  LOAD_SYM(extended_errcode, "sqlite3_extended_errcode");
  LOAD_SYM(errmsg, "sqlite3_errmsg");
  LOAD_SYM(errstr, "sqlite3_errstr");
  LOAD_SYM(prepare_v2, "sqlite3_prepare_v2");
  LOAD_SYM(finalize, "sqlite3_finalize");
  LOAD_SYM(bind_null, "sqlite3_bind_null");
  LOAD_SYM(bind_int64, "sqlite3_bind_int64");
  LOAD_SYM(bind_double, "sqlite3_bind_double");
  LOAD_SYM(bind_text, "sqlite3_bind_text");
  LOAD_SYM(bind_blob, "sqlite3_bind_blob");
  LOAD_SYM(step, "sqlite3_step");
  LOAD_SYM(column_count, "sqlite3_column_count");
  LOAD_SYM(column_name, "sqlite3_column_name");
  LOAD_SYM(column_type, "sqlite3_column_type");
  LOAD_SYM(column_int64, "sqlite3_column_int64");
  LOAD_SYM(column_double, "sqlite3_column_double");
  LOAD_SYM(column_text, "sqlite3_column_text");
  LOAD_SYM(column_blob, "sqlite3_column_blob");
  LOAD_SYM(column_bytes, "sqlite3_column_bytes");
  LOAD_SYM(changes, "sqlite3_changes");
  LOAD_SYM(last_insert_rowid, "sqlite3_last_insert_rowid");
#undef LOAD_SYM
  g_sqlite_api.loaded = 1;
}

static int axiom_ensure_sqlite_api(void) {
  pthread_once(&g_sqlite_once, axiom_load_sqlite_api_once);
  return g_sqlite_api.loaded;
}

typedef struct {
  sqlite3 *db;
  int32_t closed;
  int32_t last_ext_err_code;
  char *last_err_msg;
} axiom_sqlite_db_t;

typedef struct {
  sqlite3_stmt *stmt;
} axiom_sqlite_stmt_t;

static void axiom_set_err(axiom_sqlite_db_t *h, int32_t code, const char *msg) {
  if (!h) return;
  h->last_ext_err_code = code;
  if (h->last_err_msg) {
    free(h->last_err_msg);
    h->last_err_msg = NULL;
  }
  if (msg) {
    size_t len = strlen(msg);
    h->last_err_msg = (char *)malloc(len + 1);
    if (h->last_err_msg) {
      memcpy(h->last_err_msg, msg, len + 1);
    }
  }
}

static void axiom_clear_err(axiom_sqlite_db_t *h) {
  if (!h) return;
  h->last_ext_err_code = 0;
  if (h->last_err_msg) {
    free(h->last_err_msg);
    h->last_err_msg = NULL;
  }
}

static void axiom_sqlite_db_finalize(void *self) {
  axiom_sqlite_db_t *h = (axiom_sqlite_db_t *)self;
  if (h->db && g_sqlite_api.loaded) {
    g_sqlite_api.close_v2(h->db);
    h->db = NULL;
  }
  h->closed = 1;
  if (h->last_err_msg) {
    free(h->last_err_msg);
    h->last_err_msg = NULL;
  }
}

static void axiom_sqlite_stmt_finalize_gc(void *self) {
  axiom_sqlite_stmt_t *s = (axiom_sqlite_stmt_t *)self;
  if (s->stmt && g_sqlite_api.loaded) {
    g_sqlite_api.finalize(s->stmt);
    s->stmt = NULL;
  }
}

static moonbit_bytes_t axiom_make_bytes_from_buf(const void *src, int32_t len) {
  if (len <= 0 || src == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t out = moonbit_make_bytes(len, 0);
  memcpy(out, src, (size_t)len);
  return out;
}

MOONBIT_FFI_EXPORT
axiom_sqlite_db_t *axiom_sqlite_open(moonbit_bytes_t path_utf8) {
  axiom_sqlite_db_t *h = (axiom_sqlite_db_t *)moonbit_make_external_object(
      axiom_sqlite_db_finalize, sizeof(axiom_sqlite_db_t));
  h->db = NULL;
  h->closed = 0;
  h->last_ext_err_code = 0;
  h->last_err_msg = NULL;

  if (!axiom_ensure_sqlite_api()) {
    axiom_set_err(h, SQLITE_ERROR, "failed to load system libsqlite3 via dlopen");
    h->closed = 1;
    return h;
  }

  int32_t len = Moonbit_array_length(path_utf8);
  char *c_path = (char *)malloc((size_t)len + 1);
  if (!c_path) {
    axiom_set_err(h, SQLITE_NOMEM, "out of memory allocating sqlite path");
    h->closed = 1;
    return h;
  }
  if (len > 0) {
    memcpy(c_path, path_utf8, (size_t)len);
  }
  c_path[len] = '\0';

  sqlite3 *db = NULL;
  int rc = g_sqlite_api.open_v2(
      c_path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, NULL);
  free(c_path);

  if (rc != SQLITE_OK) {
    const char *msg = db ? g_sqlite_api.errmsg(db) : g_sqlite_api.errstr(rc);
    int ext = db ? g_sqlite_api.extended_errcode(db) : rc;
    axiom_set_err(h, ext, msg);
    if (db) {
      g_sqlite_api.close_v2(db);
    }
    h->closed = 1;
    return h;
  }

  g_sqlite_api.extended_result_codes(db, 1);
  g_sqlite_api.busy_timeout(db, 5000);
  g_sqlite_api.exec(db, "PRAGMA foreign_keys = ON;", NULL, NULL, NULL);
  g_sqlite_api.exec(db, "PRAGMA case_sensitive_like = ON;", NULL, NULL, NULL);
  h->db = db;
  return h;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_is_open(axiom_sqlite_db_t *h) {
  return (h && h->db != NULL && !h->closed) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void axiom_sqlite_close(axiom_sqlite_db_t *h) {
  if (!h) return;
  if (h->db && g_sqlite_api.loaded) {
    g_sqlite_api.close_v2(h->db);
    h->db = NULL;
  }
  h->closed = 1;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_last_err_code(axiom_sqlite_db_t *h) {
  return h ? h->last_ext_err_code : 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_sqlite_last_err_msg(axiom_sqlite_db_t *h) {
  if (!h || !h->last_err_msg) {
    return moonbit_make_bytes(0, 0);
  }
  return axiom_make_bytes_from_buf(h->last_err_msg,
                                   (int32_t)strlen(h->last_err_msg));
}

MOONBIT_FFI_EXPORT
axiom_sqlite_stmt_t *axiom_sqlite_prepare(axiom_sqlite_db_t *h,
                                          moonbit_bytes_t sql_utf8) {
  axiom_sqlite_stmt_t *s = (axiom_sqlite_stmt_t *)moonbit_make_external_object(
      axiom_sqlite_stmt_finalize_gc, sizeof(axiom_sqlite_stmt_t));
  s->stmt = NULL;
  if (!h || !h->db || h->closed) {
    axiom_set_err(h, SQLITE_MISUSE, "database connection is closed");
    return s;
  }
  axiom_clear_err(h);

  int32_t len = Moonbit_array_length(sql_utf8);
  const char *sql_ptr = (len > 0) ? (const char *)sql_utf8 : "";
  sqlite3_stmt *stmt = NULL;
  int rc = g_sqlite_api.prepare_v2(h->db, sql_ptr, len, &stmt, NULL);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    if (stmt) g_sqlite_api.finalize(stmt);
    return s;
  }
  s->stmt = stmt;
  return s;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_stmt_is_valid(axiom_sqlite_stmt_t *s) {
  return (s && s->stmt != NULL) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
void axiom_sqlite_stmt_finalize(axiom_sqlite_stmt_t *s) {
  if (s && s->stmt && g_sqlite_api.loaded) {
    g_sqlite_api.finalize(s->stmt);
    s->stmt = NULL;
  }
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_bind_null(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s,
                               int32_t idx) {
  int rc = g_sqlite_api.bind_null(s->stmt, idx);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_bind_int64(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s,
                                int32_t idx, int64_t val) {
  int rc = g_sqlite_api.bind_int64(s->stmt, idx, (sqlite3_int64)val);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_bind_double(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s,
                                 int32_t idx, double val) {
  int rc = g_sqlite_api.bind_double(s->stmt, idx, val);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_bind_text(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s,
                               int32_t idx, moonbit_bytes_t bytes) {
  int32_t len = Moonbit_array_length(bytes);
  const char *ptr = (len > 0) ? (const char *)bytes : "";
  int rc = g_sqlite_api.bind_text(s->stmt, idx, ptr, len, SQLITE_TRANSIENT);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_bind_blob(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s,
                               int32_t idx, moonbit_bytes_t bytes) {
  int32_t len = Moonbit_array_length(bytes);
  const void *ptr = (len > 0) ? (const void *)bytes : (const void *)"";
  int rc = g_sqlite_api.bind_blob(s->stmt, idx, ptr, len, SQLITE_TRANSIENT);
  if (rc != SQLITE_OK) {
    axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                  g_sqlite_api.errmsg(h->db));
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_step(axiom_sqlite_db_t *h, axiom_sqlite_stmt_t *s) {
  int rc = g_sqlite_api.step(s->stmt);
  if (rc == SQLITE_ROW) return 1;
  if (rc == SQLITE_DONE) return 0;
  axiom_set_err(h, g_sqlite_api.extended_errcode(h->db),
                g_sqlite_api.errmsg(h->db));
  return -1;
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_column_count(axiom_sqlite_stmt_t *s) {
  return (int32_t)g_sqlite_api.column_count(s->stmt);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_sqlite_column_name(axiom_sqlite_stmt_t *s, int32_t col) {
  const char *name = g_sqlite_api.column_name(s->stmt, col);
  if (!name) return moonbit_make_bytes(0, 0);
  return axiom_make_bytes_from_buf(name, (int32_t)strlen(name));
}

MOONBIT_FFI_EXPORT
int32_t axiom_sqlite_column_type(axiom_sqlite_stmt_t *s, int32_t col) {
  return (int32_t)g_sqlite_api.column_type(s->stmt, col);
}

MOONBIT_FFI_EXPORT
int64_t axiom_sqlite_column_int64(axiom_sqlite_stmt_t *s, int32_t col) {
  return (int64_t)g_sqlite_api.column_int64(s->stmt, col);
}

MOONBIT_FFI_EXPORT
double axiom_sqlite_column_double(axiom_sqlite_stmt_t *s, int32_t col) {
  return g_sqlite_api.column_double(s->stmt, col);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_sqlite_column_text(axiom_sqlite_stmt_t *s, int32_t col) {
  const unsigned char *txt = g_sqlite_api.column_text(s->stmt, col);
  int32_t len = (int32_t)g_sqlite_api.column_bytes(s->stmt, col);
  return axiom_make_bytes_from_buf(txt, len);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_sqlite_column_blob(axiom_sqlite_stmt_t *s, int32_t col) {
  const void *blob = g_sqlite_api.column_blob(s->stmt, col);
  int32_t len = (int32_t)g_sqlite_api.column_bytes(s->stmt, col);
  return axiom_make_bytes_from_buf(blob, len);
}

MOONBIT_FFI_EXPORT
int64_t axiom_sqlite_changes(axiom_sqlite_db_t *h) {
  if (!h || !h->db || !g_sqlite_api.loaded) return 0;
  return (int64_t)g_sqlite_api.changes(h->db);
}

MOONBIT_FFI_EXPORT
int64_t axiom_sqlite_last_insert_rowid(axiom_sqlite_db_t *h) {
  if (!h || !h->db || !g_sqlite_api.loaded) return 0;
  return (int64_t)g_sqlite_api.last_insert_rowid(h->db);
}

MOONBIT_FFI_EXPORT
int64_t axiom_current_time_ms(void) {
  struct timeval tv;
  if (gettimeofday(&tv, NULL) != 0) {
    return 0;
  }
  return ((int64_t)tv.tv_sec) * 1000LL + ((int64_t)tv.tv_usec) / 1000LL;
}
