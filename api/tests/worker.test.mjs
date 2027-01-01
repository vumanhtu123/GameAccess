import test from 'node:test';
import assert from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { readdirSync,readFileSync } from 'node:fs';
import worker,{hash,nextMonth} from '../worker/index.js';
import {ASSETS} from '../worker/assets.js';

import {D1} from './d1.mjs';
const key='unit-test-admin-key-32-random-bytes';
const origin='http://127.0.0.1:8792';
function setup(demo=false){return {GAC_CHECK_RATE_LIMIT:0,DB:new D1(),GAC_ADMIN_KEY:key,GAC_GAME_CONFIG_KEY:'fixture-config-key-64-characters-only-for-unit-testing-012345678901234',GAC_PUBLIC_ORIGIN:origin,GAC_DEMO_MODE:demo?'1':'0'};}
async function call(env,path,data,options={}){const headers={};if(options.auth!==false)headers.Authorization='Bearer '+(options.key||key);if(data!==undefined){headers['Content-Type']='application/json';headers.Origin=options.origin||origin;headers['X-CSRF-Token']=options.csrf||'same-origin';}const r=await worker.fetch(new Request(origin+path,{method:data===undefined?'GET':'POST',headers,body:data===undefined?undefined:JSON.stringify(data)}),env);return {status:r.status,data:await r.json()};}
async function seed(env){const cid=(await call(env,'/api/admin/customers',{name:'Khách A'})).data.id;const cfg=(await call(env,'/api/admin/games',{customer_id:cid,name:'Game A',bundle_id:'com.test.game'})).data;return {cid,cfg,check:{customer_id:cid,game_id:cfg.GameID,bundle_id:cfg.BundleID,game_token:cfg.GameToken}};}

test('anonymous and invalid keys cannot read admin; origin/custom-header block writes',async()=>{const env=setup();assert.equal((await call(env,'/api/admin/state',undefined,{auth:false})).status,401);assert.equal((await call(env,'/api/admin/state',undefined,{key:'bad'})).status,401);assert.equal((await call(env,'/api/admin/customers',{name:'A'},{origin:'https://other.test'})).status,403);assert.equal((await call(env,'/api/admin/customers',{name:'A'},{csrf:'bad'})).status,403);assert.equal((await call(env,'/api/admin/session')).status,200);});
test('customer lock, renew and unlock apply to multiple games',async()=>{const env=setup(),{cid,check}=await seed(env);const second=(await call(env,'/api/admin/games',{customer_id:cid,name:'Second',bundle_id:'com.test.two'})).data;
 assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.reason,'customer_locked');await call(env,`/api/admin/customers/${cid}/renew`,{});assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.allowed,true);
 const secondBody={customer_id:cid,game_id:second.GameID,bundle_id:second.BundleID,game_token:second.GameToken};assert.equal((await call(env,'/api/v1/check',secondBody,{auth:false})).data.allowed,true);await call(env,`/api/admin/customers/${cid}/lock`,{});assert.equal((await call(env,'/api/v1/check',secondBody,{auth:false})).data.allowed,false);await call(env,`/api/admin/customers/${cid}/unlock`,{});assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.allowed,true);});
test('credentials and tenant isolation, rotation, game disable',async()=>{const env=setup(),{cid,cfg,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});for(const body of [{...check,customer_id:'other'},{...check,game_token:'wrong'},{...check,bundle_id:'com.wrong'}])assert.equal((await call(env,'/api/v1/check',body,{auth:false})).data.reason,'invalid_credentials');
 const next=(await call(env,`/api/admin/games/${cfg.GameID}/rotate`,{})).data;assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.allowed,false);check.game_token=next.GameToken;assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.allowed,true);await call(env,`/api/admin/games/${cfg.GameID}/disable`,{});assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.reason,'game_disabled');const state=JSON.stringify((await call(env,'/api/admin/state')).data);assert(!state.includes(next.GameToken));assert(!state.includes('token_hash'));});
