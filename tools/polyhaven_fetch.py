import json,urllib.request,os,ssl,sys
ca=os.path.expanduser('~/.ccr/ca-bundle.crt'); ctx=ssl.create_default_context(cafile=ca) if os.path.exists(ca) else None
def get(u): return urllib.request.urlopen(urllib.request.Request(u,headers={'User-Agent':'madori-studio/0.1'}),context=ctx,timeout=120).read()
for a in sys.argv[1:]:
    fi=json.loads(get(f'https://api.polyhaven.com/files/{a}'))['gltf']['1k']['gltf']
    d=f'src/{a}'; os.makedirs(d,exist_ok=True)
    open(f'{d}/{a}.gltf','wb').write(get(fi['url']))
    for rel,inc in fi['include'].items():
        p=f'{d}/{rel}'; os.makedirs(os.path.dirname(p),exist_ok=True); open(p,'wb').write(get(inc['url']))
    info=json.loads(get(f'https://api.polyhaven.com/info/{a}'))
    print(a,'authors',list(info['authors'].keys()),'files',1+len(fi['include']))
