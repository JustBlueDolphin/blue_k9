"""Bake the original training illustrations into independent surface maps. Made with AI."""
from pathlib import Path
import math
import numpy as np
from PIL import Image

from rigid_layout import (CAN_ANGLE, CAN_BODY, CAN_BOTTOM, CAN_PROFILE, CAN_TOP,
                          CAN_TOP_CENTER, CAN_TOP_RADII, CAN_WELL, CAN_Z0, CAN_Z1,
                          HEIGHT, LENGTH, MONEY_REGIONS, STRAP_LEFT, STRAP_RIGHT,
                          WIDTH, ellipse_ratio, money_project, strap_section)

def sample(image, x, y):
    """Bilinear sample in the artwork's original 256-coordinate framing."""
    a = np.asarray(image)
    x = np.clip(x * image.width/256 - .5, 0, image.width-1.001)
    y = np.clip(y * image.height/256 - .5, 0, image.height-1.001)
    ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
    dx, dy = np.expand_dims(x-ix, -1), np.expand_dims(y-iy, -1)
    return ((1-dy)*((1-dx)*a[iy,ix,:3]+dx*a[iy,ix+1,:3])
            + dy*((1-dx)*a[iy+1,ix,:3]+dx*a[iy+1,ix+1,:3]))

def fill(atlas, rect, paint):
    x0,y0,x1,y1 = rect
    uu,vv = np.meshgrid(np.linspace(0,1,x1-x0+1), np.linspace(0,1,y1-y0+1))
    raw = np.clip(paint(uu,vv),0,255).astype('uint8')
    pad=min(x0,y0,1023-x1,1023-y1,4)
    atlas.paste(Image.fromarray(np.pad(raw, ((pad,pad),(pad,pad),(0,0)), mode='edge')), (x0-pad,y0-pad))

def money_atlas(image):
    atlas=Image.new('RGB',(1024,1024),(52,48,39))
    def note(u,v):
        u=.005+u*.99; v=.012+v*.976
        x,y=money_project((u-.5)*LENGTH,(v-.5)*WIDTH,HEIGHT)
        art=sample(image,x,y)
        # The narrow strip beneath the physical band and clip has no source
        # pixels. Continue paper and border from the adjacent original note.
        substitute=np.where(u>.515,.75,.26)
        sx,sy=money_project((substitute-.5)*LENGTH,(v-.5)*WIDTH,HEIGHT)
        gold=(art[:,:,0]>art[:,:,1]*1.07)&(art[:,:,1]>art[:,:,2]*1.22)
        clip=(v>.76)&(u>.32)&(u<.64)&(np.mean(art,axis=-1)<158)
        hidden=((u>.31)&(u<.70)&gold)|clip
        return np.where(hidden[:,:,None],sample(image,sx,sy),art)
    def edges(axis,u,v):
        # Sample slightly inside the outermost sheet edges to avoid any
        # transparent matte on the cutout. Every face uses continuous UVs.
        h=1+(HEIGHT-2)*(1-v)
        if axis=='long':
            fx=np.where((u>.348)&(u<.652),.18+.10*u,u)
            x,y=money_project((fx-.5)*(LENGTH-2),-WIDTH/2+.3,h)
        else:
            x,y=money_project(-LENGTH/2+.5,(u-.5)*(WIDTH-2),h)
        return sample(image,x,y)
    sec=np.array(strap_section())
    distances=np.array([0,*np.cumsum(np.linalg.norm(np.diff(sec,axis=0),axis=1))])
    def strap(u,v):
        d=u*distances[-1]
        yy=np.interp(d,distances,sec[:,0])
        zz=np.interp(d,distances,sec[:,1])
        xx=STRAP_LEFT+(.033+.936*v)*(STRAP_RIGHT-STRAP_LEFT)
        # The camera saw the top and near face. Continue the same woven
        # material around the backside and underside without cloning the crest.
        top=zz>(HEIGHT-1)
        underside=(zz<2)&(np.abs(yy)<WIDTH/2)
        # Reflect the observed vertical fabric around the unseen back face.
        # Tile a clean area of the top webbing around the underside.
        repeat=np.abs((yy+26.)%38.-19.)
        py=np.where(underside,-38.+repeat,np.where(top,yy,-np.abs(yy)))
        pz=np.where(underside,HEIGHT+2.5,zz)
        x,y=money_project(xx,py,pz)
        art=sample(image,x,y)
        # On the far edge the metal clip occludes the strap. Reconstruct those
        # pixels with a corresponding piece of the same stitched webbing.
        bad=(art[:,:,0]<art[:,:,1]*1.10)|(art[:,:,1]<art[:,:,2]*1.26)
        paw=(yy>-12)&(yy<18)&(v>.21)&(v<.83)&top
        sx,sy=money_project(xx,-18.+2*np.sin(d*.067),HEIGHT+2.5)
        patch=sample(image,sx,sy)
        return np.where((bad&~paw)[:,:,None],patch,art)
    fill(atlas,MONEY_REGIONS['note'],note)
    fill(atlas,MONEY_REGIONS['edge_long'],lambda u,v:edges('long',u,v))
    fill(atlas,MONEY_REGIONS['edge_short'],lambda u,v:edges('short',u,v))
    fill(atlas,MONEY_REGIONS['strap'],strap)
    def swatch(rgb,grain,u,v):
        rng=np.random.default_rng(7317); noise=rng.normal(0,grain,size=u.shape)
        return np.array(rgb)+noise[:,:,None]
    fill(atlas,MONEY_REGIONS['metal'],lambda u,v:swatch((116,115,107),4,u,v))
    fill(atlas,MONEY_REGIONS['plate'],lambda u,v:swatch((80,78,73),3,u,v))
    fill(atlas,MONEY_REGIONS['dark'],lambda u,v:swatch((37,34,29),2,u,v))
    return atlas