test('calendar month and leap year',()=>{const ts=s=>Date.parse(s)/1000;assert.equal(nextMonth(ts('2026-01-31T12:30:00Z')),ts('2026-02-28T12:30:00Z'));assert.equal(nextMonth(ts('2028-01-31T12:30:00Z')),ts('2028-02-29T12:30:00Z'));assert.equal(nextMonth(ts('2026-12-31T12:30:00Z')),ts('2027-01-31T12:30:00Z'));});
test('short trial blocked outside demo; exact expiry; no unlock expired',async()=>{const env=setup(),{cid,check}=await seed(env);assert.equal((await call(env,`/api/admin/customers/${cid}/trial30`,{})).status,403);env.GAC_DEMO_MODE='1';const response=await call(env,`/api/admin/customers/${cid}/trial30`,{}),expires=response.data.expires_at;const original=Date.now;try{Date.now=()=>(expires-1)*1000;const r=await call(env,'/api/v1/check',check,{auth:false});assert.equal(r.data.allowed,true);assert.equal(r.data.lease_seconds,1);Date.now=()=>expires*1000;assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.reason,'expired');assert.equal((await call(env,`/api/admin/customers/${cid}/unlock`,{})).status,400);}finally{Date.now=original;}});
test('import preserves existing token and expiry, refuses repeated import',async()=>{const env=setup();const cid='a'.repeat(24),gid='b'.repeat(24),credential='test-migration-client-token';const snapshot={format_version:1,tables:{customers:[{id:cid,name:'Existing',expires_at:Math.floor(Date.now()/1000)+3600,locked:0,created_at:1}],games:[{id:gid,customer_id:cid,name:'Existing game',bundle_id:'com.test.existing',token_hash:await hash(credential),enabled:1,created_at:1}],audit:[],game_presence:[]}};
 assert.equal((await call(env,'/api/admin/import-initial',snapshot,{auth:false})).status,401);assert.equal((await call(env,'/api/admin/import-initial',snapshot)).status,201);assert.equal((await call(env,'/api/admin/import-initial',snapshot)).status,409);const r=await call(env,'/api/v1/check',{customer_id:cid,game_id:gid,bundle_id:'com.test.existing',game_token:credential},{auth:false});assert(r.data.allowed);assert.equal(r.data.expires_at,snapshot.tables.customers[0].expires_at);});
test('import transaction rolls back broken foreign key',async()=>{const env=setup();const snapshot={format_version:1,tables:{customers:[],games:[{id:'a',customer_id:'missing',name:'bad',bundle_id:'com.test.bad',token_hash:'x',enabled:1,created_at:1}],audit:[],game_presence:[]}};assert.equal((await call(env,'/api/admin/import-initial',snapshot)).status,500);assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM metadata').get().n,0);});
test('invalid input and large streamed body rejected',async()=>{const env=setup();assert.equal((await call(env,'/api/v1/check',{customer_id:[]},{auth:false})).status,400);const r=await worker.fetch(new Request(origin+'/api/v1/check',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({data:'a'.repeat(20000)})}),env);assert.equal(r.status,413);});
test('static assets contain no live credential and expected management or service UI',()=>{assert(!JSON.stringify(ASSETS).includes(key));if(ASSETS['/app.js']){new Function(ASSETS['/app.js'].content);assert(ASSETS['/'].content.includes('Mật khẩu quản trị'));}else{assert.deepEqual(Object.keys(ASSETS),['/']);assert(ASSETS['/'].content.includes('GameAccess Studio'));assert(!/<(?:form|script)\b/i.test(ASSETS['/'].content));}});

test('2000 concurrent opens coalesce, cache credentials separately, and never write presence',async()=>{
 const env=setup(),{cid,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});
 let reads=0,writes=0;const original=env.DB.prepare.bind(env.DB);
 env.DB.prepare=sql=>{const s=original(sql),bind=s.bind;s.bind=function(...p){const b=bind.apply(this,p);if(sql.startsWith('SELECT g.bundle_id')){const first=b.first;b.first=async function(){reads++;await new Promise(r=>setTimeout(r,20));return first.call(this);};}if(/game_presence/i.test(sql)&&/^\s*(INSERT|UPDATE)/i.test(sql)){writes++;}return b;};return s;};
 const replies=await Promise.all(Array.from({length:2000},()=>call(env,'/api/v1/check',check,{auth:false})));
 assert(replies.every(r=>r.status===200&&r.data.allowed));assert.equal(reads,1);assert.equal(writes,0);
 assert.equal((await call(env,'/api/v1/check',{...check,game_token:'wrong'},{auth:false})).data.allowed,false);
 assert.equal((await call(env,'/api/v1/check',{...check,bundle_id:'com.wrong.game'},{auth:false})).data.allowed,false);
 assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.allowed,true);
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM game_presence').get().n,0);
});

