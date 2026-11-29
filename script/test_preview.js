const assert = require('node:assert/strict');
global.window = {};
require('../Resources/MarkdownPreview.js');

const samples = [
  ['# Heading', '<h1'],
  ['**bold**', '<strong>'],
  ['*italic*', '<em>'],
  ['> quote', '<blockquote>'],
  ['- item', '<ul>'],
  ['1. item', '<ol>'],
  ['`code`', '<code>'],
  ['```\ncode\n```', '<pre>'],
  ['---', '<hr>'],
  ['[link](https://example.com)', 'href="https://example.com"'],
  ['![alt](image.png)', 'src="image.png"'],
  ['| A | B |\n| --- | --- |\n| 1 | 2 |', '<table>'],
  ['Text[^1]\n\n[^1]: Footnote', 'footnote'],
  ['## Heading {#custom}', 'id="custom"'],
  ['Term\n: definition', '<dl>'],
  ['~~gone~~', '<s>'],
  ['- [ ] task', 'type="checkbox"'],
  [':joy:', '😂'],
  ['==marked==', '<mark>'],
  ['H~2~O', '<sub>'],
  ['x^2^', '<sup>'],
];

for (const [source, expected] of samples) {
  assert.ok(window.renderMarkdown(source).includes(expected), `render ${source}`);
}
assert.ok(window.renderMarkdown('<script>alert(1)</script>').includes('&lt;script&gt;'), 'escape raw HTML');
assert.ok(!window.renderMarkdown('[bad](javascript:alert(1))').includes('href="javascript:'), 'reject script link');
console.log(`PASS ${samples.length} Markdown forms, HTML escape, and unsafe link`);