def can_atlas(image):
    image=image.rotate(CAN_ANGLE,resample=Image.Resampling.BICUBIC)
    atlas=Image.new('RGB',(1024,1024),(38,37,34))
    profile=np.array(CAN_PROFILE)
    def side(u,v):
        theta=(u-.5)*2*math.pi
        h=CAN_Z0+(1-v)*(CAN_Z1-CAN_Z0)
        front=np.interp(h,profile[:,0],profile[:,2])
        rp=np.interp(h,profile[:,0],profile[:,3])
        # Sample the original facing hemisphere. On concealed surfaces, use
        # adjoining metal from the same height and keep the crest unique.
        a=.5*np.arcsin(np.sin(2*theta))
        cx=128.7+.75*(front-59)/179.
        ry=rp*ellipse_ratio(front)
        x=cx+rp*np.sin(a)
        y=front-ry+ry*np.cos(a)
        art=sample(image,x,y)
        back=(np.abs(theta)>.86)&(front>139.)&(front<174.1)&(a>0)
        sx=cx-rp*np.sin(a)
        sy=front-ry+ry*np.cos(a)
        return np.where(back[:,:,None],sample(image,sx,sy),art)
    def cap(u,v):
        cx,cy=CAN_TOP_CENTER
        rx,ry=CAN_TOP_RADII
        return sample(image,cx+(2*u-1)*rx,cy+(2*v-1)*ry)
    def underside(u,v):
        xx,yy=u-.5,v-.5
        rad=np.sqrt(xx*xx+yy*yy)
        brushed=3*np.sin(rad*480)+2*np.cos(np.arctan2(yy,xx)*2.3)
        shades=37+brushed
        return np.stack((shades+1,shades,shades-2),axis=-1)
    fill(atlas,CAN_BODY,side)
    fill(atlas,CAN_TOP,cap)
    fill(atlas,CAN_BOTTOM,underside)
    fill(atlas,CAN_WELL,lambda u,v:np.stack((13+8*v,13+7*v,12+7*v),axis=-1))
    return atlas

def make_textures(icon_dir, output_dir):
    icon_dir,output_dir=Path(icon_dir),Path(output_dir)
    for key,make in [('money',money_atlas),('explosives',can_atlas)]:
        with Image.open(icon_dir/f'k9_training_{key}.webp') as ref:
            make(ref.convert('RGBA')).save(output_dir/f'blue_k9_{key}_atlas.png')
