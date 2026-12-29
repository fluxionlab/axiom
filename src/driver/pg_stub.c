#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <libpq-fe.h>
#include <limits.h>
#include <moonbit.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/epoll.h>
#else
#include <sys/event.h>
#include <sys/time.h>
#endif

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
  char *(*cmd_status)(PGresult *);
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
  LOAD_PQ_SYM(cmd_status, "PQcmdStatus");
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

#define AXIOM_PG_EV_READ 1
#define AXIOM_PG_EV_WRITE 2
#define AXIOM_REACTOR_CTRL_TOKEN ((uintptr_t)0)

#if UINTPTR_MAX > 0xffffffffULL
static inline uintptr_t axiom_make_token(int idx, uint32_t gen) {
  return (((uintptr_t)gen) << 32) | (uintptr_t)(uint32_t)idx;
}
static inline int axiom_token_idx(uintptr_t tok) {
  return (int)(uint32_t)(tok & 0xffffffffULL);
}
static inline uint32_t axiom_token_gen(uintptr_t tok) {
  return (uint32_t)(tok >> 32);
}
#else
static inline uintptr_t axiom_make_token(int idx, uint32_t gen) {
  return (((uintptr_t)(gen & 0xffffU)) << 16) | (uintptr_t)(idx & 0xffffU);
}
static inline int axiom_token_idx(uintptr_t tok) {
  return (int)(tok & 0xffffU);
}
static inline uint32_t axiom_token_gen(uintptr_t tok) {
  return (uint32_t)((tok >> 16) & 0xffffU);
}
#endif

static inline uint32_t axiom_next_gen(uint32_t gen) {
  gen += 1;
#if UINTPTR_MAX > 0xffffffffULL
  if (gen == 0) gen = 1;
#else
  gen &= 0xffffU;
  if (gen == 0) gen = 1;
#endif
  return gen;
}

static int axiom_set_cloexec_nonblock(int fd, int no_sigpipe) {
  int fd_flags = fcntl(fd, F_GETFD);
  if (fd_flags < 0) return -1;
  if (fcntl(fd, F_SETFD, fd_flags | FD_CLOEXEC) < 0) return -1;
  int fl_flags = fcntl(fd, F_GETFL);
  if (fl_flags < 0) return -1;
  if (fcntl(fd, F_SETFL, fl_flags | O_NONBLOCK) < 0) return -1;
#ifdef F_SETNOSIGPIPE
  if (no_sigpipe) {
    (void)fcntl(fd, F_SETNOSIGPIPE, 1);
  }
#else
  (void)no_sigpipe;
#endif
  return 0;
}

typedef struct {
  int in_use;
  uint32_t gen;
  int sock_fd;
  int notify_write_fd;
  int armed_events;
#ifdef __linux__
  int epoll_registered;
#endif
} axiom_watch_slot_t;

typedef struct {
  pthread_mutex_t lock;
  int kernel_fd;
  int ctrl_read_fd;
  int ctrl_write_fd;
  int started;
  axiom_watch_slot_t *slots;
  int slot_cap;
} axiom_reactor_t;

static axiom_reactor_t g_reactor = {
    PTHREAD_MUTEX_INITIALIZER, -1, -1, -1, 0, NULL, 0};
static pthread_once_t g_reactor_once = PTHREAD_ONCE_INIT;

static void axiom_reactor_drain_ctrl(void) {
  if (g_reactor.ctrl_read_fd < 0) return;
  char buf[64];
  for (;;) {
    ssize_t n = read(g_reactor.ctrl_read_fd, buf, sizeof(buf));
    if (n <= 0) {
      if (n < 0 && errno == EINTR) continue;
      break;
    }
  }
}

static void axiom_reactor_notify_write(int fd) {
  if (fd < 0) return;
  uint8_t byte = 1;
  ssize_t n;
  do {
    n = write(fd, &byte, 1);
  } while (n < 0 && errno == EINTR);
  (void)n;
}

