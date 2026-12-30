'use strict';
const $=id=>document.getElementById(id);
const canvas=(width,height)=>Object.assign(document.createElement('canvas'),{width,height});
for(const i of document.querySelectorAll('[data-icon]'))i.outerHTML='<svg aria-hidden="true" viewBox="0 0 24 24">'+glyphs[i.dataset.icon]+'</svg>';
const display=document.querySelector('canvas'),divider=$('divider');
let pictures=[],mode='pair',pair=null,manual=false,pos=.5,auto=null,waiting=false,swapped=false,noticeTimer;
let generation=0,zoom=1;
function showDrop(index){
 $('drop').hidden=index<0;
 $('drop').lastElementChild.textContent=pictures.length===1?'松开加入对比':'替换右图';
 [...$('drop').children].forEach((el,i)=>el.classList.toggle('active',index===i))
}
function native(action){return window.webkit.messageHandlers.comparison.postMessage(action)}
$('capture').onclick=$('recapture').onclick=()=>native('capture');
for(const action of ['pins','file','later'])$(action).onclick=()=>native(action);
function magnify(value,x=.5,y=.5){
 zoom=Math.min(6,Math.max(.25,value));
 for(const el of document.querySelectorAll('figure img,#view')){
  el.style.transformOrigin=(x*100)+'% '+(y*100)+'%';
  el.style.transform='scale('+zoom+')'
 }
 $('reset').hidden=zoom===1;$('reset').textContent=Math.round(zoom*100)+'% · 复位'
}
$('reset').onclick=()=>magnify(1);
function zoomAt(factor,x,y){
 if(pictures.length!==2||waiting||!Number.isFinite(factor)||factor<=0)return;
 const area=document.querySelector('main').getBoundingClientRect();
 if(x<area.left||x>area.right||y<area.top||y>area.bottom)return;
 const element=mode==='pair'?document.querySelectorAll('figure img')[x<area.left+area.width/2?0:1]:display;
 const box=element.getBoundingClientRect();
 if(!box.width||!box.height)return;
 const ratio=(n,d)=>Math.min(1,Math.max(0,n/d));
 magnify(zoom*factor,ratio(x-box.left,box.width),ratio(y-box.top,box.height))
}
document.querySelector('main').addEventListener('wheel',e=>{
 if(!e.deltaY)return;
 e.preventDefault();
 zoomAt(Math.exp(-e.deltaY*.002),e.clientX,e.clientY)
},{passive:false});
async function startPair(images,theme,size,available=true){
 const token=++generation;
 const preferred=pictures.length===2?mode:'slide';
 const night=matchMedia('(prefers-color-scheme:dark)');
 function appearance(){document.documentElement.dataset.scheme=theme==='system'?(night.matches?'dark':'light'):theme}
 appearance();night.onchange=appearance;document.documentElement.dataset.size=size;
 const next=await Promise.all(images.map(async data=>{
  const im=new Image();im.src='data:image/png;base64,'+data;await im.decode();return im
 }));
 if(token!==generation)return false;
 pictures=next;pair=auto=null;manual=swapped=waiting=false;pos=.5;mode='pair';
 magnify(1);showDrop(-1);$('notice').hidden=true;
 const single=pictures.length===1;
 document.body.classList.toggle('single',single);
 $('later').hidden=$('heading').hidden=$('waitingPane').hidden=!single;
 $('escape').textContent=single?'Esc 收起':'Esc 退出';
 $('pins').hidden=!available;
 for(const el of document.querySelectorAll('nav,#swap,#copy,#recapture'))el.hidden=single;
 if(single){
  $('pair').hidden=false;$('overlay').hidden=$('align').hidden=true;
  const fig=document.querySelector('figure');
  fig.firstChild.src=pictures[0].src;
  fig.lastChild.innerHTML='<b>A · 修改前</b>'+pictures[0].width+' × '+pictures[0].height+' px';
  $('status').textContent='收起后，重新框选按 C，或右击菜单栏拾图图标选择「继续对比」';
  return true
 }
 render();await select(preferred);return true
}
function notice(text){
 clearTimeout(noticeTimer);$('notice').textContent=text;$('notice').hidden=false;
 noticeTimer=setTimeout(()=>$('notice').hidden=true,1900)
}
function resize(){
 if(!pair||mode==='pair')return;
 const k=Math.min($('overlay').clientWidth/display.width,$('overlay').clientHeight/display.height);
 $('view').style.width=display.width*k+'px';$('view').style.height=display.height*k+'px'
}
new ResizeObserver(resize).observe($('overlay'));
function draw(){
 const g=display.getContext('2d');
 if(mode==='diff'){g.drawImage(pair.diff,0,0);return}
 g.drawImage(pair.imgs[1],0,0);g.save();g.beginPath();g.rect(0,0,pos*display.width,display.height);g.clip();g.drawImage(pair.imgs[0],0,0);g.restore();
 divider.style.left=pos*100+'%';divider.setAttribute('aria-valuenow',Math.round(pos*100))
}
function render(){
 const side=mode==='pair';
 for(const b of document.querySelectorAll('[data-mode]'))b.setAttribute('aria-pressed',b.dataset.mode===mode);
 $('pair').hidden=!side;$('overlay').hidden=side;$('copy').disabled=false;
 $('align').hidden=side;
 if(side){
  document.querySelectorAll('figure').forEach((fig,i)=>{
   const im=pictures[i],name=swapped?'BA'[i]:'AB'[i];
   fig.firstChild.src=im.src;fig.firstChild.alt='贴图 '+name;
   fig.lastChild.innerHTML='<b>'+name+'</b>'+im.width+' × '+im.height+' px'
  });
  $('status').textContent='拖入贴图替换左图或右图 · 滚轮同步缩放';return
 }
 const slide=mode==='slide';
 display.width=pair.diff.width;display.height=pair.diff.height;
 divider.hidden=!slide;$('view').classList.toggle('slide',slide);
 $('align').textContent=manual?'自动对齐':'按原尺寸对齐';
 $('status').textContent=(manual?'左上角对齐':'自动对齐')+' · '+(slide?(swapped?'左 B，右 A':'左 A，右 B')+' · 拖动分界线，拖入贴图可替换':'橙色为变化区域，占重叠部分 '+pair.ratio);
 resize();draw()
}
async function select(next,original=manual){
 if(waiting||pictures.length!==2)return;
 $('notice').hidden=true;
 if(next==='pair'){mode=next;render();return}
 if(!pair||original!==manual){
  const token=generation;
  waiting=true;$('copy').disabled=true;$('status').textContent='正在对照两张贴图…';
  await new Promise(resolve=>setTimeout(resolve,35));
  if(token!==generation)return;
  try{
   const [a,b]=pictures;
   if(!original&&!auto)auto=matchScreens(a,b);
   if(!original&&!auto.ok){
    if(mode!=='pair'){render();notice('未匹配到共同内容，保留原尺寸对齐');return}
    render();$('status').textContent='未匹配到共同内容，已保留完整贴图';
    $('align').hidden=false;$('align').textContent='按左上角对齐';
    $('align').onclick=()=>select(next,true);return
   }
   const result=alignedPixels(a,b,original?{x:0,y:0,s:1}:auto.t);
   if(!result)throw Error();
   pair=result;manual=original;
   $('align').onclick=()=>select(mode,!manual)
  }catch{render();notice('共同区域太小，请换一张贴图');return}
  finally{waiting=false}
 }
 mode=next;render()
}
for(const b of document.querySelectorAll('[data-mode]'))b.onclick=()=>select(b.dataset.mode);
$('swap').onclick=()=>{
 if(waiting||pictures.length!==2)return;
 native('swap');
 pictures.reverse();swapped=!swapped;
 if(pair)pair.imgs.reverse();
 if(auto?.ok){const {s,x,y}=auto.t;auto.t={s:1/s,x:-x/s,y:-y/s}}
 render()
};
function move(v){pos=Math.min(1,Math.max(0,v));draw()}
function scrub(e){
 if(mode!=='slide')return;
 const r=display.getBoundingClientRect();move((e.clientX-r.left)/r.width)
}
$('view').onpointerdown=e=>{
 if(mode!=='slide'||e.button!==0)return;
 $('view').setPointerCapture(e.pointerId);scrub(e)
};
$('view').onpointermove=e=>{if($('view').hasPointerCapture(e.pointerId))scrub(e)};
window.onkeydown=e=>{
 if(e.metaKey||e.ctrlKey||e.altKey||waiting||pictures.length!==2)return;
 const next={1:'pair',2:'slide',3:'diff'}[e.key];
 if(next)select(next);
 if(e.key.toLowerCase()==='x'&&!e.repeat)$('swap').click();
 if(mode==='slide'&&['ArrowLeft','ArrowRight'].includes(e.key)){e.preventDefault();move(pos+(e.key==='ArrowLeft'?-1:1)*(e.shiftKey ? .1 : .01))}
};
function exportPair(){
 if(mode!=='pair'){
  const c=canvas(display.width,display.height),g=c.getContext('2d');g.drawImage(display,0,0);
  if(mode==='slide'){g.fillStyle='#007aff';g.fillRect(Math.floor(pos*c.width),0,Math.max(1,Math.ceil(c.width/800)),c.height)}
  return c
 }
 const w=Math.max(...pictures.map(p=>p.width)),h=Math.max(...pictures.map(p=>p.height)),k=Math.min(1,1960/w,3000/h);
 const width=Math.ceil(w*k),height=Math.ceil(h*k),c=canvas(width*2+36,height+60),g=c.getContext('2d');
 g.fillStyle='#fff';g.fillRect(0,0,c.width,c.height);
 g.fillStyle='#24262a';g.font='600 20px system-ui';g.textAlign='center';
 pictures.forEach((im,i)=>{
  const mid=12+(width+12)*i+width/2;
  g.drawImage(im,mid-im.width*k/2,12+(height-im.height*k)/2,im.width*k,im.height*k);
  g.fillText((swapped?'BA':'AB')[i],mid,height+44)
 });return c
}
$('copy').onclick=async()=>{
 if(waiting||pictures.length!==2)return;
 $('copy').disabled=true;
 try{
  const data=exportPair().toDataURL('image/png').split(',')[1];
  if(!await native(data))throw Error();
  notice('已复制对比图')
 }catch{notice('复制失败，请缩小图片再试')}
 finally{$('copy').disabled=false}
};
document.oncontextmenu=e=>e.preventDefault();
