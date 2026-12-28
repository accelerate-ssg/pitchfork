Where Pitchfork's Liquid differs from Ruby Liquid. Each was checked
against Ruby Liquid 5.5, and against 5.14's source where 5.5 lacks the
feature.

## Keywords

* Read a keyword after a dot as a property name. `page.empty`, `.nil`,
  `.null`, `.true`, `.false`, `.if`, `.for`, `.case`, `.in` and `.not`
  render the object instead of its property, and `.contains`, `.and` and
  `.or` render a boolean. `page.blank` works, and so does `page['empty']`.
* Stop treating nil as `empty`. `{% if x == empty %}` is true for nil and
  for a variable that is not there; in Ruby Liquid only a string, list or
  object with nothing in it is empty. Mustache and Handlebars sections
  compare against `empty` through the same check, so run their suites.
* Make an ordering comparison with `empty` false. `{% if empty > 1 %}`
  raises; `blank` already gives false.
* Give `empty` the `default` filter's fallback. `{{ empty | default: 'd' }}`
  renders nothing, where Ruby Liquid and `blank` give `d`. Making `empty`
  the empty string there, as below, does it.
* Make `empty` the empty string where nothing is compared with it, as
  `blank` is. After `{% assign e = empty %}`, `{% if list == e %}` is true
  for an empty list; in Ruby Liquid `e` is `""` and it is false. The
  compiler already tells the two places apart for `blank`.
* Decide whether `blank` should count Unicode whitespace. Ruby Liquid on
  its own counts ASCII whitespace, as Pitchfork does; with ActiveSupport
  loaded, as on Shopify, a non-breaking space is blank too.

## Filters

* Add `h`, the alias of `escape`.
* Add `find`, `find_index`, `has`, `reject` and `squish`, which Ruby Liquid
  has gained since 5.5.

## Tags

* Add `{% doc %}`, which Ruby Liquid has gained since 5.5. Its body is not
  rendered. Today the tag is ignored and the body renders.
