"""Production and control of the first ten clips."""
import hashlib
import json
import tempfile
from pathlib import Path
import clip_editor as k

OUT = k.ROOT / 'Exports'
# Identifier, approved window, screen address, post text
POSTS = []
FIXES = {}
def refine(clip,records):
    section=clip['sections'][0]
    name=clip['id']
    shift={'dinner-with-his-team':10,'hire-people-you-trust':-7,'adapt-at-the-top':-5}.get(name,0)
    if shift:
        section['start']+=shift/k.FPS
        records[0][0]['start']=section['start']
        for shot in section['framing']:
            if shot['frame']:
                shot['frame']-=shift
            for point in shot['centers']:
                if point[0]:
                    point[0]-=shift
        for pair in section.get('suppress_frames',[]):
            pair[:]=[f-shift for f in pair]
    if name=='family-first':
        section['framing'][0]['top']=0.049
    if name=='killed-with-kindness':
        section['end']=1331.65
        shot=clip['sections'][1]['framing'][-1]
        # Don’t let the first four pictures jump on face-tracking.
        shot['centers']=[[520,0.706]]+shot['centers'][4:]
        section['framing'] += [
            dict(frame=445,top=-0.04,centers=[[445,0.666]]),
            dict(frame=762,top=-0.06,centers=[[762,0.333]])]
        records[0][-1]['end']=1315.67
        start=1315.67
        for end,line in [
            (1316.5,'And I’m like, “No!'),(1317.1,'No, no, no!”'),
            (1318.1,'– You can’t handle it.'),(1319.1,'– No, no, don’t, don’t, don’t.'),
            (1319.9,'Don’t do it.'),(1321.5,'He goes, “Sorry, the board met.'),
            (1324.7,'We know it won’t work out well.'),
            (1325.3,'We know it.'),(1326.3,'But we’re cool with it.'),
            (1327.2,'Here’s…'),(1329.0,'We’ll send a runner over'),
            (1330.3,'with all our orders.'),(1331.0,'Good luck.”'),(1331.65,'And he hangs up.')]:
            records[0].append(dict(start=start,end=end,text=line))
            start=end

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

TARGET = 'I=-16:TP=-2:LRA=11'

def level(source, dest):
    result=k.command('ffmpeg','-nostdin','-hide_banner','-nostats','-i',source,'-vn',
                     '-af','loudnorm='+TARGET+':print_format=json','-f','null','-',
                     capture_output=True,text=True)
    stats=json.loads(result.stderr[result.stderr.rindex('{'):result.stderr.rindex('}')+1])
    opts=':'.join(f'measured_{x}={stats["input_"+x]}' for x in ('i','tp','lra','thresh'))
    sound=f'loudnorm={TARGET}:{opts}:offset={stats["target_offset"]}:linear=true,aresample=48000'
    k.ffmpeg('-i',source,'-map','0:v:0','-map','0:a:0','-c:v','copy','-af',sound,
             '-c:a','aac','-b:a','192k','-movflags','+faststart',dest)

def retime(records):
    for lines in records:
        for i,line in enumerate(lines):
            if line['text']=='They put it right in the bank.':
                split=line['start']+0.46
                lines[i:i+1]=[dict(start=line['start'],end=split,text='They put it right'),
                              dict(start=split,end=line['end'],text='in the bank.')]
            elif line['text']=="if you're not in love with the pivot.":
                lines[i-1]['end']=line['start']=1908.22
            elif line['text']=='- And I called everybody and said,':
                lines[i-1]['end']=line['start']=1076.56
                lines[i-1]['text']='Yeah, of course.'
                line['text']='And I called everybody and said,'
            elif line['text']=='right in front of me.':
                lines[i-1]['end']=line['start']=line['start']-0.21
            elif line['text']=="- And then you decide which way you're gonna go.":
                lines[i-1]['end']=line['start']=line['start']-0.25
                line['text']=line['text'][2:]