test('cached permission never extends expiry; admin mutation invalidates local entries',async()=>{
 const env=setup(true),{cid,check}=await seed(env);const expiry=(await call(env,`/api/admin/customers/${cid}/trial30`,{})).data.expires_at;
 const original=Date.now;try{
  Date.now=()=>(expiry-2)*1000;assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);
  Date.now=()=>expiry*1000;assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.reason,'expired');
  await call(env,`/api/admin/customers/${cid}/renew`,{});assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);
  await call(env,`/api/admin/customers/${cid}/lock`,{});assert.equal((await call(env,'/api/v1/check',check,{auth:false})).data.reason,'customer_locked');
 }finally{Date.now=original;}
});

test('edge cache respects absolute 10 second bound across isolates; old entries never slide',async()=>{
 const originalCache=globalThis.caches,clock=Date.now;const stored=new Map();
 globalThis.caches={default:{async match(r){return stored.get(r.url)?.clone();},async put(r,v){stored.set(r.url,v.clone());}}};
 try{
  let now=clock();Date.now=()=>now;const env=setup(),{cid,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});
  assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);assert.equal(stored.size,1);
  await call(env,`/api/admin/customers/${cid}/lock`,{});
  const elsewhere={...env,DB:new Proxy(env.DB,{})};now+=9000;assert((await call(elsewhere,'/api/v1/check',check,{auth:false})).data.allowed);
  now+=1001;assert.equal((await call(elsewhere,'/api/v1/check',check,{auth:false})).data.reason,'customer_locked');
  const all=JSON.stringify([...stored.keys()])+[...stored.values()].map(r=>r.headers.get('Cache-Control')).join('');assert(!all.includes(check.game_token));
 }finally{Date.now=clock;globalThis.caches=originalCache;}
});

test('database failure returns retryable 503 and is not cached as expired',async()=>{
 const env=setup(),{cid,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});
 const prepare=env.DB.prepare.bind(env.DB);env.DB.prepare=sql=>{if(sql.startsWith('SELECT g.bundle_id'))throw new Error('overloaded');return prepare(sql);};
 assert.equal((await call(env,'/api/v1/check',check,{auth:false})).status,503);
 env.DB.prepare=prepare;assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);
});

test('four games may share a bundle; updates reuse only the explicitly selected Game ID',async()=>{
 const env=setup(),{cid,cfg}=await seed(env);const ids=[cfg.GameID];
 for(let i=1;i<4;i++)ids.push((await call(env,'/api/admin/games',{customer_id:cid,name:'Branch '+i,bundle_id:'com.test.game'})).data.GameID);
 assert.equal(new Set(ids).size,4);
 const responses=[];for(let i=1;i<=4;i++)responses.push((await call(env,'/api/admin/games',{customer_id:cid,name:'Do not rename existing game',bundle_id:'com.test.game',existing_game_id:cfg.GameID,version:'2.'+i,build:String(i)})).data);
 assert(responses.every(r=>r.GameID===cfg.GameID&&r.GameToken===cfg.GameToken&&!r.Registration.created_game));
 const state=(await call(env,'/api/admin/state')).data;assert.equal(state.games.length,4);
 assert.equal(state.games.find(g=>g.id===cfg.GameID).latest_build,'4');assert.equal(state.games.find(g=>g.id===cfg.GameID).name,'Game A');
});

