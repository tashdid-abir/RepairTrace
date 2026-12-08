// Live adapter inside the approved interface closure. Oracle owns all decisions.
const stageToUi={AWAITING_ESTIMATE:'estimate',AWAITING_INSPECTION:'inspection',EVALUATED:'evaluated'};
const roleToUi={FRONT_DESK:'Front Desk',INSPECTOR:'Inspector',SUPERVISOR:'Supervisor',MANAGER:'Manager'};
const actorFor=role=>staff.find(p=>p.role===role&&p.selectable)?.id??staff[0]?.id;
let working=false;
const permissions={};

function cents(value) {
  if(value===null||value===undefined)return null;
  const match=String(value).match(/^(\d+)(?:\.(\d{1,2}))?$/);
  if(!match)throw new Error('The backend returned an invalid monetary amount.');
  const result=Number(match[1])*100+Number((match[2]||'').padEnd(2,'0'));
  if(!Number.isSafeInteger(result))throw new Error('The monetary amount exceeds the supported display range.');
  return result;
}
const decimal=value=>`${Math.trunc(value/100)}.${String(value%100).padStart(2,'0')}`;
function localTime(value) {
  const parts=new Intl.DateTimeFormat('en-GB',{timeZone:'Asia/Dhaka',year:'numeric',month:'2-digit',day:'2-digit',hour:'2-digit',minute:'2-digit',hourCycle:'h23'}).formatToParts(new Date(value));
  const get=type=>parts.find(p=>p.type===type)?.value;
  return `${get('year')}-${get('month')}-${get('day')} ${get('hour')}:${get('minute')}`;
}
async function api(method,path,body) {
  const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),28000);
  let response;
  try {
    response=await fetch('/api'+path,{method,headers:{'Content-Type':'application/json',...(s.actor?{'X-Staff-Id':String(s.actor)}:{})},body:body===undefined?undefined:JSON.stringify(body),signal:controller.signal,cache:'no-store'});
  } catch {
    throw new Error(method==='GET'?'Cannot reach the backend. Check the FastAPI terminal and refresh.':'The reply was interrupted. Your change may have saved. Refresh and check the record before trying again.');
  } finally {clearTimeout(timer);}
  let result;
  try {result=await response.json();}catch {throw new Error('The backend returned an unreadable reply. Refresh before trying again.');}
  if(!response.ok){const err=result.error||{};throw new Error((err.message||'The request could not be completed.')+(err.details?.length?' '+err.details.map(d=>`${d.field}: ${d.message}`).join('; '):''));}
  return result;
}
function rememberPerson(row) {
  if(!s.customers.some(c=>c.id===row.customer_id))s.customers.push({id:row.customer_id,name:row.customer_name,phone:row.phone});
}
function rememberDevice(row) {
  const value={id:row.device_id,customer:row.customer_id,model:row.device_model,serial:row.serial_number,purchase:row.purchase_date.slice(0,10),expiry:row.warranty_expiry.slice(0,10)};
  s.devices=s.devices.filter(d=>d.id!==value.id);s.devices.push(value);
}
function mapJob(row) {
  rememberPerson(row);rememberDevice(row);
  return {id:row.job_id,device:row.device_id,intake:row.intake_date.slice(0,10),fault:row.fault_description,stage:stageToUi[row.stage],actor:row.registered_by,quote:null,claims:[],raw:row};
}
const mapPart=p=>({id:p.part_id,name:p.part_name_used,qty:p.quantity_used,price:cents(p.unit_price_used)});
async function hydrateJob(job,full=false) {
  if(['Inspector','Manager'].includes(person().role)&&(full||job.stage==='evaluated')){
    const claims=(await api('GET',`/jobs/${job.id}/claims`)).sort((a,b)=>a.evaluated_at.localeCompare(b.evaluated_at)||a.claim_id-b.claim_id);
    const inspections=full?await api('GET',`/jobs/${job.id}/inspections`):[];
    job.claims=await Promise.all(claims.map(async row=>{
      const detail=full?await api('GET',`/claims/${row.claim_id}`):row;
      const inspection=inspections.find(i=>i.inspection_id===row.inspection_id);
      return {id:row.claim_id,damage:row.accidental_damage_used,findings:inspection?.findings||'',reason:row.justification,justification:row.justification,decision:row.decision,charge:cents(row.customer_charge),actor:inspection?.inspected_by??job.actor,time:localTime(row.evaluated_at),labor:cents(row.labor_cost_used),parts:(detail.parts||[]).map(mapPart),intakeUsed:row.intake_date_used.slice(0,10),purchaseUsed:row.purchase_date_used.slice(0,10),expiryUsed:row.warranty_expiry_used.slice(0,10),raw:detail};
    }));
  }
  if(full){
    const q=await api('GET',`/jobs/${job.id}/estimate`);
    job.quote=q?{labor:cents(q.labor_cost),parts:q.parts.map(mapPart),total:cents(q.estimate_total),actor:q.prepared_by,note:q.notes,raw:q}:null;
    // Older evaluated repairs have decision snapshots but no workflow estimate.
    if(!job.quote&&job.claims.length){const cl=job.claims.at(-1);job.quote={labor:cl.labor,parts:cl.parts,total:cents(cl.raw.parts_cost_used)+cl.labor,actor:null,note:''};}
  }
  return job;
}
async function loadData() {
  const access=await api('GET','/access');Object.assign(permissions,access.permissions);
  s.parts=(await api('GET','/parts')).map(p=>({id:p.part_id,name:p.part_name,price:cents(p.catalog_price)}));
  s.customers=[];s.devices=[];s.jobs=[];s.events=[];s.catalogHistory=[];
  if(!allowed(s.page))return;
  if(s.page==='New repair'||s.page==='Customer records'){
    s.customers=(await api('GET','/customers')).map(c=>({id:c.customer_id,name:c.customer_name,phone:c.phone}));
    const id=s.page==='New repair'?s.draft.customerId:s.recordsOpened?s.selectedCustomer:null;
    if(id)for(const d of await api('GET',`/devices?customer_id=${id}`))rememberDevice(d);
    if(s.page==='New repair'&&id&&!s.deviceInitialized){
      const device=s.devices.find(d=>d.customer===id);if(device){s.deviceMode='existing';s.draft.deviceId=device.id;}s.deviceInitialized=true;
    }
  }
  if(s.page==='Home'&&person().role!=='Front Desk'||s.page==='Manage repairs'||s.page==='Customer records'){
    const query=s.page==='Customer records'&&s.recordsOpened?`?customer_id=${s.selectedCustomer}`:'';
    s.jobs=(await api('GET','/jobs'+query)).map(mapJob);
    // Fetch actual decisions, never infer approval from a zero customer charge.
    await Promise.all(s.jobs.filter(j=>j.stage==='evaluated').map(j=>hydrateJob(j)));
  }
  const selected=s.confirmation||s.selectedJob;
  if(selected){
    let job=s.jobs.find(j=>j.id===selected);
    if(!job){job=mapJob(await api('GET',`/jobs/${selected}`));s.jobs.push(job);}
    if(s.page!=='New repair')await hydrateJob(job,true);
    if(s.page==='Customer records'){
      const events=await api('GET',`/jobs/${selected}/events`);
      s.events=await Promise.all(events.map(async v=>{
        const detail=await api('GET',`/events/${v.event_id}`);
        return {id:v.event_id,job:selected,actor:v.staff_id,time:localTime(v.event_time),reason:v.reason,rows:detail.audit.map(r=>({table:r.table_name,operation:{I:'INSERT',U:'UPDATE',D:'DELETE'}[r.operation_type]||r.operation_type,before:r.old_data,after:r.new_data}))};
      }));
    }
  }
  if(s.page==='Parts catalog'&&permissions.price){
    s.catalogHistory=(await api('GET','/parts/history')).map(r=>({id:Number(r.row_key),name:r.new_data?.part_name||r.old_data?.part_name||`Part ${r.row_key}`,old:r.old_data?cents(r.old_data.catalog_price):null,next:r.new_data?cents(r.new_data.catalog_price):null,operation:{I:'INSERT',U:'UPDATE',D:'DELETE'}[r.operation_type]||r.operation_type,actor:r.staff_id,time:localTime(r.changed_at),reason:r.reason}));
  }
}
function lock(value){working=value;root.inert=value;root.setAttribute('aria-busy',String(value));}
function reportError(message){s.error=message;try{render();}catch{main.innerHTML=`<div class="rtp-error" role="alert">${e(message)}</div>`;}}
async function refresh() {
  if(working)return;
  lock(true);
  try {await loadData();render();}
  catch(err){reportError(err.message);}
  finally{lock(false);}
}
async function bootstrap() {
  main.innerHTML='<div class="rtp-empty" role="status">Loading RepairTrace…</div>';
  try {
    const people=await api('GET','/staff'),first=people.find(p=>p.staff_role==='FRONT_DESK')?.staff_id;
    staff=people.map(p=>({id:p.staff_id,name:p.staff_name,role:roleToUi[p.staff_role]||p.staff_role,selectable:p.staff_role!=='FRONT_DESK'||p.staff_id===first})).sort((a,b)=>['Front Desk','Inspector','Supervisor','Manager'].indexOf(a.role)-['Front Desk','Inspector','Supervisor','Manager'].indexOf(b.role));
    if(!staff.length)throw new Error('No staff found. Check the database setup.');
    s.actor=actorFor('Manager');await refresh();
  }catch(err){main.innerHTML=`<div class="rtp-error" role="alert">${e(err.message)}</div>`;}
}

