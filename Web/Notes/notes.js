'use strict';
const $=id=>document.getElementById(id);
const glyph=name=>'<svg width="16" height="16" aria-hidden="true" viewBox="0 0 24 24">'+glyphs[name]+'</svg>';
const clamp=(v,a,b)=>Math.min(b,Math.max(v,a));
const safe=v=>String(v).replace(/[&<>"']/g,k=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[k]));
const rect=(x=0,y=0,w=1,h=1)=>({x,y,w,h});
const area=(a,b)=>rect(Math.min(a.x,b.x),Math.min(a.y,b.y),Math.abs(a.x-b.x),Math.abs(a.y-b.y));
const at=(el,e)=>{const r=el.getBoundingClientRect();return {x:clamp((e.clientX-r.left)/r.width,0,1),y:clamp((e.clientY-r.top)/r.height,0,1)}};
const place=(el,r)=>Object.assign(el.style,{left:r.x*100+'%',top:r.y*100+'%',width:r.w*100+'%',height:r.h*100+'%'});
const point=(el,x,y)=>Object.assign(el.style,{left:x*100+'%',top:y*100+'%'});
const choices=['尺寸','颜色','风格','构图'];
const night=matchMedia('(prefers-color-scheme:dark)');
let viewMode='inline',cropOnScreen=null,options={},barPosition=null,cardPosition=null,moving=null;
let concealed=false,epoch=0,delivered=false,autoCard=null,latestCopy=null,copiedEdits=false;
const inline=()=>viewMode==='inline';
for(const i of document.querySelectorAll('[data-i]'))i.outerHTML=glyph(i.dataset.i);
const bridge=async(op,data={})=>{
 const api=window.webkit?.messageHandlers?.notes;
 if(!api)throw Error('请从拾图打开批注。');
 return await api.postMessage({op,...data})
};
function appearance(){
 const d=document.documentElement.dataset;
 d.mode=viewMode;
 const host=inline()?$('cue'):$('sideHeader');
 if($('whole').parentElement!==host)host.append($('whole'));
 const toggle=options.toggleKey||'';
 $('toggleKey').textContent=toggle;$('toggleKey').hidden=!toggle;
 $('minimize').title='收起后，点屏幕右下角的「继续批注」返回'+(toggle?'　'+toggle:'');
 $('resumeHint').textContent='点「收起」或按 ⌘M。复制好参考图，点屏幕右下角的「继续批注」'+(toggle?'或按 '+toggle:'')+' 回到原编号，再按 ⌘V。拖动左侧手柄可以移动按钮。';
 d.size=options.size||'normal';d.density=options.density||'regular';
 d.scheme=options.theme==='system'?(night.matches?'dark':'light'):(options.theme==='light'?'light':'dark');
}
night.addEventListener('change',appearance);
// A crop with native text or other marks is already a user's work, even
// before they add a numbered comment. Retain it until copied or saved.
function plainMarked(){return !!state.nativeMarks && !state.items.length}
function needsDelivery(){return !delivered&&(!!state.nativeMarks||modified&&state.items.some(n=>!blank(n)))}
function report(){
 if(!state.base)return;
 const count=state.items.filter(n=>!blank(n)).length;
 bridge('state',{count,original:plainMarked(),dirty:needsDelivery(),sample:isDemo(),active:state.active,
   typing:document.activeElement?.matches('input,textarea')||false,dialog:!!document.querySelector('dialog[open]')}).catch(()=>{})
}
function touched(){epoch++;delivered=false}
function snapBox(el){const a=el.getBoundingClientRect();return {x:a.x,y:a.y,w:a.width,h:a.height}}
function overlap(a,b,g=0){
 return Math.max(0,Math.min(a.x+a.w,b.x+b.w+g)-Math.max(a.x,b.x-g))*Math.max(0,Math.min(a.y+a.h,b.y+b.h+g)-Math.max(a.y,b.y-g))
}
function xy(el,p){el.style.left=Math.round(p.x)+'px';el.style.top=Math.round(p.y)+'px'}
function contain(x,y,w,h,top=8){
 return {x:clamp(x,8,Math.max(8,innerWidth-w-8)),y:clamp(y,top,Math.max(top,innerHeight-h-8)),w,h}
}
function layout(){
 if(!state.base||document.body.hidden||!innerWidth||!innerHeight)return;
 const base=snapBox($('shot')),bar=$('toolbar'),panel=$('notes'),cue=$('cue'),low=inline()?8:57;
 const showCue=inline()&&!state.items.length&&!concealed;
 cue.hidden=!showCue;
 bar.hidden=inline()&&concealed;
 if(!inline()){
  panel.classList.toggle('slim',panel.offsetWidth<322);
  panel.classList.toggle('condensed',innerHeight<590||state.items[state.active]?.refs.length>2);
  return
 }
 if(inline()&&!bar.hidden){
  const w=bar.offsetWidth,h=bar.offsetHeight;
  const r=state.items[state.active]?.r;
  const refY=r?base.y+(r.y+r.h*.5)*base.h:base.y+base.h/2;
  const y=base.y+base.h+12+h+8<=innerHeight?base.y+base.h+12:base.y>h+20?base.y-h-12:refY>innerHeight/2?12:innerHeight-h-12;
  const x=base.x+base.w-w;
  xy(bar,contain(barPosition?.x??x,barPosition?.y??y,w,h))
 }
 const rail=snapBox(bar);
 if(showCue){
  const w=cue.offsetWidth,h=cue.offsetHeight;
  const x=base.x+(base.w-w)/2;
  const tries=[base.y-h-12,base.y+base.h+12,base.y+12,innerHeight-h-15,rail.y+rail.h+9];
  const choices=tries.map(y=>contain(x,y,w,h,low));
  const score=c=>overlap(c,rail,8)*10000+overlap(c,base,4)*10+Math.abs(c.y-base.y);
  xy(cue,choices.sort((a,b)=>score(a)-score(b))[0])
 }
 if(!$('trayList').hidden){
  const list=$('trayList'),a=snapBox($('count'));
  xy(list,contain(a.x,rail.y+rail.h+list.offsetHeight+14<innerHeight?rail.y+rail.h+6:rail.y-list.offsetHeight-6,list.offsetWidth,list.offsetHeight,low))
 }
 if(panel.hidden||!state.items[state.active])return;
 const r=state.items[state.active].r;
 const target={x:base.x+base.w*r.x,y:base.y+base.h*r.y,w:Math.max(3,base.w*r.w),h:Math.max(3,base.h*r.h)};
 const leftSpace=base.x,rightSpace=innerWidth-base.x-base.w;
 const maxWidth=options.size==='large'?364:325;
 const room=Math.floor(Math.max(leftSpace,rightSpace)-22);
 const width=room>=(options.size==='large'?312:276)?Math.min(maxWidth,room):maxWidth;
 panel.style.width=Math.min(width,innerWidth-18)+'px';
 panel.classList.toggle('slim',width<309);
 const w=panel.offsetWidth;
 const numRefs=state.items[state.active].refs.length;
 panel.classList.toggle('condensed',numRefs>2 || (numRefs>1 && (innerHeight<660 || innerWidth<900)));
 const maxH=Math.max(112,innerHeight-low-10);
 panel.style.maxHeight=maxH+'px';
 const h=panel.offsetHeight;
 if(cardPosition){
  const desired=contain(cardPosition.x,cardPosition.y,w,h,low);
  if(overlap(desired,rail,6)===0||moving){xy(panel,desired);return}
  cardPosition=null
 }
 const focus=snapBox(document.querySelector('[data-pin="'+state.active+'"]'));
 const neighbors=[...document.querySelectorAll('[data-pin]')].filter(x=>+x.dataset.pin!==state.active).map(snapBox);
 const previous=autoCard?.item===state.items[state.active]&&autoCard?.viewport===innerWidth?autoCard:null;
 const cx=target.x+target.w/2,cy=target.y+target.h/2;
 const outerX=base.x+base.w+14;
 const cs=[
   [Math.max(target.x+target.w,focus.x+focus.w)+12,cy-28],
   [Math.min(target.x,focus.x)-w-12,cy-28],
   [cx-w*.5,Math.max(target.y+target.h,focus.y+focus.h)+10],
   [cx-w*.5,Math.min(target.y,focus.y)-h-10],
   [outerX,cy-28],[base.x-w-14,cy-28],
   [cx-w*.5,base.y+base.h+12],[cx-w*.5,base.y-h-12],
   [8,low],[innerWidth-w-8,low],[8,innerHeight-h-9],[innerWidth-w-8,innerHeight-h-9],
   [outerX,rail.y-h-10],[base.x-w-14,rail.y-h-10]
 ];
 if(previous)cs.unshift([previous.x,previous.y],[previous.x,cy-28],[previous.x,rail.y-h-10]);
 const cost=c=>{
  const dist=Math.hypot(Math.max(0,c.x-cx,cx-c.x-c.w),Math.max(0,c.y-cy,cy-c.y-c.h));
  const hiddenTarget=Math.min(1,overlap(c,target,12)/((target.w+24)*(target.h+24)));
  const other=neighbors.reduce((s,a)=>s+overlap(c,a,6),0);
  const shift=previous?Math.min(480,Math.abs(previous.x-c.x)*1.4)+Math.abs(previous.y-c.y)*.38:0;
  return overlap(c,rail,6)*180+overlap(c,focus,5)*100+hiddenTarget*200000+other*2+
    overlap(c,base,4)/Math.max(1,w*h)*(inline()?210:1200)+dist+Math.abs(c.y+30-cy)*.25+shift;
 };
 const best=cs.map(([x,y])=>contain(x,y,w,h,low)).sort((a,b)=>cost(a)-cost(b))[0];
 if(overlap(best,rail,4)>0){
   const top=rail.y+rail.h+9,bottom=rail.y-9;
   if(innerHeight-top-8>bottom-low){best.y=top;panel.style.maxHeight=Math.max(90,innerHeight-top-9)+'px'}
   else{panel.style.maxHeight=Math.max(90,bottom-low)+'px';best.y=Math.max(low,bottom-panel.offsetHeight)}
 }
 autoCard={item:state.items[state.active],x:best.x,y:best.y,viewport:innerWidth};xy(panel,best)
}
function fit(){
 if(!state.base)return;
 const im=state.base,ratio=im.naturalWidth/im.naturalHeight;
 const stage=$('work');
 const maxW=Math.max(1,stage.clientWidth-(innerWidth<850?40:68));
 const maxH=Math.max(1,stage.clientHeight-86);
 const width=Math.max(1,Math.min(maxW,maxH*ratio,Math.max(320,im.naturalWidth)));
 const height=width/ratio;
 const r=inline()?cropOnScreen:{x:Math.round((stage.clientWidth-width)/2),y:Math.round((stage.clientHeight-15-height)/2),w:width,h:height};
 if(!r)return;
 Object.assign($('shot').style,{left:r.x+'px',top:r.y+'px',width:r.w+'px',height:r.h+'px'});
 adjustMarks();layout()
}
function setGrip(el,kind){
 el.addEventListener('pointerdown',e=>{
  if(e.button||!e.isPrimary||e.target.closest('button')||drag||loading)return;
  const isBar=kind==='bar';
  if(!inline())return;
  const r=snapBox(isBar?$('toolbar'):$('notes'));
  moving={kind,id:e.pointerId,x:e.clientX-r.x,y:e.clientY-r.y};el.setPointerCapture(e.pointerId);e.preventDefault()
 });
 el.addEventListener('pointermove',e=>{
  if(moving?.id!==e.pointerId||moving.kind!==kind)return;
  const p={x:e.clientX-moving.x,y:e.clientY-moving.y};
  if(kind==='bar')barPosition=p;else cardPosition=p;
  layout()
 });
 const stop=()=>{moving=null;layout()};
 el.addEventListener('lostpointercapture',stop);el.addEventListener('pointercancel',stop);el.addEventListener('pointerup',stop)
}
setGrip($('grip'),'bar');
let tipTimer;
function toast(s,time=2600){
 const tip=$('toast');const parent=document.querySelector('dialog[open]')||document.body;
 if(tip.parentElement!==parent)parent.append(tip);
 tip.textContent=s;tip.hidden=false;clearTimeout(tipTimer);tipTimer=setTimeout(()=>tip.hidden=true,time)
}
for(const b of document.querySelectorAll('[data-close]'))b.onclick=()=>b.closest('dialog').close();
for(const d of document.querySelectorAll('dialog'))d.addEventListener('close',()=>{$('toast').hidden=true;document.body.append($('toast'))});
function ask(title,detail,label,act){
 $('question').textContent=title;$('detail').textContent=detail;$('proceed').textContent=label;
 $('proceed').onclick=()=>{$('decision').close();act()};
 $('decision').showModal()
}
$('help').onclick=()=>$('tips').showModal();
// A click on the window control must not take the caret away from the note.
$('minimize').onpointerdown=e=>e.preventDefault();
$('minimize').onclick=async()=>{
 if(inline()||copyBusy||loading||moving||drag)return;
 const result=await bridge('minimize');
 if(result?.error)toast(result.error)
};
let state={base:null,items:[],active:-1},demoBase,demoRef,past=[],future=[],modified=false,loading=false,copyBusy=false,typing=null,drag=null,reticle={x:.5,y:.5},isComposing=false;
function snapshot(){
 return {...state,items:state.items.map(n=>({...n,r:{...n.r},refs:n.refs.map(a=>({...a,crop:{...a.crop},tags:[...a.tags]}))}))}
}
function change(){
 touched();
 past.push(snapshot());if(past.length>24)past.shift();
 future=[];modified=true;typing=null;updateButtons()
}
function beginText(el){
 if(typing!==el){change();typing=el}else touched()
}
function goHistory(forward){
 const stack=forward?future:past;if(!stack.length||loading||drag||copyBusy)return;
 touched();cardPosition=null;concealed=false;(forward?past:future).push(snapshot());state=stack.pop();modified=true;typing=null;paint()
}
function updateButtons(){
 $('undo').disabled=loading||!past.length;$('redo').disabled=loading||!future.length;
 $('copy').disabled=$('preview').disabled=loading||(!state.items.length&&!plainMarked())||copyBusy;
 $('load').disabled=loading||copyBusy
}
$('undo').onclick=()=>goHistory(false);$('redo').onclick=()=>goHistory(true);
const isDemo=()=>state.base===demoBase;
const library=()=>options.traits||[];
const chosen=ref=>library().filter(t=>ref.tags.includes(t.id));
const builtIn=ref=>choices.filter(tag=>ref.tags.includes(tag));
const features=ref=>[...builtIn(ref),...chosen(ref).map(t=>t.name)];
const detailed=ref=>[...builtIn(ref),...chosen(ref).map(t=>t.name+(t.hint?'（'+t.hint+'）':''))];
let traitTarget=null,traitID='',savingTrait=false;
function openTrait(button){
 if(loading||copyBusy||drag||savingTrait)return;
 const row=button.closest('.reference');
 traitTarget=state.items[state.active].refs[+row.dataset.ref];
 traitID=button.dataset.custom||'';
 const t=library().find(t=>t.id===traitID);
 $('traitTitle').textContent=t?'编辑参考标签':'添加参考标签';
 $('traitName').value=t?.name||'';$('traitHint').value=t?.hint||'';
 $('traitError').hidden=true;$('traitDelete').hidden=!t;
 $('traitSave').textContent=t?'保存':'添加并选中';
 $('traitHelp').textContent=t?'修改会同步到所有使用此标签的批注。':'保存在本机，之后每张参考图都可以选用。';
 $('traitDialog').showModal();$('traitName').select();report()
}
function syncTraits(entries){
 const before=state.base?promptText():'';
 options.traits=entries;
 if(!state.base)return;
 const n=state.items[state.active];
 if(n){
  document.querySelectorAll('.reference').forEach((row,i)=>paintTags(row,n.refs[i]));
  updateHint(n)
 }
 state.items.forEach((note,i)=>{
  updatePinLabel(i);
  const b=document.querySelector('.thread[data-index="'+i+'"] .collapsed');
  if(b){b.title=describe(note);b.querySelector('small').textContent=b.title}
 });
 if(before!==promptText()){
  touched();modified=true;
  if($('out').open){$('out').close();toast('标签已更新，请重新预览。')}
 }
 layout();report()
}
async function saveTrait(remove=false){
 if(savingTrait||isComposing)return;
 const name=$('traitName').value.trim(),hint=$('traitHint').value.trim().replace(/\s+/g,' ');
 const warn=s=>{$('traitError').textContent=s;$('traitError').hidden=false};
 if(!remove&&!name){warn('请输入标签名称。');$('traitName').focus();return}
 savingTrait=true;$('traitSave').disabled=$('traitDelete').disabled=true;
 try{
  const result=await bridge('trait',{name,hint,id:traitID,remove});
  if(result.error)return warn(result.error);
  if(!traitID&&state.items[state.active]?.refs.includes(traitTarget)){change();traitTarget.tags.push(result.id)}
  $('traitDialog').close();syncTraits(result.traits);
  const row=[...document.querySelectorAll('.reference')].find(r=>state.items[state.active]?.refs[+r.dataset.ref]===traitTarget);
  if(row){
   const b=[...row.querySelectorAll('[data-custom]')].find(b=>b.dataset.custom===result.id)||row.querySelector('.addTrait');
   b.focus({preventScroll:true});ensureVisible(b)
  }
 }catch{warn('未能保存，请重试。')}
 finally{savingTrait=false;$('traitSave').disabled=$('traitDelete').disabled=false}
}
$('traitDelete').onclick=()=>ask('删除这个参考标签？','所有批注中选用的该标签和说明都会移除，参考图会保留。','删除',()=>saveTrait(true));
$('traitSave').onclick=()=>saveTrait();
$('traitDialog').onkeydown=e=>{
 if(e.isComposing||isComposing||e.keyCode===229)return;
 if(e.key==='Enter'&&(e.target===$('traitName')||e.metaKey)){e.preventDefault();e.stopPropagation();saveTrait()}
};
$('threads').addEventListener('keydown',e=>{
 const b=e.target.closest('[data-custom]');
 if(b&&(e.key==='F2'||(e.shiftKey&&e.key==='F10'))){e.preventDefault();openTrait(b)}
});
function autoInstruction(n){
 const parts=n.refs.map(features);
 if(parts.length===0||parts.some(v=>!v.length))return '';
 if(parts.length===1)return '按参考图调整'+parts[0].join('、')+'，其余保持原样。';
 if(parts.length<=3&&parts.flat().join('').length<28)return parts.map((v,j)=>'参考图 '+(j+1)+' 只借用'+v.join('、')).join('，')+'。';
 return '按各张参考图标出的特征调整，其余保持原样。'
}
function updateHint(n){
 const a=document.querySelector('.comment');if(!a)return;
 a.placeholder=n.refs.length?(autoInstruction(n)||'补充要求（选填）'):'写下修改意见，或按 ⌘V / Ctrl+V 粘贴参考图';
 if(!n.text.trim())autoSize(a);
 const hint=document.querySelector('.overlap');
 if(hint){
  const tags=n.refs.flatMap(features);
  const duplicates=[...new Set(tags.filter((tag,i)=>tags.indexOf(tag)<i))];
  hint.hidden=!!n.text.trim()||!duplicates.length;
  hint.textContent=hint.hidden?'':'有多张图都选了「'+duplicates.join('、')+'」，可以补一句每张图分别用在哪。';
 }
}
function describe(n){
 if(!n)return '';
 if(!n.text.trim()&&autoInstruction(n))return autoInstruction(n);
 return [n.text.trim(),...n.refs.map(r=>features(r).length?'参考'+features(r).join('、'):'已附参考图')].filter(Boolean).join('　')||'写一句怎么改'
}
const blank=n=>n&&!n.text.trim()&&!n.refs.length;
function regionName(r){
 const x=r.x+r.w/2,y=r.y+r.h/2;
 const loc=['左上','上方','右上','左侧','中间','右侧','左下','下方','右下'][Math.min(2,Math.floor(x*3))+3*Math.min(2,Math.floor(y*3))];
 if(r.w>.85&&r.h>.85)return '整张原图';
 return loc+(r.w?'区域':'位置')
}
function title(n){
 const r=n.r;
 if(isDemo()&&r.w<.48&&r.h<.38){
  const x=r.x+r.w/2,y=r.y+r.h/2;
  if(x>.69&&x<.97&&y>.79&&y<.96)return '预订按钮';
  if(x<.33&&y>.635&&y<.753)return '「湖畔小屋」标题';
  if(x<.34&&y>=.753&&y<.842)return '地点说明';
  if(x<.32&&y>=.842)return '价格';
 }
 return regionName(r)
}
function cropPart(img,r){
 const w=img.naturalWidth,h=img.naturalHeight;
 const x=clamp(Math.floor(r.x*w+.00001),0,w-1),y=clamp(Math.floor(r.y*h+.00001),0,h-1);
 return rect(x,y,Math.max(1,Math.min(w,Math.ceil((r.x+r.w)*w-.00001))-x),Math.max(1,Math.min(h,Math.ceil((r.y+r.h)*h-.00001))-y))
}
function thumb(canvas,a){
 const r=cropPart(a.im,a.crop),k=Math.min(6,1040/r.w,620/r.h);
 canvas.width=Math.max(1,Math.round(r.w*k));canvas.height=Math.max(1,Math.round(r.h*k));
 const ctx=canvas.getContext('2d');ctx.imageSmoothingQuality='high';ctx.drawImage(a.im,r.x,r.y,r.w,r.h,0,0,canvas.width,canvas.height);
 canvas.style.width='100%';canvas.style.height='100%';
 canvas.parentElement.style.setProperty('--crop-ratio',r.w+' / '+r.h)
}
function segment(n,index){
 const number=index+1;
 const tag='<span class="num">'+number+'</span>';
 if(index!==state.active){
  return '<div class="thread" data-index="'+index+'"><button data-do="open" class="collapsed" aria-label="编辑批注 '+number+'，'+safe(title(n))+'" title="'+safe(describe(n))+'">'+tag+
    '<span class="textColumn"><strong>'+safe(title(n))+'</strong><small>'+safe(describe(n))+'</small></span>'+glyph('ChevronRight')+'</button></div>'
 }
 return '<div class="thread active" data-index="'+index+'"><div class="noteHead"><div class="threadTitle"'+(inline()?' title="拖动这条批注"':'')+'>'+tag+'<h2>'+safe(title(n))+'</h2><span class="sp"></span>'+
  '<button data-do="remove" class="danger remove" title="删除本条批注和所附参考图">删除批注</button></div>'+
  '<textarea aria-label="修改意见 '+number+'" class="comment" rows="1" maxlength="280" placeholder="想怎么改？">'+safe(n.text)+'</textarea></div>'+
  n.refs.map((ref,j)=>referencePanel(ref,j,n.refs.length)).join('')+
  '<div class="overlap" hidden></div><div class="panelEnd">'+
  '<div class="refOps" role="group" aria-label="添加参考图">'+
   '<button data-do="grabref" title="截参考图" aria-label="截参考图">'+glyph('Focus')+'</button>'+
   '<button data-do="addref" title="选文件　⌘O" aria-label="从文件添加参考图" aria-keyshortcuts="Meta+o">'+glyph('FolderOpen')+'</button></div>'+
  '<span class="sp"></span><button data-do="done" class="done" title="收起批注　回车" aria-keyshortcuts="Enter">完成</button></div></div>'
}
function pathControl(path,include,label){
 if(!path)return '';
 return '<button type="button" data-do="path" class="pathChoice" aria-pressed="'+!!include+'" title="'+safe(path)+'&#10;选中后，合成图和文字说明会包含完整本地路径">'+glyph(include?'Check':'Link2')+'<span>'+safe(path.split('/').pop())+'</span><strong>'+(include?'已附路径':'附'+label+'路径')+'</strong></button>'
}
function referencePanel(ref,j,count){
 const name='参考图'+(count>1?' '+(j+1):'');
 return '<div class="reference" data-ref="'+j+'">'+
  '<button class="thumb" data-do="editcrop" title="点击裁剪参考范围" aria-label="裁剪参考图 '+(j+1)+'"><canvas></canvas></button>'+
  '<div class="refInfo"><div class="refTitle"><strong>'+name+'</strong><span class="sp"></span>'+
  '<button data-do="editcrop" title="只参考选中的部分" aria-label="裁剪'+name+'">裁剪</button>'+
  '<button data-do="delref" class="danger" title="从这条批注移除" aria-label="移除'+name+'">移除</button></div>'+
  '<button class="disclose" data-do="features" aria-controls="traits-'+j+'" aria-expanded="'+!!ref.expanded+'"><span class="refLabel"></span>'+glyph('ChevronDown')+'</button></div>'+
  '<div class="traitBox" id="traits-'+j+'" '+(ref.expanded?'':'hidden')+'><div class="chipList" role="group" aria-label="'+name+'的参考特征，选填，可多选"></div><button data-do="newTrait" class="addTrait" title="添加参考标签" aria-label="添加参考标签">'+glyph('Plus')+'</button><div class="customList"></div></div>'+pathControl(ref.path,ref.includePath,'')+'</div>'
}
function featureSummary(row,a){
 const tags=features(a),button=row.querySelector('.disclose');
 const label=tags.length?'只参考'+tags.join('、'):'参考特征（选填）';
 button.querySelector('.refLabel').textContent=tags.length>2?'已选 '+tags.length+' 项':label;
 button.setAttribute('aria-label',label);
 button.classList.toggle('specified',!!tags.length);
 button.title=(tags.length?label+'。':'可直接完成，不选也会附上参考图。')+(a.expanded?'点击收起':'点击展开');
 button.setAttribute('aria-expanded',String(!!a.expanded))
}
function list(){
 const panel=$('trayList');
 panel.innerHTML=state.items.map((n,index)=>'<button class="collapsed" data-index="'+index+'" aria-current="'+(state.active===index)+'" title="'+safe(describe(n))+'"><span class="num">'+(index+1)+'</span><span class="textColumn"><strong>'+safe(title(n))+'</strong><small>'+safe(describe(n))+'</small></span>'+glyph('ChevronRight')+'</button>').join('')+
  '<button class="listWhole">'+glyph('Plus')+'批注整张图</button>';
 panel.hidden=false;$('count').setAttribute('aria-expanded','true');layout()
}
function hideList(){$('trayList').hidden=true;$('count').setAttribute('aria-expanded','false')}
$('count').onclick=()=>{if($('trayList').hidden)list();else hideList()};
$('trayList').onclick=e=>{
 const b=e.target.closest('button');if(!b||loading||drag||copyBusy)return;
 hideList();if(b.dataset.index!==undefined)choose(+b.dataset.index);else add(rect())
};
document.addEventListener('pointerdown',e=>{if(!e.target.closest('#trayList,#count'))hideList()},true);
$('whole').onclick=()=>add(rect());
function ensureVisible(node){
 requestAnimationFrame(()=>{
  if(!node?.isConnected)return;
  const box=$('notes'),r=node.getBoundingClientRect();
  const top=box.querySelector(inline()?'.threadTitle':'.noteHead').getBoundingClientRect().bottom+6;
  const bottom=box.querySelector('.panelEnd').getBoundingClientRect().top-4;
  if(r.bottom>bottom)box.scrollTop+=r.bottom-bottom;
  else if(r.top<top)box.scrollTop-=top-r.top
 })
}
function paintTags(row,a){
 const tags=row.querySelector('.chipList');
 featureSummary(row,a);
 row.querySelector('.customList').innerHTML=library().map(t=>{
  const selected=a.tags.includes(t.id);
  return '<button data-do="tag" data-custom="'+safe(t.id)+'" title="'+safe(t.name+(t.hint?' · '+t.hint:'')+'　右击编辑或删除')+'" aria-pressed="'+selected+'">'+(selected?glyph('Check'):'')+'<span>'+safe(t.name)+'</span></button>'
 }).join('');
 tags.innerHTML=choices.map((tag,i)=>'<button data-do="tag" data-feature="'+i+'" aria-pressed="'+a.tags.includes(tag)+'">'+(a.tags.includes(tag)?glyph('Check'):'')+tag+'</button>').join('');
}
function togglePath(item){
 if(!item?.path||loading||copyBusy||drag)return;
 change();item.includePath=!item.includePath;paint();
 toast(item.includePath?'完整路径会出现在合成图和文字里':'导出不再包含此路径')
}
$('fileHint').onclick=e=>{if(e.target.closest('[data-do=path]'))togglePath(state)};
function paint(){
 if(!state.base)return;
 hideList();
 if($('base').getAttribute('src')!==state.base.src)$('base').src=state.base.src;
 $('base').alt=isDemo()?'示例，湖畔小屋详情和预订按钮':'已选中的待修改截图';
 const fresh=isDemo()&&!modified;
 $('restore').querySelector('span').textContent=fresh?'自己试试':'清空批注';
 $('restore').title=fresh?'用示例图练习批注':'清空当前图片的批注';
 $('restore').hidden=!state.items.length;
 $('count').querySelector('span').textContent=state.items.length?state.items.length+' 处批注':'批注';
 $('demoHint').hidden=inline()||!isDemo()||modified;
 $('fileHint').hidden=inline()||!$('demoHint').hidden||(!state.path&&options.hints===false);
 if(state.path)$('fileHint').innerHTML=pathControl(state.path,state.includePath,'原图');
 else $('fileHint').textContent=state.base.naturalWidth+' × '+state.base.naturalHeight+' px'+(state.items.length&&innerWidth>765?'　·　点编号编辑，拖动编号移位':'');
 const current=state.items[state.active];
 $('notes').hidden=inline()&&!current;
 $('empty').hidden=inline()||!!state.items.length;
 $('total').textContent=state.items.length?' '+state.items.length:'';
 $('threads').innerHTML=inline()?(current?segment(current,state.active):''):state.items.map(segment).join('');
 if(current){
  if(inline())setGrip(document.querySelector('.threadTitle'),'card');
  [...document.querySelectorAll('.reference')].forEach((row,i)=>{const a=current.refs[i];thumb(row.querySelector('canvas'),a);paintTags(row,a)});
  const el=document.querySelector('.comment');updateHint(current);autoSize(el);
  el.oninput=()=>{
   beginText(el);current.text=el.value;autoSize(el);updateHint(current);updatePinLabel(state.active);
   layout();report()
  };
  el.onblur=()=>{typing=null};
 }
 $('marks').innerHTML=state.items.map((n,i)=>'<span data-box="'+i+'" class="frame '+(state.active===i?'':'passive')+'"></span><button class="pin" data-pin="'+i+'" aria-pressed="'+(state.active===i)+'"><span>'+(i+1)+'</span></button>').join('');
 state.items.forEach((n,i)=>updatePinLabel(i));
 updateButtons();fit();report()
}
function autoSize(el){el.style.height='auto';el.style.height=Math.min(128,el.scrollHeight+3)+'px'}
function updatePinLabel(i){
 const el=document.querySelector('[data-pin="'+i+'"]'),n=state.items[i];if(!el||!n)return;
 el.title=title(n)+' · '+describe(n);el.setAttribute('aria-label','批注 '+(i+1)+'，'+title(n)+'，'+describe(n))
}
function adjustMarks(){
 const {width:w,height:h}=$('shot').getBoundingClientRect();
 if(!w||!h)return;
 const occupied=[];
 state.items.forEach((n,i)=>{
  const frame=document.querySelector('[data-box="'+i+'"]'),pin=document.querySelector('[data-pin="'+i+'"]');if(!pin||!frame)return;
  const r=n.r,box=r.w>0;frame.hidden=!box;if(box)place(frame,r);
  let x=(r.x+(box?r.w:0))*w,y=r.y*h;
  // Move a point label clear of the exact location. A dot shows its anchor.
  if(!box){
    x+=x>w-37?-21:21;y+=y<37?21:-21
  }
  x=clamp(x,8,Math.max(w-8,8));y=clamp(y,8,Math.max(h-8,8));
  const start={x,y};
  for(let k=0;k<16&&occupied.some(p=>Math.hypot(x-p.x,y-p.y)<30);k++){
    x=clamp(start.x+(k%2?1:-1)*32*(Math.floor(k/4)+1),9,w-9);
    y=clamp(start.y+(k%4<2?0:(start.y>h/2?-32:32)),9,h-9)
  }
  pin.classList.toggle('leaf',!box&&x>r.x*w&&y<r.y*h);
  occupied.push({x,y});point(pin,x/w,y/h);
  let lead=pin.querySelector('svg');
  if(lead)lead.remove();
  const ax=(r.x+(box?r.w:0))*w-x,ay=r.y*h-y;
  if(!box||Math.hypot(ax,ay)>14){
    pin.insertAdjacentHTML('afterbegin','<svg aria-hidden="true" style="position:absolute;overflow:visible;left:50%;top:50%;width:1px;height:1px;z-index:-1;pointer-events:none"><path d="M0 0L'+ax+' '+ay+'" stroke="white" stroke-width="4"/><path d="M0 0L'+ax+' '+ay+'" stroke="var(--mark)" stroke-width="2"/><circle cx="'+ax+'" cy="'+ay+'" r="3.5" stroke="white" fill="var(--mark)"/></svg>')
  }
 })
}
function focusNote(caret=true){
 const el=document.querySelector('.comment');if(!el)return;
 if(inline())$('notes').scrollTop=0;
 else {
  const pane=$('notes'),item=el.closest('.thread');
  const y=item.offsetTop,bottom=y+item.offsetHeight;
  if(y<pane.scrollTop || bottom>pane.scrollTop+pane.clientHeight)pane.scrollTop=y
 }
 if(caret&&options.focus!==false){el.focus({preventScroll:true});el.setSelectionRange(el.value.length,el.value.length)}
 layout()
}
function choose(i,focus=true){
 if(copyBusy||loading||drag)return;
 cardPosition=null;autoCard=null;concealed=false;
 const n=state.items[state.active];
 if(i!==state.active&&blank(n)){const old=state.active;state.items.splice(old,1);if(i>old)i--}
 state.active=i;paint();if(i>=0)focusNote(focus)
}
function add(r){
 if(loading||drag||copyBusy)return;
 concealed=false;cardPosition=null;
 if(state.items.length>=8&&!blank(state.items[state.active]))return toast('一张图最多标 8 处。请先复制这一组。');
 change();
 if(blank(state.items[state.active]))state.items.splice(state.active,1);
 state.items.push({r,text:'',refs:[]});state.active=state.items.length-1;
 paint();focusNote()
}
function closeNote(){choose(-1,false);document.activeElement?.blur()}
$('threads').onclick=e=>{
 const b=e.target.closest('button[data-do]');if(!b||loading||drag||copyBusy)return;
 const i=+b.closest('.thread').dataset.index,n=state.items[i];
 const row=b.closest('.reference'),j=row?+row.dataset.ref:-1,a=n.refs[j];
 switch(b.dataset.do){
  case 'open':choose(i);break;
  case 'done':closeNote();break;
  case 'remove':change();state.items.splice(i,1);state.active=-1;paint();toast('已移除批注，可撤销');break;
  case 'addref':importFrom('openRefs',i);break;
  case 'grabref':requestReference();break;
  case 'delref':change();n.refs.splice(j,1);paint();toast('已移除参考图，可撤销');break;
  case 'editcrop':openCrop(a);break;
  case 'path':togglePath(a);break;
  case 'features':{
   a.expanded=!a.expanded;row.querySelector('.traitBox').hidden=!a.expanded;
   featureSummary(row,a);layout();ensureVisible(row);
   if(e.detail) b.blur();
   break
  }
  case 'newTrait':openTrait(b);break;
  case 'tag':{
   const v=b.dataset.custom||choices[+b.dataset.feature];change();
   if(a.tags.includes(v))a.tags=a.tags.filter(t=>t!==v);else a.tags.push(v);
   paintTags(row,a);updatePinLabel(i);updateHint(n);layout();report();
   const active=row.querySelector(b.dataset.custom?'[data-custom="'+v+'"]':'[data-feature="'+b.dataset.feature+'"]');
   ensureVisible(active);if(e.detail===0)active.focus({preventScroll:true});break
  }
 }
};
$('shot').addEventListener('pointerdown',e=>{
 if(e.button!==0||!e.isPrimary||loading||copyBusy||moving)return;
 const pin=e.target.closest('[data-pin]'),i=pin?Number(pin.dataset.pin):-1;
 drag={p:at($('shot'),e),clientX:e.clientX,clientY:e.clientY,i,id:e.pointerId,moved:false,r:i<0?null:{...state.items[i].r}};
 $('reticle').hidden=true;$('shot').setPointerCapture(e.pointerId);e.preventDefault()
});
function track(e){
 if(!drag||e.pointerId!==drag.id)return;
 const p=at($('shot'),e);
 drag.moved=drag.moved||Math.hypot(e.clientX-drag.clientX,e.clientY-drag.clientY)>5;
 if(!drag.moved)return;
 if(drag.i<0){
  const a=area(drag.p,p);drag.box=a;
  $('dragFrame').hidden=false;place($('dragFrame'),a)
 }else{
  const r=drag.r;
  state.items[drag.i].r=rect(clamp(r.x+p.x-drag.p.x,0,1-r.w),clamp(r.y+p.y-drag.p.y,0,1-r.h),r.w,r.h);
  adjustMarks()
 }
}
$('shot').onpointermove=track;
function cancelGesture(){
 if(!drag)return;
 if(drag.i>=0)state.items[drag.i].r=drag.r;
 $('dragFrame').hidden=true;drag=null;adjustMarks()
}
$('shot').onpointercancel=cancelGesture;
$('shot').onlostpointercapture=cancelGesture;
$('shot').onpointerup=e=>{
 if(!drag||e.pointerId!==drag.id)return;
 track(e);const d=drag;drag=null;$('dragFrame').hidden=true;
 if(d.i>=0){
  if(d.moved){
   const end=state.items[d.i].r;state.items[d.i].r=d.r;change();state.items[d.i].r=end;choose(d.i,false)
  }else choose(d.i);
  return
 }
 if(d.box&&d.box.w*$('shot').clientWidth>=6&&d.box.h*$('shot').clientHeight>=6)add(d.box);
 else add(rect(d.p.x,d.p.y,0,0))
};
$('shot').onclick=e=>{const b=e.target.closest('[data-pin]');if(b&&e.detail===0&&!drag&&!loading)choose(+b.dataset.pin)};
$('shot').onkeydown=e=>{
 if(e.target!==$('shot')||drag||loading||copyBusy||e.isComposing||isComposing)return;
 if(e.key==='Enter'&&!e.ctrlKey&&!e.metaKey&&!$('reticle').hidden){e.preventDefault();$('reticle').hidden=true;add(rect(reticle.x,reticle.y,0,0));return}
 if(!e.key.startsWith('Arrow'))return;e.preventDefault();
 const q=e.shiftKey?.1:.02;
 reticle.x=clamp(reticle.x+(e.key==='ArrowRight'?q:e.key==='ArrowLeft'?-q:0),0,1);
 reticle.y=clamp(reticle.y+(e.key==='ArrowDown'?q:e.key==='ArrowUp'?-q:0),0,1);
 point($('reticle'),reticle.x,reticle.y);$('reticle').hidden=false
};
$('shot').onblur=()=>$('reticle').hidden=true;
window.addEventListener('resize',()=>{fit();if($('crop').open)sizeCrop()});
function decode(src){
 const im=new Image();
 return new Promise((resolve,reject)=>{
  im.onload=()=>resolve(im);im.onerror=()=>reject(Error('这张图片没有解码成功，请改用 PNG 或 JPEG。'));im.src=src
 })
}
async function loadPicture(f){
 if(typeof f==='string')return decode('data:image/png;base64,'+f);
 if(!/^image\/(png|jpeg|webp)$/i.test(f.type))throw Error('可以选择 PNG、JPEG 或 WebP 图片。');
 if(f.size>32*1024*1024)throw Error('文件超过 32 MB，请换用较小的截图。');
 const src=await new Promise((resolve,reject)=>{
   const file=new FileReader();file.onload=()=>resolve(file.result);file.onerror=()=>reject(Error('无法读取这张图片。'));file.readAsDataURL(f)
 });
 const img=await decode(src);
 if(img.naturalWidth*img.naturalHeight>24000000||Math.max(img.naturalWidth,img.naturalHeight)>15000)throw Error('图片尺寸过大，请用局部截图。');
 return img
}
function demo(){
 state={base:demoBase,items:[
  {r:rect(.698,.799,.268,.159),text:'',refs:[{im:demoRef,crop:rect(138/1030,466/720,754/1030,159/720),tags:['颜色']}]},
  {r:rect(.276,.797,0,0),text:'地点下移 8 px，标题不动。',refs:[]}
 ],active:0};
 past=[];future=[];modified=false;delivered=false;cardPosition=null;barPosition=null;paint()
}
async function loadDemo(){
 if(!demoBase){
  const sample=await bridge('demo');
  [demoBase,demoRef]=await Promise.all(sample.files.map(s=>decode('data:image/png;base64,'+s)))
 }
 demo()
}
$('loadDemo').onclick=()=>{
 $('tips').close();
 if(needsDelivery())ask('恢复示例？','当前图片和批注会被替换。','恢复示例',loadDemo);
 else loadDemo()
};
$('restore').onclick=()=>{
 if(loading||drag||!state.items.length)return;
 const clear=()=>{change();state.items=[];state.active=-1;paint()};
 if(isDemo()&&!modified)clear();
 else ask('清空这张图的批注？','将一并移走所有附加的参考图，可按 ⌘Z 撤销。','清空批注',clear)
};
$('load').onclick=()=>importFrom('openBase',-1);
function useBase(pic,nativeMarks=false,path=null){
 state={base:pic,path,includePath:false,nativeMarks,items:[],active:-1};past=[];future=[];modified=false;delivered=false;cardPosition=null;barPosition=null;concealed=false;paint()
}
async function replaceBase(f,path){
 if(inline()||!f||loading||drag)return;
 loading=true;updateButtons();
 try{
  const pic=await loadPicture(f);
  if(needsDelivery()||(!isDemo()||modified)&&state.items.length)ask('换一张原图？','这张图上的文字、标注和参考图不会带到新图，请先复制或保存需要的内容。','换图',()=>useBase(pic,false,path));
  else useBase(pic,false,path)
 }catch(e){toast(e.message)}finally{loading=false;updateButtons()}
}
async function importFrom(op,i=state.active){
 if(loading||drag||copyBusy||document.querySelector('dialog[open]'))return;
 if(i<0&&op!=='openBase')return toast('先点编号或框选一处，再贴参考图。');
 if(op==='openBase'&&inline())return;
 const owner=state.items[i],base=state.base,target=document.activeElement;
 const selection=target?.matches('textarea,input')?[target.selectionStart,target.selectionEnd,target.value]:null;
 try{
  const result=await bridge(op);
  if(!result||result.cancel)return;
  if(result.error)return toast(result.error);
  if(state.base!==base||state.items[i]!==owner||state.active!==i&&i>=0)return toast('目标已改变，请重新粘贴。');
  if(result.text!==undefined){
    const el=document.activeElement;
    if(!selection||el!==target||el.selectionStart!==selection[0]||el.selectionEnd!==selection[1]||el.value!==selection[2])return toast('请先点输入框，再粘贴文字。');
    document.execCommand('insertText',false,result.text.slice(0,el.maxLength>0?el.maxLength:280));return
  }
  if(!result.files?.length)return toast('剪贴板里没有可用的图片。');
  if(op==='openBase')return replaceBase(result.files[0],result.paths?.[0]);
  return attach(result.files,i,result.paths)
 }catch{toast('读取失败，请重试。')}
}
async function requestReference(){
 if(loading||drag||copyBusy||document.querySelector('dialog[open]'))return;
 if(!state.items[state.active])return toast('先选中一条批注，再截取参考。');
 if(state.items.flatMap(n=>n.refs).length>=12)return toast('参考图已满，请先移除一张。');
 const result=await bridge('capture',{index:state.active});
 if(result?.error)toast(result.error)
}
async function attach(files,i,paths=[]){
 if(!files.length||loading||copyBusy)return;
 if(!state.items[i]){
  return toast('先点编号或框选一处，再贴参考图。')
 }
 const total=state.items.flatMap(n=>n.refs);
 if(files.length+total.length>12)return toast('一组最多放 12 张参考图，请分组处理。');
 const n=state.items[i];loading=true;updateButtons();cancelGesture();
 const active=document.activeElement;
 const caret=i===state.active&&active?.matches('.comment')?[active.selectionStart,active.selectionEnd]:null;
 try{
  const images=[];let pixels=total.reduce((acc,a)=>acc+a.im.naturalWidth*a.im.naturalHeight,0);
  for(const f of files){
   const img=await loadPicture(f);pixels+=img.naturalWidth*img.naturalHeight;
   if(pixels>48000000)throw Error('参考图总尺寸太大，请先裁出要参考的局部。');
   images.push(img)
  }
  if(state.items[i]!==n)throw Error('目标已更改，请重新选择要修改的位置。');
  change();const start=n.refs.length;
  n.refs.push(...images.map((im,index)=>({im,crop:rect(),tags:[],path:paths[index]||null,includePath:false})));
  state.active=i;concealed=false;paint();
  const row=document.querySelector('[data-ref="'+start+'"]');row.scrollIntoView({block:'nearest'});
  const field=document.querySelector('.comment');
  if(options.focus!==false||caret){field.focus({preventScroll:true});field.setSelectionRange(...(caret||[field.value.length,field.value.length]))}
  ensureVisible(row)
 }catch(e){toast(e.message)}finally{loading=false;updateButtons();report()}
}
window.addEventListener('paste',e=>{
 if(document.querySelector('dialog[open]')||loading)return;
 const files=Array.from(e.clipboardData?.files||[]).filter(f=>f.type.startsWith('image/'));
 if(!files.length)return;
 e.preventDefault();attach(files,state.active)
});
function targetForDrop(e){
 const el=e.target.closest?.('[data-index],[data-pin]');
 if(el)return +(el.dataset.index??el.dataset.pin);
 return state.active
}
let dragExit;
window.addEventListener('dragover',e=>{
 if(!e.dataTransfer.types.includes('Files'))return;e.preventDefault();
 if(document.querySelector('dialog[open]')||loading)return;
 const target=targetForDrop(e);
 const drop=$('drop');drop.hidden=false;
 drop.querySelector('span').textContent=target>=0?'松开，添加到批注 '+(target+1):'请拖到批注编号上';
 clearTimeout(dragExit);dragExit=setTimeout(()=>drop.hidden=true,450)
});
window.addEventListener('drop',e=>{
 e.preventDefault();$('drop').hidden=true;
 if(document.querySelector('dialog[open]')||loading)return;
 const target=targetForDrop(e),files=Array.from(e.dataTransfer.files);
 attach(files,target)
});
let cropRef,cropBox,cropDrag;
function sizeCrop(){
 const parent=$('cropImage').parentElement,im=cropRef.im;
 const k=Math.min((parent.clientWidth-36)/im.naturalWidth,(parent.clientHeight-36)/im.naturalHeight);
 Object.assign($('cropImage').style,{width:im.naturalWidth*k+'px',height:im.naturalHeight*k+'px'});
 place($('cropArea'),cropBox)
}
function openCrop(a){
 cropRef=a;cropBox={...a.crop};cropDrag=null;
 $('cropSrc').src=a.im.src;$('crop').showModal();sizeCrop();$('cropImage').focus({preventScroll:true})
}
$('cropImage').onpointerdown=e=>{
 if(e.button!==0||!e.isPrimary)return;
 cropDrag={point:at($('cropImage'),e),id:e.pointerId,prev:cropBox};
 $('cropImage').setPointerCapture(e.pointerId);e.preventDefault()
};
$('cropImage').onpointermove=e=>{
 if(cropDrag?.id!==e.pointerId)return;
 cropBox=area(cropDrag.point,at($('cropImage'),e));place($('cropArea'),cropBox)
};
$('cropImage').onpointerup=e=>{
 if(cropDrag?.id!==e.pointerId)return;
 const el=$('cropImage');cropBox=area(cropDrag.point,at(el,e));
 if(cropBox.w*el.clientWidth<4||cropBox.h*el.clientHeight<4){cropBox=cropDrag.prev;toast('拖一个框，选择想参考的区域。')}
 cropDrag=null;place($('cropArea'),cropBox)
};
$('cropImage').onpointercancel=()=>{if(cropDrag){cropBox=cropDrag.prev;cropDrag=null;place($('cropArea'),cropBox)}};
$('cropImage').onkeydown=e=>{
 if(e.key==='Enter'){e.preventDefault();$('useCrop').click();return}
 if(!e.key.startsWith('Arrow'))return;
 const r=cropBox,q=e.altKey?.005:.03;const dx=e.key==='ArrowRight'?q:e.key==='ArrowLeft'?-q:0,dy=e.key==='ArrowDown'?q:e.key==='ArrowUp'?-q:0;
 if(e.shiftKey){r.w=clamp(r.w+dx,.012,1-r.x);r.h=clamp(r.h+dy,.012,1-r.y)}
 else{r.x=clamp(r.x+dx,0,1-r.w);r.y=clamp(r.y+dy,0,1-r.h)}
 e.preventDefault();place($('cropArea'),cropBox)
};
$('useAll').onclick=()=>{cropBox=rect();place($('cropArea'),cropBox)};
$('useCrop').onclick=()=>{
 if(cropDrag||cropBox.w<=0||cropBox.h<=0)return;
 change();cropRef.crop={...cropBox};$('crop').close();paint();
 const rows=[...document.querySelectorAll('[data-ref]')];const row=rows[state.items[state.active].refs.indexOf(cropRef)];document.querySelector('.comment')?.focus({preventScroll:true});ensureVisible(row)
};
$('crop').onclose=()=>{$('cropSrc').removeAttribute('src');cropDrag=null;cropRef=null};

function valid(){
 if(loading||copyBusy||drag)return false;
 if(plainMarked())return true;
 if(!state.items.length){toast('先点一下想改的位置，或按回车批注整张。');return false}
 const empty=state.items.findIndex(blank);
 if(empty>=0){state.active=empty;paint();focusNote();toast('批注 '+(empty+1)+' 还没写。可以直接写一句，或加一张参考图。');return false}
 return true
}
const scaleLabel=v=>Math.round(v*1000)/10+'%';
function promptText(){
 const todo=['请只修改原图中标出的位置。编号和蓝框用来定位，不要画进界面。未提到的内容保持原样。'];
 if(state.path&&state.includePath)todo.push('原图路径：'+state.path);
 state.items.forEach((n,i)=>{
  const r=n.r;
  const coord=r.w?'距左 '+scaleLabel(r.x)+'，距上 '+scaleLabel(r.y)+'，宽 '+scaleLabel(r.w)+'，高 '+scaleLabel(r.h):'距左 '+scaleLabel(r.x)+'，距上 '+scaleLabel(r.y);
  todo.push('','【'+(i+1)+'】'+title(n)+'（'+coord+'）');
  if(n.text.trim())todo.push(n.text.trim());
  n.refs.forEach((a,k)=>{
   const refs=detailed(a),id=n.refs.length>1?'参考图 '+(k+1):'参考图';
   if(a.path&&a.includePath)todo.push(id+'路径：'+a.path);
   if(!refs.length)todo.push('本处附有'+id+'。');
   else todo.push((n.refs.length>1?id+' 只借用':'只借用参考图的')+refs.join('、')+'。')
  })
 });return todo.join('\n')
}
// Export from the underlying images, not from a screenshot of the editor.
function referenceCount(){
 return state.items.reduce((total,n)=>total+n.refs.length,0)
}
function compose(arrangement=state.arrangement){
 const sheet=document.createElement('canvas'),g=sheet.getContext('2d');
 if(plainMarked()){
  sheet.width=state.base.naturalWidth;sheet.height=state.base.naturalHeight;
  g.drawImage(state.base,0,0);return sheet
 }
 const W=1480,pad=36,gap=34,blue='#0066d9',ink='#182230',muted='#515f70',rule='#d8dfe7';
 const font=(size,weight=480)=>weight+' '+size+'px -apple-system,BlinkMacSystemFont,"PingFang SC",system-ui,sans-serif';
 function lines(s,w,size,weight=480){
  if(!s)return [];
  g.font=font(size,weight);
  const out=[];
  for(const para of s.split('\n')){
   let current='';
   for(const v of Array.from(para)){
    if(current&&g.measureText(current+v).width>w){out.push(current);current=''}
    current+=v
   }out.push(current)
  }return out
 }
 function label(s,x,y,sz,weight=480,color=ink){
  g.textBaseline='top';g.textAlign='left';g.fillStyle=color;g.font=font(sz,weight);g.fillText(s,x,y)
 }
 function box(x,y,w,h,bg,border='',r=10,stroke=1){
  g.beginPath();g.roundRect(x,y,w,h,r);
  if(bg){g.fillStyle=bg;g.fill()}
  if(border){g.lineWidth=stroke;g.strokeStyle=border;g.stroke()}
 }
 function badge(n,x,y,r=20){
  g.beginPath();g.arc(x,y,r,0,Math.PI*2);g.fillStyle=blue;g.fill();g.lineWidth=3;g.strokeStyle='#fff';g.stroke();
  g.textAlign='center';g.textBaseline='middle';g.fillStyle='#fff';g.font=font(Math.round(r*1.15),680);g.fillText(String(n),x,y+.5)
 }
 function showPart(im,s,x,y,w,h){
  const k=Math.min(scaleLimit,w/s.w,h/s.h),dw=s.w*k,dh=s.h*k;
  g.drawImage(im,s.x,s.y,s.w,s.h,x+(w-dw)/2,y+(h-dh)/2,dw,dh)
 }
 const base=state.base,aspect=base.naturalWidth/base.naturalHeight;
 const countRefs=referenceCount();
 const vertical=countRefs>=2 && arrangement!=='compact';
 // Preserve the actual crop proportions. Limit magnification of tiny swatches
 // and budget for the whole sheet, even for twelve portrait references.
 const scaleLimit=vertical ? 2.5:1;
 const imageLimit=vertical ? Math.min(1260,Math.floor(6200/countRefs)):0;
 const long=vertical||state.items.length>3||countRefs>3||state.items.reduce((s,n)=>s+n.text.length,0)>330;
 const leftW=long?W-2*pad:aspect<.86?660:842;
 const rightW=long?W-2*pad:W-2*pad-leftW-gap;
 const displayH=Math.max(1,Math.min(long?1450:1270,leftW/aspect));
 const graphW=displayH*aspect,graphX=pad+(leftW-graphW)/2;
 const baseLines=state.path&&state.includePath?lines('原图路径：'+state.path,W-pad*2,20):[];
 const mid=92+baseLines.length*27,detailsTop=long?mid+displayH+36:mid;
 // The marked original is drawn once. Only attached references get image
 // slots. Measure and draw from the same layout, including notes without images.
 const layout=state.items.map(n=>{
  const split=long && !vertical && n.refs.length>0;
  const textW=split?510:rightW-8;
  const text=lines(n.text.trim(),textW,23,470);
  const desc=42+(text.length?9+text.length*35:0);
  const offset=split?textW+34:0;
  const available=rightW-offset;
  const cols=!vertical && n.refs.length>1?2:1;
  const tileW=Math.floor((available-18*(cols-1))/cols);
  const top=split?4:desc+10;
  let bottom=top;
  const refs=n.refs.map((a,j)=>{
   const id=n.refs.length>1?'参考图 '+(j+1):'参考图';
   const tags=detailed(a);
   const lbl=lines(tags.length?id+' · 只参考'+tags.join('、'):id,tileW,21,620);
   if(a.path&&a.includePath)lbl.push(...lines('本地路径：'+a.path,tileW,21,620));
   const src=cropPart(a.im,a.crop);
   // Preserve the selected reference aspect ratio, including small UI details.
   const scale=Math.min((tileW-16)/src.w,(vertical?imageLimit:cols===1?308:246)/src.h,scaleLimit);
   const w=Math.min(tileW,Math.max(112,Math.round(src.w*scale)+16));
   const h=Math.max(64,Math.round(src.h*scale)+16);
   return {a,src,lbl,w,h}
  });
  for(let j=0;j<refs.length;j+=cols){
   const row=refs.slice(j,j+cols);
   const imageY=bottom+Math.max(...row.map(ref=>ref.lbl.length))*29+9;
   row.forEach((ref,k)=>{
    ref.x=offset+k*(tileW+18);ref.labelY=bottom;ref.imageY=imageY
   });
   bottom=imageY+Math.max(...row.map(ref=>ref.h))+(j+cols<refs.length?20:0)
  }
  return {n,refs,text,height:Math.max(desc,refs.length?bottom:0)+12}
 });
 const total=layout.reduce((s,n)=>s+n.height,0)+Math.max(0,layout.length-1)*26;
 const H=Math.ceil(Math.max(mid+displayH,detailsTop+total)+pad);
 if(H>12500)throw Error('这一组内容太长，请分成两组导出。');
 const factor=Math.min(1.7,Math.sqrt(14500000/(W*H)));
 sheet.width=Math.ceil(W*factor);sheet.height=Math.ceil(H*factor);g.scale(factor,factor);g.imageSmoothingQuality='high';
 g.fillStyle='#fff';g.fillRect(0,0,W+1,H+1);
 label('原图',pad,31,28,690);label('请修改标出的 '+state.items.length+' 处，其他内容保持原样。蓝色编号和选框仅作说明。',pad+88,34,22,480,muted);
 baseLines.forEach((s,k)=>label(s,pad,72+k*27,20,480,muted));
 g.drawImage(base,graphX,mid,graphW,displayH);box(graphX,mid,graphW,displayH,'',rule,1,1.3);
 const used=[];
 state.items.forEach(({r},i)=>{
  const x=graphX+graphW*r.x,y=mid+displayH*r.y,w=r.w*graphW,h=r.h*displayH;
  if(r.w){box(x,y,w,h,'','#ffffff',6,6);box(x,y,w,h,'',blue,6,3)}
  const ax=x+w,ay=y;
  let cx=ax+(r.w?0:(x>graphX+graphW-60?-33:33)),cy=ay+(r.w?0:(y<mid+60?31:-31));
  for(let k=0;k<30;k++){
   cx=clamp(cx,graphX+5,graphX+graphW-5);cy=clamp(cy,mid+4,mid+displayH-4);
   if(!used.some(p=>Math.hypot(p.x-cx,p.y-cy)<48))break;
   cx=ax+Math.cos(k*2.4)*(52+3*k);cy=ay+Math.sin(k*2.4)*(52+3*k)
  }
  used.push({x:cx,y:cy});
  if(Math.hypot(ax-cx,ay-cy)>20){
   g.beginPath();g.moveTo(ax,ay);g.lineTo(cx,cy);g.strokeStyle='white';g.lineWidth=6;g.stroke();g.strokeStyle=blue;g.lineWidth=3;g.stroke();
   g.beginPath();g.arc(ax,ay,5,0,Math.PI*2);g.fillStyle=blue;g.fill();g.strokeStyle='white';g.lineWidth=1.5;g.stroke()
  }
  badge(i+1,cx,cy,22)
 });
 let y=detailsTop;
 const left=long?pad:pad+leftW+gap;
 layout.forEach(({n,text,refs,height},i)=>{
  if(i||long)box(left,y-14,rightW,1.5,rule,'',0);
  badge(i+1,left+19,y+19,19);label(title(n),left+50,y+5,25,650);
  text.forEach((line,k)=>label(line,left+1,y+51+k*35,23,470));
  for(const {a,src,lbl,w,h,x,labelY,imageY} of refs){
   const rx=left+x,ry=y+imageY;
   lbl.forEach((s,k)=>label(s,rx,y+labelY+k*29,21,620,blue));
   box(rx,ry,w,h,'white',rule,10,1.4);
   showPart(a.im,src,rx+8,ry+8,w-16,h-16)
  }
  y+=height+26
 });
 return sheet
}
let previewCanvas=null,previewText='',textMode=false;
function setTab(text){
 const original=plainMarked();
 $('showText').parentElement.hidden=original;
 const options=$('arrangement');
 options.hidden=text||original||referenceCount()<2;
 const compact=state.arrangement==='compact';
 $('vertical').setAttribute('aria-pressed',String(!compact));
 $('compact').setAttribute('aria-pressed',String(compact));
 if(original)text=false;
 textMode=text;$('sheet').hidden=text;$('prompt').hidden=!text;$('showImage').setAttribute('aria-pressed',String(!text));$('showText').setAttribute('aria-pressed',String(text));
 $('summary').textContent=original?'已保留原屏标注和截图尺寸。':text?'文字说明不含图片，建议搭配合成图。':state.items.some(n=>n.refs.length)?'按编号查看参考图。点击图片可放大。':'点击图片可放大查看标注。';
 $('send').querySelector('span').textContent=original?'复制图片':text?'复制说明':'复制合成图';
 $('download').hidden=text;zoomSheet(false);$('receipt').scrollTop=$('receipt').scrollLeft=0
}
function setArrangement(value){
 if(copyBusy||textMode||!$('out').open||referenceCount()<2||(state.arrangement||'vertical')===value)return;
 try{
  const pane=$('receipt');
  const offset=pane.scrollTop/Math.max(1,pane.scrollHeight-pane.clientHeight);
  const canvas=compose(value),old=previewCanvas;
  canvas.setAttribute('aria-label',old.getAttribute('aria-label'));
  state.arrangement=value;
  previewCanvas=canvas;$('sheet').replaceChildren(canvas);old.width=0;
  setTab(false);pane.scrollTop=offset*(pane.scrollHeight-pane.clientHeight)
 }catch(e){toast(e.message)}
}
$('vertical').onclick=()=>setArrangement('vertical');
$('compact').onclick=()=>setArrangement('compact');
function zoomSheet(large){
 const el=$('sheet'),frame=$('receipt');
 el.setAttribute('aria-pressed',String(large));el.title=large?'点击还原合成图':'点击放大合成图';
 el.setAttribute('aria-label',el.title);
 if(!large){el.style.width='';return}
 el.style.width=Math.max(Math.min(1410,previewCanvas.width),frame.clientWidth*1.5)+'px'
}
function toggleZoom(e){
 const el=$('sheet'),frame=$('receipt'),r=el.getBoundingClientRect();
 const x=e?.detail?(e.clientX-r.left)/r.width:.5;
 const y=e?.detail?(e.clientY-r.top)/r.height:.5;
 const enlarge=el.getAttribute('aria-pressed')!=='true';
 zoomSheet(enlarge);
 frame.scrollLeft=el.clientWidth*x-frame.clientWidth/2;
 frame.scrollTop=el.clientHeight*y-frame.clientHeight/2
}
$('sheet').onclick=toggleZoom;
$('sheet').onkeydown=e=>{if(!e.ctrlKey&&!e.metaKey&&(e.key==='Enter'||e.key===' ')){e.preventDefault();toggleZoom()}};
function showPreview(canvas=null,text=false){
 if(!state.items.length&&!plainMarked()){toast('先在图上标一处，或按回车批注整张。');return}
 if(!valid())return;
 $('toast').hidden=true;
 try{
  previewCanvas=canvas||compose();previewText=plainMarked()?'':promptText();
  previewCanvas.setAttribute('aria-label',state.items.some(n=>n.refs.length)?'带编号的原图与对应参考图':'带标注的原图');
  $('sheet').replaceChildren(previewCanvas);$('prompt').textContent=previewText;
  setTab(text);$('out').showModal();report()
 }catch(e){toast(e.message)}
}
$('preview').onclick=()=>showPreview();
$('showText').onclick=()=>setTab(true);$('showImage').onclick=()=>setTab(false);
$('out').addEventListener('close',()=>{previewCanvas=null;previewText='';$('sheet').replaceChildren();$('prompt').textContent=''});
function backToCrop(){
 if(drag||moving||loading||copyBusy)return;
 if(!inline()){bridge('close');return}
 if(state.items.some(n=>!blank(n))&&modified&&!delivered){
  ask('回到截图工具？','会移除当前批注和参考图。截图、箭头、文字和遮挡都保留。','放弃批注',()=>bridge('back'))
 }else bridge('back')
}
$('back').onclick=backToCrop;
function cancel(){
 if(isComposing||copyBusy)return;
 const dialog=document.querySelector('dialog[open]');
 if($('decision').open){$('decision').close();return}
 if(dialog){dialog.close();return}
 if(drag){cancelGesture();return}
 if(!$('trayList').hidden){hideList();return}
 if(concealed){concealed=false;layout();return}
 if(state.active>=0){closeNote();return}
 if(!$('reticle').hidden){$('reticle').hidden=true;return}
 if(inline())backToCrop();else $('minimize').click()
}
async function deliver(kind='image'){
 if(!valid())return;
 const text=kind==='text',hasDialog=$('out').open;
 let canvas;
 try{
  if(!text)canvas=previewCanvas||compose();
  const stamp=epoch;
  copyBusy=true;updateButtons();$('vertical').disabled=$('compact').disabled=$('send').disabled=$('download').disabled=true;
  const payload=text?{text:previewText||promptText()}:{image:(plainMarked()?state.base.src:canvas.toDataURL('image/png')).split(',')[1]};
  if(!text&&!payload.image)throw Error('图片过长，请分成两组。');
  const result=await bridge(kind,payload);
  if(result?.cancel)return;
  if(!result?.ok){
   copyBusy=false;
   if(!hasDialog&&canvas)showPreview(canvas);
   return toast(result?.error||'复制失败，请试试保存 PNG。')
  }
  if(!text&&epoch===stamp)delivered=true;
  if(kind==='image'&&epoch===stamp){
   latestCopy={...snapshot(),active:-1};copiedEdits=modified;
   if(!inline())await bridge('remember')
  }
  report();
  if(kind==='image'&&inline()&&stamp===epoch){
   if($('out').open)$('out').close();
   state.active=-1;paint();
   await bridge('finish')
  }else toast(plainMarked()?(kind==='image'?'已复制标注图片，按 ⌘V 粘贴。':'已保存标注图片。'):kind==='image'?'已复制 1 张合成图，按 ⌘V 粘贴。':text?'已复制文字，请同时附上图片。':'已保存合成图。')
 }catch(e){toast(e.message||'导出失败，请减少图片尺寸。')}
 finally{copyBusy=false;$('vertical').disabled=$('compact').disabled=$('send').disabled=$('download').disabled=false;updateButtons()}
}
$('copy').onclick=()=>deliver();$('send').onclick=()=>deliver(textMode?'text':'image');
$('download').onclick=()=>deliver('save');
function command(name){
 if(isComposing||copyBusy)return;
 if(name==='escape'){cancel();return}
 if(loading||drag||moving)return;
 const dialog=document.querySelector('dialog[open]'),form=document.activeElement?.matches('textarea,input');
 if(form&&dialog===$('traitDialog')){
  if(name==='undo'||name==='redo')document.execCommand(name);
  if(name==='paste'){
   const el=document.activeElement;
   return bridge('paste').then(r=>{if(el===document.activeElement&&r.text)document.execCommand('insertText',false,r.text)})
  }
  return
 }
 if(name==='copy'&&(!dialog||dialog===$('out')))return deliver(dialog&&textMode?'text':'image');
 if(name==='save'&&(!dialog||dialog===$('out')))return deliver('save');
 if(dialog)return;
 if(name==='help'){$('tips').showModal();return}
 if(name==='paste')return importFrom('paste');
 if(name==='open')return importFrom(inline()||state.active>=0?'openRefs':'openBase',state.active);
 if(name==='reference')return requestReference();
 if(name==='preview')return showPreview();
 if(name==='undo'||name==='redo'){
  if(form&&document.queryCommandEnabled(name)){document.execCommand(name);return}
  goHistory(name==='redo');return
 }
 if(name==='return'){
  if(state.active>=0)closeNote();
  else if(!state.items.length)add(rect());
  else showPreview();
 }
}
window.addEventListener('compositionstart',()=>isComposing=true);
window.addEventListener('compositionend',()=>isComposing=false);
window.addEventListener('keydown',e=>{
 if(e.isComposing||isComposing||e.keyCode===229)return;
 const mod=e.metaKey||e.ctrlKey,k=e.key.toLowerCase(),form=e.target.matches('input,textarea,[contenteditable]');
 if(k==='escape'){e.preventDefault();cancel();return}
 if(drag||moving||copyBusy){e.preventDefault();return}
 if(mod){
  const action={enter:'copy',s:'save',o:'open',v:'paste',z:e.shiftKey?'redo':'undo',w:'escape'}[k];
  if(action){
   if(form&&k==='z'&&document.queryCommandEnabled(action))return;
   if(document.querySelector('dialog[open]')&&k==='v')return;
   e.preventDefault();command(action);return
  }
 }
 if(document.querySelector('dialog[open]')||e.defaultPrevented||loading)return;
 if(k==='enter'&&!e.shiftKey&&!e.target.matches('button,[data-pin]')){
  e.preventDefault();command('return');return
 }

 if(form||mod)return;
 if(inline()&&k===' '&&!e.repeat&&state.active<0&&!e.target.matches('button')){
   e.preventDefault();concealed=!concealed;hideList();layout()
 }else if(k==='?'||k==='/'){$('tips').showModal();e.preventDefault()}
 else if(k==='g'&&!inline()&&state.active<0){add(rect());e.preventDefault()}
 else if(/^[1-8]$/.test(k)&&state.items[+k-1]){choose(+k-1);e.preventDefault()}
});
document.addEventListener('focusin',()=>report());
document.addEventListener('focusout',()=>requestAnimationFrame(report));
for(const d of document.querySelectorAll('dialog')){
 d.addEventListener('close',()=>{report();layout()});
 d.addEventListener('cancel',e=>{if(copyBusy)e.preventDefault()});
}
document.addEventListener('contextmenu',e=>{
 const b=e.target.closest('[data-custom]');
 if(b){e.preventDefault();openTrait(b);return}
 if(!e.target.matches('input,textarea,pre')){e.preventDefault();if(inline())cancel()}});
document.addEventListener('pointerdown',e=>{
 if(e.target.matches('#work')&&state.active>=0&&!drag&&!loading&&!copyBusy)closeNote()
});
function switchMode(mode,prefs,restore=false){
 if(restore&&latestCopy){
  state={...latestCopy,items:latestCopy.items.map(n=>({...n,r:{...n.r},refs:n.refs.map(a=>({...a,crop:{...a.crop},tags:[...a.tags]}))}))};
  past=[];future=[];modified=copiedEdits;delivered=true;typing=null;epoch++
 }
 if(document.querySelector('dialog[open]'))document.querySelector('dialog[open]').close();
 viewMode=mode;options=prefs||options;concealed=false;barPosition=cardPosition=null;
 for(const id of ['notes','toolbar'])$(id).removeAttribute('style');
 $('notes').scrollTop=0;
 appearance();paint();
 return true
}
async function start(payload){
 viewMode=payload.mode;options=payload.options||{};cropOnScreen=payload.frame;appearance();
 if(payload.image){
  const image=await decode('data:image/png;base64,'+payload.image);
  useBase(image,!!payload.nativeMarks&&!inline())
 }else if(!inline())await loadDemo();
 else throw Error('缺少选区');
 document.body.hidden=false;paint();
 if(payload.note){
  add(rect());const el=document.querySelector('.comment');
  el.value=payload.note;el.dispatchEvent(new Event('input'));el.select()
 }
 if(!payload.note&&!isDemo())$('shot').focus({preventScroll:true});
 fit();return true
}
window.noteApp={
 start,command,switchMode,syncTraits,
 preferences:prefs=>{options=prefs;appearance();const field=document.querySelector('.comment');if(field)autoSize(field);fit()},
 resume:(index,data)=>{if(!data)return true;if(state.active!==index||!state.items[index]){toast('请重新选中目标。');return false}return attach([data],index).then(()=>true)},
 notify:s=>toast(s),
 state:()=>({count:state.items.length,active:state.active,dirty:needsDelivery(),inline:inline(),form:document.activeElement?.matches('textarea,input')||false})
};
bridge('ready').catch(()=>{document.body.hidden=false;toast('请在拾图中打开批注。')});
