"""Independent Python reference implementation of the inspected Dicta lookup semantics.
No downloaded executable module is imported. SQLite table fidelity is validated separately.
"""
import sqlite3, json,sys,random,collections,pathlib,time
db=sqlite3.connect('file:'+str(pathlib.Path(sys.argv[1]).resolve())+'?mode=ro',uri=True)
db.row_factory=sqlite3.Row
db.execute('PRAGMA query_only=ON');db.execute('PRAGMA cache_size=-2048')
morph_cols='pos binyan gender number person tense status suffix_function suffix_gender suffix_number suffix_person'.split()
flags='shortened_form inversive_vav extended_form poetry aramaic pre_modern_form loazi_word passive tanakh artificial rabbinic'.split()
def meta(n):return json.loads(db.execute('SELECT value FROM metadata WHERE key=?',(n,)).fetchone()[0])
word_meta=meta('words_features');att_meta=meta('attested_features')
genre_names=att_meta['genres']['feature']['names']
prefixes={r[0]:json.loads(r[1]) for r in db.execute('SELECT prefix,spec FROM prefixes')}
def mo(row,features):
 return {c:features[c]['names'][row[c]] for c in morph_cols if row[c] is not None and row[c]>=0}
def mk(m):return tuple(m.get(c,'') for c in morph_cols)
def attachment(fn,r,m,p,w,genre):
 if r['inversive_vav']:return False
 last=p[-1];d=fn['def'];rel=fn['rel'];i=fn['interrog']
 pos=m.get('pos');tense=m.get('tense');person=m.get('person')
 suf=m.get('suffix_function') is not None
 construct=m.get('status') in ('CONSTRUCT','ABSOLUTECONSTRUCT')
 only=m.get('status')=='CONSTRUCT'
 medieval=genre in ('MedievalPoetry','CombinedPoetry');rab=genre in ('Rabbinic','Talmud','PreModern')
 if last=='ו':return True
 if last=='ה':
  if not (d or rel or i):return False
  if rel and not d and not i and len(p)>1 and p[-2]!='ו':return False
  if i and not d and len(p)>1:return False
  present=pos=='VERB' and tense=='PRESENT'
  if rel and not d and not present:return False
  if d and present:return False
 if pos=='COPULA':
  if r['lex'] in ('אֵין','לֵית') and (last in 'הק' or d):return False
  if r['lex'] in ('היי','הוּא') and last not in 'שוד':return False
  return True
 if pos=='SHEL_PREP':return not(d or last=='ק')
 if pos=='PROPERNAME':return not d
 if pos=='NOUN' or (pos=='VERB' and tense=='PRESENT'):
  if only or suf:
   if last=='ק':return False
   if d and (pos=='NOUN' or not suf or last!='ה'):return False
  elif pos=='NOUN' and last=='ק':return False
  return True
 if pos=='ADJECTIVE' and last=='ק':return False
 if pos=='VERB' and tense in ('PAST','FUTURE'):
  if medieval and last=='כ':return not d
  if rab and person=='3' and last in 'כלב':return not d
  return last in 'שדה' and not d
 if pos=='VERB' and tense=='IMPERATIVE':return False
 if pos=='VERB' and tense=='TOINFINITIVE' and w[0]=='ל':
  if not medieval and not rab and last=='ב':return not d
  if rab and last=='כ' and not suf:return not d
  return last in 'משדה' and not d
 if pos=='VERB' and tense=='TOINFINITIVE':return last not in 'קא' and not d
 return not (d and (suf or construct or (pos=='VERB' and tense=='BAREINFINITIVE')))
