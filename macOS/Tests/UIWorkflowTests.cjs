'use strict';
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {chromium}=require('playwright');
const {createFixtureServer,initialState}=require('./UIFixture.cjs');
(async()=>{
 const fixture=await createFixtureServer();const shots=process.env.UI_SCREENSHOTS||'/tmp/gameaccess-ui-review';fs.mkdirSync(shots,{recursive:true});
 const browser=await chromium.launch({headless:true,executablePath:process.env.UI_CHROME||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',args:['--disable-background-networking','--disable-component-update','--no-first-run']});
 const errors=[];let checks=0;
 async function newPage(width,height){const context=await browser.newContext({viewport:{width,height},deviceScaleFactor:1,hasTouch:width<801,isMobile:width<801});await context.route('**/*',r=>new URL(r.request().url()).origin===fixture.base?r.continue():r.abort());const page=await context.newPage();page.on('pageerror',e=>errors.push(e.message));page.on('console',m=>{if(m.type()==='error')errors.push(m.text());});await page.goto(fixture.base);await page.locator('.game').first().waitFor();return page;}
 async function nav(page,id){await page.locator('nav [data-tab="'+id+'"]').click();await page.locator('#'+id+'.active').waitFor();assert.equal(await page.locator('nav button.active').count(),1);assert.equal(await page.locator('nav button[aria-current=page]').getAttribute('data-tab'),id);}
 try{
  for(const [width,height]of [[360,800],[390,844],[768,1024],[1440,1050]]){
   fixture.reset();const page=await newPage(width,height);
   assert.equal(await page.locator('.game').count(),6);
   for(const id of ['history','signing','review','telegram','progress','settings']){
    await nav(page,id);
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,'horizontal overflow '+width+' '+id);
    await page.screenshot({path:path.join(shots,width+'-'+id+'.png'),fullPage:true});checks++;
   }
   assert.equal(fixture.actions.length,0,'navigation must not mutate data');
   await nav(page,'review');assert.equal(await page.locator('#review-notice').isVisible(),false);await nav(page,'history');assert.equal(await page.locator('#review-notice').isVisible(),true);
   await nav(page,'history');
   await page.locator('#search').fill('not-found');assert.equal(await page.locator('.game').count(),0);await page.locator('#search').fill('');assert.equal(await page.locator('.game').count(),6);
   const first=page.locator('.game').first();await first.locator('button[aria-label^="Đổi tên"]').click();await page.locator('#rename-input').fill('Tên đã đổi');await page.locator('#confirm-rename').click();await page.locator('#rename-dialog').waitFor({state:'hidden'});assert.equal(fixture.state.games[0].name,'Tên đã đổi');assert.equal(fixture.state.games[0].id,'fixture-game-0');
   await first.getByRole('button',{name:'Xóa khỏi history…'}).click();await page.locator('#cancel-delete').click();assert.equal(fixture.actions.filter(a=>a.action==='delete').length,0);
   await nav(page,'signing');await page.locator('#version').fill('2.5.0');await nav(page,'settings');await nav(page,'signing');assert.equal(await page.locator('#version').inputValue(),'2.5.0');
   await page.locator('[data-browse="input"]').click();await page.locator('#browser-list .browser-item').first().waitFor();assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await page.screenshot({path:path.join(shots,width+'-file-picker.png'),fullPage:true});await page.locator('#close-browser').click();
   await page.locator('#inject').selectOption('false');assert.equal(await page.locator('#injection-options').isVisible(),false);await page.locator('#inject').selectOption('true');assert.equal(await page.locator('#injection-options').isVisible(),true);
   await nav(page,'review');await page.locator('#deliver').click();assert.equal(await page.locator('#confirm-deliver').isDisabled(),true);await page.locator('#accept-warnings').check();assert.equal(await page.locator('#confirm-deliver').isEnabled(),true);await page.screenshot({path:path.join(shots,width+'-upload-dialog.png'),fullPage:false});await page.locator('#accept-warnings').uncheck();assert.equal(await page.locator('#confirm-deliver').isDisabled(),true);await page.locator('#cancel-deliver').click();assert.equal(fixture.actions.filter(a=>a.action==='deliver_review').length,0);
   await page.context().close();
  }
  fixture.reset();let state=initialState();state.review.state='verify_failed';state.review.canDeliver=false;state.review.verification.errors=['=======================================','VERIFY FAILED with 1 errors','The binary is invalid. (90125)','code : 90125','description : The binary is invalid.'];state.review.verification.state='failed';fixture.setState(state);
  let page=await newPage(390,844);await nav(page,'review');assert.equal(await page.locator('#deliver').isVisible(),false);assert.match(await page.locator('#outcome-summary').innerText(),/binary is invalid/);await page.locator('#outcome-details').click();await page.screenshot({path:path.join(shots,'390-review-error.png'),fullPage:true});await page.context().close();
  fixture.reset();state=initialState();state.telegram.downloading=true;state.telegram.downloads[0].state='downloading';state.telegram.downloads[0].received=1024**3;state.telegram.bytesPerSecond=10*1024**2;fixture.setState(state);
  page=await newPage(390,844);await nav(page,'telegram');assert.equal(await page.getByRole('button',{name:'Tạm dừng',exact:true}).isEnabled(),true);assert.equal(await page.locator('#telegram-start').isDisabled(),true);await page.screenshot({path:path.join(shots,'390-telegram-downloading.png'),fullPage:true});await page.context().close();
  fixture.reset();page=await newPage(390,844);await nav(page,'signing');
  await page.locator('#batchCount').selectOption('5');await page.locator('#version').fill('2.5.0');await page.locator('#build').fill('100');
  assert.match(await page.locator('#batch-preview').innerText(),/100 → 101 → 102 → 103 → 104/);
  await nav(page,'history');await nav(page,'signing');assert.equal(await page.locator('#batchCount').inputValue(),'5');
  await page.locator('#build').fill('1.2');await page.locator('#sign').click();assert.equal(fixture.actions.filter(a=>a.action==='sign').length,0);
  await page.locator('#build').fill('100');await page.locator('#sign').click();await page.locator('#signing-batch').waitFor();
  assert.equal(fixture.actions.filter(a=>a.action==='sign').length,1);const payload=fixture.actions.find(a=>a.action==='sign');assert.equal(payload.form.batchCount,5);assert.equal(payload.form.version,'2.5.0');assert.equal(payload.form.build,'100');
  assert.equal(await page.locator('#batch-count').innerText(),'0/5 IPA');assert.equal(await page.locator('#sign').isDisabled(),true);
  await page.screenshot({path:path.join(shots,'390-batch-signing.png'),fullPage:true});await page.context().close();
  fixture.reset();state=initialState();state.games[0].artifacts=Array.from({length:5},(_,i)=>({id:'artifact-'+i,build:String(100+i),version:'2.5.0',fileName:'Fixture-b'+(100+i)+'.ipa'}));fixture.setState(state);
  page=await newPage(390,844);await page.locator('.game').first().locator('summary').click();assert.equal(await page.locator('.batch-artifact').count(),5);
  await Promise.all([page.waitForResponse(r=>r.url().endsWith('/api/action')),page.locator('.batch-artifact').first().getByRole('button',{name:'Duyệt IPA'}).click()]);assert.equal(fixture.actions.at(-1).artifactID,'artifact-0');assert.equal(fixture.actions.at(-1).gameID,'fixture-game-0');await page.context().close();
  fixture.reset();state=initialState();state.review.state='delivery_requested';state.review.canDeliver=false;state.review.canVerify=false;state.review.deliveryReport={errors:[],warnings:['java.lang.IllegalArgumentException: eTags cannot be empty. (-18000)'],exitCode:0};fixture.setState(state);
  page=await newPage(390,844);await nav(page,'review');assert.match(await page.locator('#outcome-title').innerText(),/eTags/);assert.equal(await page.locator('#deliver').isVisible(),false);await page.screenshot({path:path.join(shots,'390-upload-etags-warning.png'),fullPage:true});await page.context().close();
  fixture.reset();page=await newPage(390,844);await nav(page,'telegram');
  assert.equal(await page.locator('#telegram-export-send').isDisabled(),true);
  await page.locator('[data-browse="telegramIPA"]').click();await page.locator('#browser-list .select-file').first().click();await page.locator('#browser').waitFor({state:'hidden'});
  assert.match(await page.locator('#telegram-export-file').innerText(),/Build 104/);
  await page.locator('#telegram-export-username').fill('@fixtureuser');await page.locator('#telegram-recipient-check').click();await page.waitForFunction(()=>document.getElementById('telegram-recipient-result').textContent.includes('Fixture Recipient'));
  assert.match(await page.locator('#telegram-recipient-result').innerText(),/Fixture Recipient/);
  assert.equal(fixture.actions.filter(x=>x.action==='telegram_send_ipa').length,0);
  await page.locator('#telegram-export-send').click();assert.match(await page.locator('#telegram-send-summary').innerText(),/Chosen IPA/);await page.locator('#cancel-telegram-send').click();
  assert.equal(fixture.actions.filter(x=>x.action==='telegram_send_ipa').length,0);
  await page.locator('#telegram-export-username').fill('@differentuser');assert.equal(await page.locator('#telegram-export-send').isDisabled(),true);
  await page.locator('#telegram-export-username').fill('@fixtureuser');await page.locator('#telegram-export-send').click();
  assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await page.screenshot({path:path.join(shots,'390-send-one-ipa-telegram.png'),fullPage:false});
  await page.locator('#confirm-telegram-send').click();await page.locator('#telegram-send-dialog').waitFor({state:'hidden'});
  const sentIPA=fixture.actions.filter(x=>x.action==='telegram_send_ipa');assert.equal(sentIPA.length,1);assert.equal(sentIPA[0].confirmed,true);assert.equal(sentIPA[0].selectionID,'fixture-send-selection');
  assert.match(await page.locator('#telegram-uploads').innerText(),/xác nhận gửi/);await page.context().close();
  function deliveryFixture(verified=false,already=0){const state=initialState();const items=Array.from({length:5},(_,i)=>{const sent=i>=5-already;return {id:'delivery-review-'+i,version:'2.5.0',build:String(100+i),bundleID:'com.example.cdht',fileName:'Fixture-b'+(100+i)+'.ipa',sha256:String(i+1).repeat(64),verificationID:'delivery-verification-'+i,state:sent?'delivery_requested':verified?'verified':'ready',sharedVerify:verified&&!sent&&i!==4,needsVerify:!sent&&!verified&&i===4-already,canDeliver:!sent&&verified,canSelect:true,message:sent?'CLI đã báo gửi':'IPA đã kiểm tra',errors:[],warnings:['Fixture warning for Build '+(100+i)]};});state.deliveryBatch={available:true,prepared:true,id:'fixture-delivery-batch',gameID:'fixture-game-0',name:'Five IPA batch',total:5,uploaded:already,uncertain:0,items,canPrepare:false,canVerify:!verified,representativeBuild:String(104-already),sharedVerified:verified,verifyCount:verified?0:1,canDeliver:verified,deliverCount:verified?5-already:0};return state;}
  fixture.reset();fixture.setState(deliveryFixture());page=await newPage(390,844);await nav(page,'review');
  assert.equal(await page.locator('.delivery-batch-item').count(),5);assert.equal(await page.locator('#handoff').isVisible(),false);assert.equal(await page.locator('#deliver').isVisible(),false);
  await page.locator('#batch-verify').click();assert.match(await page.locator('#batch-dialog-title').innerText(),/Verify 1 IPA đại diện/);await page.locator('#cancel-batch-delivery').click();assert.equal(fixture.actions.filter(x=>x.action==='verify_delivery_batch').length,0);
  await page.locator('#batch-verify').click();await page.locator('#confirm-batch-delivery').click();await page.locator('#batch-delivery-dialog').waitFor({state:'hidden'});assert.equal(fixture.actions.filter(x=>x.action==='verify_delivery_batch').length,1);assert.equal(fixture.actions.filter(x=>x.action==='deliver_delivery_batch').length,0);
  await page.locator('#batch-deliver').click();assert.equal(await page.locator('#confirm-batch-delivery').isDisabled(),true);assert.equal(await page.locator('#batch-dialog-warnings h4').count(),5);await page.locator('#batch-accept-warnings').check();assert.equal(await page.locator('#confirm-batch-delivery').isEnabled(),true);await page.locator('#cancel-batch-delivery').click();assert.equal(fixture.actions.filter(x=>x.action==='deliver_delivery_batch').length,0);
  await page.locator('#batch-deliver').click();await page.locator('#batch-accept-warnings').check();await page.screenshot({path:path.join(shots,'390-confirm-five-ipa-upload.png'),fullPage:false});await page.locator('#confirm-batch-delivery').click();await page.locator('#batch-delivery-dialog').waitFor({state:'hidden'});
  let batchRequest=fixture.actions.find(x=>x.action==='deliver_delivery_batch');assert.equal(batchRequest.manifest.length,5);assert.deepEqual(batchRequest.manifest.map(x=>x.reviewID),Array.from({length:5},(_,i)=>'delivery-review-'+i));assert.equal(await page.locator('#delivery-batch-count').innerText(),'5/5 CLI đã gửi');assert.equal(await page.locator('#batch-deliver').isVisible(),false);await page.context().close();
  for(const width of [360,1440]){
   fixture.reset();fixture.setState(deliveryFixture(true,1));page=await newPage(width,900);await nav(page,'review');assert.equal(await page.locator('#delivery-batch-count').innerText(),'1/5 CLI đã gửi');assert.equal(await page.locator('#delivery-batch-order-warning').isVisible(),true);assert.match(await page.locator('#batch-deliver').innerText(),/4 IPA/);
   await page.locator('#batch-deliver').click();assert.match(await page.locator('#batch-dialog-title').innerText(),/gửi 4 IPA/);await page.locator('#batch-accept-warnings').check();assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);await page.screenshot({path:path.join(shots,width+'-confirm-four-remaining-ipa.png'),fullPage:false});await page.locator('#confirm-batch-delivery').click();await page.locator('#batch-delivery-dialog').waitFor({state:'hidden'});
   batchRequest=fixture.actions.find(x=>x.action==='deliver_delivery_batch');assert.equal(batchRequest.manifest.length,4);assert.equal(batchRequest.manifest.some(x=>x.reviewID==='delivery-review-4'),false);assert.equal(await page.locator('#delivery-batch-count').innerText(),'5/5 CLI đã gửi');await page.context().close();
  }
  assert.deepEqual(errors,[]);console.log('PASS: '+checks+' responsive tab checks, search, rename, safe delete cancellation, unsaved form navigation, file picker, signing mode, warning acknowledgement, hard-error blocking download Pause, batch preview/validation/single dispatch, progress, per-artifact selection, separate batch Verify/Upload confirmation, all warning acknowledgements, five-item manifests and skipping already-sent items; no live service or Apple calls.');console.log('Screenshots: '+shots);
 }finally{await browser.close();await fixture.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
