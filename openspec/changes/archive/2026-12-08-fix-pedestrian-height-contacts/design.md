# Design

Capture the walk-side endpoints before any approach changes. Apply the final walk connection once the floor is known, so both first-pass and lowered roofs share the same logic.

Evaluate the polygon triangulation and any valid centre fan as graded surfaces. Aggregate the highest and lowest heights across their intersections with the roof. This preserves the cover classification and leaves room under both meshes.

Preserve the existing grade solution around fixed road vertices. Restore any qualifying sidewalk anchors displaced by the grade solver, and use the existing trench and steps data where a restored anchor makes an adjacent segment too steep. For pack exports, apply this fallback after sampling the carved terrain. Preserve those shared heights during terrain lifting.