static void axiom_reactor_disarm_slot_locked(axiom_watch_slot_t *s,
                                             int detach_sock) {
#ifdef __linux__
  if (g_reactor.kernel_fd >= 0 && s->sock_fd >= 0 && s->epoll_registered) {
    if (detach_sock || s->armed_events != 0) {
      (void)epoll_ctl(g_reactor.kernel_fd, EPOLL_CTL_DEL, s->sock_fd, NULL);
      s->epoll_registered = 0;
    }
  }
#else
  if (g_reactor.kernel_fd >= 0 && s->sock_fd >= 0 && s->armed_events != 0) {
    if (s->armed_events & AXIOM_PG_EV_READ) {
      struct kevent kev;
      EV_SET(&kev, s->sock_fd, EVFILT_READ, EV_DELETE, 0, 0, NULL);
      while (kevent(g_reactor.kernel_fd, &kev, 1, NULL, 0, NULL) < 0 &&
             errno == EINTR) {
      }
    }
    if (s->armed_events & AXIOM_PG_EV_WRITE) {
      struct kevent kev;
      EV_SET(&kev, s->sock_fd, EVFILT_WRITE, EV_DELETE, 0, 0, NULL);
      while (kevent(g_reactor.kernel_fd, &kev, 1, NULL, 0, NULL) < 0 &&
             errno == EINTR) {
      }
    }
  }
#endif
  s->armed_events = 0;
  if (detach_sock) {
    s->sock_fd = -1;
  }
}

static void *axiom_reactor_thread(void *arg) {
  (void)arg;
  sigset_t sigpipe_set;
  sigemptyset(&sigpipe_set);
  sigaddset(&sigpipe_set, SIGPIPE);
  pthread_sigmask(SIG_BLOCK, &sigpipe_set, NULL);

#ifdef __linux__
  struct epoll_event events[64];
  for (;;) {
    int nev = epoll_wait(g_reactor.kernel_fd, events, 64, -1);
    if (nev < 0) {
      if (errno == EINTR) continue;
      break;
    }
    for (int i = 0; i < nev; i++) {
      uintptr_t tok = (uintptr_t)events[i].data.u64;
      if (tok == AXIOM_REACTOR_CTRL_TOKEN) {
        axiom_reactor_drain_ctrl();
        continue;
      }
      int idx = axiom_token_idx(tok);
      uint32_t gen = axiom_token_gen(tok);

      pthread_mutex_lock(&g_reactor.lock);
      if (idx >= 0 && idx < g_reactor.slot_cap) {
        axiom_watch_slot_t *s = &g_reactor.slots[idx];
        if (s->in_use && s->gen == gen && s->armed_events != 0) {
          s->armed_events = 0;
          if (s->notify_write_fd >= 0) {
            axiom_reactor_notify_write(s->notify_write_fd);
          }
        }
      }
      pthread_mutex_unlock(&g_reactor.lock);
    }
  }
#else
  struct kevent events[64];
  for (;;) {
    int nev = kevent(g_reactor.kernel_fd, NULL, 0, events, 64, NULL);
    if (nev < 0) {
      if (errno == EINTR) continue;
      break;
    }
    for (int i = 0; i < nev; i++) {
      uintptr_t tok = (uintptr_t)events[i].udata;
      if (tok == AXIOM_REACTOR_CTRL_TOKEN) {
        axiom_reactor_drain_ctrl();
        continue;
      }
      int idx = axiom_token_idx(tok);
      uint32_t gen = axiom_token_gen(tok);
      int fired_bit = 0;
      if (events[i].filter == EVFILT_READ) {
        fired_bit = AXIOM_PG_EV_READ;
      } else if (events[i].filter == EVFILT_WRITE) {
        fired_bit = AXIOM_PG_EV_WRITE;
      }

      pthread_mutex_lock(&g_reactor.lock);
      if (idx >= 0 && idx < g_reactor.slot_cap) {
        axiom_watch_slot_t *s = &g_reactor.slots[idx];
        if (s->in_use && s->gen == gen && s->armed_events != 0) {
          s->armed_events &= ~fired_bit;
          if (s->armed_events != 0) {
            axiom_reactor_disarm_slot_locked(s, 0);
          }
          if (s->notify_write_fd >= 0) {
            axiom_reactor_notify_write(s->notify_write_fd);
          }
        }
      }
      pthread_mutex_unlock(&g_reactor.lock);
    }
  }
#endif
  return NULL;
}

