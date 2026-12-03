/* Small WebGL2 toolkit (from tool/domino/gl.js), adapted for the chathab
   square table: taller cafe room, rim light, vignette, table/emissive/blob
   materials and a tint for moods. One forward pass with a shadow map. */
(function () {
  'use strict';
  const M = {};
  // ---- vectors
  M.v3 = (x, y, z) => [x, y, z];
  M.add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
  M.sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
  M.mul = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
  M.dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  M.cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  M.len = (a) => Math.hypot(a[0], a[1], a[2]);
  M.norm = (a) => { const l = M.len(a) || 1; return [a[0] / l, a[1] / l, a[2] / l]; };
  M.lerp = (a, b, t) => a + (b - a) * t;
  M.mix = (a, b, t) => [M.lerp(a[0], b[0], t), M.lerp(a[1], b[1], t), M.lerp(a[2], b[2], t)];
  M.clamp = (x, a, b) => Math.min(b, Math.max(a, x));
  // ---- mat4 (column major)
  M.ident = () => [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1];
  M.mm = (a, b) => {
    const o = new Array(16);
    for (let c = 0; c < 16; c += 4) {
      const x = b[c], y = b[c + 1], z = b[c + 2], w = b[c + 3];
      o[c] = a[0] * x + a[4] * y + a[8] * z + a[12] * w; o[c + 1] = a[1] * x + a[5] * y + a[9] * z + a[13] * w;
      o[c + 2] = a[2] * x + a[6] * y + a[10] * z + a[14] * w; o[c + 3] = a[3] * x + a[7] * y + a[11] * z + a[15] * w;
    }
    return o;
  };
  M.mp = (m, p) => [
    m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
    m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
    m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14]];
  M.mp4 = (m, p) => [0, 1, 2, 3].map((r) => m[r] * p[0] + m[4 + r] * p[1] + m[8 + r] * p[2] + m[12 + r]);
  M.trans = (t) => [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, t[0], t[1], t[2], 1];
  M.scale = (s) => [s[0], 0, 0, 0, 0, s[1], 0, 0, 0, 0, s[2], 0, 0, 0, 0, 1];
  M.basis = (x, y, z, t) => [x[0], x[1], x[2], 0, y[0], y[1], y[2], 0, z[0], z[1], z[2], 0, t[0], t[1], t[2], 1];
  M.persp = (fovy, asp, n, f) => {
    const k = 1 / Math.tan(fovy / 2);
    return [k / asp, 0, 0, 0, 0, k, 0, 0, 0, 0, (f + n) / (n - f), -1, 0, 0, 2 * f * n / (n - f), 0];
  };
  M.ortho = (w, h, n, f) => [1 / w, 0, 0, 0, 0, 1 / h, 0, 0, 0, 0, -2 / (f - n), 0, 0, 0, -(f + n) / (f - n), 1];
  M.look = (e, c, up) => {
    const z = M.norm(M.sub(e, c)), x = M.norm(M.cross(up, z)), y = M.cross(z, x);
    return [x[0], y[0], z[0], 0, x[1], y[1], z[1], 0, x[2], y[2], z[2], 0, -M.dot(x, e), -M.dot(y, e), -M.dot(z, e), 1];
  };
  M.inv = (m) => {
    const a = m, o = new Array(16), s = [];
    s[0] = a[0] * a[5] - a[1] * a[4]; s[1] = a[0] * a[6] - a[2] * a[4]; s[2] = a[0] * a[7] - a[3] * a[4];
    s[3] = a[1] * a[6] - a[2] * a[5]; s[4] = a[1] * a[7] - a[3] * a[5]; s[5] = a[2] * a[7] - a[3] * a[6];
    s[6] = a[8] * a[13] - a[9] * a[12]; s[7] = a[8] * a[14] - a[10] * a[12]; s[8] = a[8] * a[15] - a[11] * a[12];
    s[9] = a[9] * a[14] - a[10] * a[13]; s[10] = a[9] * a[15] - a[11] * a[13]; s[11] = a[10] * a[15] - a[11] * a[14];
    const d = 1 / (s[0] * s[11] - s[1] * s[10] + s[2] * s[9] + s[3] * s[8] - s[4] * s[7] + s[5] * s[6]);
    o[0] = (a[5] * s[11] - a[6] * s[10] + a[7] * s[9]) * d; o[1] = (a[2] * s[10] - a[1] * s[11] - a[3] * s[9]) * d;
    o[2] = (a[13] * s[5] - a[14] * s[4] + a[15] * s[3]) * d; o[3] = (a[10] * s[4] - a[9] * s[5] - a[11] * s[3]) * d;
    o[4] = (a[6] * s[8] - a[4] * s[11] - a[7] * s[7]) * d; o[5] = (a[0] * s[11] - a[2] * s[8] + a[3] * s[7]) * d;
    o[6] = (a[14] * s[2] - a[12] * s[5] - a[15] * s[1]) * d; o[7] = (a[8] * s[5] - a[10] * s[2] + a[11] * s[1]) * d;
    o[8] = (a[4] * s[10] - a[5] * s[8] + a[7] * s[6]) * d; o[9] = (a[1] * s[8] - a[0] * s[10] - a[3] * s[6]) * d;
    o[10] = (a[12] * s[4] - a[13] * s[2] + a[15] * s[0]) * d; o[11] = (a[9] * s[2] - a[8] * s[4] - a[11] * s[0]) * d;
    o[12] = (a[5] * s[7] - a[4] * s[9] - a[6] * s[6]) * d; o[13] = (a[0] * s[9] - a[1] * s[7] + a[2] * s[6]) * d;
    o[14] = (a[13] * s[1] - a[12] * s[3] - a[14] * s[0]) * d; o[15] = (a[8] * s[3] - a[9] * s[1] + a[10] * s[0]) * d;
    return o;
  };
  // ---- quaternions [x,y,z,w]
  const Q = {};
  Q.axis = (ax, an) => { const s = Math.sin(an / 2), n = M.norm(ax); return [n[0] * s, n[1] * s, n[2] * s, Math.cos(an / 2)]; };
  Q.mul = (a, b) => [
    a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1],
    a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0],
    a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3],
    a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]];
  Q.euler = (x, y, z) => Q.mul(Q.axis([0, 1, 0], y), Q.mul(Q.axis([1, 0, 0], x), Q.axis([0, 0, 1], z)));
  Q.slerp = (a, b, t) => {
    let d = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3];
    const s = d < 0 ? -1 : 1; d *= s;
    let k0 = 1 - t, k1 = t * s;
    if (d < 0.9995) { const th = Math.acos(d), si = Math.sin(th); k0 = Math.sin((1 - t) * th) / si; k1 = s * Math.sin(t * th) / si; }
    const x = a[0] * k0 + b[0] * k1, y = a[1] * k0 + b[1] * k1, z = a[2] * k0 + b[2] * k1, w = a[3] * k0 + b[3] * k1, l = Math.hypot(x, y, z, w);
    return [x / l, y / l, z / l, w / l];
  };
  Q.mat = (q, t) => {
    const [x, y, z, w] = q;
    return [1 - 2 * (y * y + z * z), 2 * (x * y + z * w), 2 * (x * z - y * w), 0,
      2 * (x * y - z * w), 1 - 2 * (x * x + z * z), 2 * (y * z + x * w), 0,
      2 * (x * z + y * w), 2 * (y * z - x * w), 1 - 2 * (x * x + y * y), 0, t ? t[0] : 0, t ? t[1] : 0, t ? t[2] : 0, 1];
  };
  Q.rot = (q, v) => M.mp(Q.mat(q), v);

  // ---- meshes: {pos,nrm,uv?,joint?,weight?,idx}
  const G = {};
  G.roundedBox = (hx, hy, hz, r, seg) => {
    const pos = [], nrm = [], idx = [];
    const faces = [[[1, 0, 0], [0, 1, 0], [0, 0, 1]], [[-1, 0, 0], [0, 0, 1], [0, 1, 0]], [[0, 1, 0], [0, 0, 1], [1, 0, 0]],
      [[0, -1, 0], [1, 0, 0], [0, 0, 1]], [[0, 0, 1], [1, 0, 0], [0, 1, 0]], [[0, 0, -1], [0, 1, 0], [1, 0, 0]]];
    const h = [hx, hy, hz], inner = h.map((v) => v - r);
    // Dense samples in the rounded border, one span across the flat middle.
    const steps = []; for (let i = 0; i <= seg; i++) steps.push(i / seg);
    const coords = (half) => [...steps.map((s) => -half + r * s), ...steps.map((s) => half - r + r * s)];
    for (const [n, u, v] of faces) {
      const hu = Math.abs(M.dot(u, h)), hv = Math.abs(M.dot(v, h)), hn = Math.abs(M.dot(n, h));
      const cu = coords(hu), cv = coords(hv), base = pos.length / 3, W = cu.length;
      for (const b of cv) for (const a of cu) {
        const p = [0, 1, 2].map((i) => n[i] * hn + u[i] * a + v[i] * b);
        const c = p.map((x, i) => M.clamp(x, -inner[i], inner[i]));
        const d = M.norm(M.sub(p, c));
        pos.push(...M.add(c, M.mul(d, r))); nrm.push(...d);
      }
      for (let j = 0; j < cv.length - 1; j++) for (let i = 0; i < W - 1; i++) {
        const k = base + j * W + i; idx.push(k, k + 1, k + W, k + 1, k + W + 1, k + W);
      }
    }
    return { pos, nrm, idx };
  };
  G.lathe = (prof, seg) => {
    const pos = [], nrm = [], idx = [];
    const n = prof.length;
    for (let j = 0; j < n; j++) {
      const a = prof[Math.max(0, j - 1)], b = prof[Math.min(n - 1, j + 1)];
      const t = M.norm([b[0] - a[0], b[1] - a[1], 0]), nr = [t[1], -t[0]];
      for (let i = 0; i <= seg; i++) {
        const an = i / seg * Math.PI * 2, c = Math.cos(an), s = Math.sin(an);
        pos.push(prof[j][0] * c, prof[j][1], prof[j][0] * s); nrm.push(nr[0] * c, nr[1], nr[0] * s);
      }
    }
    for (let j = 0; j < n - 1; j++) for (let i = 0; i < seg; i++) {
      const k = j * (seg + 1) + i; idx.push(k, k + seg + 1, k + 1, k + 1, k + seg + 1, k + seg + 2);
    }
    return { pos, nrm, idx };
  };
  G.plane = (w, d) => ({ pos: [-w, 0, -d, w, 0, -d, w, 0, d, -w, 0, d], nrm: [0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1, 0], idx: [0, 2, 1, 0, 3, 2] });
  G.sphere = (r, seg) => {
    const p = []; for (let i = 0; i <= seg; i++) { const a = -Math.PI / 2 + i / seg * Math.PI; p.push([Math.max(0.0001, Math.cos(a) * r), Math.sin(a) * r]); }
    return G.lathe(p, seg * 2);
  };

  // ---- renderer
  const VS = `#version 300 es
  precision highp float;
  layout(location=0) in vec3 aP; layout(location=1) in vec3 aN; layout(location=2) in vec4 aJ; layout(location=3) in vec4 aW; layout(location=4) in vec2 aE;
  uniform mat4 uM,uVP,uLVP; uniform bool uSkin; uniform mat4 uB[18];
  out vec3 vP,vN,vO,vON; out vec4 vL; out vec2 vE;
  void main(){ vec4 p=vec4(aP,1.); vec3 n=aN;
    if(uSkin){ mat4 s=uB[int(aJ.x)]*aW.x+uB[int(aJ.y)]*aW.y+uB[int(aJ.z)]*aW.z+uB[int(aJ.w)]*aW.w; p=s*p; n=mat3(s)*n; }
    vec4 w=uM*p; vP=w.xyz; vN=mat3(uM)*n; vO=aP; vON=aN; vE=aE; vL=uLVP*vec4(w.xyz+normalize(vN)*.3,1.); gl_Position=uVP*w; }`;
  const FS = `#version 300 es
  precision highp float; precision highp sampler2DShadow;
  in vec3 vP,vN,vO,vON; in vec4 vL; in vec2 vE; out vec4 oC;
  uniform sampler2DShadow uSh; uniform sampler2D uTex; uniform vec3 uCam,uLamp,uLampDir; uniform int uMat; uniform vec3 uA,uBc,uCc; uniform vec4 uPr; uniform vec2 uTile; uniform float uT,uAlpha,uGlow,uShadowOn; uniform float uX; uniform vec3 uLC,uAmb; uniform vec4 uTn; uniform vec2 uRes;
  // Like smoothstep, but defined for reversed and equal edges.
  float ss(float a,float b,float x){float d=b-a; if(abs(d)<1e-5) d=d<0.?-1e-5:1e-5; float t=clamp((x-a)/d,0.,1.); return t*t*(3.-2.*t);}
  float h31(vec3 p){p=fract(p*.1031);p+=dot(p,p.zyx+31.32);return fract((p.x+p.y)*p.z);}
  float vn(vec3 p){vec3 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(mix(h31(i),h31(i+vec3(1,0,0)),f.x),mix(h31(i+vec3(0,1,0)),h31(i+vec3(1,1,0)),f.x),f.y),
      mix(mix(h31(i+vec3(0,0,1)),h31(i+vec3(1,0,1)),f.x),mix(h31(i+vec3(0,1,1)),h31(i+vec3(1,1,1)),f.x),f.y),f.z);}
  float fbm(vec3 p){float a=.5,s=0.;for(int i=0;i<4;i++){s+=a*vn(p);p=p*2.03+7.1;a*=.5;}return s;}
  // A warm cafe: ceiling glow, a window, hanging lamps. Reflected by glossy things.
  vec3 env(vec3 d,float ro){ vec3 c=mix(vec3(.05,.034,.026),vec3(.17,.115,.075),ss(-.3,.9,d.y));
    float k=mix(160.,5.,ro); c+=vec3(1.,.74,.45)*4.5*pow(max(dot(d,normalize(vec3(0.,1.,-.1))),0.),k*.25)/(1.+ro*7.);
    vec2 w=vec2(d.x+.62,d.y-.38); float b=mix(.02,.3,ro); c+=vec3(.36,.5,.72)*.9*ss(.2+b,.2-b*.5,abs(w.x))*ss(.26+b,.26-b*.5,abs(w.y))*step(d.z,0.);
    c+=vec3(1.,.62,.3)*1.4*pow(max(dot(d,normalize(vec3(.75,.4,-.5))),0.),k); return c; }
  float pip1(vec2 p,float n,out vec2 dv){ float best=9.; dv=vec2(0.); float s=.56; int k=int(n+.5);
    for(int i=0;i<7;i++){ vec2 q; bool on=false;
      if(i==0){q=vec2(0);on=(k==1||k==3||k==5);} else if(i==1){q=vec2(-s,-s);on=k>=2;} else if(i==2){q=vec2(s,s);on=k>=2;}
      else if(i==3){q=vec2(s,-s);on=k>=4;} else if(i==4){q=vec2(-s,s);on=k>=4;} else if(i==5){q=vec2(-s,0);on=k==6;} else {q=vec2(s,0);on=k==6;}
      if(on){ float d=length(p-q); if(d<best){best=d;dv=p-q;} } } return best; }
  float shadow(){ if(uShadowOn<.5) return 1.; vec3 s=vL.xyz/vL.w*.5+.5; if(s.x<0.||s.x>1.||s.y<0.||s.y>1.||s.z>1.) return 1.; float r=0.; float px=1./2048.;
    float a=h31(vec3(gl_FragCoord.xy,1.))*6.28; mat2 R=mat2(cos(a),sin(a),-sin(a),cos(a));
    vec2 o[8]=vec2[8](vec2(.9,.1),vec2(-.6,.7),vec2(.2,-.9),vec2(-.8,-.4),vec2(.5,.6),vec2(-.1,.3),vec2(.6,-.5),vec2(-.4,-.1));
    for(int i=0;i<8;i++) r+=texture(uSh,vec3(s.xy+R*o[i]*px*2.4,s.z-.0011)); return r/8.; }
  vec3 aces(vec3 x){return clamp((x*(2.51*x+.03))/(x*(2.43*x+.59)+.14),0.,1.);}
  void main(){
    vec3 N=normalize(vN),V=normalize(uCam-vP); vec3 alb=uA; float ro=uPr.x,me=uPr.y,em=0.,sss=0.,al=uAlpha,ao=1.; vec3 emc=vec3(1.,.5,.2);
    if(uMat==1){ // domino: pips carved in object space on +Y
      float n1=fbm(vO*vec3(1.3,1.,1.3)+uTile.x*3.1+uTile.y*7.7);
      float ve=ss(.47,.5,abs(fract(fbm(vO*.8+uTile.x)*3.)-.5)); alb=mix(uA,uBc,uPr.z*(.35*n1+.65*ve)); alb*=.95+.1*n1;
      if(vON.y>.72){ vec2 dv; float d1=pip1(vec2(vO.x,vO.z+1.12),uTile.x,dv); vec2 d2v; float d2=pip1(vec2(vO.x,vO.z-1.12),uTile.y,d2v); if(d2<d1){d1=d2;dv=d2v;}
        float R=.265; float aa=max(fwidth(d1),1e-3); float m=ss(R+aa,R-aa,d1);
        vec3 pc=uCc; if(uPr.w>.5&&uPr.w<2.5){ float v=d1==d2?uTile.y:uTile.x; pc=v<1.5?vec3(.75,.08,.06):v<2.5?vec3(.05,.3,.12):v<3.5?vec3(.06,.16,.5):v<4.5?vec3(.42,.12,.4):v<5.5?vec3(.5,.28,.03):vec3(.04,.3,.36); }
        alb=mix(alb,pc,m); if(d1<R+.05){ float sl=ss(R+.03,R-.05,d1)*ss(0.,R,d1); N=normalize(N-(mat3(dFdx(vP),dFdy(vP),N)*vec3(0.))+normalize(vec3(dv.x,0.,dv.y)+1e-4)*sl*.0); ao*=mix(1.,.72+.28*ss(0.,R,d1+dv.y*.6),m); }
        float g=abs(vO.z); float ga=max(fwidth(g),1e-3); float gm=ss(.055+ga,.055-ga,g)*step(abs(vO.x),.9); alb=mix(alb,alb*.28,gm); float pin=length(vO.xz); float pa=max(fwidth(pin),1e-3); float pm=ss(.17+pa,.17-pa,pin); alb=mix(alb,vec3(.83,.6,.25),pm); me=mix(me,1.,pm); ro=mix(ro,.28,pm);
        if(uPr.w>1.5&&uPr.w<2.5){ em=m*1.6; emc=vec3(.2,.9,1.); } if(uPr.w>2.5){ em=m*(1.5+.5*sin(uT*7.+vO.z*3.)); emc=uCc; } }
      else if(vON.y<-.72&&uX>.5){ vec2 q=vO.xz; if(uX>2.5) q.y=-q.y; float ln=0.,w=.05,rr=length(q),an=atan(q.y,q.x);
        float fr=max(abs(q.x)-.82,abs(q.y)-1.94); ln=ss(w,w*.4,abs(fr));
        if(uX<1.5){ ln=max(ln,ss(w*.8,w*.3,abs(max(abs(q.x)-.62,abs(q.y)-1.74)))); ln=max(ln,ss(w,w*.4,abs(max(abs(q.x),abs(q.y))*.7071+(abs(q.x)+abs(q.y))*.35-.42))); }
        else if(uX<2.5){ for(int i=0;i<2;i++){ vec2 c=abs(i==0?q-vec2(0.,.95):q+vec2(0.,.95)); float s1=max(c.x,c.y)-.4,s2=(c.x+c.y)*.7071-.4; ln=max(ln,ss(w,w*.4,abs(min(s1,s2)))); ln=max(ln,ss(w,w*.4,abs(max(s1,s2)+.1))); } vec2 c=abs(q); ln=max(ln,ss(w,w*.4,abs((c.x+c.y)*.7071-.3))); }
        else if(uX<3.5){ float tr=ss(.1+.03*q.y,.05,abs(q.x+.06*sin(q.y*2.)))*step(-.1,q.y)*step(q.y,1.6); ln=max(ln,tr*(.55+.45*step(.3,fract(q.y*5.)))); vec2 c=q-vec2(0.,-.15); float ca=atan(c.y,c.x),cr=length(c); float lf=abs(sin(ca*3.5+.4)); ln=max(ln,ss(.5,.85,lf)*ss(.8,.72,cr)*step(.06,cr)*step(-.9,-c.y+.5*abs(c.x)-.4)); }
        else { float ry=.5+.5*sin(an*16.); ln=max(ln,ss(.28,.25,rr)); ln=max(ln,ss(w,w*.4,abs(rr-.36))); ln=max(ln,ss(.45,.6,ry)*ss(.78,.74,rr)*step(.44,rr)); ln=max(ln,ss(w,w*.4,abs(abs(q.y)-1.3-.14*abs(fract(q.x*2.4)-.5)*2.))); }
        alb=mix(alb,mix(vec3(.83,.6,.25),uCc,.25),clamp(ln,0.,1.)*.9); me=mix(me,.8,ln*.8); ro=mix(ro,.3,ln); }
      ro=clamp(ro+.12*(n1-.5),.06,1.);
    } else if(uMat==2){ // table top, by style uPr.z
      vec2 p=vO.xz; float st=uPr.z; float edge=max(abs(p.x)-uPr.w,abs(p.y)-uTile.y);
      if(st<1.5){ float pl=floor(p.y/7.5); vec3 q=vec3(p.x*.07+pl*13.7,p.y*.55,pl*3.3); float g=fbm(vec3(q.x*1.2,q.y+fbm(q*vec3(2.,.6,1.))*2.6,q.z)*vec3(1.4,2.6,1.)); float ri=.5+.5*sin(g*26.+p.y*.3); float fi=vn(vec3(p.x*1.1,p.y*16.,1.));
        alb=mix(uA,uBc,ri*.55+fi*.28+g*.15)*(.9+.16*h31(vec3(pl,3.,1.))); float gp=abs(fract(p.y/7.5)-.5); alb*=mix(.5,1.,ss(.5,.488,gp)); ro=.3+.16*fi;
      } else if(st<2.5){ float n=vn(vec3(p*9.,1.)),n2=vn(vec3(p*28.,2.)); alb=uA*(.8+.22*n+.18*n2)*(.92+.14*fbm(vec3(p*.12,4.))); ro=.95; N=normalize(N+vec3(n-.5,0.,n2-.5)*.35); sss=.12;
      } else if(st<3.5){ vec2 c=fract(p/9.)-.5, id=floor(p/9.); vec2 q=abs(c); float s1=max(q.x,q.y)-.3, s2=(q.x+q.y)*.70711-.3; float star=min(s1,s2), oct=max(s1,s2);
        float w=.016; float ln=max(max(ss(w,0.,abs(star)),ss(w,0.,abs(oct+.06))),max(ss(w,0.,abs(s1+.0)),ss(w,0.,abs(s2)))*step(star,.001)); ln=max(ln,ss(w,0.,abs(q.x-q.y))*step(0.,star)); ln=max(ln,ss(w*.9,0.,.5-max(q.x,q.y)));
        alb=mix(uA,uBc,step(star,0.)); alb=mix(alb,uCc,step(oct,-.06)); alb=mix(alb,uBc*1.02,step(length(c),.07)); alb*=.9+.18*h31(vec3(id,7.))*step(star,0.)+.06*vn(vec3(p*4.,1.));
        alb=mix(alb,vec3(.8,.6,.27),ln); me=ln*.85; ro=.2+.1*vn(vec3(p*3.,1.));
      } else if(st>4.5){ float bd=floor(p.y/6.); vec2 c=vec2(abs(fract(p.x/6.)-.5),abs(fract(p.y/6.)-.5)); float dm=c.x+c.y; float od=mod(bd,2.); vec3 k1=mix(uA,uCc,od); alb=mix(k1,uBc,step(dm,.36)); alb=mix(alb,mix(uCc,uA,od),step(dm,.24)); alb=mix(alb,vec3(.05,.04,.05),step(dm,.1)); alb=mix(alb,vec3(.06,.05,.05),step(.46,c.y)); float wv=sin(p.x*22.)*sin(p.y*22.); alb*=.86+.1*wv+.12*vn(vec3(p*3.,1.)); ro=.95; N=normalize(N+vec3(wv,0.,-wv)*.12); sss=.1;
      } else { float n=fbm(vec3(p*.09,2.)); float v=pow(1.-abs(sin((p.x+p.y*.6)*.07+n*9.)),14.)+.5*pow(1.-abs(sin((p.x*.5-p.y)*.11+n*12.)),22.); alb=mix(uA,uBc,clamp(v,0.,1.)*.75); alb*=.93+.1*n; ro=.14; }
      if(st>1.4&&st<2.6){ float st2=ss(.5,0.,abs(edge+2.6))*step(.4,fract((p.x+p.y)*.6)); alb=mix(alb,vec3(.8,.66,.36),st2*.55); }
    } else if(uMat==3){ // rail wood
      float g=fbm(vec3(vO.x*.12,vO.y*1.4,vO.z*.12)+fbm(vO*.2)*2.); alb=mix(uA,uBc,.5+.5*sin(g*22.)); ro=.32;
    } else if(uMat==4){ // skin: vE.x nail, vE.y palm side
      float n=fbm(vO*1.6),f=vn(vO*22.),cr=vn(vec3(vO.x*7.,vO.y*3.,vO.z*7.)); alb=uA*(.9+.16*n)*(.965+.07*f); alb=mix(alb,alb*vec3(1.1,.86,.8),vE.y*.45); alb=mix(alb,uBc,vE.x*.85); ro=mix(.5+.1*f,.2,vE.x); sss=.5; N=normalize(N+(vec3(f,cr,vn(vO*19.+4.))-.5)*.13*(1.-vE.x));
      if(uX>.5&&vON.y>-.2){ vec2 q=vO.xz-vec2(0.,-3.2); float r=length(q),an=atan(q.y,q.x); float pt=ss(.07,.03,abs(r-.45))+ss(.07,.03,abs(r-.62))+ss(.07,.03,abs(r-1.05-.22*abs(sin(an*4.))))+ss(.07,.03,abs(r-1.45-.28*abs(sin(an*6.))))+ss(.11,.07,length(vec2(r-1.95,(fract(an*1.9099)-.5)*1.05)))+ss(.3,.26,r); pt*=step(r,2.2)*step(.25,vON.y);
        float fz=-vO.z; pt+=step(6.4,fz)*(ss(.06,.03,abs(fract(fz*.55)-.5)*1.8)+ss(.05,.02,abs(fract(fz*.55+.12)-.5)*1.8)); pt+=step(abs(vO.z-.2),.5)*ss(.1,.05,abs(abs(vO.z-.2)-.3+.12*sin(vO.x*8.)));
        alb=mix(alb,vec3(.17,.035,.015),clamp(pt,0.,1.)*.78*(1.-vE.x)); }
    } else if(uMat==12){ // face. uPr: rough, smile, open, stubble; uTile: brow raise, brow tilt; uX: brow weight
      me=0.; sss=.55; float f=vn(vO*9.); alb=uA*(.94+.1*f); float front=ss(-2.,-4.5,vO.z); vec2 fp=vec2(abs(vO.x),vO.y);
      alb=mix(alb,uA*vec3(1.16,.78,.72),.4*ss(2.6,.4,length(fp-vec2(3.5,-2.3)))*front); alb=mix(alb,uA*vec3(1.12,.82,.76),.35*ss(1.6,.3,length(vO-vec3(0.,-2.1,-8.))));
      alb=mix(alb,uA*.45+uCc*.3,uPr.w*.6*ss(-2.4,-4.2,vO.y+.12*fp.x*fp.x-.35*fp.x)*step(-9.6,vO.y)*ss(2.5,-1.,vO.z)*(.75+.5*f));
      vec2 q=vO.xy-vec2(0.,-4.85); float sm=uPr.y,op=uPr.z; float cy=q.y-(q.x*q.x-1.1)*.17*sm; float w=2.05+.35*sm-.35*op; float tx=clamp(1.-abs(q.x)/w,0.,1.); float lh=.62*sqrt(tx)+op*.8*sqrt(tx);
      float lip=ss(lh+.06,lh-.06,abs(cy))*step(.001,tx)*front; alb=mix(alb,uBc,lip*.75); float inh=(.04+op*.85)*sqrt(tx); float inn=ss(inh+.05,inh-.05,abs(cy))*step(.02,tx)*front;
      vec3 mth=mix(vec3(.12,.02,.02),vec3(.8,.78,.72),ss(.0,.1,cy-inh*.35)*step(.25,op)); mth=mix(mth,vec3(.5,.14,.13),ss(.1,-.15,cy+inh*.45)*step(.3,op)); alb=mix(alb,mth,inn); ao*=mix(1.,.8,inn);
      float bx=fp.x-2.5; float by=vO.y-2.55-uTile.x-uTile.y*(fp.x-2.5)+.13*bx*bx; float bt=(.2+.2*uX)*(1.-.28*clamp(bx,-1.,2.)); float br=ss(bt,bt*.4,abs(by))*ss(1.95,1.5,abs(bx))*front; alb=mix(alb,uCc,br*(.75+.25*vn(vec3(vO.x*14.,vO.y*3.,1.)))); ro=mix(.52,.3,lip); ro=mix(ro,.8,br);
      alb*=mix(1.,.72,.6*ss(1.9,.9,length(fp-vec2(2.4,.35)))*front);
    } else if(uMat==13){ // eye. uTile: gaze; uX: lids closed
      vec3 e=normalize(vON); vec3 dir=normalize(vec3(uTile.x,uTile.y,-1.)); float d=acos(clamp(dot(e,dir),-1.,1.)); alb=vec3(.8,.77,.72); alb=mix(alb,uA*(.6+.9*ss(.16,.46,d)),ss(.5,.46,d)); alb=mix(alb,vec3(.008),ss(.22,.18,d)); alb*=mix(1.,.5,ss(.2,.75,e.y));
      // relaxed lids: the upper one rests on the top of the iris, the lower one just under it
      float up=mix(.44,-.5,uX),lo=mix(-.56,-.46,uX); alb*=mix(.6,1.,ss(up-.03,up-.32,e.y)); float lid=max(ss(up-.02,up+.02,e.y),ss(lo+.02,lo-.02,e.y)); alb=mix(alb,uBc*.86,lid);
      alb=mix(alb,uBc*.62,ss(.07,.0,abs(e.y-up-.26))*step(up,e.y)); float la=ss(.16,.04,abs(e.y-up)); alb=mix(alb,vec3(.03,.018,.014),la); alb=mix(alb,uBc*.7,ss(.06,.01,abs(e.y-lo))*.6); ro=mix(.06,.6,max(lid,la)); sss=.3*lid; em=0.; me=0.;
    } else if(uMat==14){ // hair, beard
      float s=vn(vec3(vO.x*5.,vO.y*1.6,vO.z*5.)),s2=vn(vec3(vO.x*16.,vO.y*3.,vO.z*16.)); alb=mix(uA,uBc,.5*s+.35*s2); ro=.62; N=normalize(N+(vec3(s2,vn(vO*vec3(13.,3.,13.)+5.),vn(vO*vec3(15.,3.,15.)+9.))-.5)*.55); sss=.1;
    } else if(uMat==15){ // head cloth: plain, checked, knitted by uX
      vec3 cb=uA; if(uX>.5&&uX<1.5){ float an=atan(vO.x,vO.z)*5.2; vec2 g=vec2(an,vO.y*.62); vec2 c=abs(fract(g)-.5); vec2 c2=abs(fract(g*2.)-.5); float ck=ss(.3,.24,max(c.x,c.y))*ss(.06,.12,min(c.x,c.y))+.55*ss(.2,.12,max(c2.x,c2.y))*step(.3,max(c.x,c.y)); cb=mix(uA,uBc,clamp(ck,0.,1.)*.6); } else if(uX>1.5){ float k=.5+.5*sin(vO.y*9.)*1.; float k2=sin(atan(vO.x,vO.z)*44.); cb=uA*(.72+.3*k+.14*k2); N=normalize(N+vec3(0.,cos(vO.y*9.)*.35,0.)); }
      if(uX>2.5){ vec2 g=vec2(atan(vO.x,vO.z)*1.5,vO.y*.26); vec2 id=floor(g), c=fract(g)-.5; float hh=h31(vec3(id,5.)); c+=vec2(hh-.5,fract(hh*7.)-.5)*.3; float r=length(c),an=atan(c.y,c.x); float pet=ss(.04,0.,r-(.22+.09*cos(an*5.+hh*6.)))*step(.18,hh); vec3 fc=hh<.55?uBc:vec3(.9,.78,.5); cb=mix(cb,fc,pet); cb=mix(cb,vec3(.95,.82,.4),ss(.07,.04,r)*step(.25,hh)); float lf=ss(.05,0.,length((c-vec2(.22,-.16))*vec2(1.,2.2))-.08)*step(.25,hh); cb=mix(cb,vec3(.12,.25,.1),lf); }
      float fo=fbm(vO*vec3(.35,.22,.35)); alb=cb*(.8+.34*fo); N=normalize(N+(vec3(vn(vO*.55),vn(vO*.55+9.),vn(vO*.55+21.))-.5)*.5); ro=.9; sss=.18;
    } else if(uMat==5){ // cloth
      float sx=mod(uX,2.); if(sx>.5) alb=mix(uA,uBc,step(.5,fract(atan(vO.z,vO.x)*3.2))); vec3 cb=alb; float w=sin(vO.x*15.)*sin(vO.z*15.+vO.y*15.); float fo=fbm(vO*vec3(.5,.5,.35)); alb=cb*(.84+.26*fo)*(.96+.05*w); ro=.92; N=normalize(N+(vec3(vn(vO*.7),vn(vO*.7+9.),vn(vO*.7+21.))-.5)*.26); sss=.15; if(uX>1.5&&uX<3.5&&vO.z<0.){ float px=abs(vO.x); alb*=mix(1.,.62,ss(.16,.05,abs(px-1.05))*step(vO.y,13.2)); float bt=length(vec2(vO.x,(fract(vO.y/3.4)-.5)*3.4)); float bm=ss(.42,.34,bt)*step(vO.y,12.5); alb=mix(alb,vec3(.75,.72,.65)*(.6+.4*ss(.1,.3,bt)),bm); ro=mix(ro,.3,bm); float co=vO.y-13.+.55*px; alb*=mix(1.,.55,ss(.3,.1,abs(co))*step(px,4.6)); alb=mix(alb,alb*1.18,ss(0.,.3,co)*step(px,5.)); }
      if(uX>3.5&&vO.z<1.){ float px=abs(vO.x); float vy=vO.y-uPr.z; float vw=1.1+max(0.,vy)*uPr.w; float open=ss(.25,-.25,px-vw)*step(0.,vy); float shirt=max(open,ss(22.,24.,vy)*ss(5.5,4.5,px)); alb=mix(alb,uBc*(.9+.12*fo),shirt); float tie=step(.01,uCc.r+uCc.g+uCc.b)*ss(.15,-.1,px-(.55+max(0.,22.-vy)*.035))*step(1.,vy)*step(vy,22.5); alb=mix(alb,uCc*(.85+.3*fo)*(1.+.25*step(.5,fract(vy*.4+vO.x*.4))),tie); alb*=mix(1.,.5,ss(.5,.1,abs(px-vw))*step(0.,vy)*step(vy,23.)); float bt=length(vec2(vO.x,(fract(vy/4.2)-.5)*4.2)); float bm=ss(.4,.3,bt)*step(vy,-.5)*step(-17.,vy); alb=mix(alb,vec3(.72,.58,.3),bm); me=mix(me,.8,bm); ro=mix(ro,.3,bm); }
    } else if(uMat==6){ // glove
      float st=vn(vO*12.); alb=mix(uA,uBc,.35*fbm(vO*2.)); if(uPr.z>.5){ float kn=.5+.5*sin(vO.x*9.)*cos(vO.z*9.+sin(vO.x*9.)); alb*=.72+.4*kn; N=normalize(N+vec3(cos(vO.x*9.),0.,sin(vO.z*9.))*.35); } else N=normalize(N+(vec3(st,vn(vO*13.+3.),vn(vO*11.+8.))-.5)*.18);
    } else if(uMat==7){ // glass
      float fr=pow(1.-max(dot(N,V),0.),3.); vec3 r=env(reflect(-V,N),.05); oC=vec4(aces(uA*.15+r*(.25+fr)),clamp(.1+fr*.7+dot(r,vec3(.12)),0.,.9)); oC.rgb=pow(oC.rgb,vec3(.4545)); return;
    } else if(uMat==8){ // smoke / soft sprite, vE = corner
      float d=length(vE); float n=fbm(vec3(vE*1.6+uPr.xy,uT*.35+uPr.z)); float a=ss(1.,.0,d+n*.55-.2)*uAlpha; oC=vec4(uA,a); return;
    } else if(uMat==11){ // festive sprite: paper, glow, petal, star
      float d=length(vE),a=1.; vec3 c=uA; if(uX<.5){ a=step(max(abs(vE.x),abs(vE.y)*1.5),.95); c*=.8+.35*vE.y; } else if(uX<1.5){ a=pow(max(1.-d,0.),2.); c=mix(c,vec3(1.),a*.7); } else if(uX<2.5){ a=ss(1.,.9,length(vec2(vE.x*1.5,vE.y+.25*vE.x*vE.x))); c*=.75+.35*vE.y; } else { float an=atan(vE.x,vE.y); float r=mix(.4,.95,pow(abs(mod(an,1.2566)-.6283)/.6283,1.6)); a=ss(r+.1,r-.05,d); c=mix(c,vec3(1.),.4*(1.-d)); }
      oC=vec4(c,a*uAlpha); return;
    } else if(uMat==9){ // glow marker
      float p=.55+.45*sin(uT*5.); oC=vec4(uA*(1.+p*.5),uAlpha*(.35+.4*p)); return;
    } else if(uMat==16){ // emissive (lamp bulb, sconce glass)
      oC=vec4(pow(aces(uA*uGlow),vec3(.4545)),1.); return;
    } else if(uMat==18){ // soft contact blob on the floor or table, vE = corner
      float d=length(vE); oC=vec4(0.,0.,0.,pow(ss(1.,0.,d),1.6)*uAlpha); return;
    } else if(uMat==17){ // chathab: uX 1 felt inset with medallion, 2 woven rush seat, 3 worn table wood
      vec2 p=vO.xz;
      if(uX<1.5){ float r=length(p),an=atan(p.y,p.x); float n=vn(vec3(p*7.,1.)),n2=vn(vec3(p*23.,2.)); alb=uA*(.82+.2*n+.14*n2)*(.9+.14*fbm(vec3(p*.09,4.)));
        float edge=max(abs(p.x),abs(p.y)); alb*=mix(1.,.62,ss(uPr.w-2.2,uPr.w,edge)); alb*=1.+.12*ss(uPr.w*.9,0.,r);
        float st=ss(.16,.04,abs(edge-(uPr.w-1.3)))*step(.45,fract((p.x+p.y)*.7)); alb=mix(alb,vec3(.75,.6,.32),st*.6);
        float sq=max(abs(p.x),abs(p.y)), dm=(abs(p.x)+abs(p.y))*.7071; float star=max(sq,dm);
        float ring=ss(.22,.05,abs(r-9.6))+ss(.14,.03,abs(r-8.6)); float sline=ss(.2,.05,abs(star-6.4)); float inner=step(star,6.4); float dot1=ss(1.3,1.1,r);
        float petals=ss(.55,.75,abs(sin(an*8.)))*step(r,8.1)*step(6.7,star); vec3 gold=vec3(.82,.6,.25);
        alb=mix(alb,uBc*(.85+.2*n),inner*.92); alb=mix(alb,gold*.8,petals*.45); alb=mix(alb,gold,clamp(ring+sline,0.,1.)); alb=mix(alb,gold,dot1);
        float gm=clamp(ring+sline+dot1,0.,1.); me=gm*.85; ro=mix(.96,.32,gm); N=normalize(N+vec3(n-.5,0.,n2-.5)*.28*(1.-gm)); sss=.12*(1.-gm);
      } else if(uX<2.5){ vec2 q=p*.9; float a1=sin(q.x*3.1)*.5+.5, a2=sin(q.y*3.1)*.5+.5; float wv=step(.5,fract(floor(q.x*.987)*.5+floor(q.y*.987)*.5)); float h=mix(a1,a2,wv); alb=uA*(.6+.5*h)*(.85+.2*vn(vec3(p*2.,3.))); ro=.8; N=normalize(N+vec3(cos(q.x*3.1)*(1.-wv),0.,cos(q.y*3.1)*wv)*.25);
      } else { vec3 q=vO*vec3(.09,.6,.5); float g=fbm(vec3(q.x+fbm(vO*.11)*2.4,q.y,q.z*.2)); float ri=.5+.5*sin(g*30.+vO.x*.4); alb=mix(uA,uBc,ri*.55+g*.3); float wear=ss(.6,.95,fbm(vO*.05+2.))*ss(-.5,.5,vON.y); alb=mix(alb,uBc*1.25,wear*.5); ro=.34-.1*wear; }
    } else if(uMat==19){ // playing card in the XY plane, face +Z. uPr.zw half size; uX kind+1 (0 = back both sides); uTile.x selected; uCc*uGlow verdict rim
      vec2 q=vO.xy, hs=uPr.zw; vec2 dq=abs(q)-hs+.42; if(length(max(dq,0.))-.42>0.) discard;
      vec2 uv=q/hs*.5+.5; float inner=min(hs.x-abs(q.x),hs.y-abs(q.y));
      if(vON.z>.5&&uX>.5){ vec3 t=texture(uTex,vec2((uX-1.+uv.x)*.25,1.-uv.y)).rgb; alb=pow(t,vec3(2.2)); ro=.5; sss=.05; }
      else if(abs(vON.z)>.5){ vec2 p=q; vec3 navy=vec3(.012,.022,.06), gold=vec3(.62,.42,.16); float n=vn(vec3(p*5.,3.)); alb=navy*(.85+.3*n);
        float b1=ss(.09,.03,abs(inner-.42)), b2=ss(.06,.02,abs(inner-.72)); vec2 g=p*1.25; vec2 c=abs(fract(g+.5)-.5); float lat=ss(.07,.02,abs(c.x+c.y-.5))*step(.85,inner);
        float r=length(p), an=atan(p.y,p.x); float med=ss(.1,.03,abs(r-1.55))+ss(.08,.02,abs(r-1.2))+ss(.5,.42,r)+ss(.3,.55,abs(sin(an*8.)))*step(r,1.15)*step(.62,r); float bg=step(r,1.75)*step(.85,inner);
        alb=mix(alb,navy*1.6,bg*.6); alb=mix(alb,vec3(.95,.9,.8)*.85,ss(.03,-.02,inner-.3)); float gm=clamp(b1+b2*.8+lat*.55*(1.-bg)+med*bg,0.,1.); alb=mix(alb,gold,gm); me=gm*.75; ro=mix(.6,.3,gm); }
      else { alb=vec3(.86,.8,.66); ro=.7; }
      float glow=ss(1.1,0.,inner); em=uGlow*glow*1.6; emc=uCc; if(uTile.x>.5){ em+=ss(.6,0.,inner)*(.9+.3*sin(uT*6.)); emc=uGlow>.01?uCc:vec3(1.,.72,.25); }
    } else if(uMat==20){ // coloured soft glow pad, vE = corner
      float d=length(vE); oC=vec4(uA,ss(1.,.45,d)*uAlpha); return;
    } else if(uMat==10){ // ember tip: hot for low z
      float hot=ss(.25,-.05,vO.y-uPr.z); alb=mix(uA,vec3(.1),hot); em=hot*uGlow*3.; ro=.9; if(vO.y>uPr.w) alb=vec3(.78,.5,.2);
    }

    alb=mix(alb,uTn.rgb,uTn.a);
    vec3 L=uLamp-vP; float ld=length(L); L/=ld; float cone=ss(.3,.72,dot(-L,uLampDir)); float att=cone*6200./(ld*ld+300.); float sh=shadow();
    vec3 H=normalize(L+V); float nl=max(dot(N,L),0.),nv=max(dot(N,V),.001),nh=max(dot(N,H),0.),vh=max(dot(V,H),0.);
    vec3 F0=mix(vec3(.045),alb,me); float a=ro*ro,a2=a*a; float d=nh*nh*(a2-1.)+1.; float D=a2/(3.1416*d*d); float k=(ro+1.)*(ro+1.)/8.; float g=nl/(nl*(1.-k)+k)*nv/(nv*(1.-k)+k); vec3 F=F0+(1.-F0)*pow(1.-vh,5.);
    vec3 spec=D*g*F/(4.*nl*nv+.001); float wrap=clamp((dot(N,L)+sss)/(1.+sss),0.,1.); vec3 dif=(1.-F)*(1.-me)*alb/3.1416; vec3 scat=sss*alb*vec3(.5,.13,.07)*clamp(wrap-nl,0.,1.)*.9;
    vec3 lc=uLC*att; vec3 c=(dif*wrap+scat+spec*nl)*lc*sh;
    vec3 fl=normalize(vec3(-.6,.5,.55)); c+=alb*(1.-me)*vec3(.2,.25,.34)*max(dot(N,fl),0.)*.32; c+=alb*(1.-me)*vec3(.2,.16,.12)*pow(nv,1.5)*.42*uAmb;
    vec3 hemi=mix(vec3(.075,.05,.035),vec3(.2,.165,.13),N.y*.5+.5); c+=alb*(1.-me)*hemi*uAmb*ao;
    vec3 R=reflect(-V,N); vec3 Fe=F0+(max(vec3(1.-ro),F0)-F0)*pow(1.-nv,5.); c+=env(R,ro)*mix(vec3(1.),uAmb,.6)*Fe*(1.-ro*.55)*ao*mix(.5,1.,sh);
    vec3 RL=normalize(vec3(.35,.5,-.8)); float rim=pow(1.-nv,3.)*max(dot(N,RL)+.25,0.); c+=alb*(1.-me*.5)*vec3(1.,.62,.32)*rim*.55*uAmb;
    c*=ao; c+=emc*em; c+=uGlow*uA*.35*float(uMat==1)*pow(1.-nv,2.);
    float fog=ss(170.,280.,length(vP.xz)); c=mix(c,vec3(.016,.011,.009),fog);
    vec2 sc=gl_FragCoord.xy/uRes-.5; float vg=1.-.42*ss(.18,.62,dot(sc,sc)*1.6);
    oC=vec4(pow(aces(c*1.12),vec3(.4545))*vg,al); }`;
  const SVS = `#version 300 es
  precision highp float; layout(location=0) in vec3 aP; layout(location=2) in vec4 aJ; layout(location=3) in vec4 aW; uniform mat4 uM,uLVP; uniform bool uSkin; uniform mat4 uB[18];
  void main(){ vec4 p=vec4(aP,1.); if(uSkin) p=(uB[int(aJ.x)]*aW.x+uB[int(aJ.y)]*aW.y+uB[int(aJ.z)]*aW.z+uB[int(aJ.w)]*aW.w)*p; gl_Position=uLVP*uM*p; }`;
  const SFS = `#version 300 es
  precision mediump float; void main(){}`;
  const BVS = `#version 300 es
  precision highp float; out vec2 v; void main(){ v=vec2(gl_VertexID&1,gl_VertexID>>1)*4.-1.; gl_Position=vec4(v,.9999,1.); }`;
  // The place around the table, ray traced: one room or an open terrace.
  const BFS = `#version 300 es
  precision highp float; in vec2 v; out vec4 oC; uniform float uAsp,uT,uTan; uniform vec2 uRes; uniform int uRoom; uniform vec3 uCam,uR,uU,uF;
  float h(vec2 p){p=mod(p,vec2(997.,991.));return fract(sin(dot(p,vec2(41.3,289.1)))*4375.85);}
  float n(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(h(i),h(i+vec2(1,0)),f.x),mix(h(i+vec2(0,1)),h(i+vec2(1,1)),f.x),f.y);}
  float lo(float a,float b,float x){return 1.-smoothstep(a,b,x);}
  void main(){ vec3 d=normalize(uF+uR*v.x*uTan*uAsp+uU*v.y*uTan), c=vec3(0.), o=uCam; bool ins=uRoom==0||uRoom==4; float fl=-74.;
    vec3 B=ins?vec3(165.,150.,160.):vec3(170.,9000.,150.); vec3 sd=vec3(d.x<0.?-1.:1.,d.y<0.?-1.:1.,d.z<0.?-1.:1.); vec3 wall=vec3(B.x*sd.x,d.y<0.?fl:B.y,B.z*sd.z);
    vec3 dd=sd*max(abs(d),vec3(1e-4)); vec3 tt=(wall-o)/dd; float t=min(tt.x,min(tt.y,tt.z)); vec3 p=o+d*t; bool hz=tt.y<=tt.x&&tt.y<=tt.z; bool ground=hz&&d.y<0.; bool top=hz&&d.y>0.; float s=tt.x<tt.z?p.z:p.x; float pool=1./(1.+dot(p.xz,p.xz)*.00012);
    if(uRoom==0){
      if(ground){ vec2 q=fract(p.xz/17.)-.5, id=floor(p.xz/17.); float k=mod(id.x+id.y,2.); c=mix(vec3(.085,.04,.022),vec3(.16,.115,.075),k); float m=abs(q.x)+abs(q.y); c=mix(c,vec3(.03,.07,.08),lo(.0,.03,abs(m-.34))); c*=.8+.25*n(p.xz*.3); c*=.1+1.3/(1.+dot(p.xz,p.xz)*.00032); }
      else if(top){ float bm=lo(.0,.04,abs(fract(p.x/46.)-.5)-.38); c=mix(vec3(.05,.03,.018),vec3(.12,.065,.03)*(.8+.3*n(p.xz*.2)),bm)*(.35+1.4*pool); }
      else { p.y=(p.y+74.)*.72-40.; c=vec3(.15,.085,.045)*(.75+.35*n(vec2(s,p.y)*.07)); float w=lo(8.,8.6,p.y); float pl=abs(fract(s/13.)-.5); c=mix(c,vec3(.05,.022,.011)*(1.+.6*smoothstep(.46,.49,pl)),w); c=mix(c,vec3(.3,.18,.07),lo(.6,1.2,abs(p.y-9.4)));
        float cell=floor(s/62.+.5), a=s-cell*62.; vec2 q=vec2(abs(a),p.y-42.); float ar=q.y>0.?length(q)-17.:q.x-17.; ar=max(ar,16.-p.y); vec3 gc=mix(vec3(.55,.28,.08),vec3(.2,.09,.03),smoothstep(-10.,26.,q.y))*.9; float sh=abs(fract((p.y-18.)/14.)-.5); gc=mix(gc,vec3(.03,.014,.008),lo(.05,.08,sh)); float hb=h(vec2(floor(a/4.6)+cell*7.,floor((p.y-18.)/14.))); vec3 bt=hb<.4?vec3(.5,.2,.06):hb<.7?vec3(.5,.45,.36):vec3(.08,.3,.28); float bx=abs(fract(a/4.6)-.5); float by=fract((p.y-18.)/14.); gc=mix(gc,bt*.6,step(bx,.2+.18*smoothstep(.06,.2,by)-.14*smoothstep(.28,.42,by))*step(.06,by)*step(by,.3+.16*hb)*step(.12,hb)); c=mix(c,gc,lo(-.5,.5,ar)); c=mix(c,vec3(.32,.19,.08),lo(.5,1.2,abs(ar-1.2))); c*=.5+.35*pool; float sa=a-31.*sign(a); vec2 sq=vec2(sa,p.y-50.); float d2=dot(sq,sq); c+=vec3(1.,.6,.28)*(.55*exp(-d2*.004)+.12*exp(-d2*.0006))*step(16.,p.y); c=mix(c,vec3(1.,.86,.62)*1.6,lo(1.6,2.2,length(vec2(sa*.8,p.y-50.)))); c=mix(c,vec3(.45,.3,.12),lo(.5,.9,abs(length(vec2(sa,p.y-50.))-3.))*step(p.y,50.)); }
    } else if(uRoom==4){
      if(ground){ vec2 q=fract(p.xz/22.)-.5; float m=max(abs(q.x),abs(q.y)); c=mix(vec3(.16,.015,.02),vec3(.42,.28,.08),clamp(lo(.0,.025,abs(m-.42))+lo(.0,.03,abs(abs(q.x)+abs(q.y)-.4)),0.,1.)*.7); c*=.25+pool; }
      else if(top) c=vec3(.03,.012,.01);
      else { float f=sin(s*.55+sin(s*.11)*2.); c=max(vec3(.2,.016,.022)*(.45+.4*f+.3*n(vec2(s*.4,p.y*.02))),vec3(0.)); c=mix(c,vec3(.45,.3,.09),lo(.8,1.6,abs(p.y-64.+5.*abs(sin(s*.07))))); float a=abs(s-floor(s/70.+.5)*70.); float co=lo(5.5,6.2,a); c=mix(c,vec3(.36,.3,.22)*(.6+.5*sqrt(max(0.,1.-a*a/40.)))*(.85+.15*sin(a*3.)),co); c=mix(c,vec3(.5,.34,.1),co*lo(1.5,2.2,abs(p.y-58.))); c*=.5+.4*pool; }
    } else if(ground){
      if(uRoom==3){ c=mix(vec3(.05,.13,.025),vec3(.13,.25,.06),n(p.xz*.35))*(.7+.5*n(p.xz*2.)); } else { vec2 q=abs(fract(p.xz/vec2(uRoom==2?9.:26.,26.))-.5); c=uRoom==2?vec3(.2,.1,.05)*(.7+.4*h(vec2(floor(p.x/9.),3.))):vec3(.06,.062,.075); c*=mix(1.,.55,max(smoothstep(.47,.49,q.x),uRoom==2?0.:smoothstep(.47,.49,q.y))); c*=.85+.2*n(p.xz*.2); } c*=.35+.8*pool;
    } else {
      float el=d.y, az=atan(d.x,-d.z); float ph=uRoom==2?-4.:uRoom==1?2.:26.; vec3 w=o+d*min(tt.x,tt.z);
      if(uRoom==1){ c=mix(vec3(.03,.045,.1),vec3(.006,.01,.035),smoothstep(-.1,.6,el)); vec2 g2=vec2(az,el)*34.; float st=h(floor(g2)); c+=vec3(.8,.85,1.)*step(.955,st)*lo(.0,.3,length(fract(g2)-.5))*(.5+.5*sin(uT*1.4+st*90.))*step(.12,el); float m=length(vec2(az-.55,el-.3)); c+=vec3(.95,.93,.8)*lo(.07,.078,m)+vec3(.2,.22,.3)*exp(-m*6.);
        float bi=floor(az*9.); float bh=-.12+.26*h(vec2(bi,3.)); vec2 wq=vec2(fract(az*9.)*7.,el*70.); float wn=step(.62,h(floor(wq)+bi*13.))*step(.25,fract(wq.x))*step(.3,fract(wq.y)); c=mix(c,vec3(.018,.02,.032)+vec3(.75,.5,.2)*wn*.55,step(el,bh)); }
      else if(uRoom==2){ c=mix(vec3(.85,.34,.1),vec3(.16,.09,.24),smoothstep(-.02,.55,el)); float m=length(vec2(az+.25,el-.1)); c+=vec3(1.,.6,.2)*lo(.1,.115,m)+vec3(.55,.22,.05)*exp(-m*3.5); c=mix(c,vec3(.08,.035,.03),step(el,.035+.02*n(vec2(az*40.,1.)))); if(el<-.005){ float wv=sin(el*900./(.2-el)+sin(az*30.+uT)*2.); c=mix(vec3(.4,.17,.09),vec3(.12,.07,.12),clamp(-el*2.2,0.,1.))+.1*step(.55,wv)+vec3(.8,.4,.1)*exp(-abs(az+.25)*9.)*(.3+.3*wv); } }
      else c=mix(vec3(.55,.72,.7),vec3(.25,.45,.6),smoothstep(0.,.7,el));
      if(w.y<ph){ float u=tt.x<tt.z?w.z:w.x; if(uRoom==1){ vec2 q=vec2(u/14.+.5*mod(floor((w.y+40.)/5.),2.),(w.y+40.)/5.); vec2 f=abs(fract(q)-.5); c=vec3(.14,.075,.05)*(.7+.5*h(floor(q)))*mix(1.,.5,max(smoothstep(.45,.48,f.x),smoothstep(.4,.46,f.y)))*.7; }
        else if(uRoom==2){ float po=abs(fract(u/10.)-.5); if(po<.07||abs(w.y+6.)<1.6) c=vec3(.1,.05,.028); }
        else { float lf=n(vec2(u,w.y)*.5)+.6*n(vec2(u,w.y)*1.3); c=mix(vec3(.02,.07,.015),vec3(.1,.22,.05),lf*.7); float fw=h(floor(vec2(u,w.y)/3.)); c=mix(c,fw>.97?vec3(.7,.1,.2):vec3(.8,.6,.2),step(.94,fw)*lo(.3,.42,length(fract(vec2(u,w.y)/3.)-.5))); if(w.y>ph-1.) c*=.8; } } }
    vec2 q=v*vec2(uAsp,1.)+vec2(uF.x*1.5,0.); if(uRoom==0||uRoom==1) for(int i=0;i<9;i++){ float f=float(i); vec2 u=vec2(h(vec2(f,1.))*2.-1.,.35+.7*h(vec2(f,2.)))*vec2(max(uAsp,.8)*1.15,1.); float r=.03+.05*h(vec2(f,3.)); float l=length(q-u); c+=vec3(1.,.6,.25)*lo(r*.8,r,l)*.022*(.8+.2*sin(uT*.6+f*2.)); }
    vec2 sc=gl_FragCoord.xy/uRes-.5; c*=1.-.5*smoothstep(.18,.62,dot(sc,sc)*1.6);
    oC=vec4(pow(max(c,vec3(0.))*.8,vec3(.62)),1.); }`;

  function Renderer(canvas) {
    const gl = canvas.getContext('webgl2', { antialias: true, alpha: false, powerPreference: 'default' });
    if (!gl) return null;
    const prog = (v, f) => {
      const p = gl.createProgram();
      for (const [t, s] of [[gl.VERTEX_SHADER, v], [gl.FRAGMENT_SHADER, f]]) {
        const sh = gl.createShader(t); gl.shaderSource(sh, s); gl.compileShader(sh);
        if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh));
        gl.attachShader(p, sh);
      }
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p));
      const cache = {};
      return { p, u: (n) => (n in cache ? cache[n] : (cache[n] = gl.getUniformLocation(p, n))) };
    };
    const main = prog(VS, FS), shp = prog(SVS, SFS), bg = prog(BVS, BFS);
    const SH = 2048, shTex = gl.createTexture(), fbo = gl.createFramebuffer();
    gl.bindTexture(gl.TEXTURE_2D, shTex);
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.DEPTH_COMPONENT24, SH, SH, 0, gl.DEPTH_COMPONENT, gl.UNSIGNED_INT, null);
    for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_COMPARE_MODE, gl.COMPARE_REF_TO_TEXTURE], [gl.TEXTURE_COMPARE_FUNC, gl.LEQUAL], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
    gl.bindFramebuffer(gl.FRAMEBUFFER, fbo);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.DEPTH_ATTACHMENT, gl.TEXTURE_2D, shTex, 0);
    gl.drawBuffers([gl.NONE]); gl.readBuffer(gl.NONE);
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    const emptyVao = gl.createVertexArray();
    let tex1 = null;
    /** One RGBA texture (the card atlas) on unit 1, re-uploaded from a canvas. */
    const texture = (src) => {
      if (!tex1) tex1 = gl.createTexture();
      gl.bindTexture(gl.TEXTURE_2D, tex1); gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, src); gl.generateMipmap(gl.TEXTURE_2D);
      gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
      for (const k of [gl.TEXTURE_WRAP_S, gl.TEXTURE_WRAP_T]) gl.texParameteri(gl.TEXTURE_2D, k, gl.CLAMP_TO_EDGE);
      const an = gl.getExtension('EXT_texture_filter_anisotropic'); if (an) gl.texParameterf(gl.TEXTURE_2D, an.TEXTURE_MAX_ANISOTROPY_EXT, 4);
      gl.bindTexture(gl.TEXTURE_2D, null);
    };

    const mesh = (g) => {
      const vao = gl.createVertexArray(); gl.bindVertexArray(vao);
      const buf = (loc, arr, n) => {
        const b = gl.createBuffer(); gl.bindBuffer(gl.ARRAY_BUFFER, b); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(arr), gl.STATIC_DRAW);
        gl.enableVertexAttribArray(loc); gl.vertexAttribPointer(loc, n, gl.FLOAT, false, 0, 0);
      };
      buf(0, g.pos, 3); buf(1, g.nrm, 3);
      if (g.joint) { buf(2, g.joint, 4); buf(3, g.weight, 4); }
      if (g.extra) buf(4, g.extra, 2);
      const ib = gl.createBuffer(); gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, ib);
      gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, new Uint32Array(g.idx), gl.STATIC_DRAW);
      gl.bindVertexArray(null);
      return { vao, n: g.idx.length };
    };

    const LAMP = [2, 96, -6], LDIR = M.norm([-0.02, -1, 0.06]);
    const lvp = M.mm(M.persp(1.75, 1, 30, 200), M.look(LAMP, M.add(LAMP, LDIR), [0, 0, -1]));
    let items = [], blend = [], shadowEvery = 1, tick = 0;
    const draw = (m, opt) => { (opt.blend ? blend : items).push([m, opt]); };
    const set = (pr, o) => {
      gl.uniformMatrix4fv(pr.u('uM'), false, o.m);
      gl.uniform1i(pr.u('uSkin'), o.bones ? 1 : 0);
      if (o.bones) gl.uniformMatrix4fv(pr.u('uB'), false, o.bones);
    };
    const NO_TINT = [0, 0, 0, 0];
    const mat = (o) => {
      gl.uniform1i(main.u('uMat'), o.mat || 0);
      gl.uniform3fv(main.u('uA'), o.a || [1, 1, 1]); gl.uniform3fv(main.u('uBc'), o.b || [0, 0, 0]); gl.uniform3fv(main.u('uCc'), o.c || [0, 0, 0]);
      gl.uniform4fv(main.u('uPr'), o.pr || [0.5, 0, 0, 0]); gl.uniform2fv(main.u('uTile'), o.tile || [0, 0]);
      gl.uniform1f(main.u('uAlpha'), o.alpha == null ? 1 : o.alpha); gl.uniform4fv(main.u('uTn'), o.tn || NO_TINT); gl.uniform1f(main.u('uGlow'), o.glow || 0); gl.uniform1f(main.u('uX'), o.x || 0);
    };
    function frame(vp, cam, time, asp, room, view) {
      // shadow pass
      if (tick++ % shadowEvery === 0) {
      gl.bindFramebuffer(gl.FRAMEBUFFER, fbo); gl.viewport(0, 0, SH, SH); gl.clear(gl.DEPTH_BUFFER_BIT);
      gl.enable(gl.DEPTH_TEST); gl.disable(gl.BLEND); gl.depthMask(true);
      gl.useProgram(shp.p); gl.uniformMatrix4fv(shp.u('uLVP'), false, lvp);
      gl.enable(gl.POLYGON_OFFSET_FILL); gl.polygonOffset(1.5, 3);
      for (const [m, o] of items) if (!o.noShadow) { set(shp, o); gl.bindVertexArray(m.vao); gl.drawElements(gl.TRIANGLES, m.n, gl.UNSIGNED_INT, 0); }
      gl.disable(gl.POLYGON_OFFSET_FILL);
      }
      // main pass
      gl.bindFramebuffer(gl.FRAMEBUFFER, null); gl.viewport(0, 0, canvas.width, canvas.height);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.depthMask(false); gl.useProgram(bg.p); gl.uniform1f(bg.u('uAsp'), asp); gl.uniform1f(bg.u('uT'), time); gl.uniform1i(bg.u('uRoom'), room.id); gl.uniform2f(bg.u('uRes'), canvas.width, canvas.height); gl.uniform1f(bg.u('uTan'), view.tan); gl.uniform3fv(bg.u('uCam'), cam); gl.uniform3fv(bg.u('uR'), view.r); gl.uniform3fv(bg.u('uU'), view.u); gl.uniform3fv(bg.u('uF'), view.f); gl.bindVertexArray(emptyVao); gl.drawArrays(gl.TRIANGLES, 0, 3); gl.depthMask(true);
      gl.useProgram(main.p);
      gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, tex1); gl.uniform1i(main.u('uTex'), 1); gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, shTex); gl.uniform1i(main.u('uSh'), 0);
      gl.uniformMatrix4fv(main.u('uVP'), false, vp); gl.uniformMatrix4fv(main.u('uLVP'), false, lvp);
      gl.uniform3fv(main.u('uCam'), cam); gl.uniform3fv(main.u('uLamp'), LAMP); gl.uniform3fv(main.u('uLampDir'), LDIR);
      gl.uniform1f(main.u('uT'), time); gl.uniform1f(main.u('uShadowOn'), 1); gl.uniform3fv(main.u('uLC'), room.lamp); gl.uniform2f(main.u('uRes'), canvas.width, canvas.height); gl.uniform3fv(main.u('uAmb'), room.amb);
      for (const [m, o] of items) { set(main, o); mat(o); gl.bindVertexArray(m.vao); gl.drawElements(gl.TRIANGLES, m.n, gl.UNSIGNED_INT, 0); }
      gl.enable(gl.BLEND); gl.blendFunc(gl.SRC_ALPHA, gl.ONE_MINUS_SRC_ALPHA); gl.depthMask(false);
      for (const [m, o] of blend) { set(main, o); mat(o); gl.bindVertexArray(m.vao); gl.drawElements(gl.TRIANGLES, m.n, gl.UNSIGNED_INT, 0); }
      gl.depthMask(true); gl.disable(gl.BLEND); gl.bindVertexArray(null);
      items = []; blend = [];
    }
    return { gl, mesh, draw, frame, texture, discard: () => { items = []; blend = []; }, shadows: (n) => { shadowEvery = n; }, LAMP };
  }
  window.DominoGL = { M, Q, G, Renderer };
})();
