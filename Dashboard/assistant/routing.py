"""Immediate source routing; uncertain answers can request more evidence afterwards."""
import re
from knowledge import fold, relevant_sections

def plan_sources(question, mode, previous, history, infer=None, web_enabled=True):
    if mode != 'auto':
        return {'dashboard':mode=='dashboard','web':mode=='web' and web_enabled,'decision':'manual'}
    q=fold(question)
    explicit_web=bool(re.search(r'internet|search online|web search|look up',q))
    recent=bool(re.search(r'latest|recent|news|current price',q))
    personal=bool(re.search(r'my |alarm|dashboard|on screen|timetable|calendar|daily verse',q))
    followup=previous in ('dashboard','mixed') and bool(re.match(r'^(and |then |there |tomorrow)',q))
    explanation=bool(re.match(r'^(what is |what does |how does |why )',q))
    sections=set(relevant_sections(question))
    live=not explanation and bool(sections & {'vonatok','idojaras'})
    # A generic RAM/Bible/train explanation does not need the user's private state.
    dashboard=personal or followup or live
    web=explicit_web or (recent and not dashboard)
    return {'dashboard':dashboard,'web':web and web_enabled,'decision':'fast'}

def uncertain(reply):
    return bool(re.search(r"not sure|do not know|don.t know|insufficient information|cannot verify",fold(reply)))

def scope_of(plan):
    return 'mixed' if plan['dashboard'] and plan['web'] else 'dashboard' if plan['dashboard'] else 'web' if plan['web'] else 'general'
