"""Export every terminal form of the versioned HXL2 ranked lexicon, preserving quantized rank."""
import pathlib,struct,sys
b=pathlib.Path(sys.argv[1]).read_bytes();assert b[:4]==b'HXL2'
n,sz=struct.unpack_from('<II',b,4)
chars=b[12:12+sz].decode().split('\n');base=(12+sz+7)//8*8
assert base+n*8==len(b)
words=[]
excluded=0
stack=[(0,'')]
while stack:
 i,w=stack.pop()
 letter,prob,mass,last,child=struct.unpack_from('<BBBBI',b,base+i*8)
 if i:w+=chars[letter]
 if prob:
  if w and len(w)<=48 and all(0x5d0<=ord(c)<=0x5ea or ord(c) in (0x5f3,0x5f4) for c in w):
   words.append((prob,w))
  else: excluded+=1
 if child:
  j=child
  while True:
   stack.append((j,w))
   if b[base+j*8+3]:break
   j+=1
words.sort()
with open(sys.argv[2],'x',encoding='utf8') as out:
 for prob,w in words:out.write(f'{w}\t{max(1,round(1e9*__import__("math").exp(-prob/10)))}\n')
print('ranked forms',len(words),'excluded non-Hebrew/overlong forms',excluded,'total',len(words)+excluded)
