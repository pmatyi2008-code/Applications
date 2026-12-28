from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parent.parent))
import train_server as s
s.state['verse']=s.local_passage('ISA.41.10')
s.state['verses']={v:s.local_passage('ISA.41.10',v) for v in ['kjv']}
s.ThreadingHTTPServer(('127.0.0.1',18765),s.Handler).serve_forever()
