from pathlib import Path
import gzip,hashlib,sys,json
src,dst=map(Path,sys.argv[1:])
assert hashlib.sha256(src.read_bytes()).hexdigest()=='0fbbaa614e8512fdf2dfe7ce091c0fd011074eae654041a2ccd78459ca24c0fc'
records={}
with gzip.open(src,'rt',encoding='utf-8') as f:
    header=f.readline().strip()
    assert header.startswith('dictionary=main:iw,locale=iw,')
    for line in f:
        if not line.strip():continue
        assert line.startswith(' word='),line
        d=dict(x.split('=',1) for x in line.strip().split(','))
        w=d['word'];freq=int(d['f'])
        assert not d['flags'] and int(d['originalFreq'])==freq and 0<=freq<=255 and 0<len(w)<48 and w not in records
        records[w]=freq
assert len(records)==94799
dst.write_text(''.join(str(freq)+'\t'+','.join(str(ord(x)) for x in word)+'\n' for word,freq in sorted(records.items())),encoding='utf8')
print('WORD SOURCE PASS',len(records),'all original frequencies and entries preserved; no ngram rows or shortcut rows',header)
