// Lumen site: scroll reveals, counters, parallax, the hero menu bar mock,
// copy buttons and the storage tabs. Loaded in <head> so the "js" class is
// set before first paint; everything else waits for the DOM.
(function () {
  "use strict";

  var root = document.documentElement;
  root.classList.add("js");

  var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
  function motionOK() { return !reduceMotion.matches; }

  function ready(fn) {
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", fn);
    else fn();
  }

  ready(function () {
    header();
    clock();
    panelToggle();
    copyButtons();
    tabs();
    speedDiagram();
    reveals();
    counters();
    parallax();
  });

  function header() {
    var el = document.querySelector(".site-header");
    if (!el) return;
    var onScroll = function () { el.classList.toggle("is-scrolled", window.scrollY > 8); };
    onScroll();
    window.addEventListener("scroll", onScroll, { passive: true });
  }

  // The fake menu bar shows the visitor's own clock.
  function clock() {
    var els = document.querySelectorAll("[data-clock]");
    if (!els.length) return;
    var fmt;
    try {
      fmt = new Intl.DateTimeFormat(undefined, { weekday: "short", day: "numeric", month: "short", hour: "numeric", minute: "2-digit" });
    } catch (e) { return; }
    function tick() {
      var text = fmt.format(new Date()).replace(/,/g, "");
      els.forEach(function (el) { el.textContent = text; });
    }
    tick();
    setInterval(tick, 15000);
  }

  // Clicking the Lumen menu bar item opens and closes the panel, like the real app.
  function panelToggle() {
    var item = document.querySelector("[data-panel-root]");
    var btn = item && item.querySelector("[data-panel-toggle]");
    if (!btn) return;
    var desk = item.closest(".desk--hero");
    var inner = item.querySelector(".panel-inner");
    var finishIntro = function () { if (desk) desk.classList.add("intro-done"); };
    if (inner) inner.addEventListener("animationend", finishIntro, { once: true });
    if (!motionOK()) finishIntro();
    btn.addEventListener("click", function () {
      finishIntro();
      var open = btn.getAttribute("aria-expanded") === "true";
      btn.setAttribute("aria-expanded", open ? "false" : "true");
      item.classList.toggle("is-closed", open);
    });
  }

  function copyButtons() {
    document.querySelectorAll("[data-copy]").forEach(function (btn) {
      var label = btn.textContent;
      var timer;
      btn.addEventListener("click", function () {
        var text = btn.getAttribute("data-copy");
        var done = function () {
          btn.textContent = "Copied";
          btn.classList.add("is-copied");
          clearTimeout(timer);
          timer = setTimeout(function () {
            btn.textContent = label;
            btn.classList.remove("is-copied");
          }, 1800);
        };
        if (navigator.clipboard && window.isSecureContext) {
          navigator.clipboard.writeText(text).then(done, function () { fallbackCopy(text) && done(); });
        } else if (fallbackCopy(text)) {
          done();
        }
      });
    });
  }

  function fallbackCopy(text) {
    var ta = document.createElement("textarea");
    ta.value = text;
    ta.setAttribute("readonly", "");
    ta.className = "visually-hidden";
    ta.style.position = "fixed";
    ta.style.opacity = "0";
    document.body.appendChild(ta);
    ta.select();
    var ok = false;
    try { ok = document.execCommand("copy"); } catch (e) { ok = false; }
    document.body.removeChild(ta);
    return ok;
  }

  function tabs() {
    document.querySelectorAll("[data-tabs]").forEach(function (rootEl) {
      var list = rootEl.querySelector('[role="tablist"]');
      var tabEls = Array.prototype.slice.call(rootEl.querySelectorAll('[role="tab"]'));
      if (!list || !tabEls.length) return;

      function select(tab, focus) {
        tabEls.forEach(function (t) {
          var on = t === tab;
          t.setAttribute("aria-selected", on ? "true" : "false");
          t.tabIndex = on ? 0 : -1;
          var panel = document.getElementById(t.getAttribute("aria-controls"));
          if (panel) panel.classList.toggle("is-active", on);
        });
        if (focus) tab.focus();
      }

      tabEls.forEach(function (tab, i) {
        tab.addEventListener("click", function () { select(tab, false); });
        tab.addEventListener("keydown", function (e) {
          var next = null;
          if (e.key === "ArrowRight") next = tabEls[(i + 1) % tabEls.length];
          else if (e.key === "ArrowLeft") next = tabEls[(i - 1 + tabEls.length) % tabEls.length];
          else if (e.key === "Home") next = tabEls[0];
          else if (e.key === "End") next = tabEls[tabEls.length - 1];
          if (next) { e.preventDefault(); select(next, true); }
        });
      });

      list.hidden = false;
      rootEl.classList.add("is-enhanced");
      select(tabEls[0], false);
    });
  }

  function speedDiagram() {
    document.querySelectorAll(".speed-stream i").forEach(function (el, i) {
      el.style.setProperty("--i", String(i));
    });
  }

  function onceVisible(els, fn, options) {
    if (!("IntersectionObserver" in window)) { els.forEach(fn); return; }
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) { io.unobserve(entry.target); fn(entry.target); }
      });
    }, options || { rootMargin: "0px 0px -10% 0px", threshold: 0.12 });
    els.forEach(function (el) { io.observe(el); });
  }

  function reveals() {
    var els = Array.prototype.slice.call(document.querySelectorAll(".reveal, .speed"));
    onceVisible(els, function (el) { el.classList.add("is-in"); });
  }

  // Numbers tick up from zero the first time they come into view.
  function counters() {
    var els = Array.prototype.slice.call(document.querySelectorAll("[data-count-to]"));
    if (!els.length || !motionOK()) return;
    els.forEach(function (el) {
      el.textContent = format(el, 0);
    });
    onceVisible(els, function (el) {
      var to = parseFloat(el.getAttribute("data-count-to"));
      var delay = el.closest(".desk--hero") ? 350 : 150;
      var duration = 1300;
      var start = null;
      setTimeout(function () {
        requestAnimationFrame(function step(t) {
          if (start === null) start = t;
          var p = Math.min(1, (t - start) / duration);
          var eased = 1 - Math.pow(1 - p, 3);
          el.textContent = format(el, to * eased);
          if (p < 1) requestAnimationFrame(step);
          else el.textContent = format(el, to);
        });
      }, delay);
    }, { threshold: 0.6 });
  }

  function format(el, value) {
    var decimals = parseInt(el.getAttribute("data-decimals") || "0", 10);
    var prefix = el.getAttribute("data-prefix") || "";
    return prefix + value.toFixed(decimals);
  }

  // App windows drift at slightly different speeds as you scroll.
  function parallax() {
    var els = Array.prototype.slice.call(document.querySelectorAll("[data-parallax]"));
    if (!els.length) return;
    var ticking = false;

    function update() {
      ticking = false;
      if (!motionOK()) {
        els.forEach(function (el) { el.style.transform = ""; });
        return;
      }
      var vh = window.innerHeight;
      var scale = window.innerWidth < 640 ? 0.5 : 1;
      els.forEach(function (el) {
        var ref = el.closest(".desk") || el;
        var r = ref.getBoundingClientRect();
        if (r.bottom < -200 || r.top > vh + 200) return;
        var offset = (r.top + r.height / 2) - vh / 2;
        var y = offset * parseFloat(el.getAttribute("data-parallax")) * scale;
        el.style.transform = "translate3d(0," + y.toFixed(1) + "px,0)";
      });
    }

    function request() {
      if (!ticking) { ticking = true; requestAnimationFrame(update); }
    }
    update();
    window.addEventListener("scroll", request, { passive: true });
    window.addEventListener("resize", request);
    if (reduceMotion.addEventListener) reduceMotion.addEventListener("change", request);
  }
})();
