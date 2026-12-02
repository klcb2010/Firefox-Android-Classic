// ==UserScript==
// @name         lazyfix
// @namespace    local.zibll.lazyfix
// @version      4
// @description  make data-src take effect immediately
// @match        *://*/*
// @run-at       document-idle
// @grant        none
// ==/UserScript==
(function () {
'use strict';
var n = 0, bar = null;
function b(t) {
  if (!bar) {
    bar = document.createElement('div');
    bar.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:2147483647;background:#b00000;color:#fff;font:12px/1.5 sans-serif;padding:6px 8px;white-space:pre-wrap;word-break:break-all;';
    document.body.appendChild(bar);
  }
  bar.textContent = t;
}
function f(im) {
  var d = im.getAttribute('data-src');
  if (!d) return;
  if (im.getAttribute('fx') === d) return;
  im.setAttribute('fx', d);
  im.setAttribute('src', d);
  im.className = String(im.className).replace(/lazyload/g, '');
  im.style.setProperty('opacity', '1', 'important');
  n++;
}
function s(r) {
  if (!r || r.nodeType !== 1) return;
  if (r.tagName === 'IMG') f(r);
  var a = r.querySelectorAll('img[data-src]'), i;
  for (i = 0; i < a.length; i++) f(a[i]);
}
s(document.documentElement);
new MutationObserver(function (ms) {
  var k, j, m;
  for (k = 0; k < ms.length; k++) {
    m = ms[k];
    if (m.type === 'attributes') { f(m.target); continue; }
    for (j = 0; j < m.addedNodes.length; j++) s(m.addedNodes[j]);
  }
}).observe(document.documentElement, {
  childList: true, subtree: true, attributes: true, attributeFilter: ['data-src']
});
setTimeout(function () {
  var imgs = [].slice.call(document.querySelectorAll('img'));
  var natOk = 0, zero = 0, sample = null;
  imgs.forEach(function (im) {
    if (im.naturalWidth > 0) {
      natOk++;
      var w = im.getBoundingClientRect().width;
      if (w < 1) { zero++; if (!sample) sample = im; }
    }
  });
  var dl = document.querySelectorAll('div.lazyload').length;
  var txt = 'v4 IMG=' + imgs.length + ' FIX=' + n + ' 解码OK=' + natOk + ' 零宽=' + zero + ' div.lazyload=' + dl;
  if (sample) {
    var pa = sample.parentElement;
    var pr = pa.getBoundingClientRect();
    txt += '\n零宽样本: cls=' + (String(sample.className).slice(0, 30) || '-') +
           ' 父=' + pa.tagName + '.' + (String(pa.className).slice(0, 30) || '-') +
           ' 父=' + Math.round(pr.width) + 'x' + Math.round(pr.height);
  } else {
    txt += '\n所有解码成功的图都有宽度 -> 灰块不是 img';
  }
  b(txt);
}, 4000);
})();
