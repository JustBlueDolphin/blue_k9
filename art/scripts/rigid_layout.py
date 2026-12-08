"""Surface parameterization shared by Blender and the icon-to-atlas baker. Made with AI."""
from math import cos, pi, sin

# All dimensions below are in millimetres. Coordinates on the artwork use the
# inventory icon's 256-pixel frame, independent of the source's actual resolution.
LENGTH, WIDTH, HEIGHT = 176.0, 89.0, 43.0
STRAP_LEFT, STRAP_RIGHT = -22.3, 27.2
MONEY_REGIONS = {
    'note': (6, 6, 634, 309),
    'edge_long': (6, 321, 633, 479),
    'edge_short': (647, 321, 1017, 479),
    'strap': (7, 494, 1016, 1015),
    'metal': (652, 12, 821, 135),
    'plate': (840, 12, 1010, 135),
    'dark': (652, 152, 821, 288),
}
CAN_BODY = (4, 5, 1019, 746)
CAN_TOP = (6, 762, 262, 1018)
CAN_BOTTOM = (282, 762, 538, 1018)
CAN_WELL = (551, 766, 810, 1014)
CAN_ANGLE = -24.5
# Frontmost pixel of each turned edge, radius in the perspective source, and
# real radius. This preserves the cap profile without baking perspective into
# the physical dimensions of the cylinder.
CAN_RINGS = [
    (237.8, 49.6, 38.1), (237.1, 52.3, 40.1), (234.7, 54.4, 41.5),
    (232.0, 55.2, 42.0), (226.7, 55.9, 42.3), (225.0, 56.5, 42.6),
    (209.7, 57.0, 42.6), (208.0, 56.7, 42.4), (204.5, 56.4, 42.0),
    (202.1, 55.0, 41.0), (200.8, 53.2, 39.6), (198.8, 53.2, 39.6),
    (197.0, 55.4, 41.1), (194.5, 56.4, 41.7), (174.2, 56.7, 41.7),
    (172.5, 57.2, 42.0), (141.0, 57.8, 42.0), (138.9, 57.5, 41.7),
    (115.0, 58.3, 41.7), (112.8, 57.9, 41.4), (111.5, 55.8, 40.0),
    (109.8, 56.0, 40.0), (108.7, 58.3, 41.6), (105.6, 59.7, 42.4),
    (102.5, 60.2, 42.7), (101.4, 60.6, 42.9), (82.8, 60.8, 42.9),
    (81.5, 60.7, 42.8), (76.2, 60.5, 42.6), (71.1, 58.5, 41.2),
    (68.7, 56.0, 39.5), (67.8, 50.5, 35.7), (66.1, 48.5, 34.3),
    (63.5, 48.1, 34.1), (61.2, 48.0, 34.0), (59.8, 47.3, 33.6),
    (59.0, 46.0, 32.7),
]
# A mild perspective change is visible between the two end caps.
def ellipse_ratio(front):
    return .418 + (front - 59.) * .00041

def ring_height(front, radius_px):
    return (213.7 - (front - radius_px * ellipse_ratio(front))) * .82

CAP_HEIGHTS = {71.1: 137.1, 68.7: 138.0, 67.8: 138.05, 66.1: 138.2,
               63.5: 140.3, 61.2: 142.4, 59.8: 143.1, 59.0: 143.3}
CAN_PROFILE = [(CAP_HEIGHTS.get(front, ring_height(front, rp)), radius, front, rp)
               for front, rp, radius in CAN_RINGS]
CAN_Z0, CAN_Z1 = CAN_PROFILE[0][0], CAN_PROFILE[-1][0]
CAN_TOP_CENTER = (128.7, 39.8)
CAN_TOP_RADII = (46.0, 19.25)
# Actual locations of the vent mouths in the inventory illustration.
VENT_CENTRES = [(111.3,26.6),(133.6,24.5),(154.1,29.0),(96.3,33.9),
                (116.2,35.8),(130.6,33.4),(142.8,37.7),(163.1,37.8),
                (96.1,44.0),(113.4,42.7),(125.5,47.2),(140.0,44.5),
                (156.4,47.8),(111.8,52.3),(136.0,53.3)]

def uv(rect, u, v):
    return ((rect[0] + (rect[2]-rect[0])*u + .5) / 1024,
            1 - (rect[1] + (rect[3]-rect[1])*v + .5) / 1024)

def money_project(x, y, z):
    fx, fy, hz = x/LENGTH+.5, y/WIDTH+.5, z/HEIGHT
    return (92.2+143.2*fx-71.7*fy - (1-hz)*1.25,
            172.3-86.5*fx-45.1*fy + (1-hz)*40.9)

def strap_section():
    # Traverse the cross section from the rear top edge across the face,
    # down the near edge and around the two concealed surfaces.
    w, b, t, r = WIDTH/2+2.7, 0., HEIGHT+2.5, 4.2
    pts = [(w-r, t),(-w+r, t)]
    for cy, cz, start in [(-w+r,t-r,90),(-w+r,b+r,180),(w-r,b+r,270),(w-r,t-r,0)]:
        for i in range(6):
            a=(start+i*18)*pi/180
            p=(cy+r*cos(a),cz+r*sin(a))
            if abs(pts[-1][0]-p[0])+abs(pts[-1][1]-p[1])>1e-5:
                pts.append(p)
    return pts
