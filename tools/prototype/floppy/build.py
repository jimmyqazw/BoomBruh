"""Build the floppy-feel play page:
  build.py OUT.html NAME=LABEL,PARTS.glb,SKINNED.glb [NAME=LABEL,PARTS.glb,SKINNED.glb ...] [--bomb=BOMB.glb]
           [--arena=NAME=LABEL,ARENA.glb,RECT[,RECT...] ...] [--prop=ARENA:MODEL.glb:X:Z[:TURN_DEG] ...]
--arena adds an arena model (tools/blender/arena_build.py output, ground at y 0); each RECT is a piece of its
walkable ground (a graybox collision box seen from above): HALF_X:HALF_Z for a box centred on 0, or
X0:X1:Z0:Z1.
--prop stands a model on that arena's ground at (X, 0, Z), turned TURN_DEG about y (decoration, no collision).
A model named flag_* waves its cloth (the part right of the pole, x > 0.03). The page opens on the first arena;
#CHAR/ARENA in the address picks both, and the arena list also offers the plain round test floor.
For each character, PARTS.glb is the six-part model (option B) and SKINNED.glb the one-mesh rig (option A).
The parts are always simulated; in skinned mode they are hidden and the bones copy their poses.
The first character is the default; the page switches characters by reloading with #NAME."""
import base64, json, sys

out, specs = sys.argv[1], [s for s in sys.argv[2:] if not s.startswith('--')]
arenas = {}
for s in sys.argv[2:]:
    if s.startswith('--arena='):
        name, rest = s.split('=', 1)[1].split('=', 1)
        label, path, *rects = rest.split(',')
        def rect(r):
            v = [float(x) for x in r.split(':')]
            return [-v[0], v[0], -v[1], v[1]] if len(v) == 2 else v
        arenas[name] = {'label': label, 'glb': base64.b64encode(open(path, 'rb').read()).decode('ascii'),
                        'rects': [rect(r) for r in rects]}
props = {}   # model path -> base64, shared by every placement
for s in sys.argv[2:]:
    if s.startswith('--prop='):
        arena, path, x, z, *turn = s.split('=', 1)[1].split(':')
        props.setdefault(path, base64.b64encode(open(path, 'rb').read()).decode('ascii'))
        arenas[arena].setdefault('props', []).append({'model': path, 'x': float(x), 'z': float(z),
                                                       'turn': float(turn[0]) if turn else 0.0, 'flag': 'flag_' in path})
bomb_path = next((s.split('=', 1)[1] for s in sys.argv[2:] if s.startswith('--bomb=')), None)
bomb_b64 = base64.b64encode(open(bomb_path, 'rb').read()).decode('ascii') if bomb_path else ''
if not specs:
    sys.exit(__doc__)
chars = {}
for s in specs:
    name, rest = s.split('=', 1)
    label, parts, skin = rest.split(',')
    chars[name] = {'label': label,
                   'parts': base64.b64encode(open(parts, 'rb').read()).decode('ascii'),
                   'skin': base64.b64encode(open(skin, 'rb').read()).decode('ascii')}

