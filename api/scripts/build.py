from pathlib import Path
import shutil,json
root=Path(__file__).resolve().parents[1]
dist=root/'dist'
if dist.exists():shutil.rmtree(dist)
(dist/'server').mkdir(parents=True)
(dist/'.openai').mkdir()
assets=(root/'worker/assets.js').read_text().removeprefix('export const ASSETS = ').rstrip().removesuffix(';')
json.loads(assets)
source=(root/'worker/index.js').read_text().replace("import { ASSETS } from './assets.js';",'const ASSETS = '+assets+';')
(dist/'server/index.js').write_text(source)
shutil.copy(root/'.openai/hosting.json',dist/'.openai/hosting.json')
shutil.copytree(root/'drizzle',dist/'.openai/drizzle')
print('Built Worker, embedded assets and D1 schema migrations')
