import numpy as np, sys
from PIL import Image
def lab(a):
    a=a/255.0; a=np.where(a>0.04045,((a+0.055)/1.055)**2.4,a/12.92)
    M=np.array([[0.4124,0.3576,0.1805],[0.2126,0.7152,0.0722],[0.0193,0.1192,0.9505]])
    x=a@M.T/np.array([0.95047,1,1.08883]); f=np.where(x>0.008856,np.cbrt(x),7.787*x+16/116)
    return np.stack([116*f[...,1]-16,500*(f[...,0]-f[...,1]),200*(f[...,1]-f[...,2])],-1)
def de(p,q,box=None):
    A=np.array(Image.open(p).convert('RGB')).astype(float); B=np.array(Image.open(q).convert('RGB')).astype(float)
    if box: x,y,w,h=box; A=A[y:y+h,x:x+w]; B=B[y:y+h,x:x+w]
    d=np.sqrt(((lab(A)-lab(B))**2).sum(-1)); return d.mean(), (d>10).mean()*100
if __name__=='__main__':
    arc=sys.argv[1]; box=tuple(map(int,sys.argv[3].split(','))) if len(sys.argv)>3 else None
    for run in sys.argv[2].split(','):
        print(run, '%.2f dE, %.2f%% px dE>10'%de(arc, run, box))
