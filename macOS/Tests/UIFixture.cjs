'use strict';
const http=require('node:http'),fs=require('node:fs'),path=require('node:path');
const web=path.resolve(__dirname,'../GameAccessStudio/RemoteWeb');
const clone=v=>JSON.parse(JSON.stringify(v));
function initialState(){
 const now=Math.floor(Date.now()/1000),warning='SDK version issue. Starting April 2027, iOS apps must use the iOS 27 SDK. (90725)';
 const games=[['Chiến Dịch Huyền Thoại','com.example.cdht',false,90],['JX2 Mobile','com.example.jx2',false,62],['AvatarStar VN','com.example.avatar',true,45],['eCasper Sale Dev','com.example.sale',false,5],['Game có tên rất dài để kiểm tra giao diện trên điện thoại nhỏ','com.example.very.long.bundle.identifier',false,27],['Game đang chuẩn bị','com.example.draft',false,0]].map(([name,bundleID,locked,days],i)=>({id:'fixture-game-'+i,name,bundleID,locked,managed:i!==3,draft:i===5,pending:false,canUnlock:i!==5,status:i===5?'Bản nháp':locked?'Đang khóa':i===3?'Chỉ ký IPA':'Đang mở',version:i===5?'':'1.1.19',build:i===5?'':'6440',builtAt:i===5?0:now-(90-days)*86400,expiresAt:days?now+days*86400:0,outputPath:i===5?'':'/Users/demo/Downloads/GameAccess/Game-signed.ipa'}));
 return {version:'0.9.6',uiRevision:19,csrf:'fixture-csrf-only',formID:'fixture-form',webURL:'https://demo.tailfixture.ts.net:8443',busy:false,readingIPA:false,readingProfile:false,checkingBackend:false,restoringDraft:false,refreshingIdentities:false,refreshingProfiles:false,loadingCredentials:false,status:'Sẵn sàng',error:'',apiReady:true,credentialStatus:'Đã kết nối Keychain.',games,logs:['Đang chuẩn bị bản sao đầu vào…','Ký bằng iOS App Signer…','Kiểm tra độc lập IPA đã ký…','Đã lưu bản ký thành công trên Mac.'],identities:['Fixture Distribution Certificate'],profiles:[{path:'/Users/demo/Downloads/profile.mobileprovision',name:'App Store Distribution',bundleID:'com.example.cdht'}],connection:{origin:'https://api.example.com'},cleanup:{blocked:false,working:false,message:''},service:{mode:'background',loginStatus:'enabled',loginMessage:'',mainWindowVisible:false,signing:{stable:true,name:'GameAccess Studio Local Signing'}},transporter:{installed:true,controlReady:true,connectionSaved:true,loadingConnection:false,connectionStatus:'Đã xác thực Apple qua lượt Verify thành công trong phiên này.',message:'Verify trước, Upload sau khi xác nhận riêng.'},form:{gameID:'fixture-game-0',name:'Chiến Dịch Huyền Thoại',inputPath:'/Users/demo/Downloads/Game.ipa',identity:'Fixture Distribution Certificate',profile:'/Users/demo/Downloads/profile.mobileprovision',bundleID:'com.example.cdht',version:'1.1.19',build:'6440',displayName:'',entitlements:'',ignorePlugIns:false,noGetTaskAllow:true,outputDirectory:'/Users/demo/Downloads/GameAccess',outputFileName:'Game-signed.ipa',inject:true,manage:true,files:[]},review:{id:'fixture-review',gameID:'fixture-game-0',name:'Chiến Dịch Huyền Thoại',fileName:'Game-signed.ipa',version:'1.1.19',build:'6440',bundleID:'com.example.cdht',sha256:'a'.repeat(64),bytes:24698213,reviewedAt:now,state:'verified',message:'Verify thành công, có cảnh báo.',current:true,canVerify:true,canDeliver:true,verification:{id:'fixture-verification',state:'passed',summary:'Verify thành công, có cảnh báo.',errors:[],warnings:[warning,'server_warning :','code : 90725','description : '+warning.replace(' (90725)','')],completedAt:now},deliveryReport:{}},telegram:{ready:true,working:false,downloading:false,phase:'ready',status:'Sẵn sàng tải trực tiếp về Mac.',error:'',connection:'Đã kết nối Telegram.',folder:'/Users/demo/Downloads/GameAccess/Telegram',hasSavedConnection:true,bytesPerSecond:0,files:[{id:'fixture-file',name:'Game_Update_2027.ipa',bytes:2*1024**3}],downloads:[{id:'fixture-download',name:'Game_Update_2027.ipa',bytes:2*1024**3,received:2*1024**3,state:'complete',message:'Đã tải xong trên Mac.'},{id:'fixture-paused',name:'Another_Game.ipa',bytes:1.4*1024**3,received:.7*1024**3,state:'paused',message:'Đã tạm dừng.'}]}};
}
async function createFixtureServer(){
 let state=initialState();const actions=[];
 const server=http.createServer(async(req,res)=>{
  const url=new URL(req.url,'http://127.0.0.1');
  const json=(body,status=200)=>{res.writeHead(status,{'Content-Type':'application/json','Cache-Control':'no-store'});res.end(JSON.stringify(body));};
  if(url.pathname==='/api/state')return json(state);
  if(url.pathname==='/api/files')return json({path:url.searchParams.get('path')||'/Users/demo/Downloads',parent:'/Users/demo',entries:[{name:'IPA & Game',path:'/Users/demo/Downloads/IPA & Game',directory:true,package:false,selectable:false},{name:'Game with a long name for mobile testing.ipa',path:'/Users/demo/Downloads/Game.ipa',directory:false,package:false,selectable:true}]});
  if(url.pathname==='/api/action'){
   let text='';for await(const chunk of req)text+=chunk;
   const body=JSON.parse(text);actions.push(body);
   if(req.headers['x-gameaccess-csrf']!==state.csrf||body.uiRevision!==state.uiRevision)return json({error:'Fixture rejected request'},403);
   if(body.action==='rename')state.games.find(g=>g.id===body.gameID).name=body.name;
   else if(body.action==='delete'){if(!body.confirmed)return json({error:'Missing confirmation'},400);state.games=state.games.filter(g=>g.id!==body.gameID);}
   else if(body.action==='edit'){const g=state.games.find(g=>g.id===body.gameID);state.form={...state.form,gameID:g.id,name:g.name,version:g.version,build:g.build};}
   else if(body.action==='new')state.form={...state.form,gameID:'',name:'',inputPath:'',version:'',build:'',inject:false,manage:false};
   else if(body.action==='lock'||body.action==='unlock'){const g=state.games.find(g=>g.id===body.gameID);g.locked=body.action==='lock';g.status=g.locked?'Đang khóa':'Đang mở';}
   else if(body.action==='sign'){state.form={...state.form,...body.form};state.busy=true;state.signingBatch={state:'running',current:1,completed:0,builds:['100','101','102','103','104'],message:'Đang ký 1/5 · Build 100'};state.status=state.signingBatch.message;}
   else if(body.action==='select_input')state.form.inputPath=body.path;
   else if(body.action==='select_profile')state.form.profile=body.path;
   else if(body.action==='telegram_select_ipa')state.telegram.selection={id:'fixture-send-selection',name:'Chosen IPA.ipa',path:body.path,bytes:123456,version:'2.5.0',build:'104',sha256:'b'.repeat(64)};
   else if(body.action==='telegram_resolve_recipient')state.telegram.recipient={id:'fixture-send-recipient',username:body.username,title:'Fixture Recipient'};
   else if(body.action==='telegram_send_ipa'){
    if(!body.confirmed||body.selectionID!==state.telegram.selection?.id||body.sha256!==state.telegram.selection?.sha256||body.recipientID!==state.telegram.recipient?.id||body.username!==state.telegram.recipient?.username)return json({error:'Selection or recipient changed'},400);
    state.telegram.uploads=[{id:'fixture-upload',name:state.telegram.selection.name,bytes:123456,transferred:123456,state:'sent',message:'Telegram đã xác nhận gửi IPA.',username:body.username,recipient:'Fixture Recipient'}];
   }
   else if(body.action==='verify_delivery_batch'){
    const b=state.deliveryBatch;if(!body.confirmed||body.batchID!==b.id||body.gameID!==b.gameID)return json({error:'Wrong batch'},400);
    for(const i of b.items)if(i.state!=='delivery_requested'){i.sharedVerify=!i.needsVerify;i.needsVerify=false;i.canDeliver=true;i.state=i.sharedVerify?'ready':'verified';}b.sharedVerified=true;
    b.canVerify=false;b.verifyCount=0;b.deliverCount=b.items.filter(i=>i.canDeliver).length;b.canDeliver=!!b.deliverCount;
   }
   else if(body.action==='deliver_delivery_batch'){
    const b=state.deliveryBatch;const expected=b.items.filter(i=>i.canDeliver).map(i=>({reviewID:i.id,verificationID:i.verificationID,sha256:i.sha256}));
    if(!body.confirmed||!body.warningsAccepted||body.batchID!==b.id||JSON.stringify(expected)!==JSON.stringify(body.manifest))return json({error:'Wrong manifest'},400);
    for(const i of b.items)if(i.canDeliver){i.canDeliver=false;i.state='delivery_requested';}
    b.uploaded=b.items.filter(i=>i.state==='delivery_requested').length;b.deliverCount=0;b.canDeliver=false;
   }
   else if(body.action==='deliver_review'){
    if(!body.confirmed||!body.warningsAccepted||body.reviewID!==state.review.id||body.verificationID!==state.review.verification.id||body.sha256!==state.review.sha256)return json({error:'Missing upload acknowledgement'},400);
    state.review.state='delivery_requested';state.review.canDeliver=false;
   }
   return json(state);
  }
  const name=url.pathname==='/'?'index.html':url.pathname.slice(1);
  if(!['index.html','app.js','loading.js','review-status.js','style.css'].includes(name)){res.writeHead(404);res.end();return;}
  const type=name.endsWith('.css')?'text/css':name.endsWith('.js')?'application/javascript':'text/html';
  res.writeHead(200,{'Content-Type':type,'Cache-Control':'no-store','Content-Security-Policy':"default-src 'self'; script-src 'self'; style-src 'self'; img-src 'self' data:; frame-ancestors 'none'; form-action 'self'; base-uri 'none'"});
  res.end(fs.readFileSync(path.join(web,name),'utf8').replaceAll('{{APP_VERSION}}','0.9.6'));
 });
 await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
 return {base:'http://127.0.0.1:'+server.address().port,actions,get state(){return state;},reset(){state=initialState();actions.length=0;},setState(value){state=value;},close(){return new Promise(resolve=>server.close(resolve));}};
}
module.exports={createFixtureServer,initialState};
if(require.main===module)createFixtureServer().then(f=>console.log('UI fixture:',f.base));
