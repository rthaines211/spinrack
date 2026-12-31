"""Runs the app's bundled panel model on comic pages, on any computer.

Core ML only runs on a Mac, so this reads the model's own operations and
weights and works them out in PyTorch. For each picture it leaves what
measure_test.dart needs: NAME.raw (page size, then the model's rows) and
NAME.rgba (the 640 x 640 picture the model was given). See README.md.

    python3 run_model.py OUT_DIR page1.jpg page2.jpg ...
"""
import glob, os, struct, sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np, torch, torch.nn.functional as F
from PIL import Image
from coremltools.models.utils import load_spec
torch.set_num_threads(1)
P=os.path.join(os.path.dirname(os.path.abspath(__file__)),'../../ios/Runner/PanelDetector.mlpackage')
DT={10:np.float16,11:np.float32,21:np.int8,22:np.int16,23:np.int32,31:np.uint8,1:np.bool_}
blob=open(P+'/Data/com.apple.CoreML/weights/weight.bin','rb').read()
def val(v):
    t=v.type.tensorType; shape=[d.constant.size for d in t.dimensions]
    if v.WhichOneof('value')=='blobFileValue':
        sent,dt,size,off=struct.unpack_from('<IIQQ',blob,v.blobFileValue.offset)
        assert sent==0xDEADBEEF
        return np.frombuffer(blob,DT[t.dataType],int(np.prod(shape)) if shape else 1,off).reshape(shape)
    tv=v.immediateValue.tensor; k=tv.WhichOneof('value')
    if k=='strings': return tv.strings.values[0]
    if k=='bytes': a=np.frombuffer(tv.bytes.values,DT[t.dataType])
    else: a=np.array(list(getattr(tv,k).values))
    return a.reshape(shape) if shape else a.reshape(-1)[0]
class Net:
    def __init__(s):
        f=load_spec(P).mlProgram.functions['main']; s.b=list(f.block_specializations.values())[0]; s.c={}; s.ops=[]
        for o in s.b.operations:
            n=o.outputs[0].name
            if o.type=='const': s.c[n]=val(o.attributes['val'])
            elif o.type=='constexpr_affine_dequantize':
                a={k:val(v) for k,v in o.attributes.items()} or {k:(val(v.arguments[0].value) if v.arguments[0].WhichOneof('binding')=='value' else s.c[v.arguments[0].name]) for k,v in o.inputs.items()}
                q=a['quantized_data'].astype(np.float32); sh=[1]*q.ndim; sc=np.asarray(a['scale'],np.float32); zp=np.asarray(a['zero_point'],np.float32)
                if sc.ndim: sh[int(a['axis'])]=-1; sc=sc.reshape(sh)
                if zp.ndim: sh[int(a['axis'])]=-1; zp=zp.reshape(sh)
                s.c[n]=(q-zp)*sc
            else: s.ops.append(o)
        s.c={k:(torch.from_numpy(np.array(v,np.float32)) if isinstance(v,np.ndarray) and v.dtype in(np.float16,np.float32) else v) for k,v in s.c.items()}
    @torch.no_grad()
    def __call__(s,bgr):  # 1x3x640x640 float
        e={'image':bgr}
        def g(a):
            if a.WhichOneof('binding')=='value': return val(a.value)
            return e[a.name] if a.name in e else s.c[a.name]
        for o in s.ops:
            i={k:[g(a) for a in v.arguments] for k,v in o.inputs.items()}; x=i['x'][0] if 'x' in i else None; t=o.type
            if t=='cast': y=x
            elif t=='slice_by_index':
                nd=x.ndim; bg,en,st=[i[k][0] if k in i else [1]*nd for k in('begin','end','stride')]
                bm=i.get('begin_mask',[[False]*nd])[0]; em=i.get('end_mask',[[False]*nd])[0]
                y=x[tuple(slice(None if bm[d] else int(bg[d]),None if em[d] else int(en[d]),int(st[d])) for d in range(nd))]
                assert 'squeeze_mask' not in i or not any(i['squeeze_mask'][0])
            elif t=='concat': y=torch.cat(i['values'],int(i['axis'][0]))
            elif t=='conv':
                p=i['pad'][0] if i['pad_type'][0]=='custom' else [0]*4; assert i['pad_type'][0] in('custom','valid') and p[0]==p[1]
                y=F.conv2d(x,i['weight'][0],i['bias'][0] if 'bias' in i else None,tuple(map(int,i['strides'][0])),(int(p[0]),int(p[2])),1,int(i['groups'][0]))
            elif t=='silu': y=F.silu(x)
            elif t=='add': y=x+i['y'][0]
            elif t=='mul': y=x*i['y'][0]
            elif t=='exp': y=x.exp()
            elif t=='sigmoid': y=x.sigmoid()
            elif t=='max_pool': y=F.max_pool2d(x,tuple(map(int,i['kernel_sizes'][0])),tuple(map(int,i['strides'][0])),int(i['pad'][0][0]))
            elif t=='upsample_nearest_neighbor': y=F.interpolate(x,scale_factor=2,mode='nearest')
            elif t=='reshape': y=x.reshape(tuple(map(int,i['shape'][0])))
            elif t=='transpose': y=x.permute(tuple(map(int,i['perm'][0])))
            else: raise Exception(t)
            e[o.outputs[0].name]=y
        return y


NET=None
def page(job):
    global NET
    out,f=job; NET=NET or Net()
    im=Image.open(f).convert('RGB'); k=640/max(im.size)
    c=Image.new('RGBA',(640,640),(114,114,114,255)); c.paste(im.resize((round(im.width*k),round(im.height*k)),Image.BILINEAR),(0,0))
    c=c.convert('RGBA')
    y=NET(torch.from_numpy(np.asarray(c)[:,:,2::-1].copy()).permute(2,0,1)[None].float())[0].numpy()
    y=y[y[:,4]*y[:,5]>.02]; n=os.path.join(out,os.path.splitext(os.path.basename(f))[0])
    open(n+'.rgba','wb').write(c.tobytes()); open(n+'.raw','wb').write(np.concatenate([np.array(im.size,np.float32),y.reshape(-1)]).astype('<f4').tobytes())
if __name__=='__main__':
    out=sys.argv[1]; os.makedirs(out,exist_ok=True)
    with ProcessPoolExecutor(4) as p: list(p.map(page,[(out,f) for f in sys.argv[2:]],chunksize=8))
    print(len(sys.argv)-2,'pages')
