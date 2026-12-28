"""Explicit event creation in the connected iCloud calendar; no invitations."""
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo
from pathlib import Path
import hashlib
import json
import os
import threading
import uuid
import icloud_calendar as reader

WRITE_LOCK=threading.Lock()

def validate_event(payload):
    if not isinstance(payload,dict):raise ValueError('Malfunction event data.')
    title=payload.get('title')
    if not isinstance(title,str) or not title.strip() or len(title)>300:raise ValueError('The name of the event should be 1 - 300 characters.')
    try:request_id=str(uuid.UUID(str(payload.get('id'))))
    except (ValueError,TypeError,AttributeError):raise ValueError('Missing or incorrect request identifier.') from None
    all_day=payload.get('all_day',False)
    if type(all_day) is not bool:raise ValueError('Wrong All-Day Configuration.')
    tz=ZoneInfo('Europe/Budapest')
    try:
        if all_day:start=date.fromisoformat(payload['start']);end=date.fromisoformat(payload['end'])
        else:
            def parse(value):
                item=datetime.fromisoformat(value)
                if item.tzinfo is None:
                    item=item.replace(tzinfo=tz)
                    if item.astimezone(timezone.utc).astimezone(tz).replace(tzinfo=None)!=datetime.fromisoformat(value):
                        raise ValueError('Because of the time shift, this date does not exist.')
                return item.astimezone(tz)
            start,end=parse(payload['start']),parse(payload['end'])
        if not start<end or end-start>timedelta(days=366):raise ValueError()
    except (ValueError,TypeError,KeyError):raise ValueError('Enter valid start and later end; up to one year period.') from None
    index=payload.get('calendar_index',0)
    if type(index) is not int or index<0:raise ValueError('Invalid calendar.')
    result={'id':request_id,'title':title.strip(),'start':start.isoformat(),'end':end.isoformat(),'all_day':all_day,'calendar_index':index}
    for key,limit in [('location',500),('description',4000)]:
        value=payload.get(key,'')
        if not isinstance(value,str) or len(value)>limit:raise ValueError('Too long or wrong '+key+'.')
        result[key]=value.strip()
    return result,start,end

def create_event(payload):
    event,start,end=validate_event(payload)
    config=reader.load_config()
    if not config:raise ValueError('First connect your iCloud calendar.')
    if event['calendar_index']>=len(config['calendars']):raise ValueError('Selected calendar not found.')
    choice=config['calendars'][event['calendar_index']]
    calendar_url=reader.validate_calendar_url(choice['url'])
    digest=hashlib.sha256(json.dumps(event,sort_keys=True,ensure_ascii=False).encode()).hexdigest()
    store=reader.CONFIG_FILE.with_name('created-events.json')
    with WRITE_LOCK:
        try:journal=json.loads(store.read_text(encoding='utf-8'))
        except (OSError,ValueError):journal={}
        previous=journal.get(event['id'])
        if previous:
            if previous['digest']!=digest:raise ValueError('You used this request ID for another event.')
            return {**previous['result'],'repeated':True}
        caldav,keyring,_,Calendar=reader.dependencies()
        from icalendar import Event
        body=Calendar();body.add('prodid','-//Private Dashboard//HU');body.add('version','2.0')
        component=Event();component.add('uid','dashboard-'+event['id']+'@private-dashboard.local')
        component.add('dtstamp',datetime.now(timezone.utc));component.add('summary',event['title']);component.add('dtstart',start);component.add('dtend',end)
        if event['location']:component.add('location',event['location'])
        if event['description']:component.add('description',event['description'])
        body.add_component(component)
        password=reader.native_keyring(keyring).get_password(reader.SERVICE,config['username'])
        if not password:raise RuntimeError('The iCloud application password is not available in Windows’s password dictionary.')
        try:
            with caldav.DAVClient(url=calendar_url,username=config['username'],password=password,timeout=25) as client:
                calendar=client.calendar(url=calendar_url)
                calendar.save_event(body.to_ical())
        except Exception:
            raise RuntimeError('Could not save the iCloud. Check the connection or select another writable calendar. Retry to send the same request.') from None
        finally:password=None
        result={'ok':True,'event':{**event,'calendar':choice['name']},'repeated':False}
        journal[event['id']]={'digest':digest,'result':result}
        # Successful writes remain idempotent across server restarts.
        store.parent.mkdir(parents=True,exist_ok=True)
        temporary=store.with_suffix('.tmp')
        with temporary.open('w',encoding='utf-8') as f:json.dump(journal,f,ensure_ascii=False)
        os.replace(temporary,store)
        with reader.CACHE_LOCK:reader.CACHE.clear()
        return result
