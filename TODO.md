Where Pitchfork's Liquid differs from Ruby Liquid. Each was checked
against Ruby Liquid 5.5, and against 5.14's source where 5.5 lacks the
feature. The conformance cases we skip, and why, are in
test/golden_liquid.nim.

## Keywords

* Decide whether `blank` should count Unicode whitespace. Ruby Liquid on
  its own counts ASCII whitespace, as Pitchfork does; with ActiveSupport
  loaded, as on Shopify, a non-breaking space is blank too.
