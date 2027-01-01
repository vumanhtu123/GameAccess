'use strict';
const $=id=>document.getElementById(id);
let batchDialog=null,lastDeliveryBatchSignature='',telegramSendDialog=null;
let current=null,dirty=false,sending=false,polling=false,pollTimer=null,browserKind='input',browserParent='',browserPath='',renameID='',fileItems=[],lastGamesSignature='',reviewInDialogID='',deliverInDialog=null,deleteGameID='';
const fields=['name','displayName','version','build','identity','entitlements','outputDirectory','outputFileName'];
const loading=GameAccessLoading;
const uiRevision=Number(document.documentElement.dataset.uiRevision);
const embeddedVersion=document.documentElement.dataset.appVersion||'';
const pageVersion=/^[0-9]+(?:\.[0-9]+)+$/.test(embeddedVersion)?embeddedVersion:'';
let reloadRequired=false,reloadTriggered=false;
let errorKind="";
function showReloadRequired(){reloadRequired=true;$('reload-notice').hidden=false;}
$('reload-web').addEventListener('click',()=>location.reload());
let requestOperation=null,backgroundOperation=null,lastTrigger=null,mutationEpoch=0,connected=false,browserLoading=false,browseSerial=0;
const staticActions={'telegram-recipient-check':'telegram_resolve_recipient','confirm-telegram-send':'telegram_send_ipa','batch-prepare':'prepare_delivery_batch','batch-verify':'verify_delivery_batch','batch-deliver':'deliver_delivery_batch','check-upload-status':'check_upload_status','apple-save':'apple_connection_save','service-login':'background_login','connection-save':'settings_save','connection-check':'settings_verify','telegram-connect':'telegram_connect','telegram-reconnect':'telegram_reconnect','telegram-auth-submit':'telegram_auth','telegram-disconnect':'telegram_disconnect','cleanup-auto':'cleanup_auto','probe-transporter':'transporter_probe',new:'new',reset:'new',sync:'sync',refresh:'refresh',sign:'sign','save-name':'save_name','confirm-rename':'rename','confirm-delete':'delete','confirm-handoff':'verify_review','confirm-deliver':'deliver_review','telegram-start':'telegram_link','telegram-refresh':'telegram_saved'};
for(const [id,action]of Object.entries(staticActions))$(id).dataset.opKey=loading.key(action);
document.addEventListener('click',event=>{const target=event.target.closest('button');if(target)lastTrigger={element:target,time:Date.now()};},true);
function textIfChanged(id,text){if($(id).textContent!==text)$(id).textContent=text;}
function rememberButton(e){if(e.dataset.loadingSaved)return;e.dataset.loadingSaved='1';e.dataset.loadingText=e.textContent;e.dataset.loadingDisabled=String(e.disabled);e.dataset.loadingAria=e.getAttribute('aria-label')||'';}
function lockButton(e){if(!e)return;rememberButton(e);e.disabled=true;}
function busyButton(e,label){if(!e)return;rememberButton(e);e.disabled=true;e.textContent=label;e.classList.add('is-loading');e.setAttribute('aria-busy','true');e.setAttribute('aria-label',label);}
function restoreLoadingButtons(){for(const e of document.querySelectorAll('button[data-loading-saved]')){e.textContent=e.dataset.loadingText;e.disabled=e.dataset.loadingDisabled==='true';e.classList.remove('is-loading');e.removeAttribute('aria-busy');if(e.dataset.loadingAria)e.setAttribute('aria-label',e.dataset.loadingAria);else e.removeAttribute('aria-label');delete e.dataset.loadingSaved;delete e.dataset.loadingText;delete e.dataset.loadingDisabled;delete e.dataset.loadingAria;}}
function renderLoading(){
 restoreLoadingButtons();
 renderServiceControls();
 if(current?.telegram)renderTelegramExport(current.telegram);
 $('form-fields').disabled=reloadRequired||!current||!!(current.busy||current.readingIPA||sending);
 renderCleanupControls();
 if(backgroundOperation&&!loading.waiting(backgroundOperation,current))backgroundOperation=null;
 if(!current){for(const e of document.querySelectorAll('button'))if(!e.closest('nav')&&!e.closest('dialog'))lockButton(e);}
 else{
  $('refresh').disabled=!!(current.busy||current.refreshingIdentities||current.refreshingProfiles);
  $('profile').disabled=!!(current.readingProfile||current.refreshingProfiles);
  $('sign').disabled=!!(current.busy||current.readingIPA||current.readingProfile||current.refreshingIdentities||current.refreshingProfiles||current.telegram?.working||current.telegram?.downloading);
  $('confirm-rename').disabled=$('confirm-delete').disabled=!!(current.busy||sending);
  if($('handoff-dialog').open)$('confirm-handoff').disabled=!!(sending||!current.review?.canVerify||current.review.id!==reviewInDialogID);
  if($('deliver-dialog').open)updateDeliverConfirmation();if($('batch-delivery-dialog').open)updateBatchDeliveryConfirmation();
  $('input-wait').hidden=!current.readingIPA;
  $('form-fields').setAttribute('aria-busy',String(!!(current.readingIPA||current.busy)));
  $('games').setAttribute('aria-busy',String(!!current.busy));
  if(current.readingIPA)for(const e of document.querySelectorAll('[data-browse="input"]'))busyButton(e,'Đang đọc IPA…');
  if(current.readingProfile)for(const e of document.querySelectorAll('[data-browse="profile"]'))busyButton(e,'Đang đọc profile…');
  if(current.refreshingIdentities||current.refreshingProfiles)busyButton($('refresh'),'Đang đọc chứng chỉ và profile…');
  if(current.busy)busyButton($('sign'),'Mac đang xử lý…');
  if(current.telegram?.working)busyButton($('telegram-refresh'),backgroundOperation?.action==='telegram_saved'?'Đang lấy danh sách IPA…':'Telegram đang xử lý…');
 }
 for(const op of [backgroundOperation,requestOperation])if(op){for(const e of document.querySelectorAll('button'))if((op.buttonID&&e.id===op.buttonID)||e.dataset.opKey===op.key||e===op.element)busyButton(e,loading.label(op.action,current));}
 if(sending||reloadRequired)for(const e of document.querySelectorAll('button[data-op-key],button[data-browse]'))if(!(reloadRequired&&!sending&&e.dataset.opKey?.startsWith('telegram_pause:')))lockButton(e);
 for(const id of ['cancel-rename','cancel-delete','cancel-handoff','cancel-deliver','cancel-batch-delivery','cancel-telegram-send'])$(id).disabled=sending;
 $('browser-loading').hidden=!browserLoading;
 $('browser-list').setAttribute('aria-busy',String(browserLoading||!!(sending&&$('browser').open)));
 $('browse-path').disabled=browserLoading;
 $('browse-up').disabled=browserLoading||!browserPath;$('browse-roots').disabled=browserLoading;$('choose-directory').disabled=browserLoading;
 $('path-form').querySelector('button').disabled=browserLoading;
 if(browserLoading)for(const e of $('browser-list').querySelectorAll('button'))lockButton(e);
 const message=!connected?(polling?'Đang kết nối và tải dữ liệu từ Mac…':'Mất kết nối Mac. Web sẽ tự thử lại…'):(requestOperation?loading.label(requestOperation.action,current):browserLoading?'Đang đọc thư mục trên Mac…':backgroundOperation?loading.label(backgroundOperation.action,current):loading.message(current));
 $('operation-status').hidden=!message;
 textIfChanged('operation-message',message);
 $('operation-status').classList.toggle('is-offline',!connected&&!polling);
 $('operation-status').querySelector('.spinner').hidden=!connected&&!polling;
 $('connection').classList.toggle('is-loading',!connected&&polling);
 if(connected){$('connection').textContent=current?.busy?'Mac đang xử lý':current?.readingIPA?'Mac đang đọc IPA':current?.telegram?.downloading?'Mac đang tải IPA':'Đã kết nối Mac';}
 else $('connection').textContent=polling?'Đang kết nối Mac…':'Mất kết nối Mac';
 $('connection').classList.toggle('is-offline',!connected&&!polling);
 if(message&&connected)textIfChanged('status',message);else if(current)textIfChanged('status',current.error?'Có lỗi cần xử lý':'Mac sẵn sàng');
 $('pulse').parentElement.classList.toggle('working',!!message&&connected);
 const telegram=current?.telegram,telegramMessage=telegram?.working?'Mac đang xử lý yêu cầu Telegram…':telegram?.downloading?'Mac đang tải và lưu IPA. Bạn có thể tạm dừng bên dưới.':'';
 $('telegram-wait').hidden=!telegramMessage;textIfChanged('telegram-wait-message',telegramMessage);
 $('telegram-files').setAttribute('aria-busy',String(!!telegram?.working));
 $('telegram-downloads').setAttribute('aria-busy',String(!!telegram?.downloading));
}

