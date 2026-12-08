"""Finish names also determine drawable shader indices. Keep the order stable."""
FINISHES = {
    "fabric": {"intensity": 0.055, "falloff": 14, "roughness": 0.89, "metallic": 0.0},
    "plastic": {"intensity": 0.23, "falloff": 42, "roughness": 0.37, "metallic": 0.0},
    "metal": {"intensity": 0.53, "falloff": 76, "roughness": 0.31, "metallic": 0.40},
    "paper": {"intensity": 0.035, "falloff": 18, "roughness": 0.92, "metallic": 0.0},
}
