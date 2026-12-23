(() => {
  const seen = [], H = innerHeight, W = innerWidth, count = {};
  const add = (k, v, w) => { (count[k] ??= {})[v] = (count[k][v] ?? 0) + w; };
  for (const e of document.querySelectorAll('*')) {
    const r = e.getBoundingClientRect(); if (r.width < 4 || r.height < 4 || r.top >= H || r.bottom <= 0 || r.left >= W || r.right <= 0) continue;
    const s = getComputedStyle(e); if (s.visibility === 'hidden' || s.opacity === '0') continue;
    const text = [...e.childNodes].filter(n => n.nodeType === 3 && n.textContent.trim()).map(n => n.textContent.trim()).join(' ');
    const box = s.backgroundColor !== 'rgba(0, 0, 0, 0)' || s.borderTopWidth !== '0px' || s.boxShadow !== 'none';
    if (s.backgroundColor !== 'rgba(0, 0, 0, 0)') add('background', s.backgroundColor, Math.round(r.width * r.height));
    if (text) { add('font', s.fontFamily, text.length); add('text', s.color, text.length); }
    if (s.borderTopWidth !== '0px') add('border', s.borderTopWidth + ' ' + s.borderTopStyle + ' ' + s.borderTopColor, 1);
    if (box) add('radius', s.borderTopLeftRadius, 1);
    if (s.boxShadow !== 'none') add('shadow', s.boxShadow, 1);
    if ((text || box) && ['A','BUTTON','INPUT','H1','H2','H3','P'].includes(e.tagName) || (box && r.width > 150 && r.height > 100))
      seen.push([e.tagName, text.slice(0, 30), [r.left, r.top, r.width, r.height].map(Math.round).join(','), s.fontSize + '/' + s.lineHeight + '/' + s.fontWeight + '/' + s.letterSpacing, s.color, s.backgroundColor, 'r' + s.borderTopLeftRadius, s.borderTopWidth + ' ' + s.borderTopColor, s.boxShadow.slice(0, 60), 'p' + s.padding].join(' | '));
  }
  return JSON.stringify({ count, seen: seen.slice(0, 70) }, null, 1);
})()
