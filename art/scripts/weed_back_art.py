"""Tailored UV islands for the reverse of the folding training pouch.

Each swatch represents one cut piece of cloth. The stitch pitch and thread
width are set for a pouch about 13 cm wide.
"""
import numpy as np
from PIL import Image, ImageDraw


def _cloth(w, h, base, pitch, seed, *, twill=False, fleece=False):
    rng = np.random.default_rng(seed)
    y, x = np.mgrid[:h, :w]
    # A dyed yarn changes tone along its length. Use a continuous phase warp
    # and separate yarn and fibre scales to avoid a rigid chequerboard.
    warp = (x + .39*np.sin(y*.022) + .19*np.sin(x*.08+y*.049)) / pitch[0]
    weft = (y + .34*np.sin(x*.018) + .20*np.sin(y*.10-x*.03)) / pitch[1]
    ridge_x = .5 + .5*np.cos(2*np.pi*warp)
    ridge_y = .5 + .5*np.cos(2*np.pi*weft)
    pattern = ((np.floor(warp+.5)+np.floor(weft+.5)) % 2) == 0
    if twill:
        pattern = ((np.floor(warp+.5)-np.floor(weft+.5)) % 4) < 3
    weave = np.where(pattern, ridge_x*(.48+.52*ridge_y),
                     ridge_y*(.48+.52*ridge_x))
    variation = 1.8*np.sin(x*.027+y*.021)*np.cos(y*.015) + 1.4*np.sin(x*.021-y*.034)
    noise = rng.normal(0, 2.5 if fleece else 1.65, (h,w))
    tone = (weave - .37)*(7 if fleece else 13) + variation + noise
    if fleece:
        # Short flock fibres running through the nap of the green cuff.
        grain = rng.normal(0, 2.2, (h,w))
        tone += (grain + np.roll(grain,1,axis=0))*.68
    return np.array(base)[None,None,:] + tone[:,:,None]


def _stitched(im, points, *, pitch=13, width=2, thread=(76,76,72), recess=(30,31,31)):
    """Follow the polyline with individual recessed needle holes and thread."""
    draw = ImageDraw.Draw(im)
    points = np.array(points, dtype=float)
    seg = np.linalg.norm(np.diff(points,axis=0),axis=1)
    arc = np.r_[0,np.cumsum(seg)]
    if arc[-1] < 1:
        return
    def xy(s):
        return tuple(np.interp(min(s,arc[-1]),arc,points[:,k]) for k in range(2))
    for i in range(int(arc[-1]/pitch)):
        a,b=xy(i*pitch),xy((i+.70)*pitch)
        draw.ellipse((a[0]-1,a[1]-1,a[0]+1,a[1]+1),fill=recess)
        draw.line([a,b],fill=thread,width=width)
        mid=xy((i+.35)*pitch)
        draw.point(mid, fill=tuple(min(255,v+11) for v in thread))


def _patch(name,w,h):
    y,x=np.mgrid[:h,:w]
    u,v=x/(w-1),y/(h-1)
    if name=="canvas":
        pixels=_cloth(w,h,(55,54,53),(3.15,3.65),75)
        pixels=(pixels-np.array([55,54,53]))*1.5+np.array([55,54,53])
        # Gentle compression creases are concentrated near the folded hems.
        near=np.minimum(u,1-u)
        fold=-5*np.exp(-((near-.038)/.012)**2)+2.2*np.exp(-((near-.065)/.02)**2)
        for side,origin,amp in [(0,.19,-3.0),(1,.75,-3.2),(0,.81,-2.3),(1,.24,-2.1)]:
            s=(u if side==0 else 1-u)
            fold+=amp*np.exp(-((v-origin-.11*s)/.012)**2)*np.exp(-s*7.5)
        # Fabric tension beside the loop anchors: tapered, directed folds with
        # a tiny neighbouring highlight, fading back to the flat cut panel.
        for anchor,atz,slope,side in [(.385,.143,-.27,-1),(.63,.148,-.18,1),
                                      (.39,.795,.16,-1),(.62,.825,.23,1)]:
            d=(u-anchor)*side
            profile=v-atz-slope*d
            fade=np.exp(-np.maximum(d,0)*8)*np.clip(d*45+1,0,1)
            fold+=fade*(-7.3*np.exp(-(profile/.009)**2)+4.2*np.exp(-((profile-.012)/.014)**2))
        pixels+=fold[:,:,None]
    elif name=="keeper":
        pixels=_cloth(w,h,(39,40,40),(3.4,4.3),83,twill=True)
        ribs=4.5*np.sin(2*np.pi*y/7.3)+1.5*np.sin(2*np.pi*y/3.65)
        edge=np.minimum(u,1-u)
        selvedge=4*np.exp(-((edge-.026)/.015)**2)-4*np.exp(-((edge-.060)/.014)**2)
        pixels+=(ribs+selvedge+2*np.sin(np.pi*u))[:,:,None]
    elif name in ("cuff","overlap"):
        pixels=_cloth(w,h,(28,108,60) if name=="cuff" else (29,116,65),
                      (2.2,2.4),53 if name=="cuff" else 56,fleece=True)
        margin=np.minimum(v,1-v)
        pixels+=(-6*np.exp(-((margin-.055)/.027)**2)+2*np.exp(-((margin-.10)/.038)**2))[:,:,None]
    else:
        rng=np.random.default_rng(194)
        r=np.sqrt(((u-.5)*2)**2+((v-.5)*2)**2)
        pixels=np.zeros((h,w,3))+np.array([45,48,46])
        grain=rng.normal(0,2.2,(h,w)) + 34*np.exp(-((r-.87)/.048)**2)-11*np.exp(-((r-.76)/.035)**2)
        grain+=6*np.exp(-((r-.64)/.018)**2)
        pixels+=grain[:,:,None]
    im=Image.fromarray(np.clip(pixels,0,255).astype("uint8"))
    if name=="canvas":
        for a in (.034,.966):
            _stitched(im,[(w*a,8),(w*a,h-8)],thread=(59,59,55),pitch=14)
    if name=="keeper":
        # Continuous edge stitching, upper box-X and a short lower tack.
        a,b=.095*w,.905*w
        top,bottom=18,.169*h
        for line in [[(a,top),(a,h-23)],[(b,top),(b,h-23)],
                     [(a,top),(b,top)],[(a,bottom),(b,bottom)],
                     [(a,top+2),(b,bottom-2)],[(b,top+2),(a,bottom-2)],
                     [(a,h-23),(b,h-23)]]:
            _stitched(im,line,pitch=12,width=2,thread=(76,75,69),recess=(21,23,22))
    elif name in ("cuff","overlap"):
        for v in (.055,.945):
            _stitched(im,[(0,h*v),(w-1,h*v)],pitch=10,width=2,
                      thread=(39,119,73),recess=(16,66,36))
        if name=="overlap":
            _stitched(im,[(.926*w,.073*h),(.926*w,.927*h)],thread=(44,122,76),
                      pitch=11,recess=(14,70,38))
    return im


