"""Lossless SQLite representation of the two pinned Dicta Wordlist tables."""
from pathlib import Path
import sqlite3, json, hashlib, sys, time
import pyarrow.parquet as pq
r=Path(sys.argv[1]); out=Path(sys.argv[2])
assert not out.exists()
lock=json.loads((r/'source-lock.json').read_text())
names=['wordlist-v1.1.6.parquet','attested-wordlist-v1.0.0.parquet','prefix-table.json','wordlist_query.py']
for n in names:
 assert hashlib.sha256((r/n).read_bytes()).hexdigest()==lock['files'][n]['sha256'],n
con=sqlite3.connect(out)
con.execute('PRAGMA page_size=4096')
con.execute('PRAGMA journal_mode=DELETE')
con.execute('PRAGMA synchronous=NORMAL')
con.execute('PRAGMA temp_store=FILE')
con.execute('PRAGMA cache_size=-65536')
con.execute('PRAGMA application_id=0x4E49564D')
con.execute('PRAGMA user_version=1')
con.execute('CREATE TABLE metadata(key TEXT PRIMARY KEY,value TEXT NOT NULL) WITHOUT ROWID')
con.execute('CREATE TABLE alt(form TEXT NOT NULL,id INTEGER NOT NULL,PRIMARY KEY(form,id)) WITHOUT ROWID')
con.execute('CREATE TABLE prefixes(prefix TEXT PRIMARY KEY, spec TEXT NOT NULL) WITHOUT ROWID')
prefixes=json.loads((r/'prefix-table.json').read_text())
con.executemany('INSERT INTO prefixes VALUES(?,?)',[(k,json.dumps(v,ensure_ascii=False,separators=(',',':'))) for k,v in prefixes.items()])
receipt={}
for name,file in [('words',names[0]),('attested',names[1])]:
 p=pq.ParquetFile(r/file);schema=p.schema_arrow
 meta=json.loads(schema.metadata[b'huggingface'])['info']['features']
 columns=schema.names
 def typ(f):
  t=str(f.type)
  return 'INTEGER' if t=='int64' or t=='bool' else 'TEXT'
 ddl=[f'"{f.name}" {typ(f)}'+(' PRIMARY KEY' if name=='words' and f.name=='id' else '') for f in schema]
 if name=='attested':ddl.insert(0,'seq INTEGER PRIMARY KEY')
 con.execute('CREATE TABLE '+name+'('+','.join(ddl)+')')
 con.execute('INSERT INTO metadata VALUES(?,?)',(name+'_features',json.dumps(meta,ensure_ascii=False,separators=(',',':'))))
 def encode(row):
  return tuple(json.dumps(v,ensure_ascii=False,separators=(',',':')) if isinstance(v,list) else int(v) if isinstance(v,bool) else v for v in row.values())
 h=hashlib.sha256();n=0;altcount=0
 sql='INSERT INTO '+name+' VALUES('+','.join('?' for _ in range(len(columns)+(name=='attested')))+')'
 for batch in p.iter_batches(batch_size=25000):
  rows=batch.to_pylist()
  values=[encode(row) for row in rows]
  if name=='words':
   assert all(row['id']==n+i for i,row in enumerate(rows))
   con.executemany(sql,values)
   a=[(f,row['id']) for row in rows for f in set(row['maleh_forms'] or []) if f]
   con.executemany('INSERT INTO alt VALUES(?,?)',a);altcount+=len(a)
  else:
   con.executemany(sql,((n+i,*v) for i,v in enumerate(values)))
  for v in values:h.update((json.dumps(v,ensure_ascii=False,separators=(',',':'))+'\n').encode())
  n+=len(rows)
  if n%250000==0:print(name,n,flush=True)
 assert n==p.metadata.num_rows
 con.commit()
 receipt[name]={'rows':n,'source_canonical_sha256':h.hexdigest(),'alt_pairs':altcount}
 print(name,'imported',n,flush=True)
con.execute('CREATE INDEX word_lookup ON words(word)')
con.execute('CREATE INDEX haser_lookup ON words(haser)')
con.execute('CREATE INDEX anchor_lookup ON attested(wordform,prefix)')
con.execute('INSERT INTO metadata VALUES(?,?)',('source_lock',json.dumps(lock,ensure_ascii=False)))
con.commit()
for name in ['words','attested']:
 h=hashlib.sha256();n=0
 sql='SELECT * FROM '+name+' ORDER BY '+('id' if name=='words' else 'seq')
 for row in con.execute(sql):
  v=row if name=='words' else row[1:]
  h.update((json.dumps(v,ensure_ascii=False,separators=(',',':'))+'\n').encode());n+=1
 assert n==receipt[name]['rows'] and h.hexdigest()==receipt[name]['source_canonical_sha256'],name
 print(name,'full row roundtrip',n,h.hexdigest(),flush=True)
assert con.execute('SELECT count(*) FROM alt').fetchone()[0]==receipt['words']['alt_pairs']
assert con.execute('SELECT count(*) FROM prefixes').fetchone()[0]==328
assert con.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
con.close()
receipt.update({'prefixes':328,'bytes':out.stat().st_size,'sha256':hashlib.file_digest(out.open('rb'),'sha256').hexdigest(),'revision':lock['revision'],'license':lock['license']})
out.with_suffix('.receipt.json').write_text(json.dumps(receipt,indent=2)+'\n')
print('INDEX VERIFIED',json.dumps(receipt),flush=True)
