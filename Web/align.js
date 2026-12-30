
// Only uniform magnification and translation. Coordinates are in pixel edges,
// with sample centers at i+0.5. A position = B position * s + (x, y).
const matchScreens=(()=>{
 const abs=Math.abs,max=Math.max,min=Math.min,sqrt=Math.sqrt;
 function make(im,lim,rich){
  const k=min(1,lim/max(im.width,im.height)),w=Math.max(1,Math.ceil(im.width*k)),h=Math.max(1,Math.ceil(im.height*k));
  const c=document.createElement('canvas');c.width=w;c.height=h;
  const g=c.getContext('2d',{willReadFrequently:true});
  g.fillStyle='#fff';g.fillRect(0,0,w,h);g.imageSmoothingQuality='high';g.drawImage(im,0,0,im.width*k,im.height*k);
  const rgba=g.getImageData(0,0,w,h).data,n=w*h,l=new Uint8Array(n);
  c.width=c.height=1;
  for(let i=0;i<n;i++)l[i]=(rgba[4*i]*73+rgba[4*i+1]*152+rgba[4*i+2]*31)>>8;
  const p={k,w,h,l},pts=[];
  const dx=new Int16Array(n),dy=new Int16Array(n),mag=new Float32Array(n);
  for(let i=w+1;i<n-w-1;i++){
   const x=dx[i]=l[i+1]-l[i-1],y=dy[i]=l[i+w]-l[i-w];
   mag[i]=x*x+y*y
  }
  const tile=max(4,Math.round(sqrt(w*h/(rich?3200:4500))));
  for(let top=3;top<h-3;top+=tile)for(let left=3;left<w-3;left+=tile){
   let best=12*12,r=0;
   for(let y=top,ye=min(h-3,top+tile);y<ye;y++)for(let i=y*w+left,end=y*w+min(w-3,left+tile);i<end;i++){
    if(mag[i]>best){best=mag[i];r=i}
   }
   if(r)pts.push({x:r%w+.5,y:Math.floor(r/w)+.5,i:r})
  }
  p.pts=pts;
  if(!rich)return p;
  const stride=w+1,I=new Float32Array(stride*(h+1));
  for(let y=0;y<h;y++){let a=0;for(let x=0;x<w;x++){a+=l[y*w+x];const i=(y+1)*stride+x+1;I[i]=I[i-stride]+a}}
  function sat(x,y){
   x=min(w,max(0,x));y=min(h,max(0,y));
   const a=min(w-1,x|0),b=min(h-1,y|0),i=a+b*stride,u=x-a,v=y-b;
   return (I[i]*(1-u)+I[i+1]*u)*(1-v)+(I[i+stride]*(1-u)+I[i+stride+1]*u)*v
  }
  const cs=[];
  const cell=max(7,Math.ceil(sqrt(w*h/1450)));
  for(let top=4;top<h-4;top+=cell)for(let left=4;left<w-4;left+=cell){
   let score=330,r=0;
   for(let y=top;y<min(h-4,top+cell);y++)for(let x=left;x<min(w-4,left+cell);x++){
    const i=y*w+x;if(mag[i]<48)continue;
    let xx=0,yy=0,xy=0;
    for(let j=i-2*w;j<=i+2*w;j+=w)for(let u=j-2;u<=j+2;u++){
     const a=dx[u],b=dy[u];xx+=a*a;yy+=b*b;xy+=a*b
    }
    const tr=xx+yy,corner=(xx*yy-xy*xy)/(tr+1);
    if(corner>score){score=corner;r=i}
   }
   if(r)cs.push({x:r%w+.5,y:Math.floor(r/w)+.5,q:score})
  }
  cs.sort((a,b)=>b.q-a.q);
  const keep=[],grid=new Uint8Array(42),sep=cell*.61;
  for(let loop=0;loop<2;loop++)for(let u of cs){
   if(keep.length>=320)break;
   if(u.added)continue;
   const j=Math.floor(u.x/w*6)+6*Math.floor(u.y/h*7);
   if(!loop&&grid[j]>=8)continue;
   if(keep.some(v=>abs(u.x-v.x)<sep&&abs(u.y-v.y)<sep))continue;
   keep.push(u);grid[j]++;u.added=true
  }
  p.c=keep;p.dx=dx;p.dy=dy;p.mag=mag;
  p.describe=radius=>{
   const vec=new Float32Array(64*keep.length),buf=new Float64Array(81);
   for(let i=0;i<keep.length;i++){
    const {x,y}=keep[i],step=radius/4;
    for(let j=0;j<9;j++)for(let t=0;t<9;t++)buf[j*9+t]=sat(x+(t-4)*step,y+(j-4)*step);
    let avg=0,d=64*i;
    for(let j=0;j<8;j++)for(let t=0;t<8;t++){
     const a=j*9+t;
     avg+=(vec[d++]=(buf[a+10]+buf[a]-buf[a+9]-buf[a+1])/(step*step))
    }
    avg/=64;let norm=0;
    for(let v=i*64;v<d;v++){const t=vec[v]-avg;vec[v]=t;norm+=t*t}
    const inv=norm>160?1/sqrt(norm):0;
    for(let v=i*64;v<d;v++)vec[v]*=inv
   }
   return vec
  };
  return p
 }
 function samples(a,b){
  let matches=[],M=a.c.length,N=b.c.length;
  if(!M||!N)return [];
  const F=a.describe(15);
  for(const radius of [5.3,7.5,10.6,15,21.21,30,42.42]){
   const G=b.describe(radius),which=new Int16Array(N),q=new Float32Array(N),next=new Float32Array(N),ia=new Int16Array(M),qa=new Float32Array(M),nb=new Float32Array(M);
   for(let i=0,r=0;i<M;i++,r+=64)for(let j=0,t=0;j<N;j++,t+=64){
    let d=0;for(let k=0;k<64;k+=4)d+=F[r+k]*G[t+k]+F[r+k+1]*G[t+k+1]+F[r+k+2]*G[t+k+2]+F[r+k+3]*G[t+k+3];
    if(d>qa[i]){nb[i]=qa[i];qa[i]=d;ia[i]=j}else if(d>nb[i])nb[i]=d;
    if(d>q[j]){next[j]=q[j];q[j]=d;which[j]=i}else if(d>next[j])next[j]=d
   }
   for(let i=0;i<M;i++){
    const j=ia[i];if(q[j]<.69||which[j]!==i)continue;
    const margin=q[j]-max(nb[i],next[j]);
    matches.push({i,j,a:a.c[i],b:b.c[j],r:15/radius,q:q[j]+min(.22,margin)*.7})
   }
  }
  matches.sort((a,b)=>b.q-a.q);
  const seen=new Set();
  return matches.filter(m=>{const key=m.i*1000+m.j;if(seen.has(key))return false;seen.add(key);return true}).slice(0,340)
 }
 const conv=(t,k1,k2)=>({s:t.s*k1/k2,x:t.x*k1,y:t.y*k1});
 function overlap(t,a,b){
  const x=max(t.x,0),y=max(t.y,0),w=min(a.w,b.w*t.s+t.x)-x,h=min(a.h,b.h*t.s+t.y)-y;
  return w>12&&h>12?w*h/min(a.w*a.h,b.w*b.h*t.s*t.s):0
 }
 function hypotheses(a,b,ms){
  let best=[],m=ms.length;
  const spread=min(max(a.w,a.h),max(b.w,b.h))*.065;
  function add(s,x,y){
   const t={s,x,y};if(s<.23||s>4.4||!Number.isFinite(s)||overlap(t,a,b)<.24)return;
   let tol=max(2,2.4*s),votes=0;
   for(let i=0;i<m;i++){
    const p=ms[i],dx=abs(p.a.x-x-s*p.b.x),dy=abs(p.a.y-y-s*p.b.y);
    if(dx>tol||dy>tol)continue;
    votes+=max(.05,p.q-.52)*(2-(dx*dx+dy*dy)/(tol*tol))
   }
   if(votes<1.54||best.length>=26&&votes<best[best.length-1].v)return;
   let idx=best.findIndex(u=>abs(u.s-s)*max(b.w,b.h)<7&&abs(u.x-x)<5&&abs(u.y-y)<5);
   if(idx!==-1){if(votes<=best[idx].v)return;best.splice(idx,1)}
   best.push({...t,v:votes});best.sort((p,q)=>q.v-p.v);if(best.length>26)best.pop()
  }
  for(let i=0;i<min(155,m);i++){
   const p=ms[i];
   for(let j=i+1;j<m;j++){
    const f=ms[j],u=p.a.x-f.a.x,v=p.a.y-f.a.y,c=p.b.x-f.b.x,d=p.b.y-f.b.y;
    const n=c*c+d*d;if(n<spread*spread||u*u+v*v<spread*spread)continue;
    const s=(c*u+d*v)/n;
    if(s<=.23||s>4.4||abs(s*c-u)>3*max(s,1)||abs(s*d-v)>3*max(s,1))continue;
    add(s,(p.a.x+f.a.x-(p.b.x+f.b.x)*s)/2,(p.a.y+f.a.y-(p.b.y+f.b.y)*s)/2)
   }
  }
  const options=[];
  function suggest(s,x,y){if(overlap({s,x,y},a,b)>.18&&!options.some(t=>abs(t.s-s)<.0002&&abs(t.x-x)<.25&&abs(t.y-y)<.25))options.push({s,x,y})}
  for(const t of best.slice(0,14)){
   let {s,x,y}=t;
   for(let n=0;n<3;n++){
    const tol=max(2,2.3*s)*(n===0?1.75:1);
    let ax=0,ay=0,bx=0,by=0,ss=0,ab=0,N=0;
    for(const p of ms){
     const a=p.a,b=p.b;
     if(abs(a.x-x-s*b.x)>tol||abs(a.y-y-s*b.y)>tol)continue;
     ax+=a.x;ay+=a.y;bx+=b.x;by+=b.y;ss+=b.x*b.x+b.y*b.y;ab+=a.x*b.x+a.y*b.y;N++
    }
    if(N<2||ss-(bx*bx+by*by)/N<36)break;
    s=(ab-(ax*bx+ay*by)/N)/(ss-(bx*bx+by*by)/N);
    x=(ax-s*bx)/N;y=(ay-s*by)/N
   }
   if(s>.18)suggest(s,x,y)
  }
  for(let s of [a.k/b.k,a.w/b.w,a.h/b.h]){
   suggest(s,0,0);
   const x=a.w-b.w*s,y=a.h-b.h*s;
   suggest(s,x/2,y/2);suggest(s,x,y);suggest(s,x/2,0);suggest(s,0,y/2)
  }
  return options
 }
 function edgeFit(u,v,s,x,y){
  let n=0,hit=0,div=0,mask=0;
  const step=max(1,Math.floor(u.pts.length/1150));
  for(let i=0;i<u.pts.length;i+=step){
   const p=u.pts[i],r=p.i,a=p.x*s+x,b=p.y*s+y;
   if(a<2||b<2||a>v.w-2||b>v.h-2)continue;
   const j=(a|0)+(b|0)*v.w;let val=0;
   const ax=u.dx[r],ay=u.dy[r],u2=u.mag[r];
   for(let t=j-v.w;t<=j+v.w;t+=v.w)for(let l=t-1;l<=t+1;l++){
    const v2=v.mag[l];
    if(v2<81)continue;
    const d=ax*v.dx[l]+ay*v.dy[l];
    if(d>0)val=max(val,d*d/(u2*v2)*min(1,3*v2/u2,3*u2/v2))
   }
   n++;hit+=val;
   if(val>.77){const index=(p.x/u.w*5|0)+5*(p.y/u.h*5|0);if(!(mask&(1<<index))){mask|=1<<index;div++}}
  }
  return {n,r:hit/max(1,n),div}
 }
 function verify(t,a,b,ms){
  const {s,x,y}=t,o=overlap(t,a,b);
  const A=edgeFit(a,b,1/s,-x/s,-y/s),B=edgeFit(b,a,s,x,y);
  const tol=max(2.5,2.5*s);
  let inliers=0,l=Infinity,r=-Infinity,up=Infinity,bot=-Infinity;
  for(const p of ms){
   if(abs(p.a.x-x-s*p.b.x)<tol&&abs(p.a.y-y-s*p.b.y)<tol){
    inliers++;l=min(l,p.a.x);r=max(r,p.a.x);up=min(up,p.a.y);bot=max(bot,p.a.y)
   }
  }
  const span=max((r-l)/min(a.w,s*b.w),(bot-up)/min(a.h,s*b.h));
  const strength=(A.r+B.r)/2,spread=min(A.div,B.div),n=min(A.n,B.n);
  const rank=strength*.64+min(.24,inliers*.011)+o*.08+min(.04,spread*.004);
  return {...t,rank,inliers,span,spread,strength,n,o,lo:min(A.r,B.r)}
 }
 function trans(t,a,b){return {s:t.s*b.k/a.k,x:t.x/a.k,y:t.y/a.k}}
 // Subpixel refinement samples the same physical locations on both images.
 function loss(u,v,s,x,y){
  let n=0,penalty=0;const l=v.l,W=v.w,H=v.h;
  const step=max(1,Math.floor(u.pts.length/1900));
  for(let j=0;j<u.pts.length;j+=step){
   const {i,x:px,y:py}=u.pts[j];
   const a=px*s+x-.5,b=py*s+y-.5;
   if(a<1||b<1||a>W-2||b>H-2)continue;
   let X=a|0,Y=b|0,ix=X+Y*W,fx=a-X,fy=b-Y;
   const z=u.l[i]-((l[ix]*(1-fx)+l[ix+1]*fx)*(1-fy)+(l[ix+W]*(1-fx)+l[ix+W+1]*fx)*fy);
   penalty+=z*z/(1050+z*z);n++
  }
  return n<5?1:penalty/n
 }
 function polish(t,a,b){
  let m=conv(t,a.k,b.k),cx=(max(0,-m.x/m.s)+min(b.w,(a.w-m.x)/m.s))/2,cy=(max(0,-m.y/m.s)+min(b.h,(a.h-m.y)/m.s))/2;
  const span=max(50,min(a.h/m.s,b.h),min(a.w/m.s,b.w));
  function evalt(o){
   const {s,x,y}=o;
   return loss(b,a,s,x,y)*.5+loss(a,b,1/s,-x/s,-y/s)*.5
  }
  let val=evalt(m);
  function improve(o,tol=0){const e=evalt(o);if(e<val+tol){val=e;m=o}}
  for(const amount of [3,1.5,.75,.375,.18,.08,.035]){
   for(let j=0;j<4;j++){
    let {x,y,s}=m;let prev=val;
    for(let d of [amount,-amount])improve({s,x:x+d,y});
    ({x,y,s}=m);
    for(let d of [amount,-amount])improve({s,x,y:y+d});
    ({x,y,s}=m);
    for(let d of [amount*1.8/span,-amount*1.8/span])improve({s:s+d,x:x-d*cx,y:y-d*cy});
    if(prev===val)break
   }
  }
  const init=trans(m,a,b),round=Math.round;
  for(const ratio of [init.s,1,.5,2,.8,1.25,.75,4/3,3,1/3,2/3,1.5,1.6,.625,round(init.s*100)/100]){
   const s=ratio*a.k/b.k;if(abs(s-m.s)*span>1.35)continue;
   const X=(m.x+(m.s-s)*cx)/a.k,Y=(m.y+(m.s-s)*cy)/a.k;
   const x=round(X)*a.k,y=round(Y)*a.k;
   improve({s,x,y},.00011);
   improve({s,x:round(X/ratio)*s*b.k,y:round(Y/ratio)*s*b.k},.00007)
  }
  const out=trans(m,a,b),extent=max(32,span/b.k);
  const candidates=[1,2,.5,3,1/3,1.5,2/3,.75,4/3,round(out.s*100)/100,100/round(100/out.s)];
  for(const s of candidates){
   if(s<=0||abs(s-out.s)*extent>.27*max(1,s))continue;
   let x=out.x+(out.s-s)*cx/b.k,y=out.y+(out.s-s)*cy/b.k;
   const snapped=q=>abs(q-round(q))<.17?round(q):abs(q/s-round(q/s))<.17?s*round(q/s):q;
   const p={s,x:snapped(x),y:snapped(y)};
   if(evalt(conv(p,a.k,b.k))<=val+.0065)return p
  }
  return out
 }
 function solve(A,B){
  const a=make(A,800,true),b=make(B,800,true);
  const same=A.width===B.width&&A.height===B.height;
  const orig={s:1,x:0,y:0};
  if(min(a.w,a.h,b.w,b.h)<20||min(a.pts.length,b.pts.length)<8)return {ok:false,t:orig,reason:'sparse'};
  if(same&&loss(a,b,1,0,0)<.001&&loss(b,a,1,0,0)<.001)return {ok:true,t:orig,reason:'identity'};
  const matches=samples(a,b);
  let options=hypotheses(a,b,matches).map(t=>verify(t,a,b,matches)).sort((a,b)=>b.rank-a.rank);
  const enough=v=>v.o>=.26&&v.n>=10&&v.lo>.29&&v.spread>=3&&(
   v.inliers>=7&&v.strength>.45&&v.span>.245||
   v.inliers>=4&&v.strength>.585&&v.span>.31||
   v.inliers>=2&&v.strength>.79&&v.span>.29&&v.n>=24||
   v.strength>.937&&v.n>22&&v.spread>4&&v.o>.68
  );
  let winner=options.find(enough);
  if(!winner)return {ok:false,t:orig,reason:'weak'};
  const other=options.find(v=>enough(v)&&v!==winner&&abs(v.x-winner.x)+abs(v.y-winner.y)+abs(v.s-winner.s)*max(b.w,b.h)>22);
  if(other&&winner.rank-other.rank<.024&&winner.inliers<=other.inliers*1.28)return {ok:false,t:orig,reason:'ambiguous'};
  let guess=trans(winner,a,b);
  if(same&&abs(guess.s-1)*max(a.w,a.h)<2.1&&Math.hypot(winner.x,winner.y)<2.2)guess=orig;
  let fit=polish(guess,make(A,2070,false),make(B,2070,false));
  if(same&&Math.hypot(fit.x,fit.y)<.65&&abs(fit.s-1)*max(A.width,A.height)<1.1)fit=orig;
  const final=verify(conv(fit,a.k,b.k),a,b,matches);
  if(!Number.isFinite(fit.s+fit.x+fit.y)||fit.s<.03||fit.s>32||!enough(final)||final.rank<winner.rank-.045)return {ok:false,t:orig,reason:'uncertain'};
  return {ok:true,t:fit,reason:'matched'}
 }
 return solve
})();


