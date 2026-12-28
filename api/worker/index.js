import { ASSETS } from './assets.js';

const jsonHeaders = {'Content-Type':'application/json; charset=utf-8','Cache-Control':'no-store','X-Content-Type-Options':'nosniff','X-Frame-Options':'DENY','Referrer-Policy':'no-referrer','Strict-Transport-Security':'max-age=31536000','Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'"};
const reply=(status,value,mime)=>new Response(mime?value:JSON.stringify(value),{status,headers:{...jsonHeaders,...(mime?{'Content-Type':mime}:{})}});
const fail=(status,message)=>{throw Object.assign(new Error(message),{status});};
const epoch=()=>Math.floor(Date.now()/1000);
const CHECK_VERSION='on-open-v3';
const localCaches=new WeakMap();
const CACHE_LIMIT=2048, MISS_LIMIT=256;
function cacheState(db){let s=localCaches.get(db);if(!s){s={entries:new Map(),pending:new Map()};localCaches.set(db,s);}return s;}
function cacheSeconds(env){const n=Number(env.GAC_CHECK_CACHE_SECONDS??10);return Number.isFinite(n)?Math.min(30,Math.max(0,n)):10;}
function remember(state,key,entry){state.entries.delete(key);state.entries.set(key,entry);while(state.entries.size>CACHE_LIMIT)state.entries.delete(state.entries.keys().next().value);}
function decision(row){const now=Date.now()/1000;const result={allowed:false,reason:'invalid_credentials',server_time:Math.floor(now),lease_seconds:0,retry_after:60};if(!row)return result;result.expires_at=row.expires_at;
 if(row.locked)result.reason='customer_locked';else if(!row.enabled)result.reason='game_disabled';else if(row.expires_at<=now)result.reason='expired';else Object.assign(result,{allowed:true,reason:'active',lease_seconds:Math.min(180,row.expires_at-now)});return result;}
function validEntry(entry,now){return entry&&Number.isFinite(entry.until)&&entry.until>now&&entry.row&&Number.isFinite(entry.row.expires_at)&&[0,1].includes(entry.row.locked)&&[0,1].includes(entry.row.enabled);}
async function checkedRow(env,data,origin,ctx){
 const db=env.DB;const [cid,gid,bundle,credential]=['customer_id','game_id','bundle_id','game_token'].map(k=>field(data,k));
 if(!/^[0-9a-f]{24}$/.test(cid)||!/^[0-9a-f]{24}$/.test(gid))return {row:null,cache:'invalid'};
 const credentialHash=await hash(credential),key=await hash(JSON.stringify([cid,gid,bundle,credentialHash]));
 const ttl=cacheSeconds(env),state=cacheState(db),now=Date.now(),cached=state.entries.get(key);
 if(ttl>0&&validEntry(cached,now)){remember(state,key,cached);return {row:cached.row,cache:'memory'};}
 state.entries.delete(key);
 if(state.pending.has(key))return {...await state.pending.get(key),cache:'coalesced'};
 if(state.pending.size>=MISS_LIMIT)fail(503,'Máy chủ đang bận, vui lòng thử lại.');
 const generation=state.generation??0;
 const task=(async()=>{
  const started=Date.now();let edge;
  const cacheKey=new Request(origin+'/__gac_internal_cache/'+CHECK_VERSION+'/'+key);
  if(ttl>0){try{edge=globalThis.caches?.default;const hit=await edge?.match(cacheKey);if(hit){const entry=await hit.json();if(validEntry(entry,Date.now())&&entry.until<=started+ttl*1000){if(generation===(state.generation??0))remember(state,key,entry);return {row:entry.row,cache:'edge'};}}}catch{edge=undefined;}}
  const row=await stmt(db,'SELECT g.bundle_id,g.token_hash,g.enabled,c.expires_at,c.locked,b.token_hash AS config_token_hash FROM games g JOIN customers c ON c.id=g.customer_id LEFT JOIN game_configs b ON b.game_id=g.id AND b.bundle_id=? WHERE g.id=? AND c.id=?',bundle,gid,cid).first();
  if(!row||!((row.bundle_id===bundle&&equal(row.token_hash,credentialHash))||equal(row.config_token_hash,credentialHash)))return {row:null,cache:'db'};
  const safeRow={expires_at:row.expires_at,locked:row.locked,enabled:row.enabled};
  const until=Math.min(started+ttl*1000,row.expires_at*1000>started?row.expires_at*1000:Infinity);
  const entry={until,row:safeRow};
  if(ttl>0&&validEntry(entry,Date.now())&&generation===(state.generation??0)){
   remember(state,key,entry);
   if(edge){const seconds=Math.floor((until-Date.now())/1000);if(seconds>=1){const save=edge.put(cacheKey,new Response(JSON.stringify(entry),{headers:{'Content-Type':'application/json','Cache-Control':'public, max-age='+seconds}})).catch(()=>{});if(ctx?.waitUntil)ctx.waitUntil(save);else await save;}}
  }
  return {row:safeRow,cache:'db'};
 })();
 state.pending.set(key,task);try{return await task;}finally{if(state.pending.get(key)===task)state.pending.delete(key);}
}
function invalidateLocal(db){const state=cacheState(db);state.entries.clear();state.pending.clear();state.generation=(state.generation??0)+1;}
const field=(data,key,max=256)=>{const value=data[key];if(typeof value!=='string'||!value.trim()||value.length>max)fail(400,'Trường không hợp lệ: '+key);return value.trim();};
export const hash=async text=>Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',new TextEncoder().encode(text))),b=>b.toString(16).padStart(2,'0')).join('');
function equal(a,b){if(typeof a!=='string'||typeof b!=='string'||a.length!==b.length)return false;let difference=0;for(let i=0;i<a.length;i++)difference|=a.charCodeAt(i)^b.charCodeAt(i);return difference===0;}
const id=()=>crypto.randomUUID().replaceAll('-','').slice(0,24);
const token=()=>Array.from(crypto.getRandomValues(new Uint8Array(32)),b=>b.toString(16).padStart(2,'0')).join('');
export function nextMonth(ts){const d=new Date(ts*1000),year=d.getUTCFullYear()+(d.getUTCMonth()===11?1:0),month=(d.getUTCMonth()+1)%12;const days=new Date(Date.UTC(year,month+1,0)).getUTCDate();return Math.floor(Date.UTC(year,month,Math.min(d.getUTCDate(),days),d.getUTCHours(),d.getUTCMinutes(),d.getUTCSeconds())/1000);}
function stmt(db,sql,...params){return db.prepare(sql).bind(...params);}
function audit(db,action,cid=null,gid=null,detail=''){return stmt(db,'INSERT INTO audit(at,action,customer_id,game_id,detail) VALUES(?,?,?,?,?)',epoch(),action,cid,gid,detail);}
async function authorized(request,env){if(!env.GAC_ADMIN_KEY||env.GAC_ADMIN_KEY.length<24)fail(503,'Chưa cấu hình quyền quản trị');const value=request.headers.get('Authorization')||'';if(!value.startsWith('Bearer ')||!equal(await hash(value.slice(7)),await hash(env.GAC_ADMIN_KEY)))fail(401,'Vui lòng đăng nhập quản trị');}
function sameOrigin(request,env){const expected=env.GAC_PUBLIC_ORIGIN||new URL(request.url).origin;if(request.headers.get('Origin')!==expected||request.headers.get('X-CSRF-Token')!=='same-origin')fail(403,'Origin hoặc yêu cầu quản trị không hợp lệ');}
async function body(request,max=16384){if(!request.headers.get('Content-Type')?.toLowerCase().startsWith('application/json'))fail(415,'Yêu cầu application/json');if(Number(request.headers.get('Content-Length'))>max)fail(413,'Yêu cầu quá lớn');
 const reader=request.body?.getReader(),chunks=[];let size=0;
 if(reader){for(;;){const part=await reader.read();if(part.done)break;size+=part.value.byteLength;if(size>max){await reader.cancel();fail(413,'Yêu cầu quá lớn');}chunks.push(part.value);}}
 const bytes=new Uint8Array(size);let offset=0;for(const chunk of chunks){bytes.set(chunk,offset);offset+=chunk.length;}const text=new TextDecoder().decode(bytes);try{const data=JSON.parse(text);if(!data||Array.isArray(data)||typeof data!=='object')throw Error();return data;}catch{fail(400,'JSON không hợp lệ');}}
function config(env,origin,cid,gid,bundle,credential){return {APIBaseURL:env.GAC_PUBLIC_ORIGIN||origin,CustomerID:cid,GameID:gid,BundleID:bundle,GameToken:credential,SupportText:'Vui lòng liên hệ nhà cung cấp để gia hạn.'};}
async function stableGameToken(env,gid,bundle,generation){
 if(typeof env.GAC_GAME_CONFIG_KEY!=='string'||env.GAC_GAME_CONFIG_KEY.length<32)fail(503,'Chưa cấu hình khóa cấp cấu hình game ổn định.');
 const encoder=new TextEncoder();const key=await crypto.subtle.importKey('raw',encoder.encode(env.GAC_GAME_CONFIG_KEY),{name:'HMAC',hash:'SHA-256'},false,['sign']);
 const bytes=await crypto.subtle.sign('HMAC',key,encoder.encode(JSON.stringify(['GameAccessConfig-v1',gid,bundle,generation])));
 return Array.from(new Uint8Array(bytes),b=>b.toString(16).padStart(2,'0')).join('');
}
function optionalText(data,key,max=100){if(data[key]===undefined)return '';if(typeof data[key]!=='string'||data[key].length>max)fail(400,'Trường không hợp lệ: '+key);return data[key].trim();}
async function registerGame(db,env,origin,data){
 const cid=field(data,'customer_id',24),name=field(data,'name',120),bundle=field(data,'bundle_id',255);
 if(!/^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$/.test(bundle))fail(400,'Bundle ID không hợp lệ');
 if(!await stmt(db,'SELECT 1 FROM customers WHERE id=?',cid).first())fail(404,'Không tìm thấy khách hàng');
 const existing=optionalText(data,'existing_game_id',24),version=optionalText(data,'version'),build=optionalText(data,'build');
 let row;if(existing){row=await stmt(db,'SELECT g.*,COALESCE(m.token_generation,0) AS token_generation FROM games g LEFT JOIN game_metadata m ON m.game_id=g.id WHERE g.id=? AND g.customer_id=?',existing,cid).first();if(!row)fail(404,'Game đã chọn không thuộc khách hàng này.');}
 const gid=row?.id||id(),generation=row?.token_generation||0,credential=await stableGameToken(env,gid,bundle,generation),credentialHash=await hash(credential);
 const commands=[];
 if(!row)commands.push(stmt(db,'INSERT INTO games(id,customer_id,name,bundle_id,token_hash,enabled,created_at) VALUES(?,?,?,?,?,1,?)',gid,cid,name,bundle,credentialHash,epoch()));
 commands.push(stmt(db,`INSERT INTO game_configs(game_id,bundle_id,token_hash)
 SELECT ?,?,? WHERE COALESCE((SELECT token_generation FROM game_metadata WHERE game_id=?),0)=?
 ON CONFLICT(game_id,bundle_id) DO UPDATE SET token_hash=excluded.token_hash`,gid,bundle,credentialHash,gid,generation));
 commands.push(stmt(db,`INSERT INTO game_metadata(game_id,token_generation,latest_version,latest_build,updated_at) VALUES(?,0,?,?,?)
 ON CONFLICT(game_id) DO UPDATE SET latest_version=excluded.latest_version,latest_build=excluded.latest_build,updated_at=excluded.updated_at`,gid,version,build,epoch()));
 commands.push(audit(db,row?'game_update_registered':'game_created',cid,gid,version+' ('+build+') · '+bundle));
 const results=await db.batch(commands);
 if(!results[row?0:1].meta?.changes)fail(409,'Cấu hình game vừa được xoay khóa. Vui lòng xuất lại.');
 return {...config(env,origin,cid,gid,bundle,credential),Registration:{created_game:!row,game_name:row?.name||name,version,build}};
}

async function snapshot(db,demo){const [customers,games,events]=await db.batch([
 stmt(db,'SELECT * FROM customers ORDER BY created_at DESC,id'),
 stmt(db,`SELECT g.id,g.customer_id,g.name,g.bundle_id,g.enabled,g.created_at,p.last_seen_at,p.last_reason,p.last_allowed,p.checks_count,m.latest_version,m.latest_build,m.updated_at
 FROM games g LEFT JOIN game_presence p ON p.game_id=g.id LEFT JOIN game_metadata m ON m.game_id=g.id ORDER BY g.created_at DESC,g.id`),
 stmt(db,'SELECT * FROM audit ORDER BY id DESC LIMIT 100')]);return {customers:customers.results,games:games.results,audit:events.results,server_time:epoch(),demo_mode:demo,telemetry_mode:'historical_only',check_cache_seconds:10};}

async function customerAction(db,cid,action,demo){const row=await stmt(db,'SELECT * FROM customers WHERE id=?',cid).first();if(!row)fail(404,'Không tìm thấy khách hàng');const now=epoch();let update;
 if(action==='renew')update=stmt(db,'UPDATE customers SET expires_at=?,locked=0 WHERE id=?',nextMonth(now),cid);
 else if(action==='lock')update=stmt(db,'UPDATE customers SET locked=1 WHERE id=?',cid);
 else if(action==='unlock'){if(row.expires_at<=now)fail(400,'Khách đã hết hạn. Hãy chọn Gia hạn 1 tháng.');update=stmt(db,'UPDATE customers SET locked=0 WHERE id=? AND expires_at>?',cid,now);}
 else if(action==='trial30'&&demo)update=stmt(db,'UPDATE customers SET expires_at=?,locked=0 WHERE id=?',now+30,cid);
 else fail(403,'Thao tác thử chỉ được bật trong chế độ demo');
 await db.batch([update,audit(db,'customer_'+action,cid)]);return stmt(db,'SELECT * FROM customers WHERE id=?',cid).first();}

const IMPORT_COLUMNS={customers:['id','name','expires_at','locked','created_at'],games:['id','customer_id','name','bundle_id','token_hash','enabled','created_at'],audit:['id','at','action','customer_id','game_id','detail'],game_presence:['game_id','last_seen_at','last_reason','last_allowed']};
async function importInitial(db,data){if(data.format_version!==1||!data.tables)fail(400,'Định dạng dữ liệu chuyển máy chủ không hợp lệ');const [a,b]=await db.batch([stmt(db,'SELECT COUNT(*) AS n FROM customers'),stmt(db,"SELECT COUNT(*) AS n FROM metadata WHERE key='initial_import'")]);if(a.results[0].n||b.results[0].n)fail(409,'Máy chủ đã có dữ liệu; không ghi đè');const commands=[stmt(db,"INSERT INTO metadata(key,value) VALUES('initial_import',?)",String(epoch()))];const counts={};
 for(const [table,columns] of Object.entries(IMPORT_COLUMNS)){const rows=data.tables[table];if(!Array.isArray(rows)||rows.length>10000)fail(400,'Bảng chuyển dữ liệu không hợp lệ: '+table);counts[table]=rows.length;for(const row of rows){const values=columns.map(c=>{if(!(c in row))fail(400,'Thiếu trường nhập dữ liệu');const v=row[c];if(v!==null&&typeof v!=='string'&&typeof v!=='number')fail(400,'Giá trị nhập dữ liệu không hợp lệ');return v;});commands.push(stmt(db,`INSERT INTO ${table}(${columns.join(',')}) VALUES(${columns.map(()=>'?').join(',')})`,...values));}}
 if(commands.length>500)fail(413,'Bản nhập quá lớn cho quy trình chuyển ban đầu');await db.batch(commands);return {ok:true,imported:counts};}

async function handle(request,env,ctx){const u=new URL(request.url),path=u.pathname,db=env.DB;if(!db)fail(503,'Chưa cấu hình cơ sở dữ liệu');
 if(request.method==='GET'&&ASSETS[path]){const a=ASSETS[path];return reply(200,a.content,a.mime);}
 if(path==='/healthz'&&request.method==='GET'){await stmt(db,'SELECT COUNT(*) AS n FROM metadata').first();return reply(200,{ok:true,storage:'durable'});}
 if(path==='/api/v1/check'&&request.method==='POST'){const result=await checkedRow(env,await body(request),u.origin,ctx);const response=reply(200,decision(result.row));response.headers.set('X-GameAccess-Cache',result.cache);response.headers.set('X-GameAccess-Version',CHECK_VERSION);return response;}
 if(!path.startsWith('/api/admin/'))return reply(404,{error:'Không tìm thấy'});
 await authorized(request,env);
 if(request.method==='GET'){
  if(path==='/api/admin/session')return reply(200,{csrf:'same-origin'});
  if(path==='/api/admin/state')return reply(200,await snapshot(db,env.GAC_DEMO_MODE==='1'));
  return reply(404,{error:'Không tìm thấy'});
 }
 if(request.method!=='POST')return reply(405,{error:'Phương thức không hợp lệ'});
 sameOrigin(request,env);const data=await body(request,path.endsWith('/import-initial')?131072:16384);
 // Local invalidation is immediate; other isolates/data centers expire within the bounded TTL.
 invalidateLocal(db);
 if(path==='/api/admin/login')return reply(200,{csrf:'same-origin'});
 if(path==='/api/admin/logout')return reply(200,{ok:true});
 if(path==='/api/admin/import-initial')return reply(201,await importInitial(db,data));
 if(path==='/api/admin/customers'){const cid=id(),name=field(data,'name',120);await db.batch([stmt(db,'INSERT INTO customers VALUES(?,?,0,1,?)',cid,name,epoch()),audit(db,'customer_created',cid,null,name)]);return reply(201,{id:cid});}
 const customer=path.match(/^\/api\/admin\/customers\/([0-9a-f]{24})\/(renew|lock|unlock|trial30)$/);
 if(customer)return reply(200,await customerAction(db,customer[1],customer[2],env.GAC_DEMO_MODE==='1'));
 const updateConfig=path.match(/^\/api\/admin\/games\/([0-9a-f]{24})\/configuration$/);
 if(updateConfig){if(data.existing_game_id&&data.existing_game_id!==updateConfig[1])fail(400,'Game ID không khớp đường dẫn cập nhật.');return reply(200,await registerGame(db,env,u.origin,{...data,existing_game_id:updateConfig[1]}));}
 const discard=path.match(/^\/api\/admin\/games\/([0-9a-f]{24})\/discard-draft$/);
 if(discard){const gid=discard[1],row=await stmt(db,'SELECT * FROM games WHERE id=?',gid).first();if(!row)fail(404,'Không tìm thấy game.');
  if(data.expected_created_at!==row.created_at||row.created_at<epoch()-1800)fail(409,'Chỉ dọn bản nháp vừa tạo với đúng thời điểm xác nhận.');
  const removed=await stmt(db,`DELETE FROM games WHERE id=? AND created_at=? AND NOT EXISTS(SELECT 1 FROM game_configs WHERE game_id=?) AND NOT EXISTS(SELECT 1 FROM game_metadata WHERE game_id=?) AND NOT EXISTS(SELECT 1 FROM game_presence WHERE game_id=?)`,gid,row.created_at,gid,gid,gid).run();
  if(!removed.meta?.changes)fail(409,'Game đã có cấu hình hoặc dữ liệu sử dụng; không phải bản nháp.');
  await audit(db,'game_draft_discarded',row.customer_id,gid,'Dọn bản nháp không có cấu hình').run();return reply(200,{ok:true});
 }
 if(path==='/api/admin/games'){
  return reply(data.existing_game_id?200:201,await registerGame(db,env,u.origin,data));
 }
 const game=path.match(/^\/api\/admin\/games\/([0-9a-f]{24})\/(rotate|enable|disable)$/);
 if(game){const [gid,action]=game.slice(1),row=await stmt(db,'SELECT * FROM games WHERE id=?',gid).first();if(!row)fail(404,'Không tìm thấy game');const credential=action==='rotate'?token():null;
  const changes=[action==='rotate'?stmt(db,'UPDATE games SET token_hash=? WHERE id=?',await hash(credential),gid):stmt(db,'UPDATE games SET enabled=? WHERE id=?',Number(action==='enable'),gid)];
  if(action==='rotate')changes.push(stmt(db,'DELETE FROM game_configs WHERE game_id=?',gid),stmt(db,`INSERT INTO game_metadata(game_id,token_generation) VALUES(?,1) ON CONFLICT(game_id) DO UPDATE SET token_generation=token_generation+1`,gid));
  await db.batch([...changes,audit(db,'game_'+action,row.customer_id,gid)]);
  return reply(200,credential?config(env,u.origin,row.customer_id,gid,row.bundle_id,credential):{ok:true});
 }
 return reply(404,{error:'Không tìm thấy'});
}
export default {async fetch(request,env,ctx){try{return await handle(request,env,ctx);}catch(error){if(!error.status)console.error('GameAccess request failed:',error.name);const license=new URL(request.url).pathname==='/api/v1/check';const status=error.status||(license?503:500);const response=reply(status,{error:error.status?error.message:'Lỗi máy chủ; vui lòng thử lại'});if(status===503)response.headers.set('Retry-After','1');return response;}}};
