(() => {
  const root = document.querySelector('#wf');
  if (!root) return;
  const $ = id => root.querySelector('#wf-' + id);
  const config = JSON.parse(root.dataset.config);
  const {statuses: names, labels: t} = config;
  const layer = root.querySelector('#wf_layer');
  const canvas = $('canvas'), viewport = $('viewport'), table = $('table');
  const svg = canvas.querySelector('svg'), group = svg.querySelector('g');
  const initial = new Set(config.edges.map(edge => edge.join(':')));
  const ids = [...new Set([0, ...config.edges.flatMap(([a,b]) => [a,b])])];
  const storageKey = 'avw-layout-' + config.tracker_id + '-' + config.role_id;
  let positions = {};
  try {
    const savedPositions = JSON.parse(localStorage.getItem(storageKey)) || {};
    for (const id of ids) {
      const pos = savedPositions[id];
      if (Number.isFinite(pos?.x) && Number.isFinite(pos?.y)) positions[id] = pos;
    }
  } catch {}
  let draft = {ids: [...ids], edges: new Set(initial), permissions: new Map(), positions};
  let fieldMode = config.display === "fields";
  let matrix = initial.size > 90 || ids.length > 25;
  let selected = null, zoom = 1, saved = false;
  const undo = [], redo = [];
  if ([...layer.options].some(o => o.value === config.layer)) layer.value = config.layer;
  const node = (tag, text, cls) => {
    const el = document.createElement(tag);
    if (text != null) el.textContent = text;
    if (cls) el.className = cls;
    return el;
  };
  const button = (text, click, cls) => {
    const el = node('button', text, cls);
    el.onclick = click;
    return el;
  };
  const key = (a,b) => [a,b,layer.value].join(':');
  const decode = k => { const [a,b,l] = k.split(':'); return [+a,+b,l]; };
  const changes = () => [
    ...[...draft.edges].filter(k => !initial.has(k)).map(k => [...decode(k), true]),
    ...[...initial].filter(k => !draft.edges.has(k)).map(k => [...decode(k), false])
  ];
  const layerNames = Object.fromEntries([...layer.options].map(o => [o.value,o.text]));
  const describe = ([a,b,l]) => names[a] + ' → ' + names[b] + ' · ' + layerNames[l];
  // Field permissions belong to a status, independently of transition conditions.
  const fields = config.fields;
  const fieldKeys = Object.keys(fields).sort((a,b) => fields[a].name.localeCompare(fields[b].name));
  const fieldPanel = $('fields-panel'), fieldDialog = $('field-dialog');
  const fieldFilters = {all:false, outside:false, matrix:false, query:'', type:'', page:0};
  const permissionKey = (id,f) => id+':'+f;
  const originalRule = (id,f) => config.rules[f]?.[id] || '';
  const rule = (id,f) => draft.permissions.get(permissionKey(id,f)) ?? originalRule(id,f);
  const ruleText = val => t[val || 'normal'];
  const fieldDelta = () => [...draft.permissions].map(([key,val]) => {
    const [id,f] = key.split(':');
    return [+id,f,val];
  });
  const inUse = () => new Set([...config.used,...draft.ids.filter(Boolean)]);
  function fieldStates() {
    const active = inUse();
    return Object.keys(names).map(Number).filter(i => i && active.has(i)!==fieldFilters.outside)
      .sort((a,b) => names[a].localeCompare(names[b],undefined,{numeric:true}));
  }
  function applyRules(rows) {
    if (!rows.length) return;
    edit(() => {
      for (const [id,f,val] of rows) {
        const k = permissionKey(id,f);
        if (val === originalRule(id,f)) draft.permissions.delete(k);
        else draft.permissions.set(k,val);
      }
    });
  }
  function dropdown(options,value,title,change) {
    const el = node('select');
    el.setAttribute('aria-label',title);
    options.forEach(([key,name]) => el.add(new Option(name,key)));
    el.value = String(value);
    el.onchange = () => change(el.value);
    return el;
  }
  function searchBox(title,query,change) {
    const el = node('input');
    el.type='search';
    el.placeholder=title;
    el.setAttribute('aria-label',title);
    el.value=query;
    el.oninput=()=>change(el.value);
    return el;
  }
  function fieldLabel(f) {
    const meta=fields[f], el=node('div',null,'fp-name');
    el.append(node('strong',meta.name));
    const details=[meta.custom ? t.custom+' #'+f : t.core];
    if (meta.required) details.push(t.fixed);
    if (meta.hidden) details.push(t.hidden);
    el.append(node('small',details.join(' · ')));
    return el;
  }
  function optionsFor(f) {
    return ['', 'readonly', ...(fields[f]?.required ? [] : ['required'])].map(v=>[v,ruleText(v)]);
  }
  function showFields() {
    const states=fieldStates(), active=inUse();
    const outsideCount=fieldKeys.reduce((n,f)=>n+Object.keys(names).filter(id=>+id && !active.has(+id) && rule(+id,f)).length,0);
    const counts=new Map(fieldKeys.map(f=>{
      const c={readonly:0,required:0};
      for (const id of states) if (rule(id,f)) c[rule(id,f)]++;
      return [f,c];
    }));
    const configured=fieldKeys.filter(f=>counts.get(f).readonly || counts.get(f).required);
    const controls=node('div',null,'fp-tools'), content=node('div',null,'fp-results');
    const toggle=button((fieldFilters.all?t.configured:t.allFields)+' ('+(fieldFilters.all?configured.length:fieldKeys.length)+')',
      ()=>{ fieldFilters.all=!fieldFilters.all; showFields(); });
    const create=button('＋ '+t.configure,()=>openField(), 'primary');
    const bulk=button(t.bulk,()=>bulkRules(false));
    const copy=button(t.copy,()=>bulkRules(true));
    create.disabled=bulk.disabled=!states.length;
    copy.disabled=states.length<2;
    const mode=button(fieldFilters.matrix?t.list:t.matrix,()=>{fieldFilters.matrix=!fieldFilters.matrix;showFields();});
    controls.append(create,bulk,copy,mode);
    const filters=node('div',null,'fp-tools');
    const pageSize=16;
    const pages=Math.ceil(states.length/pageSize);
    fieldFilters.page=Math.max(0,Math.min(fieldFilters.page,pages-1));
    const offset=fieldFilters.page*pageSize;
    const columns=states.slice(offset,offset+pageSize);
    if (fieldFilters.matrix && pages>1) {
      const prev=button('←',()=>{fieldFilters.page--;showFields();});
      const next=button('→',()=>{fieldFilters.page++;showFields();});
      prev.disabled=fieldFilters.page===0;
      next.disabled=fieldFilters.page===pages-1;
      controls.append(prev,node('span',(offset+1)+'–'+(offset+columns.length)+' / '+states.length),next);
    }
    filters.append(searchBox(t.search+' · '+t.selectFields,fieldFilters.query,v=>{fieldFilters.query=v;results();}),
      dropdown([['',t.allTypes],['core',t.core],['custom',t.custom]],fieldFilters.type,t.allTypes,v=>{fieldFilters.type=v;results();}),toggle);
    const scope=button(fieldFilters.outside?'← '+t.active:t.other+' ('+outsideCount+')',()=>{
      fieldFilters.page=0;
      fieldFilters.outside=!fieldFilters.outside;
      fieldFilters.all=false;
      fieldFilters.query=fieldFilters.type='';
      showFields();
    },'fp-outside');
    const heading=node('div',null,'fp-tools');
    heading.append(node('strong',(fieldFilters.outside?t.outside:t.active)+' · '+states.length),scope);
    fieldPanel.replaceChildren(controls,heading);
    if (fieldFilters.outside) fieldPanel.append(node('p',t.outsideHint,'fp-note'));
    fieldPanel.append(filters,content);
    function results() {
      const shown=(fieldFilters.all?fieldKeys:configured).filter(f=>
        (!fieldFilters.type || fields[f].custom===(fieldFilters.type==='custom')) &&
        fields[f].name.toLocaleLowerCase().includes(fieldFilters.query.trim().toLocaleLowerCase()));
      content.replaceChildren();
      if (!states.length || !shown.length) {
        content.append(node('p',states.length?t.emptyFields:t.noStates,'fp-note'));
        return;
      }
      const grid=node('table',null,'fp-table'+(fieldFilters.matrix?' fp-matrix':''));
      const head=node('tr');
      head.append(node('th',t.field));
      if (fieldFilters.matrix) columns.forEach(id=>head.append(node('th',names[id])));
      else head.append(node('th',t.readonly),node('th',t.required),node('th',''));
      grid.append(head);
      for (const f of shown) {
        const row=node('tr'), title=node('td');
        title.append(fieldLabel(f));
        row.append(title);
        if (fieldFilters.matrix) {
          for (const id of columns) {
            const cell=node('td'), val=rule(id,f);
            const select=dropdown(optionsFor(f),val,fields[f].name+' · '+names[id],v=>{
              const x=content.scrollLeft,y=content.scrollTop;
              applyRules([[id,f,v]]);
              const next=fieldPanel.querySelector('.fp-results');
              next.scrollTo(x,y);
            });
            select.disabled=fields[f].hidden;
            select.className='fp-'+val;
            if (val!==originalRule(id,f)) cell.className='fp-changed';
            cell.append(select);
            row.append(cell);
          }
        } else {
          for (const v of ['readonly','required']) {
            const cell=node('td'), n=counts.get(f)[v];
            const badge=n && !fields[f].hidden ?
              button(n,()=>openField(f,null,v),'fp-tag fp-'+v) : node('span',n || '—');
            badge.setAttribute('aria-label',fields[f].name+' · '+ruleText(v)+' ('+n+')');
            badge.title=states.filter(i=>rule(i,f)===v).map(i=>names[i]).join(', ');
            cell.append(badge);
            row.append(cell);
          }
          const action=node('td'), open=button(t.edit,()=>openField(f));
          open.disabled=fields[f].hidden;
          action.append(open);
          row.append(action);
        }
        grid.append(row);
      }
      content.append(grid);
    }
    results();
  }

  function dialogFrame(title) {
    const body=node('div',null,'fp-body'), footer=node('div',null,'wf-row');
    const apply=button(t.apply,()=>{},'primary');
    apply.disabled=true;
    footer.append(button(t.cancel,()=>fieldDialog.close()),apply);
    fieldDialog.replaceChildren(node('h3',title),body,footer);
    if (!fieldDialog.open) fieldDialog.showModal();
    return {body,apply};
  }
  function openField(f,state,initialFilter='*') {
    if (!f && !state) {
      const {body,apply}=dialogFrame(t.configure);
      apply.hidden=true;
      const list=node('div',null,'fp-scroll');
      function filter(q) {
        list.replaceChildren();
        for (const key of fieldKeys.filter(k=>fields[k].name.toLocaleLowerCase().includes(q.toLocaleLowerCase()))) {
          const btn=button('',()=>openField(key),'fp-pick');
          btn.append(fieldLabel(key));
          btn.disabled=fields[key].hidden;
          list.append(btn);
        }
      }
      const input=searchBox(t.search,'',filter);
      body.append(input,list);
      filter('');
      input.focus();
      return;
    }
    const {body,apply}=dialogFrame(state?t.byState+' · '+names[state]:fields[f].name);
    const pending=new Map();
    const rows=(state?fieldKeys:fieldStates()).map(k=>[state || k,f || k]);
    const list=node('div',null,'fp-scroll');
    let query='', filter=initialFilter;
    const value=(i,k)=>pending.get(permissionKey(i,k))?.[2] ?? rule(i,k);
    const visible=()=>rows.filter(([i,k])=>(state?fields[k].name:names[i]).toLocaleLowerCase().includes(query.toLocaleLowerCase())
      && (filter==='*' || value(i,k)===filter));
    function set(i,k,val) {
      if (fields[k].hidden || (fields[k].required && val==='required')) return;
      const key=permissionKey(i,k);
      if (rule(i,k)===val) pending.delete(key);
      else pending.set(key,[i,k,val]);
    }
    function renderRows() {
      const y=list.scrollTop;
      list.replaceChildren();
      for (const [i,k] of visible()) {
        const row=node('div',null,'fp-row');
        row.append(state?fieldLabel(k):node('span',names[i]));
        if (fields[k].hidden) row.append(node('small',t.hidden));
        else {
          const group=node('div',null,'wf-group');
          for (const [v,label] of optionsFor(k)) {
            const btn=button(label,()=>{set(i,k,v);renderRows();},'fp-'+v);
            btn.ariaPressed=String(value(i,k)===v);
            group.append(btn);
          }
          row.append(group);
        }
        if (pending.has(permissionKey(i,k))) row.classList.add('fp-changed');
        list.append(row);
      }
      if (!list.children.length) list.append(node('p',t.emptyFields,'fp-note'));
      list.scrollTop=y;
      apply.disabled=!pending.size;
      apply.textContent=t.apply+' ('+pending.size+')';
    }
    const bar=node('div',null,'fp-tools');
    const search=searchBox(t.search+' · '+(state?t.selectFields:t.states),'',v=>{query=v;renderRows();});
    bar.append(search,dropdown([['*',t.allRules],...optionsFor(f)],filter,t.rule,v=>{filter=v;renderRows();}));
    body.append(bar);
    if (f) {
      const mass=node('div',null,'fp-tools');
      mass.append(node('small',t.applyFiltered));
      for (const [v,label] of optionsFor(f)) mass.append(button(label,()=>{visible().forEach(([i,k])=>set(i,k,v));renderRows();}));
      body.append(mass);
      if (fields[f].required) body.append(node('small',t.fixed));
    }
    body.append(list);
    renderRows();
    apply.onclick=()=>{fieldDialog.close();applyRules([...pending.values()]);};
    search.focus();
  }

  function bulkRules(copy) {
    const {body,apply}=dialogFrame(copy?t.copy:t.bulk);
    const states=fieldStates();
    const editable=fieldKeys.filter(f=>!fields[f].hidden);
    const selected=new Set(), targets=new Set();
    let source=states[0], val='readonly', updates=[];
    const columns=node('div',null,'fp-columns');
    function update() {
      updates=[];
      for (const f of copy?editable:selected) {
        const next=copy?rule(source,f):val;
        if (next==='required' && fields[f].required) continue;
        for (const i of targets) if (rule(i,f)!==next) updates.push([i,f,next]);
      }
      apply.disabled=!updates.length;
      apply.textContent=t.apply+' ('+updates.length+')';
    }
    function checklist(title,items,basket,label) {
      const section=node('div'),list=node('div',null,'fp-scroll');
      let shown=[],q='';
      function renderList() {
        shown=items.filter(k=>!(copy && k===source) && label(k).toLocaleLowerCase().includes(q.toLocaleLowerCase()));
        list.replaceChildren(...shown.map(k=>{
          const row=node('label'), box=node('input');
          box.type='checkbox';
          box.checked=basket.has(k);
          box.onchange=()=>{box.checked?basket.add(k):basket.delete(k);update();};
          row.append(box,label(k));
          return row;
        }));
      }
      const tools=node('div',null,'fp-tools');
      tools.append(button(t.selectAll,()=>{shown.forEach(i=>basket.add(i));renderList();update();}),
                   button(t.clear,()=>{basket.clear();renderList();update();}));
      section.append(node('strong',title),searchBox(t.search,'',v=>{q=v;renderList();}),tools,list);
      columns.append(section);
      renderList();
      return renderList;
    }
    const bar=node('div',null,'fp-tools');
    bar.append(node('strong',copy?t.source:t.rule));
    if (!copy) checklist(t.selectFields,editable,selected,f=>fields[f].name);
    const refresh=checklist(t.targets,states,targets,i=>names[i]);
    if (copy) bar.append(dropdown(states.map(i=>[i,names[i]]),source,t.source,v=>{
      source=+v; targets.delete(source); refresh(); update();
    }));
    else bar.append(dropdown(optionsFor(),val,t.rule,v=>{val=v;update();}));
    body.append(bar,node('p',copy?t.replace:t.skip,'fp-note'),columns);
    apply.onclick=()=>{fieldDialog.close();applyRules(updates);};
  }

  function edit(fn) {
    undo.push(structuredClone(draft));
    if (undo.length > 60) undo.shift();
    redo.length = 0;
    fn();
    render();
  }
  function restore(from,to) {
    if (!from.length) return;
    to.push(draft);
    draft = from.pop();
    render();
  }
  $('undo').onclick = () => restore(undo,redo);
  $('redo').onclick = () => restore(redo,undo);
  $('graph').onclick = () => { fieldMode = false; matrix = false; render(); };
  $('grid').onclick = () => { fieldMode = false; matrix = true; render(); };
  $('fields').onclick = () => { fieldMode = true; render(); };
  $('layout').onclick = () => edit(() => { draft.positions = {}; zoom = 1; viewport.scrollTo(0,0); });
  $('zoom-in').onclick = () => { zoom = Math.min(1.6,zoom + .15); draw(); };
  $('zoom-out').onclick = () => { zoom = Math.max(.25,zoom - .15); draw(); };
  $('full').onclick = () => root.classList.toggle('expanded');
  layer.onchange = () => render();
  root.querySelectorAll('[data-close]').forEach(b => b.onclick = () => b.closest('dialog').close());
  function visibleIds() { return draft.ids.filter(id => id || layer.value === 'always'); }
  function projectList(delta) {
    const groups = new Set(draft.permissions.size ? [] : delta.map(([a]) => a ? 1 : 0));
    return [...new Map(config.projects.flatMap((rows,i) => !groups.size || groups.has(i) ? rows : []))
      .values()].sort((a,b) => a.localeCompare(b));
  }
  function render() {
    selected = null;
    $('remove').hidden = true;
    const delta = changes();
    $('undo').disabled = !undo.length;
    $('redo').disabled = !redo.length;
    const count = delta.length + draft.permissions.size;
    $('save').disabled = !count;
    $('dirty').textContent = count ? t.pending + ' · ' + count : '';
    const connected = new Set([...draft.edges].flatMap(k => decode(k).slice(0,2)));
    const detached = draft.ids.filter(i => i && !connected.has(i));
    $('unlinked').hidden = !detached.length;
    $('unlinked').textContent = t.unlinked + ' ' + detached.map(i => names[i]).join(', ');
    $('states').parentElement.hidden=fieldMode;
    $('count').hidden=fieldMode;
    $('states').textContent = draft.ids.length - 1;
    $('count').textContent = t.transitions + ' · ' + draft.edges.size;
    $('projects').textContent = t.projects + ' · ' + projectList(delta).length;
    for (const opt of layer.options) {
      opt.text = layerNames[opt.value] + ' (' + [...draft.edges].filter(k => k.endsWith(':'+opt.value)).length + ')';
    }
    $('hint').textContent = (matrix ? t.grid_hint : t.hint) + (layer.value === 'always' ? '' : ' ' + t.additional);
    $('fields').ariaPressed = String(fieldMode);
    fieldPanel.hidden = !fieldMode;
    $('add').hidden = layer.hidden = fieldMode;
    $('hint').hidden = fieldMode;
    $('graph').ariaPressed = String(!fieldMode && !matrix);
    $('grid').ariaPressed = String(!fieldMode && matrix);
    for (const id of ['layout','zoom-in','zoom-out']) $(id).hidden = fieldMode || matrix;
    canvas.hidden = fieldMode || matrix;
    table.hidden = fieldMode || !matrix;
    viewport.classList.toggle('grid',fieldMode || matrix);
    if (fieldMode) { showFields(); return; }
    if (matrix) buildTable(); else draw();
  }
  function buildTable() {
    const x = viewport.scrollLeft, y = viewport.scrollTop;
    const fragment = document.createDocumentFragment();
    const targets = draft.ids.filter(Boolean);
    const head = node('tr');
    head.append(node('th','↓  →'));
    targets.forEach(id => head.append(node('th',names[id])));
    fragment.append(head);
    for (const a of visibleIds()) {
      const row = node('tr'), header = node('th');
      header.append(button(names[a], () => {
        const keys = targets.filter(b => a !== b).map(b => key(a,b));
        if (!keys.length) return;
        const all = keys.every(k => draft.edges.has(k));
        edit(() => keys.forEach(k => all ? draft.edges.delete(k) : draft.edges.add(k)));
      }));
      row.append(header);
      for (const b of targets) {
        const td = node('td');
        if (a !== b) {
          const k = key(a,b), on = draft.edges.has(k);
          const box = button(on ? '✓' : '', () => edit(() => on ? draft.edges.delete(k) : draft.edges.add(k)));
          box.ariaPressed = String(on);
          box.title = describe(decode(k));
          box.setAttribute('aria-label',box.title);
          if (initial.has(k) !== on) box.className = on ? 'added' : 'removed';
          td.append(box);
        } else td.textContent = '—';
        row.append(td);
      }
      fragment.append(row);
    }
    table.replaceChildren(fragment);
    viewport.scrollTo(x,y);
  }

  // Group by shortest distance from a new issue. Wrap wide levels.
  const width = 196, height = 60;
  function arrange() {
    const depth = new Map([[0,0]]);
    const children = new Map();
    for (const k of draft.edges) {
      const [a,b] = decode(k);
      if (!children.has(a)) children.set(a,[]);
      children.get(a).push(b);
    }
    depth.forEach((level,id) => {
      for (const b of children.get(id) || []) if (!depth.has(b)) depth.set(b,level + 1);
    });
    const levels = [];
    const last = Math.max(...depth.values()) + 1;
    for (const id of draft.ids) (levels[depth.get(id) ?? last] ||= []).push(id);
    const columns = Math.max(2,Math.min(6,Math.floor(viewport.clientWidth / 242)));
    let y = 42;
    const used = draft.ids.map(i => draft.positions[i]).filter(Boolean);
    for (const level of levels) {
      if (!level) continue;
      for (let i=0;i<level.length;i+=columns) {
        const row = level.slice(i,i+columns);
        row.forEach((id,j) => {
          if (draft.positions[id]) return;
          const x = Math.max(24,(viewport.clientWidth - row.length * 242)/2 + 23) + j * 242;
          let top = y;
          while (used.some(p => Math.abs(p.x-x)<width+12 && Math.abs(p.y-top)<height+16)) top += 136;
          const pos = {x, y:top};
          draft.positions[id] = pos;
          used.push(pos);
        });
        y += 136;
      }
    }
  }
  const lines = new Map();
  function path(a,b) {
    const start = draft.positions[a], end = draft.positions[b];
    const dx = end.x - start.x, dy = end.y - start.y;
    const vertical = Math.abs(dy) >= height+10;
    const sx = vertical ? 0 : Math.sign(dx)*width/2;
    const sy = vertical ? Math.sign(dy)*height/2 : 0;
    const shift = draft.edges.has(key(b,a)) ? 13 : 0;
    const x = start.x+width/2+sx+(vertical ? Math.sign(dy)*shift : 0);
    const y = start.y+height/2+sy+(vertical ? 0 : Math.sign(dx)*(shift || 18));
    const ex = x+dx-2*sx, ey = y+dy-2*sy;
    const cx = vertical ? 0 : (ex-x)/2, cy = vertical ? (ey-y)/2 : 0;
    return 'M'+x+' '+y+' C'+(x+cx)+' '+(y+cy)+' '+(ex-cx)+' '+(ey-cy)+' '+ex+' '+ey;
  }
  function extent() {
    const points = draft.ids.map(id => draft.positions[id]);
    canvas.style.width = Math.max(viewport.clientWidth/zoom-1,Math.max(...points.map(p=>p.x))+width+40)+'px';
    canvas.style.height = Math.max(viewport.clientHeight/zoom-1,Math.max(...points.map(p=>p.y))+height+60)+'px';
  }
  function choose(k) {
    selected = k;
    lines.forEach((line,id) => line.classList.toggle('chosen',k===id));
    $('remove').hidden = !k;
    $('hint').textContent = k ? describe(decode(k)) : t.hint + (layer.value === 'always' ? '' : ' ' + t.additional);
  }
  $('remove').onclick = () => { if (selected) edit(() => draft.edges.delete(selected)); };
  function draw() {
    arrange();
    try { localStorage.setItem(storageKey,JSON.stringify(Object.fromEntries(draft.ids.map(i=>[i,draft.positions[i]])))); } catch {}
    canvas.style.zoom = zoom;
    extent();
    group.replaceChildren();
    lines.clear();
    canvas.querySelectorAll('.wf-card').forEach(el => el.remove());
    svg.onclick = e => { if (e.target===svg) choose(null); };
    for (const k of draft.edges) {
      const [a,b,l] = decode(k);
      if (l !== layer.value || (a===0 && l!=='always')) continue;
      const line = document.createElementNS(svg.namespaceURI,'path');
      line.setAttribute('d',path(a,b));
      line.setAttribute('marker-end','url(#wf-arrow)');
      line.classList.toggle('added',!initial.has(k));
      line.onclick = () => choose(k);
      group.append(line);
      lines.set(k,line);
    }
    for (const id of visibleIds()) {
      const card = node('div',null,'wf-card');
      card.dataset.id = id;
      card.style.left = draft.positions[id].x+'px';
      card.style.top = draft.positions[id].y+'px';
      const text = node('span',names[id]);
      text.title = names[id];
      const port = button('+', e => { if (!e.detail) picker(id); }, 'wf-port');
      port.title = t.connect+' · '+names[id];
      card.append(text,port);
      if (id) {
        const n = fieldKeys.filter(f=>rule(id,f)).length;
        const link = button(t.selectFields+' · '+n,()=>openField(null,id),'fp-card');
        link.title = t.byState+' '+names[id];
        card.classList.add('has-fields');
        card.append(link);
      }
      if (id && ![...draft.edges].some(k => decode(k).slice(0,2).includes(id))) {
        const remove = button('×',() => edit(() => {draft.ids = draft.ids.filter(i=>i!==id);}), 'wf-drop');
        remove.title = t.remove_state;
        card.append(remove);
        card.classList.add('detached');
      }
      card.onpointerdown = e => drag(e,id,card,port);
      card.onpointerenter = () => lines.forEach((line,k) => line.classList.toggle('dim',!decode(k).slice(0,2).includes(id)));
      card.onpointerleave = () => lines.forEach(line => line.classList.remove('dim'));
      canvas.append(card);
    }
    choose(selected);
  }
  function drag(e,id,card,port) {
    if (e.button !== 0 || !e.isPrimary || e.target.closest('.wf-drop,.fp-card')) return;
    const connecting = e.target === port;
    const start = draft.positions[id];
    let moved = false, pos, target;
    choose(null);
    const ghost = document.createElementNS(svg.namespaceURI,'path');
    ghost.classList.add('ghost');
    ghost.setAttribute('marker-end','url(#wf-arrow)');
    if (connecting) group.append(ghost);
    card.setPointerCapture(e.pointerId);
    card.onpointermove = event => {
      const dx = (event.clientX-e.clientX)/zoom, dy = (event.clientY-e.clientY)/zoom;
      if (!moved && Math.hypot(dx,dy)<4) return;
      moved = true;
      if (connecting) {
        const rect = canvas.getBoundingClientRect();
        ghost.setAttribute('d','M'+(start.x+width)+' '+(start.y+height/2)+' L'+(event.clientX-rect.x)/zoom+' '+(event.clientY-rect.y)/zoom);
        target?.classList.remove('target');
        target = document.elementFromPoint(event.clientX,event.clientY)?.closest('.wf-card');
        if (target === card || !Number(target?.dataset.id)) target = null;
        target?.classList.add('target');
      } else {
        pos = {x:Math.max(14,start.x+dx),y:Math.max(14,start.y+dy)};
        card.style.left = pos.x+'px';
        card.style.top = pos.y+'px';
        draft.positions[id] = pos;
        lines.forEach((line,k) => {
          const [a,b] = decode(k);
          if (a===id || b===id) line.setAttribute('d',path(a,b));
        });
        draft.positions[id] = start;
      }
    };
    card.onpointerup = card.onpointercancel = event => {
      card.onpointermove = card.onpointerup = card.onpointercancel = null;
      ghost.remove();
      target?.classList.remove('target');
      if (event.type === 'pointercancel') return draw();
      if (!connecting && moved) edit(() => {draft.positions[id]=pos;});
      if (connecting && !moved) picker(id);
      if (connecting && target) {
        const k = key(id,+target.dataset.id);
        if (!draft.edges.has(k)) edit(() => draft.edges.add(k));
        else choose(k);
      }
    };
  }
  function picker(origin) {
    const select = $('origin'), search = $('search'), options = $('options');
    const chosen = new Set();
    select.replaceChildren(...visibleIds().map(i => new Option(names[i],i)),new Option(t.detached,''));
    select.value = origin ?? '';
    search.value = '';
    function count() {
      $('insert').disabled = !chosen.size;
      $('insert').textContent = $('add').textContent+' ('+chosen.size+')';
    }
    function list() {
      const query = search.value.toLocaleLowerCase().trim();
      const items = Object.keys(names).map(Number).filter(i => i && (select.value === '' ?
        !draft.ids.includes(i) : i !== +select.value && !draft.edges.has(key(+select.value,i))));
      options.replaceChildren(...items.filter(i => names[i].toLocaleLowerCase().includes(query))
        .sort((a,b) => names[a].localeCompare(names[b],undefined,{numeric:true})).map(i => {
          const label = node('label'), box = node('input');
          box.type='checkbox';
          box.checked=chosen.has(i);
          box.onchange = () => { box.checked ? chosen.add(i) : chosen.delete(i); count(); };
          label.append(box,names[i]);
          return label;
        }));
      if (!options.children.length) options.append('—');
      count();
    }
    select.onchange = () => { chosen.clear(); list(); };
    search.oninput = list;
    $('insert').onclick = () => {
      $('picker').close();
      edit(() => {
        for (const id of chosen) {
          if (!draft.ids.includes(id)) draft.ids.push(id);
          if (select.value !== '') draft.edges.add(key(+select.value,id));
        }
      });
      if (!matrix) canvas.querySelector('[data-id="'+[...chosen].at(-1)+'"]')?.scrollIntoView({block:'nearest',inline:'nearest'});
    };
    list();
    $('picker').showModal();
    search.focus();
  }
  $('add').onclick = () => picker(visibleIds()[0]);
  function review(save) {
    const delta = save ? changes() : [];
    const added = delta.filter(row => row[3]).length;
    $('summary').textContent = save ? t.adds+' · '+added+'    /    '+t.drops+' · '+(delta.length-added) : '';
    if (save && draft.permissions.size) {
      const permissionsSummary=t.countChanges+' · '+draft.permissions.size;
      $('summary').textContent=delta.length ? $('summary').textContent+' / '+permissionsSummary : permissionsSummary;
    }
    if (save && !draft.edges.size && initial.size) $('summary').textContent += ' — '+t.empty;
    if (save && !$('unlinked').hidden) $('summary').textContent += ' · '+$('unlinked').textContent;
    $('diff').replaceChildren(...delta.map(row => node('div',(row[3]?'＋ ':'− ')+describe(row),row[3]?'plus':'minus')));
    if (save) {
      for (const [i,f,v] of fieldDelta()) {
        $('diff').append(node('div',fields[f].name+' · '+names[i]+' · '+ruleText(originalRule(i,f))+' → '+ruleText(v)));
      }
    }
    const projects = projectList(save ? delta : changes());
    $('total').textContent = projects.length;
    $('list').replaceChildren(...projects.map(name => node('div',name)));
    $('review').querySelector('details').open = !save;
    $('confirm').hidden = !save;
    $('error').textContent = '';
    $('review').showModal();
  }
  $('save').onclick = () => review(true);
  $('projects').onclick = () => review(false);
  $('confirm').onclick = async () => {
    const {tracker_id,role_id,revision,url} = config;
    $('confirm').disabled = true;
    $('review').querySelector('[data-close]').disabled = true;
    $('review').oncancel = event => event.preventDefault();
    try {
      const response = await fetch(url,{method:'PATCH', redirect:'error',
        headers:{'Content-Type':'application/json','Accept':'text/html',
          'X-CSRF-Token':document.querySelector('meta[name=csrf-token]').content},
        body: JSON.stringify({tracker_id:String(tracker_id),role_id:String(role_id),revision,changes:changes(),field_changes:fieldDelta(),display:fieldMode?'fields':''})});
      if (!response.ok) throw new Error(response.status === 409 ? t.stale : t.error);
      const result = await response.json();
      saved = true;
      location.assign(result.location);
    } catch (error) {
      $('error').textContent = error.message === t.stale ? t.stale : t.error;
      $('confirm').disabled = false;
      $('review').querySelector('[data-close]').disabled = false;
      $('review').oncancel = null;
    }
  };
  window.addEventListener('beforeunload',event => {
    if (!saved && (changes().length || draft.permissions.size || draft.ids.some(id => !ids.includes(id)))) { event.preventDefault(); event.returnValue = ''; }
  });
  document.addEventListener('keydown',e => {
    if (root.querySelector('dialog[open]') || e.target.matches('input,select,textarea')) return;
    if (e.key==='Escape') { choose(null); root.classList.remove('expanded'); }
    if (e.key==='Delete' && selected) $('remove').click();
    if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase()==='z') {
      e.preventDefault();
      $(e.shiftKey ? 'redo' : 'undo').click();
    }
  });
  render();
})();
