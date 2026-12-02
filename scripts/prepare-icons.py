from pathlib import Path
import sys
from PIL import Image, ImageDraw, ImageFilter

source = Path(sys.argv[1])
out = Path(sys.argv[2])
out.mkdir(parents=True, exist_ok=True)
# The approved dark rounded-square artwork has a white canvas.
# Recover its outer silhouette; fill scanlines to preserve the white cursor.
image = Image.open(source).convert('RGBA')
if image.width != image.height or image.width < 256:
    raise ValueError('Expected a square source icon of at least 256 pixels')
size = image.width
luma = image.convert('RGB').convert('L')
mask = Image.new('L', image.size)
draw = ImageDraw.Draw(mask)
pixels = luma.load()
for y in range(size):
    hits = [x for x in range(size) if pixels[x, y] < 115]
    if len(hits) > size // 5:
        draw.line((hits[0], y, hits[-1], y), fill=255)
mask = mask.filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.MinFilter(3))
bounds = mask.getbbox()
if not bounds or not (size * .75 < bounds[2] - bounds[0] < size * .98 and size * .75 < bounds[3] - bounds[1] < size * .98):
    raise ValueError(f'Unexpected icon silhouette: {bounds}')
mask = mask.filter(ImageFilter.GaussianBlur(size / 2048))
image.putalpha(mask)
bounds = mask.getbbox()
image = image.crop(bounds)
image.thumbnail((928, 928), Image.Resampling.LANCZOS)
canvas = Image.new('RGBA', (1024, 1024))
canvas.paste(image, ((1024-image.width)//2, (1024-image.height)//2))
assert canvas.getpixel((0,0))[3] == 0 and canvas.getpixel((512,512))[3] == 255
canvas.save(out/'MauTrail.png')
canvas.save(out/'MauTrail.icns', format='ICNS')
canvas.save(out/'MauTrail.ico', format='ICO', sizes=[(s,s) for s in (16,24,32,48,64,128,256)])
for path in (out/'MauTrail.icns', out/'MauTrail.ico'):
    with Image.open(path) as check:
        assert check.convert('RGBA').getpixel((0,0))[3] == 0, path
print('Verified transparent PNG, ICNS and ICO; bounds:',canvas.getbbox())
