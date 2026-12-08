# K9 training models

Open any of the four `.blend` files in Blender to edit the mesh or its packed texture. The models use metres, with the origin on the ground. The compiled FiveM drawables and archetypes are in the resource's `stream/` directory.

**Made with AI** for JustBlueDolphin. The four models use the project's inventory artwork as references. Reverse faces and concealed surfaces were reconstructed from the visible materials.

Each pouch uses a 2048×1024 atlas. The left half holds the source-facing artwork. The right half gives the rear panel, belt webbing and hardware their own texture coordinates. The major attachment shapes are present in both game LODs.

## Rebuild the Blender scenes

The `references/` folder contains the registered 1024px WebP artwork. The Python files in `scripts/` build the geometry, unwrap the surfaces and bake each prop’s atlas. From this directory, run these commands with Blender on your path and Pillow and NumPy available to Python.

```sh
python scripts/texture.py
blender --background --factory-startup --python-exit-code 1 --python scripts/build.py
```

The builder writes the packed Blender scenes, diffuse atlases and triangle data for both levels of detail to `work/`. The stock server only needs the installable resource ZIP.
