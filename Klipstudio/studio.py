"""Local subtitles editor, preview and separate export."""
import hashlib
import json
import re
import sys
import tempfile
from pathlib import Path
import batch as e
from batch import k

ROOT=k.ROOT/'Studio'
OUTPUT=k.ROOT/'Studio-export'

def data(item):
    path,clip,ranges,records,post=item
    cues=[[round(a*k.FPS),round(b*k.FPS),text] for a,b,text in k.timed_captions(ranges,records)]
    return dict(id=clip['id'],title=clip['headline'],post=post,cues=cues,
                video=path.stem+'.mp4',frames=round(sum(b-a for a,b in ranges)*k.FPS),
                emphasis=clip.get('emphasis',[]),source=clip['source'],version=e.digest(path))

def preview(item,info,edit=None,target=None):
    path,clip,ranges,records,post=item
    dest=ROOT/info['video']
    stamp=k.WORK/(dest.stem+'.preview')
    if not edit and dest.exists() and stamp.exists() and stamp.read_text()==info['version']+e.digest(dest):
        return
    print('Export' if edit else 'Preview',clip['id'],flush=True)
    videos=json.loads((k.ROOT/'clips-campaign.json').read_text())['videos']
    source=k.video_path(videos,clip['video'])
    args=[]
    filters=[]
    elapsed=0
    count=0
    for i,((start,end),section) in enumerate(zip(ranges,clip['sections'],strict=True)):
        args+=['-ss',start,'-t',end-start,'-i',source]
        elapsed+=end-start
        frames=round(elapsed*k.FPS)
        filters.append(k.short_section_filters(i,section,frames-count,len(ranges)-1)[0])
        count=frames
    n=len(ranges)
    filters.append(''.join(f'[v{i}]' for i in range(n))+f'concat=n={n}:v=1:a=0[base]')
    with tempfile.TemporaryDirectory(dir=k.WORK) as tmp:
        movie=Path(tmp)/'video.mp4'
        args+=['-i',path]
        if edit:
            cues=[(a/k.FPS,b/k.FPS,text) for a,b,text in edit['cues']]
            overlay=k.build_overlay(cues,count/k.FPS,Path(tmp),info['emphasis'],edit['title'])
            args+=['-f','concat','-safe','0','-i',overlay]
            filters.append(f'[base][{n+1}:v]overlay=format=yuv420,trim=end_frame={count}[out]')
        else:
            filters.append('[base]scale=432:768[out]')
        k.ffmpeg(*args,'-filter_complex',';'.join(filters),'-map','[out]','-map',f'{n}:a',
                 '-c:v','libx264','-preset','veryfast','-crf','20' if edit else '21','-g','30',
                 '-pix_fmt','yuv420p','-c:a','copy','-movflags','+faststart',movie)
        probe=json.loads(k.command('ffprobe','-v','error','-show_streams','-of','json',movie,capture_output=True,text=True).stdout)
        v,a=probe['streams']
        if int(v['nb_frames'])!=count or a['codec_type']!='audio':
            raise ValueError((v['nb_frames'],count,a['codec_type']))
        if edit:
            if (v['width'],v['height'])!=(1080,1920) or abs(float(a['duration'])-float(v['duration']))>.1:
                raise ValueError('Malfunction export')
            k.ffmpeg('-xerror','-i',movie,'-f','null','-')
            movie.replace(target)
            return
        movie.replace(dest)
        stamp.write_text(info['version']+e.digest(dest))

def prepare():
    ROOT.mkdir(exist_ok=True)
    items=e.build()
    project=[]
    for item in items:
        info=data(item)
        preview(item,info)
        project.append(info)
    page=(k.ROOT/'studio.html').read_text()
    content=json.dumps(project,ensure_ascii=False).replace('</','<\\/')
    (ROOT/'index.html').write_text(page.replace('__CLIPS__',content))

def validate(edit,info):
    if edit['version']!=info['version'] or edit['id']!=info['id']:
        raise ValueError('In the meantime, the base video has changed. Update the preview.')
    title=edit['title'].strip().splitlines()
    if not 1<=len(title)<=2 or any(not t.strip() or len(t)>30 for t in title):
        raise ValueError('The title may be one or two lines with a maximum of 30 characters per line.')
    if len(edit['cues'])!=len(info['cues']):
        raise ValueError('Different subtitles.')
    last=0
    for a,b,t in edit['cues']:
        if not (type(a) is int and type(b) is int and last<=a<b<=info['frames'] and b-a>=6):
            raise ValueError('Overlapping or too short.')
        if not isinstance(t,str) or not t.strip() or len(t)>36 or '\n' in t:
            raise ValueError('A felirat hossza 1–36 karakter lehet.')
        last=b
    if not 1<=len(edit['post'].strip())<=1500:
        raise ValueError('The length of the post text may be 1 - 1500 characters.')

def export(edit):
    from ellenorzes import srt_time
    items=e.build()
    item=next((x for x in items if x[1]['id']==edit['id']),None)
    if not item:
        raise ValueError('Unknown clip')
    info=data(item)
    validate(edit,info)
    OUTPUT.mkdir(exist_ok=True)
    identity=hashlib.sha256(json.dumps(edit,sort_keys=True).encode()).hexdigest()[:10]
    folder=OUTPUT/(item[0].stem+'-'+identity)
    if folder.is_dir() and (folder/'SHA256.txt').is_file() and (folder/'video.mp4').is_file() and (folder/'SHA256.txt').read_text()==e.digest(folder/'video.mp4'):
        return folder
    with tempfile.TemporaryDirectory(dir=k.WORK) as tmp:
        out=Path(tmp)/'export'
        out.mkdir()
        if info['cues']==edit['cues'] and info['title']==edit['title']:
            import shutil
            shutil.copyfile(item[0],out/'video.mp4')
        else:
            preview(item,info,edit,out/'video.mp4')
        (out/'SHA256.txt').write_text(e.digest(out/'video.mp4'))
        (out/'project.json').write_text(json.dumps(edit,ensure_ascii=False,indent=2))
        source=info['source']
        post=edit['title'].replace('\n',' ')+'\n\n'+edit['post']+'\n\nSource: '+source+'\n'
        (out/'post.txt').write_text(post)
        (out/'english.srt').write_text('\n'.join(f'{i}\n{srt_time(a/30)} --> {srt_time(b/30)}\n{t}\n'
            for i,(a,b,t) in enumerate(edit['cues'],1)))
        out.rename(folder)
    return folder

if __name__=='__main__':
    if sys.argv[1:]==['prepare']:
        prepare()
    elif len(sys.argv)==3 and sys.argv[1]=='export':
        print(export(json.loads(Path(sys.argv[2]).read_text())))
    else:
        sys.exit('python3 studio.py prepare | export project.json')
