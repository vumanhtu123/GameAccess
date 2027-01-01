import test from 'node:test';
import assert from 'node:assert/strict';
import worker from '../worker/index.js';
import {D1} from './d1.mjs';
const origin='https://rate-test.example',gid='a'.repeat(24),cid='b'.repeat(24);
function setup(limit=3){return {DB:new D1(),GAC_CHECK_RATE_LIMIT:limit,GAC_CHECK_CACHE_SECONDS:0};}
async function check(env,{ip='203.0.113.10',game=gid,token='fixture-token',extra={}}={}) {
 const headers={'Content-Type':'application/json',...extra};if(ip!==null)headers['CF-Connecting-IP']=ip;
 return worker.fetch(new Request(origin+'/api/v1/check',{method:'POST',headers,body:JSON.stringify({customer_id:cid,game_id:game,bundle_id:'vn.test.game',game_token:token})}),env);
}
test('quota is shared by IP + Game ID, not token; response 429 includes retry guidance',async()=>{
 const env=setup();for(let n=0;n<3;n++)assert.equal((await check(env,{token:'fixture-'+n})).status,200);
 const denied=await check(env);assert.equal(denied.status,429);const body=await denied.json();assert.equal(body.allowed,false);assert.equal(body.reason,'rate_limited');assert(body.retry_after>=1&&body.retry_after<=60);assert.equal(denied.headers.get('Retry-After'),String(body.retry_after));
 assert.equal((await check(env,{ip:'203.0.113.11'})).status,200);
 assert.equal((await check(env,{game:'c'.repeat(24)})).status,200);
 assert.equal(env.DB.raw.prepare('SELECT MAX(hits) AS n FROM check_rate_limits').get().n,3);
});
test('atomic quota survives fresh Worker/isolate state and concurrent requests',async()=>{
 const env=setup(5),copies=Array.from({length:4},()=>({...env,DB:{prepare:env.DB.prepare.bind(env.DB)}}));
 const responses=await Promise.all(Array.from({length:20},(_,i)=>check(copies[i%copies.length])));
 assert.equal(responses.filter(r=>r.status===200).length,5);assert.equal(responses.filter(r=>r.status===429).length,15);
 assert.equal(env.DB.raw.prepare('SELECT hits FROM check_rate_limits').get().hits,5);
});
test('forwarded spoof headers do not reset quota; IPv6 spellings canonicalize',async()=>{
 const env=setup(1);assert.equal((await check(env,{ip:'2001:db8::1'})).status,200);
 assert.equal((await check(env,{ip:'2001:0DB8:0:0:0:0:0:1',extra:{'X-Forwarded-For':'198.51.100.99'}})).status,429);
 const absent=setup(1);assert.equal((await check(absent,{ip:null})).status,200);assert.equal((await check(absent,{ip:null,extra:{'X-Forwarded-For':'198.51.100.45'}})).status,429);
});
test('next fixed window restores quota; storage contains no raw IP/game token and old rows are cleaned',async()=>{
 const env=setup(1),clock=Date.now;try{
  Date.now=()=>1800000000*1000;assert.equal((await check(env)).status,200);assert.equal((await check(env)).status,429);
  const rows=JSON.stringify(env.DB.raw.prepare('SELECT * FROM check_rate_limits').all());assert(!rows.includes('203.0.113.10'));assert(!rows.includes('fixture-token'));assert(!rows.includes(gid));
  Date.now=()=>1800000060*1000;assert.equal((await check(env)).status,200);
  Date.now=()=>1800000300*1000;await check(env,{game:'d'.repeat(24)});
  assert.equal(env.DB.raw.prepare('SELECT COUNT(*) AS n FROM check_rate_limits WHERE expires_at<=?').get(1800000300).n,0);
 }finally{Date.now=clock;}
});
test('missing limiter storage fails closed with retryable 503, not granted access',async()=>{
 const env=setup();env.DB.raw.exec('DROP TABLE check_rate_limits');const result=await check(env);assert.equal(result.status,503);assert.equal(result.headers.get('Retry-After'),'1');
});
test('management authentication remains separate from public check quota',async()=>{
 const env=setup(1);env.GAC_ADMIN_KEY='fixture-admin-credential-at-least-24';await check(env);await check(env);
 const response=await worker.fetch(new Request(origin+'/api/admin/studio/state',{headers:{Authorization:'Bearer '+env.GAC_ADMIN_KEY}}),env);
 assert.equal(response.status,200);
});