static void axiom_reactor_init_once(void) {
  int kfd = -1;
#ifdef __linux__
  kfd = epoll_create1(EPOLL_CLOEXEC);
#else
  kfd = kqueue();
  if (kfd >= 0) {
    int fd_flags = fcntl(kfd, F_GETFD);
    if (fd_flags >= 0) {
      (void)fcntl(kfd, F_SETFD, fd_flags | FD_CLOEXEC);
    }
  }
#endif
  if (kfd < 0) {
    return;
  }

  int ctrl[2] = {-1, -1};
  if (pipe(ctrl) != 0) {
    close(kfd);
    return;
  }
  if (axiom_set_cloexec_nonblock(ctrl[0], 0) != 0 ||
      axiom_set_cloexec_nonblock(ctrl[1], 1) != 0) {
    close(ctrl[0]);
    close(ctrl[1]);
    close(kfd);
    return;
  }

#ifdef __linux__
  struct epoll_event cev;
  memset(&cev, 0, sizeof(cev));
  cev.events = EPOLLIN;
  cev.data.u64 = (uint64_t)AXIOM_REACTOR_CTRL_TOKEN;
  if (epoll_ctl(kfd, EPOLL_CTL_ADD, ctrl[0], &cev) < 0) {
    close(ctrl[0]);
    close(ctrl[1]);
    close(kfd);
    return;
  }
#else
  struct kevent ckev;
  EV_SET(&ckev, ctrl[0], EVFILT_READ, EV_ADD | EV_ENABLE, 0, 0,
         (void *)AXIOM_REACTOR_CTRL_TOKEN);
  if (kevent(kfd, &ckev, 1, NULL, 0, NULL) < 0) {
    close(ctrl[0]);
    close(ctrl[1]);
    close(kfd);
    return;
  }
#endif

  g_reactor.kernel_fd = kfd;
  g_reactor.ctrl_read_fd = ctrl[0];
  g_reactor.ctrl_write_fd = ctrl[1];

  pthread_attr_t attr;
  pthread_attr_init(&attr);
  pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
  pthread_t tid;
  int rc = pthread_create(&tid, &attr, axiom_reactor_thread, NULL);
  pthread_attr_destroy(&attr);
  if (rc != 0) {
    close(ctrl[0]);
    close(ctrl[1]);
    close(kfd);
    g_reactor.kernel_fd = -1;
    g_reactor.ctrl_read_fd = -1;
    g_reactor.ctrl_write_fd = -1;
    return;
  }
  g_reactor.started = 1;
}

static int axiom_reactor_ensure_started(void) {
  pthread_once(&g_reactor_once, axiom_reactor_init_once);
  return g_reactor.started;
}

static int axiom_reactor_alloc_slot(int notify_write_fd, int *out_idx,
                                    uint32_t *out_gen) {
  pthread_mutex_lock(&g_reactor.lock);
  int idx = -1;
  for (int i = 0; i < g_reactor.slot_cap; i++) {
    if (!g_reactor.slots[i].in_use) {
      idx = i;
      break;
    }
  }
  if (idx < 0) {
    int next_cap = g_reactor.slot_cap > 0 ? g_reactor.slot_cap * 2 : 64;
    axiom_watch_slot_t *next_slots = (axiom_watch_slot_t *)realloc(
        g_reactor.slots, (size_t)next_cap * sizeof(axiom_watch_slot_t));
    if (!next_slots) {
      pthread_mutex_unlock(&g_reactor.lock);
      return -1;
    }
    for (int i = g_reactor.slot_cap; i < next_cap; i++) {
      next_slots[i].in_use = 0;
      next_slots[i].gen = 0;
      next_slots[i].sock_fd = -1;
      next_slots[i].notify_write_fd = -1;
      next_slots[i].armed_events = 0;
#ifdef __linux__
      next_slots[i].epoll_registered = 0;
#endif
    }
    idx = g_reactor.slot_cap;
    g_reactor.slots = next_slots;
    g_reactor.slot_cap = next_cap;
  }
  axiom_watch_slot_t *s = &g_reactor.slots[idx];
  s->in_use = 1;
  s->gen = axiom_next_gen(s->gen);
  s->sock_fd = -1;
  s->notify_write_fd = notify_write_fd;
  s->armed_events = 0;
#ifdef __linux__
  s->epoll_registered = 0;
#endif
  *out_idx = idx;
  *out_gen = s->gen;
  pthread_mutex_unlock(&g_reactor.lock);
  return 0;
}

