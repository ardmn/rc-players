# `rc-player-edit` graphics layers as images

Evidence for `graphicsLayersAsImages()`, for a target whose player can't draw a component with a
graphics layer (Android 16's launcher).

`layer-as-image.png`, top to bottom: the document as a player that leaves the component out shows
it; the layer itself in the CMP player; and the same player on the rewritten document, which has no
layer. Left to right: a tilt hinged at the top (`rotationX`), a turn about the left edge
(`rotationY`), and all three rotations with a scale, a move and 60 % opacity.

`RcGraphicsLayerImagesRenderTest` (`:rc-player-compose:jvmTest`) draws it and checks that the last
two rows match.
