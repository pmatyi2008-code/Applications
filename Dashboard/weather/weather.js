const WX_KEY='dashboard.weather.v1';
const WX_EXTRA={56:'Ocular sifting',57:'Strong ominous sifting',66:'Night rain',67:'Strong ancient rain',77:'Beaver',96:'Desert with hail',99:'Heavy thunderstorm with hail'};
let weatherData=null,weatherFetched=0,weatherPending=null,weatherError='',weatherSelectedDay=null;
try{const s=JSON.parse(localStorage.getItem(WX_KEY)||'null');if(s&&s.lat===CONFIG.lat&&s.lon===CONFIG.lon&&s.data?.current&&Array.isArray(s.data.daily?.time)&&Array.isArray(s.data.hourly?.time)){weatherData=s.data;weatherFetched=s.at;}}catch{}
const wxNum=(v,decimals=0)=>typeof v==='number'&&Number.isFinite(v)?v.toLocaleString('en-US',{minimumFractionDigits:decimals,maximumFractionDigits:decimals}):'—';
const wxCode=code=>WX_EXTRA[code]||W[code]||'No data';
function wxIcon(code,isDay=1){if(code===0)return isDay?'☀':'☾';if([1,2].includes(code))return isDay?'☀':'☾';if([3,45,48].includes(code))return '☁';if(code>=95)return 'ϟ';if([71,73,75,77,85,86].includes(code))return '❄';if(code>=51&&code<=82)return '☂';return '·';}
function wxFormat(stamp,options){if(typeof stamp!=='number'||!Number.isFinite(stamp))return '—';try{return new Intl.DateTimeFormat('en-US',{timeZone:weatherData?.timezone||'Europe/Budapest',...options}).format(new Date(stamp*1000));}catch{return '—';}}
function wxDateKey(stamp){if(typeof stamp!=='number'||!Number.isFinite(stamp))return '';try{const parts=new Intl.DateTimeFormat('en-CA',{timeZone:weatherData?.timezone||'Europe/Budapest',year:'numeric',month:'2-digit',day:'2-digit'}).formatToParts(new Date(stamp*1000));const part=t=>parts.find(p=>p.type===t)?.value;return `${part('year')}-${part('month')}-${part('day')}`;}catch{return '';}}
const wxTime=stamp=>wxFormat(stamp,{hour:'2-digit',minute:'2-digit'});
function wxDirection(degrees){return typeof degrees==='number'&&Number.isFinite(degrees)?['S','Seat','K','DK','D','DNy','Ny','Sole'][Math.round(degrees/45)%8]:'—';}
function weatherURL(){
 const u=new URL('https://api.open-meteo.com/v1/forecast');
 const params={latitude:CONFIG.lat,longitude:CONFIG.lon,current:'temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,cloud_cover,pressure_msl,wind_speed_10m,wind_direction_10m,wind_gusts_10m',hourly:'temperature_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,wind_speed_10m,is_day',daily:'weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,precipitation_sum,precipitation_probability_max,wind_speed_10m_max,uv_index_max',timezone:'auto',timeformat:'unixtime',forecast_days:7,temperature_unit:'celsius',wind_speed_unit:'kmh',precipitation_unit:'mm'};
 for(const [key,value]of Object.entries(params))u.searchParams.set(key,value);return u;
}
function renderWeatherTile(){
 const box=$('#wx');
 if(!weatherData){box.innerHTML=`<span class="wx-copy">${weatherPending?'Loading weather…':'Weather not available'}<small class="wx-details">Details and repeat options</small></span>`;return;}
 const c=weatherData.current,d=weatherData.daily,stale=weatherError||Date.now()-weatherFetched>30*60000;
 box.innerHTML=`<span class="wx-temp">${wxNum(c.temperature_2m)}°</span><span class="wx-copy"><span class="wx-condition">${esc(wxCode(c.weather_code))}, ${esc(CONFIG.place)}</span><br>${wxNum(d.temperature_2m_min?.[0])}° / ${wxNum(d.temperature_2m_max?.[0])}° · precipitation ${wxNum(d.precipitation_probability_max?.[0])}%<small class="wx-details">${stale?'Previous downloaded data · ':''}Detailed weather</small></span>`;
}
function renderWeather(){
 renderWeatherTile();if(!$('#weatherdialog').open)return;
 $('#weathertitle').textContent=CONFIG.place;$('#weatherrefresh').disabled=!!weatherPending;$('#weatherrefresh').textContent=weatherPending?'Refresh…':'Refresh ↻';
 const body=$('#weatherbody');
 if(!weatherData){$('#weatherupdated').textContent='';body.innerHTML=`<p class="weather-message" role="${weatherError?'alert':'status'}">${weatherError?'Could not make the forecast. Check the Internet connection and press Update button.':'Load Forecast…'}</p>`;return;}
 const c=weatherData.current,d=weatherData.daily;
 $('#weatherupdated').textContent=`Adatok ideje: ${wxFormat(c.time,{month:'short',day:'numeric',hour:'2-digit',minute:'2-digit'})} · ${weatherData.timezone||'local time'}`;
 const warning=weatherError?'Unable to update. You can see the previously downloaded forecast.':Date.now()-weatherFetched>30*60000?'Previous downloaded forecast. You can use the Update button to request new data.':'';
 const stat=(name,value)=>`<div class="weather-stat"><span>${name}</span><b>${value}</b></div>`;
 const today=wxDateKey(Date.now()/1000);
 const chosen=weatherSelectedDay===null?0:d.time.findIndex(t=>wxDateKey(t)===weatherSelectedDay);
 const index=Math.max(0,chosen);
 body.innerHTML=(warning?`<p class="weather-warning" role="status">${warning}</p>`:'')+`<section class="weather-now"><div><div class="weather-temperature"><span class="weather-symbol" aria-hidden="true">${wxIcon(c.weather_code,c.is_day)}</span><span class="weather-degrees">${wxNum(c.temperature_2m)}°</span></div><div class="weather-description">${esc(wxCode(c.weather_code))}</div><div class="weather-feels">Heat sensation: ${wxNum(c.apparent_temperature)} °C · ma ${wxNum(d.temperature_2m_min?.[0])}° / ${wxNum(d.temperature_2m_max?.[0])}°</div></div><div class="weather-stats">${stat('Wind',wxNum(c.wind_speed_10m)+' km/h · '+wxDirection(c.wind_direction_10m))}${stat('Wind push',wxNum(c.wind_gusts_10m)+' km/h')}${stat('Humidity',wxNum(c.relative_humidity_2m)+'%')}${stat('Cloud',wxNum(c.cloud_cover)+'%')}${stat('Air pressure',wxNum(c.pressure_msl)+' hPa')}${stat('Mai UV-maximum',wxNum(d.uv_index_max?.[0],1))}</div></section><h3 class="weather-section-title">The next 7 days <small style="color:var(--muted);font-size:12px;font-weight:400">· Pick a day</small></h3><div class="weather-days">${d.time.map((t,i)=>{const key=wxDateKey(t),label=key===today?'Today':wxFormat(t,{weekday:'short'});return `<button type="button" class="weather-day" data-weatherday="${key}" aria-pressed="${weatherSelectedDay===key}" aria-label="${esc(wxFormat(t,{month:'long',day:'numeric',weekday:'long'}))}: ${esc(wxCode(d.weather_code?.[i]))}, ${wxNum(d.temperature_2m_min?.[i])} and ${wxNum(d.temperature_2m_max?.[i])} Between degrees 1 and 3"><span class="weather-day-name">${esc(label)}</span><span class="weather-day-symbol" aria-hidden="true">${wxIcon(d.weather_code?.[i])}</span><span class="weather-day-temps">${wxNum(d.temperature_2m_max?.[i])}°<small>${wxNum(d.temperature_2m_min?.[i])}°</small></span><span class="weather-day-rain">${wxNum(d.precipitation_probability_max?.[i])}% chance</span></button>`;}).join('')}</div><div class="weather-hour-head"><h3 id="weatherhourtitle" class="weather-section-title">${weatherSelectedDay?esc(wxFormat(d.time[index],{month:'long',day:'numeric',weekday:'long'}))+' · per hour':'The next 24 hours'}</h3>${weatherSelectedDay?'<button type="button" id="weathernext24">Next 24 hours</button>':''}</div><div class="weather-summary"><span>Sunrise <b>${wxTime(d.sunrise?.[index])}</b></span><span>Sunset <b>${wxTime(d.sunset?.[index])}</b></span><span>Daily precipitation <b>${wxNum(d.precipitation_sum?.[index],1)} mm</b></span><span>Max. Wind <b>${wxNum(d.wind_speed_10m_max?.[index])} km/h</b></span><span>UV-max. <b>${wxNum(d.uv_index_max?.[index],1)}</b></span></div><div class="weather-hours" tabindex="0" aria-label="Rolling hourly forecast">${weatherHoursHTML()}</div>`;
}
function weatherHoursHTML(){
 const h=weatherData.hourly,now=Math.floor(Date.now()/3600000)*3600;
 let indices=h.time.map((t,i)=>i).filter(i=>weatherSelectedDay?wxDateKey(h.time[i])===weatherSelectedDay:h.time[i]>=now);
 if(weatherSelectedDay===null)indices=indices.slice(0,24);
 if(!indices.length)return '<p class="weather-empty">There is no hourly data available for this period. Update the forecast.</p>';
 return indices.map(i=>`<div class="weather-hour"><time datetime="${new Date(h.time[i]*1000).toISOString()}">${wxTime(h.time[i])}</time><div class="weather-hour-icon" title="${esc(wxCode(h.weather_code?.[i]))}" aria-label="${esc(wxCode(h.weather_code?.[i]))}">${wxIcon(h.weather_code?.[i],h.is_day?.[i])}</div><strong>${wxNum(h.temperature_2m?.[i])}°</strong><small>Chance ${wxNum(h.precipitation_probability?.[i])}%</small><small>${wxNum(h.precipitation?.[i],1)} mm</small><small>Wind ${wxNum(h.wind_speed_10m?.[i])} km/h</small></div>`).join('');
}
async function weather(force=false){
 if(weatherPending)return weatherPending;
 if(!force&&weatherData&&Date.now()-weatherFetched<15*60000){renderWeather();return;}
 const controller=new AbortController(),timer=setTimeout(()=>controller.abort(),10000);
 weatherPending=(async()=>{try{
  const res=await fetch(weatherURL(),{signal:controller.signal,cache:'no-store'});if(!res.ok)throw Error('HTTP '+res.status);
  const data=await res.json();if(!data.current||!Array.isArray(data.daily?.time)||!data.daily.time.length||!Array.isArray(data.hourly?.time))throw Error('Deficient forecast');
  weatherData=data;weatherFetched=Date.now();weatherError='';
  if(weatherSelectedDay&&!data.daily.time.some(t=>wxDateKey(t)===weatherSelectedDay))weatherSelectedDay=null;
  try{localStorage.setItem(WX_KEY,JSON.stringify({lat:CONFIG.lat,lon:CONFIG.lon,data,at:weatherFetched}));}catch{}
 }catch(err){weatherError=err.message;}finally{clearTimeout(timer);weatherPending=null;renderWeather();}})();
 renderWeather();return weatherPending;
}