typedef struct {
  PGconn *conn;
  char *last_err;
  PostgresPollingStatusType connect_wait;
  int notify_read_fd;
  int watch_idx;
  uint32_t watch_gen;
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

static void axiom_pg_detach_sock(axiom_pg_conn_t *c) {
  if (!c || c->watch_idx < 0) return;
  pthread_mutex_lock(&g_reactor.lock);
  if (c->watch_idx >= 0 && c->watch_idx < g_reactor.slot_cap) {
    axiom_watch_slot_t *s = &g_reactor.slots[c->watch_idx];
    if (s->in_use && s->gen == c->watch_gen) {
      axiom_reactor_disarm_slot_locked(s, 1);
    }
  }
  pthread_mutex_unlock(&g_reactor.lock);
}

static void axiom_pg_close_conn_internal(axiom_pg_conn_t *c,
                                         int sync_shutdown) {
  if (!c) return;
  if (c->watch_idx >= 0) {
    pthread_mutex_lock(&g_reactor.lock);
    if (c->watch_idx >= 0 && c->watch_idx < g_reactor.slot_cap) {
      axiom_watch_slot_t *s = &g_reactor.slots[c->watch_idx];
      if (s->in_use && s->gen == c->watch_gen) {
        axiom_reactor_disarm_slot_locked(s, 1);
        if (s->notify_write_fd >= 0) {
          close(s->notify_write_fd);
          s->notify_write_fd = -1;
        }
        s->sock_fd = -1;
        s->armed_events = 0;
        s->in_use = 0;
        s->gen = axiom_next_gen(s->gen);
      }
    }
    pthread_mutex_unlock(&g_reactor.lock);
    c->watch_idx = -1;
    c->watch_gen = 0;
  }
  if (c->notify_read_fd >= 0) {
    close(c->notify_read_fd);
    c->notify_read_fd = -1;
  }
  if (c->conn && g_pq_api.loaded) {
    if (sync_shutdown) {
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
    }
    g_pq_api.finish(c->conn);
    c->conn = NULL;
  }
}

static void axiom_pg_conn_finalize(void *self) {
  axiom_pg_conn_t *c = (axiom_pg_conn_t *)self;
  axiom_pg_close_conn_internal(c, 0);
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
  c->notify_read_fd = -1;
  c->watch_idx = -1;
  c->watch_gen = 0;

  if (!axiom_ensure_pq_api()) {
    axiom_pg_set_conn_err(c, "failed to load libpq via dlopen");
    return c;
  }

  if (!axiom_reactor_ensure_started()) {
    axiom_pg_set_conn_err(c, "failed to start PostgreSQL kernel event reactor");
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

  int pfd[2] = {-1, -1};
  if (pipe(pfd) != 0) {
    axiom_pg_set_conn_err(c, "pipe() failed creating PostgreSQL notify pipe");
    g_pq_api.finish(conn);
    return c;
  }
  if (axiom_set_cloexec_nonblock(pfd[0], 0) != 0 ||
      axiom_set_cloexec_nonblock(pfd[1], 1) != 0) {
    close(pfd[0]);
    close(pfd[1]);
    axiom_pg_set_conn_err(c, "fcntl() failed configuring PostgreSQL notify pipe");
    g_pq_api.finish(conn);
    return c;
  }
  int watch_idx = -1;
  uint32_t watch_gen = 0;
  if (axiom_reactor_alloc_slot(pfd[1], &watch_idx, &watch_gen) != 0) {
    close(pfd[0]);
    close(pfd[1]);
    axiom_pg_set_conn_err(c, "out of memory allocating PostgreSQL watch slot");
    g_pq_api.finish(conn);
    return c;
  }

  c->conn = conn;
  c->notify_read_fd = pfd[0];
  c->watch_idx = watch_idx;
  c->watch_gen = watch_gen;
  return c;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_has_conn(axiom_pg_conn_t *c) {
  return (c && c->conn) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_peek_notify_read_fd(axiom_pg_conn_t *c) {
  if (!c) return -1;
  return (int32_t)c->notify_read_fd;
}

MOONBIT_FFI_EXPORT
void axiom_pg_clear_notify_read_fd(axiom_pg_conn_t *c) {
  if (!c) return;
  c->notify_read_fd = -1;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_fd_is_valid(int32_t fd) {
  return fd >= 0 ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_arm_wait(axiom_pg_conn_t *c, int32_t events) {
  if (!c || !c->conn || !g_pq_api.loaded || c->watch_idx < 0) {
    return -1;
  }
  int ev_mask = events & (AXIOM_PG_EV_READ | AXIOM_PG_EV_WRITE);
  if (ev_mask == 0) {
    return -1;
  }
  int fd = g_pq_api.socket_fd(c->conn);
  if (fd < 0) {
    axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
    return -1;
  }

  struct pollfd pfd;
  pfd.fd = fd;
  pfd.events = 0;
  if (ev_mask & AXIOM_PG_EV_READ) pfd.events |= POLLIN;
  if (ev_mask & AXIOM_PG_EV_WRITE) pfd.events |= POLLOUT;
  pfd.revents = 0;
  int pr;
  do {
    pr = poll(&pfd, 1, 0);
  } while (pr < 0 && errno == EINTR);
  if (pr < 0) {
    axiom_pg_set_conn_err(c, "poll() failed probing PostgreSQL socket");
    return -1;
  }
  if (pr > 0) {
    return 0;
  }

  if (!axiom_reactor_ensure_started()) {
    axiom_pg_set_conn_err(c, "PostgreSQL kernel event reactor is unavailable");
    return -1;
  }

  pthread_mutex_lock(&g_reactor.lock);
  if (c->watch_idx < 0 || c->watch_idx >= g_reactor.slot_cap) {
    pthread_mutex_unlock(&g_reactor.lock);
    return -1;
  }
  axiom_watch_slot_t *s = &g_reactor.slots[c->watch_idx];
  if (!s->in_use || s->gen != c->watch_gen || s->notify_write_fd < 0) {
    pthread_mutex_unlock(&g_reactor.lock);
    return -1;
  }
  if (s->sock_fd >= 0 && s->sock_fd != fd) {
    axiom_reactor_disarm_slot_locked(s, 1);
  }
  uintptr_t tok = axiom_make_token(c->watch_idx, s->gen);
#ifdef __linux__
  struct epoll_event eev;
  memset(&eev, 0, sizeof(eev));
  eev.events = EPOLLONESHOT | EPOLLRDHUP | EPOLLERR | EPOLLHUP;
  if (ev_mask & AXIOM_PG_EV_READ) eev.events |= EPOLLIN;
  if (ev_mask & AXIOM_PG_EV_WRITE) eev.events |= EPOLLOUT;
  eev.data.u64 = (uint64_t)tok;
  int er;
  if (s->epoll_registered && s->sock_fd == fd) {
    er = epoll_ctl(g_reactor.kernel_fd, EPOLL_CTL_MOD, fd, &eev);
    if (er < 0 && errno == ENOENT) {
      er = epoll_ctl(g_reactor.kernel_fd, EPOLL_CTL_ADD, fd, &eev);
    }
  } else {
    er = epoll_ctl(g_reactor.kernel_fd, EPOLL_CTL_ADD, fd, &eev);
    if (er < 0 && errno == EEXIST) {
      er = epoll_ctl(g_reactor.kernel_fd, EPOLL_CTL_MOD, fd, &eev);
    }
  }
  if (er < 0) {
    pthread_mutex_unlock(&g_reactor.lock);
    axiom_pg_set_conn_err(c, "epoll_ctl() failed arming PostgreSQL socket");
    return -1;
  }
  s->sock_fd = fd;
  s->epoll_registered = 1;
  s->armed_events = ev_mask;
#else
  if (s->armed_events != 0) {
    axiom_reactor_disarm_slot_locked(s, 0);
  }
  int added_mask = 0;
  if (ev_mask & AXIOM_PG_EV_READ) {
    struct kevent kev;
    EV_SET(&kev, fd, EVFILT_READ, EV_ADD | EV_ENABLE | EV_ONESHOT, 0, 0,
           (void *)tok);
    int kr;
    do {
      kr = kevent(g_reactor.kernel_fd, &kev, 1, NULL, 0, NULL);
    } while (kr < 0 && errno == EINTR);
    if (kr < 0) {
      pthread_mutex_unlock(&g_reactor.lock);
      axiom_pg_set_conn_err(c, "kevent(EVFILT_READ) failed arming PostgreSQL socket");
      return -1;
    }
    added_mask |= AXIOM_PG_EV_READ;
  }
  if (ev_mask & AXIOM_PG_EV_WRITE) {
    struct kevent kev;
    EV_SET(&kev, fd, EVFILT_WRITE, EV_ADD | EV_ENABLE | EV_ONESHOT, 0, 0,
           (void *)tok);
    int kr;
    do {
      kr = kevent(g_reactor.kernel_fd, &kev, 1, NULL, 0, NULL);
    } while (kr < 0 && errno == EINTR);
    if (kr < 0) {
      if (added_mask & AXIOM_PG_EV_READ) {
        struct kevent del_kev;
        EV_SET(&del_kev, fd, EVFILT_READ, EV_DELETE, 0, 0, NULL);
        while (kevent(g_reactor.kernel_fd, &del_kev, 1, NULL, 0, NULL) < 0 &&
               errno == EINTR) {
        }
      }
      pthread_mutex_unlock(&g_reactor.lock);
      axiom_pg_set_conn_err(c, "kevent(EVFILT_WRITE) failed arming PostgreSQL socket");
      return -1;
    }
    added_mask |= AXIOM_PG_EV_WRITE;
  }
  s->sock_fd = fd;
  s->armed_events = added_mask;
#endif
  pthread_mutex_unlock(&g_reactor.lock);
  return 1;
}

MOONBIT_FFI_EXPORT
void axiom_pg_disarm_wait(axiom_pg_conn_t *c) {
  if (!c || c->watch_idx < 0) return;
  pthread_mutex_lock(&g_reactor.lock);
  if (c->watch_idx >= 0 && c->watch_idx < g_reactor.slot_cap) {
    axiom_watch_slot_t *s = &g_reactor.slots[c->watch_idx];
    if (s->in_use && s->gen == c->watch_gen) {
      axiom_reactor_disarm_slot_locked(s, 0);
    }
  }
  pthread_mutex_unlock(&g_reactor.lock);
}

MOONBIT_FFI_EXPORT
int32_t axiom_pg_count_open_fds(void) {
  int32_t count = 0;
  int max_fd = 1024;
  long sc = sysconf(_SC_OPEN_MAX);
  if (sc > 0 && sc < 4096) {
    max_fd = (int)sc;
  } else if (sc >= 4096) {
    max_fd = 4096;
  }
  for (int fd = 0; fd < max_fd; fd++) {
    if (fcntl(fd, F_GETFD) != -1 || errno != EBADF) {
      count++;
    }
  }
  return count;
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
        axiom_pg_close_conn_internal(c, 0);
        return -1;
      }
      if (pr == 0) {
        return (c->connect_wait == PGRES_POLLING_READING) ? 1 : 2;
      }
    }
    // Detach socket before PQconnectPoll in case libpq switches socket fds
    // across multi-host failover or closes the socket on failure.
    axiom_pg_detach_sock(c);
    PostgresPollingStatusType st = g_pq_api.connect_poll(c->conn);
    c->connect_wait = st;
    if (st == PGRES_POLLING_OK) {
      if (g_pq_api.setnonblocking(c->conn, 1) != 0) {
        axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
        axiom_pg_close_conn_internal(c, 0);
        return -1;
      }
      g_pq_api.set_notice_receiver(c->conn, axiom_pg_silent_notice, NULL);
      return 0;
    }
    if (st == PGRES_POLLING_READING || st == PGRES_POLLING_WRITING) {
      continue;
    }
    axiom_pg_set_conn_err(c, g_pq_api.error_message(c->conn));
    axiom_pg_close_conn_internal(c, 0);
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
  axiom_pg_close_conn_internal(c, 0);
}

MOONBIT_FFI_EXPORT
void axiom_pg_finish_sync(axiom_pg_conn_t *c) {
  axiom_pg_close_conn_internal(c, 1);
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
    struct pollfd pfd;
    pfd.fd = fd;
    pfd.events = POLLIN;
    pfd.revents = 0;
    int pr = poll(&pfd, 1, 0);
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
moonbit_bytes_t axiom_pg_res_cmd_status(axiom_pg_res_t *r) {
  if (!r || !r->res || !g_pq_api.loaded) return moonbit_make_bytes(0, 0);
  return axiom_pg_make_cstr_bytes_trimmed(g_pq_api.cmd_status(r->res));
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