def build():
    OUT.mkdir(exist_ok=True)
    k.WORK.mkdir(exist_ok=True)
    config=json.loads((k.ROOT/('clips-campaign.json' if POSTS else 'clips.json')).read_text())
    clips={c['id']:c for c in config['clips']}
    windows={c['id']:c for c in json.loads((k.ROOT/'clips.json').read_text())['clips']}
    code=[digest(k.ROOT/name) for name in ('clip_editor.py','overlay.swift')]
    results=[]
    items = POSTS or [(name, None, c.get('headline', name), c['description']) for name,c in clips.items() if not c.get('review_hold')]
    for i,(name,window,title,description) in enumerate(items,1):
        clip=clips[name]
        clip['headline']=title
        v=k.video_path(config['videos'],clip['video'])
        ranges=k.validate(clip)
        records=k.transcribe(v,clip,k.MODEL.resolve(),6,False,ranges)
        refine(clip,records)
        ranges=k.validate(clip)
        allowed=windows[window or name]
        if clip.get('review_hold') or clip['video']!=allowed['video'] or not all(
            any(k.seconds(s['start'])<=a<b<=min(k.seconds(s['end']),k.seconds(s.get('stop_at',s['end'])))
                for s in allowed['sections']) for a,b in ranges):
            raise ValueError(name)
        for lines in records:
            for line in lines:
                line['text']=FIXES.get(line['text'],line['text'])
        retime(records)
        key=hashlib.sha256(json.dumps([code,clip,records,v.name,v.stat().st_mtime_ns]).encode()).hexdigest()
        movie=OUT/f'{i:02}-{name}.mp4'
        stamp=k.WORK/(movie.stem+'.stamp')
        version=key+'-audio2-'+TARGET
        saved=stamp.read_text() if stamp.exists() else ''
        checksum=digest(movie) if movie.exists() else None
        if checksum and saved==version+checksum:
            print('Ready, unchanged',name,flush=True)
        else:
            with tempfile.TemporaryDirectory(dir=k.WORK) as tmp:
                source=movie
                if not checksum or saved!=key+checksum:
                    k.render(v,clip,ranges,records,short_style=True,destination=Path(tmp))
                    source=Path(tmp)/name/'clip.mp4'
                new=Path(tmp)/'final.mp4'
                print('Volume',name,flush=True)
                level(source,new)
                k.ffmpeg('-xerror','-i',new,'-f','null','-')
                new.replace(movie)
                stamp.write_text(version+digest(movie))
        results.append((movie,clip,ranges,records,description))
    return results

def package(results):
    data=[]
    for movie,clip,ranges,records,description in results:
        info=json.loads(k.command('ffprobe','-v','error','-show_streams','-show_format','-of','json',
                                  movie,capture_output=True,text=True).stdout)
        v,a=info['streams']
        duration=float(info['format']['duration'])
        if (v['width'],v['height'],v['avg_frame_rate'],v['codec_name'],a['codec_name'])!=(1080,1920,'30/1','h264','aac') or not 30<=duration<=90 or abs(float(v['duration'])-float(a['duration']))>0.1:
            raise ValueError(movie)
        origin=clip['source']
        def tc(t):
            return f'{int(t//60)}:{t%60:05.2f}'
        data.append(dict(file=movie.name,title=clip['headline'].replace('\n',' '),
            post=f'{description}\n\nSource: {origin}',
            source=f'{origin}  ·  {duration:.1f} mp',hash=digest(movie),
            times='  +  '.join(f'{tc(a)}–{tc(b)}' for a,b in ranges),
            words=' '.join(line['text'] for lines in records for line in lines)))
    page=(k.ROOT/'review.html').read_text().replace('__DATA__',json.dumps(data,ensure_ascii=False).replace('</','<\\/'))
    (OUT/'KEZDES.html').write_text(page)
    channels=[dict(id=item[1]['id'],file=x['file'],title=x['title']) for item,x in zip(results,data,strict=True)]
    tracker=(k.ROOT/'posts.html').read_text().replace('__VIDEOS__',json.dumps(channels,ensure_ascii=False).replace('</','<\\/'))
    (OUT/'NAPLO.html').write_text(tracker)
    (OUT/'POSZTOK.txt').write_text('\n\n──────────────\n\n'.join(
        '{file}\n{title}\n\n{post}\n\nSource Time • {times}'.format(**x) for x in data))
    (OUT/'SHA256.txt').write_text(''.join(f"{x['hash']}  {x['file']}\n" for x in data))

if __name__=='__main__':
    package(build())
