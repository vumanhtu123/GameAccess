import test from 'node:test';
import assert from 'node:assert/strict';
import worker,{hash} from '../worker/index.js';
import {D1} from './d1.mjs';
const origin='http://127.0.0.1:8792',admin='studio-test-admin-secret-at-least-24';
function setup(){return {GAC_CHECK_RATE_LIMIT:0,DB:new D1(),GAC_ADMIN_KEY:admin,GAC_PUBLIC_ORIGIN:origin,GAC_CHECK_CACHE_SECONDS:0};}
async function call(env,path,data,auth=true){const headers={Authorization:auth?'Bearer '+admin:'','Content-Type':'application/json',Origin:origin,'X-CSRF-Token':'same-origin'};const response=await worker.fetch(new Request(origin+path,{method:data===undefined?'GET':'POST',headers,...(data===undefined?{}:{body:JSON.stringify(data)})}),env);return {status:response.status,data:await response.json()};}
async function seed(env,gid='1'.repeat(24),key='a'.repeat(64)){
 const body={game_id:gid,game_token:key,name:'Studio Game',bundle_id:'com.test.studio'};
 const r=await call(env,'/api/admin/studio/games',body);assert.equal(r.status,200,JSON.stringify(r.data));
 return {gid,key,body,cfg:r.data,check:{customer_id:r.data.CustomerID,game_id:gid,bundle_id:body.bundle_id,game_token:key}};
}
function release(id='release-A',offset=0){const now=Math.floor(Date.now()/1000);return {release_id:id,app_id:'1234567890',version:'1.0',build:id,uploaded_at:now-1000+offset,expires_at:now-1000+offset+90*86400};}
test('one immutable key per game across bundles, versions and repeated registrations',async()=>{
 const env=setup(),s=await seed(env);
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.reason,'pending_release');
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,release())).status,200);
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,true);
 const next=await call(env,'/api/admin/studio/games',{...s.body,bundle_id:'com.test.new',version:'2.0'});
 assert.equal(next.data.GameToken,s.key);assert.equal(next.data.GameID,s.gid);
 for(const bundle_id of ['com.test.studio','com.test.new'])assert.equal((await call(env,'/api/v1/check',{...s.check,bundle_id},false)).data.allowed,true);
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM studio_games').get().n,1);
 assert.equal((await call(env,'/api/admin/studio/games',{...s.body,game_token:'b'.repeat(64)})).status,409);
 assert.equal((await call(env,'/api/admin/studio/games',{...s.body,game_id:'2'.repeat(24)})).status,409);
 assert.equal((await call(env,`/api/admin/games/${s.gid}/rotate`,{})).status,409);
 assert.equal((await call(env,`/api/admin/games/${s.gid}/configuration`,{customer_id:s.cfg.CustomerID,name:'X',bundle_id:'com.test.x'})).status,409);
 const state=JSON.stringify((await call(env,'/api/admin/studio/state')).data);assert(!state.includes(s.key));assert(!state.includes('key_hash'));
});
test('new TestFlight build replaces deadline on one history row; old expiry cannot delete it',async()=>{
 const env=setup(),s=await seed(env),a=release(),b={...release('release-B',500),version:'2.0'};
 await call(env,`/api/admin/studio/games/${s.gid}/release`,a);await call(env,`/api/admin/studio/games/${s.gid}/lock`,{});
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,b)).status,200);
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.reason,'game_disabled');
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/unlock`,{})).status,200);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,a)).status,409);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,{...b,expires_at:b.expires_at+100})).status,409);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,b)).status,200);
 const clock=Date.now;try{
  Date.now=()=>a.expires_at*1000+1;await worker.scheduled({},env,{});
  const state=(await call(env,'/api/admin/studio/state')).data;assert.equal(state.games.length,1);assert.equal(state.games[0].active_release_id,b.release_id);assert.equal(state.games[0].expires_at,b.expires_at);
  assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,true);
  Date.now=()=>b.expires_at*1000;assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,false);
  await worker.scheduled({},env,{});assert.equal((await call(env,'/api/admin/studio/state')).data.games.length,0);
  assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/unlock`,{})).status,410);
 }finally{Date.now=clock;}
});
test('delete history revokes all versions and update/retry cannot resurrect game',async()=>{
 const env=setup(),s=await seed(env);await call(env,`/api/admin/studio/games/${s.gid}/release`,release());
 await call(env,'/api/admin/studio/games',{...s.body,bundle_id:'com.test.other'});
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/delete`,{})).status,200);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/delete`,{})).status,200);
 for(const bundle_id of ['com.test.studio','com.test.other'])assert.equal((await call(env,'/api/v1/check',{...s.check,bundle_id},false)).data.allowed,false);
 assert.equal((await call(env,'/api/admin/studio/state')).data.games.length,0);
 assert.equal((await call(env,'/api/admin/studio/games',s.body)).status,410);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/release`,release('new',500))).status,410);
 assert.equal(env.DB.raw.prepare('SELECT key_hash FROM studio_games WHERE game_id=?').get(s.gid).key_hash,await hash(s.key));
});
test('game keys isolated; management still requires machine credential without app login',async()=>{
 const env=setup(),a=await seed(env),b=await seed(env,'2'.repeat(24),'b'.repeat(64));
 for(const s of [a,b])await call(env,`/api/admin/studio/games/${s.gid}/release`,release());
 assert.equal((await call(env,'/api/admin/studio/state',undefined,false)).status,401);
 assert.equal((await call(env,`/api/admin/studio/games/${a.gid}/delete`,{},false)).status,401);
 await call(env,`/api/admin/studio/games/${a.gid}/lock`,{});
 assert.equal((await call(env,'/api/v1/check',b.check,false)).data.allowed,true);
 assert.equal((await call(env,'/api/v1/check',{...b.check,game_token:a.key},false)).data.allowed,false);
});

function localBuild(n='1',built_at=Math.floor(Date.now()/1000)-10){return {build_id:n.repeat(32),version:'1.0',build:n,built_at};}
test('local successful build starts exactly 90 days; retry never extends its deadline',async()=>{
 const env=setup(),s=await seed(env),a=localBuild();
 const first=await call(env,`/api/admin/studio/games/${s.gid}/build`,a);assert.equal(first.status,200);
 assert.equal(first.data.games[0].expires_at,a.built_at+90*86400);
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,true);
 const clock=Date.now;try{
  Date.now=()=>clock()+86400*1000;
  const retry=await call(env,`/api/admin/studio/games/${s.gid}/build`,a);assert.equal(retry.status,200);assert.equal(retry.data.games[0].expires_at,a.built_at+90*86400);
 }finally{Date.now=clock;}
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM studio_games').get().n,1);
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM studio_releases').get().n,1);
});
test('local update keeps key and lock, replaces one history row; stale/mutated build rejected',async()=>{
 const env=setup(),s=await seed(env),a=localBuild(),b={...localBuild('2',a.built_at+1),version:'2.0'};
 await call(env,`/api/admin/studio/games/${s.gid}/build`,a);await call(env,`/api/admin/studio/games/${s.gid}/lock`,{});
 const next=await call(env,`/api/admin/studio/games/${s.gid}/build`,b);assert.equal(next.status,200);assert.equal(next.data.games.length,1);assert.equal(next.data.games[0].expires_at,b.built_at+90*86400);assert.equal(next.data.games[0].enabled,0);
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,false);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/build`,a)).status,409);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/build`,{...b,built_at:b.built_at+1})).status,409);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/build`,localBuild('3',b.built_at-1))).status,409);
 assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/build`,localBuild('4',Math.floor(Date.now()/1000)+400))).status,400);
 assert.equal((await call(env,'/api/admin/studio/games',s.body)).data.GameToken,s.key);
 await call(env,`/api/admin/studio/games/${s.gid}/unlock`,{});
 assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,true);
});
test('local 90 day expiry denies exactly at deadline, hides history and cannot be revived',async()=>{
 const env=setup(),s=await seed(env),a=localBuild();await call(env,`/api/admin/studio/games/${s.gid}/build`,a);
 const clock=Date.now;try{
  Date.now=()=>(a.built_at+90*86400)*1000-1;assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,true);
  Date.now=()=>(a.built_at+90*86400)*1000;assert.equal((await call(env,'/api/v1/check',s.check,false)).data.allowed,false);
  assert.equal((await call(env,'/api/admin/studio/state')).data.games.length,0);
  assert.equal((await call(env,`/api/admin/studio/games/${s.gid}/build`,localBuild('2'))).status,410);
 }finally{Date.now=clock;}
});
