#include <assert.h>
#include <stdio.h>
#include "../../runtime/GACLaunchPolicy.h"
#include "../../runtime/GACCheckPolicy.h"

int main(void) {
    GACLaunchPolicy launch={0};GACCheckPolicy rate={0};unsigned requests=0;
    if(GACLaunchOnActive(&launch,100)==GACLaunchStartCheck)requests++;
    assert(requests==1 && GACLaunchOnActive(&launch,100.01)==GACLaunchShowGate);
    assert(GACPolicyBegin(&rate,100));GACPolicyFinish(&rate,101,true,false,15,0,0);
    assert(GACLaunchAuthorize(&launch,101,90*86400));
    // Covers repeated notification/Control Center interruptions, background
    // resumes and duplicate active events, long after the 15-second lease.
    for(int i=0;i<10000;i++) {
        double now=102+i*60;
        GACLaunchAction action=GACLaunchOnActive(&launch,now);
        if(action==GACLaunchStartCheck)requests++;
        assert(action==GACLaunchNoWork);
    }
    assert(requests==1 && !GACPolicyHasPermission(&rate,1000));
    // The local 90-day deadline still blocks without starting a network call.
    assert(GACLaunchOnActive(&launch,101+90*86400)==GACLaunchExpired);
    assert(!GACLaunchHasPermission(&launch,101+90*86400));
    assert(GACLaunchOnActive(&launch,102+90*86400)==GACLaunchExpired && requests==1);
    // Only a new process resets the startup decision; a denied/error startup
    // never creates permission merely by returning from the background.
    GACLaunchPolicy relaunched={0},denied={0};
    assert(GACLaunchOnActive(&relaunched,1000)==GACLaunchStartCheck);
    assert(GACLaunchOnActive(&denied,1000)==GACLaunchStartCheck);
    for(int i=0;i<100;i++)assert(GACLaunchOnActive(&denied,1001+i)==GACLaunchShowGate);
    assert(!GACLaunchAuthorize(&denied,1000,0));
    assert(!GACLaunchAuthorize(&denied,1000,NAN));
    assert(!GACLaunchAuthorize(&denied,1000,INFINITY));
    assert(!GACLaunchHasPermission(&denied,1001));
    puts("PASS: one launch check per process; 10000 resumes cause no network/UI work after approval; local expiry, failed startup and real relaunch remain enforced");
}