function element(tag,text,className){const e=document.createElement(tag);if(text!==undefined)e.textContent=text;if(className)e.className=className;return e;}
function button(text,fn,className='secondary',opKey=''){const e=element('button',text,className);e.type='button';if(opKey)e.dataset.opKey=opKey;e.addEventListener('click',()=>{lastTrigger={element:e,time:Date.now()};Promise.resolve().then(fn).catch(showError);});return e;}
function toast(text){$('toast').textContent=text;$('toast').hidden=false;setTimeout(()=>$('toast').hidden=true,3500);}
function showError(error,kind='action'){errorKind=kind;$('error').textContent=error.message||String(error);$('error').hidden=false;}
function tab(id){
 if(!['history','signing','review','telegram','progress','settings'].includes(id))return;
 document.querySelectorAll('nav button').forEach(e=>{const active=e.dataset.tab===id;e.classList.toggle('active',active);if(active)e.setAttribute('aria-current','page');else e.removeAttribute('aria-current');});
 document.querySelectorAll('.panel').forEach(e=>e.classList.toggle('active',e.id===id));
 updateReviewNoticeVisibility();
 try{sessionStorage.setItem('gameaccess.tab',id);}catch{}
 window.scrollTo({top:0,behavior:'auto'});
}
function updateReviewNoticeVisibility(){const batchPending=current?.deliveryBatch?.available&&current.deliveryBatch.uploaded<5;$('review-notice').hidden=(!batchPending&&(!current?.review?.id||!current?.review?.current))||$('review').classList.contains('active');}
function icon(name){const e=document.createElementNS('http://www.w3.org/2000/svg','svg'),use=document.createElementNS('http://www.w3.org/2000/svg','use');e.setAttribute('class','icon');e.setAttribute('aria-hidden','true');use.setAttribute('href','#icon-'+name);e.append(use);return e;}
function renderSigningMode(){const inject=$('inject').value==='true';$('injection-options').hidden=!inject;$('sign-only-note').hidden=inject;}

