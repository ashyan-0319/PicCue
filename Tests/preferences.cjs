'use strict'
const {chromium}=require('playwright'),assert=require('node:assert/strict')
const path=require('node:path'),{pathToFileURL}=require('node:url')
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,chromiumSandbox:true,args:['--disable-background-networking','--disable-extensions','--no-first-run','--disable-sync']})
 try{
  for(const [width,height,theme] of [[880,640,'dark'],[680,496,'light']]){
   const p=await browser.newPage({offline:true,viewport:{width,height}})
   p.setDefaultTimeout(3000)
   const errors=[]
   p.on('pageerror',e=>{errors.push(e.message);console.error(e.message)})
   p.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
   await p.addInitScript(theme=>{
    window.contactEmail=theme==='dark'?'demo@example.com':''
    window.initialPrefs={theme,size:theme==='light'?'large':'normal'}
    window.webkit={messageHandlers:{ash:{postMessage:m=>{window.lastOp=m.op;if(m.op==='preferences')window.saved=JSON.parse(m.value)}}}}
   },theme)
   await p.goto(pathToFileURL(path.resolve('Web/index.html')).href)
   assert.deepEqual(errors,[])
   for(const id of ['appearance','general','history','keys','export','about','toolbar']){
    await p.click('[data-page='+id+']')
    assert.equal(await p.getAttribute('.prefNav [aria-pressed=true]','data-page'),id)
    assert(!/批量收集|AI 批注|复制整组/.test(await p.innerText('body')))
    assert(await p.evaluate(()=>$('prefBody').scrollWidth<=$('prefBody').clientWidth+1))
   }
   await p.fill('#prefSearch','作者')
   assert.equal(await p.textContent('#aboutAuthor'),'ash.yan')
   assert.equal(await p.textContent('#authorProfile'),'github.com/ashyan-0319')
   await p.click('#authorProfile')
   assert.equal(await p.evaluate(()=>window.lastOp),'authorProfile')
   if(theme==='dark'){
    assert.equal(await p.textContent('#emailAuthor'),'demo@example.com')
    await p.click('#emailAuthor')
    assert.equal(await p.evaluate(()=>window.lastOp),'emailAuthor')
    await p.click('#copyContact')
    assert.equal(await p.evaluate(()=>window.lastOp),'copyContact')
    await p.evaluate(()=>window.ashReceive('contactStatus','copied'))
    assert.equal(await p.textContent('#contactStatus'),'已复制邮箱')
   }else{
    assert.equal(await p.locator('#emailAuthor,#copyContact').count(),0)
    assert(!(await p.innerText('#prefBody')).includes('邮箱'))
   }
   await p.screenshot({path:'qa/about-'+theme+'.png'})
   await p.fill('#prefSearch','')
   await p.click('[data-page=history]')
   assert(!await p.isChecked('#pref-keepHistory'))
   await p.click('#pref-keepHistory')
   assert.equal(await p.locator('#pref-historyEntry option').count(),2)
   await p.selectOption('#pref-historyEntry','menu')
   assert(await p.evaluate(()=>saved.historyEntry==='menu'))
   await p.selectOption('#pref-historyEntry','both')
   assert(await p.evaluate(()=>saved.keepHistory && saved.historyEntry==='both'))
   await p.screenshot({path:'qa/history-prefs-'+theme+'.png'})
   await p.click('[data-page=toolbar]')
   await p.screenshot({path:'qa/web-'+theme+'.png'})
   assert.equal(await p.locator('[data-switch]').count(),15)
   await p.click('[data-switch=pen]')
   assert(!await p.evaluate(()=>saved.toolbar.includes('pen')))
   const a=await p.locator('[data-id=select]').boundingBox(),b=await p.locator('[data-id=rect]').boundingBox()
   await p.mouse.move(a.x+9,a.y+10);await p.mouse.down();await p.mouse.move(b.x+9,b.y+10,{steps:7});await p.mouse.up()
   assert.equal(await p.evaluate(()=>saved.toolbar[0]),'rect')
   await p.keyboard.press('ArrowLeft');assert.equal(await p.evaluate(()=>saved.toolbar[0]),'select')
   await p.click('#restoreTools');assert.equal(await p.evaluate(()=>saved.toolbar.length),15)
   await p.click('[data-page=appearance]');await p.click('[data-theme=system]')
   await p.emulateMedia({colorScheme:'light'});await p.waitForFunction(()=>document.documentElement.dataset.scheme==='light')
   await p.fill('#prefSearch','排序');assert(await p.isVisible('#toolOptions'))
   await p.click('#prefReset');await p.click('#doReset')
   assert(await p.evaluate(()=>saved.theme==='dark'&&!saved.toolbar))
   assert.deepEqual(errors,[]);await p.close()
  }
  console.log('PASS settings, dark/light, narrow, visibility, pointer reorder, keyboard, shortcuts, reset')
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