root.addEventListener('submit',async ev=>{
  ev.preventDefault();const form=ev.target;
  if(working||!form.dataset.form||!allowed(s.page))return;
  const v=Object.fromEntries(new FormData(form)),kind=form.dataset.form;
  for(const key in v)v[key]=v[key].trim();
  s.error='';s.notice='';
  if([...form.querySelectorAll('[required]')].some(input=>!String(input.value).trim()))return error('Complete all required fields.');
  if(kind==='cart'){
    const id=Number(v.part),qty=Number(v.quantity);
    if(!s.parts.some(p=>p.id===id))return error('Choose a catalog part.');
    if(!Number.isInteger(qty)||qty<1||qty>999999)return error('Quantity must be a whole number from 1 to 999999.');
    s.cart=s.cart.filter(p=>p.id!==id);s.cart.push({id,qty});render();return;
  }
  lock(true);let saved=false;
  try {
    if(kind==='save-checkin'){
      Object.assign(s.draft,v);const d=s.draft;
      const body={intake_date:d.intake,fault_description:d.fault,reason:`${s.customerMode==='new'?'New':'Returning'} customer repair check-in: ${d.fault}`.slice(0,500)};
      if(s.customerMode==='new')body.customer={customer_name:d.name,phone:d.phone};else body.customer_id=Number(d.customerId);
      if(s.deviceMode==='existing')body.device_id=Number(d.deviceId);else body.device={serial_number:d.serial,device_model:d.model,purchase_date:d.purchase,warranty_expiry:d.expiry};
      const result=await api('POST','/check-ins',body);saved=true;s.confirmation=result.job_id;
    }else if(kind==='save-estimate'){
      const labor=parseMoney(v.labor);if(labor===null)throw new Error('Enter a valid labor amount with up to two decimal places.');
      await api('POST',`/jobs/${s.selectedJob}/estimate`,{labor_cost:decimal(labor),parts:s.cart.map(p=>({part_id:p.id,quantity:p.qty})),reason:v.reason});
      saved=true;
      s.cart=[];s.selectedJob=null;
    }else if(kind==='inspect'){
      await api('POST',`/jobs/${s.selectedJob}/inspections`,{accidental_damage:v.damage,findings:v.findings,reason:`${s.jobs.find(j=>j.id===s.selectedJob)?.claims.length?'Inspection correction':'Inspection'}: ${v.findings}`.slice(0,500)});
      saved=true;
      s.queue='evaluated';s.inspecting=false;s.inspectionDraft=null;
    }else if(kind==='price'){
      const price=parseMoney(v.price);if(price===null)throw new Error('Enter a valid price with up to two decimal places.');
      await api('PATCH',`/parts/${Number(v.part)}/price`,{catalog_price:decimal(price),reason:v.reason});
      saved=true;
      s.priceDraft={part:v.part,price:'',reason:''};
    }
    await loadData();render();
  }catch(err){reportError(saved?'The change was saved, but the refreshed record could not be loaded. Refresh before taking another action.':err.message);}
  finally{lock(false);}
});
