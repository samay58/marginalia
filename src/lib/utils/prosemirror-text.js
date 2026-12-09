/** @typedef {{ text: string, offsets: number[], docSize: number }} TextMap */

/** @type {WeakMap<import('@milkdown/prose/model').Node, TextMap>} */
const textMapCache = new WeakMap();

/**
 * @param {import('@milkdown/prose/model').Node} doc
 * @returns {TextMap}
 */
export function buildTextMap(doc) {
  const cached = textMapCache.get(doc);
  if (cached) return cached;

  /** @type {string[]} */
  const parts = [];
  const offsets = [];

  doc.descendants(
    /** @param {import('@milkdown/prose/model').Node} node @param {number} pos */
    (node, pos) => {
      if (node.isText && node.text) {
        for (let i = 0; i < node.text.length; i++) {
          parts.push(node.text[i]);
          offsets.push(pos + i);
        }
      } else if (node.isTextblock) {
        if (parts.length > 0 && parts[parts.length - 1] !== '\n') {
          parts.push('\n');
          offsets.push(pos + 1);
        }
      }
      return true;
    }
  );

  offsets.push(doc.content.size);

  const result = { text: parts.join(''), offsets, docSize: doc.content.size };
  textMapCache.set(doc, result);
  return result;
}
