"""Fast, explicit user commands. Never derive mutations from web or dashboard text."""
import re
import uuid
from datetime import datetime, timedelta, date
from zoneinfo import ZoneInfo
from knowledge import fold


DAYS='monday tuesday wednesday thursday friday saturday sunday'.split()

def command(question, snapshot=None, pending=None, now=None, request_id=None):
    now=now or datetime.now(ZoneInfo('Europe/Budapest'))
    q=fold(question)
    if re.search(r"\b(?:cancel|stop|never mind|do not|don.t)\b",q):
        return {'reply':'All right, I didn’t create anything.','pending_action':None}
    if re.match(r'^(why |what |how |explain )',q):return None
    draft=dict(pending) if isinstance(pending,dict) and pending.get('kind') in ('alarm','calendar') else {}
    create=bool(re.match(r'^(?:please )?(?:set|create|add|schedule|wake me)\b',q))
    if not draft:
        if not create:return None
        if re.search(r'alarm|wake me',q):draft={'kind':'alarm'}
        elif re.search(r'calendar|event|meeting',q):draft={'kind':'calendar'}
        else:return None
    draft={k:v for k,v in draft.items() if k in ('kind','date','time','title','days','all_day','explicit_date')}
    relative=re.search(r'\bin (\d{1,3})\s*(minute|hour)s?\b',q)
    when=None
    if relative:
        amount=int(relative[1])*(60 if relative[2]=='hour' else 1)
        if not 1<=amount<=10080:return {'reply':'Specify between 1 minute and 7 days.','pending_action':draft}
        when=now+timedelta(minutes=amount)
        draft.update(date=when.date().isoformat(),time=when.strftime('%H:%M'),explicit_date=True)
    date_match=re.search(r'\b(20\d{2}-\d{2}-\d{2})\b',q)
    selected=None
    if date_match:
        try:selected=date.fromisoformat(date_match[1])
        except ValueError:return {'reply':'This date is not valid. Enter, for example, 2026-11-03 form.','pending_action':draft}
    elif 'day after tomorrow' in q:selected=now.date()+timedelta(days=2)
    elif 'tomorrow' in q:selected=now.date()+timedelta(days=1)
    elif re.search(r'\btoday\b',q):selected=now.date()
    else:
        for i,day in enumerate(DAYS):
            if day in q and not re.search(r'every|weekday|weekend',q):
                selected=now.date()+timedelta(days=(i-now.weekday())%7 or 7);break
    if selected:draft.update(date=selected.isoformat(),explicit_date=True)
    tm=re.search(r'\b([01]?\d|2[0-3]):([0-5]\d)\b',q)
    spoken=re.search(r'\b(1[0-2]|[1-9])(?::([0-5]\d))?\s*(am|pm)\b',q)
    if spoken:
        hour=int(spoken[1])%12 + (12 if spoken[3]=='pm' else 0)
        minute=int(spoken[2] or 0)
    elif tm:hour,minute=int(tm[1]),int(tm[2])
    else:hour=minute=None
    if hour is not None:
        draft['time']=f'{hour:02}:{minute:02}'
    if draft['kind']=='alarm':
        if 'weekday' in q:draft['days']=[1,2,3,4,5]
        elif 'weekends' in q:draft['days']=[0,6]
        elif re.search(r'every day|daily',q):draft['days']=list(range(7))
        elif 'every' in q:draft['days']=[(i+1)%7 for i,day in enumerate(DAYS) if day in q]
    else:
        if 'all day' in q:draft['all_day']=True
        quoted=re.search(r'["„“](.+?)["”]',question)
        title=None
        if quoted:title=quoted[1].strip()
        elif not create and not selected and hour is None:
            title=question.strip()
        if title and len(title)>1:draft['title']=title[:300]
    if not draft.get('time') and not draft.get('all_day'):
        return {'reply':'Tell me, for example, tomorrow at 07:30.','pending_action':draft}
    if draft['kind']=='calendar' and not draft.get('title'):
        return {'reply':'What’s the name of the event?','pending_action':draft}
    try:
        chosen=date.fromisoformat(draft.get('date',now.date().isoformat()))
        h,m=map(int,draft.get('time','00:00').split(':'))
        start=datetime(chosen.year,chosen.month,chosen.day,h,m,tzinfo=now.tzinfo)
    except (ValueError,TypeError,AttributeError):return {'reply':'Give me the date and time again.','pending_action':None}
    if not draft.get('explicit_date') and not draft.get('all_day') and start<=now:start+=timedelta(days=1)
    if not draft.get('all_day') and not draft.get('days') and start<=now:
        return {'reply':'This time has passed, what day should I set it?','pending_action':{k:v for k,v in draft.items() if k not in ('date','explicit_date')}}
    try:action_id=str(uuid.UUID(str(request_id)))
    except (ValueError,TypeError,AttributeError):action_id=str(uuid.uuid4())
    if draft['kind']=='alarm':
        days=draft.get('days',[])
        if days:
            for offset in range(8):
                candidate=start.replace(year=now.year,month=now.month,day=now.day)+timedelta(days=offset)
                if candidate>now and (candidate.weekday()+1)%7 in days:start=candidate;break
        action={'kind':'alarm','id':action_id,'time':draft['time'],'next':int(start.timestamp()*1000),'days':days,'label':'Al-Awakening'}
    else:
        all_day=bool(draft.get('all_day'))
        end=start+timedelta(hours=1)
        duration=re.search(r'\b(\d{1,3})\s*(perces|oras)',q)
        if duration:end=start+timedelta(minutes=int(duration[1])*(60 if duration[2]=='oras' else 1))
        times=list(re.finditer(r'\b([01]?\d|2[0-3]):([0-5]\d)\b',q))
        if len(times)>=2:
            end=start.replace(hour=int(times[1][1]),minute=int(times[1][2]))
            if end<=start:end+=timedelta(days=1)
        if all_day:end=start+timedelta(days=1)
        action={'kind':'calendar','id':action_id,'title':draft['title'],'start':start.date().isoformat() if all_day else start.isoformat(),'end':end.date().isoformat() if all_day else end.isoformat(),'all_day':all_day}
    return {'reply':'I will carry out the requested operation.','action':action,'pending_action':None}


