
(() => {
  const root = document.getElementById('repairtrace-review');
  const main = root.querySelector('#rtp-main');
  let staff = [];
  const sections = [['Home','house'],['New repair','user-round-plus'],['Manage repairs','wrench'],['Parts catalog','package'],['Customer records','folder-clock']];
  const labels = {estimate:'Awaiting estimate',inspection:'Awaiting inspection',evaluated:'Warranty evaluated'};
  const date = '2026-12-07';
  const copy = value => JSON.parse(JSON.stringify(value));
  const e = value => String(value ?? '').replace(/[&<>"']/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  const money = cents => cents === null || cents === undefined ? 'Not yet determined' : 'BDT '+(cents/100).toLocaleString('en-BD',{minimumFractionDigits:2,maximumFractionDigits:2});
  const icon = name => `<i data-lucide="${name}" aria-hidden="true"></i>`;
  const displayDate = value => new Date(value+'T00:00:00Z').toLocaleDateString('en-GB',{day:'2-digit',month:'short',year:'numeric',timeZone:'UTC'});
  const button = (text, attrs='', primary=false) => `<button type="button" class="rtp-button${primary?' primary':''} cursor-interaction" ${attrs}>${text}</button>`;
  const defaults = () => ({version:9,page:'Home',actor:6,step:1,customerMode:'new',deviceMode:'new',selectedJob:null,selectedCustomer:101,recordTab:'Why',claimIndex:null,queue:'estimate',inspecting:false,cart:[],filters:{},notice:'',error:'',
    draft:{name:'',phone:'',model:'',serial:'',purchase:'',expiry:'',intake:'',fault:'',reason:''},
    customers:[],
    devices:[],
    parts:[],
    jobs:[],
    events:[],
    catalogHistory:[]
  });
  let s = defaults();
  const person = () => staff.find(p=>p.id===s.actor);
  const dev = job => s.devices.find(d=>d.id===job.device);
  const cust = job => s.customers.find(c=>c.id===dev(job).customer);
  const totalParts = parts => parts.reduce((sum,p)=>sum+p.price*p.qty,0);
  const current = job => job.claims.length ? job.claims[job.claims.length-1] : null;
  const timestamp = () => new Date().toISOString().slice(0,16).replace('T',' ');
  const error = message => {s.error=message;render();};
  function persist() {}
  function table(headers, rows) {
    if(!rows.length) return '<p class="rtp-sub">No records yet.</p>';
    return `<div class="rtp-table-wrap"><table><thead><tr>${headers.map(h=>`<th scope="col">${e(h)}</th>`).join('')}</tr></thead><tbody>${rows.map(row=>'<tr>'+row.map(cell=>`<td>${cell}</td>`).join('')+'</tr>').join('')}</tbody></table></div>`;
  }
  function partTable(parts) {return table(['Part','Quantity','Unit price','Total'],parts.map(p=>[e(p.name),e(p.qty),money(p.price),money(p.qty*p.price)]));}
  function intro(title,sub='') {return `<h1>${e(title)}</h1>${sub?`<p class="rtp-sub">${e(sub)}</p>`:''}`;}
  function field(label,name,value='',type='text',more='') {return `<label class="rtp-field">${label}<input name="${name}" value="${e(value)}" type="${type}" ${more}></label>`;}
  function metrics(job) {const q=job.quote, c=current(job);return `<div class="rtp-money-grid"><div class="rtp-money"><span>Repair estimate</span><strong>${q?money(q.total):'Not prepared'}</strong></div><div class="rtp-money"><span>Warranty decision</span><strong>${c?e(c.decision):'Not evaluated'}</strong></div><div class="rtp-money"><span>Customer charge</span><strong>${money(c?.charge)}</strong></div></div>`;}
  function jobSummary(job) {return `<div class="rtp-panel"><div class="rtp-card-role">REPAIR #${job.id} · ${labels[job.stage]}</div><h2 style="margin-top:8px">${e(cust(job).name)} · ${e(dev(job).model)}</h2><p class="rtp-sub">${e(dev(job).serial)} · Intake ${e(job.intake)}</p><p style="margin-top:12px">${e(job.fault)}</p>${metrics(job)}</div>`;}
  function quoteView(job) {const q=job.quote;if(!q)return '';return `<section class="rtp-panel"><div class="rtp-card-role">BEFORE WARRANTY</div><h2 style="margin-top:7px">${q.actor?'Supervisor estimate':'Historical decision inputs'}</h2><p class="rtp-sub">${q.actor?e(staff.find(p=>p.id===q.actor).name):'Imported evidence · no supervisor quote was recorded'}</p>${partTable(q.parts)}<div class="rtp-actions between"><span>Labor ${money(q.labor)}</span><strong>${money(q.total)}</strong></div><p class="rtp-sub">${e(q.note)}</p></section>`;}
  function home() {if(person().role==='Front Desk')return '<div class="rtp-empty">Use New repair to register a customer and device.</div>';
    const stages=['estimate','inspection','evaluated'];
    const recent=s.jobs.slice().sort((a,b)=>b.id-a.id).slice(0,5);
    return `<div class="rtp-stage-summary">${stages.map(stage=>`<div><strong>${s.jobs.filter(j=>j.stage===stage).length}</strong><span>${labels[stage]}</span></div>`).join('')}</div><section class="rtp-recent-repairs"><h2>Recent repairs</h2>${jobMatches(recent,true)}</section>`;
  }
  function allowed(page) {const role=person().role;return role==='Manager'||page==='Home'||page==='Parts catalog'||page==='New repair'&&role==='Front Desk'||page==='Manage repairs'&&['Supervisor','Inspector'].includes(role);}
  function denied() {return `<div class="rtp-error" role="alert">You do not have permission to access ${e(s.page)}.</div><div class="rtp-panel"><h3>${e(person().name)} · ${e(person().role)}</h3><p class="rtp-sub">${s.page==='New repair'?'Choose a Front Desk staff member.':s.page==='Manage repairs'?'Choose Farhana (Supervisor) or Tanvir (Inspector).':'Choose Mahmud Hasan (Manager) to open customer records.'}</p></div>`;}
  function newRepair() {
    if(s.confirmation) {
      const job=s.jobs.find(j=>j.id===s.confirmation);
      const customer=cust(job),device=dev(job),actor=staff.find(p=>p.id===job.actor);
      return `<section class="rtp-receipt" aria-label="Saved repair check-in">
        <header class="rtp-receipt-header"><div class="rtp-receipt-success" role="status"><span class="rtp-receipt-check">${icon('check')}</span><h2>Check-in saved</h2></div><div class="rtp-receipt-number"><strong>Repair ${job.id}</strong><span class="rtp-badge rtp-stage-${job.stage}">${labels[job.stage]}</span></div></header>
        <div class="rtp-receipt-body"><div class="rtp-receipt-identity"><section class="rtp-receipt-section"><h3>${icon('user-round')}Customer</h3><strong>${e(customer.name)}</strong><p>${e(customer.phone)}</p></section><section class="rtp-receipt-section"><h3>${icon('smartphone')}Device</h3><strong>${e(device.model)}</strong><p>${e(device.serial)}</p></section></div>
          <dl class="rtp-receipt-dates"><div><dt>Received</dt><dd>${e(displayDate(job.intake))}</dd></div><div><dt>Purchase date</dt><dd>${e(displayDate(device.purchase))}</dd></div><div><dt>Warranty expires</dt><dd>${e(displayDate(device.expiry))}</dd></div></dl>
          <section class="rtp-receipt-problem"><h3>Reported problem</h3><p>${e(job.fault)}</p></section>
        </div>
        <footer class="rtp-receipt-footer"><div class="rtp-receipt-staff"><span>${icon('user-round-check')}</span><div><small>Registered by</small><strong>${e(actor.name)}</strong></div></div>${button('Register another repair','data-action="another"',true)}</footer>
      </section>`;
    }
    const d=s.draft;
    const customer=s.customers.find(c=>c.id===Number(d.customerId));
    const devices=s.customerMode==='returning'&&customer?s.devices.filter(x=>x.customer===customer.id):[];
    let html='';
    html+=`<div class="rtp-tabs">${button('New customer','data-mode="new"',s.customerMode==='new')}${button('Returning customer','data-mode="returning"',s.customerMode==='returning')}</div>`;
    html+='<form class="rtp-panel" data-form="save-checkin"><section class="rtp-form-section"><h2>Customer information</h2>';
    if(s.customerMode==='new') html+=`<div class="rtp-fields">${field('Customer name','name',d.name,'text','required maxlength="100"')}${field('Phone / contact reference','phone',d.phone,'text','required maxlength="30"')}</div>`;
    else {
      if(!customer) html+=`<label class="rtp-field rtp-search">Search by name or phone<input data-search="intake" value="${e(s.customerSearch||'')}" autocomplete="off"></label><div id="rtp-customer-matches">${customerMatches()}</div>`;
      if(customer) html+=`<div class="rtp-customer-summary"><div><strong>${e(customer.name)}</strong><p class="rtp-meta">${e(customer.phone)} · Customer #${customer.id}</p></div>${button('Change customer','data-action="change-customer"')}</div>`;
    }
    html+='</section>';
    if(s.customerMode==='returning'&&!customer) return html.replace('data-form="save-checkin"','data-form="find-customer"')+'</form>';
    html+='<section class="rtp-form-section"><h2>Device information</h2>';
    if(devices.length) html+=`<div class="rtp-tabs">${button('Register a new device','data-device-mode="new"',s.deviceMode==='new')}${button('Use a registered device','data-device-mode="existing"',s.deviceMode==='existing')}</div>`;
    if(s.deviceMode==='existing'&&devices.length) {
      const selected=devices.find(x=>x.id===Number(d.deviceId));
      html+=`<div class="rtp-fields"><label class="rtp-field rtp-full">Registered device<select name="deviceId" data-select="intake-device" required><option value="">Select a registered device</option>${devices.map(x=>`<option value="${x.id}" ${Number(d.deviceId)===x.id?'selected':''}>${e(x.model)} · ${e(x.serial)}</option>`).join('')}</select></label></div>`;
      if(selected) html+=`<dl class="rtp-device-dates"><div><dt>${icon('calendar-days')}Purchase date</dt><dd><time datetime="${e(selected.purchase)}">${e(displayDate(selected.purchase))}</time></dd></div><div><dt>${icon('calendar-clock')}Warranty expires</dt><dd><time datetime="${e(selected.expiry)}">${e(displayDate(selected.expiry))}</time></dd></div></dl>`;
    } else html+=`<div class="rtp-fields">${field('Serial number','serial',d.serial,'text','required maxlength="80"')}${field('Device model','model',d.model,'text','required maxlength="100"')}${field('Purchase date','purchase',d.purchase,'date','required')}${field('Warranty expiry','expiry',d.expiry,'date','required')}</div>`;
    html+=`</section><section class="rtp-form-section"><h2>Repair information</h2><div class="rtp-fields">${field('Intake date','intake',d.intake,'date','required')}<label class="rtp-field rtp-full">Reported problem<textarea name="fault" required maxlength="500">${e(d.fault)}</textarea></label></div></section><div class="rtp-actions"><button class="rtp-button primary cursor-interaction" type="submit">Save check-in</button></div></form>`;
    return html;
  }
  function customerMatches() {
    const q=(s.customerSearch||'').trim().toLowerCase();
    if(!q||s.draft.customerId) return '';
    const matches=s.customers.filter(c=>(c.name+' '+c.phone).toLowerCase().includes(q));
    return matches.length?`<div class="rtp-list">${matches.map(c=>`<button type="button" class="rtp-customer-result cursor-interaction" data-use-customer="${c.id}" aria-label="Open customer ${e(c.name)}, ${e(c.phone)}"><span><strong>${e(c.name)}</strong><span class="rtp-meta">${e(c.phone)} · #${c.id}</span></span><span class="rtp-result-arrow" aria-hidden="true">→</span></button>`).join('')}</div>`:'<p class="rtp-sub">No matching customer.</p>';
  }
  function repairBanner(job) {
    const device=dev(job),customer=cust(job);
    return `<section class="rtp-repair-banner"><div class="rtp-banner-top"><span class="rtp-ticket">Repair ${job.id}</span><span class="rtp-badge rtp-stage-${job.stage}">${labels[job.stage]}</span></div><div class="rtp-banner-identity"><span class="rtp-device-icon">${icon(device.model.includes('Tab')?'tablet':'smartphone')}</span><div><h2>${e(customer.name)}</h2><p>${e(device.model)}</p></div></div><dl class="rtp-banner-info"><div><dt>Serial number</dt><dd>${e(device.serial)}</dd></div><div><dt>Received</dt><dd>${e(displayDate(job.intake))}</dd></div><div class="rtp-banner-fault"><dt>Reported issue</dt><dd>${e(job.fault)}</dd></div></dl></section>`;
  }
  function decisionHistory(job) {
    if(!job.claims.length)return '';
    return `<section class="rtp-inspection-history"><h2>Decision history</h2><div class="rtp-decision-timeline">${job.claims.slice().reverse().map((cl,i)=>{
      const revision=job.claims.length-i,approved=cl.decision==='APPROVED',parts=totalParts(cl.parts),total=parts+cl.labor,coverage=total-cl.charge;
      return `<details class="rtp-revision" data-revision="${revision}"><summary><span class="rtp-revision-icon rtp-verdict-${cl.decision.toLowerCase()}">${icon(approved?'shield-check':'shield-x')}</span><span class="rtp-revision-label"><strong>Revision ${revision}${i===0?' · Current':''}</strong><small>${e(cl.time)}</small></span><span class="rtp-badge rtp-verdict-${cl.decision.toLowerCase()}">${approved?'Approved':'Rejected'}</span><span class="rtp-revision-charge"><small>Customer charge</small><strong>${money(cl.charge)}</strong></span><span class="rtp-revision-chevron">${icon('chevron-down')}</span></summary>
        <div class="rtp-revision-body"><section class="rtp-revision-evidence"><h3>Inspection record</h3><dl><div><dt>Inspector</dt><dd>${e(staff.find(p=>p.id===cl.actor)?.name||'Recorded staff')}</dd></div><div><dt>Accidental damage</dt><dd>${cl.damage==='Y'?'Found':'Not found'}</dd></div></dl><div class="rtp-revision-notes"><span>Inspector notes</span><p>${e(cl.findings)}</p></div></section>
        <section class="rtp-revision-finances"><h3>Cost breakdown</h3>${partTable(cl.parts)}<div class="rtp-snapshot-totals"><div><span>Parts subtotal</span><strong>${money(parts)}</strong></div><div><span>Labor</span><strong>${money(cl.labor)}</strong></div><div class="rtp-snapshot-total"><span>Repair total</span><strong>${money(total)}</strong></div><div class="rtp-warranty-deduction"><span>Warranty coverage</span><strong>${coverage>0?'− ':''}${money(coverage)}</strong></div><div class="rtp-snapshot-charge rtp-verdict-${cl.decision.toLowerCase()}"><span>Customer charge</span><strong>${money(cl.charge)}</strong></div></div></section></div>
      </details>`;
    }).join('')}</div></section>`;
  }
  function inspectionWorkspace(job) {
    const q=job.quote,device=dev(job),latest=current(job),canInspect=['Inspector','Manager'].includes(person().role);
    if(!q)return repairBanner(job)+'<div class="rtp-empty">This repair needs a supervisor estimate first.</div>';
    if(s.inspectionDraft?.job!==job.id)s.inspectionDraft={job:job.id,damage:'',findings:''};
    const draft=s.inspectionDraft;
    const estimate=`<section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h2>${icon('clipboard-list')} Repair estimate</h2><span>Saved</span></div>${q.actor?`<div class="rtp-inspection-author">${icon('user-round')} ${e(staff.find(p=>p.id===q.actor).name)}</div>`:''}${q.parts.map(p=>`<div class="rtp-draft-line"><div><strong>${e(p.name)}</strong><small>Quantity: ${p.qty} · Unit price: ${money(p.price)}</small></div><strong>${money(p.qty*p.price)}</strong></div>`).join('')||'<div class="rtp-inspection-author">No parts assigned</div>'}<div class="rtp-estimate-body"><div class="rtp-inspection-costs"><div><span>Parts</span><strong>${money(totalParts(q.parts))}</strong></div><div><span>Labor</span><strong>${money(q.labor)}</strong></div><div class="rtp-estimate-total"><span>Estimate total</span><strong>${money(q.total)}</strong></div></div>${q.note&&q.actor?`<div class="rtp-inspection-notes"><span>Supervisor notes</span><p>${e(q.note)}</p></div>`:''}</div></section>`;
    let inspection=`<section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h2>${icon('scan-search')} ${latest&&s.inspecting?'Inspection correction':'Inspection'}</h2><span>${latest?'Revision '+job.claims.length:'Pending'}</span></div>`;
    if(latest)inspection+=`<div class="rtp-decision rtp-decision-${latest.decision.toLowerCase()}"><div class="rtp-decision-heading"><span class="rtp-decision-status-icon">${icon(latest.decision==='APPROVED'?'shield-check':'shield-x')}</span><div><small>Warranty decision</small><h3>${latest.decision==='APPROVED'?'Approved':'Rejected'}</h3></div></div><div class="rtp-decision-charge"><span>Customer charge</span><strong>${money(latest.charge)}</strong></div><p class="rtp-decision-explanation">${e(decisionReason(job,latest))}</p><div class="rtp-decision-notes"><span>${icon('clipboard-pen')} Inspector notes</span><p>${e(latest.findings)}</p></div><div class="rtp-decision-author"><span>${icon('user-round-check')}</span><div><strong>${e(staff.find(p=>p.id===latest.actor).name)}</strong><time>${e(latest.time)}</time></div></div></div>`;
    if(canInspect&&(!latest||s.inspecting))inspection+=`<form class="rtp-estimate-body" data-form="inspect"><dl class="rtp-inspection-dates"><div><dt>Purchased</dt><dd>${e(displayDate(device.purchase))}</dd></div><div><dt>Warranty expires</dt><dd>${e(displayDate(device.expiry))}</dd></div></dl><label class="rtp-field">Accidental damage<select name="damage" required><option value="" ${!draft.damage?'selected':''}></option><option value="N" ${draft.damage==='N'?'selected':''}>No accidental damage</option><option value="Y" ${draft.damage==='Y'?'selected':''}>Accidental damage found</option></select></label><label class="rtp-field">Inspector notes<textarea name="findings" required maxlength="1000">${e(draft.findings)}</textarea></label><button type="submit" class="rtp-button primary cursor-interaction rtp-estimate-save">Save</button></form>`;
    else if(canInspect)inspection+=`<div class="rtp-estimate-body">${button('Add correction','data-action="start-inspection"',true)}</div>`;
    else inspection+='<div class="rtp-estimate-body rtp-inspection-locked">Inspection entry requires an Inspector or Manager.</div>';
    inspection+='</section>';
    const history=decisionHistory(job);
    return repairBanner(job)+`<div class="rtp-estimate-layout rtp-inspection-layout">${estimate}${inspection}</div>`+history;
  }
  function estimateWorkspace(job) {
    if(s.estimateJob!==job.id) {s.estimateJob=job.id;s.labor='';s.estimateReason='';}
    const device=dev(job),customer=cust(job);
    const cart=s.cart.map(line=>({...s.parts.find(p=>p.id===line.id),qty:line.qty}));
    const partsTotal=totalParts(cart),labor=parseMoney(s.labor)||0;
    return `${repairBanner(job)}
    <div class="rtp-estimate-layout">
      <section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h2>${icon('package')} Parts required</h2><span>${cart.length} selected</span></div>
        <form class="rtp-part-picker" data-form="cart"><div class="rtp-fields"><label class="rtp-field">Catalog part<select name="part" required><option value="" selected></option>${s.parts.map(p=>`<option value="${p.id}">${e(p.name)}</option>`).join('')}</select></label>${field('Quantity','quantity','','number','min="1" max="999999" step="1" required')}</div><div class="rtp-actions"><button type="submit" class="rtp-button cursor-interaction">${icon('plus')} Add</button></div></form>
        <div aria-live="polite">${cart.length?cart.map(p=>`<div class="rtp-draft-line"><div><strong>${e(p.name)}</strong><small>Quantity: ${p.qty} · Unit price: ${money(p.price)}</small></div><strong>${money(p.qty*p.price)}</strong><button type="button" class="rtp-button cursor-interaction" data-remove-part="${p.id}" aria-label="Remove ${e(p.name)}">${icon('trash-2')}</button></div>`).join(''):`<div class="rtp-estimate-empty">${icon('package-open')}<strong>No parts added yet</strong></div>`}</div>
        <div class="rtp-draft-subtotal"><span>Parts subtotal</span><strong>${money(partsTotal)}</strong></div>
      </section>
      <section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h2>${icon('clipboard-pen')} Estimate details</h2><span>Draft</span></div>
        <form class="rtp-estimate-body" data-form="save-estimate">
          ${field('Labor charge (BDT)','labor',s.labor,'number','min="0" max="9999999999.99" step="0.01" required')}
          <label class="rtp-field">Supervisor notes<textarea name="reason" required maxlength="500">${e(s.estimateReason)}</textarea></label>
          <div class="rtp-estimate-totals" aria-live="polite"><div><span>Parts</span><strong>${money(partsTotal)}</strong></div><div><span>Labor</span><strong id="rtp-draft-labor">${money(labor)}</strong></div><div class="rtp-estimate-total"><span>Estimate total</span><strong id="rtp-draft-total">${money(partsTotal+labor)}</strong></div></div>
          <button type="submit" class="rtp-button primary cursor-interaction rtp-estimate-save">Save</button>

        </form>
      </section>
    </div>`;
  }
  function manage() {
    const manager=person().role==='Manager';
    const supervisor=person().role==='Supervisor'||manager&&s.queue==='estimate';
    const stages=manager||person().role==='Inspector'?['estimate','inspection','evaluated']:['estimate','inspection'];
    if(!stages.includes(s.queue)) s.queue=stages[0];
    const selected=s.jobs.find(j=>j.id===s.selectedJob);
    const matches=s.jobs.filter(j=>j.stage===s.queue).filter(j=>`${j.id} ${cust(j).name} ${dev(j).serial}`.toLowerCase().includes((s.jobSearch||'').toLowerCase()));
    let html='';
    if(!selected||selected.stage!==s.queue) html+=`<div class="rtp-tabs">${stages.map(stage=>button(labels[stage],`data-queue="${stage}"`,s.queue===stage)).join('')}</div>`;
    if(!selected||selected.stage!==s.queue) return html+`<div class="rtp-field rtp-search"><input aria-label="Find by repair ID, customer, or serial" data-search="jobs" value="${e(s.jobSearch||'')}" placeholder="Search this queue"></div><div id="rtp-job-matches">${jobMatches(matches)}</div>`;
    html+=`<div class="rtp-actions">${button('← Back to queue','data-action="close-job"')}</div>`;
    if(supervisor&&selected.stage==='estimate') {
      html+=estimateWorkspace(selected);
    } else {
      html+=inspectionWorkspace(selected);
    }
    return html;
  }
  function jobMatches(jobs,recent=false) {
    if(recent)return jobs.length?`<div class="rtp-home-list">${jobs.map(j=>`<button type="button" class="rtp-home-row cursor-interaction" data-recent-job="${j.id}"><span class="rtp-home-ticket">Repair ${j.id}</span><span class="rtp-home-person"><strong>${e(cust(j).name)}</strong><small>${e(dev(j).model)}</small></span><span class="rtp-badge ${current(j)?'rtp-verdict-'+current(j).decision.toLowerCase():'rtp-stage-'+j.stage}">${current(j)?(current(j).decision==='APPROVED'?'Approved':'Rejected'):labels[j.stage]}</span><span class="rtp-home-amount">${money(current(j)?.charge)}</span>${icon('chevron-right')}</button>`).join('')}</div>`:'<div class="rtp-empty">No repairs yet.</div>';
    return jobs.length?`<div class="rtp-repair-grid">${jobs.map(j=>`<button type="button" class="rtp-repair-result cursor-interaction" ${recent?'data-recent-job':'data-open-job'}="${j.id}" aria-label="Open repair ${j.id}, ${e(cust(j).name)}"><span class="rtp-repair-top"><span class="rtp-ticket">Repair ${j.id}</span><span class="rtp-badge ${j.stage==='evaluated'&&current(j)?'rtp-verdict-'+current(j).decision.toLowerCase():'rtp-stage-'+j.stage}">${j.stage==='evaluated'&&current(j)?(current(j).decision==='APPROVED'?'Approved':'Rejected'):labels[j.stage]}</span></span><span class="rtp-repair-identity"><span class="rtp-device-icon">${icon(dev(j).model.includes('Tab')?'tablet':'smartphone')}</span><span><strong class="rtp-repair-name">${e(cust(j).name)}</strong><span class="rtp-repair-model">${e(dev(j).model)}</span></span><span class="rtp-card-chevron">${icon('chevron-right')}</span></span><span class="rtp-repair-fault"><span class="rtp-repair-fault-label">Reported issue</span>${e(j.fault)}</span><span class="rtp-repair-details"><span class="rtp-repair-detail"><span class="rtp-repair-detail-label">Serial number</span>${e(dev(j).serial)}</span><span class="rtp-repair-detail"><span class="rtp-repair-detail-label">Received</span>${e(displayDate(j.intake))}</span></span>${recent?`<span class="rtp-recent-charge"><span>Customer charge</span><strong>${money(current(j)?.charge)}</strong></span>`:''}</button>`).join('')}</div>`:'<div class="rtp-empty">This queue is clear. New check-ins arrive in Awaiting estimate.</div>';}
  function catalog() {
    const canEdit=['Supervisor','Manager'].includes(person().role);
    s.deletedOnly=false;
    if(!s.priceDraft)s.priceDraft={part:'',price:'',reason:''};
    const draft=s.priceDraft,selected=s.parts.find(p=>p.id===Number(draft.part));
    let html=`<div class="rtp-catalog-layout"><section class="rtp-catalog-list"><div class="rtp-catalog-search">${icon('search')}<input aria-label="Search parts" data-search="parts" value="${e(s.partSearch||'')}" placeholder="Search parts"></div><div id="rtp-parts-table">${catalogTable()}</div></section>`;
    if(canEdit)html+=`<section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h2>${icon('tag')} Update price</h2></div><form class="rtp-estimate-body" data-form="price"><label class="rtp-field">Part<select name="part" data-select="catalog-part" required><option value="" ${!draft.part?'selected':''}></option>${s.parts.map(p=>`<option value="${p.id}" ${p.id===Number(draft.part)?'selected':''}>${e(p.name)}</option>`).join('')}</select></label>${selected?`<div class="rtp-catalog-current"><span>Current price</span><strong>${money(selected.price)}</strong></div>`:''}${field('New price (BDT)','price',draft.price,'number','required min="0" max="9999999999.99" step="0.01"')}<label class="rtp-field">Notes<textarea name="reason" required maxlength="500">${e(draft.reason)}</textarea></label><button class="rtp-button primary cursor-interaction rtp-estimate-save" type="submit">Save</button></form></section>`;
    else html+=`<section class="rtp-catalog-locked">${icon('lock-keyhole')}<h2>View only</h2><p>Price changes and catalog history require a Supervisor or Manager.</p></section>`;
    html+='</div>';
    if(canEdit)html+=`<section class="rtp-catalog-history"><div class="rtp-history-toolbar"><h2>Catalog history</h2><div class="rtp-history-scope" role="group" aria-label="Catalog history filter"></div></div><div id="rtp-catalog-events">${catalogHistory()}</div></section>`;
    return html;
  }
  function catalogTable() {
    const q=(s.partSearch||'').trim().toLowerCase(),parts=s.parts.filter(p=>`${p.id} ${p.name}`.toLowerCase().includes(q));
    const canEdit=['Supervisor','Manager'].includes(person().role);
    return parts.length?`<div class="rtp-catalog-cards">${parts.map(p=>`${canEdit?`<button type="button" class="rtp-catalog-card cursor-interaction" data-catalog-part="${p.id}" aria-label="Select ${e(p.name)}" aria-pressed="${Number(s.priceDraft?.part)===p.id}">`:'<article class="rtp-catalog-card">'}<span class="rtp-catalog-part-icon">${icon(p.id===301?'smartphone':p.id===302?'battery-charging':'cable')}</span><span class="rtp-catalog-part-name"><small>Part ${p.id}</small><strong>${e(p.name)}</strong></span><span class="rtp-catalog-part-price"><small>Unit price</small><strong>${money(p.price)}</strong></span>${canEdit?`<span class="rtp-catalog-arrow">${icon('chevron-right')}</span></button>`:'</article>'}`).join('')}</div>`:'<div class="rtp-empty">No matching parts.</div>';
  }
  function catalogHistory() {
    const deleted=new Set(s.catalogHistory.filter(h=>h.operation==='DELETE').map(h=>h.id));
    const events=s.catalogHistory.map((h,index)=>({...h,index})).filter(h=>!s.deletedOnly||deleted.has(h.id)).reverse();
    if(!events.length)return '<div class="rtp-empty">No catalog changes.</div>';
    const labels={INSERT:'Added',UPDATE:'Price changed',DELETE:'Deleted'},icons={INSERT:'package-plus',UPDATE:'pencil-line',DELETE:'package-minus'};
    return `<div class="rtp-catalog-events">${events.map(h=>`<details class="rtp-catalog-event rtp-catalog-event-${h.operation.toLowerCase()}" data-catalog-event="${h.index}"><summary><span class="rtp-catalog-event-icon">${icon(icons[h.operation])}</span><span class="rtp-catalog-event-title"><strong>${e(h.name)}</strong><small>Part ${h.id} · ${e(displayDate(h.time.slice(0,10)))} · ${e(h.time.slice(11))}</small></span><span class="rtp-catalog-operation">${labels[h.operation]}</span><span class="rtp-catalog-event-prices"><span>${h.old===null?'—':money(h.old)}</span>${icon('arrow-right')}<strong>${h.next===null?'Removed':money(h.next)}</strong></span><span class="rtp-catalog-arrow">${icon('chevron-down')}</span></summary>
      <div class="rtp-catalog-event-body"><div class="rtp-catalog-before-after"><section><h3>Before</h3><span>Unit price</span><strong>${h.old===null?'Not yet added':money(h.old)}</strong></section><span class="rtp-catalog-change-arrow">${icon('arrow-right')}</span><section><h3>After</h3><span>Unit price</span><strong>${h.next===null?'Removed from catalog':money(h.next)}</strong></section></div><div class="rtp-catalog-event-meta"><div><span class="rtp-history-avatar">${icon('user-round')}</span><span><small>Changed by</small><strong>${e(staff.find(p=>p.id===h.actor)?.name||'Recorded staff')}</strong></span></div><div><span class="rtp-history-avatar">${icon('clock-3')}</span><span><small>Recorded</small><time>${e(displayDate(h.time.slice(0,10)))} · ${e(h.time.slice(11))}</time></span></div></div>${h.reason?`<div class="rtp-revision-notes"><span>Notes</span><p>${e(h.reason)}</p></div>`:''}</div>
    </details>`).join('')}</div>`;
  }
  function records() {
    if(s.recordsOpened){const c=s.customers.find(c=>c.id===s.selectedCustomer);if(c)return recordResults([],c);}
    return `<div class="rtp-catalog-search">${icon('search')}<input aria-label="Search customers" data-search="records" value="${e(s.recordSearch||'')}" placeholder="Search by name or phone"></div><div id="rtp-record-results">${customerRecordCards()}</div>`;
  }
  function customerRecordCards() {
    const q=(s.recordSearch||'').trim().toLowerCase(),customers=s.customers.filter(c=>`${c.name} ${c.phone}`.toLowerCase().includes(q));
    return customers.length?`<div class="rtp-record-grid">${customers.map(c=>{const visits=s.jobs.filter(j=>dev(j).customer===c.id);return `<button type="button" class="rtp-record-card cursor-interaction" data-record-customer="${c.id}"><span class="rtp-record-avatar">${icon('user-round')}</span><span class="rtp-record-person"><strong>${e(c.name)}</strong><small>${e(c.phone)}</small></span>${icon('chevron-right')}<span class="rtp-record-card-footer"><span>Customer ${c.id}</span><span>${visits.length} repair visits</span></span></button>`;}).join('')}</div>`:'<div class="rtp-empty">No matching customers.</div>';
  }
  function recordResults(customers,c) {
    const jobs=s.jobs.filter(j=>dev(j).customer===c.id),job=jobs.find(j=>j.id===s.selectedJob);
    let html=`<div class="rtp-actions">${button('← Back to customers','data-record-back="customers"')}</div>`;
    if(!job){
      html+=`<section class="rtp-record-profile"><span class="rtp-record-avatar">${icon('user-round')}</span><div><small>Customer ${c.id}</small><h2>${e(c.name)}</h2><p>${e(c.phone)}</p></div><span class="rtp-profile-count">${jobs.length}<small>Repair visits</small></span></section><section class="rtp-record-devices"><h2>Registered devices</h2><div class="rtp-record-grid">${s.devices.filter(d=>d.customer===c.id).map(d=>`<article class="rtp-record-device">${icon('smartphone')}<div><strong>${e(d.model)}</strong><small>${e(d.serial)}</small><dl><div><dt>Purchased</dt><dd>${e(displayDate(d.purchase))}</dd></div><div><dt>Warranty expires</dt><dd>${e(displayDate(d.expiry))}</dd></div></dl></div></article>`).join('')}</div></section><section class="rtp-record-visits"><h2>Repair visits</h2><div class="rtp-repair-grid">${jobs.map(j=>`<button type="button" class="rtp-record-visit cursor-interaction" data-record-job="${j.id}"><span class="rtp-banner-top"><span>Repair ${j.id}</span><span class="rtp-badge ${j.stage==='evaluated'&&current(j)?'rtp-verdict-'+current(j).decision.toLowerCase():'rtp-stage-'+j.stage}">${j.stage==='evaluated'&&current(j)?(current(j).decision==='APPROVED'?'Approved':'Rejected'):labels[j.stage]}</span></span><strong>${e(dev(j).model)}</strong><p>${e(j.fault)}</p><span class="rtp-record-card-footer"><span>${e(displayDate(j.intake))}</span><strong>${money(current(j)?.charge)}</strong>${icon('chevron-right')}</span></button>`).join('')||'<div class="rtp-empty">No repair visits.</div>'}</div></section>`;
      return html;
    }
    html=`<div class="rtp-actions">${button('← Back to repairs','data-record-back="repairs"')}</div>${repairBanner(job)}`;
    const claims=job.claims,claim=claims[Number.isInteger(s.claimIndex)&&s.claimIndex<claims.length?s.claimIndex:claims.length-1];
    html+=`<section class="rtp-provenance"><div class="rtp-provenance-title"><span class="rtp-record-avatar">${icon('git-branch')}</span><div><h2>Repair provenance</h2></div></div><div class="rtp-tabs" role="tablist" aria-label="Provenance type">${['Why','Where','How'].map(t=>`<button type="button" id="rtp-tab-${t}" class="rtp-tab cursor-interaction" data-tab="${t}" role="tab" aria-selected="${s.recordTab===t}" aria-controls="rtp-evidence">${t} · ${t==='Why'?'Decision':t==='Where'?'Evidence':'Cost & history'}</button>`).join('')}</div><section id="rtp-evidence" role="tabpanel" aria-labelledby="rtp-tab-${s.recordTab}">`;
    if(claim)html+=`<label class="rtp-field rtp-decision-picker">View decision<select data-select="claim">${claims.map((cl,i)=>`<option value="${i}" ${cl===claim?'selected':''}>Revision ${i+1} — ${cl.decision==='APPROVED'?'Approved':'Rejected'}${i===claims.length-1?' (Latest)':''}</option>`).join('')}</select></label>`;
    if(s.recordTab==='Why')html+=claim?selectedRevision(job,claim):'<div class="rtp-empty">Awaiting inspection. No warranty decision has been recorded.</div>';
    if(s.recordTab==='Where'){
      html+=`<div class="rtp-evidence-path">${[['Customer',c.name,c.id],['Device',dev(job).model,dev(job).id],['Repair',job.fault,job.id],['Decision',claim?`Revision ${claims.indexOf(claim)+1}`:'Awaiting inspection',claim?.id??'—']].map(([label,value,id])=>`<div><small>${label} ${id}</small><strong>${e(value)}</strong></div>`).join('')}</div><div class="rtp-record-grid rtp-source-grid"><section class="rtp-source-card"><h3>${icon('calendar-days')} Device & intake</h3><dl><div><dt>Repair intake</dt><dd>${e(displayDate(claim?.intakeUsed||job.intake))}</dd></div><div><dt>Device purchase</dt><dd>${e(displayDate(claim?.purchaseUsed||dev(job).purchase))}</dd></div><div><dt>Warranty expiry</dt><dd>${e(displayDate(claim?.expiryUsed||dev(job).expiry))}</dd></div></dl></section><section class="rtp-source-card"><h3>${icon('scan-search')} Inspection evidence</h3>${claim?`<dl><div><dt>Decision reference</dt><dd>${claim.id}</dd></div><div><dt>Accidental damage</dt><dd>${claim.damage==='Y'?'Found':'Not found'}</dd></div><div><dt>Inspector</dt><dd>${e(staff.find(p=>p.id===claim.actor).name)}</dd></div></dl><p>${e(claim.findings)}</p>`:'<p>No inspection evidence yet.</p>'}</section></div>${claim?savedParts(claim.parts,claim.labor):''}`;
    }
    if(s.recordTab==='How'){
      if(claim)html+=`<div class="rtp-revision-columns rtp-how-columns"><section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h3>${icon('workflow')} Derivation</h3></div><ol class="rtp-derivation"><li><small>Saved inputs</small><strong>Parts + labor</strong><span>${money(totalParts(claim.parts))} + ${money(claim.labor)}</span></li><li><small>Warranty rule</small><strong>${claim.decision==='APPROVED'?'Warranty covers the repair':'Customer pays the repair total'}</strong><span>${e(decisionReason(job,claim))}</span></li><li><small>Result</small><strong>${money(claim.charge)}</strong></li></ol></section>${revisionCosts(claim)}</div>`;
      html+=`<section class="rtp-record-events"><h2>Change history</h2>${eventHistory(job.id)}</section>`;
    }
    return html+'</section></section>'+latestOutcome(job);
  }

  function decisionReason(job,claim) {return claim.justification||claim.reason||'';}
  function historyFilters(jobId) {const tables=[...new Set(s.events.filter(v=>v.job===jobId).flatMap(v=>v.rows.map(r=>r.table)))];return `<form data-form="history-filter"><div class="rtp-fields"><label class="rtp-field">Table<select name="table"><option value="">All tables</option>${tables.map(t=>`<option ${s.filters.table===t?'selected':''}>${t}</option>`).join('')}</select></label><label class="rtp-field">Staff<select name="actor"><option value="">All staff</option>${staff.filter(p=>p.selectable).map(p=>`<option value="${p.id}" ${Number(s.filters.actor)===p.id?'selected':''}>${e(p.name)}</option>`).join('')}</select></label>${field('From date','since',s.filters.since||'','date')}${field('Through date','until',s.filters.until||'','date')}</div><div class="rtp-actions"><button class="rtp-button cursor-interaction" type="submit">Apply</button></div></form>`;}
  function savedParts(parts,labor,title='Saved decision inputs') {
    return `<section class="rtp-estimate-panel rtp-saved-inputs"><div class="rtp-estimate-heading"><h3>${icon('package')} ${title}</h3><span>${parts.length} parts</span></div>${parts.map(p=>`<div class="rtp-draft-line"><span><strong>${e(p.name)}</strong><small>Quantity: ${p.qty} · Unit price: ${money(p.price)}</small></span><strong>${money(p.qty*p.price)}</strong></div>`).join('')||'<div class="rtp-empty">No parts assigned</div>'}<div class="rtp-estimate-body"><div class="rtp-inspection-costs"><div><span>Parts subtotal</span><strong>${money(totalParts(parts))}</strong></div><div><span>Labor</span><strong>${money(labor)}</strong></div><div class="rtp-estimate-total"><span>Total</span><strong>${money(totalParts(parts)+labor)}</strong></div></div></div></section>`;
  }
  function revisionCosts(cl) {
    const total=totalParts(cl.parts)+cl.labor,coverage=total-cl.charge;
    return `<section class="rtp-estimate-panel rtp-selected-costs"><div class="rtp-estimate-heading"><h3>${icon('receipt')} Cost breakdown</h3></div>${cl.parts.map(p=>`<div class="rtp-draft-line"><span><strong>${e(p.name)}</strong><small>Quantity: ${p.qty} · Unit price: ${money(p.price)}</small></span><strong>${money(p.qty*p.price)}</strong></div>`).join('')}<div class="rtp-estimate-body"><div class="rtp-snapshot-totals"><div><span>Parts subtotal</span><strong>${money(totalParts(cl.parts))}</strong></div><div><span>Labor</span><strong>${money(cl.labor)}</strong></div><div class="rtp-snapshot-total"><span>Repair total</span><strong>${money(total)}</strong></div><div class="rtp-warranty-deduction"><span>Warranty coverage</span><strong>${coverage?'− ':''}${money(coverage)}</strong></div><div class="rtp-snapshot-charge rtp-verdict-${cl.decision.toLowerCase()}"><span>Customer charge</span><strong>${money(cl.charge)}</strong></div></div></div></section>`;
  }
  function selectedRevision(job,cl) {
    const n=job.claims.indexOf(cl)+1;
    return `<div class="rtp-selected-revision" data-selected-revision="${n}"><div class="rtp-selected-heading"><span>Revision ${n}</span><span class="rtp-badge rtp-verdict-${cl.decision.toLowerCase()}">${cl.decision==='APPROVED'?'Approved':'Rejected'}</span></div><div class="rtp-revision-columns"><section class="rtp-estimate-panel"><div class="rtp-estimate-heading"><h3>${icon('scan-search')} Inspection record</h3></div><div class="rtp-estimate-body"><div class="rtp-proof-facts"><div><small>Warranty period</small><strong>${displayDate(cl.purchaseUsed)+' – '+displayDate(cl.expiryUsed)}</strong></div><div><small>Accidental damage</small><strong>${cl.damage==='Y'?'Found':'Not found'}</strong></div></div><div class="rtp-proof-reason"><small>Decision basis</small><p>${e(decisionReason(job,cl))}</p></div><div class="rtp-proof-notes"><small>Inspector notes</small><p>${e(cl.findings)}</p></div><div class="rtp-proof-author">${icon('user-round')}<div><strong>${e(staff.find(p=>p.id===cl.actor)?.name||'Recorded staff')}</strong><small>${e(displayDate(cl.time.slice(0,10)))} · ${e(cl.time.slice(11))}</small></div></div><span class="rtp-proof-rule">Rule ${e(cl.raw?.rule_version||'WARRANTY_V1')}</span></div></section>${revisionCosts(cl)}</div></div>`;
  }
  function latestOutcome(job) {
    const cl=current(job);
    return `<section class="rtp-final-outcome"><div class="rtp-estimate-heading"><h2>${icon('flag')} Latest outcome</h2><span>${cl?'Revision '+job.claims.length:labels[job.stage]}</span></div><div class="rtp-final-body"><span class="rtp-record-avatar">${icon(!cl?'clock-3':cl.decision==='APPROVED'?'shield-check':'shield-x')}</span><div><small>Warranty decision</small><strong>${cl?(cl.decision==='APPROVED'?'Approved':'Rejected'):'Awaiting inspection'}</strong></div><div class="rtp-final-charge"><small>Customer charge</small><strong>${money(cl?.charge)}</strong></div></div></section>`;
  }
  function eventHistory(jobId) {
    const f={},events=s.events.filter(v=>v.job===jobId&&(!f.actor||Number(f.actor)===v.actor)&&(!f.since||v.time.slice(0,10)>=f.since)&&(!f.until||v.time.slice(0,10)<=f.until)).map(v=>({...v,rows:v.rows.filter(r=>!f.table||r.table===f.table)})).filter(v=>v.rows.length);
    const value=(obj,key)=>{const v=obj?.[key];return v===null||v===undefined?'—':/charge|cost|price/.test(key)&&!isNaN(Number(v))?money(Math.round(Number(v)*100)):key==='accidental_damage'?(v==='Y'?'Found':'Not found'):e(typeof v==='object'?JSON.stringify(v):v);};
    return events.length?`<div class="rtp-event-timeline">${events.slice().reverse().map(v=>`<details class="rtp-business-event"><summary><span class="rtp-record-avatar">${icon('git-commit-horizontal')}</span><span><strong>${e(v.reason)}</strong><small>Event ${v.id} · ${e(staff.find(p=>p.id===v.actor)?.name||'Recorded staff')} · ${e(displayDate(v.time.slice(0,10)))} · ${e(v.time.slice(11))}</small></span><span class="rtp-event-count">${v.rows.length} changes</span>${icon('chevron-down')}</summary><div class="rtp-business-event-body">${v.rows.map(r=>`<section class="rtp-change-group"><div class="rtp-change-title"><h3>${e(r.table.toLowerCase().replaceAll('_',' '))}</h3><span class="rtp-badge">${r.operation==='INSERT'?'Added':r.operation==='DELETE'?'Removed':'Updated'}</span></div>${[...new Set([...Object.keys(r.before||{}),...Object.keys(r.after||{})])].map(key=>`<div class="rtp-field-change"><span>${e(key.replaceAll('_',' '))}</span><span><small>Before</small><strong>${value(r.before,key)}</strong></span><span class="rtp-change-direction">${icon('arrow-right')}</span><span><small>After</small><strong>${value(r.after,key)}</strong></span></div>`).join('')}<details class="rtp-raw-source"><summary>Source data</summary><div class="rtp-json"><div>Before<pre>${e(JSON.stringify(r.before,null,2))}</pre></div><div>After<pre>${e(JSON.stringify(r.after,null,2))}</pre></div></div></details></section>`).join('')}</div></details>`).join('')}</div>`:'<div class="rtp-empty">No recorded events match this view.</div>';
  }

  function render() {
    if(/^Estimate saved for repair #/.test(s.notice))s.notice='';
    root.querySelector('#rtp-nav').innerHTML=sections.map(([name,ic])=>`<button type="button" class="rtp-nav-button cursor-interaction" data-go="${name}" ${s.page===name?'aria-current="page"':''}>${icon(ic)}<span>${name}</span></button>`).join('');
    root.querySelector('.rtp-topbar').classList.add('rtp-topbar-page');
    root.querySelector('#rtp-location').innerHTML=intro(s.page);
    root.querySelector('.rtp-actor').dataset.role=person().role.toLowerCase().replaceAll(' ','-');
    root.querySelector('#rtp-actor').innerHTML=staff.filter(p=>p.selectable).map(p=>`<option data-role="${p.role.toLowerCase().replaceAll(' ','-')}" value="${p.id}" ${p.id===s.actor?'selected':''}>${e(p.role)} · ${e(p.name)}</option>`).join('');
    const content=allowed(s.page)?({'Home':home,'New repair':newRepair,'Manage repairs':manage,'Parts catalog':catalog,'Customer records':records}[s.page])():denied();
    main.innerHTML=(s.notice?`<div class="rtp-note" role="status" aria-live="polite" style="margin:0 0 18px">${e(s.notice)}</div>`:'')+content+(s.error?`<div class="rtp-error" role="alert">${e(s.error)}</div>`:'');
    if(globalThis.lucide) lucide.createIcons({attrs:{width:18,height:18}});
  }
  function nav(page) {s.page=page;s.recordsOpened=false;s.recordSearch='';s.actor=actorFor(({'Home':'Manager','New repair':'Front Desk','Manage repairs':'Manager','Parts catalog':'Supervisor','Customer records':'Manager'})[page]);s.selectedJob=null;s.estimateJob=null;s.confirmation=null;s.inspecting=false;s.claimIndex=null;s.notice='';s.error='';s.filters={};s.cart=[];s.inspectionDraft=null;if(page==='Manage repairs')s.queue='estimate';if(page==='Parts catalog'){s.priceDraft={part:'',price:'',reason:''};s.partSearch='';}s.step=1;void refresh();}
  root.addEventListener('click', ev => {
    const b=ev.target.closest('button');if(!b||!root.contains(b))return;
    if(b.getAttribute('type')==='submit') {ev.preventDefault();const form=b.closest('form');if(form?.reportValidity())form.dispatchEvent(new Event('submit',{bubbles:true,cancelable:true}));return;}
    s.error='';s.notice='';
    if(b.dataset.go) return nav(b.dataset.go);
    if(!allowed(s.page))return;
    if(b.dataset.mode) {s.customerMode=b.dataset.mode;s.deviceMode='new';s.draft.customerId=null;s.draft.deviceId=null;s.customerSearch='';}
    if(b.dataset.deviceMode) {s.deviceInitialized=true;s.deviceMode=b.dataset.deviceMode;s.draft.deviceId=null;}
    if(b.dataset.useCustomer) {s.deviceInitialized=false;s.draft.customerId=Number(b.dataset.useCustomer);const devices=s.devices.filter(d=>d.customer===s.draft.customerId);s.draft.deviceId=devices[0]?.id||null;s.deviceMode=devices.length?'existing':'new';}
    if(b.dataset.action==='change-customer') {s.draft.customerId=null;s.draft.deviceId=null;s.customerSearch='';s.deviceMode='new';}
    if(b.dataset.queue) {s.queue=b.dataset.queue;if(person().role!=='Manager')s.actor=actorFor(s.queue==='estimate'?'Supervisor':'Inspector');s.selectedJob=null;s.inspecting=false;s.inspectionDraft=null;s.cart=[];}
    if(b.dataset.recentJob) {const job=s.jobs.find(j=>j.id===Number(b.dataset.recentJob));s.selectedJob=job.id;s.estimateJob=null;s.page=job.stage==='evaluated'?'Customer records':'Manage repairs';s.queue=job.stage;s.selectedCustomer=cust(job).id;s.recordsOpened=true;s.cart=[];s.inspecting=false;s.claimIndex=null;s.notice='';s.error='';}
    if(b.dataset.openJob) {s.selectedJob=Number(b.dataset.openJob);s.estimateJob=null;s.inspectionDraft=null;s.cart=[];s.inspecting=false;}
    if(b.dataset.removePart) s.cart=s.cart.filter(p=>p.id!==Number(b.dataset.removePart));
    if(b.dataset.catalogPart&&['Supervisor','Manager'].includes(person().role))s.priceDraft={part:b.dataset.catalogPart,price:'',reason:''};
    if(b.dataset.historyScope)s.deletedOnly=b.dataset.historyScope==='deleted';
    if(b.dataset.recordCustomer){s.selectedCustomer=Number(b.dataset.recordCustomer);s.recordsOpened=true;s.selectedJob=null;}
    if(b.dataset.recordJob){s.selectedJob=Number(b.dataset.recordJob);s.claimIndex=null;s.recordTab='Why';s.filters={};}
    if(b.dataset.recordBack){s.selectedJob=null;s.claimIndex=null;if(b.dataset.recordBack==='customers')s.recordsOpened=false;}
    if(b.dataset.tab) s.recordTab=b.dataset.tab;
    if(b.dataset.action==='another') {s.confirmation=null;s.customerMode='new';s.deviceMode='new';s.draft=defaults().draft;s.customerSearch='';}
    if(b.dataset.action==='close-job') {s.selectedJob=null;s.cart=[];s.inspecting=false;}
    if(b.dataset.action==='start-inspection'&&['Inspector','Manager'].includes(person().role)){s.inspecting=true;s.inspectionDraft=null;}
    void refresh();
  });
  root.addEventListener('change',ev=>{
    if(ev.target.id==='rtp-actor') {
      s.actor=Number(ev.target.value);s.selectedJob=null;s.estimateJob=null;s.confirmation=null;s.inspecting=false;s.inspectionDraft=null;if(s.page==='Manage repairs'&&person().role==='Inspector')s.queue='inspection';if(s.page==='Manage repairs'&&person().role==='Supervisor')s.queue='estimate';s.step=1;s.draft=defaults().draft;s.customerMode='new';s.deviceMode='new';s.cart=[];s.claimIndex=null;s.filters={};s.error='';s.notice='';s.recordSearch='';s.customerSearch='';s.jobSearch='';s.selectedCustomer=null;s.recordsOpened=false;s.recordTab='Why';s.priceDraft={part:'',price:'',reason:''};void refresh();return;
    }
    if(ev.target.dataset.select==='record-customer') {s.selectedCustomer=Number(ev.target.value);s.selectedJob=null;s.claimIndex=null;s.filters={};}
    if(ev.target.dataset.select==='record-job') {s.selectedJob=Number(ev.target.value);s.claimIndex=null;s.filters={};}
    if(ev.target.dataset.select==='claim')s.claimIndex=Number(ev.target.value);
    if(ev.target.dataset.select==='catalog-part')s.priceDraft={part:ev.target.value,price:'',reason:''};
    if(ev.target.dataset.select==='intake-device')s.draft.deviceId=Number(ev.target.value)||null;
    if(ev.target.dataset.action==='deleted-filter')s.deletedOnly=ev.target.checked;
    if(ev.target.dataset.select||ev.target.dataset.action==='deleted-filter') {void refresh();}
  });
  root.addEventListener('input',ev=>{
    if(ev.target.closest('[data-form="price"]')&&s.priceDraft&&['price','reason'].includes(ev.target.name)){s.priceDraft[ev.target.name]=ev.target.value;persist();}
    if(ev.target.closest('[data-form="inspect"]')&&s.inspectionDraft&&['damage','findings'].includes(ev.target.name)) {s.inspectionDraft[ev.target.name]=ev.target.value;persist();}
    if(ev.target.closest('[data-form="save-estimate"]')) {
      if(ev.target.name==='labor')s.labor=ev.target.value;
      if(ev.target.name==='reason')s.estimateReason=ev.target.value;
      const labor=parseMoney(s.labor),parts=totalParts(s.cart.map(line=>({...s.parts.find(p=>p.id===line.id),qty:line.qty})));
      root.querySelector('#rtp-draft-labor').textContent=labor===null?'Enter a valid amount':money(labor);
      root.querySelector('#rtp-draft-total').textContent=labor===null?'—':money(parts+labor);
      persist();
    }
    if(s.page==='New repair'&&ev.target.name) {s.draft[ev.target.name]=ev.target.value;persist();}
    const key=ev.target.dataset.search;if(!key)return;
    if(key==='intake') {s.customerSearch=ev.target.value;root.querySelector('#rtp-customer-matches').innerHTML=customerMatches();}
    if(key==='parts') {s.partSearch=ev.target.value;root.querySelector('#rtp-parts-table').innerHTML=catalogTable();}
    if(key==='jobs') {s.jobSearch=ev.target.value;const q=s.jobSearch.toLowerCase();root.querySelector('#rtp-job-matches').innerHTML=jobMatches(s.jobs.filter(j=>j.stage===s.queue&&`${j.id} ${cust(j).name} ${dev(j).serial}`.toLowerCase().includes(q)));}
    if(key==='records') {s.recordSearch=ev.target.value;root.querySelector('#rtp-record-results').innerHTML=customerRecordCards();}
    if(globalThis.lucide) lucide.createIcons({attrs:{width:18,height:18}});
    persist();
  });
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

  function parseMoney(text) {if(!/^\d+(\.\d{1,2})?$/.test(text))return null;const [whole,fraction='']=text.split('.');const value=Number(whole)*100+Number(fraction.padEnd(2,'0'));return Number.isSafeInteger(value)&&value>=0&&value<=999999999999?value:null;}
  bootstrap();
})();
