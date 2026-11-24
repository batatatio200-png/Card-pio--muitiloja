# Optional banner module for regional catalog licenses

The Master owner can define a separate optional `store_banner` module price on a regional package that does not include banners in its base capabilities. When assigning the package, the owner explicitly selects whether the individual client bought that module and checks a separate confirmation that its payment was received. The selected amount and the owner's confirmation timestamp/account are snapshotted on the grant, so later edits to the package price do not rewrite the existing grant's recorded amount. A package that includes `store_banner` in its base capabilities cannot also set an optional price for the same module.

This records the owner's pricing and entitlement decision only. It does not collect a payment, generate a checkout or activate an unpaid license. Grants remain pending until the existing manual payment confirmation/activation process is completed.

The public offer carousel renders a provided image at its intrinsic aspect ratio with `object-fit: contain`, and places its copy below the full image. This avoids crop/stretch; tall assets are bounded to 70vh to keep the carousel usable. Cards without an image retain the existing fixed-height presentation.
