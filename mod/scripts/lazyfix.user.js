// ==UserScript==
// @name         lazyfix
// @namespace    local.zibll.lazyfix
// @version      5
// @description  fix zero-width swiper slides and pending data-src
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
    bar.style.cssText = 'position:fixed;left:0;right:0;top:0;z-index:2147483647;background:#006000;color:#fff;font:12px/1.5 sans-serif;padding:6px 8px;white-space:pre-wrap;word-break:break-all;';
    document.body.appendChild(bar);
  }
  bar.textContent = t;
}

// ---- 1. data-src -> src（仅当 lazysizes 没干活时） ----
function f(im) {
  var d = im.getAttribute('data-src');
  if (!d) return;
  if (im.getAttribute('fx') === d) return;
  im.setAttribute('fx', d);
  im.setAttribute('src', d);
  n++;
}
function s(r) {
  if (!r || r.nodeType !== 1) return;
  if (r.tagName === 'IMG') f(r);
  var a = r.querySelectorAll('img[data-src]'), i;
  for (i = 0; i < a.length; i++) f(a[i]);
}
s(document.documentElement);

// ---- 2. 强制 swiper / grid 重新测量 ----
function kick(tag) {
  window.dispatchEvent(new Event('resize'));
  window.dispatchEvent(new Event('orientationchange'));
  if (window.jQuery) { window.jQuery(window).trigger('resize'); }
  document.documentElement.style.setProperty('--lazyfix-kick', tag);
}

var kicks = [300, 1200, 2500, 4000];
kicks.forEach(function (t) {
  setTimeout(function () { kick(String(t)); }, t);
});

// ---- 3. 统计 ----
function stat() {
  var imgs = [].slice.call(document.querySelectorAll('img'));
  var ok = 0, zero = 0, slides = document.querySelectorAll('.swiper-slide').length, szero = 0;
  imgs.forEach(function (im) {
    if (im.naturalWidth > 0) {
      ok++;
      if (im.getBoundingClientRect().width < 1) zero++;
    }
  });
  [].slice.call(document.querySelectorAll('.swiper-slide')).forEach(function (sl) {
    if (sl.getBoundingClientRect().width < 1) szero++;
  });
  return 'v5 IMG=' + imgs.length + ' 解码OK=' + ok + ' 图零宽=' + zero +
         ' | slide=' + slides + ' slide零宽=' + szero + ' FIX=' + n;
}

setTimeout(function () { b(stat()); }, 6000);
})();
