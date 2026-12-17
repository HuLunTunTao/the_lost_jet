"""Compile the registered Godot editor scenes without instantiating scenes or loading art.

Run from any directory. Use --check in CI. Generated .tres files retain the
existing runtime API. Source files use Godot's text format (one property per
line, multiline strings allowed); unknown editor nodes fail closed.
"""
from pathlib import Path
import argparse, hashlib, json, re
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / 'resource/rpg/knowledge/world_sources.json'
OUT = ROOT / 'resource/rpg/wells'
UID = {'qiming_hub': 'b4mnxv8qodenw', 'red_iron_belt': 'b5jhhdn0ll35',
       'shattered_rim': 'cdhc5r2s5xxih'}
KINDS = {'well_planet_def':'planet','well_star_def':'star','well_station_def':'station'}

def attr(header, name):
    m = re.search(r'\b'+name+r'="([^"]*)"', header)
    return m[1] if m else ''

def rid(expr, kind):
    match = re.fullmatch(kind+r'\("([^"]+)"\)', expr)
    if not match: raise ValueError('Expected '+kind+'; got '+expr)
    return match[1]

def properties(body):
    return {m[1]: m[2].rstrip() for m in re.finditer(
        r'^([A-Za-z0-9_/]+) = (.*?)(?=^[A-Za-z0-9_/]+ = |\Z)', body, re.M|re.S)}