async function request(path,options={}){const controller=new AbortController();const timer=setTimeout(()=>controller.abort(),20000);try{const response=await fetch(path,{...options,cache:'no-store',signal:controller.signal});const result=await response.json();if(result.reloadRequired)showReloadRequired();if(!response.ok)throw new Error(result.error||'Không hoàn tất thao tác.');return result;}catch(error){if(error.name==='AbortError')throw new Error('Mac phản hồi chậm. Tác vụ có thể vẫn chạy; xem trạng thái trước khi thử lại.');throw error;}finally{clearTimeout(timer);}}
async function act(action,values={}){
 if(!current)throw new Error('Chưa kết nối được Mac.');
 if(sending)throw new Error('Đang gửi thao tác trước.');
 if(reloadRequired&&!['telegram_pause','clear_error'].includes(action))throw new Error('Tải lại giao diện để dùng đúng bản app Mac hiện tại.');
 const candidate=lastTrigger&&Date.now()-lastTrigger.time<1000&&lastTrigger.element.isConnected?lastTrigger.element:null;
 const trigger=candidate&&(staticActions[candidate.id]===action||candidate.dataset.opKey===loading.key(action,values)||(['select_input','select_profile','telegram_select_ipa'].includes(action)&&candidate.closest('#browser')))?candidate:null;
 lastTrigger=null;
 const buttonID=trigger?.id||Object.keys(staticActions).find(id=>staticActions[id]===action)||'';
 const op={action,key:loading.key(action,values),element:trigger,buttonID};
 sending=true;requestOperation=op;mutationEpoch++;$('error').hidden=true;renderLoading();
 try{
  const result=await request('/api/action',{method:'POST',headers:{'Content-Type':'application/json','X-GameAccess-CSRF':current.csrf},body:JSON.stringify({action,uiRevision,commandID:crypto.randomUUID(),formID:current.formID,...values})});
  requestOperation=null;if(loading.waiting(op,result))backgroundOperation=op;
  render(result);return result;
 }finally{sending=false;requestOperation=null;renderLoading();}
}
function options(id,items,selected,placeholder){const select=$(id);select.replaceChildren();if(placeholder){const opt=element('option',placeholder);opt.value='';select.append(opt);}for(const [value,label]of items){const opt=element('option',label);opt.value=value;select.append(opt);}if(selected&&!Array.from(select.options).some(o=>o.value===selected)){const opt=element('option',selected);opt.value=selected;select.append(opt);}select.value=selected||'';}
function render(data){
 const compatibility=loading.compatibility(uiRevision,pageVersion,data,dirty,sending);
 if(compatibility.mismatch){showReloadRequired();if(compatibility.reload&&!reloadTriggered){reloadTriggered=true;location.reload();return;}}
 restoreLoadingButtons();connected=true;const previous=current;current=data;$('connection').textContent=data.busy?'Mac đang xử lý':data.readingIPA?'Mac đang đọc file':'Đã kết nối Mac';$('status').textContent=data.status;$('pulse').parentElement.classList.toggle('working',data.busy||data.readingIPA||data.restoringDraft);$('app-version').textContent='GameAccess Studio '+data.version;$('credentials').textContent=data.credentialStatus;$('logs').textContent=data.logs.join('\n')||'Chưa có tác vụ.';if(data.error)showError(new Error(data.error),'server');else if(errorKind!=='action')$('error').hidden=true;$('form-fields').disabled=!!(data.busy||data.readingIPA||data.restoringDraft);$('new').disabled=$('reset').disabled=$('sync').disabled=!!data.busy;$('sync').disabled=data.busy||!data.apiReady;
const refreshForm=!dirty||!previous||previous.formID!==data.formID||previous.readingIPA&&!data.readingIPA;if(!refreshForm&&previous?.refreshingIdentities&&!data.refreshingIdentities)options('identity',data.identities.map(v=>[v,v]),$('identity').value||data.form.identity,'Chọn chứng chỉ');if(!refreshForm&&previous?.refreshingProfiles&&!data.refreshingProfiles)options('profile',data.profiles.map(v=>[v.path,v.name+' · '+v.bundleID]),$('profile').value||data.form.profile,'Re-Sign Only / profile nhúng');if(refreshForm){dirty=false;for(const id of fields)$(id).value=data.form[id]||'';options('identity',data.identities.map(v=>[v,v]),data.form.identity,'Chọn chứng chỉ');options('profile',data.profiles.map(v=>[v.path,v.name+' · '+v.bundleID]),data.form.profile,'Re-Sign Only / profile nhúng');$('batchCount').value=String(data.form.batchCount||1);$('inputPath').value=data.form.inputPath||'';$('profilePath').value=data.form.profile||'';$('inject').value=String(data.form.inject);for(const id of ['manage','ignorePlugIns','noGetTaskAllow'])$(id).checked=!!data.form[id];fileItems=data.form.files.map(v=>({...v}));renderFiles();if(!previous||previous.formID!==data.formID){$('displayName').closest('details').open=!!data.form.displayName;$('entitlements').closest('details').open=!!data.form.entitlements||!!data.form.ignorePlugIns||!data.form.noGetTaskAllow;}}
$('bundle').textContent=data.readingProfile?'Đang đọc Bundle ID từ profile…':data.form.bundleID?'Bundle ID theo profile: '+data.form.bundleID:'Bundle ID tự lấy theo profile; để trống dùng profile nhúng.';$('save-name').hidden=!data.form.gameID;$('job-mode').textContent=data.form.gameID?'UPDATE · GIỮ GAME ID VÀ KEY':'TÁC VỤ MỚI';$('signing-title').textContent=data.form.gameID?'Update IPA':'Ký IPA';renderSigningMode();$('sign').textContent=data.busy?'Mac đang xử lý…':$('inject').value==='true'?'Tiêm file và ký trên Mac':'Ký IPA trên Mac';renderBatch();renderGames();renderTransporter(data);renderReview(data,previous);renderTelegram(data.telegram);renderService(data);renderCleanup(data.cleanup);renderLoading();}
function renderBatch(){
 const count=Number($('batchCount').value),build=$('build').value.trim(),version=$('version').value.trim()||'từ IPA';
 if(count===5){let valid=/^[0-9]{1,18}$/.test(build)&&BigInt(build)>0n;$('batch-preview').textContent=valid?'Version '+version+' · Build '+Array.from({length:5},(_,i)=>String(BigInt(build)+BigInt(i))).join(' → ')+'. Mỗi bản được lưu thành file riêng.':'Nhập Build là số nguyên dương (ví dụ 100). Giữ nguyên Version và tự tăng Build +1 cho 5 bản.';}
 else $('batch-preview').textContent='Ký một bản với Version và Build đã chọn.';
 const batch=current?.signingBatch;$('signing-batch').hidden=!batch?.builds?.length;
 if(batch?.builds?.length){$('batch-count').textContent=batch.completed+'/5 IPA';$('batch-message').textContent=batch.message;$('batch-progress').value=batch.completed;$('batch-builds').textContent=batch.builds.map((b,i)=>(i<batch.completed?'✓ ':batch.state==='running'&&i+1===batch.current?'Đang ký · ':'Chờ · ')+'Build '+b).join('  /  ');}
}
function renderFiles(){
 $('files').replaceChildren();
 fileItems.forEach((file,index)=>{const row=element('div',undefined,'file');row.append(element('span',(file.resource?'Resource · ':'Tiêm · ')+file.path),button('Bỏ',()=>{fileItems.splice(index,1);dirty=true;renderFiles();}));$('files').append(row);});
 if(!fileItems.length)$('files').append(element('p',$('manage').checked?'GameAccess được nhúng tự động khi ký.':'Chưa thêm dylib, framework hoặc resource.','hint'));
 renderSigningMode();
}
function date(value){return value?new Date(value*1000).toLocaleString('vi-VN',{dateStyle:'short',timeStyle:'short'}):'Chờ build';}
function renderGames(){
 if(!current)return;
 const days=g=>g.expiresAt?Math.max(0,Math.ceil((g.expiresAt*1000-Date.now())/86400000)):null;
 const search=$('search').value.trim().toLocaleLowerCase();
 const signature=JSON.stringify([current.games,current.busy,search,current.games.map(days)]);
 if(signature===lastGamesSignature)return;
 lastGamesSignature=signature;
 const expanded=new Set([...$('games').querySelectorAll('details[open]')].map(e=>e.dataset.gameDetails));
 const games=current.games.filter(g=>(g.name+' '+g.bundleID).toLocaleLowerCase().includes(search));
 textIfChanged('count',String(current.games.length));
 textIfChanged('count-locked',String(current.games.filter(g=>g.locked).length));
 textIfChanged('count-expiring',String(current.games.filter(g=>days(g)!==null&&days(g)<=7).length));
 $('games').replaceChildren();
 if(!games.length){const empty=element('div',undefined,'empty-state');empty.append(icon('games'),element('h2',search?'Không tìm thấy game':'Thư viện đang trống'),element('p',search?'Thử tên khác hoặc tìm theo Bundle ID.':'Chọn “Ký IPA mới” để tạo bản build đầu tiên.'));$('games').append(empty);return;}
 for(const game of games){
  const card=element('article',undefined,'game'),top=element('div',undefined,'game-top');
  const initials=game.name.trim().split(/\s+/).slice(0,2).map(v=>Array.from(v)[0]||'').join('').toLocaleUpperCase();
  const avatar=element('div',initials||'GA','game-avatar avatar-'+(current.games.indexOf(game)%6));avatar.setAttribute('aria-hidden','true');
  const title=element('div',undefined,'game-title');title.append(element('h3',game.name),element('div',game.bundleID,'mono'));
  const rename=button('',()=>{renameID=game.id;$('rename-input').value=game.name;$('rename-dialog').showModal();},'icon-button rename-game');rename.append(icon('edit'));rename.setAttribute('aria-label','Đổi tên '+game.name);rename.title='Đổi tên history';
  top.append(avatar,title,rename);card.append(top);
  const statusRow=element('div',undefined,'game-status-row');statusRow.append(element('span',game.draft?'Bản nháp':game.status,'badge'+(game.locked?' locked':game.draft?' neutral':game.pending?' pending':!game.managed?' neutral':'')));card.append(statusRow);
  const summary=element('div',undefined,'game-summary'),version=element('div');version.append(element('small','PHIÊN BẢN','metric-label'));
  const value=element('div',game.version||'Chưa ký','game-version');if(game.version)value.append(element('small','  /  Build '+game.build));version.append(value);
  const remaining=element('div',undefined,'remaining'+(days(game)!==null&&days(game)<=7?' expiring':''));remaining.append(element('small','THỜI HẠN CÒN LẠI','metric-label'));
  if(days(game)!==null){const d=element('strong',String(days(game)));d.append(element('small','ngày'));remaining.append(d);}else remaining.append(element('strong',game.draft?'Chờ ký':'Chờ đồng bộ','pending-expiry'));
  summary.append(version,remaining);card.append(summary);
  const main=element('div',undefined,'card-main-actions');main.append(button(game.draft?'Tiếp tục tác vụ':'Update IPA',async()=>{await act('edit',{gameID:game.id});dirty=false;tab('signing');},'primary',loading.key('edit',{gameID:game.id})));
  if(game.artifacts?.length===5)main.append(createBatchReviewButton(game));else if(!game.draft&&game.outputPath.toLowerCase().endsWith('.ipa'))main.append(button('Kiểm tra IPA',async()=>{await act('review_ipa',{gameID:game.id});tab('review');},'secondary',loading.key('review_ipa',{gameID:game.id})));else main.classList.add('single');
  card.append(main);
  const actions=element('div',undefined,'card-secondary-actions');
  if(game.managed){const lock=button(game.locked?'Mở game':'Khóa game',()=>act(game.locked?'unlock':'lock',{gameID:game.id}),'text-button',loading.key(game.locked?'unlock':'lock',{gameID:game.id}));lock.disabled=game.locked&&!game.canUnlock;actions.append(lock);}else actions.append(element('span','Chỉ ký IPA','mono'));
  actions.append(button('Xóa khỏi history…',()=>openDelete(game),'text-button danger'));card.append(actions);
  const more=element('details',undefined,'disclosure game-more');more.dataset.gameDetails=game.id;more.open=expanded.has(game.id);more.append(element('summary','Chi tiết bản build'));
  const details=element('div',undefined,'game-details');
  for(const [label,text]of [['NGÀY BUILD',date(game.builtAt)],['HẾT HẠN',date(game.expiresAt)],['GAME ID',game.id]]){const cell=element('div',undefined,label==='GAME ID'?'full':'');cell.append(element('small',label),element('span',text,label==='GAME ID'?'mono':''));details.append(cell);}
  more.append(details);
  if(game.artifacts?.length){const list=element('div',undefined,'batch-artifacts');for(const artifact of game.artifacts){const row=element('div',undefined,'batch-artifact');row.append(element('span','Build '+artifact.build+' · Version '+artifact.version));const choose=button('Duyệt IPA',async()=>{await act('review_ipa',{gameID:game.id,artifactID:artifact.id});tab('review');},'secondary',loading.key('review_ipa',{gameID:game.id,artifactID:artifact.id}));row.append(choose,element('small',artifact.fileName,'mono'));list.append(row);}more.append(list);}
  card.append(more);
  if(current.busy)card.querySelectorAll('button').forEach(e=>e.disabled=true);
  $('games').append(card);
 }
}
function createBatchReviewButton(game){return button('Duyệt lô 5 IPA',async()=>{await act('prepare_delivery_batch',{gameID:game.id});tab('review');},'secondary',loading.key('prepare_delivery_batch',{gameID:game.id}));}
function form(){return Object.fromEntries([['batchCount',Number($('batchCount').value)],...fields.map(id=>[id,$(id).value]),['profile',$('profile').value],['inject',$('inject').value==='true'],['manage',$('manage').checked],['ignorePlugIns',$('ignorePlugIns').checked],['noGetTaskAllow',$('noGetTaskAllow').checked],['files',fileItems]]);}
async function browse(kind,path=''){
 const serial=++browseSerial;browserKind=kind;browserLoading=true;
 $('browser-error').textContent='';$('browser-title').textContent=({telegramIPA:'Chọn 1 IPA trên Mac để gửi Telegram',input:'Chọn IPA trên Mac',profile:'Chọn profile',inject:'Chọn dylib / framework',resource:'Chọn resource',entitlements:'Chọn entitlements',directory:'Chọn thư mục đầu ra'})[kind]||'Chọn file';
 if(!$('browser').open)$('browser').showModal();$('browser-list').replaceChildren();renderLoading();
 try{
  const result=await request('/api/files?kind='+encodeURIComponent(kind)+'&path='+encodeURIComponent(path));
  if(serial!==browseSerial)return;
  browserPath=result.path;browserParent=result.parent;$('browse-path').value=result.path;$('choose-directory').hidden=kind!=='directory'||!result.path;
  $('browser-list').replaceChildren();
  for(const item of result.entries){const row=element('div',undefined,'browser-item');const open=button((item.directory?'▰  ':'▱  ')+item.name,()=>item.directory&&!item.package?browse(kind,item.path):item.selectable?choose(item):undefined,'open-file');if(!item.directory&&!item.selectable)open.disabled=true;row.append(open);if(item.selectable)row.append(button('Chọn',()=>choose(item),'select-file'));$('browser-list').append(row);}
  if(!result.entries.length)$('browser-list').append(element('p','Thư mục này chưa có file phù hợp.','hint'));
 }catch(error){if(serial===browseSerial){$('browser-list').replaceChildren();$('browser-error').textContent=error.message;}}
 finally{if(serial===browseSerial){browserLoading=false;renderLoading();}}
}
async function choose(item){try{if(browserKind==='telegramIPA'){await act('telegram_select_ipa',{path:item.path});}else if(browserKind==='input'){dirty=false;await act('select_input',{path:item.path});}else if(browserKind==='profile'){await act('select_profile',{path:item.path});options('profile',current.profiles.map(v=>[v.path,v.name+' · '+v.bundleID]),item.path,'Re-Sign Only / profile nhúng');$('profilePath').value=item.path;dirty=true;}else if(browserKind==='entitlements'){$('entitlements').value=item.path;dirty=true;}else if(browserKind==='directory'){$('outputDirectory').value=item.path;dirty=true;}else{if(!fileItems.some(f=>f.path===item.path))fileItems.push({path:item.path,resource:browserKind==='resource'});$('inject').value='true';dirty=true;renderFiles();}$('browser').close();}catch(error){$('browser-error').textContent=error.message;}}
document.querySelectorAll('[data-tab]').forEach(e=>e.addEventListener('click',()=>tab(e.dataset.tab)));document.querySelectorAll('[data-browse]').forEach(e=>e.addEventListener('click',()=>browse(e.dataset.browse).catch(showError)));
$('new').addEventListener('click',()=>act('new').then(()=>{dirty=false;tab('signing');}).catch(showError));$('reset').addEventListener('click',()=>{if(!dirty||confirm('Bỏ thay đổi chưa lưu và tạo tác vụ mới?'))act('new').then(()=>dirty=false).catch(showError);});$('sync').addEventListener('click',()=>act('sync').catch(showError));$('refresh').addEventListener('click',()=>act('refresh').then(()=>toast('Đang đọc chứng chỉ và profile từ Mac.')).catch(showError));$('search').addEventListener('input',renderGames);
$('sign-form').addEventListener('input',()=>{dirty=true;renderBatch();});$('batchCount').addEventListener('change',renderBatch);$('sign-form').addEventListener('change',()=>dirty=true);$('inject').addEventListener('change',()=>{renderSigningMode();$('sign').textContent=$('inject').value==='true'?'Tiêm file và ký trên Mac':'Ký IPA trên Mac';});$('profile').addEventListener('change',()=>{const path=$('profile').value;$('profilePath').value=path;act('select_profile',{path}).catch(showError);});$('clear-entitlements').addEventListener('click',()=>{$('entitlements').value='';dirty=true;});$('save-name').addEventListener('click',()=>act('save_name',{name:$('name').value}).then(()=>toast('Đã lưu tên trong history.')).catch(showError));$('sign-form').addEventListener('submit',async event=>{event.preventDefault();if(sending)return;try{if(Number($('batchCount').value)===5&&!(/^[0-9]{1,18}$/.test($('build').value.trim())&&BigInt($('build').value.trim())>0n))throw new Error('Ký 5 bản cần Build là số nguyên dương, tối đa 18 chữ số.');await act('sign',{form:form(),replaceExisting:$('replaceExisting').checked});dirty=false;tab('progress');}catch(error){showError(error);}});
$('close-browser').addEventListener('click',()=>{browseSerial++;browserLoading=false;$('browser').close();renderLoading();});$('browser').addEventListener('cancel',()=>{browseSerial++;browserLoading=false;renderLoading();});$('path-form').addEventListener('submit',event=>{event.preventDefault();browse(browserKind,$('browse-path').value);});$('browse-roots').addEventListener('click',()=>browse(browserKind));$('browse-up').addEventListener('click',()=>browse(browserKind,browserParent));$('choose-directory').addEventListener('click',()=>choose({path:browserPath}));$('cancel-rename').addEventListener('click',()=>$('rename-dialog').close());$('rename-form').addEventListener('submit',async event=>{event.preventDefault();try{await act('rename',{gameID:renameID,name:$('rename-input').value});$('rename-dialog').close();toast('Đã đổi tên, giữ nguyên Game ID và key.');}catch(error){showError(error);}});
async function poll(){
 if(polling)return;clearTimeout(pollTimer);polling=true;
 const epoch=mutationEpoch,startedSending=sending;renderLoading();
 try{
  const data=await request('/api/state');
  if(loading.freshPoll(epoch,mutationEpoch,startedSending,sending))render(data);
 }catch(error){if(epoch===mutationEpoch&&!sending){connected=false;showError(new Error('Chưa kết nối được Mac. Kiểm tra Tailscale và GameAccess Studio trên Mac.'),'connection');}}
 finally{polling=false;renderLoading();pollTimer=setTimeout(poll,document.hidden?10000:current?.busy||current?.readingIPA||current?.readingProfile||current?.refreshingIdentities||current?.refreshingProfiles||current?.telegram?.working||current?.telegram?.downloading||current?.restoringDraft?1500:4000);}
}
document.addEventListener('visibilitychange',()=>{if(!document.hidden&&!polling)poll();});poll();

