#ifndef RIME_LIQUID_SHIM_H
#define RIME_LIQUID_SHIM_H

#include "../../../Vendor/librime/include/rime_api.h"
#include <stddef.h>
#include <string.h>

static inline RimeTraits rime_liquid_make_traits(void) {
    RimeTraits t;
    memset(&t, 0, sizeof(t));
    RIME_STRUCT_INIT(RimeTraits, t);
    return t;
}

static inline RimeCommit rime_liquid_make_commit(void) {
    RimeCommit c;
    memset(&c, 0, sizeof(c));
    RIME_STRUCT_INIT(RimeCommit, c);
    return c;
}

static inline RimeContext rime_liquid_make_context(void) {
    RimeContext ctx;
    memset(&ctx, 0, sizeof(ctx));
    RIME_STRUCT_INIT(RimeContext, ctx);
    return ctx;
}

static inline RimeStatus rime_liquid_make_status(void) {
    RimeStatus s;
    memset(&s, 0, sizeof(s));
    RIME_STRUCT_INIT(RimeStatus, s);
    return s;
}

static inline RimeCandidatePreview rime_liquid_make_candidate_preview(void) {
    RimeCandidatePreview p;
    memset(&p, 0, sizeof(p));
    RIME_STRUCT_INIT(RimeCandidatePreview, p);
    return p;
}

#endif
