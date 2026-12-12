// ==UserScript==
// @name         lazyfix
// @namespace    local.zibll.lazyfix
// @version      6
// @description  inspect page structure (blue bar)
// @match        *://*/*
// @run-at       document-idle
// @grant        none
// ==/UserScript==
(function () {
'use strict';
var bar = null;
function b(t) {
  if (!bar) {
    bar = document.createElement('div');
    bar.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:2147483647;background:#0044bb;color:#fff;font:12px/1.6 monospace;padding:6px 8px;white-space:pre-wrap;word-break:break-all;';
    document.body.appendChild(bar);
  }
  bar.textContent = t;
}
function sz(e) {
  if (!e) return '无';
  var r = e.getBoundingClientRect();
  return Math.round(r.width) + 'x' + Math.round(r.height);
}
function desc(sel) {
  var e = document.querySelector(sel);
  if (!e) return sel + ' 不存在';
  var out = sel + ' ' + sz(e);
  var im = e.tagName === 'IMG' ? e : e.querySelector('img');
  if (im) {
    out += ' | img ' + sz(im) + ' nat=' + im.naturalWidth + 'x' + im.naturalHeight +
           ' src=..' + String(im.getAttribute('src') || '').slice(-16);
  } else {
    out += ' | 内部无 img';
  }
  return out;
}
function run() {
  var lines = ['==== v6 蓝条 ===='];
  lines.push(desc('.zae-cat-cover'));
  lines.push(desc('.zae-cat-icon'));
  lines.push(desc('.swiper-container'));
  lines.push(desc('.swiper-slide'));
  lines.push(desc('.menu-graphic-card-item'));
  b(lines.join('\n'));
}
setTimeout(run, 5000);
})();
