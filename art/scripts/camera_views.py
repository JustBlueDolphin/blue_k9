"""Model-to-viewer direction, roll in degrees and occupied fraction of the icon."""
from math import radians
from mathutils import Quaternion, Vector

VIEWS = {
    "weed": ((-0.50, -1.0, 0.22), 0, 0.84),
    "narcotics": ((0.43, -1.0, 0.25), 0, 0.84),
    "money": ((-0.55, -0.57, 0.61), 0, 0.84),
    "explosives": ((0.0, -0.9, 0.43), 24.5, 0.84),
}


def orientation(direction, roll):
    return (-Vector(direction)).to_track_quat("-Z", "Y") @ Quaternion((0, 0, 1), -radians(roll))