def options(q,g):
 modern=g in ('Modern','PreModern')
 seg=[('',q)]
 for n in range(1,min(7,len(q))):
  p=q[:n];w=q[n:]
  if p not in prefixes:continue
  if g not in ('Rabbinic','Talmud') and any(c in 'דאק' for c in p):continue
  if g not in ('Rabbinic','Talmud','PreModern') and any(a in 'בכל' and b=='ה' for a,b in zip(p,p[1:])):continue
  seg.append((p,w))
 groups=collections.defaultdict(list)
 for p,w in seg:
  rows=list(db.execute('SELECT * FROM words WHERE id IN (SELECT id FROM words WHERE word=? UNION SELECT id FROM words WHERE haser=? UNION SELECT id FROM alt WHERE form=?) ORDER BY id',(w,w,w)))
  if not rows:continue
  anchors=collections.defaultdict(set)
  for r in db.execute('SELECT * FROM attested WHERE wordform=? AND prefix=?',(w,p)):
   anchors[mk(mo(r,att_meta))].update(genre_names[i] for i in json.loads(r['genres'] or '[]'))
  for r in rows:
   m=mo(r,word_meta);forms=json.loads(r['maleh_forms'] or '[]');gs=anchors[mk(m)]
   if p:
    if 'ק' in p and not r['aramaic']:continue
    fs=[f for f in prefixes[p]['fns'] if attachment(f,r,m,p,w,g)]
   else:fs=[None]
   for f in fs:
    rare=m.get('pos')=='VERB' and (m.get('tense')=='BAREINFINITIVE' or m.get('suffix_function') is not None)
    rank=[g in gs,not f or not f['interrog'],g=='MedievalPoetry' or not r['poetry'],
          not(g=='PreModern' or r['pre_modern_form']),not(g=='Modern' and r['rabbinic']),
          modern and (not r['tanakh'] or m.get('pos')=='PROPERNAME'),modern and (w==r['word'] or w in forms),
          not rare and not prefixes.get(p,{}).get('rare',{}).get(g,False),not(modern and r['aramaic']),not r['artificial']]
    a={'id':r['id'],'lemmaID':r['lemma_id'],'prefix':p,'wordform':w,'word':r['word'],'haser':r['haser'],'malehForms':forms,'lex':r['lex'],'lexMaleh':r['lex_maleh'],'root':r['root'],'morphology':m,'flags':{k:bool(r[k]) for k in flags},'function':f,'genres':sorted(gs),'spelling':'real_maleh' if w==r['word'] else 'haser' if w==r['haser'] else 'alt_maleh','rank':list(map(int,rank))}
    groups[p,w,r['lemma_id'],mk(m)].append({k:v for k,v in a.items() if v is not None})
 unique={}
 for group in groups.values():
  alt=any(not x.get('function',{}).get('interrog',False) for x in group)
  for a in group:
   if alt and a.get('function',{}).get('interrog',False):continue
   key=a['prefix'],a['id'],tuple(sorted(a.get('function',{}).items()))
   unique.setdefault(key,a)
 return sorted(unique.values(),key=lambda a:a['rank'],reverse=True)

rng=random.Random(20261208);test=[]
for genre in ['Modern','Rabbinic','Talmud','PreModern','MedievalPoetry','ModernPoetry','CombinedPoetry']:
 for q in ['ספר','שמחה','כותבת','כתבו','הגדול','התלמידים','ובספר','בהספר','דאמר','קאמר','ולכשיכתבו','לקרוא','וכשהלך','הוא','של','לשם','זזזזזז','']:
  test.append([q,genre])
# Every original prefix gets exercised in modern and rabbinic modes, on a real ambiguous base.
for p in sorted(prefixes):
 for g in ['Modern','Rabbinic']:test.append([p+'ספר',g])
for i in rng.sample(range(4066984),180):
 row=db.execute('SELECT word,haser,maleh_forms FROM words WHERE id=?',(i,)).fetchone()
 for q in [row['word'],row['haser']]:
  if q:test.append([q,rng.choice(genre_names)])
for (form,) in db.execute('SELECT form FROM alt ORDER BY form LIMIT 120 OFFSET 30000'):
 test.append([form,'Modern'])
for i in rng.sample(range(695870),180):
 row=db.execute('SELECT wordform,prefix,genres FROM attested WHERE seq=?',(i,)).fetchone()
 if row['wordform']:test.append([(row['prefix'] or '')+row['wordform'],rng.choice(genre_names)])
# Bound test cardinality and preserve exact ordering.
test=list(map(list,dict.fromkeys(map(tuple,test))))
print('cases',len(test),flush=True)
t=time.perf_counter()
answers=[options(q,g) if q else [] for q,g in test]
pathlib.Path('queries.json').write_text(json.dumps(test,ensure_ascii=False,separators=(',',':')))
pathlib.Path('reference-results.json').write_text(json.dumps(answers,ensure_ascii=False,separators=(',',':')))
print('reference',len(test),'readings',sum(map(len,answers)),'seconds',time.perf_counter()-t)
