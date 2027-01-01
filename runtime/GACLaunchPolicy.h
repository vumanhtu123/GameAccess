#ifndef GAC_LAUNCH_POLICY_H
#define GAC_LAUNCH_POLICY_H
#include <stdbool.h>
#include <math.h>

// Process memory only: a real relaunch starts a fresh authorization session.
// Resume/notification interruptions never initiate another launch check.
typedef struct {
    bool started;
    bool authorized;
    bool expired;
    double deadline;
} GACLaunchPolicy;
typedef enum {
    GACLaunchNoWork,
    GACLaunchStartCheck,
    GACLaunchShowGate,
    GACLaunchExpired
} GACLaunchAction;

static inline bool GACLaunchHasPermission(GACLaunchPolicy *policy,double now) {
    if(policy->authorized && (!isfinite(now) || now>=policy->deadline)) {
        policy->authorized=false;policy->expired=true;
    }
    return policy->authorized;
}
static inline bool GACLaunchAuthorize(GACLaunchPolicy *policy,double now,double remaining) {
    if(!isfinite(now) || !isfinite(remaining) || remaining<=0 || !isfinite(now+remaining))return false;
    policy->authorized=true;policy->expired=false;policy->deadline=now+remaining;return true;
}
static inline GACLaunchAction GACLaunchOnActive(GACLaunchPolicy *policy,double now) {
    if(GACLaunchHasPermission(policy,now))return GACLaunchNoWork;
    if(!policy->started){policy->started=true;return GACLaunchStartCheck;}
    return policy->expired ? GACLaunchExpired:GACLaunchShowGate;
}
#endif