def compile_world():
    outputs, world, refs, keys, digests = {}, [], [], set(), {}
    for src in json.loads(MANIFEST.read_text()):
        path = ROOT / src
        raw = path.read_text()
        digests[src] = hashlib.sha256(raw.encode()).hexdigest()
        ext, subs, nodes = {}, {}, []
        for m in re.finditer(r'^\[(ext_resource|sub_resource|node) ([^\n]+)\]\n(.*?)(?=^\[(?:ext_resource|sub_resource|node) |\Z)',raw,re.M|re.S):
            typ, head, body = m.groups()
            if typ == 'ext_resource':
                ext[attr(head,'id')] = (head,attr(head,'path'))
            elif typ == 'sub_resource':
                subs[attr(head,'id')] = (head,properties(body))
            else: nodes.append((head,properties(body)))
        def script(d): return Path(ext[rid(d['script'],'ExtResource')][1]).stem
        def sub(expr): return subs[rid(expr,'SubResource')][1]
        def quoted(expr): return json.loads(expr.removeprefix('&'))
        srcnode = nodes[0][1]
        if script(srcnode) != 'world_source': raise ValueError(src)
        settings = sub(srcnode['settings']).copy()
        wid = quoted(settings['well_id'])
        if not re.fullmatch(r'[a-zA-Z0-9_-]+',wid): raise ValueError('Invalid well key: '+wid)
        well_key = 'well/'+wid
        if well_key in keys: raise ValueError('Duplicate '+well_key)
        keys.add(well_key)
        parts, used, extras = {}, set(), {}
        for head,d in nodes[1:]:
            if script(d)=='world_reference':
                refs.append((src,quoted(d['entity_ref'])));continue
            if script(d)!='world_placement': raise ValueError(src+' unsupported node '+head)
            proto=d['template']
            if proto.startswith('ExtResource'):
                # External typed template: merge its own isolated namespace before cloning.
                eid=rid(proto,'ExtResource'); template_path=ext[eid][1]
                if not template_path.startswith('res://') or not template_path.endswith('.tres'):
                    raise ValueError('Template must be a local Resource')
                traw=(ROOT/template_path[6:]).read_text()
                digests[template_path]=hashlib.sha256(traw.encode()).hexdigest()
                tag='Tpl'+hashlib.sha256(template_path.encode()).hexdigest()[:12]+'_'
                def rename(s):
                    return re.sub(r'((?:ExtResource|SubResource)\(")([^"]+)("\))',lambda x:x[1]+tag+x[2]+x[3],s)
                for b in re.split(r'(?=^\[)',traw,flags=re.M):
                    hdr,_,body=b.partition('\n')
                    if hdr.startswith('[ext_resource '):
                        k=attr(hdr,'id');ext[tag+k]=(hdr[14:-1].replace('id="'+k+'"','id="'+tag+k+'"'),attr(hdr,'path'))
                    elif hdr.startswith('[sub_resource '):
                        k=attr(hdr,'id');subs[tag+k]=(hdr[14:-1].replace('id="'+k+'"','id="'+tag+k+'"'),properties(rename(body)))
                    elif hdr=='[resource]': template=properties(rename(body))
            else: template=sub(proto)
            kind=KINDS[script(template)];eid=quoted(d['entity_id'])
            key=kind+'/'+(quote(wid,safe='')+'/' if kind!='station' else '')+quote(eid,safe='')
            if not eid or key in keys: raise ValueError(src+' duplicate/empty entity '+key+' '+head)
            keys.add(key)
            record=template.copy()
            record.update({'station_id' if kind=='station' else 'id':d['entity_id'],'display_name':d['display_name'],'position':d.get('position','Vector2(0, 0)')})
            if 'codex_notes' in d:
                n=rid(d['codex_notes'],'SubResource'); nested={n,*re.findall(r'SubResource\("([^"]+)"\)',sub(d['codex_notes']).get('sections',''))}
                if nested & used: raise ValueError(src+' shared mutable notes: '+key)
                used.update(nested);record['codex_notes']=d['codex_notes']
            ident='Entity_'+hashlib.sha256(key.encode()).hexdigest()[:18]
            extras[ident]=record;parts.setdefault(kind,[]).append((key,ident))
        for kind, rows in parts.items():
            settings[kind+'s']='['+', '.join('SubResource("'+v+'")' for _,v in sorted(rows))+']'
        combined={k:v for k,(_,v) in subs.items()};combined.update(extras)
        order, needed_ext=[],set()
        def visit(d, stack):
            for val in d.values():
                needed_ext.update(re.findall(r'ExtResource\("([^"]+)"\)',val))
                for name in re.findall(r'SubResource\("([^"]+)"\)',val):
                    if name in stack: raise ValueError('Resource cycle')
                    if name not in order: visit(combined[name],stack|{name});order.append(name)
        visit(settings,set())
        def emit(d): return '\n'.join(k+' = '+v for k,v in d.items())
        if any('type="Script"' not in ext[e][0] for e in needed_ext): raise ValueError('Use a lazy path, not an eager asset: '+src)
        uid=(' uid="uid://'+UID[wid]+'"') if wid in UID else ''
        blocks=['[gd_resource type="Resource" script_class="GravityWellDef" format=3'+uid+']',
                '\n'.join('[ext_resource '+ext[e][0]+']' for e in sorted(needed_ext))]
        blocks.extend('[sub_resource type="Resource" id="'+k+'"]\n'+emit(combined[k]) for k in order)
        blocks.append('[resource]\n'+emit(settings))
        target=OUT/(wid+'.tres');outputs[target]='\n\n'.join(blocks)+'\n'
        world.append({'id':wid,'definition':'res://'+str(target.relative_to(ROOT))})
    for src,key in refs:
        if key not in keys: raise ValueError(src+' dangling view reference: '+key)
    outputs[MANIFEST.with_name('world_catalog.json')]=json.dumps(dict(schema=1,sources=digests,wells=sorted(world,key=lambda x:x['id']),keys=sorted(keys)),ensure_ascii=False,sort_keys=True,indent=2)+'\n'
    outputs[ROOT/'scripts/rpg/knowledge/world_catalog_paths.gd'] = (
        "class_name WorldCatalogPaths\nextends RefCounted\n\n# 由工具生成，不手改。\nconst WELLS := [\n"
        + "".join("\t"+json.dumps(w["definition"])+",\n" for w in sorted(world,key=lambda x:x["id"])) + "]\n")
    return outputs

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--check',action='store_true');args=p.parse_args()
    for path,content in compile_world().items():
        if args.check:
            if not path.exists() or path.read_text()!=content: raise SystemExit(f'Stale: {path}')
        else: path.write_text(content)
