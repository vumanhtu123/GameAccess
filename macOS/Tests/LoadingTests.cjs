'use strict';
const assert=require('node:assert/strict');
const L=require('../GameAccessStudio/RemoteWeb/loading.js');
const idle={busy:false,readingIPA:false,readingProfile:false,refreshingIdentities:false,refreshingProfiles:false,telegram:{working:false,downloading:false}};
const op=action=>({action});
for(const action of ['sign','review_ipa','verify_review','deliver_review','transporter_probe','sync','lock','unlock','delete']){
 assert.equal(L.waiting(op(action),{...idle,busy:true}),true);
 assert.equal(L.waiting(op(action),{...idle,error:'failed'}),false);
}
assert.equal(L.waiting(op('select_input'),{...idle,readingIPA:true}),true);
assert.equal(L.waiting(op('telegram_use'),{...idle,readingIPA:true}),true);
assert.equal(L.waiting(op('select_profile'),{...idle,readingProfile:true}),true);
assert.equal(L.waiting(op('refresh'),{...idle,refreshingProfiles:true}),true);
assert.equal(L.waiting(op('refresh'),{...idle,refreshingIdentities:true}),true);
assert.equal(L.waiting(op('refresh'),idle),false);
console.log('PASS: signing, inspection, profile and certificate loading follow Mac work through success/error');
for(const action of ['telegram_link','telegram_download','telegram_resume']){
 assert.equal(L.waiting(op(action),{...idle,telegram:{working:true,downloading:false}}),true);
 assert.equal(L.waiting(op(action),{...idle,telegram:{working:false,downloading:true}}),true);
 assert.equal(L.waiting(op(action),idle),false);
}
assert.equal(L.waiting(op('telegram_saved'),{...idle,telegram:{working:true}}),true);
assert.equal(L.waiting(op('telegram_saved'),{...idle,telegram:{working:false,downloading:true}}),false);
assert.match(L.label('telegram_link',{telegram:{downloading:true}}),/đang tải/);
console.log('PASS: Telegram lookup continues into download/finalizing and stops on pause/completion/failure; list lookup has its own lifetime');
assert.equal(L.freshPoll(1,2,false,false),false);
assert.equal(L.freshPoll(2,2,true,false),false);
assert.equal(L.freshPoll(2,2,false,true),false);
assert.equal(L.freshPoll(2,2,false,false),true);
console.log('PASS: an old/in-flight poll cannot end loading or overwrite a newer command result');
assert.notEqual(L.key('telegram_download',{id:'a'}),L.key('telegram_download',{id:'b'}));
assert.notEqual(L.key('lock',{gameID:'a'}),L.key('unlock',{gameID:'a'}));
assert.equal(L.message(idle),'');
assert.match(L.message(null),/kết nối/);
assert.match(L.message({...idle,readingProfile:true}),/profile/);
assert.match(L.message({...idle,loadingCredentials:true,credentialStatus:'Chờ Keychain'}),/Keychain/);
console.log('PASS: loading is scoped to the selected file/game and idle state is quiet');

const compatible={...idle,uiRevision:3,version:'0.6.3'};
assert.deepEqual(L.compatibility(3,'0.6.3',compatible,false,false),{mismatch:false,reload:false});
for(const data of [{...compatible,uiRevision:4},{...compatible,version:'0.6.4'},{...compatible,uiRevision:undefined}]){
 assert.deepEqual(L.compatibility(3,'0.6.3',data,false,false),{mismatch:true,reload:true});
 assert.deepEqual(L.compatibility(3,'0.6.3',data,true,false),{mismatch:true,reload:false});
 assert.deepEqual(L.compatibility(3,'0.6.3',data,false,true),{mismatch:true,reload:false});
 assert.deepEqual(L.compatibility(3,'0.6.3',{...data,busy:true},false,false),{mismatch:true,reload:false});
}
console.log('PASS: app/revision changes force a fresh page; unsaved forms, in-flight requests and active Mac work defer automatic reload');
for(const phase of ['selecting','connecting'])assert.equal(L.waiting(op('transporter_setup'),{...idle,transporter:{automation:{capturePhase:phase}}}),true);
for(const phase of ['active','cancelled','error','rejected','stopped','not_shared'])assert.equal(L.waiting(op('transporter_setup'),{...idle,transporter:{automation:{capturePhase:phase}}}),false);
console.log('PASS: capture setup remains waiting until actual selection/connection, and ends on consent, cancellation or error');

for(const action of ['cleanup_auto']){assert.equal(L.waiting({action},{busy:true}),true);assert.equal(L.waiting({action},{busy:false}),false);}
console.log('PASS: cleanup scan/Trash loading follows Mac work and ends at completion');