def weather_report(snapshot,question):
    q=fold(question)
    if not re.search(r'weather|temperature|rain|wind|forecast|snow',q):return None
    # Broader science/location questions stay with the normal assistant.
    if re.match(r'miert |mi az |hogyan ',q) or 'day after tomorrow' in q or any(d in q for d in DAYS):return None
    section=(snapshot or {}).get('sections',{}).get('idojaras') or {}
    if not section:return 'Weather data is not yet loaded on dashboard. Try again after updating.'
    day=section.get('kerdezett_nap')
    daily=section.get('daily') or {}
    tomorrow='tomorrow' in q
    if day is None:
        offset=1 if tomorrow else 0
        day={k:v[offset] for k,v in daily.items() if isinstance(v,list) and len(v)>offset}
    current=section.get('current') or {}
    def num(v):return str(round(v,1)).replace('.',',') if type(v) in (int,float) else None
    parts=[]
    if not tomorrow and num(current.get('temperature_2m')) is not None:parts.append('Now '+num(current['temperature_2m'])+' Celsius-fok van')
    low,high=num(day.get('temperature_2m_min')),num(day.get('temperature_2m_max'))
    if low is not None and high is not None:parts.append(('Tomorrow' if tomorrow else 'Today')+' '+low+' and '+high+' The temperature is in the range of')
    rain=num(day.get('precipitation_probability_max'))
    if rain is not None:parts.append('Chance of precipitation '+rain+' per cent')
    wind=num(day.get('wind_speed_10m_max') if tomorrow else current.get('wind_speed_10m'))
    if wind is not None:parts.append('The wind '+wind+' km per hour'+(' expected' if tomorrow else ''))
    if not parts:return 'There is no weather forecast for this period on dashboard.'
    prefix='Set on dashboard: '+str(section.get('hely',''))+'. ' if section.get('hely') else ''
    warning='Previously downloaded data: ' if section.get('hiba') else ''
    return warning+prefix+'. '.join(parts)+'.'
