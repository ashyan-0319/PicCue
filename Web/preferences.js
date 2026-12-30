'use strict';
const Prefs=(()=>{
 const defaults={keepHistory:false,historyEntry:'both',theme:'dark',size:'normal',density:'regular',start:'empty',focus:true,hints:true,copy:'copy',shortcut:'S',annotation:'window'};
 let model={...defaults,...window.initialPrefs};
 const root=document.documentElement,media=matchMedia('(prefers-color-scheme: dark)');
 const modes=[['system','跟随系统'],['light','亮色'],['dark','暗色']];
 const sections=[
  ['appearance','Palette','外观','主题 亮色 浅色 暗色 深色 跟随系统 配色 字号 字体 文字大小 列表密度 紧凑 缩略图'],
  ['general','Settings2','通用','新手教程 批注 批注 弹窗 独立窗口 原屏 浮层 收起 恢复 参考特征 练习 指南 入门 启动 示例 空白 提示 输入 框选 自动 聚焦'],
  ['history','Clipboard','历史剪贴板','记录 剪贴板 复制 文字 图片 灵动岛 菜单栏 状态栏 隐私 清空'],
  ['toolbar','SlidersHorizontal','工具栏','截图 自定义 图标 排序 显示 隐藏 批注'],
  ['export','ImageDown','复制与导出','保存 隐私 多图 说明 合成图 剪贴板 图片 本地'],
  ['keys','Keyboard','快捷键','全局框选截图 截取窗口 屏幕取色 贴图 显隐 延时 OCR 文字识别 控件 鼠标穿透 权限 屏幕录制 标注 键盘 复制 粘贴 撤销 重做 切换 菜单栏 录入'],
  ['about','Info','关于拾图','PicCue 版本 开源 许可 作者 联系方式 GitHub ash.yan ashyan-0319'+(window.contactEmail?' 邮箱 邮件':'')]
 ];
 let page='appearance',currentKey=model.shortcut;
 let keyMap=null,conflict=false;
 const key=()=>{const rec=keyMap?.entries.find(c=>c.name==='area');return rec?(rec.conflict||rec.value==='未设置'?'⌘N':rec.value):['conflict','off'].includes(currentKey)?'⌘N':'⌃⇧'+currentKey};
 const defaultsList=[['area','框选截图','S'],['window','截取窗口范围','W'],['full','截取主屏幕','F'],['delay','延时 3 秒截图','D'],['picker','屏幕取色','I'],['pinClip','剪贴板贴图','P'],['togglePins','隐藏或显示贴图','H'],['describe','截图并批注','G'],['showBoard','显示或收起 批注','B']];
 function populateShortcuts(){
  const rows=$('shortcutList');if(!rows)return;
  rows.replaceChildren();
  const entries=keyMap?.entries||defaultsList.map(([name,label,s])=>({name,label,value:name==='area'?key():'⌃⇧'+s,conflict:false}));
  for(const c of entries){
   const row=document.createElement('div'),label=document.createElement('span'),kbd=document.createElement('kbd');
   row.className='keyRow';label.textContent=c.label;kbd.textContent=(c.conflict?'已占用　':'')+c.value;
   if(c.conflict)kbd.className='taken';
   row.append(label,kbd);rows.append(row);
  }
  if($('shortcutMode'))$('shortcutMode').textContent=keyMap?.menu?'单击拾图图标打开菜单。按住 ⌥ 单击开始框选。':'单击拾图图标截图，右击打开菜单。';
 }
 function keyboard(raw){
  let data;try{data=JSON.parse(raw)}catch{return}
  if(!data||!Array.isArray(data.entries))return;
  keyMap=data;conflict=!!data.entries.find(c=>c.name==='area')?.conflict;
  populateShortcuts();apply()
 }
 function apply(){
  root.dataset.scheme=model.theme==='system'?(media.matches?'dark':'light'):model.theme;
  root.dataset.density=model.density;root.dataset.size=model.size;
 }
 function change(k,v){
  if(k==='reset')model={...defaults};else model[k]=v;
  if(k==='reset'){currentKey=model.shortcut;keyMap=null;send('resetShortcuts')}
  send('preferences',{value:JSON.stringify(model)});apply()
 }
 const field=(k,title,help,ctl)=>'<div class="prefRow"><div><label for="pref-'+k+'">'+title+'</label>'+(help?'<small>'+help+'</small>':'')+'</div>'+ctl+'</div>';
 function select(k,title,help,options){
  return field(k,title,help,'<select data-pref="'+k+'" id="pref-'+k+'">'+options.map(([v,n])=>'<option value="'+v+'" '+(v===model[k]?'selected':'')+'>'+n+'</option>').join('')+'</select>')
 }
 function toggle(k,title,help){
  return field(k,title,help,'<input type="checkbox" role="switch" id="pref-'+k+'" data-pref="'+k+'" '+(model[k]?'checked':'')+'>')
 }
 function content(k){
  switch(k){
   case 'appearance':return '<h4>主题</h4><div class="schemes">'+modes.map(([m,t])=>'<button data-theme="'+m+'" aria-pressed="'+(model.theme===m)+'"><span class="mini '+m+'"><span></span><i></i><b></b></span><span>'+t+icon('Check')+'</span></button>').join('')+'</div><h4>界面</h4>'+
    select('size','文字大小','调整界面文字，导出的图片保持原样。',[['normal','标准'],['large','较大']])+
    select('density','列表密度','调整图片列表和控件的间距。',[['regular','标准'],['compact','紧凑']]);
   case 'general':return '<h4>新手教程</h4><p>'+button('tour','功能图解')+button('quickPractice','原屏标注')+button('notesHelp','批注')+'</p><h4>打开拾图时</h4>'+
    select('start','启动方式','默认仅显示菜单栏中的拾图图标。浮条可从右键菜单临时呼出。',[['empty','仅菜单栏'],['example','批注示例']])+
    '<h4>编辑体验</h4>'+select('annotation','批注方式','独立窗口可以收起，找好参考图再回来粘贴。普通截图仍在原屏编辑。',[['window','独立窗口'],['inline','原屏浮层']])+
    toggle('focus','框选后自动进入输入框','批注时，选好位置就能打字。')+
    toggle('hints','显示操作提示','截图提示与复制反馈短暂显示，不拦截鼠标。');
   case 'toolbar':return '';
   case 'history':return '<h4>记录</h4>'+
    toggle('keepHistory','开启历史剪贴板','只记录开启后新复制的文字和图片，最多 50 条。关闭或退出拾图会清空记录。')+
    select('historyEntry','打开位置','右击菜单栏图标随时可打开。开启灵动岛后，指针在刘海或屏幕顶边中央稍停即可展开，移出自动收起。',[['menu','仅菜单栏'],['both','菜单栏和灵动岛']])+
    '<p>'+button('history','打开历史剪贴板')+'</p><h4>隐私</h4><p>记录只保留在本机内存。自动跳过标记为敏感或临时的内容、文件和过大的图片。未标记的密码等文字也可能被记录。可在历史面板删除单条或清空全部，系统剪贴板不受影响。</p>';
   case 'export':return '<h4>批注</h4><p>按 ⌘ 回车复制合成图。在预览中可以保存 PNG 或复制文字说明。多张参考图默认纵向排列，可切换为紧凑排版。</p><h4>文件路径</h4><p>从本机选择原图或参考图后，可以逐张选择附上路径。默认不附带。开启后，完整路径会出现在合成图和文字说明中，分享前请核对。</p><h4>隐私</h4><p>图片仅在本机处理。草稿和最近复制的批注保留到退出拾图。</p>';
   case 'keys':return '<div class="shortcutTop"><span id="shortcutMode"></span><button type="button" id="editShortcuts" class="primary">更改快捷键…</button></div><div id="shortcutList"></div>'+
     '<p>点「更改快捷键」可切到 F1 截图、F3 贴图。切换后拾图优先响应这两个键。若系统或其他应用已独占，保留原设置。</p><h4>原屏标注</h4><p>拖动框选，单击选择窗口范围。框选前 Tab 尝试识别纯色控件，R 复用上次范围。选定后双击空白处或回车复制，右击空选区可重选。空格收起工具条，⌘T 或 F 贴图，Esc 逐级取消。</p>'+
     '<h4>批注</h4><p>按 G 打开 批注，单击标位置，拖动框范围。按 ⌘M 收起，点屏幕右下角「继续批注」恢复。⌘V 贴参考图，⌘O 从文件添加。特征选填。回车收起，⌘回车复制。回看时点编号继续编辑。</p><h4>标记工具</h4><p>A 箭头，L 直线，T 文字，R 矩形，O 椭圆，N 编号，P 画笔，B 遮挡，V 移动。滚轮调粗细或字号。文字框内 ⇧回车换行，回车确认，Esc 取消。拖边框移动，双击改字。⌘B 粗体，⌘I 斜体，⌘+ / ⌘− 调字号。I 取色，按住 ⌥ 放大像素。X 在本机识别选区文字并复制。</p>'+
     '<p>方向键逐像素移动。⌘ 加方向键扩大对应边缘，⇧ 加方向键缩小。</p><h4>贴图</h4><p>贴出图片、文字或十六进制色值。点贴图后 E 标注，G 批注，⌘C 复制，1 至 4 旋转或翻转，0 复位。⇧双击缩略，双击关闭。右击可开启鼠标穿透，右击菜单栏中的拾图图标可恢复。</p><p>'+button('checkScreenAccess','检查截图权限…')+button('privacy','打开系统设置…')+'</p>';
   case 'about':return '<div class="aboutIntro"><span class="aboutMark">'+icon('Layers')+'</span><div><h3>拾图 · PicCue</h3><small>版本 0.9.3（23） · Intel 与 Apple 芯片 · macOS 14 及以上</small></div></div>'+
    '<p>在截图上标出位置，写一句或贴上参考图。所有编辑都在本机完成，复制后由你粘贴给 AI。</p>'+
    '<dl class="aboutContact"><div><dt>作者</dt><dd id="aboutAuthor">ash.yan</dd></div>'+
    '<div><dt>GitHub</dt><dd><button id="authorProfile" class="aboutLink" title="在浏览器中打开作者主页">github.com/ashyan-0319'+icon('ArrowUpRight')+'</button></dd></div>'+
    (window.contactEmail?'<div><dt>邮箱</dt><dd><button id="emailAuthor" class="aboutLink" title="给作者写邮件"></button><button id="copyContact" aria-label="复制邮箱" title="复制邮箱">'+icon('Copy')+'</button></dd></div>':'')+
    '</dl><div class="aboutFooter">'+button('licenses','开源许可…')+'<span id="contactStatus" role="status"></span></div>'
  }
 }
 function show(k){
  page=k;const body=$('prefBody');body.scrollTop=0;
  const section=sections.find(([id])=>id===k);
  for(const b of all('[data-page]'))b.setAttribute('aria-pressed',String(b.dataset.page===page));
  body.innerHTML=section?'<h2>'+section[2]+'</h2>'+content(k):'<h2>没有找到设置项</h2><p>试试「主题」「复制」或「截图」。</p>';
  if(k==='about'){
   $('authorProfile').onclick=()=>send('authorProfile');
   if($('emailAuthor')){
    $('emailAuthor').textContent=window.contactEmail;
    $('emailAuthor').onclick=()=>send('emailAuthor');
    $('copyContact').onclick=()=>send('copyContact')
   }
  }
  if(k==='toolbar')toolbarEditor(model,change);
  if(k==='keys') {
   populateShortcuts();
   $('editShortcuts').onclick=()=>send('shortcutPanel')
  }
  for(const btn of all('[data-theme]'))btn.onclick=()=>{
   change('theme',btn.dataset.theme);
   for(const b of all('[data-theme]'))b.setAttribute('aria-pressed',String(b===btn))
  };
  for(const input of all('[data-pref]'))input.onchange=()=>{
   change(input.dataset.pref,input.type==='checkbox'?input.checked:input.value)
  }
 }
 function open(){
  $('inside').innerHTML='<div class="prefWrap"><div class="prefNav"><h2>设置</h2><div class="searchBox">'+icon('Search')+'<input type="search" id="prefSearch" placeholder="搜索设置" aria-label="搜索设置"></div>'+sections.map(([id,i,n])=>'<button data-page="'+id+'">'+icon(i)+n+'</button>').join('')+'<em></em><button id="prefReset">'+icon('RotateCcw')+'恢复默认设置</button></div><div id="prefBody" class="prefBody"></div></div>';
  for(const b of all('[data-page]'))b.onclick=()=>show(b.dataset.page);
  const search=$('prefSearch');
  search.oninput=()=>{
   const q=search.value.trim().toLowerCase();
   const matched=sections.filter(([id,i,n,h])=>(n+h).toLowerCase().includes(q));
   for(const b of all('[data-page]'))b.hidden=!matched.some(([id])=>id===b.dataset.page);
   show(matched[0]?.[0]||'')
  };
  $('prefReset').onclick=()=>{
   $('prefBody').innerHTML='<h2>恢复默认设置？</h2><p>将重置外观、工具栏、批注偏好和快捷键，并关闭历史剪贴板、清空记录。</p><div class="row"><button id="cancelReset">取消</button><button id="doReset" class="primary">恢复默认</button></div>';
   $('cancelReset').onclick=()=>show(page);
   $('doReset').onclick=()=>{change('reset');search.value='';search.oninput()}
  };
  show(page||'appearance');

 }
 media.addEventListener('change',apply);
 document.addEventListener('mousedown',e=>{
  if(e.button===0&&e.clientY<48&&!e.target.closest('button,input,select,textarea,label'))send('dragWindow')
 });
 for(const b of all('button[title]'))if(!b.textContent.trim())b.setAttribute('aria-label',b.title);
 apply();
 return {get:()=>({...model}),open,show,key,keyboard,historyOn(){model.keepHistory=true;if(page==='history')show('history')}}
})();

Prefs.open();
document.addEventListener('click',e=>{const b=e.target.closest('[data-act]');if(b)send('action',{value:b.dataset.act})});
window.ashReceive=(kind,value,data)=>{
 if(kind==='contactStatus'){
   const result=$('contactStatus');
   if(!result)return;
   clearTimeout(result.timer);
   result.textContent=({copied:'已复制邮箱',failed:'复制失败，请重试',unavailable:'无法打开邮件应用，请复制邮箱',browser:'无法打开浏览器'})[value]||'';
   result.timer=setTimeout(()=>{result.textContent=''},2600)
 }
 if(kind==='barPreview'){
   const preview=$('previewBar');
   if(preview?.dataset.order===value){
    preview.src='data:image/png;base64,'+data;
    preview.alt='截图工具栏预览，'+(value?value.split(',').map(id=>captureTools[id][1]).join('、')+'、':'')+'复制、退出';
   }
 }
 if(kind==='keyboard')Prefs.keyboard(value);
 if(kind==='historyOn')Prefs.historyOn();
 if(kind==='history'||kind==='toolbar'){$('prefSearch').value='';for(const b of all('[data-page]'))b.hidden=false;Prefs.show(kind)}
};
send('ready');
