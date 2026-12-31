import * as THREE from 'three';
import {OrbitControls} from 'three/examples/jsm/controls/OrbitControls.js';
import {Line2} from 'three/examples/jsm/lines/Line2.js';
import {LineGeometry} from 'three/examples/jsm/lines/LineGeometry.js';
import {LineSegments2} from 'three/examples/jsm/lines/LineSegments2.js';
import {LineSegmentsGeometry} from 'three/examples/jsm/lines/LineSegmentsGeometry.js';
import {LineMaterial} from 'three/examples/jsm/lines/LineMaterial.js';
THREE.ColorManagement.enabled=false;
// Vue 3D d'une face autour d'un point (Spot). Le point arrive dans
// window.SPOT_START = {lat, lon, name}, ou dans l'adresse (?lat=…&lon=…&nom=…).
// Relief et photo : IGN (Géoplateforme, sans clé). Fabrication : build.sh.
const N=1200, $=id=>document.getElementById(id), rad=Math.PI/180;
let S=2400, C=S/N; // côté du bloc et pas du relief, en mètres
const qs=new URLSearchParams(location.search),START=window.SPOT_START||{lat:+qs.get('lat'),lon:+qs.get('lon'),name:qs.get('nom')};
// Lambert 93.
const E0=.0818191910428158,LN=.725607765053267,LC=11754255.426096,X0=7e5,Y0=12655612.049876;
const l93=(lat,lon)=>{const p=lat*rad,L=Math.atanh(Math.sin(p))-E0*Math.atanh(E0*Math.sin(p)),r=LC*Math.exp(-LN*L),g=LN*(lon-3)*rad;return[X0+r*Math.sin(g),Y0-r*Math.cos(g)];};
const ll=(x,y)=>{const dx=x-X0,dy=Y0-y,L=-Math.log(Math.hypot(dx,dy)/LC)/LN;let p=Math.asin(Math.tanh(L));for(let i=0;i<5;i++)p=Math.asin(Math.tanh(L+E0*Math.atanh(E0*Math.sin(p))));return[p/rad,3+Math.atan2(dx,dy)/LN/rad];};
// CEN : centre du bloc. PT : point choisi dans la vue, décalé du centre quand une
// face voisine déjà enregistrée est réutilisée.
const DEP=l93(START.lat,START.lon);let CEN=DEP,PT=[0,0];const GAM=LN*(START.lon-3); // GAM : écart entre nord vrai et nord de la grille
const IGN='https://data.geopf.fr/wms-r/wms?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&STYLES=&CRS=EPSG:2154';
const bbox=()=>`&BBOX=${[CEN[0]-S/2,CEN[1]-S/2,CEN[0]+S/2,CEN[1]+S/2].map(v=>v.toFixed(1))}`;
const get=async u=>{const r=await fetch(u,{signal:AbortSignal.timeout(60000)});if(!r.ok)throw Error('réponse '+r.status);return r;};
const say=t=>{$('wait').hidden=!t;$('msg').textContent=t||'';$('retry').hidden=true;};
async function relief(layer){const a=new Float32Array(await(await get(`${IGN}${bbox()}&LAYERS=${layer}&WIDTH=${N}&HEIGHT=${N}&FORMAT=image/x-bil;bits=32`)).arrayBuffer());if(a.length!=N*N)throw Error('relief illisible');return a;}
const image=b=>createImageBitmap(b,{colorSpaceConversion:'none'}),bitmap=async u=>image(await(await get(u)).blob());
// Hors de France : relief mondial (environ 10 à 30 m), pour ne pas laisser de trou.
async function world(H,bad){const Z=14,n=2**Z,tiles={},pos=(la,lo)=>[(lo+180)/360*n,(1-Math.asinh(Math.tan(la*rad))/Math.PI)/2*n];
  const need=new Set(),P=[];for(let k=0;k<H.length;k++)if(bad(H[k])){const[la,lo]=ll(CEN[0]-S/2+(k%N+.5)*S/N,CEN[1]+S/2-((k/N|0)+.5)*S/N),[u,v]=pos(la,lo);P.push(k,u,v);need.add((u|0)+'/'+(v|0));}
  await Promise.all([...need].map(async t=>{const b=await bitmap(`https://s3.amazonaws.com/elevation-tiles-prod/terrarium/${Z}/${t}.png`),c=document.createElement('canvas');c.width=c.height=256;const x=c.getContext('2d',{willReadFrequently:true});x.drawImage(b,0,0);tiles[t]=x.getImageData(0,0,256,256).data;}));
  const px=(i,j)=>{const t=tiles[(i>>8)+'/'+(j>>8)];if(!t)return null;const o=((j&255)*256+(i&255))*4;return t[o]*256+t[o+1]+t[o+2]/256-32768;};
  for(let i=0;i<P.length;i+=3){const u=P[i+1]*256-.5,v=P[i+2]*256-.5,a=Math.floor(u),b=Math.floor(v),f=u-a,g=v-b,o=px(Math.round(u),Math.round(v))??px(a,b)??px(a+1,b+1)??0,q=(m,n)=>px(m,n)??o;
    H[P[i]]=(q(a,b)*(1-f)+q(a+1,b)*f)*(1-g)+(q(a,b+1)*(1-f)+q(a+1,b+1)*f)*g;}}
// Itinéraires à ski (Fondation Petzl, Skitourenguru ; flux IGN) : tronçons
// {id, nom, delicat, p:[[x,z]…]} dans le repère de la vue, coupés au bord de la zone.
async function itineraires(){const h=S/2,j=await(await get(`https://data.geopf.fr/wfs/ows?SERVICE=WFS&VERSION=2.0.0&REQUEST=GetFeature&TYPENAMES=TRACES.RANDO.HIVERNALE:traces_rando_hivernale&SRSNAME=EPSG:2154&OUTPUTFORMAT=application/json&BBOX=${[CEN[0]-h,CEN[1]-h,CEN[0]+h,CEN[1]+h].map(v=>v.toFixed(1))},EPSG:2154`)).json();
  const R=new Map(),m=h-4,dedans=p=>Math.abs(p[0])<=m&&Math.abs(p[1])<=m;
  for(const f of j.features){const a=f.properties,nom=a.nom_de_la_trace||'Itinéraire sans nom';if(!f.geometry)continue;if(!R.has(nom))R.set(nom,{nom,seg:[],vus:new Set(),coupe:false});const t=R.get(nom);if(t.vus.has(a.cleabs))continue;t.vus.add(a.cleabs);
    for(const l of f.geometry.type=='MultiLineString'?f.geometry.coordinates:[f.geometry.coordinates]){let q=[];const fin=()=>{if(q.length>1)t.seg.push({d:!!a.passage_delicat,p:q});q=[];};
      for(const p of dens(l.map(c=>[c[0]-CEN[0],CEN[1]-c[1]]),6)){if(dedans(p))q.push(p);else{t.coupe=true;fin();}}fin();}}
  return[...R.values()].filter(t=>t.seg.length).sort((a,b)=>a.nom.localeCompare(b.nom,'fr'));}