test('an update can change signing bundle without invalidating earlier IPA credentials',async()=>{
 const env=setup(),{cid,cfg,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});
 const next=(await call(env,'/api/admin/games',{customer_id:cid,name:'ignored',existing_game_id:cfg.GameID,bundle_id:'com.other.signing',version:'2.0',build:'20'})).data;
 assert.equal(next.GameID,cfg.GameID);assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);
 const updated={...check,bundle_id:next.BundleID,game_token:next.GameToken};assert((await call(env,'/api/v1/check',updated,{auth:false})).data.allowed);
 assert(!(await call(env,'/api/v1/check',{...updated,bundle_id:'com.test.game'},{auth:false})).data.allowed);
 await call(env,`/api/admin/games/${cfg.GameID}/disable`,{});assert(!(await call(env,'/api/v1/check',check,{auth:false})).data.allowed);assert(!(await call(env,'/api/v1/check',updated,{auth:false})).data.allowed);
});

test('legacy IPA token remains valid after registering an update; rotation revokes both generations',async()=>{
 const env=setup(),{cid,cfg,check}=await seed(env);await call(env,`/api/admin/customers/${cid}/renew`,{});
 const legacy='legacy-opaque-credential';env.DB.raw.prepare('UPDATE games SET token_hash=? WHERE id=?').run(await hash(legacy),cfg.GameID);check.game_token=legacy;
 const request={customer_id:cid,name:'ignored',existing_game_id:cfg.GameID,bundle_id:'com.test.game'};
 const updated=(await call(env,'/api/admin/games',request)).data;
 assert((await call(env,'/api/v1/check',check,{auth:false})).data.allowed);assert((await call(env,'/api/v1/check',{...check,game_token:updated.GameToken},{auth:false})).data.allowed);
 await call(env,`/api/admin/games/${cfg.GameID}/rotate`,{});
 const refreshed=(await call(env,'/api/admin/games',request)).data;assert.notEqual(refreshed.GameToken,updated.GameToken);
 assert(!(await call(env,'/api/v1/check',check,{auth:false})).data.allowed);assert(!(await call(env,'/api/v1/check',{...check,game_token:updated.GameToken},{auth:false})).data.allowed);
 assert((await call(env,'/api/v1/check',{...check,game_token:refreshed.GameToken},{auth:false})).data.allowed);
});

test('concurrent updates do not create extra games/configs; another customer cannot select that Game ID',async()=>{
 const env=setup(),{cid,cfg}=await seed(env),update={customer_id:cid,name:'ignored',existing_game_id:cfg.GameID,bundle_id:'com.test.game',version:'3.0',build:'30'};
 const replies=await Promise.all(Array.from({length:30},()=>call(env,'/api/admin/games',update)));
 assert(replies.every(r=>r.status===200&&r.data.GameID===cfg.GameID&&r.data.GameToken===cfg.GameToken));
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM games').get().n,1);assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM game_configs').get().n,1);
 const other=(await call(env,'/api/admin/customers',{name:'Other'})).data.id;
 assert.equal((await call(env,'/api/admin/games',{...update,customer_id:other})).status,404);
});

test('dedicated update route cannot create a game; draft cleanup refuses configured games',async()=>{
 const env=setup(),{cid,cfg}=await seed(env),body={customer_id:cid,name:'ignored',bundle_id:'com.test.game'};
 assert.equal((await call(env,`/api/admin/games/${'f'.repeat(24)}/configuration`,body)).status,404);
 const r=await call(env,`/api/admin/games/${cfg.GameID}/configuration`,body);assert.equal(r.data.GameID,cfg.GameID);assert.equal(r.data.Registration.created_game,false);
 const row=env.DB.raw.prepare('SELECT * FROM games WHERE id=?').get(cfg.GameID);
 assert.equal((await call(env,`/api/admin/games/${cfg.GameID}/discard-draft`,{expected_created_at:row.created_at})).status,409);
 const orphan='e'.repeat(24);env.DB.raw.prepare('INSERT INTO games VALUES(?,?,?,?,?,?,?)').run(orphan,cid,'Unconfigured draft','com.test.game','unused',1,Math.floor(Date.now()/1000));
 assert.equal((await call(env,`/api/admin/games/${orphan}/discard-draft`,{expected_created_at:Math.floor(Date.now()/1000)-1})).status,409);
 const timestamp=env.DB.raw.prepare('SELECT created_at FROM games WHERE id=?').get(orphan).created_at;
 assert.equal((await call(env,`/api/admin/games/${orphan}/discard-draft`,{expected_created_at:timestamp})).status,200);
 assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM games').get().n,1);
});
