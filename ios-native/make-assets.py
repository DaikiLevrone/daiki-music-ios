from PIL import Image
from pathlib import Path
import hashlib,json
p=Path("DaikiMusicLogo.png")
assert hashlib.sha256(p.read_bytes()).hexdigest()=="5501612701ab9224e04ad8c0e0126c8086a2e8d97431e5e8982c3a69111a00c8"
img=Image.open(p).convert("RGB")
mask=img.convert("L").point(lambda v:0 if v<12 else v)
note=Image.new("RGBA",img.size,(255,255,255,255));note.putalpha(mask);note=note.crop(mask.getbbox())
note.thumbnail((660,660),Image.Resampling.LANCZOS)
icon=Image.new("RGBA",(1024,1024),(18,19,24,255))
icon.alpha_composite(note,((1024-note.width)//2,(1024-note.height)//2))
root=Path("Assets.xcassets");root.mkdir(exist_ok=True)
(root/"Contents.json").write_text(json.dumps({"info":{"author":"xcode","version":1}}))
dest=root/"AppIcon.appiconset";dest.mkdir(exist_ok=True)
icon.convert("RGB").save(dest/"AppIcon.png")
(dest/"Contents.json").write_text(json.dumps({"images":[{"filename":"AppIcon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}))
