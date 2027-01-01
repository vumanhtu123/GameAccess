import {createServer} from 'node:http';
import {mkdirSync} from 'node:fs';
import worker from '../worker/index.js';
import {D1} from '../tests/d1.mjs';
mkdirSync(new URL('../.local/',import.meta.url),{recursive:true});
const env={DB:new D1(new URL('../.local/preview.sqlite3',import.meta.url).pathname),GAC_ADMIN_KEY:'local-preview-admin-key-test-only',GAC_GAME_CONFIG_KEY:'local-preview-config-key-only-0123456789-abcdefghijklmnopqrstuvwxyz',GAC_PUBLIC_ORIGIN:'http://127.0.0.1:8792',GAC_DEMO_MODE:'1'};
const server=createServer(async(req,res)=>{try{const headers=new Headers();for(const [name,value] of Object.entries(req.headers)){if(!name.startsWith('oai-authenticated-user-')&&value)headers.set(name,String(value));}headers.set('CF-Connecting-IP',req.socket.remoteAddress||'');const parts=[];for await(const part of req){parts.push(part);if(parts.reduce((s,p)=>s+p.length,0)>131072)throw Error('Body too big');}const request=new Request(env.GAC_PUBLIC_ORIGIN+req.url,{method:req.method,headers,...(parts.length?{body:Buffer.concat(parts)}:{})});const response=await worker.fetch(request,env);res.writeHead(response.status,Object.fromEntries(response.headers));res.end(Buffer.from(await response.arrayBuffer()));}catch{res.writeHead(500);res.end('Preview error');}});
server.listen(8792,'127.0.0.1',()=>console.log('Local: http://127.0.0.1:8792'));