// Both the editor and temporary pin window compare only the common region.
function alignedPixels(a,b,params,origin={x:0,y:0}){
 const {s,x,y}=params;
 const left=Math.max(0,x),top=Math.max(0,y),right=Math.min(a.width,x+s*b.width),bottom=Math.min(a.height,y+s*b.height);
 if(!Number.isFinite(x+y+s)||s<.01||s>100||right-left<2||bottom-top<2){return null}
 const k=Math.min(1,1/s,2400/Math.max(right-left,bottom-top)),w=Math.max(1,Math.floor((right-left)*k+1e-5)),h=Math.max(1,Math.floor((bottom-top)*k+1e-5));
 const view={x:origin.x+(left-x)/s,y:origin.y+(top-y)/s,w:w/(k*s),h:h/(k*s)};
 const imgs=[a,b].map((im,i)=>{
  const c=canvas(w,h),g=c.getContext('2d',{willReadFrequently:true});
  g.fillStyle='#fff';g.fillRect(0,0,w,h);g.imageSmoothingQuality='high';
  const factor=i?k*s:k;
  g.drawImage(im,((i?x:0)-left)*k,((i?y:0)-top)*k,im.width*factor,im.height*factor);return c
 });
 const [p,q]=imgs.map(c=>c.getContext('2d').getImageData(0,0,w,h)),diff=canvas(w,h);
 let count=0;
 for(let i=0;i<q.data.length;i+=4){
  const A=p.data,B=q.data;
  if(Math.max(Math.abs(A[i]-B[i]),Math.abs(A[i+1]-B[i+1]),Math.abs(A[i+2]-B[i+2]))>22){B[i]=255;B[i+1]=94;B[i+2]=36;count++}
  else B[i]=B[i+1]=B[i+2]=40+.36*(.25*B[i]+.6*B[i+1]+.15*B[i+2])
 }
 diff.getContext('2d').putImageData(q,0,0);
 return {s,x,y,view,imgs,diff,ratio:(count*100/w/h).toFixed(2)+'%'}
}
