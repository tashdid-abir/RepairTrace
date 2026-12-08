// Execute the real interface handlers against fake DOM nodes and in-memory HTTP.
// This starts no browser/server and cannot access Oracle or the network.
import fs from 'node:fs';
import vm from 'node:vm';
import assert from 'node:assert/strict';

const source=fs.readFileSync('frontend/assets/app.js','utf8');
new vm.Script(source);
const listeners={},nodes=new Map();
function node(){return {innerHTML:'',textContent:'',dataset:{},classList:{add(){}},setAttribute(){},querySelectorAll(){return []}};}
const root={...node(),contains:()=>true,querySelector:selector=>{if(!nodes.has(selector))nodes.set(selector,node());return nodes.get(selector);},addEventListener:(name,handler)=>{(listeners[name]??=[]).push(handler);}};
const staff=[{staff_id:11,staff_name:'Desk Worker',staff_role:'FRONT_DESK'},{staff_id:12,staff_name:'Inspector Worker',staff_role:'INSPECTOR'},{staff_id:13,staff_name:'Supervisor Worker',staff_role:'SUPERVISOR'},{staff_id:16,staff_name:'Manager Worker',staff_role:'MANAGER'},{staff_id:17,staff_name:'Former Desk Worker',staff_role:'FRONT_DESK'}];
const customer={customer_id:101,customer_name:'Existing Customer',phone:'017-ONE'};
const device={device_id:201,customer_id:101,serial_number:'SERIAL-ONE',device_model:'Phone Model',purchase_date:'2026-01-01',warranty_expiry:'2027-01-01'};
const parts=[{part_id:301,part_name:'Display assembly',catalog_price:'2500.25'},{part_id:302,part_name:'Replacement battery',catalog_price:'1500.00'}];
const customers=[customer],devices=[device],jobs=[],claims=[],estimates=[],history=[],calls=[];
let failedWrite=false;
const snapshot=x=>structuredClone(x);
function jobRaw(id){return jobs.find(j=>j.job_id===id);}
async function fetchMock(url,options){
  const uri=new URL(url,'http://local'),path=uri.pathname.replace('/api',''),method=options.method,actor=Number(options.headers['X-Staff-Id']),body=options.body?JSON.parse(options.body):undefined;
  calls.push({path,method,actor,body});
  if(failedWrite&&method!=='GET'){failedWrite=false;throw new Error('timeout');}
  const role=staff.find(p=>p.staff_id===actor)?.staff_role;
  let data;
  if(path==='/staff')data=staff;
  else if(path==='/access')data={permissions:{check_in:['FRONT_DESK','MANAGER'].includes(role),estimate:['SUPERVISOR','MANAGER'].includes(role),inspect:['INSPECTOR','MANAGER'].includes(role),price:['SUPERVISOR','MANAGER'].includes(role),records:role==='MANAGER'}};
  else if(path==='/parts')data=parts;
  else if(path==='/parts/history')data=history;
  else if(path==='/customers')data=customers;
  else if(path==='/devices')data=devices.filter(d=>d.customer_id===Number(uri.searchParams.get('customer_id')));
  else if(path==='/jobs')data=jobs.filter(j=>!uri.searchParams.has('customer_id')||j.customer_id===Number(uri.searchParams.get('customer_id')));
  else if(path==='/check-ins'&&method==='POST'){
    const c=body.customer_id?customers.find(c=>c.customer_id===body.customer_id):{customer_id:102, ...body.customer};
    const d=body.device_id?devices.find(d=>d.device_id===body.device_id):{device_id:202,customer_id:c.customer_id,...body.device};
    if(!body.customer_id)customers.push(c);if(!body.device_id)devices.push(d);
    data={...c,...d,job_id:jobs.length+1001,intake_date:body.intake_date,fault_description:body.fault_description,labor_cost:'0.00',parts_cost:'0.00',customer_charge:null,stage:'AWAITING_ESTIMATE',estimate_id:null,registered_by:actor};jobs.push(data);
  }else if(/^\/jobs\/\d+$/.test(path))data=jobRaw(Number(path.split('/')[2]));
  else if(/\/estimate$/.test(path)){
    const id=Number(path.split('/')[2]),j=jobRaw(id);
    if(method==='POST'){
      const p=body.parts.map(line=>{const part=parts.find(p=>p.part_id===line.part_id);return {...line,part_name_used:part.part_name,quantity_used:line.quantity,unit_price_used:part.catalog_price};});
      const total=p.reduce((n,p)=>n+Number(p.unit_price_used)*p.quantity_used,0);
      const q={job_id:id,prepared_by:actor,labor_cost:body.labor_cost,parts_cost:total.toFixed(2),estimate_total:(total+Number(body.labor_cost)).toFixed(2),notes:body.reason,parts:p};estimates.push(q);Object.assign(j,{stage:'AWAITING_INSPECTION',labor_cost:body.labor_cost,parts_cost:q.parts_cost});data=j;
    }else data=estimates.find(e=>e.job_id===id)||null;
  }else if(/\/inspections$/.test(path)){
    const id=Number(path.split('/')[2]),j=jobRaw(id);
    if(method==='POST'){
      const q=estimates.find(e=>e.job_id===id);const charge=claims.some(c=>c.job_id===id)?'0.00':q.estimate_total;
      const row={claim_id:claims.length+1,inspection_id:claims.length+1,job_id:id,evaluated_at:`2026-12-07T${claims.length?'14':'11'}:00:00+06:00`,accidental_damage_used:body.accidental_damage,decision:charge==='0.00'?'APPROVED':'REJECTED',justification:charge==='0.00'?'Oracle approved this revision.':'Oracle rejected this revision.',customer_charge:charge,intake_date_used:j.intake_date,purchase_date_used:j.purchase_date,warranty_expiry_used:j.warranty_expiry,labor_cost_used:q.labor_cost,parts_cost_used:q.parts_cost,parts:snapshot(q.parts),actor,findings:body.findings};claims.push(row);Object.assign(j,{stage:'EVALUATED',customer_charge:charge});data=j;
    }else data=claims.filter(c=>c.job_id===id).map(c=>({inspection_id:c.inspection_id,inspected_by:c.actor,staff_name:staff.find(p=>p.staff_id===c.actor).staff_name,inspected_at:c.evaluated_at,findings:c.findings}));
  }else if(/\/claims$/.test(path))data=claims.filter(c=>c.job_id===Number(path.split('/')[2]));
  else if(/^\/claims\/\d+$/.test(path))data=claims.find(c=>c.claim_id===Number(path.split('/')[2]));
  else if(/\/events$/.test(path))data=[{event_id:1,staff_id:12,event_time:'2026-12-07T14:00:00+06:00',reason:'Inspection correction'}];
  else if(/^\/events\//.test(path))data={audit:[{table_name:'REPAIR_JOBS',operation_type:'U',old_data:{customer_charge:'4200.25'},new_data:{customer_charge:'0.00'}}]};
  else if(/\/price$/.test(path)){
    const p=parts.find(p=>p.part_id===Number(path.split('/')[2]));history.push({row_key:String(p.part_id),operation_type:'U',old_data:{part_name:p.part_name,catalog_price:p.catalog_price},new_data:{part_name:p.part_name,catalog_price:body.catalog_price},staff_id:actor,changed_at:'2026-12-07T15:00:00+06:00',reason:body.reason});p.catalog_price=body.catalog_price;data=p;
  }else throw new Error('Unexpected mock route '+path);
  return {ok:true,json:async()=>snapshot(data)};
}
class FakeFormData {constructor(form){this.values=Object.entries(form.values);}*[Symbol.iterator](){yield* this.values;}}
const context=vm.createContext({document:{getElementById:()=>root},fetch:fetchMock,FormData:FakeFormData,console,setTimeout,clearTimeout,AbortController,Intl,URL});
vm.runInContext(source.replace('  bootstrap();','globalThis.hooks={bootstrap,refresh,nav,state:()=>s,render,cents,decimal};'),context);
const hooks=context.hooks,screen=()=>nodes.get('#rtp-main').innerHTML;
async function click(dataset){const b={dataset,getAttribute:()=>null};for(const fn of listeners.click||[])await fn({target:{closest:()=>b}});while(hooks.state().busy||root.inert)await new Promise(resolve=>setTimeout(resolve,0));}
async function change(dataset,value,id=''){for(const fn of listeners.change||[])await fn({target:{dataset,value,id}});while(root.inert)await new Promise(resolve=>setTimeout(resolve,0));}
async function submit(kind,values){const form={dataset:{form:kind},values,querySelectorAll:()=>Object.entries(values).map(([,value])=>({value}))};for(const fn of listeners.submit||[])await fn({preventDefault(){},target:form});}
async function go(page){hooks.nav(page);while(root.inert)await new Promise(resolve=>setTimeout(resolve,0));}
await hooks.bootstrap();
assert.equal(hooks.state().actor,16);assert(!screen().includes('Amina Rahman'));assert.equal(hooks.cents('9999999999.99'),999999999999);assert.equal(hooks.decimal(170025),'1700.25');
await go('New repair');assert.equal(hooks.state().actor,11);assert(screen().includes('Customer information'));
assert(!screen().includes('value="Nadia'));
const newCustomer={name:'Test Person',phone:'017-NEW',model:'Test Phone',serial:'NEW-SERIAL',purchase:'2026-01-01',expiry:'2027-01-01',intake:'2026-12-07',fault:'Screen flickers'};
await submit('save-checkin',newCustomer);assert.equal(jobs.length,1);assert(screen().includes('Check-in saved'));assert.equal(calls.find(c=>c.method==='POST').body.customer.customer_name,'Test Person');
await go('Manage repairs');await click({openJob:'1001'});await submit('cart',{part:'301',quantity:'1'});assert.equal(calls.filter(c=>c.path.endsWith('/estimate')&&c.method==='POST').length,0);
await submit('cart',{part:'302',quantity:'0'});assert(screen().includes('whole number'));assert.equal(hooks.state().cart.length,1);
await submit('save-estimate',{labor:'1700.00',reason:'Replace display'});assert.equal(jobs[0].stage,'AWAITING_INSPECTION');
await click({queue:'inspection'});assert.equal(hooks.state().actor,16);await click({openJob:'1001'});await submit('inspect',{damage:'Y',findings:'Initial damage finding'});assert.equal(claims[0].decision,'REJECTED');
await click({action:'start-inspection'});await submit('inspect',{damage:'N',findings:'No accidental damage after closer inspection'});assert.equal(claims.length,2);assert.equal(claims[1].decision,'APPROVED');assert.equal(calls.filter(c=>c.method==='POST'&&c.path.endsWith('/inspections')).length,2);
await go('Customer records');await click({recordCustomer:'102'});await click({recordJob:'1001'});await change({select:'claim'},'0');assert(screen().includes('Oracle rejected this revision.'));assert(screen().includes('Latest outcome'));assert(screen().includes('Approved'));
await click({tab:'Where'});assert(screen().includes('Saved decision inputs'));assert(screen().includes('BDT 2,500.25'));
await click({tab:'How'});assert(screen().includes('Inspection correction'));assert(screen().includes('Cost breakdown'));
await change({},'11','rtp-actor');assert(screen().includes('do not have permission'));assert(!screen().includes('Test Person'));
await go('Parts catalog');await submit('price',{part:'301',price:'2800.00',reason:'Supplier update'});assert.equal(estimates[0].parts[0].unit_price_used,'2500.25');assert.equal(parts[0].catalog_price,'2800.00');
await go('New repair');await click({mode:'returning'});await click({useCustomer:'101'});assert.equal(hooks.state().deviceMode,'existing');await submit('save-checkin',{intake:'2026-12-07',fault:'Battery fails'});const returning=calls.filter(c=>c.path==='/check-ins'&&c.method==='POST').at(-1);assert.equal(returning.body.customer_id,101);assert.equal(returning.body.device_id,201);assert(!returning.body.customer);
// Regression: customer cards count visits before opening a customer.
await go('Customer records');assert(screen().includes('1 repair visits'));
await click({recordCustomer:'102'});await change({},'11','rtp-actor');await change({},'16','rtp-actor');assert.equal(hooks.state().recordsOpened,false);assert(screen().includes('Search by name or phone'));
// Regression: historical claims remain visible without a workflow estimate row.
const savedEstimate=estimates.shift();await go('Manage repairs');await click({queue:'evaluated'});await click({openJob:'1001'});assert(screen().includes('Warranty decision'));assert(screen().includes('Approved'));assert(screen().includes('BDT 4,200.25'));estimates.unshift(savedEstimate);
// Reuse the same customer with a newly registered device.
await go('New repair');await click({mode:'returning'});await click({useCustomer:'101'});await click({deviceMode:'new'});await submit('save-checkin',{model:'Second Phone',serial:'SECOND-SERIAL',purchase:'2026-01-01',expiry:'2027-01-01',intake:'2026-12-07',fault:'Speaker fails'});const otherDevice=calls.filter(c=>c.path==='/check-ins'&&c.method==='POST').at(-1);assert.equal(otherDevice.body.customer_id,101);assert.equal(otherDevice.body.device.serial_number,'SECOND-SERIAL');assert(!otherDevice.body.device_id);assert(!otherDevice.body.customer);
await go('New repair');failedWrite=true;const before=calls.length;await submit('save-checkin',newCustomer);assert(screen().includes('may have saved'));assert.equal(calls.slice(before).filter(c=>c.method==='POST').length,1);assert.equal(hooks.state().draft.name,'Test Person');
console.log('PASS: approved DOM handlers, dynamic staff IDs, atomic/returning check-in, draft parts, estimate, two inspection revisions, source evidence, history, role denial, price snapshots, decimals and timeout without retry.');
