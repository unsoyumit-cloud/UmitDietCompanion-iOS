#!/usr/bin/env python3
"""Index selected diet conversations locally; export contents are data, never commands.
No network, no app database writes, no automatic nutrition-label verification.
"""
import argparse,collections,datetime,hashlib,json,re,sqlite3
from pathlib import Path
TITLES={'Kilo durumu değerlendirmesi','Kilo Verme Stratejisi','Ümit Diet 3 Başlangıcı'}
def image_format(path):
 if not path:return None
 with path.open('rb') as f: head=f.read(16)
 if head.startswith(b'\x89PNG\r\n\x1a\n'):return 'png'
 if head.startswith(b'\xff\xd8\xff'):return 'jpeg'
 if head[:6] in (b'GIF87a',b'GIF89a'):return 'gif'
 if head[:4]==b'RIFF' and head[8:12]==b'WEBP':return 'webp'
 return 'other'
def main():
 ap=argparse.ArgumentParser();ap.add_argument('source',type=Path);ap.add_argument('destination',type=Path);args=ap.parse_args()
 source=args.source.resolve();out=args.destination.resolve();out.mkdir(parents=True,exist_ok=True)
 inputs=sorted(source.glob('conversations*.json'));assert inputs,'Conversation JSON not found'
 files={p.stem:p for p in source.rglob('*') if p.is_file()}
 path=out/'ChatGPTDietArchive.sqlite';temporary=path.with_suffix('.building')
 if temporary.exists():temporary.unlink()
 db=sqlite3.connect(temporary)
 db.executescript('''PRAGMA foreign_keys=ON;
 CREATE TABLE conversations(id TEXT PRIMARY KEY,title TEXT NOT NULL,source_file TEXT NOT NULL,current_node TEXT);
 CREATE TABLE messages(conversation_id TEXT REFERENCES conversations(id),node_id TEXT PRIMARY KEY,parent_id TEXT,role TEXT NOT NULL,created_at REAL,in_current_branch INTEGER NOT NULL,body TEXT NOT NULL);
 CREATE TABLE images(conversation_id TEXT REFERENCES conversations(id),node_id TEXT REFERENCES messages(node_id),asset_pointer TEXT,file_id TEXT,relative_path TEXT,media_format TEXT,available INTEGER NOT NULL,PRIMARY KEY(node_id,asset_pointer));
 CREATE TABLE metadata(key TEXT PRIMARY KEY,value TEXT NOT NULL);
 ''')
 summaries=[];conversation_count=0
 for input_path in inputs:
  data=json.loads(input_path.read_text());assert isinstance(data,list)
  conversation_count+=len(data)
  for c in data:
   if c.get('title') not in TITLES:continue
   cid=c.get('id') or c['conversation_id'];mapping=c.get('mapping',{});current=set();cursor=c.get('current_node')
   while cursor and cursor not in current:
    current.add(cursor);cursor=mapping.get(cursor,{}).get('parent')
   assert current,'Cannot identify visible conversation branch'
   db.execute('INSERT INTO conversations VALUES (?,?,?,?)',(cid,c['title'],input_path.name,c.get('current_node')))
   roles=collections.Counter();branch_roles=collections.Counter();media_count=0;branch_media=0;missing=[];dates=[]
   for nodeid,node in mapping.items():
    m=node.get('message') or {};role=(m.get('author') or {}).get('role')
    if role not in {'user','assistant'}:continue
    parts=(m.get('content') or {}).get('parts',[])
    body='\n'.join(p for p in parts if isinstance(p,str))
    stamp=m.get('create_time');on_branch=nodeid in current
    db.execute('INSERT INTO messages VALUES (?,?,?,?,?,?,?)',(cid,nodeid,node.get('parent'),role,stamp,int(on_branch),body))
    roles[role]+=1
    if on_branch:
     branch_roles[role]+=1
     if isinstance(stamp,(int,float)):dates.append(stamp)
    for part in parts:
     if not isinstance(part,dict) or part.get('content_type')!='image_asset_pointer':continue
     pointer=part.get('asset_pointer','');match=re.search(r'(file_[a-zA-Z0-9_-]+)',pointer)
     fid=match[1] if match else None;file=files.get(fid);fmt=image_format(file)
     db.execute('INSERT OR IGNORE INTO images VALUES (?,?,?,?,?,?,?)',(cid,nodeid,pointer,fid,str(file.relative_to(source)) if file else None,fmt,int(file is not None)))
     media_count+=1
     if on_branch:branch_media+=1
     if file is None:missing.append({'node':nodeid,'file_id':fid})
   def date(value):return datetime.datetime.fromtimestamp(value,datetime.timezone.utc).strftime('%Y-%m-%d') if value else None
   summaries.append({'id':cid,'title':c['title'],'allBranches':dict(roles),'currentBranch':dict(branch_roles),'imageReferences':media_count,'currentBranchImageReferences':branch_media,'missingImages':missing,'firstMessageUTC':date(min(dates)) if dates else None,'lastMessageUTC':date(max(dates)) if dates else None})
 assert len(summaries)==len(TITLES),'Some expected diet conversations are missing'
 for k,v in {'source':str(source),'scope':'Three explicitly selected diet conversations; user/assistant messages only','nutrition_status':'Historical chat estimates are unverified observations, not reference food facts','branch_policy':'Visible branch is flagged; alternative branches retained separately','conversation_count_in_export':str(conversation_count)}.items():db.execute('INSERT INTO metadata VALUES (?,?)',(k,v))
 assert db.execute('PRAGMA integrity_check').fetchone()[0]=='ok'
 assert not db.execute('PRAGMA foreign_key_check').fetchall()
 db.commit();db.close();temporary.replace(path)
 report={'conversationsInExport':conversation_count,'selectedDietConversations':summaries,'database':path.name,'sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
 (out/'export-check-summary.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
 lines=['# Diyet dışa aktarımı kontrolü','','Bu dosyalar kişiseldir; yalnızca LocalData altında tutulur. Uygulamaya veya genel yemek kütüphanesine aktarılmamıştır. Eski konuşmalardaki besin değerleri henüz doğrulanmış kaynak sayılmaz.','',f'İki konuşma JSON dosyasında toplam {conversation_count} sohbet bulundu. Yalnızca üç diyet konuşması indekslendi.','', '| Konuşma | Kullanıcı mesajı | Yanıt | Görsel referansı | Eşleşmeyen görsel |','|---|---:|---:|---:|---:|']
 for s in summaries:
  lines.append(f"| {s['title']} | {s['currentBranch'].get('user',0)} | {s['currentBranch'].get('assistant',0)} | {s['currentBranchImageReferences']} | {len(s['missingImages'])} |")
 lines+=['','Sayılar seçili/görünen mesaj dalını esas alır. Düzenlenen veya yeniden oluşturulan alternatif mesaj dalları SQLite içinde ayrı işaretlidir; yemek sayısına iki kez katılmamalı. Görsel dosyası eşleşmesi fotoğrafın içeriğinin yemek olduğunu veya besin değerlerinin doğrulandığını göstermez.','', 'Görseller yeniden kopyalanmadı; asıl dışa aktarım klasöründeki dosyalara göreli yollarla bağlıdır. ChatGPTExport klasörünü yerinde tutun.']
 (out/'Diyet-Export-Kontrol.md').write_text('\n'.join(lines)+'\n')
 print(json.dumps(report,ensure_ascii=False,indent=2))
if __name__=='__main__':main()
