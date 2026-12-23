import re,sys
for d in sys.argv[1:]:
  L=open(d if d.startswith('/') else '/tmp/L/%s/log.txt'%d).read().split('\n'); out=[]
  for i,l in enumerate(L):
    m=re.match(r'frame (\d+) G=(\d+) .* lagc=(-?\d+)',l)
    if m and int(m.group(2))%600<60:
      p=re.search(r'alloc=(\d+) vlines=(\d+) hlines=(\d+)',L[i+1]) if i+1<len(L) else None
      out.append((int(m.group(2))//600*600,int(m.group(3)))+(tuple(int(x) for x in p.groups()[:3]) if p else (0,0,0)))
  print(d, ' '.join('%d:%d/%d/%d/%d'%(o[0]//100,o[1],o[2]-q[2],o[3]-q[3],o[4]-q[4]) for q,o in zip(out,out[1:])))
