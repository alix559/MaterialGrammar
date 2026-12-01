#define _POSIX_C_SOURCE 200809L

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "internal.h"
#include "parser.h"
#include "trealla_shim.h"

static bool eval_quiet(prolog *pl, const char *s) {
    if (!pl || !s || !*s) {
        return false;
    }
    pl->p = parser_create(pl->m);
    if (!pl->p) {
        return false;
    }
    pl->p->interactive = false;
    bool ok = run(pl->p, s, false, NULL, 0);
    if (get_status(pl)) {
        pl->m = pl->p->m;
    }
    parser_destroy(pl->p);
    pl->p = NULL;
    return ok;
}

typedef struct capture_guard_ {
    prolog *pl;
    FILE *out_mem;
    FILE *err_mem;
    FILE *saved_out_fp;
    FILE *saved_out_fp_out;
    FILE *saved_err_fp;
    FILE *saved_err_fp_out;
    char *out_buf;
    size_t out_len;
    char *err_buf;
    size_t err_len;
} capture_guard;

static bool capture_begin(capture_guard *g, prolog *pl) {
    memset(g, 0, sizeof(*g));
    g->pl = pl;
    g->out_mem = open_memstream(&g->out_buf, &g->out_len);
    if (!g->out_mem) {
        return false;
    }
    g->err_mem = open_memstream(&g->err_buf, &g->err_len);
    if (!g->err_mem) {
        fclose(g->out_mem);
        free(g->out_buf);
        g->out_mem = NULL;
        g->out_buf = NULL;
        return false;
    }

    g->saved_out_fp = pl->streams[1].fp;
    g->saved_out_fp_out = pl->streams[1].fp_out;
    g->saved_err_fp = pl->streams[2].fp;
    g->saved_err_fp_out = pl->streams[2].fp_out;

    pl->streams[1].fp = g->out_mem;
    pl->streams[1].fp_out = g->out_mem;
    pl->streams[2].fp = g->err_mem;
    pl->streams[2].fp_out = g->err_mem;
    return true;
}

static char *capture_end(capture_guard *g, size_t *out_len) {
    prolog *pl = g->pl;
    fflush(g->out_mem);
    fclose(g->out_mem);
    fflush(g->err_mem);
    fclose(g->err_mem);

    pl->streams[1].fp = g->saved_out_fp;
    pl->streams[1].fp_out = g->saved_out_fp_out;
    pl->streams[2].fp = g->saved_err_fp;
    pl->streams[2].fp_out = g->saved_err_fp_out;

    free(g->err_buf);
    if (out_len) {
        *out_len = g->out_len;
    }
    return g->out_buf;
}

prolog *trealla_create(void) {
    prolog *pl = pl_create();
    if (!pl) {
        return NULL;
    }
    set_quiet(pl);
    set_dump_vars(pl, 0);
    return pl;
}

void trealla_destroy(prolog *pl) {
    if (pl) {
        pl_destroy(pl);
    }
}

int trealla_consult(prolog *pl, const char *path) {
    if (!pl || !path) {
        return 0;
    }
    capture_guard g;
    if (!capture_begin(&g, pl)) {
        return 0;
    }
    bool ok = pl_consult(pl, path);
    char *buf = capture_end(&g, NULL);
    free(buf);
    return (ok && !get_error(pl)) ? 1 : 0;
}

int trealla_eval_bool(prolog *pl, const char *goal) {
    if (!pl || !goal) {
        return 0;
    }
    capture_guard g;
    if (!capture_begin(&g, pl)) {
        return 0;
    }
    bool ok = eval_quiet(pl, goal);
    char *buf = capture_end(&g, NULL);
    free(buf);
    return (ok && get_status(pl) && !get_error(pl)) ? 1 : 0;
}

char *trealla_eval_capture(
    prolog *pl, const char *goal, size_t *out_len, int *out_status
) {
    if (out_len) {
        *out_len = 0;
    }
    if (!pl || !goal) {
        if (out_status) {
            *out_status = -1;
        }
        return NULL;
    }

    capture_guard g;
    if (!capture_begin(&g, pl)) {
        if (out_status) {
            *out_status = -1;
        }
        return NULL;
    }

    bool ok = eval_quiet(pl, goal);
    char *buf = capture_end(&g, out_len);

    if (out_status) {
        if (!ok || get_error(pl)) {
            *out_status = -1;
        } else if (get_status(pl)) {
            *out_status = 1;
        } else {
            *out_status = 0;
        }
    }
    return buf;
}

char *trealla_query_open(
    prolog *pl,
    const char *goal,
    pl_sub_query **out_subq,
    size_t *out_len,
    int *out_status
) {
    if (out_len) {
        *out_len = 0;
    }
    if (out_subq) {
        *out_subq = NULL;
    }
    if (!pl || !goal || !out_subq) {
        if (out_status) {
            *out_status = -1;
        }
        return NULL;
    }

    capture_guard g;
    if (!capture_begin(&g, pl)) {
        if (out_status) {
            *out_status = -1;
        }
        return NULL;
    }

    pl_sub_query *subq = NULL;
    bool ok = pl_query(pl, goal, &subq, 0);
    char *buf = capture_end(&g, out_len);

    if (!ok || get_error(pl)) {
        if (subq) {
            pl_done(subq);
        }
        if (out_status) {
            *out_status = -1;
        }
        return buf;
    }

    if (!get_status(pl)) {
        if (subq) {
            pl_done(subq);
        }
        if (out_status) {
            *out_status = 0;
        }
        return buf;
    }

    *out_subq = subq;
    if (out_status) {
        *out_status = 1;
    }
    return buf;
}

char *trealla_query_next(
    prolog *pl,
    pl_sub_query **inout_subq,
    size_t *out_len,
    int *out_status
) {
    if (out_len) {
        *out_len = 0;
    }
    if (!pl || !inout_subq || !*inout_subq) {
        if (out_status) {
            *out_status = 0;
        }
        return NULL;
    }

    capture_guard g;
    if (!capture_begin(&g, pl)) {
        if (out_status) {
            *out_status = -1;
        }
        return NULL;
    }

    bool has_more = pl_redo(*inout_subq);
    char *buf = capture_end(&g, out_len);

    if (!has_more) {
        // pl_redo destroys the query when returning false
        *inout_subq = NULL;
        if (out_status) {
            *out_status = get_error(pl) ? -1 : 0;
        }
        return buf;
    }

    if (get_error(pl)) {
        pl_done(*inout_subq);
        *inout_subq = NULL;
        if (out_status) {
            *out_status = -1;
        }
        return buf;
    }

    if (out_status) {
        *out_status = 1;
    }
    return buf;
}

void trealla_query_close(pl_sub_query *subq) {
    if (subq) {
        pl_done(subq);
    }
}

void trealla_free(void *ptr) {
    free(ptr);
}

void trealla_memcpy(void *dst, const void *src, size_t len) {
    if (dst && src && len > 0) {
        memcpy(dst, src, len);
    }
}
