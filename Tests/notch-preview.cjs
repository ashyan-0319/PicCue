const {chromium}=require('playwright'),assert=require('node:assert/strict')
const path=require('node:path'),{pathToFileURL}=require('node:url')
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,chromiumSandbox:true,args:['--disable-background-networking','--disable-extensions','--no-first-run','--disable-sync']})
 try{
  for(const width of [1100,400]){
   const p=await browser.newPage({offline:true,viewport:{width,height:795}})
   const errors=[]
   p.on('pageerror',e=>errors.push(e.message))
   p.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
   await p.goto(pathToFileURL(path.resolve('qa/Notch.html')).href)
   await p.evaluate(()=>document.querySelector('img').decode())
   await p.hover('#edge')
   await p.waitForTimeout(600)
   assert.equal(await p.evaluate(()=>document.getElementById('mask').offsetWidth),768)
   await p.screenshot({path:'qa/demo'+width+'.png'})
   await p.mouse.move(5,5)
   await p.waitForTimeout(670)
   assert.equal(await p.evaluate(()=>document.getElementById('mask').offsetWidth),195)
   assert.deepEqual(errors,[])
   console.log('PASS hover preview',width)
  }
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
