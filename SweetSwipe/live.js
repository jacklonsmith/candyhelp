'use strict';

const decodeTable = Object.fromEntries(
  [...'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'].map((key, index) => [key, index])
);

function decodeFrame(encoded, length) {
  const data = new Uint8Array(length);
  for (let i = 0, j = 0; i < encoded.length && j < length; i += 4) {
    const a = decodeTable[encoded[i]], b = decodeTable[encoded[i + 1]];
    const c = decodeTable[encoded[i + 2]] ?? 0, d = decodeTable[encoded[i + 3]] ?? 0;
    data[j++] = (a << 2) | (b >> 4);
    if (j < length) data[j++] = (b << 4) | (c >> 2);
    if (j < length) data[j++] = (c << 6) | d;
  }
  return data;
}

let lastGrid = null;
let frameNumber = 0;
let lastWidth = 0, lastHeight = 0;

function liveScan(encoded, width, height) {
  if (width !== lastWidth || height !== lastHeight) lastGrid = null;
  lastWidth = width;
  lastHeight = height;
  const data = decodeFrame(encoded, width * height * 4);
  const scan = SwipeEngine.classifyImage({ width, height, data });
  const required = grid => Math.max(9, Math.ceil(grid.rows * grid.cols * .22));
  const strongCount = board => board.filter(cell => cell.color && !cell.uncertain).length;
  let board = lastGrid && SwipeEngine.readBoard(scan, lastGrid);

  if (!board || strongCount(board) < required(lastGrid) || ++frameNumber % 16 === 0) {
    const fresh = SwipeEngine.fitGrid(scan);
    if (fresh && fresh.w >= width * .44 && fresh.y > height * .1 && fresh.y + fresh.h < height * .92) {
      const freshBoard = SwipeEngine.readBoard(scan, fresh);
      if (!board || strongCount(freshBoard) >= strongCount(board) - 1) {
        lastGrid = fresh;
        board = freshBoard;
      }
    }
  }

  if (!lastGrid || !board || strongCount(board) < required(lastGrid)) return null;
  const { rows, cols } = lastGrid;
  const cells = board.map(cell => cell.special === 'b' ? 6 : cell.uncertain ? -1 : SwipeEngine.colors.indexOf(cell.color));
  if (new Set(cells.filter(cell => cell >= 0 && cell < 6)).size < 3) return null;

  const ranked = SwipeEngine.rankMoves(board, rows, cols);
  const move = ranked.find(move => !move.uncertainCount) ??
    ranked.find(move => move.combo && [move.from, move.to].every(index => cells[index] >= 0));
  const advice = move ? { from: move.from, to: move.to } : null;
  return JSON.stringify({ rows, cols, cells, advice });
}