// Chemin principal d'un itinéraire, du point le plus haut au plus bas, à
// travers ses tronçons (variantes comprises dans le dessin, pas dans le profil).
function chemin(t,alt){const N=[],A=[],noeud=p=>{let i=N.findIndex(n=>Math.hypot(n[0]-p[0],n[1]-p[1])<7);if(i<0){i=N.length;N.push(p);A.push([]);}return i;};
  t.seg.forEach((s,k)=>{const a=noeud(s.p[0]),b=noeud(s.p[s.p.length-1]);let L=0;for(let i=1;i<s.p.length;i++)L+=Math.hypot(s.p[i][0]-s.p[i-1][0],s.p[i][1]-s.p[i-1][1]);if(a!=b){A[a].push([b,L,k,0]);A[b].push([a,L,k,1]);}});
  const G=N.map(()=>-1),T=[];N.forEach((_,i)=>{if(G[i]>=0)return;const g=T.length,q=[i];T.push(0);G[i]=g;while(q.length){const u=q.pop();for(const[v,L]of A[u]){T[g]+=L/2;if(G[v]<0){G[v]=g;q.push(v);}}}});
  const g=T.indexOf(Math.max(...T)),I=N.map((_,i)=>i).filter(i=>G[i]==g),h=i=>alt(...N[i]);let B=I.filter(i=>A[i].length==1);if(B.length<2)B=I;
  const haut=B.reduce((a,b)=>h(b)>h(a)?b:a),bas=B.reduce((a,b)=>h(b)<h(a)?b:a);if(haut==bas)return null;
  const D=N.map(()=>1/0),P=[],F=new Set(I);D[haut]=0;while(F.size){let u=-1;for(const i of F)if(u<0||D[i]<D[u])u=i;F.delete(u);if(u==bas)break;for(const[v,L,k,inv]of A[u])if(D[u]+L<D[v]){D[v]=D[u]+L;P[v]=[u,k,inv];}}
  const o=[];for(let v=bas;v!=haut;v=P[v][0]){const[,k,inv]=P[v],p=t.seg[k].p.map(c=>[...c,t.seg[k].d]);if(!inv)p.reverse();o.push(...p);}return o.reverse();}
const dens=(a,e=3)=>{const o=[a[0]];for(let i=1;i<a.length;i++){const[p,q]=[a[i-1],a[i]],n=Math.max(1,Math.ceil(Math.hypot(q[0]-p[0],q[1]-p[1])/e));for(let k=1;k<=n;k++)o.push([p[0]+(q[0]-p[0])*k/n,p[1]+(q[1]-p[1])*k/n,q[2]]);}return o;};
// Faces enregistrées sur le téléphone (les MAX dernières ouvertes), pour ne pas
// les retélécharger et les revoir sans réseau. Toute panne ici est sans effet :
// la face se charge alors par internet.
const MAX=50,PERIME=30*864e5;
const fait=q=>new Promise((o,n)=>{q.onsuccess=()=>o(q.result);q.onerror=()=>n(q.error);});
let base;const bdd=()=>base??=(()=>{const q=indexedDB.open('spot-faces',1);q.onupgradeneeded=()=>{q.result.createObjectStore('fiche',{keyPath:'id'});q.result.createObjectStore('face');};return fait(q);})();
const finie=t=>new Promise((o,n)=>{t.oncomplete=o;t.onabort=t.onerror=()=>n(t.error||Error('enregistrement'));});
const zip=(b,T)=>new Response(new Blob([b]).stream().pipeThrough(new T('deflate'))).arrayBuffer();
// Relief au pas de 2 cm (moins de 0,5° sur les pentes), en écarts entre voisins.
async function plier(H){const q=new Int32Array(H.length),d=new Int32Array(H.length);let g=false;for(let k=0;k<q.length;k++)q[k]=Math.round(H[k]*50);
  for(let k=0;k<q.length;k++){const x=k%N,p=k<N?x?q[k-1]:q[0]:x?q[k-1]+q[k-N]-q[k-N-1]:q[k-N],e=q[k]-p;if(e>32767||e<-32768)g=true;d[k]=e;}
  return{z0:q[0],g,z:await zip((g?d:Int16Array.from(d)).buffer,CompressionStream)};}
async function deplier({z0,g,z}){const d=new(g?Int32Array:Int16Array)(await zip(z,DecompressionStream)),q=new Int32Array(d.length),H=new Float32Array(d.length);if(d.length!=N*N)throw Error('face enregistrée illisible');
  for(let k=0;k<q.length;k++){const x=k%N;q[k]=d[k]+(k<N?x?q[k-1]:z0:x?q[k-1]+q[k-N]-q[k-N-1]:q[k-N]);H[k]=q[k]/50;}return H;}
// Face enregistrée la plus proche du point, si le point y est presque au centre.
async function retrouver(){const l=await fait((await bdd()).transaction('fiche').objectStore('fiche').getAll()),e=f=>Math.hypot(f.x-DEP[0],f.y-DEP[1]),f=l.filter(f=>f.S==S&&e(f)<S/16).sort((a,b)=>e(a)-e(b))[0];if(!f)return null;
  const v=await fait((await bdd()).transaction('face').objectStore('face').get(f.id));return v&&{f,v,H:await deplier(v.relief),oi:v.photo?await image(new Blob([v.photo],{type:'image/jpeg'})):null};}
async function garder(f,v){f.vu=Date.now();f.o=v.relief.z.byteLength+(v.photo?.byteLength||0)+JSON.stringify(v.its||0).length;const t=(await bdd()).transaction(['fiche','face'],'readwrite'),F=t.objectStore('fiche'),D=t.objectStore('face');F.put(f);D.put(v,f.id);
  const l=F.getAll();l.onsuccess=()=>l.result.sort((a,b)=>b.vu-a.vu).slice(MAX).forEach(o=>{F.delete(o.id);D.delete(o.id);});await finie(t);return f.o;}
