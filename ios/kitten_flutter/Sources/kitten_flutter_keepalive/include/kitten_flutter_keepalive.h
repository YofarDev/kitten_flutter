#ifndef KITTEN_FLUTTER_KEEPALIVE_H
#define KITTEN_FLUTTER_KEEPALIVE_H

// Returns an address inside the keep-alive table. KittenFlutterPlugin calls it
// from `register(with:)`, so the object file holding the table is always
// linked into the app binary.
const void *kitten_espeak_keepalive_anchor(void);

#endif /* KITTEN_FLUTTER_KEEPALIVE_H */
