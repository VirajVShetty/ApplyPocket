// Node check for the GitHub link resolver in app.js (run: node Tests/website_github_links.test.js)
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const source = fs.readFileSync(path.join(__dirname, '..', 'docs', 'app.js'), 'utf8');

function run({ hostname, pathname, meta = '' }) {
  const links = [{ dataset: {}, href: 'https://github.com/' }, { dataset: { githubPath: 'blob/main/LICENSE' }, href: 'https://github.com/' }];
  const document = {
    querySelectorAll: sel => (sel === '[data-github-link]' ? links : []),
    querySelector: sel => (sel === 'meta[name="github-repo"]' ? { content: meta } : null),
  };
  const location = { hostname, pathname };
  new Function('document', 'location', source)(document, location);
  return links.map(l => l.href);
}

assert.deepStrictEqual(run({ hostname: 'octocat.github.io', pathname: '/apply-pocket/' }),
  ['https://github.com/octocat/apply-pocket', 'https://github.com/octocat/apply-pocket/blob/main/LICENSE']);
assert.deepStrictEqual(run({ hostname: 'octocat.github.io', pathname: '/apply-pocket/privacy.html' }),
  ['https://github.com/octocat/apply-pocket', 'https://github.com/octocat/apply-pocket/blob/main/LICENSE']);
assert.deepStrictEqual(run({ hostname: 'octocat.github.io', pathname: '/' }),
  ['https://github.com/octocat/octocat.github.io', 'https://github.com/octocat/octocat.github.io/blob/main/LICENSE']);
assert.deepStrictEqual(run({ hostname: 'octocat.github.io', pathname: '/index.html' }),
  ['https://github.com/octocat/octocat.github.io', 'https://github.com/octocat/octocat.github.io/blob/main/LICENSE']);
assert.deepStrictEqual(run({ hostname: 'applypocket.example', pathname: '/', meta: 'someone/apply-pocket' }),
  ['https://github.com/someone/apply-pocket', 'https://github.com/someone/apply-pocket/blob/main/LICENSE']);
assert.deepStrictEqual(run({ hostname: '127.0.0.1', pathname: '/' }), ['https://github.com/', 'https://github.com/']);
assert.deepStrictEqual(run({ hostname: 'x.example', pathname: '/', meta: 'bad value"><script>' }), ['https://github.com/', 'https://github.com/']);
console.log('PASS: 7 GitHub link resolution checks');
