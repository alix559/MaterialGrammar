#pragma once

#include <stddef.h>
#include "trealla.h"

#ifdef __cplusplus
extern "C" {
#endif

// Lifecycle
prolog *trealla_create(void);
void trealla_destroy(prolog *pl);

// File loading & boolean evaluation
int trealla_consult(prolog *pl, const char *path);
int trealla_eval_bool(prolog *pl, const char *goal);

// Output-capturing batch evaluation:
// out_status: 1 = true, 0 = false, -1 = error
// Caller must release returned buffer with trealla_free().
char *trealla_eval_capture(
    prolog *pl, const char *goal, size_t *out_len, int *out_status
);

// Stateful streaming query (pl_query / pl_redo / pl_done) with output capture:
// out_status: 1 = solution ready, 0 = exhausted/false, -1 = error
// When trealla_query_open or trealla_query_next sets out_status <= 0, *subq is
// already cleaned up and set to NULL.
char *trealla_query_open(
    prolog *pl,
    const char *goal,
    pl_sub_query **out_subq,
    size_t *out_len,
    int *out_status
);
char *trealla_query_next(
    prolog *pl,
    pl_sub_query **inout_subq,
    size_t *out_len,
    int *out_status
);
void trealla_query_close(pl_sub_query *subq);

// Explicit free & copy helpers for heap buffers returned to Mojo
void trealla_free(void *ptr);
void trealla_memcpy(void *dst, const void *src, size_t len);

#ifdef __cplusplus
}
#endif
