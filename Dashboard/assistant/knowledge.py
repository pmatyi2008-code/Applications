"""Bounded dashboard retrieval and public web search. No dashboard data leaves via search."""
import json
import re
import unicodedata
from datetime import date, timedelta
from urllib.parse import urlsplit

WORDS={
 'vonatok':r'train|mav|keleti|godollo|delay|departure|ir85|ir87|s80|akademia',
 'idojaras':r'weather|temperature|rain|wind|forecast|sunrise|sunset|cloud|snow',
 'orarend':r'timetable|lesson|class schedule|school|subject',
 'naptar':r'calendar|events?|appointment|meeting|agenda',
 'ora':r'alarm|timer|stopwatch|what time|current time|today.s date',
 'biblia':r'bible|daily verse|reading plan|chapter|kjv|psalms?',
 'szerver':r'proxmox|server|memory|ram|cpu|processor|virtual machine|uptime',
}
def fold(value):
 return ''.join(c for c in unicodedata.normalize('NFD',value.lower()) if unicodedata.category(c)!='Mn')
def relevant_sections(question):
 q=fold(question)
 return [name for name,pattern in WORDS.items() if re.search(pattern,q)]
def choose_scope(question,mode='auto',previous=None):
 if mode in ('dashboard','web','general'):return mode
 q=fold(question)
 if re.fullmatch(r'(hi|hello|thank you|thanks|good morning)[!. ?]*',q):return 'general'
 if re.search(r'internet|web search|look up|search online',q):return 'web'
 if relevant_sections(question) or re.search(r'dashboard|on screen|shown here',q):return 'dashboard'
 if previous=='dashboard' and re.match(r'^(and |then |there |tomorrow\b)',q):return 'dashboard'
 return 'web'
def pack_dashboard(snapshot,question,section_hint=None):
 if not isinstance(snapshot,dict):return {'status':'No dashboard data available.'}
 sections=snapshot.get('sections',{})
 if not isinstance(sections,dict):return {'status':'Invalid dashboard data.'}
 names=relevant_sections(question) or section_hint or list(WORDS)
 result={key:snapshot.get(key) for key in ('captured_at','local_date','local_time','timezone')}
 result['sections']={}
 for name in names:
  if name not in sections:continue
  item=sections[name]
  if isinstance(item,dict):
   item=dict(item)
   if name=='orarend':
    days=item.get('kovetkezo_7_nap',[])
    q=fold(question)
    offset=1 if 'tomorrow' in q else 0 if re.search(r'\btoday\b',q) else None
    if offset is not None and isinstance(days,list) and len(days)>offset:
     item={'kerdezett_nap':days[offset]}
    elif 'het' not in q and isinstance(days,list) and days:
     item={'kovetkezo_7_nap':days}
   if name=='idojaras':
    q=fold(question)
    daily=item.get('daily') or {}
    offset=1 if 'tomorrow' in q else 0 if re.search(r'\btoday\b',q) else None
    if offset is not None:
     selected={key:values[offset] for key,values in daily.items() if isinstance(values,list) and len(values)>offset}
     item={key:item.get(key) for key in ('hely','display','frissitve','hiba','current','current_units','daily_units')}
     item['kerdezett_nap']=selected
   if name=='biblia' and 'olvasasi_terv' in item:
    plan=item['olvasasi_terv']
    found=re.search(r'(\d{1,3})\.?\s*nap',fold(question))
    if found and isinstance(plan,list):
     index=int(found[1])-1
     item['kerdezett_nap']=plan[index] if 0<=index<len(plan) else 'Nincs ilyen nap.'
    elif isinstance(plan,list):
     try:
      index=(date.fromisoformat(snapshot['local_date'])-date.fromisoformat(item['kezdet'])).days
      item['mai_olvasmany']=plan[index] if 0<=index<len(plan) else None
     except (ValueError,KeyError):pass
    item.pop('olvasasi_terv',None)
   if name=='idojaras':
    if 'hourly' in item:item['hourly']=item.get('hourly',[])[:6]
   if name=='naptar':
    events=item.get('esemenyek',[])
    q=fold(question)
    try:
     day=date.fromisoformat(snapshot['local_date'])
     target=(day+timedelta(days=1)).isoformat() if 'tomorrow' in q else day.isoformat() if re.search(r'\btoday\b',q) else None
     if target:events=[e for e in events if str(e.get('start',''))[:10]<=target and (target<str(e.get('end',''))[:10] if e.get('all_day') else target<=str(e.get('end',''))[:10])]
    except (ValueError,KeyError,TypeError):pass
    item['esemenyek']=[{k:e.get(k) for k in ('title','start','end','all_day','location')} for e in events[:12]]
    item['kuldesben_szereplo_esemenyek']=len(item['esemenyek'])
  encoded=json.dumps(item,ensure_ascii=False,separators=(',',':'))
  budget=3200 if len(names)==1 else max(400,3200//len(names))
  result['sections'][name]=item if len(encoded)<=budget else {'kivonat':encoded[:budget], 'reszleges':True}
 return result

def search_web(question):
 from ddgs import DDGS
 # Query is ONLY the current spoken/typed question. Never append private context or history.
 rows=DDGS(timeout=12).text(question[:350],region='us-en',max_results=3,backend='bing,duckduckgo,brave',safesearch='moderate')
 results=[]
 for row in rows:
  url=str(row.get('href',''))
  if urlsplit(url).scheme not in ('http','https'):continue
  results.append({'title':str(row.get('title',''))[:180],'url':url,'snippet':str(row.get('body',''))[:420]})
 return results[:3]


def dashboard_answer(snapshot, question):
 """Exact timetable answers avoid LLM arithmetic and repeated subject omissions."""
 q=fold(question)
 if not re.search(r'oraim|oram|orarend|kezdek|vegzek|kezdes|befejez|elso ora|utolso ora',q):
  return None
 section=snapshot.get('sections',{}).get('orarend',{})
 day=section.get('kerdezett_nap')
 if not isinstance(day,dict) or not isinstance(day.get('orak'),list):
  return None
 lessons=[row for row in day['orak'] if isinstance(row,dict) and row.get('nev')]
 prefix='Tomorrow' if 'tomorrow' in q else 'Today'
 if not lessons:
  return prefix+' you don’t have a class according to the set schedule.'
 teaching=[row for row in lessons if fold(str(row['nev']))!='lyukas']
 if not teaching:
  return prefix+' only holes are set.'
 first,last=teaching[0],teaching[-1]
 if re.search(r'vegzek|befejez|utolso',q):
  return f"{prefix} Your last hour {last['nev']}, {last.get('vege','unknown time')} end."
 if re.search(r'kezdek|kezdes|elso',q):
  return f"{prefix} your first class {first['nev']}, {first.get('kezdes','unknown time')} Start."
 names=', '.join(str(row['nev']) for row in lessons)
 return f"{prefix} {len(teaching)} You’re gonna have a class: {names}. {first.get('kezdes','?')}-kor kezdesz, {last.get('vege','?')}-You’re done."
