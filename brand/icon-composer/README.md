# AppIcon import kit

`AppIcon.icon` is the Icon Composer document for this brand. It embeds the Default and Dark SVGs as editable vector sources, with explicit appearance variants; Icon Composer renders the system appearances and derives Mono from the default artwork. Keep this document in sync with `ios/MeasureTrail/Resources/AppIcon.icon`, which is the app's build input.

To rebuild the document, import `../exports/measuretrail-app-icon-default.svg` as the base image and `../exports/measuretrail-app-icon-dark.svg` as its Dark appearance variant. Keep both entries in the layer's `image-name-specializations` array. The Mono SVG/PNG exports remain review references. Let Icon Composer apply the system enclosure mask and Liquid Glass properties. Do not add shadows, blur, gradients, or a rounded-square mask to these sources.

The flat 1024×1024 validation exports live in `../exports/`.
