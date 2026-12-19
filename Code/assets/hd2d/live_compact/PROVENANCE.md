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
