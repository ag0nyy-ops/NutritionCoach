import sys
p,key,new=sys.argv[1:4]
L=open(p).read().split('\n'); hit=0
for i,l in enumerate(L):
    if l.startswith('| '+key+' |'): L[i]=new; hit+=1
if hit==0:
    last=max(i for i,l in enumerate(L) if l.startswith('| ') and not l.startswith('|---'))
    L.insert(last+1,new); hit=1
assert hit==1,(p,hit)
open(p,'w').write('\n'.join(L))