def _unwrapped_cuff(tile,source):
    """Blend visible side fabric and its hem into the concealed length.

    The band goes behind the pouch between ring stations 14 and 38. The
    reference cuts off at each tangent, so its silhouette pixels cannot be
    stretched over the rear face.
    """
    from weed_back import CUFF_POINTS
    w,h=tile.size
    y,x=np.mgrid[:h,:w]
    j=14+24*x/(w-1)
    v=y/(h-1)
    pts=np.asarray(CUFF_POINTS)
    # Match the ring's Catmull-Rom stations, then the linear segments between
    # them, exactly as the piecewise mesh maps the front reference.
    i=np.arange(32)//2
    t=(np.arange(32)%2)[:,None]*.5
    a,b,c,d=pts[(i-1)%16],pts[i],pts[(i+1)%16],pts[(i+2)%16]
    ring=.5*(2*b+(-a+c)*t+(2*a-5*b+4*c-d)*t*t+(-a+3*b-3*c+d)*t*t*t)
    j0=np.floor(j).astype(int)%32
    jj=(j-np.floor(j))[:,:,None]
    p=ring[j0]*(1-jj)+ring[(j0+1)%32]*jj
    px,py=p[:,:,0],p[:,:,1]
    height=49.8+4.8*np.clip((px-54)/36,0,1)
    # Front-left and front-right surfaces retain their original green
    # pigmentation and edge stitches. Blend before each projected silhouette.
    weight=np.maximum(np.clip((j-31.4)/2.8,0,1), np.clip((17.6-j)/2.0,0,1))
    weight=weight*weight*(3-2*weight)
    ax=(np.clip(px,55.25,199.0)-36)*4-.5
    ay=np.clip((py+v*height)*4-.5,0,1022.99)
    i0=ax.astype(int); k0=ay.astype(int)
    dx=(ax-i0)[:,:,None]; dy=(ay-k0)[:,:,None]
    s=np.asarray(source)
    projected=(1-dy)*((1-dx)*s[k0,i0]+dx*s[k0,i0+1])+dy*((1-dx)*s[k0+1,i0]+dx*s[k0+1,i0+1])
    result=(1-weight[:,:,None])*np.asarray(tile)+weight[:,:,None]*projected
    return Image.fromarray(np.clip(result,0,255).astype("uint8"))


def bake(atlas):
    """Append the tailored material regions without resampling the icon."""
    if atlas.size!=(1024,1024):
        raise ValueError("Cannabis reference atlas must be 1024 square.")
    result=Image.new("RGB",(2048,1024),(38,39,37))
    result.paste(atlas,(0,0))
    from weed_back import _REGIONS
    for name,(x0,y0,x1,y1) in _REGIONS.items():
        if name=="cuff":
            tile=_patch(name,y1-y0,x1-x0)
            tile=_unwrapped_cuff(tile,atlas).transpose(Image.Transpose.ROTATE_270)
        else:
            tile=_patch(name,x1-x0,y1-y0)
        pad=np.pad(np.asarray(tile),((6,6),(6,6),(0,0)),mode="edge")
        result.paste(Image.fromarray(pad),(1024+x0-6,y0-6))
    return result
