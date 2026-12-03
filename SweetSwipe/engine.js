(function (root) {
  'use strict';

  const colors = ['red', 'orange', 'yellow', 'green', 'blue', 'purple'];
  const symbols = { red: '●', orange: '◆', yellow: '⬢', green: '■', blue: '▲', purple: '✦' };
  const specialNames = { h: 'Horizontal stripe', v: 'Vertical stripe', w: 'Wrapped candy', f: 'Fish', b: 'Color bomb' };
  const formationNames = { stripe: 'Striped candy', wrapped: 'Wrapped candy', bomb: 'Color bomb', fish: 'Fish' };
  const hueBands = [[349, 13], [13, 43], [43, 73], [73, 166], [169, 251], [252, 321]];

  function pixelColor(r, g, b) {
    const max = Math.max(r, g, b);
    const min = Math.min(r, g, b);
    const chroma = max - min;
    if (max < 104 || chroma < 55 || chroma / max < 0.53) return -1;
    let hue = max === r ? (g - b) / chroma : max === g ? (b - r) / chroma + 2 : (r - g) / chroma + 4;
    hue = (hue * 60 + 360) % 360;
    return hueBands.findIndex(([start, end]) => start > end ? hue >= start || hue < end : hue >= start && hue < end);
  }

  function classifyImage(image) {
    const { width, height, data } = image;
    const palette = new Int8Array(width * height);
    const features = new Uint8Array(palette.length);
    for (let i = 0; i < palette.length; i++) {
      const p = i * 4;
      const [r, g, b] = [data[p], data[p + 1], data[p + 2]];
      palette[i] = data[p + 3] < 64 ? -1 : pixelColor(r, g, b);
      if (palette[i] === 1 && r >= 183 && b < r * 0.28) features[i] |= 1;
      if (r >= 150 && b >= g + 20 && r >= b * 1.075 && b >= r * 0.30) features[i] |= 2;
      if (r >= 63 && r <= 158 && r >= g + 20 && g >= b + 7) features[i] |= 4;
    }
    return { width, height, palette, features };
  }

  function findPieces({ width, height, palette }) {
    const seen = new Uint8Array(palette.length);
    const queue = new Int32Array(palette.length);
    const pieces = [];
    const minArea = (width * 0.017) ** 2;
    const maxSide = width * 0.16;

    for (let start = 0; start < palette.length; start++) {
      const color = palette[start];
      if (color < 0 || seen[start]) continue;
      seen[start] = 1;
      queue[0] = start;
      let tail = 1;
      let left = width, right = 0, top = height, bottom = 0;
      for (let i = 0; i < tail; i++) {
        const p = queue[i], x = p % width, y = (p - x) / width;
        left = Math.min(left, x);
        right = Math.max(right, x);
        top = Math.min(top, y);
        bottom = Math.max(bottom, y);
        for (const next of [x > 0 ? p - 1 : -1, x + 1 < width ? p + 1 : -1, p - width, p + width]) {
          if (next >= 0 && next < palette.length && !seen[next] && palette[next] === color) {
            seen[next] = 1;
            queue[tail++] = next;
          }
        }
      }
      const w = right - left + 1, h = bottom - top + 1;
      if (tail < minArea || Math.max(w, h) > maxSide || Math.min(w, h) < width * 0.021) continue;
      if (Math.min(w, h) / Math.max(w, h) < 0.38 || tail / (w * h) < 0.4) continue;
      pieces.push({ x: (left + right) / 2, y: (top + bottom) / 2, size: Math.max(w, h), color });
    }
    return pieces;
  }

  function residual(value, origin, step) {
    const offset = (value - origin) / step;
    return offset - Math.round(offset);
  }

  function fitGrid(scan) {
    const { width, height } = scan;
    const pieces = findPieces(scan);
    let best = null;

    for (let step = width * 0.068; step <= width * 0.162; step += 0.48) {
      const plausible = pieces.filter(p => p.size > step * 0.41 && p.size < step * 1.08);
      for (let xPhase = 0; xPhase < 10; xPhase++) {
        const x0 = xPhase * step / 10;
        const aligned = plausible.filter(p => Math.abs(residual(p.x, x0, step)) < 0.21);
        if (aligned.length < 8) continue;
        for (let yPhase = 0; yPhase < 10; yPhase++) {
          const y0 = yPhase * step / 10;
          const byRow = new Map();
          for (const p of aligned) {
            const fy = (p.y - y0) / step, row = Math.round(fy);
            if (Math.abs(fy - row) >= 0.225) continue;
            const col = Math.round((p.x - x0) / step);
            const weight = 1 - 4.8 * (residual(p.x, x0, step) ** 2 + (fy - row) ** 2)
              - 0.48 * Math.abs(p.size / step - 0.78);
            if (!byRow.has(row)) byRow.set(row, new Map());
            const rowCells = byRow.get(row);
            if (!rowCells.has(col) || rowCells.get(col).weight < weight) rowCells.set(col, { p, weight, row, col });
          }

          const rowKeys = [...byRow.keys()].sort((a, b) => a - b);
          for (const first of rowKeys) {
            const window = [];
            for (let row = first; row < first + 9; row++) {
              if (byRow.has(row)) window.push(...byRow.get(row).values());
            }
            if (window.length < 8) continue;
            const minCol = Math.min(...window.map(cell => cell.col));
            const maxCol = Math.max(...window.map(cell => cell.col));
            const cols = maxCol - minCol + 1;
            const last = Math.max(...window.map(cell => cell.row));
            const rows = last - first + 1;
            if (cols < 3 || cols > 9 || rows < 3) continue;
            const uniqueCols = new Set(window.map(cell => cell.col)).size;
            const uniqueRows = new Set(window.map(cell => cell.row)).size;
            const uniqueColors = new Set(window.map(cell => cell.p.color)).size;
            if (uniqueCols < 3 || uniqueRows < 3 || uniqueColors < 2) continue;
            const cx = x0 + (minCol + maxCol) * step / 2;
            const cy = y0 + (first + last) * step / 2;
            const score = window.reduce((sum, cell) => sum + cell.weight, 0)
              + uniqueCols * 0.48 + uniqueRows * 0.37 + uniqueColors * 0.75
              - (cols - uniqueCols) * 0.8 - (rows - uniqueRows) * 0.8
              - Math.abs(cx / width - 0.5) * 12 - Math.abs(cy / height - 0.53) * 7;
            if (!best || score > best.score) best = { window, cols, rows, minCol, first, step, x0, y0, score };
          }
        }
      }
    }

    if (!best || best.window.length < 10) return null;
    const { window, step, x0, y0, cols, rows, minCol, first } = best;
    const dx = window.reduce((total, cell) => total + cell.p.x - (x0 + cell.col * step), 0) / window.length;
    const dy = window.reduce((total, cell) => total + cell.p.y - (y0 + cell.row * step), 0) / window.length;
    const x = x0 + (minCol - 0.5) * step + dx;
    const y = y0 + (first - 0.5) * step + dy;
    const x1 = Math.max(0, x), y1 = Math.max(0, y);
    return {
      x: x1, y: y1,
      w: Math.min(width, x + cols * step) - x1,
      h: Math.min(height, y + rows * step) - y1,
      cols, rows
    };
  }

  function readBoard(scan, grid) {
    const { width, height, palette, features } = scan;
    const { x, y, w, h, rows, cols } = grid;
    const cellW = w / cols, cellH = h / rows;
    const cells = [];
    for (let row = 0; row < rows; row++) {
      for (let col = 0; col < cols; col++) {
        const centerX = x + (col + 0.5) * cellW, centerY = y + (row + 0.5) * cellH;
        const counts = new Float32Array(colors.length), inner = new Float32Array(colors.length);
        let area = 0, innerArea = 0, vividOrange = 0, pink = 0, brown = 0;
        for (let py = Math.max(0, Math.floor(centerY - cellH * 0.37)); py < Math.min(height, centerY + cellH * 0.37); py++) {
          for (let px = Math.max(0, Math.floor(centerX - cellW * 0.37)); px < Math.min(width, centerX + cellW * 0.37); px++) {
            const distance = ((px - centerX) / cellW) ** 2 + ((py - centerY) / cellH) ** 2;
            if (distance > 0.138) continue;
            const pixel = py * width + px;
            const color = palette[pixel];
            const detail = features[pixel];
            if (detail & 1) vividOrange++;
            if (detail & 2) pink++;
            if (detail & 4) brown++;
            area++;
            if (color >= 0) counts[color]++;
            if (distance < 0.04) {
              innerArea++;
              if (color >= 0) inner[color]++;
            }
          }
        }
        const ranked = colors.map((color, i) => ({
          color, coverage: counts[i] / area, inner: inner[i] / innerArea,
          score: counts[i] / area * 0.58 + inner[i] / innerArea * 0.42
        })).sort((a, b) => b.score - a.score);
        const [winner, second] = ranked;
        const ratio = winner.score - second.score;
        const speckles = counts.filter(count => count / area >= 0.013).length;
        const colorBomb = brown / area >= 0.23 && speckles >= 4 && winner.coverage < 0.3;
        const orangeBlocker = winner.color === 'orange' && counts[1] > area * 0.15 && vividOrange < counts[1] * 0.34;
        const swirlBlocker = winner.color === 'red' && pink / area > 0.21;
        const blocked = !colorBomb && (orangeBlocker || swirlBlocker);
        const stable = !blocked && winner.coverage >= 0.2 && winner.inner >= 0.36 && ratio >= 0.13;
        const tentative = !blocked && winner.coverage >= 0.15 && winner.inner >= 0.21 && ratio >= 0.075;
        cells.push({
          color: !colorBomb && (stable || tentative) ? winner.color : null,
          special: colorBomb ? 'b' : '', target: false, blocked, uncertain: !stable || colorBomb
        });
      }
    }
    return cells;
  }

  function collectPatterns(cells, rows, cols, useFish) {
    const patterns = [];
    const colorAt = (i) => cells[i]?.color;
    function scanLines(lineCount, lineLength, at) {
      for (let line = 0; line < lineCount; line++) {
        let start = 0;
        while (start < lineLength) {
          const color = colorAt(at(line, start));
          if (!color) {
            start++;
            continue;
          }
          let end = start + 1;
          while (end < lineLength && colorAt(at(line, end)) === color) end++;
          if (end - start >= 3) {
            const indices = Array.from({ length: end - start }, (_, offset) => at(line, start + offset));
            patterns.push({ indices, color, type: 'line' });
          }
          start = end;
        }
      }
    }

    scanLines(rows, cols, (row, col) => row * cols + col);
    scanLines(cols, rows, (col, row) => row * cols + col);
    if (useFish) {
      for (let row = 0; row < rows - 1; row++) {
        for (let col = 0; col < cols - 1; col++) {
          const i = row * cols + col;
          const indices = [i, i + 1, i + cols, i + cols + 1];
          const color = colorAt(i);
          if (color && indices.every(index => colorAt(index) === color)) patterns.push({ indices, color, type: 'square' });
        }
      }
    }
    return patterns;
  }

  function keyFor(pattern) {
    return pattern.color + ':' + pattern.indices.join(',');
  }

  function neighbors(index, rows, cols) {
    const row = Math.floor(index / cols), col = index % cols;
    const result = [];
    if (col > 0) result.push(index - 1);
    if (col + 1 < cols) result.push(index + 1);
    if (row > 0) result.push(index - cols);
    if (row + 1 < rows) result.push(index + cols);
    return result;
  }

  function rankMoves(board, rows, cols, mode = 'balanced', useFish = true) {
    const baseline = new Set(collectPatterns(board, rows, cols, useFish).map(keyFor));
    const moves = [];

    function scoreSwap(a, b) {
      const first = board[a], second = board[b];
      if (!(first.color || first.special === 'b') || !(second.color || second.special === 'b')) return;
      const sa = first.special, sb = second.special;
      if (first.color === second.color && !sa && !sb) return;

      const swapped = board.slice();
      swapped[a] = second;
      swapped[b] = first;
      const newPatterns = collectPatterns(swapped, rows, cols, useFish)
        .filter(pattern => !baseline.has(keyFor(pattern)) && (pattern.indices.includes(a) || pattern.indices.includes(b)));
      const cleared = new Set(newPatterns.flatMap(pattern => pattern.indices));
      const lines = newPatterns.filter(pattern => pattern.type === 'line');
      let formation = '';
      let combo = '';
      const activated = new Set();
      const extraTargetHits = new Set();

      const rowOf = (i) => Math.floor(i / cols);
      const colOf = (i) => i % cols;
      const clearWhere = (predicate) => {
        swapped.forEach((cell, index) => {
          if (!predicate(index)) return;
          if (cell.color || cell.special) cleared.add(index);
          if (board[index].target) extraTargetHits.add(index);
        });
      };

      const clearArea = (index, distance) => clearWhere(i => Math.abs(rowOf(i) - rowOf(index)) <= distance &&
        Math.abs(colOf(i) - colOf(index)) <= distance);
      const clearRow = index => clearWhere(i => rowOf(index) === rowOf(i));
      const clearCol = index => clearWhere(i => colOf(index) === colOf(i));

      if (sa === 'b' || sb === 'b') {
        const partner = sa === 'b' ? second : first;
        clearWhere(i => partner.special === 'b' || swapped[i].color === partner.color);
        cleared.add(a);
        cleared.add(b);
        combo = partner.special === 'b' ? 'Double color bomb' : 'Color bomb';
        activated.add(a);
        activated.add(b);
      } else if (sa && sb && sa !== 'f' && sb !== 'f') {
        combo = 'Special candy combo';
        activated.add(a);
        activated.add(b);
        cleared.add(a);
        cleared.add(b);
        if (sa === 'w' && sb === 'w') clearArea(b, 2);
        else if (sa === 'w' || sb === 'w') {
          clearWhere(i => Math.abs(rowOf(i) - rowOf(b)) <= 1 || Math.abs(colOf(i) - colOf(b)) <= 1);
        } else {
          clearRow(b);
          clearCol(b);
        }
      } else if (sa === 'f' || sb === 'f') {
        cleared.add(sa === 'f' ? b : a);
        combo = 'Activate fish';
      } else if (!cleared.size) return;

      if (!combo) {
        if (lines.some(p => p.indices.length >= 5)) formation = 'bomb';
        else if (lines.some((p, i) => lines.slice(i + 1).some(q => q.indices.some(index => p.indices.includes(index))))) formation = 'wrapped';
        else if (lines.some(p => p.indices.length === 4)) formation = 'stripe';
        else if (newPatterns.some(p => p.type === 'square')) formation = 'fish';
      }

      for (const i of cleared) {
        const special = swapped[i].special;
        if (!special || activated.has(i)) continue;
        activated.add(i);
        if (special === 'h') clearRow(i);
        if (special === 'v') clearCol(i);
        if (special === 'w') clearArea(i, 1);
      }

      const targetHits = new Set(extraTargetHits);
      for (const i of cleared) {
        if (board[i].target) targetHits.add(i);
        for (const neighbor of neighbors(i, rows, cols)) {
          if (board[neighbor].target && board[neighbor].blocked) targetHits.add(neighbor);
        }
      }

      const affected = [...cleared];
      const uncertainCount = [a, b, ...new Set(newPatterns.flatMap(p => p.indices))]
        .filter((index, position, list) => list.indexOf(index) === position && swapped[index].uncertain).length;
      const specialValue = { stripe: 7, wrapped: 12, bomb: 17, fish: 5 }[formation] ?? 0;
      const comboValue = combo === 'Activate fish' ? 7 : combo ? 9 : 0;
      const lowerBoard = affected.reduce((total, index) => total + rowOf(index) / rows, 0) * 0.18;
      const score = affected.length + specialValue + comboValue + (activated.size && !combo ? 4 : 0) +
        targetHits.size * (mode === 'targets' ? 12 : 2.5) + lowerBoard - uncertainCount * 3;

      let from = a, to = b;
      if (sb === 'b' || (sb === 'f' && sa !== 'b') || (!combo && !newPatterns.some(p => p.indices.includes(b)))) {
        from = b;
        to = a;
      }
      moves.push({ from, to, score, affected, formation, combo, activatesSpecial: activated.size > 0, uncertainCount, targets: targetHits.size });
    }

    for (let i = 0; i < board.length; i++) {
      if (i % cols + 1 < cols) scoreSwap(i, i + 1);
      if (Math.floor(i / cols) + 1 < rows) scoreSwap(i, i + cols);
    }
    return moves.sort((a, b) => b.score - a.score);
  }

  const engine = { colors, symbols, specialNames, formationNames, classifyImage, fitGrid, readBoard, rankMoves };
  if (typeof module === 'object' && module.exports) module.exports = engine;
  else root.SwipeEngine = engine;
})(globalThis);
