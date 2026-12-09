#include <dlfcn.h>
#include <errno.h>
#include <libpq-fe.h>
#include <limits.h>
#include <moonbit.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <unistd.h>

typedef struct {
  PGconn *(*connect_start)(const char *);
  PostgresPollingStatusType (*connect_poll)(PGconn *);
  ConnStatusType (*status)(const PGconn *);
  void (*finish)(PGconn *);
  char *(*error_message)(const PGconn *);
  int (*socket_fd)(const PGconn *);
  int (*setnonblocking)(PGconn *, int);
  int (*send_query_params)(PGconn *, const char *, int, const Oid *,
                           const char *const *, const int *, const int *, int);
  int (*flush)(PGconn *);
  int (*consume_input)(PGconn *);
  int (*is_busy)(PGconn *);
  PGresult *(*get_result)(PGconn *);
  void (*clear)(PGresult *);
  ExecStatusType (*result_status)(const PGresult *);
  char *(*result_error_field)(const PGresult *, int);
  char *(*result_error_message)(const PGresult *);
  int (*ntuples)(const PGresult *);
  int (*nfields)(const PGresult *);
  char *(*fname)(const PGresult *, int);
  Oid (*ftype)(const PGresult *, int);
  int (*getisnull)(const PGresult *, int, int);
  char *(*getvalue)(const PGresult *, int, int);
  int (*getlength)(const PGresult *, int, int);
  char *(*cmd_tuples)(PGresult *);
  PGTransactionStatusType (*transaction_status)(const PGconn *);
  unsigned char *(*unescape_bytea)(const unsigned char *, size_t *);
  void (*freemem)(void *);
  PQnoticeReceiver (*set_notice_receiver)(PGconn *, PQnoticeReceiver, void *);
  int loaded;
} axiom_pq_api_t;

static axiom_pq_api_t g_pq_api;
static pthread_once_t g_pq_once = PTHREAD_ONCE_INIT;
static int64_t g_tx_id_counter = 0;
static int64_t g_pg_db_seq_counter = 0;

static void axiom_pg_silent_notice(void *arg, const PGresult *res) {
  (void)arg;
  (void)res;
}

static void axiom_load_pq_api_once(void) {
  static const char *candidates[] = {
      "/opt/homebrew/opt/libpq/lib/libpq.5.dylib",
      "/opt/homebrew/opt/libpq/lib/libpq.dylib",
      "/usr/local/opt/libpq/lib/libpq.5.dylib",
      "libpq.5.dylib",
      "libpq.dylib",
      "libpq.so.5",
      "libpq.so",
      NULL,
  };
  void *lib = NULL;
  for (int i = 0; candidates[i] != NULL; i++) {
    lib = dlopen(candidates[i], RTLD_LAZY | RTLD_LOCAL);
    if (lib) break;
  }
  if (!lib) {
    g_pq_api.loaded = 0;
    return;
  }

#define LOAD_PQ_SYM(field, sym)                                                \
  do {                                                                         \
    *(void **)(&g_pq_api.field) = dlsym(lib, sym);                             \
    if (!g_pq_api.field) {                                                     \
      g_pq_api.loaded = 0;                                                     \
      return;                                                                  \
    }                                                                          \
  } while (0)

  LOAD_PQ_SYM(connect_start, "PQconnectStart");
  LOAD_PQ_SYM(connect_poll, "PQconnectPoll");
  LOAD_PQ_SYM(status, "PQstatus");
  LOAD_PQ_SYM(finish, "PQfinish");
  LOAD_PQ_SYM(error_message, "PQerrorMessage");
  LOAD_PQ_SYM(socket_fd, "PQsocket");
  LOAD_PQ_SYM(setnonblocking, "PQsetnonblocking");
  LOAD_PQ_SYM(send_query_params, "PQsendQueryParams");
  LOAD_PQ_SYM(flush, "PQflush");
  LOAD_PQ_SYM(consume_input, "PQconsumeInput");
  LOAD_PQ_SYM(is_busy, "PQisBusy");
  LOAD_PQ_SYM(get_result, "PQgetResult");
  LOAD_PQ_SYM(clear, "PQclear");
  LOAD_PQ_SYM(result_status, "PQresultStatus");
  LOAD_PQ_SYM(result_error_field, "PQresultErrorField");
  LOAD_PQ_SYM(result_error_message, "PQresultErrorMessage");
  LOAD_PQ_SYM(ntuples, "PQntuples");
  LOAD_PQ_SYM(nfields, "PQnfields");
  LOAD_PQ_SYM(fname, "PQfname");
  LOAD_PQ_SYM(ftype, "PQftype");
  LOAD_PQ_SYM(getisnull, "PQgetisnull");
  LOAD_PQ_SYM(getvalue, "PQgetvalue");
  LOAD_PQ_SYM(getlength, "PQgetlength");
  LOAD_PQ_SYM(cmd_tuples, "PQcmdTuples");
  LOAD_PQ_SYM(transaction_status, "PQtransactionStatus");
  LOAD_PQ_SYM(unescape_bytea, "PQunescapeBytea");
  LOAD_PQ_SYM(freemem, "PQfreemem");
  LOAD_PQ_SYM(set_notice_receiver, "PQsetNoticeReceiver");
#undef LOAD_PQ_SYM

  g_pq_api.loaded = 1;
}

