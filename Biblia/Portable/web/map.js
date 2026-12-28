/* Public-domain Natural Earth country boundaries and lakes, bundled offline. */
(() => {
  const ns = 'http://www.w3.org/2000/svg';
  let outlines;
  const label = p => catalog.placesHU[p.name] || p.name;
  const point = p => [p.lon * 82, -p.lat * 100];
  function svgNode(tag, attrs) {
    const n = document.createElementNS(ns,tag);
    for (const [k,v] of Object.entries(attrs)) n.setAttribute(k,v);
    return n;
  }
  const maps = new WeakMap();
  function create(container, basemap) {
    const controls=document.createElement('div'), svg=svgNode('svg', {role:'group','aria-label':'Offline map of biblical locations'});
    Object.assign(svg.style,{display:'block',width:'100%',height:'min(46vh,390px)',minHeight:'220px',background:'#bad9e2',borderRadius:'10px',touchAction:'none'});
    for (const [idx,paths] of basemap.entries()) {
      const shape=svgNode('path',{d:paths.join(' '),fill:idx?'#bad9e2':'#f0ead8',stroke:idx?'#94bbc6':'#abb1a1','fill-rule':'evenodd','stroke-width':'.8','vector-effect':'non-scaling-stroke'});
      svg.append(shape);
    }
    const marks=svgNode('g',{}),caption=document.createElement('small');
    caption.textContent='Baseline map: Natural Earth · public treasure · Today’s national borders';
    svg.append(marks);container.replaceChildren(controls,svg,caption);
    const view={x:35.23*82,y:-31.78*100,w:530,h:310}, state={places:[],selection:null,callback:null};
    function size() {
      const rect=svg.getBoundingClientRect();
      view.h=view.w*(rect.height||310)/(rect.width||530);
      return rect;
    }
    function render() {
      const rect=size(),scale=view.w/(rect.width||530);
      const left=view.x-view.w/2,top=view.y-view.h/2;
      svg.setAttribute('viewBox',[left,top,view.w,view.h].join(' '));marks.replaceChildren();
      const used=new Set(),selected=state.selection,active=selected ? [selected,...state.places.filter(p=>p!==selected)] : state.places;
      for(const p of active) {
        const [x,y]=point(p);
        if(x<left||x>left+view.w||y<top||y>top+view.h)continue;
        const priority=!!catalog.placesHU[p.name] || p===selected, key=Math.floor((x-left)/scale/42)+','+Math.floor((y-top)/scale/32);
        if(!priority && used.has(key))continue;
        used.add(key);
        const group=svgNode('g',{role:'button',tabindex:'0','aria-label':label(p)});
        group.style.cursor='pointer';
        group.onclick=()=>{if(!suppressClick)state.callback(p)};
        group.onkeydown=e=>{if(e.key==='Enter'||e.key===' '){e.preventDefault();state.callback(p)}};
        const touch=svgNode('circle',{cx:x,cy:y,r:11*scale,fill:'transparent'});
        const pin=svgNode('circle',{cx:x,cy:y,r:(p===selected?5:3.7)*scale,fill:p===selected?'#b74620':'#265772',stroke:'white','stroke-width':scale});
        const hint=svgNode('title',{});hint.textContent=label(p);group.append(touch,pin,hint);
        if(priority||state.places.length<15) {
          const text=svgNode('text',{x:x+6*scale,y:y-5*scale,fill:'#193544',stroke:'#fffcf0','stroke-width':2.5*scale,'paint-order':'stroke','font-family':'system-ui','font-size':11*scale});
          text.textContent=label(p);group.append(text);
        }
        if (p===selected) marks.append(group);else marks.prepend(group);
      }
    }
    function zoom(factor) {view.w=Math.max(9,Math.min(9900,view.w*factor));render()}
    function button(name,fn) {const b=document.createElement('button');b.type='button';b.textContent=name;b.onclick=fn;controls.append(b)}
    button('Zoom',()=>zoom(.57));button('Extinguishing',()=>zoom(1.75));button('Full map',()=>{view.x=34*82;view.y=-30*100;view.w=9200;render()});
    // Capture after the first drag so taps still dispatch to their marker.
    let drag=null,suppressClick=false;
    svg.onpointerdown=e=>{drag={id:e.pointerId,x:e.clientX,y:e.clientY,cx:view.x,cy:view.y};suppressClick=false};
    svg.onpointermove=e=>{
      if(!drag||drag.id!==e.pointerId)return;
      const dx=e.clientX-drag.x,dy=e.clientY-drag.y;if(Math.hypot(dx,dy)<4&&!suppressClick)return;
      suppressClick=true;svg.setPointerCapture(e.pointerId);
      const scale=view.w/(svg.clientWidth||530);view.x=drag.cx-dx*scale;view.y=drag.cy-dy*scale;render();
    };
    svg.onpointerup=svg.onpointercancel=()=>{drag=null};
    svg.onwheel=e=>{e.preventDefault();zoom(e.deltaY<0?.8:1.25)};
    let resize;
    if(window.ResizeObserver) {resize=new ResizeObserver(render);resize.observe(svg)}
    return (places,selected,callback)=>{
      state.places=places;state.callback=callback;
      if(selected && selected!==state.selection){[view.x,view.y]=point(selected);view.w=140}
      else if (!selected && places.length && places.length<120 && state.places!==null) {
        const coords=places.map(point),xs=coords.map(p=>p[0]),ys=coords.map(p=>p[1]);
        const xMin=Math.min(...xs),xMax=Math.max(...xs),yMin=Math.min(...ys),yMax=Math.max(...ys);
        view.x=(xMin+xMax)/2;view.y=(yMin+yMax)/2;
        const rect=size();view.w=Math.max(90,(xMax-xMin)*1.25,(yMax-yMin)*1.25*(rect.width||530)/(rect.height||310));
      }
      state.selection=selected;render();
    };
  }
  window.renderPlaceMap=async(container,places,selected,onSelect)=>{
    const version=(container.dataset.mapVersion||0)*1+1;
    container.dataset.mapVersion=String(version);
    outlines ||= fetchJSON('data/basemap.json').catch(error=>{outlines=null;throw error});
    const data=await outlines;
    if(!container.isConnected||container.dataset.mapVersion!==String(version))return;
    if(!maps.has(container))maps.set(container,create(container,data));
    maps.get(container)(places,selected,onSelect);
  };
})();
