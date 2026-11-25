import json, os, glob
from pypdf import PdfReader
out = []
for p in sorted(glob.glob('/Users/liaosong/Fintech-Library/*.pdf')):
    try:
        r = PdfReader(p)
        meta = r.metadata or {}
        text = ''
        for pg in r.pages[:2]:
            text += pg.extract_text() or ''
        out.append({
            'file': os.path.basename(p),
            'pages': len(r.pages),
            'size': os.path.getsize(p),
            'meta': {k: str(v) for k, v in meta.items()},
            'head': text[:2200],
        })
    except Exception as e:
        out.append({'file': os.path.basename(p), 'error': str(e)})
print(json.dumps(out, ensure_ascii=False, indent=1))
