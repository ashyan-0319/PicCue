'use strict';
const $=id=>document.getElementById(id),all=q=>[...document.querySelectorAll(q)];
const send=(op,values={})=>window.webkit?.messageHandlers?.ash?.postMessage({op,...values});
const icon=id=>'<svg aria-hidden="true" viewBox="0 0 24 24">'+glyphs[id]+'</svg>';
const button=(act,label)=>'<button data-act="'+act+'">'+label+'</button>';
const captureTools={
 select:['MousePointer2','移动','V'],rect:['Square','矩形 / 椭圆','R / O'],arrow:['ArrowUpRight','箭头 / 直线','A / L'],
 pen:['Pencil','画笔','P'],text:['Type','文字','T'],number:['Hash','编号','N'],cover:['LockKeyhole','遮挡','B'],
 eyedropper:['Crosshair','取色','I'],colors:['Palette','颜色和线宽',''],undo:['Undo2','撤销','⌘Z'],pin:['Pin','贴图','F'],
 save:['Download','保存','⌘S'],ocr:['ScanLine','提取文字','X'],compare:['SplitSquareHorizontal','对比','C'],annotate:['MessageSquareText','批注','G']
};
const defaultsBar=window.nativeBar?.order||Object.keys(captureTools);
const toolIcon=id=>{
 const path=window.nativeBar?.paths?.[id];
 if(id==='colors')return '<i class="inkDot" aria-hidden="true"></i>';
 return path?'<svg aria-hidden="true" viewBox="0 0 24 24">'+path+'</svg>':icon(captureTools[id][0]);
};
function toolbarEditor(model,commit){
 const body=$('prefBody');
 let order=Array.isArray(model.toolbar)?model.toolbar.filter(k=>Object.hasOwn(captureTools,k)):[...defaultsBar];
 order=[...new Set(order)];
 let selected=null,drag=null;
 body.innerHTML='<div class="toolsHeading"><h2>框选后的工具栏</h2><button id="restoreTools">'+icon('RotateCcw')+'恢复默认</button></div>'+
 '<div class="sampleStage"><div class="cropMock"><i></i><i></i><i></i><i></i></div><img class="barImage" id="previewBar" alt="截图工具栏预览"></div>'+
 '<div class="toolsHeading"><h3>显示的工具 <span id="showCount"></span></h3><div id="nudge"><button data-move="left" title="向左移动所选工具" aria-label="向左移动">'+icon('ChevronLeft')+'</button><button data-move="right" title="向右移动所选工具" aria-label="向右移动">'+icon('ChevronRight')+'</button></div></div>'+
 '<div id="ordering" aria-label="工具顺序"></div><p class="toolHelp">拖动图标排序，或选中后用左右键移动。复制和退出始终保留。</p>'+
 '<h3>可选工具</h3><div id="toolOptions"></div><p class="toolHelp" role="status" id="applied">应用于框选后的工具栏，下次截图生效。贴图悬停和练习工具栏独立显示。</p>';
 function render(){
  $('showCount').textContent=order.length+' / '+defaultsBar.length;
  const preview=$('previewBar'),signature=order.join(',');
  if(preview.dataset.order!==signature){
   preview.dataset.order=signature;
   send('barPreview',{value:signature});
  }
  $('ordering').innerHTML=order.map(id=>{
   const [image,label,key]=captureTools[id];
   return '<button data-id="'+id+'" aria-pressed="'+(id===selected)+'" aria-label="'+label+'" title="'+label+(key?' ('+key+')':'')+'">'+toolIcon(id)+'</button>'
  }).join('')||'<span>仅显示复制和退出</span>';
  const i=order.indexOf(selected);
  document.querySelector('[data-move=left]').disabled=i<=0;
  document.querySelector('[data-move=right]').disabled=i<0||i===order.length-1;
  for(const b of all('[data-switch]'))b.checked=order.includes(b.dataset.switch)
 }
 function save(){
  commit('toolbar',[...order]);render();
  $('applied').textContent='已保存，下次截图生效。隐藏图标后仍可用快捷键。'
 }
 $('toolOptions').innerHTML=defaultsBar.map(id=>{
   const [image,label,key]=captureTools[id];
   return '<label><input type="checkbox" data-switch="'+id+'">'+toolIcon(id)+'<span>'+label+'</span><kbd>'+key+'</kbd></label>'
 }).join('');
 $('toolOptions').onchange=e=>{
   const id=e.target.dataset.switch;
   if(!id)return;
   if(e.target.checked){order.push(id);selected=id}
   else{order=order.filter(k=>k!==id);if(selected===id)selected=null}
   save()
 };
 $('restoreTools').onclick=()=>{order=[...defaultsBar];selected=null;save()};
 function move(i){
   if(i<0||i>=order.length||!selected)return;
   order.splice(order.indexOf(selected),1);order.splice(i,0,selected);save();
   document.querySelector('[data-id="'+selected+'"]')?.focus({preventScroll:true})
 }
 $('nudge').onclick=e=>{
   const b=e.target.closest('button');if(b)move(order.indexOf(selected)+(b.dataset.move==='left'?-1:1))
 };
 const list=$('ordering');
 list.onkeydown=e=>{
  if(!['ArrowLeft','ArrowRight'].includes(e.key)||!e.target.dataset.id)return;
  e.preventDefault();selected=e.target.dataset.id;move(order.indexOf(selected)+(e.key==='ArrowLeft'?-1:1))
 };
 list.onpointerdown=e=>{
   const tile=e.target.closest('button');if(!tile||e.button!==0)return;
   selected=tile.dataset.id;drag={x:e.clientX,y:e.clientY,from:tile};list.setPointerCapture(e.pointerId);
   for(const b of list.children)b.setAttribute('aria-pressed',String(b===tile));
   tile.focus({preventScroll:true})
 };
 list.onpointermove=e=>{
   if(!drag||Math.hypot(e.clientX-drag.x,e.clientY-drag.y)<4)return;
   const dest=document.elementFromPoint(e.clientX,e.clientY)?.closest('[data-id]');
   for(const b of list.children)b.classList.toggle('destination',b===dest&&b!==drag.from)
 };
 list.onpointerup=e=>{
   if(!drag)return;
   const dest=document.elementFromPoint(e.clientX,e.clientY)?.closest('[data-id]');
   const i=order.indexOf(dest?.dataset.id);drag=null;
   if(i>=0&&i!==order.indexOf(selected))move(i);
   else {render();document.querySelector('[data-id="'+selected+'"]')?.focus({preventScroll:true})}
 };
 list.onpointercancel=()=>{drag=null;render()};
 list.onclick=e=>{if(!e.detail&&e.target.dataset.id){selected=e.target.dataset.id;render();document.querySelector('[data-id="'+selected+'"]').focus()}};
 render();
}
