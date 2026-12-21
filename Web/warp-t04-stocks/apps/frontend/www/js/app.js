import { registerChartElement } from './canvas/chart-el.js';
import { labelsFor, normalizeLanguage } from './canvas/labels.js';
import { registerDepthElement } from './canvas/depth-el.js';
import { registerRangesElement } from './canvas/ranges-el.js';
import { registerSparklineElement } from './canvas/sparkline-el.js';
import { registerTapeElement } from './canvas/tape-el.js';
import { attachWatchlistFlip } from './flip-list.js';
import {
  bindElmPorts,
  connectMarketStream,
  focusCanvasStock,
  refreshThemeColors,
  setCanvasChartPeriod,
  setCanvasLanguage,
} from './market-stream.js';

registerSparklineElement();
registerChartElement();
registerDepthElement();
registerTapeElement();
registerRangesElement();

function applyThemePreference(pref) {
  const normalized = pref === 'light' || pref === 'dark' ? pref : 'system';
  document.documentElement.dataset.themePref = normalized;
  try {
    localStorage.setItem('theme', normalized);
  } catch (_) {}
  if (typeof window.__applyTheme === 'function') {
    window.__applyTheme();
  }
  refreshThemeColors();
}

function applyLanguagePreference(pref) {
  const language = normalizeLanguage(pref);
  document.documentElement.lang = language;
  document.title = labelsFor(language).documentTitle;
  try {
    localStorage.setItem('language', language);
  } catch (_) {}
  setCanvasLanguage(language);
}

function boot() {
  const node = document.getElementById('app');
  if (!node || !window.Elm || !window.Elm.Main) return;

  const themePref = document.documentElement.dataset.themePref || 'system';
  const app = window.Elm.Main.init({
    node,
    flags: {
      viewportWidth: window.innerWidth,
      themePref,
      languagePref: normalizeLanguage(document.documentElement.lang),
    },
  });

  const ports = app.ports;
  bindElmPorts(ports);

  if (ports.connectMarketStream) {
    ports.connectMarketStream.subscribe((initialFocus) => {
      connectMarketStream(initialFocus);
    });
  }

  if (ports.syncCanvasTheme) {
    ports.syncCanvasTheme.subscribe((pref) => {
      applyThemePreference(pref);
    });
  }

  if (ports.syncLanguage) {
    ports.syncLanguage.subscribe((pref) => {
      applyLanguagePreference(pref);
    });
  }

  if (ports.syncCanvasFocus) {
    ports.syncCanvasFocus.subscribe((code) => {
      focusCanvasStock(code);
    });
  }

  if (ports.syncCanvasPeriod) {
    ports.syncCanvasPeriod.subscribe((period) => {
      setCanvasChartPeriod(period);
    });
  }

  if (ports.scheduleBannerDismiss && ports.onBannerDismiss) {
    ports.scheduleBannerDismiss.subscribe((seq) => {
      window.setTimeout(() => {
        ports.onBannerDismiss.send(seq);
      }, 2600);
    });
  }

  let resizeTimer = 0;
  window.addEventListener('resize', () => {
    if (resizeTimer) window.clearTimeout(resizeTimer);
    resizeTimer = window.setTimeout(() => {
      if (ports.onViewportResized) {
        ports.onViewportResized.send(window.innerWidth);
      }
    }, 60);
  });

  window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
    refreshThemeColors();
  });

  window.addEventListener('keydown', (ev) => {
    if (ev.key === 'Escape' && ports.onEscapeKey) {
      ports.onEscapeKey.send(null);
    }
  });

  attachWatchlistFlip(node);
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', boot);
} else {
  boot();
}