static int axiom_ensure_pq_api(void) {
  pthread_once(&g_pq_once, axiom_load_pq_api_once);
  return g_pq_api.loaded;
}

static moonbit_bytes_t axiom_pg_make_bytes(const void *src, int32_t len) {
  if (len <= 0 || src == NULL) {
    return moonbit_make_bytes(0, 0);
  }
  moonbit_bytes_t out = moonbit_make_bytes(len, 0);
  memcpy(out, src, (size_t)len);
  return out;
}

static moonbit_bytes_t axiom_pg_make_cstr_bytes_trimmed(const char *s) {
  if (!s) return moonbit_make_bytes(0, 0);
  size_t len = strlen(s);
  while (len > 0 && (s[len - 1] == '\n' || s[len - 1] == '\r')) {
    len--;
  }
  return axiom_pg_make_bytes(s, (int32_t)len);
}

static char *axiom_pg_dup_bytes_cstr(moonbit_bytes_t b) {
  int32_t len = Moonbit_array_length(b);
  char *out = (char *)malloc((size_t)len + 1);
  if (!out) return NULL;
  if (len > 0) {
    memcpy(out, b, (size_t)len);
  }
  out[len] = '\0';
  return out;
}

typedef struct {
  PGconn *conn;
  char *last_err;
  PostgresPollingStatusType connect_wait;
} axiom_pg_conn_t;

typedef struct {
  int32_t count;
  int32_t cap;
  char **values;
} axiom_pg_params_t;

typedef struct {
  PGresult *res;
  char *fallback_err;
} axiom_pg_res_t;

static void axiom_pg_set_conn_err(axiom_pg_conn_t *c, const char *msg) {
  if (!c) return;
  if (c->last_err) {
    free(c->last_err);
    c->last_err = NULL;
  }
  if (msg) {
    size_t len = strlen(msg);
    while (len > 0 && (msg[len - 1] == '\n' || msg[len - 1] == '\r')) {
      len--;
    }
    c->last_err = (char *)malloc(len + 1);
    if (c->last_err) {
      memcpy(c->last_err, msg, len);
      c->last_err[len] = '\0';
    }
  }
}

static void axiom_pg_conn_finalize(void *self) {
  axiom_pg_conn_t *c = (axiom_pg_conn_t *)self;
  if (c->conn && g_pq_api.loaded) {
    g_pq_api.finish(c->conn);
    c->conn = NULL;
  }
  if (c->last_err) {
    free(c->last_err);
    c->last_err = NULL;
  }
}

static void axiom_pg_params_finalize(void *self) {
  axiom_pg_params_t *p = (axiom_pg_params_t *)self;
  if (p->values) {
    for (int32_t i = 0; i < p->count; i++) {
      if (p->values[i]) {
        free(p->values[i]);
      }
    }
    free(p->values);
    p->values = NULL;
  }
  p->count = 0;
  p->cap = 0;
}

static void axiom_pg_res_finalize(void *self) {
  axiom_pg_res_t *r = (axiom_pg_res_t *)self;
  if (r->res && g_pq_api.loaded) {
    g_pq_api.clear(r->res);
    r->res = NULL;
  }
  if (r->fallback_err) {
    free(r->fallback_err);
    r->fallback_err = NULL;
  }
}

