const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const fs = require('node:fs');
const path = require('node:path');
const html = fs.readFileSync(path.join(__dirname,'website/app.html'),'utf8');
const source = fs.readFileSync(path.join(__dirname,'website/app.js'),'utf8');
function setup(){
  const all = Object.fromEntries([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>[m[1],{textContent:'',hidden:false,disabled:false,children:[],append(v){this.children.push(v)},setAttribute(k,v){this[k]=v}}]));
  Object.assign(all.amount,{value:'2',validity:{valid:true}});
  Object.defineProperty(all.amount,'valueAsNumber',{get(){return Number(this.value)}});
  const tabs = [...html.matchAll(/data-tab="([^"]+)"/g)].map(m=>({dataset:{tab:m[1]},setAttribute(k,v){this[k]=v}}));
  let resets = 0;
  vm.runInNewContext(source,{document:{getElementById:id=>all[id],querySelectorAll:()=>tabs,createElement:()=>({textContent:''})},location:{reload(){resets++}}});
  return {all,tabs,resetCount:()=>resets,set(value,valid=true){all.amount.value=value;all.amount.validity.valid=valid;all.amount.oninput()},review(){all.preview.onclick()},confirm(){all.confirm.onclick()}};
}
test('initial Pay tab is active',()=>{const {all,tabs}=setup();assert.equal(all.pay.hidden,false);assert.equal(all.vault.hidden,true);assert.equal(tabs[0]['aria-pressed'],'true')});
test('review does not transfer balance',()=>{const d=setup();d.review();assert.equal(d.all.confirm.hidden,false);assert.match(d.all.review.textContent,/2\.00 Demo Credits/);assert.equal(d.all.activity.children.length,0)});
test('confirmation updates balance and activity',()=>{const d=setup();d.review();d.confirm();assert.equal(d.all.spend.textContent,'98.00');assert.equal(d.all.total.textContent,'598.00 Demo Credits');assert.equal(d.all.activity.children.length,1);assert.match(d.all.result.textContent,/No real funds moved/)});
test('editing amount cancels review',()=>{const d=setup();d.review();d.set('3');assert.equal(d.all.confirm.hidden,true);d.confirm();assert.equal(d.all.activity.children.length,0)});
test('invalid formats or values are rejected',()=>{const d=setup();for(const [v,valid] of [['',false],['0',false],['5.01',false],['-1',false],['0.001',false],['2e0',true]]){d.set(v,valid);d.review();assert.equal(d.all.confirm.hidden,true);assert.match(d.all.review.textContent,/Enter 0\.01 to 5\.00 Demo Credits/)}});
test('two payments of five consume session allowance',()=>{const d=setup();d.set('5');d.review();d.confirm();d.review();d.confirm();assert.equal(d.all.total.textContent,'590.00 Demo Credits');d.set('0.01');d.review();assert.equal(d.all.confirm.hidden,true);assert.match(d.all.review.textContent,/0\.00 Demo Credits/)});
test('repeated confirmation does not duplicate payment',()=>{const d=setup();d.review();d.confirm();d.confirm();assert.equal(d.all.activity.children.length,1)});
test('navigation cancels review and changes active section',()=>{const d=setup();d.review();d.tabs[1].onclick();assert.equal(d.all.confirm.hidden,true);assert.equal(d.all.vault.hidden,false);assert.equal(d.all.pay.hidden,true)});
test('vote disables button and reports demo-only feedback',()=>{const d=setup();d.tabs[2].onclick();d.all.vote.onclick();assert.equal(d.all.vote.disabled,true);assert.match(d.all.voteResult.textContent,/Demo vote recorded/)});
test('reset requests page reload',()=>{const d=setup();d.all.reset.onclick();assert.equal(d.resetCount(),1)});
test('website remains ticker-neutral',()=>{const website=path.join(__dirname,'website');for(const f of fs.readdirSync(website)){if(/\.(html|js|css|svg)$/i.test(f))assert.doesNotMatch(fs.readFileSync(path.join(website,f),'utf8'),/\b(?:NUVA|NUVRTH)\b/i,f)}});