const urlPhoto=()=>`${IGN}${bbox()}&LAYERS=HR.ORTHOIMAGERY.ORTHOPHOTOS&WIDTH=2048&HEIGHT=2048&FORMAT=image/jpeg`;
async function data(){say('Ouverture de la face…');CEN=DEP;PT=[0,0];let g=null;try{g=await retrouver();}catch(e){console.log('MEMOIRE',e.message);}
  if(!g)return telecharger();
  const{f,v}=g;CEN=[f.x,f.y];PT=[DEP[0]-f.x,f.y-DEP[1]];let{oi}=g,its=v.its;
  // Compléter ce qui manquait la première fois.
  if(!oi)try{say('Chargement de la photo…');const b=await(await get(urlPhoto())).blob();oi=await image(b);v.photo=await b.arrayBuffer();}catch(e){}
  if(!its)try{its=v.its=await itineraires();f.maj=Date.now();}catch(e){}
  // Itinéraires de plus d'un mois : relus sans attendre, pour la prochaine ouverture.
  const vieux=v.its&&Date.now()-f.maj>PERIME?itineraires().then(i=>{v.its=i;f.maj=Date.now();}).catch(()=>{}):null;
  return{...f.d,H:g.H,oi,its,deja:true,garde:(async()=>{await vieux;return garder(f,v);})()};}
async function telecharger(){const bad=v=>!(v>-90&&v<5000),share=a=>{let n=0;for(const v of a)if(bad(v))n++;return n/a.length;};
  say('Chargement du relief…');const its=itineraires().catch(e=>{console.log('ITINERAIRES',e.message);return null;}),photo=get(urlPhoto()).then(r=>r.blob()).then(async b=>({b,oi:await image(b)})).catch(()=>null);let sur=true;
  let H=await relief('IGNF_LIDAR-HD_MNT_ELEVATION.ELEVATIONGRIDCOVERAGE.LAMB93').catch(()=>{sur=false;return new Float32Array(N*N).fill(-9999);}),f=share(H),src=f<1?['LiDAR HD']:[];const lidar=1-f;
  if(f>0){const G=await relief('ELEVATION.ELEVATIONGRIDCOVERAGE.HIGHRES');const g=share(G);
    if(bad(G[(N/2)*N+N/2])&&bad(H[(N/2)*N+N/2])){const e=Error('La face en 3D ne couvre que la France pour l’instant.');e.fin=1;throw e;}
    for(let i=0;i<H.length;i++)if(bad(H[i]))H[i]=G[i];if(g<f)src.push('RGE ALTI');f=share(H);}
  // Point isolé aberrant (trou ou pic de plus de 40 m sur une seule case) : moyenne des voisins.
  for(let y=1;y<N-1;y++)for(let x=1;x<N-1;x++){const k=y*N+x,v=H[k];if(bad(v)||Math.abs(v-H[k-1])<40)continue;const V=[k-N-1,k-N,k-N+1,k-1,k+1,k+N-1,k+N,k+N+1].map(i=>H[i]);if(V.every(h=>!bad(h)&&h-v>40)||V.every(h=>!bad(h)&&v-h>40))H[k]=V.reduce((a,b)=>a+b)/8;}
  let out=f;if(f>0){say('Relief hors de France…');await world(H,bad);}
  say('Chargement de la photo…');const ph=await photo,it=await its;say('Construction de la face…');await new Promise(r=>setTimeout(r,30));
  // Relief précis en panne (sur=false) : on montre la face sans l'enregistrer.
  const fi={id:`${CEN.map(v=>v.toFixed(1))},${S}`,x:CEN[0],y:CEN[1],S,maj:Date.now(),d:{lidar,out,src}};
  return{H,oi:ph?.oi,lidar,out,src,its:it,garde:sur?(async()=>garder(fi,{relief:await plier(H),photo:await ph?.b.arrayBuffer(),its:it}))():null};}
const blur=(a,r)=>{const t=new Float32Array(a.length),o=new Float32Array(a.length),w=2*r+1,cl=v=>v<0?0:v>=N?N-1:v;
  for(let y=0;y<N;y++){let s=0;for(let k=-r;k<=r;k++)s+=a[y*N+cl(k)];for(let x=0;x<N;x++){t[y*N+x]=s/w;s+=a[y*N+cl(x+r+1)]-a[y*N+cl(x-r)];}}
  for(let x=0;x<N;x++){let s=0;for(let k=-r;k<=r;k++)s+=t[cl(k)*N+x];for(let y=0;y<N;y++){o[y*N+x]=s/w;s+=t[cl(y+r+1)*N+x]-t[cl(y-r)*N+x];}}return o;};
// Échantillonnage bilinéaire ; x vers l'est, z vers le sud, origine au centre.
const at=(a,x,z)=>{let i=Math.min(N-1.001,Math.max(0,(x+S/2)/C-.5)),j=Math.min(N-1.001,Math.max(0,(z+S/2)/C-.5));const u=i|0,v=j|0;i-=u;j-=v;const k=v*N+u;
  return (a[k]*(1-i)+a[k+1]*i)*(1-j)+(a[k+N]*(1-i)+a[k+N+1]*i)*j;};
