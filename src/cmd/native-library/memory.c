#include "tungo_abi.h"

static void free_error(TungoError *e) {
    if (e) { free(e->code); free(e->message); free(e); }
}

void tungo_event_free(TungoEvent *event) {
    if (!event) return;
    free_error(event->failure);
    TungoView *v = event->view;
    if (v) {
        free(v->version);
        for (int64_t i = 0; i < v->profile_count; ++i) {
            free(v->profiles[i].id); free(v->profiles[i].name);
            free(v->profiles[i].endpoint); free(v->profiles[i].transport);
        }
        free(v->profiles);
        for (int64_t i = 0; i < v->log_count; ++i) {
            free(v->logs[i].time); free(v->logs[i].level); free(v->logs[i].message);
        }
        free(v->logs);
        TungoSnapshot *s = &v->snapshot;
        free(s->state); free(s->session_id); free(s->profile_id); free_error(s->failure);
        for (int64_t i = 0; i < s->address_count; ++i) free(s->addresses[i]);
        free(s->addresses); free(v);
    }
    free(event);
}