MOONBIT_FFI_EXPORT
int64_t axiom_pg_next_tx_id(void) {
  return __atomic_add_fetch(&g_tx_id_counter, 1, __ATOMIC_SEQ_CST);
}

MOONBIT_FFI_EXPORT
int64_t axiom_pg_next_db_seq(void) {
  return __atomic_add_fetch(&g_pg_db_seq_counter, 1, __ATOMIC_SEQ_CST);
}

MOONBIT_FFI_EXPORT
int64_t axiom_pg_getpid(void) {
  return (int64_t)getpid();
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_getenv(moonbit_bytes_t name_utf8) {
  char *c_name = axiom_pg_dup_bytes_cstr(name_utf8);
  if (!c_name) return moonbit_make_bytes(0, 0);
  const char *val = getenv(c_name);
  free(c_name);
  if (!val) return moonbit_make_bytes(0, 0);
  return axiom_pg_make_bytes(val, (int32_t)strlen(val));
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_realpath_cwd(void) {
  char resolved[PATH_MAX];
  if (realpath(".", resolved) != NULL) {
    return axiom_pg_make_bytes(resolved, (int32_t)strlen(resolved));
  }
  if (getcwd(resolved, sizeof(resolved)) != NULL) {
    return axiom_pg_make_bytes(resolved, (int32_t)strlen(resolved));
  }
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
axiom_pg_conn_t *axiom_pg_connect_start(moonbit_bytes_t url_utf8) {
  axiom_pg_conn_t *c = (axiom_pg_conn_t *)moonbit_make_external_object(
      axiom_pg_conn_finalize, sizeof(axiom_pg_conn_t));
  c->conn = NULL;
  c->last_err = NULL;
  c->connect_wait = PGRES_POLLING_WRITING;

  if (!axiom_ensure_pq_api()) {
    axiom_pg_set_conn_err(c, "failed to load libpq via dlopen");
    return c;
  }

  char *c_url = axiom_pg_dup_bytes_cstr(url_utf8);
  if (!c_url) {
    axiom_pg_set_conn_err(c, "out of memory allocating PostgreSQL URL");
    return c;
  }

  PGconn *conn = g_pq_api.connect_start(c_url);
  free(c_url);

  if (!conn) {
    axiom_pg_set_conn_err(c, "PQconnectStart returned NULL");
    return c;
  }
  if (g_pq_api.status(conn) == CONNECTION_BAD) {
    axiom_pg_set_conn_err(c, g_pq_api.error_message(conn));
    g_pq_api.finish(conn);
    return c;
  }
  c->conn = conn;
  return c;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_connect_poll(axiom_pg_conn_t *c) {
  if (!c || !c->conn || !g_pq_api.loaded) {
    return -1;
  }
  for (int spin = 0; spin < 8; spin++) {
    int fd = g_pq_api.socket_fd(c->conn);
    if (fd >= 0 && (c->connect_wait == PGRES_POLLING_READING ||
                    c->connect_wait == PGRES_POLLING_WRITING)) {
      struct pollfd pfd;
      pfd.fd = fd;
      pfd.events =
          (c->connect_wait == PGRES_POLLING_READING) ? POLLIN : POLLOUT;
      pfd.revents = 0;
      int pr = poll(&pfd, 1, 0);
      if (pr < 0) {
        if (errno == EINTR) continue;
        axiom_pg_set_conn_err(c, "poll() failed during PostgreSQL connect");
        g_pq_api.finish(c->conn);
        c->conn = NULL;
        return -1;
      }
      if (pr == 0) {
        return (c->connect_wait == PGRES_POLLING_READING) ? 1 : 2;
      }
    }
    PostgresPollingStatusType st = g_pq_api.connect_poll(c->conn);
    c->connect_wait = st;
    if (st == PGRES_POLLING_OK) {
      if (g_pq_api.setnonblocking(c->conn, 1) != 0) {
        axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
        g_pq_api.finish(c->conn);
        c->conn = NULL;
        return -1;
      }
      g_pq_api.set_notice_receiver(c->conn, axiom_pg_silent_notice, NULL);
      return 0;
    }
    if (st == PGRES_POLLING_READING || st == PGRES_POLLING_WRITING) {
      continue;
    }
    axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
    g_pq_api.finish(c->conn);
    c->conn = NULL;
    return -1;
  }
  return (c->connect_wait == PGRES_POLLING_READING) ? 1 : 2;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_is_ok(axiom_pg_conn_t *c) {
  if (!c || !c->conn || !g_pq_api.loaded) return 0;
  return g_pq_api.status(c->conn) == CONNECTION_OK ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_tx_status(axiom_pg_conn_t *c) {
  if (!c || !c->conn || !g_pq_api.loaded) return 4;
  return (int32_t)g_pq_api.transaction_status(c->conn);
}

MOONBIT_FFI_EXPORT
void axiom_pg_finish(axiom_pg_conn_t *c) {
  if (!c) return;
  if (c->conn && g_pq_api.loaded) {
    g_pq_api.finish(c->conn);
    c->conn = NULL;
  }
}

MOONBIT_FFI_EXPORT
void axiom_pg_finish_sync(axiom_pg_conn_t *c) {
  if (!c) return;
  if (c->conn && g_pq_api.loaded) {
    int fd = g_pq_api.socket_fd(c->conn);
    if (fd >= 0) {
      shutdown(fd, SHUT_WR);
      char buf[64];
      for (int i = 0; i < 20; i++) {
        struct pollfd pfd;
        pfd.fd = fd;
        pfd.events = POLLIN;
        pfd.revents = 0;
        int pr = poll(&pfd, 1, 25);
        if (pr <= 0) {
          if (pr < 0 && errno == EINTR) continue;
          break;
        }
        ssize_t n = recv(fd, buf, sizeof(buf), 0);
        if (n <= 0) {
          if (n < 0 &&
              (errno == EINTR || errno == EAGAIN || errno == EWOULDBLOCK)) {
            continue;
          }
          break;
        }
      }
    }
    g_pq_api.finish(c->conn);
    c->conn = NULL;
  }
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_conn_err_msg(axiom_pg_conn_t *c) {
  if (!c) return moonbit_make_bytes(0, 0);
  if (c->last_err && c->last_err[0] != '\0') {
    return axiom_pg_make_cstr_bytes_trimmed(c->last_err);
  }
  if (c->conn && g_pq_api.loaded) {
    return axiom_pg_make_cstr_bytes_trimmed(g_pq_api.error_message(c->conn));
  }
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
axiom_pg_params_t *axiom_pg_params_new(int32_t cap) {
  axiom_pg_params_t *p = (axiom_pg_params_t *)moonbit_make_external_object(
      axiom_pg_params_finalize, sizeof(axiom_pg_params_t));
  p->count = 0;
  p->cap = cap > 0 ? cap : 0;
  p->values = NULL;
  if (p->cap > 0) {
    p->values = (char **)calloc((size_t)p->cap, sizeof(char *));
  }
  return p;
}

static void axiom_pg_params_ensure_cap(axiom_pg_params_t *p) {
  if (p->count < p->cap) return;
  int32_t next_cap = p->cap > 0 ? p->cap * 2 : 4;
  char **next_vals = (char **)realloc(p->values, (size_t)next_cap * sizeof(char *));
  if (!next_vals) return;
  p->values = next_vals;
  p->cap = next_cap;
}

MOONBIT_FFI_EXPORT
void axiom_pg_params_push_null(axiom_pg_params_t *p) {
  if (!p) return;
  axiom_pg_params_ensure_cap(p);
  if (p->count < p->cap) {
    p->values[p->count++] = NULL;
  }
}

MOONBIT_FFI_EXPORT
void axiom_pg_params_push_text(axiom_pg_params_t *p, moonbit_bytes_t utf8) {
  if (!p) return;
  axiom_pg_params_ensure_cap(p);
  if (p->count < p->cap) {
    p->values[p->count++] = axiom_pg_dup_bytes_cstr(utf8);
  }
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_send_query(axiom_pg_conn_t *c, moonbit_bytes_t sql_utf8,
                            axiom_pg_params_t *p) {
  if (!c || !c->conn || !g_pq_api.loaded) {
    axiom_pg_set_conn_err(c, "PostgreSQL connection is closed");
    return 0;
  }
  axiom_pg_set_conn_err(c, NULL);
  char *c_sql = axiom_pg_dup_bytes_cstr(sql_utf8);
  if (!c_sql) {
    axiom_pg_set_conn_err(c, "out of memory allocating SQL string");
    return 0;
  }
  int nparams = p ? (int)p->count : 0;
  const char *const *vals =
      (p && p->count > 0) ? (const char *const *)p->values : NULL;
  int ok = g_pq_api.send_query_params(c->conn, c_sql, nparams, NULL, vals, NULL,
                                      NULL, 0);
  free(c_sql);
  if (!ok) {
    axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
    return 0;
  }
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_poll_flush(axiom_pg_conn_t *c) {
  if (!c || !c->conn || !g_pq_api.loaded) return -1;
  for (int spin = 0; spin < 4; spin++) {
    int f = g_pq_api.flush(c->conn);
    if (f == 0) return 0;
    if (f < 0) {
      axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
      return -1;
    }
    int fd = g_pq_api.socket_fd(c->conn);
    if (fd < 0) {
      axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
      return -1;
    }
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLIN | POLLOUT;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, 0);
    if (pr < 0) {
      if (errno == EINTR) continue;
      axiom_pg_set_conn_err(c, "poll() failed flushing PostgreSQL socket");
      return -1;
    }
    if (pr == 0) return 1;
    if (pfd.revents & POLLIN) {
      if (g_pq_api.consume_input(c->conn) == 0) {
        axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
        return -1;
      }
    }
  }
  return 1;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_poll_read(axiom_pg_conn_t *c) {
  if (!c || !c->conn || !g_pq_api.loaded) return -1;
  for (int spin = 0; spin < 4; spin++) {
    if (g_pq_api.consume_input(c->conn) == 0) {
      axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
      return -1;
    }
    if (g_pq_api.is_busy(c->conn) == 0) {
      return 0;
    }
    int fd = g_pq_api.socket_fd(c->conn);
    if (fd < 0) {
      axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
      return -1;
    }
    int pr = 0;
    if (spin == 0 && fd < FD_SETSIZE) {
      fd_set rfds;
      FD_ZERO(&rfds);
      FD_SET(fd, &rfds);
      struct timeval tv;
      tv.tv_sec = 0;
      tv.tv_usec = 400;
      pr = select(fd + 1, &rfds, NULL, NULL, &tv);
    } else {
      struct pollfd pfd;
      pfd.fd = fd;
      pfd.events = POLLIN;
      pfd.revents = 0;
      pr = poll(&pfd, 1, 0);
    }
    if (pr < 0) {
      if (errno == EINTR) continue;
      axiom_pg_set_conn_err(c, "poll() failed reading PostgreSQL socket");
      return -1;
    }
    if (pr == 0) {
      return 1;
    }
  }
  return 1;
}

MOONBIT_FFI_EXPORT
axiom_pg_res_t *axiom_pg_consume_result(axiom_pg_conn_t *c) {
  axiom_pg_res_t *out = (axiom_pg_res_t *)moonbit_make_external_object(
      axiom_pg_res_finalize, sizeof(axiom_pg_res_t));
  out->res = NULL;
  out->fallback_err = NULL;

  if (!c || !c->conn || !g_pq_api.loaded) {
    const char *msg = "PostgreSQL connection is closed";
    out->fallback_err = strdup(msg);
    return out;
  }

  PGresult *kept = NULL;
  PGresult *cur = NULL;
  while ((cur = g_pq_api.get_result(c->conn)) != NULL) {
    ExecStatusType st = g_pq_api.result_status(cur);
    if (!kept) {
      kept = cur;
    } else {
      ExecStatusType kept_st = g_pq_api.result_status(kept);
      if ((kept_st == PGRES_TUPLES_OK || kept_st == PGRES_COMMAND_OK) &&
          (st != PGRES_TUPLES_OK && st != PGRES_COMMAND_OK)) {
        g_pq_api.clear(kept);
        kept = cur;
      } else {
        g_pq_api.clear(cur);
      }
    }
  }

  out->res = kept;
  if (!kept) {
    const char *em = g_pq_api.error_message(c->conn);
    out->fallback_err = strdup(em && em[0] ? em : "no result returned from PostgreSQL");
  }
  return out;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_status(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return -1;
  ExecStatusType st = g_pq_api.result_status(r->res);
  if (st == PGRES_TUPLES_OK || st == PGRES_COMMAND_OK) return 1;
  return 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_sqlstate(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const char *s = g_pq_api.result_error_field(r->res, PG_DIAG_SQLSTATE);
  return axiom_pg_make_cstr_bytes_trimmed(s);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_constraint(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const char *s = g_pq_api.result_error_field(r->res, PG_DIAG_CONSTRAINT_NAME);
  return axiom_pg_make_cstr_bytes_trimmed(s);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_column(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const char *s = g_pq_api.result_error_field(r->res, PG_DIAG_COLUMN_NAME);
  return axiom_pg_make_cstr_bytes_trimmed(s);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_err_msg(axiom_pg_res_t *r) {
  if (!r) return moonbit_make_bytes(0, 0);
  if (r->res && g_pq_api.loaded) {
    const char *primary =
        g_pq_api.result_error_field(r->res, PG_DIAG_MESSAGE_PRIMARY);
    if (primary && primary[0] != '\0') {
      return axiom_pg_make_cstr_bytes_trimmed(primary);
    }
    return axiom_pg_make_cstr_bytes_trimmed(g_pq_api.result_error_message(r->res));
  }
  if (r->fallback_err) {
    return axiom_pg_make_cstr_bytes_trimmed(r->fallback_err);
  }
  return moonbit_make_bytes(0, 0);
}

MOONBIT_FFI_EXPORT
int64_t axiom_pg_res_cmd_tuples(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  const char *s = g_pq_api.cmd_tuples(r->res);
  if (!s || s[0] == '\0') return 0;
  return (int64_t)strtoll(s, NULL, 10);
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_nrows(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  return (int32_t)g_pq_api.ntuples(r->res);
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_ncols(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  return (int32_t)g_pq_api.nfields(r->res);
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_col_name(axiom_pg_res_t *r, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const char *name = g_pq_api.fname(r->res, col);
  if (!name) return moonbit_make_bytes(0, 0);
  return axiom_pg_make_bytes(name, (int32_t)strlen(name));
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_col_oid(axiom_pg_res_t *r, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  return (int32_t)g_pq_api.ftype(r->res, col);
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_is_null(axiom_pg_res_t *r, int32_t row, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return 1;
  return g_pq_api.getisnull(r->res, row, col) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_val_text(axiom_pg_res_t *r, int32_t row,
                                      int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const char *val = g_pq_api.getvalue(r->res, row, col);
  int32_t len = (int32_t)g_pq_api.getlength(r->res, row, col);
  return axiom_pg_make_bytes(val, len);
}

MOONBIT_FFI_EXPORT
int64_t axiom_pg_res_val_int64(axiom_pg_res_t *r, int32_t row, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  const char *val = g_pq_api.getvalue(r->res, row, col);
  if (!val) return 0;
  return (int64_t)strtoll(val, NULL, 10);
}

MOONBIT_FFI_EXPORT
double axiom_pg_res_val_double(axiom_pg_res_t *r, int32_t row, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return 0.0;
  const char *val = g_pq_api.getvalue(r->res, row, col);
  if (!val) return 0.0;
  return strtod(val, NULL);
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_res_val_bool(axiom_pg_res_t *r, int32_t row, int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return 0;
  const char *val = g_pq_api.getvalue(r->res, row, col);
  if (!val) return 0;
  return (val[0] == 't' || val[0] == 'T' || val[0] == '1') ? 1 : 0;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t axiom_pg_res_val_bytea(axiom_pg_res_t *r, int32_t row,
                                       int32_t col) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  const unsigned char *val =
      (const unsigned char *)g_pq_api.getvalue(r->res, row, col);
  if (!val) return moonbit_make_bytes(0, 0);
  size_t out_len = 0;
  unsigned char *decoded = g_pq_api.unescape_bytea(val, &out_len);
  if (!decoded) return moonbit_make_bytes(0, 0);
  moonbit_bytes_t out = axiom_pg_make_bytes(decoded, (int32_t)out_len);
  g_pq_api.freemem(decoded);
  return out;
}

MOONBIT_FFI_EXPORT
void axiom_pg_res_clear(axiom_pg_res_t *r) {
  if (!r) return;
  if (r->res && g_pq_api.loaded) {
    g_pq_api.clear(r->res);
    r->res = NULL;
  }
}