function renderTransporter(data){
 const t=data.transporter||{};
 $('control-accessibility').textContent=t.installed?'Đã tìm thấy Apple altool và Transporter CLI trên Mac.':'Cần Xcode có altool và Transporter chính thức từ Mac App Store.';
 $('control-capture').textContent=t.loadingConnection?'Đang đọc kết nối Apple từ Keychain…':t.connectionSaved?'Đã lưu kết nối Apple.':'Chưa lưu Apple ID và app-specific password trong Cài đặt web.';
 $('control-detail').textContent=t.connectionStatus||'';
 $('probe-transporter').disabled=!!(data.busy||data.readingIPA||!t.installed);
}
$('probe-transporter').addEventListener('click',()=>act('transporter_probe').catch(showError));
$('apple-settings').addEventListener('click',()=>tab('settings'));
function issueList(target,heading,items){
 const signature=JSON.stringify([heading,items||[]]);if(target.dataset.issueSignature===signature)return;target.dataset.issueSignature=signature;
 target.replaceChildren();if(!items?.length)return;target.append(element('h4',heading));
 const visible=GameAccessReviewStatus.presentIssues(items);
 for(const value of visible)target.append(element('pre',value,'issue-text'));
 if(JSON.stringify(visible)!==JSON.stringify(items)){const raw=element('details',undefined,'raw-issues');raw.append(element('summary','Xem phản hồi đầy đủ từ công cụ Apple'),element('pre',items.join('\n'),'issue-text'));target.append(raw);}
}

