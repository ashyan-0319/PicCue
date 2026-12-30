// Offline, development-only asset builder. Generated assets ship in Web.
// Source: lucide 1.8.0. ISC and MIT notices are in Notices/Lucide.txt.
const fs=require('node:fs'),vm=require('node:vm'),library=require('lucide')
const lookup={
 'clipboard':'Clipboard','cursorarrow':'MousePointer2','rectangle':'RectangleHorizontal','arrow.up.right':'ArrowUpRight','line.diagonal':'Slash',
 'circle':'Circle','pencil.tip':'Pencil','textformat':'Type','number.circle':'Hash','lock.fill':'LockKeyhole','eyedropper':'Pipette',
 'text.viewfinder':'ScanText','arrow.uturn.backward':'Undo2','arrow.uturn.forward':'Redo2','text.bubble':'MessageSquareText',
 'pin':'Pin','square.and.arrow.down':'Download','doc.on.doc':'Copy','checkmark':'Check','xmark':'X','plus':'Plus',
 'rectangle.split.3x1':'Columns3','viewfinder':'Scan','square.stack.3d.up':'Layers','book':'BookOpen','gearshape':'Settings',
 'arrow.counterclockwise':'RotateCcw','xmark.circle':'CircleX','macwindow':'AppWindow','display':'Monitor','timer':'Timer',
 'eye.slash':'EyeOff','eye':'Eye','rectangle.stack':'Images','square.stack':'SquareStack','text.alignleft':'TextAlignStart',
 'rectangle.compress.vertical':'Minimize2','circle.lefthalf.filled':'Contrast','circle.fill':'CircleDot','cursorarrow.rays':'MousePointerClick',
 'rotate.right':'RotateCw','rotate.left':'RotateCcw','arrow.left.and.right.righttriangle.left.righttriangle.right':'FlipHorizontal',
 'arrow.up.and.down.righttriangle.up.righttriangle.down':'FlipVertical','doc.on.clipboard':'ClipboardPaste','plus.square':'SquarePlus',
 'rectangle.bottomthird.inset.filled':'PanelBottom','xmark.square':'SquareX','rectangle.on.rectangle':'PanelsTopLeft',
 'ellipsis.circle':'CircleEllipsis','lock.shield':'ShieldCheck','keyboard':'Keyboard',
 'checkmark.circle':'CircleCheck','exclamationmark.circle':'CircleAlert','chevron.down':'ChevronDown','bold':'Bold',
 'italic':'Italic','text.outline':'TypeOutline','minus':'Minus','grip':'GripVertical','note.window':'MessageSquareText',
 'minimize':'Minimize2','chevron.up':'ChevronUp','arrow.up.left.and.arrow.down.right':'MoveDiagonal2','paintpalette':'Palette'
}
const draw=name=>{
 const src=library[name]
 if(!Array.isArray(src))throw Error('Unknown Lucide icon '+name)
 return src.map(([node,attributes])=>'<'+node+' '+Object.entries(attributes).map(([k,v])=>k+'="'+v+'"').join(' ')+'/>').join('')
}
const names=Object.keys(vm.runInNewContext(fs.readFileSync('Web/icons.js','utf8')+';glyphs'))
for(const name of ['Minimize2','MessageSquarePlus','MessageSquareText','PanelBottomClose','ClipboardPaste','CircleQuestionMark','Expand','PanelTopOpen'])if(!names.includes(name))names.push(name)
const web=Object.fromEntries(names.map(name=>[name,draw(name)]))
const native=Object.fromEntries(Object.entries(lookup).map(([key,name])=>[key,draw(name)]))
// Original menu bar mark, based on AshSnap.svg. The cursor is solid for small sizes.
native['ashsnap.status']='<path stroke-width="2.55" d="M7.4 2.5H5.6Q2.5 2.5 2.5 5.6V7.4M15 2.5h1.8q3.1 0 3.1 3.1v1.8M2.5 15v1.8q0 3.1 3.1 3.1h1.8"/><path fill="black" stroke="none" d="M8.65 9.9Q8 8.1 9.85 8.8l11.8 5.11q1.88.83-.1 1.46l-4.88 1.55-1.75 4.82q-.72 1.89-1.46-.04Z"/>'
fs.writeFileSync('Web/icons.js','const glyphs='+JSON.stringify(web)+';\n')
fs.writeFileSync('Web/native-icons.json',JSON.stringify(native,null,2)+'\n')
console.log('Lucide web',names.length,'AppKit (including status mark)',Object.keys(native).length)
