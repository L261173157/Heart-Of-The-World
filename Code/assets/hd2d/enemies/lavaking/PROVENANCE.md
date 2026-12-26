# Lava Turtle King (熔岩龟王) candidate
Original procedural mesh and articulated animation from `tools/build_lavaking_rig.py` (Blender 4.3), no external artwork. Layered irregular obsidian crown with visible molten seams, divergent horns, independently animated jaw and two-bone mace tail distinguish this model from Qingjia's low rounded bronze shell. 15 bones; 11 authored action clips include distinct windup and impact/recovery for the actual Guardian's three moves, second phase, hit and death. Not yet integrated into Guardian or an iPhone/Metal runtime; gameplay collision, ecology, damage, phase state and viewport allocation still require separate verification.

Native offline preflight: Godot 4.7 Compatibility, 128×128 orthographic camera
height 5.8, 11 clips × 8 headings × 4 phases = 352 nonempty/unclipped samples.
This is a standalone asset preview, not the gameplay integration.

    godot --path Code --rendering-method gl_compatibility res://tests/lavaking_asset_visual.tscn -- --out=/absolute/path/to/frames