function reviewSummary(r){return r.fileName+'\nVersion: '+r.version+'\nBuild: '+r.build+'\nBundle ID: '+r.bundleID+'\nDung lượng: '+(r.bytes/1048576).toFixed(1)+' MB\nSHA-256: '+r.sha256;}
let lastOutcomeSignature='';
function renderOutcome(r,o){
 $('review-outcome').hidden=!o;
 if(!o)return;
 const signature=JSON.stringify([r.id,o]);if(signature===lastOutcomeSignature)return;lastOutcomeSignature=signature;
 $('review-outcome').className='review-outcome '+o.tone;
 $('review-outcome').setAttribute('role',o.tone==='error'?'alert':'status');
 textIfChanged('outcome-stage','KẾT QUẢ · '+o.stage.toUpperCase());textIfChanged('outcome-title',o.title);textIfChanged('outcome-summary',o.summary);textIfChanged('outcome-action',o.action);
 $('outcome-details').hidden=!o.errors.length&&!o.warnings.length&&!o.context.length;
 $('outcome-legacy').hidden=!o.legacy;
 textIfChanged('outcome-exit',Number.isInteger(o.exitCode)?'Mã kết thúc công cụ: '+o.exitCode:'');
 issueList($('outcome-errors'),'Chi tiết lỗi đã lưu',o.errors);issueList($('outcome-warnings'),'Cảnh báo đã lưu',o.warnings);issueList($('outcome-context'),'Chẩn đoán đã lọc thông tin nhạy cảm',o.context);
}
function renderReview(data,previous){
 renderDeliveryBatch(data);
 const stage=data.review?.id?(['delivering','delivery_requested','delivery_attention'].includes(data.review.state)?2:data.review.state==='ready'?0:1):-1;
 document.querySelectorAll('[data-review-stage]').forEach((e,i)=>{e.classList.toggle('is-current',i===stage);e.classList.toggle('is-complete',i<stage);e.classList.toggle('is-error',i===stage&&['verify_failed','verify_attention','delivery_attention'].includes(data.review?.state));});
 $('review-dot').hidden=!(data.deliveryBatch?.available&&data.deliveryBatch.uploaded<5)&&(!data.review?.id||data.review.state==='delivery_requested');

 const r=data.review||{},exists=!!r.id,o=GameAccessReviewStatus.describe(r);
 $('review-empty').hidden=exists;$('review-content').hidden=!exists;renderOutcome(r,o);
 updateReviewNoticeVisibility();
 if(!exists){lastOutcomeSignature='';if($('handoff-dialog').open)$('handoff-dialog').close();if($('deliver-dialog').open)$('deliver-dialog').close();reviewInDialogID='';deliverInDialog=null;return;}
 $('review-notice').textContent=r.name+' · '+o.title+' · Xem chi tiết →';
 $('review-notice').className='review-notice wide '+o.tone;
 if(data.deliveryBatch?.available&&data.deliveryBatch.uploaded<5){$('review-notice').textContent=data.deliveryBatch.name+' · Lô 5 IPA · CLI đã gửi '+data.deliveryBatch.uploaded+'/5 · Duyệt các bản còn lại';$('review-notice').className='review-notice wide warning';}
 $('review-badge').textContent=({ready:'Sẵn sàng',verifying:'Đang Verify',verified:(r.verification?.warnings?.length?'Có cảnh báo':'Đã Verify'),verify_failed:'Verify lỗi',verify_attention:'Verify gián đoạn',delivering:'Đang gửi',delivery_requested:'Đã gửi',delivery_attention:'Upload cần kiểm tra'})[r.state]||o.title;$('review-badge').className='badge '+o.tone;
 $('review-message').dataset.level=o.tone;
 const values={name:r.name,version:r.version,build:r.build,bundle:r.bundleID,file:r.fileName,size:(r.bytes/1048576).toLocaleString('vi-VN',{maximumFractionDigits:1})+' MB',date:date(r.reviewedAt),message:!r.current?'Bản build đã thay đổi hoặc game không còn hiệu lực. Hãy kiểm tra lại IPA từ history.':'Bước hiện tại: '+o.stage+' · '+o.title};
 for(const [key,value]of Object.entries(values))$('review-'+key).textContent=value;
 $('transporter-mode').textContent=data.transporter.message;
 $('automation-status').textContent=data.transporter.controlReady?'Sẵn sàng chạy CLI ở nền. Kết quả lỗi/cảnh báo hiện tại đây; upload cần xác nhận riêng.':'Lưu kết nối Apple trong Cài đặt và kiểm tra Transporter CLI trước khi Verify.';
 const v=r.verification||{};$('verify-result').hidden=!v.id;$('verify-summary').textContent=o.stage==='Upload'&&o.tone==='error'?'Verify trước đó đã qua; lỗi hiện tại nằm ở Upload, chưa xác nhận hoàn tất.':v.summary||'';
 issueList($('verify-errors'),'Lỗi · Chặn gửi',v.errors);issueList($('verify-warnings'),'Cảnh báo · Cần đọc trước khi gửi',v.warnings);
 $('handoff').hidden=!!data.deliveryBatch?.available||['delivery_requested','delivery_attention'].includes(r.state);$('handoff').classList.toggle('primary',!r.canDeliver);$('handoff').classList.toggle('secondary',!!r.canDeliver);
 const needsConnection=!data.transporter?.controlReady&&!data.busy;
 $('review-requirement').hidden=$('review-settings-shortcut').hidden=!needsConnection;
 if(needsConnection)$('review-requirement').textContent=data.transporter?.loadingConnection?'Mac đang đọc Keychain. Cho phép trên Mac nếu macOS yêu cầu.':!data.transporter?.installed?'Cần cài Xcode và Transporter trên Mac để tiếp tục.':'Lưu kết nối Apple trong Cài đặt để Verify IPA.';
 $('handoff').disabled=!r.canVerify;$('handoff').textContent=r.state==='verifying'?'Apple đang xác minh…':v.id?'Xác minh lại bằng CLI…':'Xác minh bằng CLI…';
 $('check-upload-status').hidden=!r.deliveryReport?.deliveryID;$('check-upload-status').disabled=!!data.busy;
 $('deliver').hidden=!!data.deliveryBatch?.available||!r.canDeliver;$('deliver').disabled=!r.canDeliver;
 $('review-delete').hidden=!data.games.some(g=>g.id===r.gameID);$('review-delete').disabled=data.busy;
 if($('handoff-dialog').open&&(!r.canVerify||r.id!==reviewInDialogID)){$('confirm-handoff').disabled=true;$('handoff-dialog-error').textContent='Trạng thái đã thay đổi. Đóng hộp này và kiểm tra lại.';}
 if($('deliver-dialog').open)updateDeliverConfirmation();
 if(previous&&previous.review?.id!==r.id&&r.state==='ready')tab('review');
}
function batchManifest(batch){return (batch.items||[]).filter(i=>i.canDeliver).map(i=>({reviewID:i.id,verificationID:i.verificationID,sha256:i.sha256}));}
function batchState(item){if(item.sharedVerify&&!['delivering','delivery_requested','delivery_attention'].includes(item.state))return 'Đối chiếu bản đại diện';if(item.needsVerify&&item.state==='verified')return 'Cần Verify lại';return ({unprepared:'Chờ duyệt',ready:'Chờ Verify',verifying:'Đang Verify',verified:'Đã Verify',verify_failed:'Verify lỗi',verify_attention:'Verify cần kiểm tra',delivering:'Đang gửi',delivery_requested:'CLI đã báo gửi · Bỏ qua',delivery_attention:'Upload chưa rõ · Không gửi lại'})[item.state]||item.state;}
function renderDeliveryBatch(data){
 const b=data.deliveryBatch||{};$('delivery-batch').hidden=!b.available;
 if(!b.available){if($('batch-delivery-dialog').open)updateBatchDeliveryConfirmation();return;}
 $('delivery-batch-title').textContent=b.name+' · Lô 5 IPA';$('delivery-batch-count').textContent=b.uploaded+'/5 CLI đã gửi';
 $('delivery-batch-status').textContent=b.operation==='verifying'?'Mac đang đối chiếu 5 IPA và Verify 1 bản đại diện…':b.operation==='delivering'?'Mac đang gửi tuần tự các Build đã xác nhận…':!b.prepared?'Duyệt đủ 5 file trước khi Verify. Kết quả bản đã gửi được giữ lại.':b.uploaded===5?'Cả 5 IPA được CLI báo gửi. Apple còn xử lý; không upload lại.':(b.uncertain?b.uncertain+' bản cần đối chiếu trên Apple và không được tự gửi lại. ':'')+(b.canDeliver?'Có '+b.deliverCount+' IPA sẵn sàng gửi. '+(b.sharedVerified?'Verify đại diện Build '+b.representativeBuild+'.':'Đã có kết quả Verify được lưu.'):b.verifyCount?'Verify 1 IPA đại diện, đối chiếu cục bộ các bản còn lại.':'Xem kết quả từng Build bên dưới.');
 const uploaded=(b.items||[]).filter(i=>i.state==='delivery_requested');if(!b.prepared&&data.review?.gameID===b.gameID&&data.review?.state==='delivery_requested')uploaded.push(data.review);const numbers=uploaded.filter(i=>/^[0-9]{1,18}$/.test(i.build)).map(i=>BigInt(i.build));const highest=numbers.reduce((a,n)=>a>n?a:n,0n);const older=(b.items||[]).some(i=>i.state!=='delivery_requested'&&/^[0-9]{1,18}$/.test(i.build)&&BigInt(i.build)<highest);$('delivery-batch-order-warning').hidden=!older;$('delivery-batch-order-warning').textContent=older?'Build '+highest+' đã được CLI báo gửi trước. Apple có thể từ chối các Build thấp hơn còn lại; nếu Build này đã có trên App Store Connect, hãy ký lô mới từ Build '+(highest+1n)+'. Không tự gửi lại bản đã gửi.':'';
 $('batch-prepare').hidden=!!b.prepared;$('batch-prepare').disabled=!b.canPrepare||sending;
 $('batch-verify').hidden=!b.prepared||!b.verifyCount;$('batch-verify').disabled=!b.canVerify||sending;$('batch-verify').textContent=b.reuseVerification?'Dùng kết quả Verify và đối chiếu lô…':'Verify 1 IPA đại diện…';
 $('batch-deliver').hidden=!b.canDeliver;$('batch-deliver').disabled=!b.canDeliver||sending;$('batch-deliver').textContent='Xem và xác nhận gửi '+(b.deliverCount||0)+' IPA…';
 const signature=JSON.stringify([b.items,b.prepared,data.busy]);
 if(signature!==lastDeliveryBatchSignature){lastDeliveryBatchSignature=signature;const open=new Set([...$('delivery-batch-items').querySelectorAll('details[open]')].map(x=>x.dataset.review));$('delivery-batch-items').replaceChildren();
  for(const item of b.items||[]){const row=element('div',undefined,'delivery-batch-item');const heading=element('div',undefined,'delivery-batch-heading');heading.append(element('strong','Build '+item.build),element('span',batchState(item),'badge'));row.append(heading,element('p','Version '+item.version+(item.fileName?' · '+item.fileName:''),'hint'));
   if(item.id){const detail=element('details',undefined,'disclosure');detail.dataset.review=item.id;detail.open=open.has(item.id);detail.append(element('summary','Kết quả và thông tin IPA'),element('p',item.message,'hint'));const errors=element('div'),warnings=element('div');issueList(errors,'Lỗi',item.errors);issueList(warnings,item.sharedVerify?'Cảnh báo từ IPA đại diện':'Cảnh báo',item.warnings);detail.append(errors,warnings);const select=button('Xem Build '+item.build,()=>act('select_delivery_review',{gameID:b.gameID,batchID:b.id,reviewID:item.id}),'secondary');select.disabled=!item.canSelect||data.busy;detail.append(select);row.append(detail);}
   $('delivery-batch-items').append(row);
  }
 }
 if($('batch-delivery-dialog').open)updateBatchDeliveryConfirmation();
}
function updateBatchDeliveryConfirmation(){
 const b=current?.deliveryBatch,d=batchDialog;
 const valid=!!(b?.prepared&&d&&b.id===d.batchID&&b.gameID===d.gameID&&(d.mode==='verify'?b.canVerify:b.canDeliver&&JSON.stringify(batchManifest(b))===JSON.stringify(d.manifest)));
 $('confirm-batch-delivery').disabled=!!(sending||!valid||(d?.hasWarnings&&!$('batch-accept-warnings').checked));
 if(!valid)$('batch-dialog-error').textContent='Lô IPA hoặc kết quả Verify đã thay đổi. Đóng hộp này rồi kiểm tra lại.';
}
function openBatchDelivery(mode){
 const b=current?.deliveryBatch;if(!b?.prepared||!(mode==='verify'?b.canVerify:b.canDeliver))return;
 const manifest=mode==='upload'?batchManifest(b):[];const selected=mode==='upload'?b.items.filter(i=>manifest.some(m=>m.reviewID===i.id)):b.items.filter(i=>i.needsVerify);
 batchDialog={mode,batchID:b.id,gameID:b.gameID,manifest,hasWarnings:mode==='upload'&&selected.some(i=>i.warnings?.length)};
 $('batch-dialog-title').textContent=mode==='verify'?b.reuseVerification?'Đối chiếu lô với IPA đã Verify':'Xác nhận Verify 1 IPA đại diện':'Xác nhận gửi '+selected.length+' IPA';
 $('batch-dialog-summary').textContent=b.name+' · '+b.uploaded+'/5 bản đã được CLI báo gửi, không gửi lại.\n'+selected.map(i=>'Version '+i.version+' · Build '+i.build+'\n'+i.fileName+'\nBundle ID: '+i.bundleID+'\nSHA-256: '+i.sha256).join('\n\n')+(mode==='upload'?'\n\nMac sẽ gửi tuần tự đúng danh sách trên. '+(b.sharedVerified?'Chỉ IPA đại diện đã Verify với Apple; các bản khác được đối chiếu cục bộ. Apple vẫn kiểm tra từng Build khi upload. ':'')+'Gặp lỗi sẽ dừng, không tự retry.':'\n\nMac đối chiếu cả 5 IPA chỉ khác Build và chữ ký. '+(b.reuseVerification?'Dùng kết quả Apple đã có, không Verify lại.':'Chỉ gửi 1 IPA đại diện để Verify.')+' Chưa upload. Sau khi xem kết quả cần xác nhận gửi riêng.');
 $('batch-dialog-warnings').replaceChildren();for(const item of selected){const warnings=element('div');issueList(warnings,'Build '+item.build+(item.sharedVerify?' · Cảnh báo từ IPA đại diện':' · Cảnh báo'),item.warnings);$('batch-dialog-warnings').append(warnings);}
 $('batch-warning-label').hidden=!batchDialog.hasWarnings;$('batch-accept-warnings').checked=false;$('batch-dialog-error').textContent='';$('confirm-batch-delivery').textContent=mode==='verify'?'Bắt đầu Verify lô':'Xác nhận upload '+selected.length+' IPA';updateBatchDeliveryConfirmation();$('batch-delivery-dialog').showModal();
}
$('batch-prepare').addEventListener('click',()=>act('prepare_delivery_batch',{gameID:current.deliveryBatch.gameID}).catch(showError));
$('batch-verify').addEventListener('click',()=>openBatchDelivery('verify'));$('batch-deliver').addEventListener('click',()=>openBatchDelivery('upload'));
$('batch-accept-warnings').addEventListener('change',updateBatchDeliveryConfirmation);$('cancel-batch-delivery').addEventListener('click',()=>{if(!sending)$('batch-delivery-dialog').close();});
$('confirm-batch-delivery').addEventListener('click',async()=>{const d=batchDialog;if(!d||$('confirm-batch-delivery').disabled)return;try{await act(d.mode==='verify'?'verify_delivery_batch':'deliver_delivery_batch',{gameID:d.gameID,batchID:d.batchID,manifest:d.manifest,confirmed:true,warningsAccepted:$('batch-accept-warnings').checked});$('batch-delivery-dialog').close();toast(d.mode==='verify'?'Mac đang đối chiếu lô và Verify 1 IPA đại diện.':'Mac đang gửi tuần tự các IPA vừa xác nhận.');}catch(error){$('batch-dialog-error').textContent=error.message;}});
$('review-notice').addEventListener('click',()=>{tab('review');$(current?.deliveryBatch?.available?'delivery-batch':'review-outcome').scrollIntoView({block:'start',behavior:'smooth'});});
$('handoff').addEventListener('click',()=>{
 const r=current?.review;if(!r?.canVerify)return;
 reviewInDialogID=r.id;$('handoff-summary').textContent=reviewSummary(r);
 $('mode-confirmation').hidden=true;$('handoff-dialog-error').textContent='';$('confirm-handoff').disabled=false;$('handoff-dialog').showModal();
});
$('cancel-handoff').addEventListener('click',()=>{if(!sending)$('handoff-dialog').close();});
$('confirm-handoff').addEventListener('click',async()=>{
 $('confirm-handoff').disabled=true;$('handoff-dialog-error').textContent='';
 try{await act('verify_review',{reviewID:reviewInDialogID,confirmed:true});$('handoff-dialog').close();toast('Mac đã nhận yêu cầu Verify. Chờ lỗi/cảnh báo bên dưới.');}
 catch(error){$('handoff-dialog-error').textContent=error.message;}
});
function updateDeliverConfirmation(){
 const r=current?.review,d=deliverInDialog,v=r?.verification;
 const valid=!!(d&&r?.canDeliver&&r.id===d.reviewID&&v?.id===d.verificationID&&r.sha256===d.sha256);
 $('confirm-deliver').disabled=!!(sending||!valid||(v?.warnings?.length&&!$('accept-warnings').checked));
 if(!valid)$('deliver-dialog-error').textContent='Bản duyệt hoặc kết quả Verify đã thay đổi. Đóng hộp này và kiểm tra lại.';
}
$('deliver').addEventListener('click',()=>{
 const r=current?.review;if(!r?.canDeliver)return;
 deliverInDialog={reviewID:r.id,verificationID:r.verification.id,sha256:r.sha256};
 $('deliver-summary').textContent=reviewSummary(r);issueList($('deliver-warnings'),'Cảnh báo từ Transporter',r.verification.warnings);
 $('accept-warnings-label').hidden=!r.verification.warnings.length;$('accept-warnings').checked=false;$('deliver-dialog-error').textContent='';
 $('deliver-dialog').showModal();updateDeliverConfirmation();
});
$('accept-warnings').addEventListener('change',updateDeliverConfirmation);
$('cancel-deliver').addEventListener('click',()=>{if(!sending)$('deliver-dialog').close();});
$('confirm-deliver').addEventListener('click',async()=>{
 updateDeliverConfirmation();if($('confirm-deliver').disabled)return;
 $('confirm-deliver').disabled=true;
 try{await act('deliver_review',{...deliverInDialog,confirmed:true,warningsAccepted:$('accept-warnings').checked});$('deliver-dialog').close();toast('Mac đã nhận xác nhận upload. Theo dõi kết quả trên web.');}
 catch(error){$('deliver-dialog-error').textContent=error.message;}
});
function openDelete(game){
 deleteGameID=game.id;$('delete-name').textContent=game.name;$('confirm-delete').textContent=game.managed?'Xóa và khóa game':'Xóa khỏi history';$('delete-message').textContent=game.managed?'Game sẽ bị khóa và ẩn khỏi history. Các bản đã ký dùng cùng key cũng bị khóa. File IPA trên Mac được giữ lại.':'Game sẽ bị ẩn khỏi history. File IPA trên Mac được giữ lại.';$('delete-error').textContent='';$('delete-dialog').showModal();
}
$('review-delete').addEventListener('click',()=>{const game=current.games.find(g=>g.id===current.review?.gameID);if(game)openDelete(game);});
$('cancel-delete').addEventListener('click',()=>{if(!sending)$('delete-dialog').close();});
$('confirm-delete').addEventListener('click',async()=>{
 $('confirm-delete').disabled=true;$('delete-error').textContent='';
 try{await act('delete',{gameID:deleteGameID,confirmed:true});$('delete-dialog').close();toast('Đã gửi yêu cầu xóa game khỏi history.');}
 catch(error){$('delete-error').textContent=error.message;$('confirm-delete').disabled=false;}
});

