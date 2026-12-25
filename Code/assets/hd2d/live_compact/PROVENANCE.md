# Live compact A asset provenance

The target rest model, clothes, base head/hair and source motions derive from the free Quaternius Standard packs under CC0 1.0 Universal. No asset was purchased.

- https://quaternius.com/
- https://creativecommons.org/publicdomain/zero/1.0/
- Original pack license files and detailed source records are retained in assets-source/ and THIRD_PARTY_NOTICES.md at the project root.
- Project-authored generated UV atlas and geometry changes retain the existing description in assets-source/HERO_CUSTOMIZATION.md. This export does not assign a license to the entire project.
- Selected A approximately 4.916-head body proportions and the existing mature study face/hair are unchanged.
- Outsole low-strip skin repair is applied exactly once after compact rest/mesh rebinding.
- Sword motion: UAL2 Sword_Regular_B and Sword_Regular_B_Rec, adapted by stationary_attack.py; shield: Shield_OneShot, adapted by stationary_guard.py.
- Gaits are dense samples of CompactGaitContact.sample(float_source_frame), including the accepted continuous toe-off/landing correction and preserved flight. They are not interpolated legacy integer-only gait banks.
- tools/export_live_compact_assets.py and evidence/live_compact_export/ record exact source hashes, interpolation error, native Godot bone/skin parity, and limitations.

## Dash trail sheet

`hero_dash_ghosts.png` is an offline native Godot 4.7 Compatibility render of
this same compact A model and forehand adapter, using the production Player
touch input and dash/attack state clocks in `tools/bake_hero_dash_ghosts.tscn`.
It adds no external artwork. The 1024×768 transparent sheet is eight 128 px
columns (E, SE, S, SW, W, NW, N, NE); the first three rows sample ordinary dash
poses and the last three sample an overlapping attack/dash. Frames share the
normal rig's camera and foot marker, not the old 2D silhouette. These are
canonical short-action samples rather than exact per-frame full-body
snapshots of arbitrary gameplay. The runtime uses fixed atlas regions.

Regenerate with the native renderer (not headless):

    godot --path Code --rendering-method gl_compatibility --fixed-fps 60 res://tools/bake_hero_dash_ghosts.tscn -- --out=/absolute/path/hero_dash_ghosts.png

The bake validates all 48 nonempty, unclipped cells before saving. Reimport the
PNG with lossless compression and no mipmaps. Source and asset are versioned
together; the sheet does not grant a license to unrelated game assets.
