const FLIP_DURATION_MS = 340;
const FLIP_EASING = 'cubic-bezier(0.22, 1, 0.36, 1)';

function codeOfRow(row) {
  const sp = row.querySelector('stock-sparkline');
  return sp ? sp.getAttribute('data-code') : null;
}

export function attachWatchlistFlip(root) {
  const positions = new Map();
  let observedList = null;
  let listObserver = null;

  const prefersReduced = () =>
    window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function capture(container) {
    positions.clear();
    const rows = container.children;
    for (let i = 0; i < rows.length; i++) {
      const code = codeOfRow(rows[i]);
      if (code) {
        positions.set(code, rows[i].getBoundingClientRect().top);
      }
    }
  }

  function animateReorder(container) {
    if (prefersReduced()) {
      capture(container);
      return;
    }
    const rows = container.children;
    const moves = [];
    for (let i = 0; i < rows.length; i++) {
      const row = rows[i];
      const code = codeOfRow(row);
      if (!code) continue;
      const nextTop = row.getBoundingClientRect().top;
      const prevTop = positions.get(code);
      if (prevTop !== undefined) {
        const dy = prevTop - nextTop;
        if (Math.abs(dy) >= 2 && Math.abs(dy) < 900) {
          moves.push({ row, dy });
        }
      }
      positions.set(code, nextTop);
    }

    if (!moves.length) return;

    for (let i = 0; i < moves.length; i++) {
      const { row, dy } = moves[i];
      row.style.transition = 'none';
      row.style.transform = `translate3d(0, ${dy}px, 0)`;
    }

    requestAnimationFrame(() => {
      for (let i = 0; i < moves.length; i++) {
        const { row } = moves[i];
        row.style.transition = `transform ${FLIP_DURATION_MS}ms ${FLIP_EASING}`;
        row.style.transform = 'translate3d(0, 0, 0)';
      }
      window.setTimeout(() => {
        for (let i = 0; i < moves.length; i++) {
          const { row } = moves[i];
          row.style.transition = '';
          row.style.transform = '';
        }
        if (observedList) capture(observedList);
      }, FLIP_DURATION_MS + 30);
    });
  }

  function bindList() {
    const container = root.querySelector('.watchlist-rows');
    if (container === observedList) return;
    if (listObserver) {
      listObserver.disconnect();
      listObserver = null;
    }
    observedList = container;
    if (!container) return;
    capture(container);
    listObserver = new MutationObserver(() => animateReorder(container));
    listObserver.observe(container, { childList: true });
  }

  const rootObserver = new MutationObserver(bindList);
  rootObserver.observe(root, { childList: true, subtree: true });
  bindList();
}