const grad=(a,x,z,d=4)=>[(at(a,x+d,z)-at(a,x-d,z))/(2*d),(at(a,x,z+d)-at(a,x,z-d))/(2*d)];
const COLS=[[30,'#6ccf7a','< 30°'],[35,'#f2e50a','30-35°'],[40,'#f39419','35-40°'],[45,'#e4003a','40-45°'],[55,'#b05fd0','45-55°'],[91,'#3b3f4a','> 55°']];
const colOf=s=>COLS.find(c=>s<c[0])[1];
(async()=>{
const H=new Float32Array(N*N);let Hs=H,Hw=H,LO=0,HI=1;
const tx=new Uint8Array(N*N*4);
// Texture terrain : normale (x,z), pente lissée, creux/bosse.
function terrain(){Hs=C<3?blur(blur(H,1),2):blur(H,1);Hw=blur(H,Math.round(18/C));LO=1e9;HI=-1e9;for(const v of H){if(v<LO)LO=v;if(v>HI)HI=v;}
for(let y=0;y<N;y++)for(let x=0;x<N;x++){const k=y*N+x,l=x?k-1:k,r=x<N-1?k+1:k,u=y?k-N:k,d=y<N-1?k+N:k;
  const gx=(H[r]-H[l])/(2*C),gz=(H[d]-H[u])/(2*C),n=1/Math.hypot(gx,1,gz),sx=(Hs[r]-Hs[l])/(2*C),sz=(Hs[d]-Hs[u])/(2*C);
  tx[k*4]=127.5-gx*n*127.5;tx[k*4+1]=127.5-gz*n*127.5;tx[k*4+2]=Math.atan(Math.hypot(sx,sz))/rad*2.8;tx[k*4+3]=Math.max(0,Math.min(255,128+(Hs[k]-Hw[k])*12));}}
const tt=(data,n,f)=>{const t=new THREE.DataTexture(data,n,n,f);t.magFilter=THREE.LinearFilter;t.minFilter=THREE.LinearMipmapLinearFilter;t.generateMipmaps=true;t.anisotropy=8;t.needsUpdate=true;return t;};
const tTer=tt(tx,N,THREE.RGBAFormat),M=600,sh=new Uint8Array(M*M),tSh=tt(sh,M,THREE.RedFormat);tSh.unpackAlignment=1;
let tOr=null;const photo=oi=>{tOr?.dispose();if(oi)tOr=new THREE.Texture(oi);else tOr=new THREE.DataTexture(new Uint8Array([110,110,112,255]),1,1);tOr.flipY=false;tOr.anisotropy=8;tOr.generateMipmaps=true;tOr.minFilter=THREE.LinearMipmapLinearFilter;tOr.magFilter=THREE.LinearFilter;tOr.needsUpdate=true;U.ph.value=tOr;};
const G=600,geo=new THREE.BufferGeometry(),P=new Float32Array(G*G*3),I=new Uint32Array((G-1)*(G-1)*6);
for(let j=0,k=0,q=0;j<G;j++)for(let i=0;i<G;i++,k++)if(i<G-1&&j<G-1){I[q++]=k;I[q++]=k+G;I[q++]=k+1;I[q++]=k+1;I[q++]=k+G;I[q++]=k+G+1;}
geo.setAttribute('position',new THREE.BufferAttribute(P,3));geo.setIndex(new THREE.BufferAttribute(I,1));
const U={ter:{value:tTer},ph:{value:null},S:{value:S},shd:{value:tSh},sun:{value:new THREE.Vector3(0,1,0)},mode:{value:0},line:{value:-500},iso:{value:0},warm:{value:0}};
const mat=new THREE.ShaderMaterial({uniforms:U,vertexShader:`varying vec3 p;void main(){p=position;gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);}`,
fragmentShader:`uniform sampler2D ter,ph,shd;uniform vec3 sun;uniform float mode,line,iso,warm,S;varying vec3 p;
float h2(vec2 q){return fract(sin(dot(q,vec2(127.1,311.7)))*43758.5453);}
float ns(vec2 q){vec2 i=floor(q),f=fract(q);f=f*f*(3.-2.*f);return mix(mix(h2(i),h2(i+vec2(1,0)),f.x),mix(h2(i+vec2(0,1)),h2(i+vec2(1,1)),f.x),f.y);}
void main(){vec2 uv=p.xz/S+.5;vec4 t=texture2D(ter,uv);vec2 nxz=t.xy*2.-1.;vec3 n=normalize(vec3(nxz.x,sqrt(max(.02,1.-dot(nxz,nxz))),nxz.y));
float sl=t.z*255./2.8,cr=(t.w*255.-128.)/12.;vec3 pc=texture2D(ph,uv).rgb;if(min(pc.r,min(pc.g,pc.b))>.985)pc=vec3(.42);float lum=dot(pc,vec3(.3,.59,.11));vec3 pb=texture2D(ph,uv,2.).rgb;float lb=dot(pb,vec3(.3,.59,.11));
float g=ns(p.xz*.12)*.6+ns(p.xz*.4)*.4;
// La neige tient jusqu'à ~50°, un peu plus dans les creux, un peu moins sur les arêtes.
float lim=51.-clamp(cr*2.2,-9.,9.)+(g-.5)*7.;float snow=(1.-smoothstep(lim-3.,lim+3.,sl))*smoothstep(line-50.,line+50.,p.y+(g-.5)*70.);
float tree=(1.-smoothstep(.2,.36,lb))*smoothstep(0.,.03,pb.g-pb.b)*(1.-smoothstep(42.,50.,sl));
float d=max(dot(n,sun),0.)*texture2D(shd,uv).r;
vec3 sc=mix(vec3(1.,.985,.95),vec3(1.,.82,.62),warm),amb=mix(vec3(.40,.50,.68),vec3(.33,.38,.55),warm)*(.72+.28*n.y)*.98;
vec3 rock=mix(vec3(lum),pc,.35)*vec3(1.02,.99,.95)*.95+.06;
vec3 alb=mix(rock,vec3(.93,.95,.98),snow);alb=mix(alb,mix(vec3(.10,.15,.12),vec3(.55,.6,.63),g*.45),tree*.85*step(mode,1.5));
vec3 c;if(mode>1.5){c=pc*(.75+.45*d);}else{c=alb*(amb+sc*d*.5);}
if(mode>.5&&mode<1.5){vec3 k=sl<30.?vec3(-1.):sl<35.?vec3(.95,.9,.04):sl<40.?vec3(.95,.58,.1):sl<45.?vec3(.89,0.,.23):sl<55.?vec3(.69,.37,.82):vec3(-1.);
 if(k.x>=0.)c=mix(c,k*(.45+.75*(amb.g+d*.6)),.68);}
if(iso>.5){float q=p.y/50.,w=fwidth(q);float l=1.-smoothstep(0.,1.4,abs(fract(q+.5)-.5)/w);c=mix(c,vec3(.12,.25,.45),l*.45);}
float dist=length(cameraPosition-p);c=mix(c,vec3(.66,.78,.92),1.-exp(-dist*.000045));
gl_FragColor=vec4(c,1.);}`});
const scene=new THREE.Scene(),mesh=new THREE.Mesh(geo,mat);scene.add(mesh);
// Socle : bords du bloc
const sg=new THREE.BufferGeometry();
function mesher(){for(let j=0,k=0;j<G;j++)for(let i=0;i<G;i++,k++){const x=-S/2+(i+.5)*S/G,z=-S/2+(j+.5)*S/G;P[k*3]=x;P[k*3+1]=at(H,x,z);P[k*3+2]=z;}geo.attributes.position.needsUpdate=true;geo.computeBoundingSphere();
const sk=[],ix=[],edge=f=>{const b=sk.length/3;for(let i=0;i<G;i++){const k=f(i);sk.push(P[k*3],P[k*3+1],P[k*3+2],P[k*3],LO-80,P[k*3+2]);if(i){const a=b+i*2;ix.push(a-2,a-1,a,a,a-1,a+1);}}};
edge(i=>i);edge(i=>(G-1)*G+i);edge(i=>i*G);edge(i=>i*G+G-1);sg.setAttribute('position',new THREE.Float32BufferAttribute(sk,3));sg.setIndex(ix);sg.computeBoundingSphere();}
scene.add(new THREE.Mesh(sg,new THREE.MeshBasicMaterial({color:0x27384c,side:THREE.DoubleSide})));
// Repère du point choisi.
const pc=document.createElement('canvas');pc.width=pc.height=64;{const k=pc.getContext('2d');k.fillStyle='#fff';k.beginPath();k.arc(32,32,30,0,7);k.fill();k.fillStyle='#1766d6';k.beginPath();k.arc(32,32,21,0,7);k.fill();}
const pin=new THREE.Sprite(new THREE.SpriteMaterial({map:new THREE.CanvasTexture(pc),sizeAttenuation:false}));pin.center.set(.5,0);pin.scale.set(.028,.028,1);scene.add(pin);
const R=new THREE.WebGLRenderer({antialias:true,alpha:true});R.outputColorSpace=THREE.LinearSRGBColorSpace;R.setPixelRatio(Math.min(devicePixelRatio,2));$('v').append(R.domElement);
const cam=new THREE.PerspectiveCamera(45,1,5,12000),ctl=new OrbitControls(cam,R.domElement);ctl.enableDamping=true;ctl.dampingFactor=.12;ctl.maxPolarAngle=1.52;ctl.minDistance=80;ctl.maxDistance=5000;
let dirty=true,last='S';const lm=new LineMaterial({linewidth:6,vertexColors:true}),lb=new LineMaterial({linewidth:10,color:0x0a2540,depthWrite:false});let L=[],path=null,hand=[],tool='trace',fly=0,ITS=null,sel=null,libre=false,garde=null;
const lt=new LineMaterial({linewidth:4,color:0x1f5cff}),ld=new LineMaterial({linewidth:4,color:0x1f5cff,dashed:true,dashSize:14,gapSize:11}),lc=new LineMaterial({linewidth:7,color:0xffffff,depthWrite:false});lc.polygonOffset=true;lc.polygonOffsetFactor=2;lc.polygonOffsetUnits=2;const TR=new THREE.Group();scene.add(TR);
const size=()=>{const w=innerWidth,h=innerHeight;R.setSize(w,h);cam.aspect=w/h;const pt=h>w;cam.fov=pt?58:42;
  // Décale la scène au-dessus (téléphone) ou à droite (ordinateur) du panneau.
  const b=$('pan').getBoundingClientRect();if(pt)cam.setViewOffset(w,h,0,Math.round(b.height*.42),w,h);else cam.setViewOffset(w,h,-Math.round(b.width*.45),0,w,h);
  cam.updateProjectionMatrix();for(const m of[lm,lb,lt,ld,lc])m.resolution.set(w,h);dirty=true;};addEventListener('resize',size);
ctl.addEventListener('change',()=>dirty=true);
// Soleil du jour, à l'heure du téléphone.
const now=new Date(),doy=(now-new Date(now.getFullYear(),0,0))/864e5,DEC=-23.44*Math.cos(2*Math.PI*(doy+10)/365)*rad,LA=START.lat*rad,B0=2*Math.PI*(doy-81)/364,
  NOON=12-now.getTimezoneOffset()/60-START.lon/15-(9.87*Math.sin(2*B0)-7.53*Math.cos(B0)-1.5*Math.sin(B0))/60,HALF=Math.acos(Math.max(-1,Math.min(1,-Math.tan(LA)*Math.tan(DEC))))/rad/15;
function sun(h){const w=(h-NOON)*15*rad;
  const up=Math.max(.01,Math.sin(LA)*Math.sin(DEC)+Math.cos(LA)*Math.cos(DEC)*Math.cos(w)),ev=-Math.cos(DEC)*Math.sin(w),nv=Math.cos(LA)*Math.sin(DEC)-Math.sin(LA)*Math.cos(DEC)*Math.cos(w),
    cg=Math.cos(GAM*rad),sg=Math.sin(GAM*rad),e=ev*cg-nv*sg,no=nv*cg+ev*sg;
  U.sun.value.set(e,up,-no).normalize();U.warm.value=Math.max(0,Math.min(1,1-up/.33));
  const hl=Math.hypot(e,no),dx=e/hl,dz=-no/hl,tan=Math.max(.02,up/hl),st=S/M;
  for(let j=0;j<M;j++)for(let i=0;i<M;i++){let x=-S/2+(i+.5)*st,z=-S/2+(j+.5)*st,y=at(H,x,z),v=1,s=6;
    while(s<2500){const X=x+dx*s,Z=z+dz*s;if(Math.abs(X)>S/2||Math.abs(Z)>S/2)break;const c=y+1.5+s*tan-H[(((Z+S/2)/C)|0)*N+(((X+S/2)/C)|0)];if(y+s*tan>HI)break;
      const m=.5+c/(s*.06+3);if(m<v)v=m;if(v<=0){v=0;break;}s+=s<60?4:s*.07;}
    sh[j*M+i]=v*255;}
  tSh.needsUpdate=true;dirty=true;const hh=Math.floor(h),mm=Math.round((h-hh)*60);$('hv').textContent=hh+' h '+String(mm).padStart(2,'0');}
function pick(ev){const r=R.domElement.getBoundingClientRect(),rc=new THREE.Raycaster();rc.setFromCamera(new THREE.Vector2((ev.clientX-r.left)/r.width*2-1,1-(ev.clientY-r.top)/r.height*2),cam);
  const o=rc.ray.origin,d=rc.ray.direction;let s=0,ps=0;for(;s<16000;){const x=o.x+d.x*s,y=o.y+d.y*s,z=o.z+d.z*s;if(Math.abs(x)<S/2-6&&Math.abs(z)<S/2-6){const c=y-at(H,x,z);if(c<=0){let a=ps,b=s;for(let i=0;i<12;i++){const m=(a+b)/2;(o.y+d.y*m-at(H,o.x+d.x*m,o.z+d.z*m)>0)?a=m:b=m;}return[o.x+d.x*b,o.z+d.z*b];}ps=s;s+=Math.max(1.5,c*.25);}else{ps=s;s+=8;}}return null;}
const card=(gx,gz)=>['N','NE','E','SE','S','SO','O','NO'][Math.round(((Math.atan2(-gx,gz)/rad+GAM+360)%360)/45)%8];
// Tous les itinéraires de la zone, en bleu ; passages délicats en pointillés.
function tracer(){TR.children.slice().forEach(o=>{TR.remove(o);o.geometry.dispose();});const vu=new Set(),A=[],B=[];for(const t of ITS||[])for(const s of t.seg){const k=s.p[0]+'|'+s.p[s.p.length-1]+'|'+s.p.length;if(vu.has(k))continue;vu.add(k);const o=s.d?B:A;for(let i=1;i<s.p.length;i++)for(const q of[s.p[i-1],s.p[i]])o.push(q[0],Math.max(at(H,...q),at(Hs,...q))+4,q[1]);}
  for(const[p,m,o]of[[A,lc,0],[B,lc,0],[A,lt,1],[B,ld,1]])if(p.length){const g=new LineSegmentsGeometry();g.setPositions(p);const l=new LineSegments2(g,m);if(m.dashed)l.computeLineDistances();l.renderOrder=o;l.frustumCulled=false;TR.add(l);}}
function choisir(t,autres=[]){hand=[];sel=t;const c=t&&chemin(t,(x,z)=>at(Hs,x,z));show(c&&dens(c),autres);$('iti').value=t?ITS.indexOf(t):'';}
// Itinéraires passant près du point touché (tolérance d'un doigt).
function autour(p){const tol=Math.max(12,cam.position.distanceTo(new THREE.Vector3(p[0],at(H,...p),p[1]))*Math.tan(cam.fov*rad/2)*2/innerHeight*26),o=[];
  for(const t of ITS||[]){let m=1e9;for(const s of t.seg)for(const q of s.p){const d=Math.hypot(q[0]-p[0],q[1]-p[1]);if(d<m)m=d;}if(m<tol)o.push([m,t]);}const m=Math.min(...o.map(v=>v[0]));return o.filter(v=>v[0]<m+8).map(v=>v[1]);}
const invite=()=>tool=='hand'?'Touche la face, point après point, du haut vers le bas.':!ITS?'Itinéraires à ski non chargés. Tu peux tracer à la main.':ITS.length?'Touche une trace bleue, ou choisis-la dans la liste.':'Aucun itinéraire à ski connu ici. Essaie la zone 4,8 km, ou trace à la main.';
function show(pts,autres=[]){L.forEach(l=>{scene.remove(l);l.geometry.dispose()});L=[];path=null;stop();dirty=true;
  if(!pts||pts.length<2){$('stats').textContent=invite();$('act').hidden=true;$('prof').hidden=true;return;}
  const q=pts.map(p=>{const[g,h]=grad(Hs,p[0],p[1],4);return{dl:p[2],x:p[0],z:p[1],y:at(H,p[0],p[1]),s:Math.atan(Math.hypot(g,h))/rad,g,h};});
  let len=0;q.forEach((p,i)=>{if(i)len+=Math.hypot(p.x-q[i-1].x,p.z-q[i-1].z,at(Hs,p.x,p.z)-at(Hs,q[i-1].x,q[i-1].z));p.d=len;});
  const pos=[],col=[],c=new THREE.Color();q.forEach(p=>{pos.push(p.x,Math.max(p.y,at(Hs,p.x,p.z))+5,p.z);c.set(colOf(p.s));col.push(c.r,c.g,c.b);});
  for(const m of[lb,lm]){const g=new LineGeometry();g.setPositions(pos);if(m==lm)g.setColors(col);const l=new Line2(g,m);l.renderOrder=m==lm?2:1;if(m==lb){m.polygonOffset=true;m.polygonOffsetFactor=2;m.polygonOffsetUnits=2;}scene.add(l);L.push(l);}
  path=q;const a=q[0],b=q[q.length-1],hor=q.reduce((s,p,i)=>i?s+Math.hypot(p.x-q[i-1].x,p.z-q[i-1].z):0,0),dn=a.y-b.y;
  let mx=0,ma=0;for(let i=0;i<q.length;i++){let j=i;while(j<q.length&&q[j].d-q[i].d<50)j++;if(j<q.length){const w=q.slice(i,j+1),m=w.reduce((s,p)=>s+p.s,0)/w.length;if(m>mx){mx=m;ma=w[w.length>>1].y;}}}
  let gx=0,gz=0;q.forEach(p=>{gx+=p.g;gz+=p.h});const rk=q.filter(p=>p.s>55).length*3,mean=Math.atan(Math.abs(dn)/hor)/rad;
  const tr=tool=='trace',dl=tr?q.reduce((s,p,i)=>i&&p.dl?s+p.d-q[i-1].d:s,0):0;
  $('stats').innerHTML=`<div class="g"><div><b>${Math.round(dn)} m</b>dénivelé</div><div><b>${Math.round(mean)}°</b>moyenne</div><div><b style="color:${mx>55?'#fff':colOf(mx)}">${mx?Math.round(mx)+'°':'–'}</b>terrain max</div><div><b>${card(gx,gz)}</b>orientation</div></div><small>${Math.round(a.y)} m → ${Math.round(b.y)} m, ${Math.round(len)} m de long.${mx?`<span class="x"> Passage le plus raide vers ${Math.round(ma/10)*10} m.</span>`:''}${tr&&sel.coupe?' Tracé coupé au bord de la zone.':''}</small>${dl>5?`<div class="w o">Passages délicats signalés : ${Math.round(dl/10)*10||10} m (en pointillés).</div>`:''}${rk>6?`<div class="w">Terrain à plus de 55° sur environ ${rk} m${tr?'.':' : barre rocheuse probable.'}</div>`:''}`;
  $('prof').hidden=false;$('act').hidden=false;size();if(autres.length){const d=document.createElement('div');d.className='au';d.append('Aussi ici : ');for(const t of autres.slice(0,4)){const b=document.createElement('button');b.textContent=t.nom;b.onclick=()=>choisir(t,[sel,...autres.filter(o=>o!=t)]);d.append(b);}$('stats').append(d);}
  const pc=$('prof'),w=pc.width=pc.clientWidth*2,h=pc.height=pc.clientHeight*2,k=pc.getContext('2d'),lo=Math.min(...q.map(p=>p.y)),hi=Math.max(...q.map(p=>p.y));
  for(let i=1;i<q.length;i++){const x=q[i-1].d/len*w,X=q[i].d/len*w,y=h-8-(at(Hs,q[i].x,q[i].z)-lo)/(hi-lo||1)*(h-18);k.fillStyle=colOf(q[i].s);k.fillRect(x,y,X-x+1,h-y);}
}
function stop(){if(fly&&garde){cam.position.copy(garde[0]);ctl.target.copy(garde[1]);garde=null;dirty=true;}fly=0;$('fly').textContent='Survoler la descente';ctl.enabled=true;}
// Se placer face au point, du côté az (relèvement vrai). On monte si une crête cache le point.
const setView=(az,el,ou)=>{const cx=libre?ou?ou[0]:ctl.target.x:PT[0],cz=libre?ou?ou[1]:ctl.target.z:PT[1];const a=(az-GAM)*rad,y=at(H,cx,cz),t=el>80?[cx,y,cz]:[cx,y-S*.03,cz],di=el>80?S*1.5:S*.62;let p;for(;;el+=6){const e=el*rad;p=[cx+di*Math.sin(a)*Math.cos(e),t[1]+di*Math.sin(e),cz-di*Math.cos(a)*Math.cos(e)];let ok=el>70;if(!ok){ok=true;for(let f=.12;f<=1;f+=.02){const x=cx+(p[0]-cx)*f,z=cz+(p[2]-cz)*f;if(Math.abs(x)<S/2&&Math.abs(z)<S/2&&y+(p[1]-y)*f<at(H,x,z)+S*.012){ok=false;break;}}}if(ok)break;}
  ctl.target.set(...t);cam.position.set(...p);ctl.update();dirty=true;};
const V={N:()=>setView(0,18),E:()=>setView(90,18),S:()=>setView(180,18),O:()=>setView(270,18),D:()=>setView(180,86)};
document.querySelectorAll('[data-v]').forEach(b=>b.onclick=()=>{stop();V[last=b.dataset.v]();});
// Au départ, du côté où le versant descend ; pour un sommet, côté nord.
// Itinéraire choisi dans la liste : se placer du côté d'où on le voit le mieux.
function montrer(){if(!path)return;const pts=path.filter((_,i)=>i%Math.ceil(path.length/50)==0),mi=path[path.length>>1],ou=[mi.x,mi.z];let best=-1,ba=0;const v=new THREE.Vector3();
  for(let a=0;a<360;a+=30){setView(a,22,ou);cam.updateMatrixWorld();const c=cam.position;let n=0;for(const p of pts){const y=p.y+5;v.set(p.x,y,p.z).project(cam);if(Math.abs(v.x)>.95||Math.abs(v.y)>.95)continue;let ok=1;for(let f=.03;f<1;f+=.025){const x=p.x+(c.x-p.x)*f,z=p.z+(c.z-p.z)*f;if(Math.abs(x)<S/2&&Math.abs(z)<S/2&&y+(c.y-y)*f<at(H,x,z)){ok=0;break;}}n+=ok;}if(n>best){best=n;ba=a;}}
  setView(ba,22,ou);}
// Centré : on tourne autour du point choisi. Libre : un doigt déplace, deux
// doigts tournent et zooment, sans sortir de la zone dessinée.
function deplacement(l){libre=l;ctl.enablePan=l;ctl.screenSpacePanning=false;ctl.touches=l?{ONE:THREE.TOUCH.PAN,TWO:THREE.TOUCH.DOLLY_ROTATE}:{ONE:THREE.TOUCH.ROTATE,TWO:THREE.TOUCH.DOLLY_ROTATE};
  ctl.mouseButtons=l?{LEFT:THREE.MOUSE.PAN,MIDDLE:THREE.MOUSE.DOLLY,RIGHT:THREE.MOUSE.ROTATE}:{LEFT:THREE.MOUSE.ROTATE,MIDDLE:THREE.MOUSE.DOLLY,RIGHT:THREE.MOUSE.ROTATE};
  $('aide').textContent=l?'Un doigt pour se déplacer, deux doigts pour tourner et zoomer.':'Un doigt pour tourner autour du point, deux doigts pour zoomer.';}
function borner(){const t=ctl.target,m=S/2-40,x=Math.max(-m,Math.min(m,t.x)),z=Math.max(-m,Math.min(m,t.z)),y=t.y+(at(Hw,x,z)-t.y)*.15,d=[x-t.x,Math.abs(y-t.y)<.3?0:y-t.y,z-t.z];if(d.some(v=>v)){t.set(t.x+d[0],t.y+d[1],t.z+d[2]);cam.position.x+=d[0];cam.position.y+=d[1];cam.position.z+=d[2];dirty=true;}}
function first(){const g=[0,0];for(let i=0;i<16;i++){const a=i*Math.PI/8,h=at(Hw,PT[0]+150*Math.cos(a),PT[1]+150*Math.sin(a));g[0]-=h*Math.cos(a);g[1]-=h*Math.sin(a);}
  const m=Math.hypot(...g)/8/150;if(m<.15)return'N';return['N','E','S','O'][Math.round(((Math.atan2(g[0],-g[1])/rad+GAM+360)%360)/90)%4];}
const seg=(a,f)=>document.querySelectorAll(`[data-${a}]`).forEach(b=>b.onclick=()=>{document.querySelectorAll(`[data-${a}]`).forEach(o=>o.classList.toggle('on',o==b));f(b.dataset[a]);dirty=true;});
seg('m',m=>{U.mode.value=+m;$('leg').hidden=m!='1';size();});seg('t',t=>{tool=t;hand=[];sel=null;$('iti').value='';$('iti').hidden=t!='trace'||!ITS?.length;show();size();});seg('d',d=>{stop();deplacement(d=='1');if(!libre)V[last]();});$('iti').onchange=e=>{stop();choisir(ITS[+e.target.value]);montrer();};
$('h').oninput=e=>sun(+e.target.value);$('n').oninput=e=>{U.line.value=+e.target.value;$('nv').textContent=e.target.value+' m';dirty=true;};$('iso').onchange=e=>{U.iso.value=+e.target.checked;dirty=true;};$('clr').onclick=()=>{hand=[];choisir(null);size();};
$('min').onclick=()=>{$('pan').classList.toggle('mini');$('min').textContent=$('pan').classList.contains('mini')?'+':'–';size();};
$('fly').onclick=()=>{if(fly){stop();return;}garde=[cam.position.clone(),ctl.target.clone()];fly=performance.now();ctl.enabled=false;$('fly').textContent='Arrêter';};
let dn=null;R.domElement.addEventListener('pointerdown',e=>dn=e.isPrimary?[e.clientX,e.clientY]:null);
R.domElement.addEventListener('pointerup',e=>{if(!dn||fly||Math.hypot(e.clientX-dn[0],e.clientY-dn[1])>7)return;const p=pick(e);if(!p)return;if(tool=='trace'){const a=autour(p);if(a.length){const t=a.includes(sel)?sel:a[0];choisir(t,a.filter(o=>o!=t));}}else{hand.push(p);show(hand.length>1?dens(hand):null);if(hand.length==1)$('stats').textContent='Départ posé à '+Math.round(at(H,...p))+' m. Touche le point suivant.';}});
$('leg').innerHTML=COLS.slice(1,5).map(c=>`<span><i style="background:${c[1]}"></i>${c[2]}</span>`).join('');
let fp=null;(function loop(t){requestAnimationFrame(loop);if(fly&&path){const q=path,tot=q[q.length-1].d,d=(t-fly)/1000*28;if(d>=tot){stop();}else{const f=D=>{let i=q.findIndex(p=>p.d>=D);return q[i<0?q.length-1:i];};
  const A=f(d),B=f(Math.min(tot,d+70)),Z=f(Math.max(0,d-60));let ux=B.x-Z.x,uz=B.z-Z.z,l=Math.hypot(ux,uz)||1;ux/=l;uz/=l;
  const X=A.x-ux*70,Zz=A.z-uz*70,w=new THREE.Vector3(X,Math.max(A.y+55,at(H,X,Zz)+18),Zz),g=new THREE.Vector3(B.x,B.y,B.z);if(!fp){fp=1;cam.position.copy(w);ctl.target.copy(g);}cam.position.lerp(w,.05);ctl.target.lerp(g,.05);cam.lookAt(ctl.target);dirty=true;}}else{fp=null;ctl.update();if(libre)borner();else{ctl.target.x=PT[0];ctl.target.z=PT[1];}}
  if(dirty){const p=cam.position;if(Math.abs(p.x)<S/2&&Math.abs(p.z)<S/2)p.y=Math.max(p.y,at(H,p.x,p.z)+12);R.render(scene,cam);dirty=false;}})(0);
async function boot(){
  try{const d=await data();H.set(d.H);C=S/N;U.S.value=S;terrain();tTer.needsUpdate=true;photo(d.oi);mesher();pin.position.set(PT[0],at(H,...PT)+4,PT[1]);
    const n=$('n');n.min=Math.floor(LO/50)*50;n.max=Math.ceil(HI/50)*50;n.value=n.min;$('nv').textContent=n.min+' m';U.line.value=-500;
    $('at').textContent='Neige simulée · relief '+[...d.src,...(d.out>0?['Terrain Tiles']:[])].join(' + ')+(d.oi?' et photo':'')+' © IGN'+(d.its?.length?' · itinéraires Fondation Petzl, Skitourenguru':'');
    $('info').textContent=d.lidar>.98?'Relief précis (LiDAR HD).':d.out>.02?'Une partie de la zone est hors de France : relief et pentes y sont approximatifs.':'Pas de LiDAR HD partout ici : relief IGN moins précis en paroi.';
    $('info').className=d.lidar>.98?'x':'';ITS=d.its;tracer();{const i=$('iti');i.replaceChildren(new Option(`Choisir un itinéraire (${ITS?.length||0})`,''),...(ITS||[]).map((t,k)=>new Option(t.nom,k)));i.options[0].disabled=true;i.hidden=tool!='trace'||!ITS?.length;}hand=[];const re=sel&&ITS?.find(t=>t.nom==sel.nom);if(tool=='trace'&&re)choisir(re);else choisir(null);size();ctl.target.set(PT[0],0,PT[1]);V[last=first()]();sun(+$('h').value);say('');
    // Taille gardée affichée : on voit que la face ne sera pas retéléchargée.
    {const m=$('mem');m.textContent=d.deja?'Face ouverte depuis le téléphone, sans la retélécharger.':'';d.garde?.then(o=>{if(!d.deja)m.textContent=`Face enregistrée sur le téléphone (${(o/1e6).toFixed(1).replace('.',',')} Mo).`;document.body.dataset.mem=o;}).catch(e=>{console.log('MEMOIRE',e.message);m.textContent=d.deja?m.textContent:'Face non enregistrée sur le téléphone.';});}
    document.body.dataset.ok=(+document.body.dataset.ok||0)+1;
  }catch(e){say(e.fin?e.message:navigator.onLine===false||e.name=='TypeError'||e.name=='TimeoutError'?'Relief non chargé : vérifie ta connexion internet.':'Relief non chargé ('+e.message+').');$('retry').hidden=!!e.fin;console.log('ECHEC',e.message);}}
$('retry').onclick=boot;seg('s',v=>{S=+v;stop();boot();});deplacement(false);
if(START.name)$('nom').textContent=START.name;
{const h=$('h');h.min=Math.ceil((NOON-HALF+.3)*4)/4;h.max=Math.floor((NOON+HALF-.3)*4)/4;h.value=Math.round((NOON+1.5)*4)/4;$('jour').textContent=now.toLocaleDateString('fr-FR',{day:'numeric',month:'long'});}
if(innerHeight>innerWidth){$('pan').classList.add('mini');$('min').textContent='+';}
window.T={show,choisir,chemin,get ITS(){return ITS},get sel(){return sel},cam,ctl,at,ll,l93,CEN,get H(){return H},get S(){return S},view:()=>last};
boot();
})();
