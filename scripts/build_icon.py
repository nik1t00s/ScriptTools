"""Rebuild ScriptTools PNG/ICO from its code-native motif; development requires Pillow."""
from pathlib import Path
from PIL import Image, ImageDraw
S=4
def box(values):return tuple(round(x*S) for x in values)
image=Image.new('RGBA',(256*S,256*S))
gradient=Image.new('RGBA',image.size)
pixels=gradient.load()
for y in range(256*S):
    for x in range(256*S):
        t=(x+y)/(512*S)
        pixels[x,y]=tuple(round(a+(b-a)*t) for a,b in zip((181,160,227,255),(114,85,176,255)))
mask=Image.new('L',image.size);ImageDraw.Draw(mask).rounded_rectangle(box((8,8,248,248)),58*S,fill=255)
image.paste(gradient,(0,0),mask)
d=ImageDraw.Draw(image)
points=[(87,82),(87,174)]
def quadratic(a,b,c):
    return [((1-t)**2*a[0]+2*(1-t)*t*b[0]+t*t*c[0],(1-t)**2*a[1]+2*(1-t)*t*b[1]+t*t*c[1]) for t in [n/32 for n in range(1,33)]]
points+=quadratic((87,174),(87,197),(110,197))+[(149,197)]
points+=quadratic((149,197),(172,197),(172,174))+[(172,134)]
d.line([box(point) for point in points],fill='white',width=15*S,joint='curve')
for x,y in ((87,82),(172,134)):
    d.ellipse(box((x-7.5,y-7.5,x+7.5,y+7.5)),fill='white')
for x,y in ((87,71),(172,112)):
    d.ellipse(box((x-22,y-22,x+22,y+22)),fill='white')
    d.ellipse(box((x-8,y-8,x+8,y+8)),fill='#9e85cf')
image=image.resize((256,256),Image.Resampling.LANCZOS)
assets=Path(__file__).resolve().parents[1]/'assets'
image.save(assets/'icon.png')
image.save(assets/'icon.ico',sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)])
