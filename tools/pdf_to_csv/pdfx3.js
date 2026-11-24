const fs=require('fs'),zlib=require('zlib');
const buf=fs.readFileSync(process.argv[2]);const s=buf.toString('latin1');
// objects
const objs={};const ore=/(\d+) 0 obj/g;let m;
while((m=ore.exec(s))){const st=m.index;const en=s.indexOf('endobj',st);objs[m[1]]={st,en,txt:s.slice(st,Math.min(en,st+600))};}
function streamOf(id){const o=objs[id];const t=s.slice(o.st,o.en);const i=t.indexOf('stream');if(i<0)return null;let a=o.st+i+6;if(s[a]=='\r')a++;if(s[a]=='\n')a++;const b=s.indexOf('endstream',a);let d=buf.slice(a,b);if(/FlateDecode/.test(t.slice(0,i)))try{d=zlib.inflateSync(d)}catch(e){try{d=zlib.inflateSync(d.slice(0,d.length-1))}catch(e2){return null}}return d.toString('latin1');}
// fonts: find objects with /ToUnicode
const fonts={};
for(const id in objs){const t=objs[id].txt;const mm=/\/ToUnicode (\d+) 0 R/.exec(t);if(mm){const cm=streamOf(mm[1]);const map={};
 cm.replace(/beginbfchar([\s\S]*?)endbfchar/g,(_,b)=>{b.replace(/<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>/g,(_,a,c)=>{map[parseInt(a,16)]=String.fromCharCode(parseInt(c,16))})});
 cm.replace(/beginbfrange([\s\S]*?)endbfrange/g,(_,b)=>{b.replace(/<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>/g,(_,a,z,c)=>{for(let k=parseInt(a,16);k<=parseInt(z,16);k++)map[k]=String.fromCharCode(parseInt(c,16)+k-parseInt(a,16))})});
 fonts[id]=map;}}
// pages: find /Type /Page objects, resources fonts
const pages=[];
for(const id in objs){const t=s.slice(objs[id].st,objs[id].en);if(/\/Type\s*\/Page[^s]/.test(t)){const c=/\/Contents (\d+) 0 R/.exec(t);let res=t;const r=/\/Resources (\d+) 0 R/.exec(t);if(r)res=s.slice(objs[r[1]].st,objs[r[1]].en);
 const fm={};const fd=/\/Font\s*<<([^>]*)>>/.exec(res);if(fd)fd[1].replace(/\/(\w+) (\d+) 0 R/g,(_,n,i)=>{fm[n]=i});
 pages.push({id:+id,c:c&&c[1],fm});}}
pages.sort((a,b)=>a.id-b.id);
const maxp=parseInt(process.argv[3]||'2');let out=[];
pages.slice(0,maxp).forEach((p,pi)=>{const cs=streamOf(p.c);if(!cs)return;let cur=null,line=[],lines=[];let y=0;
 const tok=/\/(\w+) [\d.]+ Tf|([-\d.]+) ([-\d.]+) Td|<([0-9A-Fa-f]+)> Tj|\b1 0 0 1 ([-\d.]+) ([-\d.]+) cm|ET/g;let t,x=0,cmx=0,cmy=0;let items=[];
 while((t=tok.exec(cs))){if(t[1]){cur=fonts[p.fm[t[1]]]||{}}else if(t[5]!==undefined){cmx=+t[5];cmy=+t[6];x=0;y=0}else if(t[2]!==undefined){x+=+t[2];y+=+t[3]}else if(t[4]){let str='';for(let i=0;i<t[4].length;i+=2){const c=parseInt(t[4].substr(i,2),16);str+=(cur&&cur[c])||'?'}items.push({x:cmx+x,y:cmy-y,str})}}
 global.ITEMS=(global.ITEMS||[]).concat([items]);return;
 const rows={};items.forEach(it=>{const k=Math.round(it.y/4);(rows[k]=rows[k]||[]).push(it)});
 Object.keys(rows).map(Number).sort((a,b)=>a-b).forEach(k=>{const r=rows[k].sort((a,b)=>a.x-b.x);let l='',lx=-1e9;r.forEach(it=>{if(it.x-lx>40&&l)l+=' | ';else if(it.x-lx>14&&l)l+=' ';l+=it.str;lx=it.x});lines.push(l)});
 out.push('== page '+(pi+1)+'\n'+lines.join('\n'))});
module.exports=1;0&&console.log('pages',pages.length,'fonts',Object.keys(fonts).length);0&&console.log(out.join('\n'));
