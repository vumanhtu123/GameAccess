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
  assert.deepEqual(errors,[]);console.log('PASS: '+checks+' responsive tab checks, search, rename, safe delete cancellation, unsaved form navigation, file picker, signing mode, warning acknowledgement, hard-error blocking download Pause, batch preview/validation/single dispatch, progress and per-artifact selection; no live service or Apple calls.');console.log('Screenshots: '+shots);
 }finally{await browser.close();await fixture.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