html = r'''<!DOCTYPE html>
<html lang="zh-Hant">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>軟趴趴手感試玩</title>
<style>
 :root{color-scheme:dark}
 html,body{margin:0;height:100%;overflow:hidden;font-family:system-ui,-apple-system,"Segoe UI","Noto Sans TC",sans-serif;background:#1b2330;color:#e8edf3}
 #c{position:fixed;inset:0;width:100%;height:100%;display:block;touch-action:none}
 .panel{position:fixed;left:14px;top:14px;width:270px;background:rgba(20,26,36,.86);border:1px solid rgba(255,255,255,.12);border-radius:12px;padding:12px 14px;backdrop-filter:blur(6px);font-size:13px}
 h1{font-size:15px;margin:0}
 .head{display:flex;align-items:center;gap:8px;margin:0 0 4px;cursor:grab;user-select:none;touch-action:none}
 .head:active{cursor:grabbing}
 .grip{color:#9aa8b8;font-size:14px;letter-spacing:-2px}
 .head button{margin-left:auto;padding:2px 8px}
 .panel.collapsed .body{display:none}
 .sub{color:#9aa8b8;font-size:12px;margin:0 0 10px;line-height:1.5}
 .row{display:grid;grid-template-columns:72px 1fr 34px;align-items:center;gap:8px;margin:6px 0}
 select{background:#0f151e;color:#e8edf3;border:1px solid rgba(255,255,255,.2);border-radius:6px;padding:4px 6px;font:inherit}
 .row output{text-align:right;color:#9aa8b8;font-variant-numeric:tabular-nums}
 input[type=range]{width:100%}
 .btns{display:flex;flex-wrap:wrap;gap:6px;margin-top:8px}
 button{font:inherit;font-size:12px;padding:6px 10px;border-radius:8px;border:1px solid rgba(255,255,255,.18);background:rgba(255,255,255,.06);color:inherit;cursor:pointer}
 button:hover{background:rgba(255,255,255,.14)}
 button[aria-pressed=true]{background:#2f6fd6;border-color:#2f6fd6}
 button:focus-visible,input:focus-visible{outline:2px solid #7fb4ff;outline-offset:2px}
 .keys{position:fixed;right:14px;top:14px;background:rgba(20,26,36,.86);border:1px solid rgba(255,255,255,.12);border-radius:12px;padding:10px 14px;font-size:12px;line-height:1.8}
 kbd{display:inline-block;min-width:16px;padding:0 5px;border-radius:4px;background:rgba(255,255,255,.12);border:1px solid rgba(255,255,255,.2);font:inherit;text-align:center}
 .act{position:fixed;right:14px;bottom:14px;display:flex;gap:8px}
 .act button{font-size:15px;padding:12px 16px;border-radius:12px;background:rgba(20,26,36,.86);border-color:rgba(255,255,255,.2)}
 .act button:hover{background:rgba(47,111,214,.9)}
 #err{color:#ff9b8a;display:none}
 hr{border:0;border-top:1px solid rgba(255,255,255,.12);margin:10px 0}
</style>
</head>
<body>
<canvas id="c" aria-label="角色試玩畫面"></canvas>
<div class="panel">
 <div class="head" id="drag" title="拖曳移動面板"><span class="grip" aria-hidden="true">⋮⋮</span><h1>軟趴趴手感試玩</h1><button id="fold" aria-expanded="true" aria-controls="pbody">收合</button></div>
 <div class="body" id="pbody">
 <p class="sub">頭、手、身體用彈簧跟著移動，腳會自己踏步。拖曳標題列可以移動這個面板。</p>
 <div class="btns" role="group" aria-label="預設">
  <button data-p="stiff">硬（現在的樣子）</button><button data-p="orig" aria-pressed="true">原版風</button><button data-p="jelly">超軟</button>
 </div>
 <div class="row" style="margin-top:8px"><label for="charSel">角色</label><select id="charSel" style="grid-column:2/4"></select></div>
 <div class="row" style="margin-top:6px"><label for="arenaSel">場地</label><select id="arenaSel" style="grid-column:2/4"></select></div>
 <div class="btns" role="group" aria-label="模型" style="margin-top:8px">
  <button data-m="skin13" aria-pressed="true">A 骨架版（會晃）</button><button data-m="skin6">A 只用 6 根</button><button data-m="parts">B 分件版</button>
 </div>
 <p class="sub" style="margin:4px 0 0">按 M 也可以切換。骨架版的頭頂、脖子、身體會多一段自己晃；手臂是一整根，從肩關節轉動。</p>
 <hr>
 <div class="row"><label for="kHead">頭</label><input id="kHead" type="range" min="0" max="100"><output for="kHead"></output></div>
 <div class="row"><label for="kHand">手</label><input id="kHand" type="range" min="0" max="100"><output for="kHand"></output></div>
 <div class="row"><label for="kBody">身體</label><input id="kBody" type="range" min="0" max="100"><output for="kBody"></output></div>
 <div class="row"><label for="damp">回彈</label><input id="damp" type="range" min="0" max="100"><output for="damp"></output></div>
 <div class="row"><label for="droop">下垂</label><input id="droop" type="range" min="0" max="100"><output for="droop"></output></div>
 <hr>
 <div class="row"><label for="pSpeed">出拳慢</label><input id="pSpeed" type="range" min="100" max="300" value="180"><output for="pSpeed">1.8×</output></div>
 <div class="row"><label for="pAmp">出拳幅度</label><input id="pAmp" type="range" min="50" max="150" value="100"><output for="pAmp">100%</output></div>
 <div class="row"><label for="zoom">鏡頭遠近</label><input id="zoom" type="range" min="40" max="250" value="100"><output for="zoom">100%</output></div>
 <div class="row"><label for="fuse">引信</label><input id="fuse" type="range" min="20" max="80" value="50"><output for="fuse">5.0 秒</output></div>
 <p class="sub" style="margin:4px 0 0">出拳慢 1.0× 是遊戲現在的時間（0.28 秒）；調慢的話，畫面上的揮拳會比實際命中晚。</p>
 <p class="sub" style="margin:4px 0 0">鏡頭遠近也可以用滑鼠滾輪或 <kbd>-</kbd> <kbd>=</kbd> 調，數字越大越遠。</p>
 <p class="sub" style="margin:4px 0 0">遊戲裡的引信是 3.0 秒；這裡預設 5 秒，方便看炸彈滾動與引信燒短。</p>
 <p class="sub" style="margin:6px 0 0">數字越小越軟。回彈越大，晃得越久才停。</p>
 <p id="err"></p>
 </div>
</div>
<div class="keys" aria-label="操作說明">
 <kbd>W</kbd><kbd>A</kbd><kbd>S</kbd><kbd>D</kbd> / 方向鍵 移動<br>
 按住 <kbd>Shift</kbd> 跑步<br>
 <kbd>J</kbd> 出拳　<kbd>K</kbd> 或 <kbd>Space</kbd> 跳<br>
 <kbd>L</kbd> 丟炸彈（引信秒數在面板調）<br>
 <kbd>B</kbd> 在旁邊引爆炸彈<br>
 滾輪 或 <kbd>-</kbd> <kbd>=</kbd> 鏡頭遠近
</div>
<div class="act">
 <button id="bPunch">出拳</button><button id="bJump">跳</button><button id="bThrow">丟炸彈</button><button id="bBlast">炸飛</button>
</div>
<script src="https://cdn.jsdelivr.net/npm/three@0.147.0/build/three.min.js"></script>
<script src="https://cdn.jsdelivr.net/npm/three@0.147.0/examples/js/loaders/GLTFLoader.js"></script>
<script>
const CHARS=__CHARS__;
const BOMB_GLB=__BOMB__;
const ARENAS=__ARENAS__,PROPS=__PROPS__;
const WAVE={value:0};   // flag cloth time
// address: #CHAR or #CHAR/ARENA ('round' = the plain round test floor)
const [H_CHAR,H_ARENA]=location.hash.slice(1).split('/');
const CHAR=CHARS[H_CHAR]?H_CHAR:Object.keys(CHARS)[0];
const ARENA=H_ARENA==='round'?null:ARENAS[H_ARENA]?H_ARENA:(Object.keys(ARENAS)[0]||null);
const GLB=CHARS[CHAR].parts,GLB_SKIN=CHARS[CHAR].skin;
{const go=(c,a)=>{location.hash=c+'/'+(a||'round');location.reload()};
 const sel=document.getElementById('charSel');
 for(const [k,c] of Object.entries(CHARS)){const o=document.createElement('option');o.value=k;o.textContent=c.label;sel.appendChild(o)}
 sel.value=CHAR;sel.onchange=()=>go(sel.value,ARENA);
 const as=document.getElementById('arenaSel');
 for(const [k,l] of [['round','圓台（測試用）'],...Object.entries(ARENAS).map(([k,a])=>[k,a.label])]){const o=document.createElement('option');o.value=k;o.textContent=l;as.appendChild(o)}
 as.value=ARENA||'round';as.onchange=()=>go(CHAR,as.value)}
const err=m=>{const e=document.getElementById('err');e.textContent=m;e.style.display='block'};
const V=(x=0,y=0,z=0)=>new THREE.Vector3(x,y,z);
const G=20;                     // gravity, as in the project
// From the project's config/feel_config.tres (run_speed is the PO-tuned 6.2); acceleration is approximate.
const WALK=2.3,RUN=6.2;         // m/s
const ACCEL=12,BRAKE=12,TURN=12;
const JUMP_V=Math.sqrt(2*G*.45); // jump_height 0.45 m

// ---- feel settings (0..100 sliders) --------------------------------------------------------
const PRESETS={stiff:{kHead:100,kHand:100,kBody:100,damp:0,droop:0},
 orig:{kHead:55,kHand:38,kBody:62,damp:45,droop:45},
 jelly:{kHead:18,kHand:10,kBody:22,damp:80,droop:85}};
const S={};
const sliders=['kHead','kHand','kBody','damp','droop'];
function k(v){return 8*Math.pow(1.055,v)}          // 0..100 -> stiffness 8..1700
function zeta(){return 1-S.damp/100*.92}           // more "回彈" = less damping
function applyPreset(n){Object.assign(S,PRESETS[n]);sliders.forEach(id=>{const el=document.getElementById(id);el.value=S[id];el.nextElementSibling.value=S[id]});
 document.querySelectorAll('[data-p]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.p===n))}
sliders.forEach(id=>document.getElementById(id).oninput=e=>{S[id]=+e.target.value;e.target.nextElementSibling.value=S[id];
 document.querySelectorAll('[data-p]').forEach(b=>b.setAttribute('aria-pressed','false'))});
document.querySelectorAll('[data-p]').forEach(b=>b.onclick=()=>applyPreset(b.dataset.p));
applyPreset('orig');
// punch speed (1.0x = the game's timing) and size; separate from the softness presets
S.pSpeed=180;S.pAmp=100;S.fuse=50;
// camera distance in % (kept across reloads, e.g. when switching character or arena)
S.zoom=Math.max(40,Math.min(250,+(()=>{try{return localStorage.getItem('floppyZoom')}catch(e){return null}})()||100));
const FMT={pSpeed:v=>(v/100).toFixed(1)+'×',pAmp:v=>v+'%',fuse:v=>(v/10).toFixed(1)+' 秒',zoom:v=>Math.round(v)+'%'};
function setVal(id,v){const el=document.getElementById(id);S[id]=v;el.value=v;el.nextElementSibling.value=FMT[id](v);
 if(id==='zoom')try{localStorage.setItem('floppyZoom',String(Math.round(v)))}catch(e){}}
for(const id in FMT)document.getElementById(id).oninput=e=>setVal(id,+e.target.value);
setVal('zoom',S.zoom);
const zoomBy=f=>setVal('zoom',Math.max(40,Math.min(250,S.zoom*f)));
addEventListener('wheel',e=>{if(e.target.closest&&e.target.closest('.panel'))return;e.preventDefault();zoomBy(Math.exp(e.deltaY*.0012))},{passive:false});
addEventListener('keydown',e=>{if(e.target.tagName==='INPUT')return;
 if(e.code==='Minus'||e.code==='NumpadSubtract')zoomBy(1/1.12);if(e.code==='Equal'||e.code==='NumpadAdd')zoomBy(1.12)});
// Panel: drag by its title bar (kept inside the window), fold with the button.
(()=>{const panel=document.querySelector('.panel'),bar=document.getElementById('drag'),fold=document.getElementById('fold');
 let d=null;
 const clamp=()=>{const r=panel.getBoundingClientRect();
  panel.style.left=Math.max(0,Math.min(innerWidth-r.width,r.left))+'px';panel.style.top=Math.max(0,Math.min(innerHeight-40,r.top))+'px'};
 bar.addEventListener('pointerdown',e=>{if(e.target===fold)return;const r=panel.getBoundingClientRect();
  d={dx:e.clientX-r.left,dy:e.clientY-r.top};bar.setPointerCapture(e.pointerId)});
 bar.addEventListener('pointermove',e=>{if(!d)return;panel.style.left=(e.clientX-d.dx)+'px';panel.style.top=(e.clientY-d.dy)+'px';clamp()});
 bar.addEventListener('pointerup',()=>d=null);
 addEventListener('resize',clamp);
 fold.onclick=()=>{const c=panel.classList.toggle('collapsed');fold.textContent=c?'展開':'收合';fold.setAttribute('aria-expanded',!c);
  // when it opens near the bottom, lift it so the whole panel stays on screen
  const r=panel.getBoundingClientRect();if(r.bottom>innerHeight)panel.style.top=Math.max(0,innerHeight-r.height-8)+'px'};
})();

try{
// ---- scene --------------------------------------------------------------------------------
const canvas=document.getElementById('c');
const renderer=new THREE.WebGLRenderer({canvas,antialias:true});
renderer.setPixelRatio(Math.min(devicePixelRatio,2));renderer.outputEncoding=THREE.sRGBEncoding;
renderer.toneMapping=THREE.ACESFilmicToneMapping;renderer.shadowMap.enabled=true;renderer.shadowMap.type=THREE.PCFSoftShadowMap;
const scene=new THREE.Scene();scene.background=new THREE.Color('#1b2330');scene.fog=new THREE.Fog('#1b2330',16,30);
const cam=new THREE.PerspectiveCamera(40,1,.05,80);
scene.add(new THREE.HemisphereLight(0xdfe8ff,0x3a3328,.8));
const sun=new THREE.DirectionalLight(0xffffff,1.5);sun.position.set(4,9,3);sun.castShadow=true;
sun.shadow.mapSize.set(2048,2048);Object.assign(sun.shadow.camera,{left:-9,right:9,top:9,bottom:-9,far:30});scene.add(sun);scene.add(sun.target);
const R_ARENA=7.5;
const floor=new THREE.Mesh(new THREE.CylinderGeometry(R_ARENA,R_ARENA,.4,64),new THREE.MeshStandardMaterial({color:'#dfe6ee',roughness:.85}));
floor.position.y=-.2;floor.receiveShadow=true;scene.add(floor);
const grid=new THREE.PolarGridHelper(R_ARENA,16,8,64,0xa9b4c2,0xc3ccd6);grid.position.y=.002;grid.material.transparent=true;grid.material.opacity=.4;scene.add(grid);
// ground shape: the round test floor, or the arena's walkable rectangles (its graybox collision boxes)
const AR=ARENA?ARENAS[ARENA]:null;
// a side shared with another rectangle (the bridge meeting a platform) keeps no margin, so you can walk across
const OPEN=AR?AR.rects.map(r=>{const ov=(a0,a1,b0,b1)=>Math.min(a1,b1)-Math.max(a0,b0)>.01;
 return [AR.rects.some(q=>q!==r&&Math.abs(q[1]-r[0])<.01&&ov(q[2],q[3],r[2],r[3])),AR.rects.some(q=>q!==r&&Math.abs(q[0]-r[1])<.01&&ov(q[2],q[3],r[2],r[3])),
         AR.rects.some(q=>q!==r&&Math.abs(q[3]-r[2])<.01&&ov(q[0],q[1],r[0],r[1])),AR.rects.some(q=>q!==r&&Math.abs(q[2]-r[3])<.01&&ov(q[0],q[1],r[0],r[1]))]}):[];
const rectIn=(r,m)=>{const o=OPEN[AR.rects.indexOf(r)];return [r[0]+(o[0]?-m:m),r[1]-(o[1]?-m:m),r[2]+(o[2]?-m:m),r[3]-(o[3]?-m:m)]};
const inRect=(r,x,z,m)=>{const q=rectIn(r,m);return x>q[0]&&x<q[1]&&z>q[2]&&z<q[3]};
function onGround(x,z,m=0){return AR?AR.rects.some(r=>inRect(r,x,z,m)):Math.hypot(x,z)<R_ARENA-m}
function clampGround(v,m){   // keep v (x, z) on the ground, m inside the edge; returns true if it was moved
 if(AR){m=Math.min(m,.15);   // small margin: the bridge is only 1.5 m wide
  if(AR.rects.some(r=>inRect(r,v.x,v.z,m-1e-6)))return false;
  let best=null,bd=1e9;   // the nearest point of any rectangle (shrunk by m)
  for(const r0 of AR.rects){const r=rectIn(r0,m),x=Math.max(r[0],Math.min(r[1],v.x)),z=Math.max(r[2],Math.min(r[3],v.z)),d=(x-v.x)**2+(z-v.z)**2;if(d<bd){bd=d;best=[x,z]}}
  v.x=best[0];v.z=best[1];return true}
 const r=Math.hypot(v.x,v.z);if(r>R_ARENA-m){v.x*=(R_ARENA-m)/r;v.z*=(R_ARENA-m)/r;return true}return false}
if(AR){floor.visible=grid.visible=false;scene.fog.near=24;scene.fog.far=60;
 new THREE.GLTFLoader().parse(Uint8Array.from(atob(AR.glb),c=>c.charCodeAt(0)).buffer,'',g=>{
  g.scene.traverse(m=>{if(m.isMesh){m.receiveShadow=true;m.castShadow=true}});scene.add(g.scene)},e=>err('場地模型載入失敗：'+e));
 for(const pr of AR.props||[])new THREE.GLTFLoader().parse(Uint8Array.from(atob(PROPS[pr.model]),c=>c.charCodeAt(0)).buffer,'',g=>{
  g.scene.position.set(pr.x,0,pr.z);g.scene.rotation.y=pr.turn*Math.PI/180;
  g.scene.traverse(m=>{if(!m.isMesh)return;m.castShadow=true;
   if(pr.flag)m.material.onBeforeCompile=sh=>{   // cloth waves: more the further it is from the pole
    sh.uniforms.uTime=WAVE;sh.vertexShader='uniform float uTime;\n'+sh.vertexShader.replace('#include <begin_vertex>',
     '#include <begin_vertex>\nfloat k=clamp((position.x-.03)/.24,0.,1.);transformed.z+=k*.06*sin(uTime*5.-position.x*14.+position.y*3.);transformed.x-=k*k*.02;')}});
  scene.add(g.scene)},e=>err('道具模型載入失敗：'+e))}
const boom=new THREE.Mesh(new THREE.SphereGeometry(1,24,16),new THREE.MeshBasicMaterial({color:0xffa040,transparent:true,opacity:0}));scene.add(boom);
// ---- bombs: model bomb_basic.glb (diameter 0.60 m, origin at the ball's centre)
// The fuse is every vertex above the cap (y > FUSE_Y). It burns from the tip: a fragment is cut when its
// distance from the fuse base is over the length still left, and the spark sits at that distance.
let bombTpl=new THREE.Mesh(new THREE.SphereGeometry(.3,20,14),new THREE.MeshStandardMaterial({color:'#222',roughness:.4}));
const FUSE_Y=.395;
let fuseBase=V(0,.4,0),fuseLen=0,fuseVerts=[];   // fuseVerts: [point, distance from the base], by distance
const bomb=new THREE.Group();bomb.add(bombTpl.clone());bomb.visible=false;scene.add(bomb);   // the B key's bomb
if(BOMB_GLB)new THREE.GLTFLoader().parse(Uint8Array.from(atob(BOMB_GLB),c=>c.charCodeAt(0)).buffer,'',g=>{
 bombTpl=g.scene;const pts=[];
 bombTpl.traverse(m=>{if(!m.isMesh)return;m.castShadow=true;const a=m.geometry.attributes.position;
  for(let i=0;i<a.count;i++)if(a.getY(i)>FUSE_Y)pts.push(V(a.getX(i),a.getY(i),a.getZ(i)))});
 const low=pts.filter(q=>q.y<FUSE_Y+.012);
 if(low.length){fuseBase=low.reduce((s,q)=>s.add(q),V()).multiplyScalar(1/low.length);fuseBase.y=FUSE_Y}
 fuseVerts=pts.map(q=>[q,q.distanceTo(fuseBase)]).sort((x,y)=>x[1]-y[1]);fuseLen=fuseVerts.length?fuseVerts[fuseVerts.length-1][1]:0;
 bomb.remove(bomb.children[0]);bomb.add(bombTpl.clone());
},e=>err('炸彈模型載入失敗：'+e));
// each bomb gets its own material with a uBurn cut (the fuse length left, from its base)
function makeBomb(){const o=new THREE.Group(),burn={value:1e3};o.add(bombTpl.clone());
 o.traverse(m=>{if(!m.isMesh)return;m.castShadow=true;m.material=m.material.clone();m.material.side=THREE.DoubleSide;
  m.material.onBeforeCompile=sh=>{sh.uniforms.uBurn=burn;sh.uniforms.uBase={value:fuseBase};sh.uniforms.uFuseY={value:FUSE_Y};
   sh.vertexShader='varying vec3 vModel;\n'+sh.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\nvModel=position;');
   sh.fragmentShader='varying vec3 vModel;uniform float uBurn;uniform vec3 uBase;uniform float uFuseY;\n'+
    sh.fragmentShader.replace('void main() {','void main() {\nif(vModel.y>uFuseY&&distance(vModel,uBase)>uBurn)discard;')};
  m.material.customProgramCacheKey=()=>'bombburn'});
 return {o,burn}}
// point on the fuse at distance d from its base (average of the vertices near that distance)
function fusePoint(d){if(!fuseVerts.length)return V(0,.45,0);const s=V();let n=0;
 for(const [q,e] of fuseVerts)if(Math.abs(e-d)<.018){s.add(q);n++}
 if(!n){let best=fuseVerts[0];for(const v of fuseVerts)if(Math.abs(v[1]-d)<Math.abs(best[1]-d))best=v;return best[0].clone()}
 return s.multiplyScalar(1/n)}
const sparkMat=new THREE.MeshBasicMaterial({color:0xfff0a0,toneMapped:false}),emberMat=new THREE.MeshBasicMaterial({color:0xff8a20,toneMapped:false});
const glowMat=new THREE.MeshBasicMaterial({color:0xff7a10,toneMapped:false,transparent:true,opacity:.35,blending:THREE.AdditiveBlending,depthWrite:false});
const emberGeo=new THREE.SphereGeometry(.014,5,4);
const BOMB_R=.3,BLAST_R=2.0,MAX_BOMBS=3;   // collision radius 0.3, blast area 2.0 as in bomb_basic.tscn
const fuseTime=()=>S.fuse/10;               // the game's fuse is 3.0 s (weapon_resource.tres)
const bombs=[];

// ---- input --------------------------------------------------------------------------------
const keys=new Set();
addEventListener('keydown',e=>{if(e.target.tagName==='INPUT')return;keys.add(e.code);
 if(e.code==='KeyJ')punch();if(e.code==='KeyK'||e.code==='Space'){jump();e.preventDefault()}if(e.code==='KeyB')blast();if(e.code==='KeyL')throwBomb()});
addEventListener('keyup',e=>keys.delete(e.code));
document.getElementById('bPunch').onclick=()=>punch();
document.getElementById('bJump').onclick=()=>jump();
document.getElementById('bBlast').onclick=()=>blast();
document.getElementById('bThrow').onclick=()=>throwBomb();
// touch / mouse drag on the canvas = joystick
let drag=null;
canvas.addEventListener('pointerdown',e=>{drag={x:e.clientX,y:e.clientY,dx:0,dy:0};canvas.setPointerCapture(e.pointerId)});
canvas.addEventListener('pointermove',e=>{if(drag){drag.dx=e.clientX-drag.x;drag.dy=e.clientY-drag.y}});
canvas.addEventListener('pointerup',()=>drag=null);

// ---- character state ----------------------------------------------------------------------
const P={};               // part nodes
const C={pos:V(0,0,0),vel:V(),yaw:Math.PI,air:false,vy:0,phase:0,punchT:0,punchSide:1,
 rag:false,ragT:0,rise:0,punchAge:-1,punchCD:0,twist:0,roll:0,kicked:false,gph:0,gTw:0,gRoll:0,gBob:0,gArm:0,arm:{L:{bend:.35,pole:V(-.5,-.2,1)},R:{bend:.35,pole:V(.5,-.2,1)}},center:V(),cvel:V(),q:new THREE.Quaternion(),w:V(),grounded:false,landedT:0};
const masses={};          // spring point masses: {x,v,L,rest(local tip dir),anchorLocal}
const feet={};            // stepping feet
const qYaw=y=>new THREE.Quaternion().setFromAxisAngle(V(0,1,0),y);
const fwd=y=>V(-Math.sin(y),0,-Math.cos(y));

function farthest(node){let best=V(),bd=-1;node.traverse(o=>{if(!o.isMesh)return;const p=o.geometry.attributes.position,v=V();
 for(let i=0;i<p.count;i++){v.fromBufferAttribute(p,i);if(o!==node)v.applyMatrix4(o.matrix);const d=v.lengthSq();if(d>bd){bd=d;best.copy(v)}}});return best}

new THREE.GLTFLoader().parse(Uint8Array.from(atob(GLB),c=>c.charCodeAt(0)).buffer,'',g=>{
 for(const n of['Head','Torso','Hand_L','Hand_R','Foot_L','Foot_R']){
  const o=g.scene.getObjectByName(n);if(!o)throw new Error('missing part '+n);
  o.traverse(m=>{if(m.isMesh){m.castShadow=true}});
  P[n]={node:o,pivot:o.position.clone()};
 }
 for(const n in P){scene.add(P[n].node)}
 // Spring masses. Torso: inverted pendulum from the feet. Head: up from the neck. Hands: shoulder to tip.
 masses.Torso={L:.62,rest:V(0,1,0),anchorLocal:V(0,0,0)};
 // lim: the most a part may turn away from its rest pose (radians), so its root stays inside the body
 masses.Head={L:.3,rest:V(0,1,0),anchorLocal:P.Head.pivot.clone(),lim:.38};
 for(const s of['L','R']){
  const tip=farthest(P['Hand_'+s].node);
  masses['Hand_'+s]={L:tip.length(),rest:tip.clone().normalize(),anchorLocal:P['Hand_'+s].pivot.clone(),side:s==='L'?-1:1,lim:1.0};
  const ft=farthest(P['Foot_'+s].node);
  masses['Foot_'+s]={L:ft.length(),rest:ft.clone().normalize(),anchorLocal:P['Foot_'+s].pivot.clone(),lim:.55};
  feet[s]={home:P['Foot_'+s].pivot.clone(),plant:P['Foot_'+s].pivot.clone(),from:V(),t:1,yaw:0};
 }
 for(const n in masses){const m=masses[n];m.x=V();m.v=V()}
 resetMasses();
 new THREE.GLTFLoader().parse(Uint8Array.from(atob(GLB_SKIN),c=>c.charCodeAt(0)).buffer,'',gs=>{
  const root=gs.scene;scene.add(root);root.updateMatrixWorld(true);
  root.traverse(o=>{if(o.isSkinnedMesh){o.castShadow=true;o.frustumCulled=false}
   if(o.isBone){const wp=o.getWorldPosition(V());SK.order.push(o.name);
    SK.bones[o.name]={b:o,restQ:o.getWorldQuaternion(new THREE.Quaternion()),restHead:wp,
     restLocal:o.matrix.clone(),restLocalPos:o.position.clone()}}});
  for(const n of MAIN)if(!SK.bones[n])throw new Error('骨架版缺少骨頭 '+n);
  for(const n of SK.order){if(MAIN.includes(n))continue;const B=SK.bones[n];
   const ch=B.b.children.find(c=>c.isBone);B.L=ch?SK.bones[ch.name]?.restHead.distanceTo(B.restHead)||ch.getWorldPosition(V()).distanceTo(B.restHead):.12;
   B.spring={x:V(),v:V(),init:false}}
  // Elbow: each arm is shoulder -> upper arm (Hand_X_Mid) -> forearm (Hand_X_Tip). The forearm's
  // length runs to the end of the arm, measured on the six-part model.
  SK.arm={};SK.ikT={};
  for(const s of['L','R']){const M=SK.bones['Hand_'+s+'_Mid'],Tp=SK.bones['Hand_'+s+'_Tip'];if(!M||!Tp)continue;
   const m=masses['Hand_'+s],end=P['Hand_'+s].pivot.clone().addScaledVector(m.rest,m.L);
   const L2=Math.min(.6,Math.max(.08,end.distanceTo(Tp.restHead)));Tp.L=L2;
   const tq=new THREE.Quaternion();Tp.restLocal.decompose(V(),tq,V());SK.arm[s]={L1:M.L,L2,tipQ:tq}}
  SK.root=root;SK.parentInv=SK.bones.Torso.b.parent.matrixWorld.clone().invert();
  setMode('skin13');start();
 },e=>{err('骨架版載入失敗：'+(e&&e.message||e));setMode('parts');start()});
},e=>err('模型載入失敗：'+(e&&e.message||e)));

// world transform of the torso pivot (ground point under the body in standing mode)
const torsoPos=V(),torsoQ=new THREE.Quaternion();
function anchorWorld(m){const l=m.anchorLocal.clone();if(m.extra)l.add(m.extra);return l.applyQuaternion(torsoQ).add(torsoPos)}
function resetMasses(){
 torsoPos.copy(C.pos);torsoQ.copy(qYaw(C.yaw));
 for(const n in masses){const m=masses[n];const a=n==='Torso'?torsoPos.clone():anchorWorld(m);
  m.x.copy(m.rest).applyQuaternion(torsoQ).multiplyScalar(m.L).add(a);m.v.set(0,0,0)}
 for(const s in feet){const f=feet[s];f.plant.copy(f.home).applyQuaternion(qYaw(C.yaw)).add(C.pos);f.t=1;f.yaw=C.yaw}
}

function stepMass(m,anchor,target,kk,dt,droop){
 const z=zeta(),c=2*z*Math.sqrt(kk);
 const a=target.clone().sub(m.x).multiplyScalar(kk).addScaledVector(m.v,-c);a.y-=G*droop;
 m.v.addScaledVector(a,dt);m.x.addScaledVector(m.v,dt);
 const d=m.x.clone().sub(anchor),len=d.length();
 if(len>1e-6){d.divideScalar(len);m.x.copy(anchor).addScaledVector(d,m.L);m.v.addScaledVector(d,-m.v.dot(d))}
 if(m.lim){ // joint limit: keep the direction within lim of the rest direction, like a soft socket
  const restW=m.rest.clone().applyQuaternion(torsoQ),dir=m.x.clone().sub(anchor).normalize(),ang=restW.angleTo(dir);
  if(ang>m.lim){const ax=restW.clone().cross(dir);
   if(ax.lengthSq()<1e-10)ax.set(1,0,0).applyQuaternion(torsoQ);ax.normalize();
   dir.copy(restW).applyAxisAngle(ax,m.lim);m.x.copy(anchor).addScaledVector(dir,m.L);
   const out=m.v.dot(ax.clone().cross(restW).normalize());if(out>0)m.v.multiplyScalar(.4)}}
 if(m.x.y<.03){m.x.y=.03;if(m.v.y<0)m.v.y=0;m.v.x*=.9;m.v.z*=.9}
}
// orient a part so its rest tip direction (rotated by the torso) points at its spring mass
function orient(name,anchor,m,baseQ){
 const restW=m.rest.clone().applyQuaternion(baseQ),cur=m.x.clone().sub(anchor).normalize();
 const q=new THREE.Quaternion().setFromUnitVectors(restW,cur).multiply(baseQ);
 P[name].node.position.copy(anchor);P[name].node.quaternion.copy(q);
}

// ---- actions ------------------------------------------------------------------------------
// Punch timings are the project's (config/feel_config.tres): wind-up 0.08 s, hit window 0.05 s,
// whole action 0.28 s, cooldown 0.4 s. The punch does not move the character.
// The page can play the punch slower than the game (S.pSpeed) and bigger (S.pAmp) to try the look.
const pScale=()=>S.pSpeed/100,P_WIND_=()=>.08*pScale(),P_HIT_=()=>.05*pScale(),P_DUR_=()=>.28*pScale();
function punch(){if(C.rag||C.punchCD>0)return;C.punchAge=0;C.punchCD=Math.max(.4,P_DUR_()+.05);C.punchSide*=-1;C.kicked=false}
// Punch shape over time: twist (body turn, + = punching shoulder forward) and reach
// (-1 wing pulled back, +1 wing thrown forward). Wind-up turns the body away, the strike turns it
// through and throws the wing, the rest eases back while running continues.
const ease=x=>{x=Math.min(1,Math.max(0,x));return x*x*(3-2*x)};
// env: how much the punch pose overrides the normal pose (0 -> 1 -> 0)
// reach: how far the shoulder and body push forward (m), so the punch extends instead of only swinging
function punchShape(t){
 if(t<0)return{tw:0,r:0,env:0,lean:0,reach:0};
 const A=S.pAmp/100,W=P_WIND_(),strikeEnd=W+P_HIT_(),D=P_DUR_();
 if(t<W){const e=ease(t/W);return{tw:-1.0*A*e,r:-e,env:e,lean:-.06*A*e,reach:-.03*A*e}}
 if(t<strikeEnd){const e=ease((t-W)/(strikeEnd-W));return{tw:-1.0*A+1.9*A*e,r:-1+2*e,env:1,lean:-.06*A+.3*A*e,reach:-.03*A+.17*A*e}}
 const e=ease((t-strikeEnd)/(D-strikeEnd)),h=Math.min(1,e*1.6); // hold the extended pose a moment
 return{tw:.9*A*(1-e),r:1-e*.4,env:1-e,lean:.24*A*(1-e),reach:.14*A*(1-h*h)};
}
function jump(){if(C.rag||C.air)return;C.air=true;C.vy=JUMP_V;for(const n in masses)masses[n].v.y-=1.5}
function blast(){
 const side=Math.random()<.5?-1:1,dir=fwd(C.yaw+side*1.1+Math.PI*.5*(Math.random()-.5));
 const at=C.rag?C.center.clone():C.pos.clone().addScaledVector(dir,-1.1);at.y=.3;
 bomb.position.copy(at);bomb.rotation.set(0,Math.random()*6.28,0);bomb.visible=true;
 setTimeout(()=>{bomb.visible=false;knock(at,1)},160);
}
// explosion at `at`; k = 1 is the full knock (the B key), thrown bombs scale it by distance
function knock(at,k){
 boom.position.copy(at);boomT=.35;shake=Math.max(shake,.35*Math.min(1,k+.4));
 if(k<=0)return;
 if(!C.rag){C.rag=true;C.center.copy(C.pos).add(V(0,.5,0));C.q.copy(qYaw(C.yaw));C.cvel.set(0,0,0)}
 const away=C.center.clone().sub(at);away.y=0;if(away.lengthSq()<1e-4)away.set(0,0,1);away.normalize();
 C.cvel.addScaledVector(away,5.5*k);C.cvel.y=Math.max(C.cvel.y,0)+8.5*k;
 C.w.set((Math.random()-.5)*14*k,(Math.random()-.5)*8*k,(Math.random()-.5)*14*k);
 C.grounded=false;C.ragT=Math.max(C.ragT,.5+.54*k);C.rise=0;
 for(const n in masses)masses[n].v.addScaledVector(away,3*k).y+=2*k;
}
function throwBomb(){
 if(C.rag||bombs.length>=MAX_BOMBS)return;
 const f=fwd(C.yaw),{o,burn}=makeBomb(),spark=new THREE.Mesh(new THREE.SphereGeometry(.018,8,6),sparkMat);
 spark.add(new THREE.Mesh(new THREE.SphereGeometry(.05,10,8),glowMat));o.add(spark);scene.add(o);
 const embers=[];for(let i=0;i<7;i++){const e=new THREE.Mesh(emberGeo,emberMat);o.add(e);embers.push({m:e,age:i/7,d:V()})}
 const b={o,spark,burn,embers,p:C.pos.clone().addScaledVector(f,.45).add(V(0,1.0,0)),
  v:f.clone().multiplyScalar(4.2).add(V(C.vel.x*.5,4.2,C.vel.z*.5)),q:qYaw(C.yaw+Math.PI/2),
  fuse:fuseTime(),fuse0:fuseTime(),ground:false,bounces:0};
 bombs.push(b);place(b);
 if(C.punchCD<=0)punch();   // throwing reuses the punch swing for now
}
function place(b){b.o.position.copy(b.p);b.o.quaternion.copy(b.q)}
function explode(b){
 b.fuse=-1;scene.remove(b.o);bombs.splice(bombs.indexOf(b),1);
 const c=C.rag?C.center:C.pos.clone().add(V(0,.5,0)),d=c.distanceTo(b.p);
 knock(b.p.clone(),d<BLAST_R?Math.min(1,1.25*(1-d/BLAST_R)):0);
 for(const o of bombs.slice()){const e=o.p.distanceTo(b.p);if(e<BLAST_R){   // push and chain the others
  o.v.addScaledVector(o.p.clone().sub(b.p).normalize(),6*(1-e/BLAST_R)).y+=3;o.fuse=Math.min(o.fuse,.12)}}
}
function stepBombs(dt){
 for(const b of bombs.slice()){
  b.fuse-=dt;if(b.fuse<=0){explode(b);continue}
  b.v.y-=G*dt;b.p.addScaledVector(b.v,dt);
  const onFloor=onGround(b.p.x,b.p.z);
  if(onFloor&&b.p.y<BOMB_R&&b.p.y>-.2){b.p.y=BOMB_R;
   // a heavy ball: each landing gives a small hop (about 40 % of the speed), a few times
   if(b.v.y<-.9){b.v.y*=-.42;b.v.x*=.8;b.v.z*=.8;b.bounces++}else{b.v.y=0;b.ground=true}
   const k=Math.exp(-dt*(b.ground?1.3:0));b.v.x*=k;b.v.z*=k}
  else b.ground=false;
  if(b.p.y<-6){scene.remove(b.o);bombs.splice(bombs.indexOf(b),1);continue}   // rolled off the edge
  // bounce off the standing character (a 0.3 m capsule, as in the project)
  if(!C.rag){const dx=b.p.x-C.pos.x,dz=b.p.z-C.pos.z,dd=Math.hypot(dx,dz),rr=BOMB_R+.3;
   if(dd<rr&&dd>1e-4&&b.p.y<1.3){const nx=dx/dd,nz=dz/dd,vn=b.v.x*nx+b.v.z*nz;
    b.p.x=C.pos.x+nx*rr;b.p.z=C.pos.z+nz*rr;if(vn<0){b.v.x-=1.4*vn*nx;b.v.z-=1.4*vn*nz}}}
  // roll: spin about the axis across the motion
  const hv=Math.hypot(b.v.x,b.v.z);
  if(hv>1e-3&&b.p.y<BOMB_R+.02)b.q.premultiply(new THREE.Quaternion().setFromAxisAngle(V(b.v.z/hv,0,-b.v.x/hv),hv*dt/BOMB_R));
 }
}
let lastDraw=0;
function drawBombs(now){
 const dt=Math.min(.05,Math.max(0,now-lastDraw));lastDraw=now;
 for(const b of bombs){place(b);
  // the fuse burns from its tip down to the cap over the fuse time
  const left=fuseLen*Math.max(0,b.fuse/b.fuse0);b.burn.value=left;
  const at=fusePoint(left);b.spark.position.copy(at);
  const late=b.fuse<1,fl=.8+.5*Math.abs(Math.sin(now*(late?26:13)+b.fuse*7));
  b.spark.scale.setScalar(fl*(late?1.6:1));
  // embers spray from the burning point (in the bomb's own space, so they follow it)
  for(const e of b.embers){e.age+=dt*(late?3:2);
   if(e.age>=1){e.age-=1;e.d.set(Math.random()-.5,.6+Math.random()*.6,Math.random()-.5).normalize().multiplyScalar(.12+Math.random()*.1)}
   e.m.position.copy(at).addScaledVector(e.d,e.age);e.m.scale.setScalar(1-e.age)}
  b.o.traverse(m=>{if(m.isMesh&&m.material.emissive)
   m.material.emissive.setRGB(late&&Math.sin(now*28)>0?.6:0,0,0)})}
}
let boomT=0,shake=0;

// ---- simulation ---------------------------------------------------------------------------
function inputDir(){
 let x=0,z=0;
 if(keys.has('KeyW')||keys.has('ArrowUp'))z-=1;if(keys.has('KeyS')||keys.has('ArrowDown'))z+=1;
 if(keys.has('KeyA')||keys.has('ArrowLeft'))x-=1;if(keys.has('KeyD')||keys.has('ArrowRight'))x+=1;
 if(drag&&Math.hypot(drag.dx,drag.dy)>12){x=drag.dx;z=drag.dy}
 const v=V(x,0,z);return v.lengthSq()>0?v.normalize():v;
}
function standStep(dt){
 const dir=inputDir(),run=keys.has('ShiftLeft')||keys.has('ShiftRight')||(drag&&Math.hypot(drag.dx,drag.dy)>90);
 const want=dir.clone().multiplyScalar(run?RUN:WALK);
 const hv=V(C.vel.x,0,C.vel.z),dv=want.clone().sub(hv),lim=(dir.lengthSq()?ACCEL:BRAKE)*dt;
 if(dv.length()>lim)dv.setLength(lim);
 if(!C.air){C.vel.x+=dv.x;C.vel.z+=dv.z}else{C.vel.x+=dv.x*.25;C.vel.z+=dv.z*.25}
 C.pos.addScaledVector(C.vel,dt);
 if(C.air){C.vy-=G*dt;C.pos.y+=C.vy*dt;if(C.pos.y<=0){C.pos.y=0;C.air=false;C.vy=0;
  for(const n in masses)if(n!=='Torso')masses[n].v.y-=2.5;masses.Torso.v.addScaledVector(fwd(C.yaw),.8)}}
 clampGround(C.pos,.4);
 const sp=Math.hypot(C.vel.x,C.vel.z);
 if(sp>.3){const ty=Math.atan2(-C.vel.x,-C.vel.z);let d=ty-C.yaw;d=Math.atan2(Math.sin(d),Math.cos(d));C.yaw+=Math.max(-TURN*dt,Math.min(TURN*dt,d))}
 C.phase+=dt*(3+sp*2.2);
 // Gait from the real footsteps: 0..pi while the left foot swings, pi..2pi while the right one does.
 // The body moves with the steps: it rolls onto the planted foot, turns its shoulders against the
 // stepping foot, and carries the wings with that turn.
 // at a run the steps overlap: follow the foot that left the ground last
 {const fl=feet.L,fr=feet.R,l=fl.t<1,r=fr.t<1;
  if(l&&(!r||fl.t<=fr.t))C.gph=Math.PI*fl.t;else if(r)C.gph=Math.PI+Math.PI*fr.t}
 // Walk and run are two different gaits, blended by speed: gw = how much it walks, gr = how much it runs.
 //   walk: upright, arms hang nearly straight and swing a little, a clear side-to-side weight shift
 //   run:  leans in, elbows bent, arms pump hard, shoulders turn, bigger bounce, small side sway
 const air=C.air?0:1,gr=air*ease((sp-WALK)/(RUN-WALK)),gw=air*Math.min(1,sp/WALK)*(1-gr),sf=gw+gr;
 C.gw=gw;C.gr=gr;
 const gph=C.gph||0,sm=Math.min(1,dt*35);
 C.gTw+=(-Math.cos(gph)*(.07*gw+.3*gr)-C.gTw)*sm;        // shoulder turn: right shoulder forward as the left foot lands
 C.gRoll+=(-Math.sin(gph)*(.1*gw+.05*gr)-C.gRoll)*sm;    // weight on the planted foot
 C.gBob+=(Math.abs(Math.sin(gph))*(.014*gw+.05*gr)-C.gBob)*sm; // highest mid-step, lowest at each landing
 C.gArm+=(Math.cos(gph)*(.32*gw+.95*gr)-C.gArm)*sm;      // arm swing angle (left arm; the right one is opposite)
 C.gSway=(C.gSway||0)+(Math.sin(gph)*.025*gw-(C.gSway||0))*sm; // walking: the hips shift over the planted foot
 C.punchCD=Math.max(0,C.punchCD-dt);
 if(C.punchAge>=0){C.punchAge+=dt;if(C.punchAge>P_DUR_())C.punchAge=-1}
 const ps=punchShape(C.punchAge),pside=C.punchSide;
 C.twist=pside*ps.tw+C.gTw*(1-ps.env);
 C.roll=C.gRoll*(1-ps.env);
 // torso: inverted pendulum, leans a little into the run
 const qy=qYaw(C.yaw);
 const prevPos=torsoPos.clone();
 torsoPos.copy(C.pos).addScaledVector(fwd(C.yaw),ps.reach*.5).addScaledVector(V(Math.cos(C.yaw),0,-Math.sin(C.yaw)),C.gSway);torsoPos.y+=C.gBob;
 // The parts travel with the body: a constant run no longer drags them behind (that tilted the
 // body back ~33 degrees). Only braking and turning throw them, never backward while running.
 {const dl=torsoPos.clone().sub(prevPos);
  const hv2=V(C.vel.x,0,C.vel.z),acc=hv2.clone().sub(C.prevVel||hv2).divideScalar(dt);C.prevVel=hv2;
  const kick=acc.multiplyScalar(-dt*.5),f0=fwd(C.yaw),back=kick.dot(f0);if(back<0)kick.addScaledVector(f0,-back);
  if(dl.lengthSq()<.25)for(const n of['Torso','Head','Hand_L','Hand_R']){masses[n].x.add(dl);masses[n].v.add(kick)}}
 const T=masses.Torso;
 const lean=fwd(C.yaw).multiplyScalar(gw*.03+gr*.24+ps.lean);
 const tTarget=V(0,1,0).add(lean).normalize().multiplyScalar(T.L).add(torsoPos);
 stepMass(T,torsoPos,tTarget,k(S.kBody),dt,0);
 const tdir=T.x.clone().sub(torsoPos).normalize();
 // keep the torso from folding past ~50 degrees
 if(tdir.y<.64){tdir.y=.64;tdir.normalize();T.x.copy(torsoPos).addScaledVector(tdir,T.L)}
 // never lean back while moving
 if(sp>.5){const f0=fwd(C.yaw),b=tdir.dot(f0);if(b<0){tdir.addScaledVector(f0,-b).normalize();T.x.copy(torsoPos).addScaledVector(tdir,T.L);
  const vb=T.v.dot(f0);if(vb<0)T.v.addScaledVector(f0,-vb)}}
 torsoQ.copy(new THREE.Quaternion().setFromUnitVectors(V(0,1,0),tdir).multiply(qYaw(C.yaw+C.twist)))
  .multiply(new THREE.Quaternion().setFromAxisAngle(V(0,0,1),C.roll));
 // head
 const H=masses.Head,ha=anchorWorld(H);
 stepMass(H,ha,V(0,1,0).applyQuaternion(torsoQ).multiplyScalar(H.L).add(ha),k(S.kHead),dt,S.droop/100*.5);
 // hands: hang along the body, swing opposite the feet, punch forward
 for(const s of['L','R']){
  const m=masses['Hand_'+s],a=anchorWorld(m),side=m.side;
  const hang=new THREE.Quaternion().setFromAxisAngle(V(0,0,1),-side*.45);
  const sw=new THREE.Quaternion().setFromAxisAngle(V(1,0,0),(side<0?1:-1)*C.gArm);
  // standing, the arms keep the model's own pose (bending them away from it squeezes the shoulders),
  // and swing from the shoulder joint when walking or running
  let t=m.rest.clone().applyQuaternion(sw);
  if(C.air)t.applyQuaternion(new THREE.Quaternion().setFromAxisAngle(V(0,0,1),side*.8));
  // running: the wings are held firmer, so the shoulder turn carries them instead of them flopping
  let kk=k(S.kHand)*(1+gw+gr*3);
  if(C.punchAge>=0){
   // the wing aims 0.03 s ahead of the body, to make up for its spring lag
   // Body-driven punch: the punching wing is held out from the shoulder and carried round by the
   // body's turn, not flung on its own spring (that read as a whip). Torso-local, front is -Z.
   const mine=(side<0)===(pside<0),r=ps.r;
   let aim;
   // wind-up: the fist is chambered by the chest (elbow folded, pointing back); strike: thrown straight ahead
   if(mine){const cock=V(side*.15,-.4,-.55).normalize(),jab=V(side*.1,-.06,-1).normalize();
    aim=cock.clone().lerp(jab,ease((r+1)/2)).normalize()}
   else aim=V(side*.2,-.7,-.4).normalize(); // the other arm comes up as a guard
   t.normalize().lerp(aim,ps.env).normalize();
   if(mine){kk=Math.max(kk,2500);m.lim=2.6}else kk*=1.5;
  }
  // elbow: bend (0 = straight) and where the elbow points (torso-local, back is +Z)
  {let bend=.3+gw*.1+gr*1.25;const pole=V(side*.45,-.25,1); // walking: nearly straight; running: about 90 degrees
   if(C.punchAge>=0){
    if((side<0)===(pside<0)){const e=Math.pow(ease((ps.r+1)/2),1.6); // the elbow straightens late in the strike
     bend+=(1.95*(1-e)+.04*e-bend)*ps.env;pole.lerp(V(side*.6,-.15,1).lerp(V(side*.45,-1,.1),e),ps.env)}
    else{bend+=(1.7-bend)*ps.env;pole.lerp(V(side*.5,-.5,.8),ps.env)}}
   C.arm[s].bend=bend;C.arm[s].pole.copy(pole).normalize()}
  if(!(C.punchAge>=0&&(side<0)===(pside<0)))m.lim=1.5;
  t.applyQuaternion(torsoQ).normalize().multiplyScalar(m.L).add(a);
  // the punching shoulder moves forward with the reach (torso-local, front is -Z)
  m.extra=C.punchAge>=0&&(side<0)===(pside<0)?V(0,0,-ps.reach*.6):null;
  const a2=anchorWorld(m);t.sub(a).add(a2);
  t.y+=G*(S.droop/100)/kk;   // aim up by the spring's sag, so at rest the wing sits at the model's own angle
  stepMass(m,a2,t,kk,dt,S.droop/100);
  // locked to the aim while punching: the body carries the wing, no lag, no whip
  if(C.punchAge>=0&&(side<0)===(pside<0)){m.x.lerp(t,ps.env);m.x.sub(a2).setLength(m.L).add(a2);m.v.multiplyScalar(1-ps.env)}
 }
 // feet: planted on the ground, step when they fall behind; dangle in the air
 for(const s of['L','R']){
  const f=feet[s],m=masses['Foot_'+s];
  const home=f.home.clone().applyQuaternion(qy).add(C.pos).addScaledVector(C.vel,.05);home.y=0;
  // longer strides at speed, so the body can swing with each step instead of jittering
  // walk: short, soft steps; run: long strides with a high knee lift
  const fgw=C.gw||0,fgr=C.gr||0,stepTime=.2-fgr*.07,lift=.04+fgr*.07;
  if(C.air){const a=anchorWorld(m);stepMass(m,a,m.rest.clone().applyQuaternion(torsoQ).multiplyScalar(m.L).add(a),k(S.kHand),dt,S.droop/100);
   f.plant.copy(m.x);f.t=1;f.yaw=C.yaw;continue}
  const other=feet[s==='L'?'R':'L'];
  let gap=f.plant.distanceTo(home);
  // a planted foot never trails more than 0.32 m: it slides after the body instead of detaching
  const maxTrail=.3+fgr*.18;
  if(f.t>=1&&gap>maxTrail){f.plant.copy(home).add(f.plant.clone().sub(home).setLength(maxTrail));gap=maxTrail}
  // step when this foot falls behind (small steps when standing still, to settle under the body);
  // a foot far behind steps even while the other is in the air
  const thr=sp<.5?.05:.16+fgw*.04+fgr*.14+(s==='L'?.0:.02);
  if(f.t>=1&&((other.t>=1&&gap>thr)||gap>.28+fgr*.2)){f.from.copy(f.plant);f.to=home.clone();f.t=0;f.fromYaw=f.yaw}
  if(f.t<1){f.to.lerp(home,.2);f.t=Math.min(1,f.t+dt/stepTime);const e=f.t*f.t*(3-2*f.t);f.plant.lerpVectors(f.from,f.to,e);f.plant.y=Math.sin(Math.PI*f.t)*lift;
   let d=C.yaw-f.fromYaw;d=Math.atan2(Math.sin(d),Math.cos(d));f.yaw=f.fromYaw+d*e}
  else f.plant.y=0;
 }
}
function ragStep(dt){
 masses.Hand_L.extra=masses.Hand_R.extra=null;C.punchAge=-1;C.twist=0;
 for(const s of['L','R']){C.arm[s].bend+=(.3-C.arm[s].bend)*Math.min(1,dt*8)}
 C.cvel.y-=G*dt;C.center.addScaledVector(C.cvel,dt);
 const dq=new THREE.Quaternion().setFromAxisAngle(C.w.clone().normalize(),C.w.length()*dt);if(C.w.lengthSq()>1e-8)C.q.premultiply(dq);
 if(C.center.y<.3){C.center.y=.3;if(C.cvel.y<-1)C.cvel.y*=-.3;else C.cvel.y=0;C.cvel.x*=.86;C.cvel.z*=.86;C.w.multiplyScalar(.82);C.grounded=true}
 if(clampGround(C.center,.3)){C.cvel.x*=-.3;C.cvel.z*=-.3}
 if(C.grounded)C.ragT-=dt;
 if(C.ragT<=0){ // get up: slide upright over 0.25 s
  C.rise=Math.min(1,C.rise+dt/.25);
  const e=C.rise;const up=qYaw(C.yaw);C.q.slerp(up,e*.5);C.center.y+=(.5-C.center.y)*e*.5;C.cvel.multiplyScalar(.8);C.w.multiplyScalar(.5);
  if(C.rise>=1){C.rag=false;C.pos.set(C.center.x,0,C.center.z);C.vel.set(0,0,0);C.air=false;
   const f=V(0,0,-1).applyQuaternion(C.q);C.yaw=Math.atan2(-f.x,-f.z);resetMasses();return}
 }
 torsoQ.copy(C.q);torsoPos.copy(V(0,-.5,0).applyQuaternion(C.q).add(C.center));
 const T=masses.Torso;T.x.copy(V(0,1,0).applyQuaternion(torsoQ).multiplyScalar(T.L).add(torsoPos));T.v.set(0,0,0);
 const flop=C.ragT>0?.08:.08+C.rise*.9;
 for(const n of['Head','Hand_L','Hand_R','Foot_L','Foot_R']){
  const m=masses[n],a=anchorWorld(m);
  const kk=Math.max(4,(n==='Head'?k(S.kHead):k(S.kHand))*flop);
  stepMass(m,a,m.rest.clone().applyQuaternion(torsoQ).multiplyScalar(m.L).add(a),kk,dt,.6+S.droop/100*.4);
 }
}
// Skinned penguin. The six main bones (Torso, Head, Hand_L/R, Foot_L/R) follow the simulated parts.
// The secondary bones (Torso_Spine, Torso_Chest, Head_Top, Hand_*_Mid, Hand_*_Tip) sit rigidly on their
// parent and, when swaying is on, lag behind it on their own spring, which makes the wings and neck flop.
const MAIN=['Torso','Head','Hand_L','Hand_R','Foot_L','Foot_R'];
const SK={bones:{},order:[],root:null,parentInv:null,on:false,wobble:true};
const _s=V(),_I=new THREE.Quaternion();
function swing(n,anchor,q,dt){
 const B=SK.bones[n],sp=B.spring,tip=V(0,B.L,0).applyQuaternion(q).add(anchor);
 if(!sp.init){sp.x.copy(tip);sp.v.set(0,0,0);sp.init=true}
 else if(sp.pa){const dl=anchor.clone().sub(sp.pa);if(dl.lengthSq()<.25)sp.x.add(dl)}
 sp.pa=anchor.clone();
 const grp=n.split('_')[0],kk=grp==='Torso'?k(S.kBody)*2.5:grp==='Head'?k(S.kHead)*1.5:k(S.kHand)*1.2;
 const c=2*zeta()*Math.sqrt(kk),droop=grp==='Hand'?S.droop/100*.5:0,h=1/240,steps=Math.min(120,Math.ceil(dt/h));
 for(let i=0;i<steps;i++){
  const a=tip.clone().sub(sp.x).multiplyScalar(kk).addScaledVector(sp.v,-c);a.y-=G*droop;
  sp.v.addScaledVector(a,h);sp.x.addScaledVector(sp.v,h);
  const d=sp.x.clone().sub(anchor),l=d.length();if(l>1e-6){d.divideScalar(l);sp.x.copy(anchor).addScaledVector(d,B.L);sp.v.addScaledVector(d,-sp.v.dot(d))}}
 const rd=tip.clone().sub(anchor).normalize(),cd=sp.x.clone().sub(anchor).normalize();
 const full=new THREE.Quaternion().setFromUnitVectors(rd,cd),ang=rd.angleTo(cd),lim=.6;
 return ang>lim?new THREE.Quaternion().slerp(full,lim/ang):full;
}
function poseSkin(dt){
 if(!SK.on)return;
 const W={},dW={};
 for(const n of SK.order){
  const B=SK.bones[n],par=B.b.parent&&B.b.parent.isBone?B.b.parent.name:null,pos=V(),q=new THREE.Quaternion();
  if(n==='Torso'){q.copy(P.Torso.node.quaternion);pos.copy(B.restHead).applyQuaternion(q).add(P.Torso.node.position);q.multiply(B.restQ)}
  else if(n==='Foot_L'||n==='Foot_R'){q.copy(P[n].node.quaternion);pos.copy(B.restHead).sub(masses[n].anchorLocal).applyQuaternion(q).add(P[n].node.position);q.multiply(B.restQ)}
  else if(MAIN.includes(n)){ // Head, Hands: ride the swaying chest, turn like the simulated part
   pos.copy(B.restLocalPos).applyMatrix4(W[par]);if(masses[n].extra)pos.add(masses[n].extra.clone().applyQuaternion(torsoQ));
   q.copy(P[n].node.quaternion).multiply(B.restQ);if(dW[par])q.premultiply(dW[par])}
  else{new THREE.Matrix4().multiplyMatrices(W[par],B.restLocal).decompose(pos,q,_s);
   elbow(n,pos,q);
   const held=C.punchAge>=0&&n.startsWith(C.punchSide<0?'Hand_L':'Hand_R');
   const d=SK.wobble&&!held?swing(n,pos,q,dt):_I.clone();if(!SK.wobble||held)B.spring.init=false;
   q.premultiply(d);dW[n]=d.clone().multiply(dW[par]||_I)}
  W[n]=new THREE.Matrix4().compose(pos,q,_one);
  const loc=n==='Torso'?new THREE.Matrix4().multiplyMatrices(SK.parentInv,W[n]):new THREE.Matrix4().multiplyMatrices(W[par].clone().invert(),W[n]);
  loc.decompose(B.b.position,B.b.quaternion,B.b.scale);
 }
}
const _one=V(1,1,1),_Y=V(0,1,0);
// Two-bone elbow solve. The arm keeps the direction the simulated part gives it; C.arm[s].bend folds it
// at the elbow (0 = straight), and C.arm[s].pole says where the elbow points (torso-local).
function elbow(n,pos,q){
 if(!n.startsWith('Hand_'))return;const s=n[5],A=SK.arm[s],arm=C.arm[s];if(!A)return;
 if(n.endsWith('_Mid')){
  const dM=_Y.clone().applyQuaternion(q),dT=_Y.clone().applyQuaternion(q.clone().multiply(A.tipQ));
  const dir=dM.clone().multiplyScalar(A.L1).addScaledVector(dT,A.L2).normalize();
  const d=Math.sqrt(A.L1*A.L1+A.L2*A.L2+2*A.L1*A.L2*Math.cos(arm.bend));
  const T=pos.clone().addScaledVector(dir,d);
  const pw=arm.pole.clone().applyQuaternion(torsoQ);pw.addScaledVector(dir,-pw.dot(dir));
  if(pw.lengthSq()<1e-6)pw.set(0,-1,0);pw.normalize();
  const a=(A.L1*A.L1-A.L2*A.L2+d*d)/(2*d),h=Math.sqrt(Math.max(0,A.L1*A.L1-a*a));
  const E=pos.clone().addScaledVector(dir,a).addScaledVector(pw,h);
  q.premultiply(new THREE.Quaternion().setFromUnitVectors(dM,E.sub(pos).normalize()));SK.ikT[s]=T}
 else if(n.endsWith('_Tip')&&SK.ikT[s]){
  const dT=_Y.clone().applyQuaternion(q),want=SK.ikT[s].clone().sub(pos);
  if(want.lengthSq()>1e-8)q.premultiply(new THREE.Quaternion().setFromUnitVectors(dT,want.normalize()))}
}
const MODES=['skin13','skin6','parts'];let mode='parts';
function setMode(m){
 if(!SK.root)m='parts';mode=m;SK.on=m!=='parts';SK.wobble=m==='skin13';
 if(SK.root)SK.root.visible=SK.on;for(const n in P)P[n].node.visible=!SK.on;
 // the skinned rig turns the head and wings about its own joints; the parts about theirs
 for(const n of['Head','Hand_L','Hand_R'])masses[n].anchorLocal.copy(SK.on?SK.bones[n].restHead:P[n].pivot);
 document.querySelectorAll('[data-m]').forEach(b=>b.setAttribute('aria-pressed',b.dataset.m===m));
}
document.querySelectorAll('[data-m]').forEach(b=>b.onclick=()=>setMode(b.dataset.m));
addEventListener('keydown',e=>{if(e.code==='KeyM')setMode(MODES[(MODES.indexOf(mode)+1)%3])});
function pose(dt=0){
 P.Torso.node.position.copy(torsoPos);P.Torso.node.quaternion.copy(torsoQ);
 orient('Head',anchorWorld(masses.Head),masses.Head,C.rag?torsoQ:torsoQ.clone().premultiply(qYaw(-C.twist*.6)));
 for(const s of['L','R'])orient('Hand_'+s,anchorWorld(masses['Hand_'+s]),masses['Hand_'+s],torsoQ);
 for(const s of['L','R']){
  const n='Foot_'+s,f=feet[s],m=masses[n];
  if(C.rag||C.air){orient(n,anchorWorld(m),m,torsoQ)}
  else{const q=qYaw(f.yaw);P[n].node.quaternion.copy(q);
   // the foot pivot is the ankle; place it so the plant point is the foot's home under the body
   P[n].node.position.copy(f.plant).add(V(0,f.home.y,0));
   // keep the foot's spring mass on the real foot so jumping or ragdoll starts from here
   m.x.copy(m.rest).applyQuaternion(q).multiplyScalar(m.L).add(P[n].node.position);m.v.set(0,0,0)}
 }
 poseSkin(dt);
}

// ---- loop ---------------------------------------------------------------------------------
const camBase=AR?V(0,6.2,8.4):V(0,3.6,4.6),camOff=V(),camPos=V(),look=V();   // pulled back on an arena to see the pitch
const FOG=[scene.fog.near,scene.fog.far];
function zoomCam(){const k=S.zoom/100;camOff.copy(camBase).multiplyScalar(k);   // the 鏡頭遠近 slider / wheel / - =
 scene.fog.near=FOG[0]*Math.max(1,k);scene.fog.far=FOG[1]*Math.max(1,k)}       // push the fog back when zoomed out
function fit(){const w=innerWidth,h=innerHeight;renderer.setSize(w,h,false);cam.aspect=w/h;cam.updateProjectionMatrix()}
addEventListener('resize',fit);fit();
let last=performance.now(),acc=0;
function start(){
 zoomCam();camPos.copy(C.pos).add(camOff);
 renderer.setAnimationLoop(now=>{
  let dt=Math.min(.05,(now-last)/1000);last=now;acc+=dt;
  const h=1/240;
  while(acc>=h){acc-=h;if(C.rag)ragStep(h);else standStep(h);stepBombs(h)}
  pose(dt);drawBombs(now/1000);WAVE.value=now/1000;
  const focus=C.rag?C.center:C.pos;zoomCam();
  look.lerp(V(focus.x,.6,focus.z),1-Math.exp(-dt*6));
  camPos.lerp(V(focus.x,0,focus.z).add(camOff),1-Math.exp(-dt*4));
  cam.position.copy(camPos);
  if(shake>0){shake-=dt;cam.position.x+=(Math.random()-.5)*shake*.5;cam.position.y+=(Math.random()-.5)*shake*.5}
  cam.lookAt(look);
  sun.position.set(focus.x+4,9,focus.z+3);sun.target.position.set(focus.x,0,focus.z);
  if(boomT>0){boomT-=dt;const t=1-boomT/.35;boom.scale.setScalar(.3+t*2);boom.material.opacity=.85*(1-t)}else boom.material.opacity=0;
  renderer.render(scene,cam);
 });
}
// test hook: advance the simulation by a fixed amount of time, independent of frame rate
window.__dbg={C,masses,feet,P,keys,punch,jump,blast,throwBomb,bombs,S,cam,scene,renderer,fuseInfo:()=>({fuseBase,fuseLen,n:fuseVerts.length}),camOff,SK,setMode,pause(){renderer.setAnimationLoop(null)},render(){renderer.render(scene,cam)},sim(sec){const h=1/240;for(let i=0;i<Math.round(sec/h);i++){if(C.rag)ragStep(h);else standStep(h);stepBombs(h)}pose(sec);drawBombs(performance.now()/1000);
 zoomCam();const f=C.rag?C.center:C.pos;look.set(f.x,.6,f.z);camPos.set(f.x,0,f.z).add(camOff);cam.position.copy(camPos);cam.lookAt(look);
 sun.position.set(f.x+4,9,f.z+3);sun.target.position.set(f.x,0,f.z);renderer.render(scene,cam)}};
}catch(e){err('無法執行：'+e.message)}
</script>
</body>
</html>
'''
open(out, 'w', encoding='utf-8', newline='\n').write(html.replace('__CHARS__', json.dumps(chars)).replace('__BOMB__', json.dumps(bomb_b64)).replace('__ARENAS__', json.dumps(arenas)).replace('__PROPS__', json.dumps(props)))
print('wrote', out, len(html) + len(bomb_b64) + sum(len(a['glb']) for a in arenas.values()) + sum(len(v) for v in props.values()) + sum(len(c['parts']) + len(c['skin']) for c in chars.values()), list(chars))
