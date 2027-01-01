#include <assert.h>
#include <stdio.h>
#include "../../runtime/GACCheckPolicy.h"
int main(void) {
    GACCheckPolicy policy={0};
    assert(GACPolicyBegin(&policy,100));assert(!GACPolicyBegin(&policy,101));
    GACPolicyFinish(&policy,101,true,false,100,0,0);
    assert(GACPolicyHasPermission(&policy,110));assert(!GACPolicyBegin(&policy,115));
    assert(!GACPolicyHasPermission(&policy,116));assert(GACPolicyBegin(&policy,116));
    GACPolicyFinish(&policy,117,false,true,0,0,0);assert(GACPolicyWait(&policy,117)==15);
    assert(!GACPolicyBegin(&policy,131));assert(GACPolicyBegin(&policy,132));
    GACPolicyFinish(&policy,133,false,true,0,0,0);assert(GACPolicyWait(&policy,133)==30);
    assert(GACPolicyBegin(&policy,163));GACPolicyFinish(&policy,164,false,true,0,0,0);assert(GACPolicyWait(&policy,164)==60);
    assert(GACPolicyBegin(&policy,224));GACPolicyFinish(&policy,225,false,true,0,0,3);assert(GACPolicyWait(&policy,225)==60);
    assert(!GACPolicyBegin(&policy,284));assert(GACPolicyBegin(&policy,285));
    GACPolicyFinish(&policy,286,false,true,0,300,3);assert(GACPolicyWait(&policy,286)==60);
    assert(GACPolicyBegin(&policy,649));GACPolicyFinish(&policy,650,true,false,2,0,0);
    assert(GACPolicyHasPermission(&policy,651));assert(!GACPolicyHasPermission(&policy,652));assert(policy.failures==0);
    assert(!GACPolicyBegin(&policy,664));assert(GACPolicyBegin(&policy,665));
    GACPolicyFinish(&policy,666,false,false,0,0,0);assert(!GACPolicyHasPermission(&policy,667));assert(policy.failures==0);
    assert(GACPolicyBegin(&policy,681));GACPolicyFinish(&policy,682,true,false,15,0,0);
    assert(!GACPolicyHasPermission(&policy,10));
    for(int i=0;i<100;i++){
        double now=1000+i*61;
        assert(GACPolicyBegin(&policy,now));
        GACPolicyFinish(&policy,now+1,false,true,0,300,3);
        assert(GACPolicyWait(&policy,now+1)==60);
        assert(policy.failures<=3);
    }
    puts("PASS: runtime enforces 15/30/60s retry with a strict 60s ceiling including jitter and Retry-After, single-flight, lease expiry and clock rollback invalidation");
}
