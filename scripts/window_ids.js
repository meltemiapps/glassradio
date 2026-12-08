ObjC.import('CoreGraphics');
function run(argv) {
  const list = ObjC.castRefToObject($.CGWindowListCopyWindowInfo($.kCGWindowListOptionOnScreenOnly, 0));
  const out = [];
  for (let i = 0; i < list.count; i++) {
    const w = list.objectAtIndex(i);
    const owner = ObjC.unwrap(w.objectForKey('kCGWindowOwnerName'));
    if (owner === argv[0]) {
      const layer = ObjC.unwrap(w.objectForKey('kCGWindowLayer'));
      if (layer === 0) out.push(ObjC.unwrap(w.objectForKey('kCGWindowNumber')));
    }
  }
  return out.join(' ');
}
