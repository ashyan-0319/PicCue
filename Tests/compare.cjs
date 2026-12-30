const {chromium}=require('playwright'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path'),{pathToFileURL}=require('node:url')
;(async()=>{
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,chromiumSandbox:true,args:['--disable-background-networking','--disable-extensions','--no-first-run','--disable-sync']})
 try{
  const errors=[]
  for(const dark of [true,false]){
   const p=await browser.newPage({offline:true,viewport:dark?{width:980,height:610}:{width:480,height:340}})
   p.on('pageerror',e=>errors.push(e.message))
   p.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
   await p.goto(pathToFileURL(path.resolve('Web/Compare/index.html')).href)
   const fixture=fs.readFileSync('Web/Notes/example.png').toString('base64')
   await p.evaluate(async({fixture,dark})=>{
    await startPair([fixture,fixture],dark?'dark':'light',dark?'normal':'large')
    window.webkit={messageHandlers:{comparison:{postMessage:async data=>{window.image=data;return true}}}}
   },{fixture,dark})
   assert(await p.evaluate(()=>document.querySelector('header').scrollWidth<=innerWidth))
   assert.equal(await p.evaluate(()=>mode),'slide')
   await p.evaluate(()=>showDrop(0));assert(await p.isVisible('#drop .active'))
   await p.evaluate(()=>showDrop(-1));assert(await p.isHidden('#drop'))
   await p.keyboard.press('3');await p.waitForFunction(()=>mode==='diff')
   assert.equal(await p.evaluate(()=>pair.ratio),'0.00%')
   await p.keyboard.press('2')
   const r=await p.locator('#view').boundingBox()
   await p.mouse.move(r.x+r.width*.5,r.y+r.height*.5)
   await p.mouse.down();await p.mouse.move(r.x+r.width*.81,r.y+r.height*.44);await p.mouse.up()
   assert(Math.abs(await p.evaluate(()=>pos)-.81)<.01)
   await p.mouse.wheel(0,-120)
   await p.waitForFunction(()=>zoom>1)
   await p.click('#reset')
   assert.equal(await p.evaluate(()=>zoom),1)
   for(const key of ['1','2','3']){
    await p.keyboard.press(key)
    assert(await p.evaluate(()=>{
     const x=innerWidth*.3,y=innerHeight*.5
     zoomAt(.7,x,y)
     const els=mode==='pair'?[...document.querySelectorAll('figure img')]:[$('view')]
     if(!els.every(el=>el.style.transform==='scale(0.7)'))return false
     zoomAt(.1,x,y);if(zoom!==.25)return false
     zoomAt(8,x,y);if(zoom!==2)return false
     zoomAt(.5,x,1);if(zoom!==2)return false
     $('reset').click();return zoom===1&&$('reset').hidden
    }))
   }
   await p.keyboard.press('x');assert(await p.evaluate(()=>swapped))
   await p.click('#copy')
   assert(await p.evaluate(()=>window.image.startsWith('iVBOR')))
   await p.evaluate(async()=>{
    const tiny=canvas(60,40)
    await select('pair');pictures=[tiny,tiny];auto=pair=null;manual=false
    await select('diff')
   })
   assert.equal(await p.evaluate(()=>mode),'pair')
   await p.click('#align');await p.waitForFunction(()=>mode==='diff'&&manual)
   assert.equal(await p.evaluate(()=>pair.ratio),'0.00%')
   await p.evaluate(({fixture,dark})=>startPair([fixture],dark?'dark':'light',dark?'normal':'large'),{fixture,dark})
   assert(await p.evaluate(()=>[document.querySelector('header'),document.querySelector('.placeholder'),document.querySelector('footer')].every(el=>el.scrollWidth<=el.clientWidth+1&&el.scrollHeight<=el.clientHeight+1)))
   assert.equal(await p.textContent('#escape'),'Esc 收起')
   for(const op of ['later','file']){await p.click('#'+op);assert.equal(await p.evaluate(()=>window.image),op)}
   await p.screenshot({path:'qa/wait-'+(dark?'dark':'light')+'.png'})
   assert(await p.isVisible('#capture'));assert(await p.isHidden('#copy'))
   await p.click('#pins');assert.equal(await p.evaluate(()=>window.image),'pins')
   await p.click('#capture');assert.equal(await p.evaluate(()=>window.image),'capture')
   await p.close()
  }
  assert.deepEqual(errors,[]);console.log('PASS offline comparison, deferred capture, file and minimize controls, fallback, slider, copy, light, dark, narrow')
 }finally{await browser.close()}
})().catch(e=>{console.error(e);process.exitCode=1})
