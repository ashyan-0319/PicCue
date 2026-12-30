'use strict'
const {chromium}=require('playwright'),assert=require('node:assert/strict')
const path=require('node:path'),{pathToFileURL}=require('node:url')
const version=require('node:fs').readFileSync('Info.plist','utf8').match(/<key>CFBundleShortVersionString<\/key>\s*<string>([^<]+)<\/string>/)[1]
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,chromiumSandbox:true,args:['--disable-background-networking','--disable-extensions','--no-first-run','--disable-sync']})
 try{
  for(const width of [390,1100]){
   const p=await browser.newPage({offline:true,viewport:{width,height:800},colorScheme:width===390?'light':'dark'})
   const errors=[]
   p.setDefaultTimeout(3000)
   p.on('pageerror',e=>errors.push(e.message));p.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
   await p.goto(pathToFileURL(path.resolve('qa/Workflow.html')).href)
   assert.equal(await p.title(),'拾图 AI '+version+' · 离线使用指南')
   assert.doesNotMatch(await p.locator('body').innerText(),/批量收集|AI\s*批注|复制整组/)
   assert.equal(await p.locator('section img').count(),16)
   await p.evaluate(()=>Promise.all([...document.querySelectorAll('section img')].map(img=>img.decode())))
   assert.ok(await p.evaluate(()=>document.documentElement.scrollWidth===innerWidth))
   await p.getByRole('link',{name:'工具栏'}).click()
   await p.locator('#s1 .zoom').click()
   assert.ok(await p.locator('dialog').isVisible())
   await p.keyboard.press('Escape')
   assert.deepEqual(errors,[])
   await p.close()
   console.log('PASS offline guide',width)
  }
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
