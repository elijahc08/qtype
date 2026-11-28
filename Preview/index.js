const MarkdownIt = require('markdown-it');
const anchor = require('markdown-it-anchor');
const attrs = require('markdown-it-attrs');
const deflist = require('markdown-it-deflist');
const emoji = require('markdown-it-emoji');
const footnote = require('markdown-it-footnote');
const mark = require('markdown-it-mark');
const sub = require('markdown-it-sub');
const sup = require('markdown-it-sup');
const taskLists = require('markdown-it-task-lists');

const markdown = new MarkdownIt({ html: false, linkify: true, breaks: false })
  .use(anchor)
  .use(attrs, { allowedAttributes: ['id'] })
  .use(deflist)
  .use(emoji.full)
  .use(footnote)
  .use(mark)
  .use(sub)
  .use(sup)
  .use(taskLists, { enabled: false });

window.renderMarkdown = source => markdown.render(source);
