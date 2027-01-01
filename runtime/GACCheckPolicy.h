#ifndef GAC_CHECK_POLICY_H
#define GAC_CHECK_POLICY_H
#include <stdbool.h>
#include <math.h>

enum { GACMinimumCheckInterval = 15, GACMaximumFailureDelay = 60 };
typedef struct {
    bool inFlight;
    bool allowed;
    unsigned failures;
    double nextAllowedAt;
    double permissionUntil;
    double observedAt;
} GACCheckPolicy;

static inline void GACPolicyObserve(GACCheckPolicy *policy,double now) {
    // A backwards wall-clock adjustment never extends a cached permission.
    if (now<policy->observedAt) {policy->allowed=false;policy->permissionUntil=0;policy->nextAllowedAt=now;}
    policy->observedAt=now;
}
static inline double GACPolicyWait(GACCheckPolicy *policy,double now) {
    GACPolicyObserve(policy,now);return fmax(0,policy->nextAllowedAt-now);
}
static inline bool GACPolicyHasPermission(GACCheckPolicy *policy,double now) {
    GACPolicyObserve(policy,now);return policy->allowed && now<policy->permissionUntil;
}
static inline bool GACPolicyBegin(GACCheckPolicy *policy,double now) {
    GACPolicyObserve(policy,now);
    if(policy->inFlight || now<policy->nextAllowedAt)return false;
    policy->inFlight=true;policy->nextAllowedAt=now+GACMinimumCheckInterval;return true;
}
static inline void GACPolicyFinish(GACCheckPolicy *policy,double now,bool allowed,bool transientFailure,double lease,double retryAfter,double jitter) {
    GACPolicyObserve(policy,now);policy->inFlight=false;policy->allowed=false;policy->permissionUntil=0;
    double delay=GACMinimumCheckInterval;
    if(transientFailure) {
        policy->failures=policy->failures<3 ? policy->failures+1 : 3;
        delay=fmin(GACMaximumFailureDelay,GACMinimumCheckInterval*(1u<<(policy->failures-1)));
        if(isfinite(retryAfter))delay=fmax(delay,retryAfter);
        delay=fmin(GACMaximumFailureDelay,delay+fmin(3,fmax(0,jitter)));
    } else {
        policy->failures=0;
        if(allowed && isfinite(lease) && lease>0) {policy->allowed=true;policy->permissionUntil=now+fmin(GACMinimumCheckInterval,lease);}
    }
    policy->nextAllowedAt=fmax(policy->nextAllowedAt,now+delay);
}
#endif
