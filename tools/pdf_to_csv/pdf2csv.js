process.argv=[process.argv[0],'x',process.argv[2],'999',process.argv[3]];
const out=process.argv[4];
require('./pdfx3.js');
const rows=[];
for(const items of global.ITEMS){
  const g=items.filter(i=>i.y>300);
  // anchors: digit glyphs at x<240
  const anchorYs=[];
  for(const i of g){ if(i.x<240 && /[0-9]/.test(i.str)){ const y=Math.round(i.y); if(!anchorYs.some(a=>Math.abs(a-y)<10)) anchorYs.push(y);} }
  anchorYs.sort((a,b)=>a-b);
  for(const ay of anchorYs){
    const cell={num:[],date:[],type:[],note:[],amt:[]};
    for(const i of g){
      if((i.y<ay-35||i.y>ay+110)) continue;
      // nearest anchor must be this one
      const near=anchorYs.filter(a=>a-35<=i.y).pop();
      if(near!==ay) continue;
      if(/[()৳]/.test(i.str)) continue;
      const c=i.x<240?'num':i.x<530?'date':i.x<925?'type':i.x<2150?'note':'amt';
      cell[c].push(i);
    }
    const txt=a=>{a.sort((p,q)=>Math.abs(p.y-q.y)>10?p.y-q.y:p.x-q.x);let s='',ly=null;for(const i of a){if(ly!==null&&Math.abs(i.y-ly)>10&&!s.endsWith(' '))s+=' ';s+=i.str;ly=i.y;}return s.replace(/ﬁ/g,'fi').replace(/ﬂ/g,'fl').replace(/\s+/g,' ').trim();};
    rows.push({num:txt(cell.num),date:txt(cell.date),type:txt(cell.type),note:txt(cell.note),amt:txt(cell.amt).replace(/\s/g,'')});
  }
}
const q=v=>/[",\n]/.test(v)?'"'+v.replace(/"/g,'""')+'"':v;
let cr=0,dr=0,bad=[];
const lines=['date,time,type,category,note,amount'];
for(const r of rows){const a=parseFloat(r.amt); if(!/^\d\d\/\d\d\/\d{4}$/.test(r.date)||isNaN(a)){bad.push(r);continue;}
  if(a<0)dr+=-a;else cr+=a;
  lines.push([r.date,'',a<0?'debit':'credit',q(r.type||'অন্যান্য'),q(r.note),a.toFixed(2)].join(','));}
require('fs').writeFileSync(out,'\uFEFF'+lines.join('\n')+'\n');
console.log('rows',rows.length,'ok',lines.length-1,'credit',cr,'debit',dr,'balance',cr-dr);
console.log('bad',JSON.stringify(bad.slice(0,10)));
const nums=rows.map(r=>parseInt(r.num)).filter(n=>!isNaN(n));const miss=[];for(let k=1;k<=Math.max(...nums);k++)if(!nums.includes(k))miss.push(k);console.log('missing numbers',miss.slice(0,20));