function byteSize(value){const n=Number(value||0),gb=n>=1073741824;return (n/(gb?1073741824:1048576)).toLocaleString('vi-VN',{maximumFractionDigits:1})+(gb?' GB':' MB');}
function telegramUsername(){return $('telegram-export-username').value.trim().replace(/^@/,'').toLowerCase();}
function renderTelegramExport(t){
 const f=t.selection||{},r=t.recipient||{},blocked=!!(current?.busy||sending||t.working||t.downloading||t.preparingExport||t.uploading);
 $('telegram-export-path').value=f.path||'';
 $('telegram-export-file').textContent=t.preparingExport?'Mac đang đọc và kiểm tra IPA…':f.id?f.name+' · '+byteSize(f.bytes)+' · Version '+(f.version||'—')+' · Build '+(f.build||'—'): 'Chọn một IPA trong Downloads, Desktop, Documents hoặc ổ đĩa ngoài trên Mac.';
 if(r.id&&!$('telegram-export-username').value)$('telegram-export-username').value='@'+r.username;
 const match=!!r.id&&telegramUsername()===r.username;
 $('telegram-recipient-result').textContent=match?'Người nhận: '+r.title+' (@'+r.username+'). Chưa gửi file.':t.working?'Mac đang kiểm tra người nhận…':'Nhập @username rồi bấm Kiểm tra để xem đúng người nhận.';
 $('telegram-recipient-check').disabled=!t.ready||blocked||!telegramUsername();
 $('telegram-export-username').disabled=blocked;
 for(const b of document.querySelectorAll('[data-browse="telegramIPA"]'))b.disabled=blocked;
 $('telegram-export-send').disabled=!t.ready||blocked||!f.id||!match;
 $('telegram-uploads').replaceChildren();
 for(const job of t.uploads||[]){const row=element('div',undefined,'telegram-job');row.append(element('h3',job.name),element('p','Gửi tới '+job.recipient+' (@'+job.username+')','hint'),element('p',job.message,'hint'));if(['preparing','submitting','uploading'].includes(job.state)){const progress=element('progress');progress.max=Math.max(1,job.bytes);progress.value=job.transferred||0;if(job.state!=='uploading')progress.removeAttribute('value');progress.setAttribute('aria-label','Tiến độ gửi '+job.name);row.append(progress,element('p',byteSize(job.transferred)+' / '+byteSize(job.bytes),'hint'));}row.append(element('span',({preparing:'Đang chuẩn bị',submitting:'Đang gửi',uploading:'Đang upload',sent:'Telegram xác nhận đã gửi',failed:'Gửi thất bại',attention:'Cần kiểm tra kết quả'})[job.state]||job.state,'badge'));$('telegram-uploads').append(row);}
 if($('telegram-send-dialog').open)updateTelegramSendConfirmation();
}
function updateTelegramSendConfirmation(){
 const t=current?.telegram,d=telegramSendDialog;
 const valid=!!(d&&t?.ready&&!current.busy&&!t.working&&!t.downloading&&!t.preparingExport&&!t.uploading&&t.selection?.id===d.selectionID&&t.selection?.sha256===d.sha256&&t.recipient?.id===d.recipientID&&telegramUsername()===d.username);
 $('confirm-telegram-send').disabled=sending||!valid;
 if(!valid)$('telegram-send-error').textContent='File, người nhận hoặc tác vụ trên Mac đã thay đổi. Đóng hộp này rồi kiểm tra lại.';
}
$('telegram-export-username').addEventListener('input',()=>renderTelegramExport(current?.telegram||{}));
$('telegram-recipient-check').addEventListener('click',()=>act('telegram_resolve_recipient',{username:telegramUsername()}).catch(showError));
$('telegram-export-send').addEventListener('click',()=>{
 const t=current?.telegram,f=t?.selection,r=t?.recipient;if($('telegram-export-send').disabled||!f?.id||!r?.id)return;
 telegramSendDialog={selectionID:f.id,sha256:f.sha256,recipientID:r.id,username:r.username};
 $('telegram-send-summary').textContent=f.name+' · '+byteSize(f.bytes)+'\nVersion '+f.version+' · Build '+f.build+'\nNgười nhận: '+r.title+' (@'+r.username+')\nSHA-256: '+f.sha256;
 $('telegram-send-error').textContent='';updateTelegramSendConfirmation();$('telegram-send-dialog').showModal();
});
$('cancel-telegram-send').addEventListener('click',()=>{if(!sending)$('telegram-send-dialog').close();});
$('confirm-telegram-send').addEventListener('click',async()=>{if($('confirm-telegram-send').disabled)return;try{await act('telegram_send_ipa',{...telegramSendDialog,confirmed:true});$('telegram-send-dialog').close();toast('Mac đang gửi đúng 1 IPA tới Telegram.');}catch(error){$('telegram-send-error').textContent=error.message;}});
function renderTelegram(t){
 if(!t)return;
 renderTelegramExport(t);
 $('telegram-badge').textContent=t.ready?'Đã kết nối':t.working?'Đang kết nối':'Chưa kết nối';$('telegram-badge').className='badge'+(t.ready?'':' neutral');
 $('telegram-target').textContent=current.form.gameID?'IPA sẽ dùng để Update game: '+current.form.name+'. Giữ Game ID và key cũ.':'Nếu cập nhật game cũ, chọn Update IPA của game trước rồi dùng file tải về.';
 $('telegram-status').textContent=t.status;$('telegram-error').textContent=t.error;
 $('telegram-setup').hidden=t.ready;$('telegram-controls').hidden=!t.ready;renderTelegramSetup(t);
 $('telegram-folder').textContent='Lưu trực tiếp trên Mac: '+t.folder;$('telegram-connection').textContent=t.connection;
 const blocked=t.working||t.downloading||current.busy;
 $('telegram-start').disabled=blocked;$('telegram-refresh').disabled=t.working||current.busy;
 $('telegram-files').replaceChildren();
 for(const file of t.files){const row=element('div',undefined,'file');row.append(element('span',file.name+' · '+byteSize(file.bytes)));const download=button('Tải trên Mac',()=>act('telegram_download',{id:file.id}),'secondary',loading.key('telegram_download',{id:file.id}));download.disabled=blocked;row.append(download);$('telegram-files').append(row);}
 $('telegram-downloads').replaceChildren();
 for(const job of t.downloads){const row=element('div',undefined,'telegram-job');row.append(element('h3',job.name),element('p',job.message,'hint'));const progress=element('progress');progress.max=Math.max(1,job.bytes);progress.value=job.received;progress.setAttribute('aria-label','Tiến độ '+job.name);row.classList.toggle('is-active-download',['downloading','finalizing'].includes(job.state));if(job.state==='finalizing')progress.removeAttribute('value');row.append(progress,element('p',Math.floor(job.received/Math.max(1,job.bytes)*100)+'% · '+byteSize(job.received)+' / '+byteSize(job.bytes)+(job.state==='downloading'&&t.bytesPerSecond>0?' · '+byteSize(t.bytesPerSecond)+'/s':''),'hint'));
 const actions=element('div',undefined,'game-actions');
 if(job.state==='downloading')actions.append(button('Tạm dừng',()=>act('telegram_pause',{id:job.id}),'secondary',loading.key('telegram_pause',{id:job.id})));
 if(['paused','failed'].includes(job.state)){const resume=button('Tiếp tục trên Mac',()=>act('telegram_resume',{id:job.id}),'secondary',loading.key('telegram_resume',{id:job.id}));resume.disabled=blocked||!t.ready;actions.append(resume);}
 if(job.state==='complete'){const use=button('Dùng để ký',async()=>{await act('telegram_use',{id:job.id});dirty=false;tab('signing');},'primary',loading.key('telegram_use',{id:job.id}));use.disabled=blocked||current.readingIPA;actions.append(use);}
 row.append(actions);$('telegram-downloads').append(row);
 }
 if(!t.downloads.length)$('telegram-downloads').append(element('p','Chưa có IPA tải từ Telegram.','hint'));
}
$('telegram-link-form').addEventListener('submit',async event=>{event.preventDefault();try{await act('telegram_link',{link:$('telegram-link').value});toast('Mac đã nhận lệnh tải IPA từ Telegram.');}catch(error){showError(error);}});
$('telegram-refresh').addEventListener('click',()=>act('telegram_saved').catch(showError));

