'use strict';
// Test with synthetic images, stubbed native messages, offline browser and no public clipboard.
const {chromium}=require('playwright'),assert=require('node:assert/strict')
const fs=require('node:fs'),path=require('node:path'),{pathToFileURL}=require('node:url')
const fixture=name=>fs.readFileSync('Web/Notes/'+name+'.png').toString('base64')
const [base,ref]=['example','reference'].map(fixture)
const pageURL=pathToFileURL(path.resolve('Web/Notes/notes.html')).href
async function main(){
 const browser=await chromium.launch({executablePath:process.env.CHROME_PATH||'/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',headless:true,chromiumSandbox:true,args:['--disable-background-networking','--disable-extensions','--no-first-run','--disable-sync','--mute-audio']})
 const errors=[]
 try{
  const setup=async(width=1150,height=742,mode='inline',dark=false)=>{
   const p=await browser.newPage({offline:true,viewport:{width,height},locale:'zh-CN',colorScheme:dark?'dark':'light',reducedMotion:'reduce'})
   p.setDefaultTimeout(10500)
   p.on('pageerror',e=>errors.push(e.stack));p.on('request',r=>{if(/^https?:/.test(r.url()))errors.push(r.url())})
   await p.addInitScript(({base,ref})=>{
    window.events=[];window.clip={files:[ref]};window.fixture=ref;window.delay=0
    window.webkit={messageHandlers:{notes:{postMessage:async m=>{
     const {op}=m
     if(!['state','ready'].includes(op))events.push({op,index:m.index,text:m.text,png:m.image?.slice(0,12)})
     if(op==='trait'){
      const id=m.id||'fixture';
      return {id,traits:m.remove?[]:[{id,name:m.name,hint:m.hint}]}
     }
     if(op==='paste'){
      const saved=clip
      if(delay)await new Promise(done=>setTimeout(done,delay))
      return saved
     }
     if(op==='demo')return {files:[base,ref]}
     if(op==='openRefs')return {files:[ref,base]}
     if(op==='openBase')return {files:[ref]}
     if(op===window.refused)return {error:'测试拒绝写入'}
     if(op==='state')window.reported=m
     return {ok:true}
    }}}}
   },{base,ref})
   await p.goto(pageURL)
   const w=Math.min(width-128,542),h=Math.round(w*.575)
   await p.evaluate(payload=>noteApp.start(payload),{mode,image:mode==='inline'?base:null,frame:{x:(width-w)/2,y:(height-h)/2,w,h},options:{theme:'system',size:width<900?'large':'normal',density:width<900?'compact':'regular'}})
   await p.waitForSelector('#toolbar')
   return p
  }
  const drag=async(p,sel,x,y,a,b)=>{
   const r=await p.locator(sel).boundingBox()
   await p.mouse.move(r.x+x*r.width,r.y+y*r.height);await p.mouse.down()
   await p.mouse.move(r.x+a*r.width,r.y+b*r.height,{steps:8});await p.mouse.up()
  }
  const click=(p,s)=>p.locator(s).first().click()
  const added=async(p,n)=>p.waitForFunction(n=>!loading&&state.items[state.active]?.refs.length===n,n)
  const active=p=>p.evaluate(()=>state.active)
  const tags=p=>p.evaluate(()=>state.items[0].refs.map(features))
  const fit=async(p,sel)=>{
   await p.evaluate(()=>new Promise(done=>requestAnimationFrame(()=>requestAnimationFrame(done))))
   const problems=await p.evaluate(sel=>[...document.querySelectorAll(sel)].filter(b=>{
    if(!b.offsetWidth)return false
    const r=b.getBoundingClientRect(),pt=document.elementFromPoint(r.left+r.width/2,r.top+r.height/2)
    return r.x<0||r.right>innerWidth+1||r.y<0||r.bottom>innerHeight+1||!b.contains(pt)||b.scrollWidth>b.clientWidth+1
   }).map(b=>{const r=b.getBoundingClientRect();return [b.id,b.className,b.textContent,r.toJSON(),document.elementFromPoint(r.left+r.width/2,r.top+r.height/2)?.outerHTML.slice(0,80),b.scrollWidth,b.clientWidth,document.querySelector('.panelEnd')?.getBoundingClientRect().toJSON()]}),sel)
   assert.deepEqual(problems,[])
  }
  for(const [width,height,dark] of [[1150,742,false],[790,531,true],[640,460,true]]){
   const p=await setup(width,height,'inline',dark)
   assert.equal(await p.getAttribute('html','data-scheme'),dark?'dark':'light')
   await drag(p,'#shot',.955,.958,.697,.8)
   assert(await p.evaluate(()=>document.activeElement.matches('.comment')&&state.items[0].r.w>.24&&!isDemo()))
   assert.equal(await p.innerText('.threadTitle h2'),'右下区域')
   await p.keyboard.press('Meta+v');await added(p,1)
   assert.equal(await p.locator('.chipList').isVisible(),false)
   assert.deepEqual(await tags(p),[[]])
   await fit(p,'#toolbar button,.panelEnd button,.refTitle button,.disclose,.thumb')
   assert.deepEqual(await p.evaluate(()=>[...document.querySelectorAll('.refOps button')].map(b=>[b.dataset.do,b.textContent,b.getAttribute('aria-label'),b.querySelector('svg').getBoundingClientRect().width,b.offsetWidth])),[['grabref','','截参考图',16,32],['addref','','从文件添加参考图',16,32]])
   await p.keyboard.press('Enter');assert.equal(await active(p),-1)
   await click(p,'#preview');assert.equal(await p.locator('#sheet canvas').count(),1)
   assert.match(await p.textContent('#prompt'),/本处附有参考图。/)
   assert.doesNotMatch(await p.textContent('#prompt'),/只参考|只借用/)
   await click(p,'#download');await p.waitForFunction(()=>!copyBusy&&events.some(m=>m.op==='save'&&m.png.startsWith('iVBOR')))
   await click(p,'#showText');await click(p,'#send')
   assert.match(await p.evaluate(()=>events.find(m=>m.op==='text').text),/本处附有参考图。/)
   await p.keyboard.press('Escape');await click(p,'[data-pin="0"]')
   await click(p,'.disclose')
   assert.deepEqual(await p.locator('.chipList button').allTextContents(),['尺寸','颜色','风格','构图'])
   assert.equal(await p.locator('[data-do="custom"],input.custom').count(),0)
   await click(p,'[data-feature="0"]')
   await click(p,'[data-do="grabref"]');assert.equal(await p.evaluate(()=>events.at(-1).index),0)
   await p.evaluate(()=>noteApp.resume(0,fixture));await added(p,2)
   assert.deepEqual(await tags(p),[['尺寸'],[]])
   assert.match(await p.evaluate(()=>promptText()),/参考图 1 只借用尺寸。\n本处附有参考图 2。/)
   await click(p,'[data-ref="1"] .disclose');await click(p,'[data-ref="1"] [data-feature="1"]')
   await fit(p,'#toolbar button,.panelEnd button,[data-ref="1"] .chipList button')
   for(const id of [3,0,2])await click(p,'[data-ref="1"] [data-feature="'+id+'"]')
   assert.deepEqual(await tags(p),[['尺寸'],['尺寸','颜色','风格','构图']])
   assert.equal(await p.locator('[data-ref="1"] .refLabel').innerText(),'已选 4 项')
   assert.match(await p.evaluate(()=>promptText()),/参考图 2 只借用尺寸、颜色、风格、构图。/)
   await fit(p,'[data-ref="1"] .chipList button')
   for(const id of [2,0])await click(p,'[data-ref="1"] [data-feature="'+id+'"]')
   await p.focus('.comment')
   await p.keyboard.press('Enter')
   assert.deepEqual(await tags(p),[['尺寸'],['颜色','构图']])
   await click(p,'[data-pin="0"]')
   await click(p,'[data-ref="1"] .thumb');await drag(p,'#cropImage',.88,.86,.1,.65)
   await click(p,'#useCrop');assert(await p.evaluate(()=>Math.abs(state.items[0].refs[1].crop.h-.21)<.02))
   await click(p,'#undo');assert.equal(await p.evaluate(()=>state.items[0].refs[1].crop.h),1)
   await click(p,'#redo');assert(await p.evaluate(()=>state.items[0].refs[1].crop.h<.3))
   await click(p,'.done');await p.keyboard.press('Meta+Enter')
   await p.waitForFunction(()=>events.some(m=>m.op==='finish')&&!copyBusy)
   assert.equal(await p.evaluate(()=>events.filter(m=>m.op==='image'&&m.png.startsWith('iVBOR')).length),1)
   await p.evaluate(()=>noteApp.switchMode('board',{theme:'dark'},true))
   await fit(p,'#toolbar button')
   assert.deepEqual(await tags(p),[['尺寸'],['颜色','构图']])
   await p.close()
   console.log('PASS annotation, image-only, hidden optional traits, mixed references, crop, save, copy and reopen '+width+'×'+height)
  }
  for(const dark of [true,false]){
   const p=await setup(dark?640:1150,dark?460:742,'inline',dark)
   await drag(p,'#shot',.22,.25,.68,.55)
   await p.keyboard.press('Meta+o');await added(p,2)
   await click(p,'[data-ref="1"] .disclose')
   await click(p,'[data-ref="1"] .addTrait')
   await click(p,'#traitSave');assert(await p.isVisible('#traitError'))
   await p.fill('#traitName','圆角')
   await p.fill('#traitHint','保留原大小')
   await click(p,'#traitSave')
   assert.deepEqual(await tags(p),[[],['圆角']])
   const imageText=await p.evaluate(()=>{
    const p=CanvasRenderingContext2D.prototype,old=p.fillText,all=[];
    p.fillText=function(s,...rest){all.push(s);return old.call(this,s,...rest)}
    compose();p.fillText=old;return all.join('')
   })
   assert(imageText.includes('参考图 2 · 只参考圆角（保留原大小）'))
   assert((await p.evaluate(()=>promptText())).includes('参考图 2 只借用圆角（保留原大小）'))
   const chip=p.locator('[data-ref="1"] [data-custom]')
   await chip.click({button:'right'});await p.fill('#traitName','<圆角>');await click(p,'#traitSave')
   assert.deepEqual(await tags(p),[[],['<圆角>']])
   await chip.click({button:'right'});await click(p,'#traitDelete');await p.keyboard.press('Escape')
   assert(await p.isVisible('#traitDialog'));await click(p,'#traitDelete');await click(p,'#proceed')
   assert.deepEqual(await tags(p),[[],[]])
   await p.close()
  }
  console.log('PASS custom traits, reference isolation, both exports, rename, removal, cancel')
  const p=await setup(1100,720,'board')
  // Count actual image draws in both export layouts, including the case where
  // the only annotation is a point and the user supplied no reference image.
  const samples=await p.evaluate(()=>{
   const original=state.items,base=state.base,proto=CanvasRenderingContext2D.prototype;
   const draw=proto.drawImage,fill=proto.fillText;
   const ref=(tags=[])=>({...original[0].refs[0],tags});
   const point={r:rect(.24,.76,0,0),text:'向下移 8 px',refs:[]};
   const tall={...ref(),crop:rect(.1,0,.19,1)}
   const cases=[
    original,
    [point],
    [{...original[0],refs:[ref()],text:''}],
    [{...original[0],refs:[ref(['颜色']),ref(['风格','构图'])],text:'保留文案。'},point],
    Array.from({length:5},()=>point),
    [{...point,refs:[ref(['颜色'])]},point,point,point],
    [{...original[0],refs:Array.from({length:12},()=>ref(['尺寸','颜色','风格','构图']))},point],
    Array.from({length:8},(_,i)=>({...point,text:'保持位置与字体'.repeat(40),refs:i===0?Array(12).fill(tall):[]}))
   ];
   try{
    return cases.map((items,index)=>{
     state.items=items;
     const pictures=[],labels=[];
     proto.drawImage=function(im,...args){pictures.push({source:im===base?'base':'ref',args});return draw.call(this,im,...args)};
     proto.fillText=function(s,...args){labels.push(s);return fill.call(this,s,...args)};
     const canvas=compose();
     const crops=items.flatMap(n=>n.refs.map(a=>Object.values(cropPart(a.im,a.crop))));
     return {pictures,labels,crops,pixels:canvas.width*canvas.height,example:index===0||index===3?canvas.toDataURL().split(',')[1]:null}
    })
   }finally{proto.drawImage=draw;proto.fillText=fill;state.items=original}
  })
  for(const [index,{pictures,labels,crops,example}] of samples.entries()){
   assert.deepEqual(pictures.map(p=>p.source),['base',...crops.map(()=>'ref')])
   assert.equal(pictures[0].args.length,4)
   assert(samples[index].pixels<14600000)
   if(crops.length>=2){
    let prevBottom=pictures[0].args[1]+pictures[0].args[3]
    for(const pic of pictures.slice(1)){
     const [x,y,w,h]=pic.args.slice(-4)
     assert(y>prevBottom && x>=0 && x+w<=1480)
     prevBottom=y+h
    }
   }
   assert.deepEqual(pictures.slice(1).map(p=>p.args.slice(0,4)),crops)
   assert.equal(labels.some(label=>label.includes('原图局部')),false)
   if(!crops.length)assert(!labels.some(label=>label.includes('参考图')))
   for(let i=1;i<pictures.length;i++){
    const [sx,sy,sw,sh,x,y,w,h]=pictures[i].args
    assert(Math.abs(sw/sh-w/h)<1e-6 && w>0 && h>0)
    for(const prev of pictures.slice(1,i)){
     const [a,b,c,d]=prev.args.slice(-4)
     assert(x>=a+c||a>=x+w||y>=b+d||b>=y+h)
    }
   }
   if(example){fs.mkdirSync('qa',{recursive:true});fs.writeFileSync('qa/compose-'+index+'.png',Buffer.from(example,'base64'))}
  }
  assert(samples[3].labels.join('').includes('参考图 2 · 只参考风格、构图'))
  assert(samples[3].labels.includes('保留文案。')&&samples[3].labels.includes('向下移 8 px'))
  assert(samples[3].pictures[1].args[6]>1300)
  console.log('PASS single original, vertical layout, 12 portraits, crop integrity, no overlap and bounded canvas')
  await click(p,'#preview')
  assert(await p.isHidden('#arrangement'))
  await p.keyboard.press('Escape')
  assert.equal(await p.innerText('.threadTitle h2'),'预订按钮')
  await click(p,'[data-pin="1"]');assert.equal(await p.innerText('.threadTitle h2'),'地点说明')
  await p.fill('.comment','312123');await p.keyboard.press('Meta+v');await added(p,1)
  await p.keyboard.press('Enter');await p.keyboard.press('Meta+v')
  assert.match(await p.innerText('#toast'),/先点编号/)
  assert(await p.evaluate(()=>isDemo()&&state.items[1].text==='312123'&&state.items[1].refs.length===1))
  await click(p,'[data-pin="0"]')
  await p.evaluate(()=>{clip={text:'绝不能串到下一条'};delay=450;window.waiting=importFrom('paste')})
  await click(p,'[data-pin="1"]');await p.evaluate(()=>waiting)
  assert.equal(await p.inputValue('.comment'),'312123')
  assert.match(await p.innerText('#toast'),/目标已改变/)
  await p.evaluate(()=>{window.waiting=importFrom('paste');document.querySelector('.comment').setSelectionRange(1,2)})
  await p.evaluate(()=>waiting)
  assert.equal(await p.inputValue('.comment'),'312123')
  await p.evaluate(()=>{delay=0;document.querySelector('.comment').dispatchEvent(new CompositionEvent('compositionstart',{bubbles:true}))})
  await p.keyboard.press('Meta+Enter');assert.equal(await p.evaluate(()=>events.filter(m=>m.op==='image').length),0)
  await p.evaluate(()=>document.querySelector('.comment').dispatchEvent(new CompositionEvent('compositionend',{bubbles:true})))
  await p.fill('.comment','下移 8 px <script> & 保持颜色')
  await p.keyboard.press('Enter')
  assert.match(await p.innerText('#threads'),/<script> & 保持颜色/)
  assert.equal(await p.locator('#threads script').count(),0)
  await click(p,'[data-index="1"] .collapsed')
  assert.equal(await p.inputValue('.comment'),'下移 8 px <script> & 保持颜色')
  await p.keyboard.press('Enter')
  await p.evaluate(()=>{window.refused='image'})
  await p.keyboard.press('Meta+Enter');await p.waitForSelector('#out[open]')
  assert.match(await p.innerText('#toast'),/拒绝写入/)
  assert.equal(await p.evaluate(()=>reported.dirty),true)
  await p.keyboard.press('Escape')
  await p.evaluate(()=>{window.refused=null})
  await p.keyboard.press('Meta+Enter')
  await p.waitForFunction(()=>events.at(-1).op==='remember'&&!copyBusy)
  await click(p,'[data-pin="0"]')
  await p.fill('.comment','新的未保存草稿')
  await click(p,'#load');await click(p,'#decision [data-close]')
  assert.equal(await p.inputValue('.comment'),'新的未保存草稿')
  await p.evaluate(()=>noteApp.switchMode('board',{theme:'light'},true))
  assert(await p.evaluate(()=>!promptText().includes('新的未保存草稿')&&promptText().includes('312123')===false&&promptText().includes('下移 8 px')))
  console.log('PASS fixture titles, deliberately delayed paste, composition, escaped text, cancellation and restored copy')
  await click(p,'#load');await click(p,'#proceed');await p.waitForFunction(()=>!isDemo()&&!state.items.length)
  await click(p,'#whole');await click(p,'[data-do=addref]');await added(p,2)
  assert.deepEqual(await p.evaluate(()=>state.items[0].refs.map(r=>r.im.naturalWidth)),[1030,await p.evaluate(()=>demoBase.naturalWidth)])
  const prior=await p.evaluate(()=>promptText())
  for(const [width,height] of [[1100,720],[640,460]]){
   await p.setViewportSize({width,height})
   assert(await p.evaluate(()=>[...document.querySelectorAll('.reference')].every(r=>r.querySelector('.thumb').clientWidth>r.clientWidth*.97)))
   await click(p,'#preview')
   assert(await p.isVisible('#arrangement'))
   assert.equal(await p.getAttribute('#vertical','aria-pressed'),'true')
   assert(await p.evaluate(()=>$('out').scrollWidth<=$('out').clientWidth+1 && $('receipt').scrollHeight>$('receipt').clientHeight))
   const aspect=()=>p.evaluate(()=>previewCanvas.height/previewCanvas.width)
   const tall=await aspect()
   await click(p,'#compact')
   assert(await aspect()<tall)
   await click(p,'#showText');assert(await p.isHidden('#arrangement'))
   assert.equal(await p.evaluate(()=>promptText()),prior)
   await click(p,'#showImage')
   assert.equal(await p.getAttribute('#compact','aria-pressed'),'true')
   await click(p,'#vertical');assert.equal(await aspect(),tall)
   await p.keyboard.press('Escape')
  }
  await p.setViewportSize({width:1100,height:720})
  console.log('PASS large sidebar and preview layout selection, preserved instructions, compact and vertical at two widths')
  await p.evaluate(async()=>{
   const dt=new DataTransfer();dt.items.add(new File([Uint8Array.from(atob(fixture),v=>v.charCodeAt(0))],'test.png',{type:'image/png'}))
   document.querySelector('[data-pin="0"]').dispatchEvent(new DragEvent('drop',{dataTransfer:dt,bubbles:true,cancelable:true}))
  })
  await added(p,3)
  await p.evaluate(()=>attach([new File(['not an image'],'input.txt',{type:'text/plain'})],0))
  assert.match(await p.innerText('#toast'),/PNG/)
  await p.evaluate(()=>attach(Array(10).fill(fixture),0))
  assert.match(await p.innerText('#toast'),/12 张/)
  assert.equal(await p.evaluate(()=>state.items[0].refs.length),3)
  await click(p,'[data-ref="2"] [data-do=delref]');await added(p,2);await click(p,'#undo');await added(p,3)
  await click(p,'.done');await click(p,'#help');await p.waitForSelector('#tips[open]');await p.keyboard.press('Escape')
  await p.evaluate(()=>{noteApp.preferences({theme:'dark',density:'compact',size:'large'})})
  assert.equal(await p.getAttribute('html','data-scheme'),'dark')
  await p.close()
  for (const [width,height] of [[1100,720],[640,460]]){
   const x=await setup(width,height,'board',true)
   await x.evaluate(async()=>{await replaceBase(fixture,'/Users/demo/原图.png')})
   await x.waitForSelector('#fileHint .pathChoice')
   await click(x,'#whole')
   assert((await x.locator('.comment').getAttribute('placeholder')).includes('Ctrl+V'))
   await x.evaluate(()=>{clip={files:[fixture],paths:['/Users/demo/设计 & <组件>/卡片.png']}})
   await x.keyboard.press('Control+v');await added(x,1)
   await x.screenshot({path:'qa/path-'+width+'.png'})
   assert(!await x.evaluate(()=>promptText().includes('/Users/')))
   const h=await x.evaluate(()=>compose().height)
   await click(x,'.reference .pathChoice')
   assert(await x.evaluate(()=>promptText().includes('设计 & <组件>/卡片.png')&&!promptText().includes('原图.png')))
   await click(x,'#fileHint .pathChoice')
   assert(await x.evaluate(()=>promptText().includes('原图.png')))
   assert(await x.evaluate(()=>compose().height)>h)
   await click(x,'#undo');assert(!await x.evaluate(()=>promptText().includes('原图.png')))
   await click(x,'#undo');assert(!await x.evaluate(()=>promptText().includes('/Users/')))
   await x.close()
  }
  console.log('PASS Ctrl+V, path opt-in per reference and original, text and image output, escaping and undo')
  assert.deepEqual(errors,[])
  console.log('PASS drop, mixed sizes, file selection, group limit, undo, local preferences and no network requests')
 }finally{await browser.close()}
}
main().catch(e=>{console.error(e);process.exitCode=1})
