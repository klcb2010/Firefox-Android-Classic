// ==UserScript==
// @name         lazyfix
// @namespace    local.zibll.lazyfix
// @version      3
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
    bar.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:2147483647;background:#b00000;color:#fff;font:13px/1.5 sans-serif;padding:6px 8px;';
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
  var all = document.querySelectorAll('img');
  var im = document.querySelector('img[data-src]') || all[0];
  var info = 'IMG=' + all.length + ' FIX=' + n;
  if (im) {
    info += ' | complete=' + im.complete + ' nat=' + im.naturalWidth + 'x' + im.naturalHeight + ' cw=' + im.clientWidth;
  }
  b('lazyfix3 ' + info);
}, 4000);
})();