function renderCleanupControls(){
 $('cleanup-auto').disabled=!current||!!current.cleanup?.blocked||sending||reloadRequired;
}
function renderCleanup(c){
 if(!c)return;
 textIfChanged('cleanup-message',c.message||'Bấm một lần để tự dọn IPA cũ và xóa tiến độ hiển thị.');
 renderCleanupControls();
}
$('cleanup-auto').addEventListener('click',()=>act('cleanup_auto').catch(showError));

let serviceLoginEnabled=false,authPhase='',settingsDirty=false;
function renderServiceControls(){
 const blocked=!current||sending||reloadRequired||!!(current.busy||current.readingIPA||current.restoringDraft);
 for(const id of ['service-login','service-login-settings','permission-files','apple-save','connection-save','connection-check'])$(id).disabled=blocked;
 for(const id of ['telegram-connect','telegram-reconnect','telegram-auth-submit','telegram-disconnect'])$(id).disabled=blocked||!!current?.telegram?.working||!!current?.telegram?.downloading;
}
function renderService(data){
 for(const [name,ready,label]of [['backend',data.apiReady,data.apiReady?'Đã cấu hình':'Chưa cấu hình'],['telegram',data.telegram?.ready,data.telegram?.ready?'Đã kết nối':'Chưa kết nối'],['apple',data.transporter?.connectionSaved,data.transporter?.connectionSaved?'Đã lưu kết nối':'Chưa cấu hình']]){
  textIfChanged(name+'-overview',label);$(name+'-dot').classList.toggle('ready',!!ready);
 }
 if($('remote-url').value!==(data.webURL||''))$('remote-url').value=data.webURL||'';$('copy-web-url').disabled=!data.webURL;

 const service=data.service||{},signing=service.signing||{},login=service.loginStatus;
 serviceLoginEnabled=login==='enabled';
 textIfChanged('service-status','Chạy nền · '+(serviceLoginEnabled?'Đã bật tự chạy khi đăng nhập Mac':login==='requiresApproval'?'Đang chờ macOS cho phép tự chạy':'Chưa bật tự chạy khi đăng nhập Mac')+(service.loginMessage?' · '+service.loginMessage:''));
 textIfChanged('service-signing',(signing.stable?'Chữ ký cố định: ':'Chữ ký: ')+(signing.name||'Đang đọc thông tin chữ ký'));
 $('service-login').textContent=serviceLoginEnabled?'Tắt tự chạy khi đăng nhập Mac':'Bật tự chạy khi đăng nhập Mac';
 textIfChanged('service-permissions',data.credentialStatus+' Transporter CLI không cần Trợ năng hoặc Ghi màn hình.');
 textIfChanged('apple-status',data.transporter?.connectionStatus||'Chưa lưu kết nối Apple.');
 if(!settingsDirty&&document.activeElement!==$('connection-origin'))$('connection-origin').value=data.connection?.origin||'';
 renderServiceControls();
}
function renderTelegramSetup(t){
 const phase=t.phase||'setup';
 $('telegram-config-form').hidden=!['setup'].includes(phase);
 $('telegram-reconnect').hidden=phase!=='setup'||!t.hasSavedConnection;
 $('telegram-disconnect').hidden=['setup','closing'].includes(phase);
 const labels={phone:'Số điện thoại Telegram, gồm mã quốc gia (+84…)',code:'Mã Telegram gửi cho bạn',password:'Mật khẩu xác minh hai bước Telegram',email:'Email xác minh Telegram',emailCode:'Mã xác nhận gửi qua email'};
 $('telegram-auth-form').hidden=!labels[phase];
 if(authPhase!==phase){authPhase=phase;$('telegram-auth-value').value='';}
 $('telegram-auth-label').textContent=labels[phase]||'Mã xác nhận';
 $('telegram-auth-value').type=phase==='phone'?'tel':phase==='email'?'email':'password';
 textIfChanged('telegram-auth-help',phase==='qr'?'Phiên hiện tại đang chờ xác nhận QR đã yêu cầu trước đó. Hoàn tất bằng Telegram chính thức hoặc chờ phiên này hết hạn rồi đóng và kết nối lại bằng số điện thoại.':phase==='unsupported'?'Hoàn tất bước bổ sung trong ứng dụng Telegram chính thức.':'Thông tin xác nhận chỉ gửi đến dịch vụ trên Mac qua web này; không hiện lại sau khi gửi.');
 renderServiceControls();
}
$('service-login').addEventListener('click',()=>act('background_login',{enabled:!serviceLoginEnabled}).catch(showError));
for(const [id,permission]of [['service-login-settings','login'],['permission-files','files']])$(id).addEventListener('click',()=>act('open_mac_permission',{permission}).catch(showError));
$('connection-form').addEventListener('input',()=>settingsDirty=true);
$('connection-form').addEventListener('submit',async event=>{event.preventDefault();const secret=$('connection-secret').value;try{await act('settings_save',{origin:$('connection-origin').value,secret,confirmed:$('connection-confirm').checked});settingsDirty=false;}catch(error){showError(error);}finally{$('connection-secret').value='';$('connection-confirm').checked=false;}});
$('connection-check').addEventListener('click',()=>act('settings_verify').catch(showError));
$('telegram-config-form').addEventListener('submit',async event=>{event.preventDefault();const apiHash=$('telegram-api-hash').value;try{await act('telegram_connect',{apiID:$('telegram-api-id').value,apiHash});}catch(error){showError(error);}finally{$('telegram-api-hash').value='';}});
$('telegram-reconnect').addEventListener('click',()=>act('telegram_reconnect').catch(showError));
$('telegram-auth-form').addEventListener('submit',async event=>{event.preventDefault();const value=$('telegram-auth-value').value,phase=authPhase;$('telegram-auth-value').value='';try{await act('telegram_auth',{value,phase});}catch(error){showError(error);}});
$('telegram-disconnect').addEventListener('click',()=>act('telegram_disconnect').catch(showError));

$('apple-form').addEventListener('submit',async event=>{event.preventDefault();const username=$('apple-username').value,password=$('apple-password').value,provider=$('apple-provider').value,confirmed=$('apple-confirm').checked;try{await act('apple_connection_save',{username,password,provider,confirmed});$('apple-username').value='';$('apple-provider').value='';toast('Đã lưu kết nối Apple vào Keychain. Chưa Verify/upload IPA.');}catch(error){showError(error);}finally{$('apple-password').value='';$('apple-confirm').checked=false;}});

$('check-upload-status').addEventListener('click',()=>act('check_upload_status',{reviewID:current.review.id}).catch(showError));

$('manage').addEventListener('change',renderFiles);
$('copy-web-url').addEventListener('click',async()=>{if(!current?.webURL)return;try{await navigator.clipboard.writeText(current.webURL);toast('Đã sao chép địa chỉ web.');}catch{$('remote-url').focus();$('remote-url').select();toast('Chạm giữ địa chỉ để sao chép.');}});
try{const saved=sessionStorage.getItem('gameaccess.tab');if(saved)tab(saved);}catch{}
