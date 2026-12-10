'use strict';
(() => {
  // Resolve "View on GitHub" links. Uses <meta name="github-repo" content="owner/repo"> when set;
  // otherwise derives owner/repo from a GitHub Pages address (owner.github.io/repo/).
  (function linkGitHub() {
    const links = document.querySelectorAll('[data-github-link]');
    if (!links.length) return;
    let repo = (document.querySelector('meta[name="github-repo"]')?.content || '').trim();
    const host = location.hostname.toLowerCase();
    if (!repo && host.endsWith('.github.io')) {
      const owner = host.slice(0, -'.github.io'.length);
      const first = location.pathname.split('/').filter(Boolean)[0];
      repo = first && !first.includes('.') ? `${owner}/${first}` : `${owner}/${host}`;
    }
    if (!/^[\w.-]+\/[\w.-]+$/.test(repo)) return; // leave the generic github.com fallback
    links.forEach(link => {
      const path = link.dataset.githubPath;
      link.href = `https://github.com/${repo}${path ? `/${path}` : ''}`;
    });
  })();
  // Fictional examples only. No library, storage, screen, or network access.
  const samples = {
    values: [
      { question: 'Full name', answer: 'Alex Morgan' },
      { question: 'Email', answer: 'alex@example.com' },
      { question: 'Location', answer: 'Chicago, Illinois' },
      { question: 'Availability', answer: 'Available upon request' }
    ],
    answers: [
      { question: 'What kind of role are you looking for?', answer: "I'm looking for work where I can turn complex problems into clear, useful decisions.\n\nI enjoy collaborating with thoughtful people and building practical solutions." },
      { question: 'Tell us about yourself.', answer: "I like making complicated things easier to understand.\nMy work combines careful research, clear communication, and follow-through." }
    ],
    quick: [
      { question: 'A quick thank-you', answer: 'Thanks for your time today.\nIt was lovely to connect!' },
      { question: 'Following up', answer: 'Just checking in on my previous message.\nHappy to share any other details you need.' },
      { question: 'Finding a time', answer: 'Happy to find a time that works.\nCould you share a few options?' },
      { question: 'Received, thank you', answer: "Received, thank you!\nI'll take a look and get back to you." }
    ]
  };
  const cases = {
    jobs: ['THE 12TH APPLICATION', '01 / 03', 'Your story. Not your twelfth rewrite.', 'Your LinkedIn link. Your education. That answer you finally got just right. Keep them nearby, then tailor the details that matter.', 'SAVED ANSWER', 'What kind of role are you looking for?', "I'm looking for work where I can turn complex problems into clear, useful decisions."],
    replies: ['THE EVERYDAY BACK-AND-FORTH', '02 / 03', 'A familiar reply. A personal touch.', 'The thank-you, the follow-up, the meeting details. Start with words you like, then make room for the person on the other end.', 'SAVED REPLY', 'A quick thank-you', 'Thanks for your time today.\nIt was lovely to connect!'],
    admin: ['THE FORM YOU FILLED OUT BEFORE', '03 / 03', 'Life admin. Minus the retyping.', 'Keep the details you reuse close by. Pick the right snippet, check the form, and paste it yourself. No automatic filling or sending.', 'SAVED VALUE', 'Availability', 'Available upon request']
  };
  const list = document.querySelector('#demo-list');
  if (!list) return;
  const search = document.querySelector('#demo-search');
  const status = document.querySelector('#demo-status');
  let active = 'quick';
  let copySequence = 0;
  function copyButton(label, text) {
    const button = document.createElement('button');
    button.type = 'button'; button.className = 'demo-copy';
    button.textContent = label; button.title = `Copy ${label.toLowerCase()}`;
    button.setAttribute('aria-label', `Copy ${label.toLowerCase()}`);
    button.addEventListener('click', async () => {
      const sequence = ++copySequence;
      try {
        await navigator.clipboard.writeText(text);
        if (sequence === copySequence) status.textContent = 'Copied. Paste it yourself.';
      } catch (_) {
        if (sequence === copySequence) status.textContent = 'Clipboard unavailable. Select the sample text to copy manually.';
      }
    });
    return button;
  }
  function render() {
    list.replaceChildren();
    list.scrollTop = 0;
    list.setAttribute('aria-labelledby', `tab-${active}`);
    const query = search.value.trim().toLocaleLowerCase();
    const rows = samples[active].filter(item => `${item.question}\n${item.answer}`.toLocaleLowerCase().includes(query));
    rows.forEach(item => {
      const row = document.createElement('article');
      row.className = 'demo-answer';
      const heading = document.createElement('h4'); heading.textContent = item.question;
      const answer = document.createElement('p'); answer.textContent = item.answer;
      const actions = document.createElement('div'); actions.className = 'demo-copy-actions';
      actions.append(copyButton('Question', item.question), copyButton('Answer', item.answer), copyButton('Both', `${item.question}\n\n${item.answer}`));
      row.append(heading, answer, actions); list.append(row);
    });
    if (!rows.length) {
      const empty = document.createElement('p'); empty.className = 'demo-empty';
      empty.textContent = 'No sample snippets match. Try another search or tab.'; list.append(empty);
    }
  }
  function tabs(selector, onSelect) {
    const buttons = [...document.querySelectorAll(selector)];
    function select(button, focus) {
      buttons.forEach(tab => { const selected = tab === button; tab.setAttribute('aria-selected', String(selected)); tab.tabIndex = selected ? 0 : -1; });
      onSelect(button);
      if (focus) button.focus();
    }
    buttons.forEach((button, index) => {
      button.tabIndex = button.getAttribute('aria-selected') === 'true' ? 0 : -1;
      button.addEventListener('click', () => select(button, false));
      button.addEventListener('keydown', event => {
        let next;
        if (event.key === 'ArrowRight' || event.key === 'ArrowDown') next = (index + 1) % buttons.length;
        if (event.key === 'ArrowLeft' || event.key === 'ArrowUp') next = (index - 1 + buttons.length) % buttons.length;
        if (event.key === 'Home') next = 0;
        if (event.key === 'End') next = buttons.length - 1;
        if (next !== undefined) { event.preventDefault(); select(buttons[next], true); }
      });
    });
  }
  tabs('[data-tab]', button => { active = button.dataset.tab; status.textContent = 'Copy here. Paste yourself.'; render(); });
  search.addEventListener('input', render);
  tabs('[data-case]', button => {
    const data = cases[button.dataset.case];
    ['use-kicker', 'use-count', 'use-title', 'use-description', 'use-label', 'use-question', 'use-answer'].forEach((id, index) => { document.getElementById(id).textContent = data[index]; });
    document.querySelector('#use-content').setAttribute('aria-labelledby', button.id);
  });
  const panel = document.querySelector('#demo-panel');
  const toggle = document.querySelector('#demo-toggle');
  function collapse(collapsed) {
    panel.classList.toggle('is-collapsed', collapsed);
    panel.inert = collapsed;
    panel.setAttribute('aria-hidden', String(collapsed));
    toggle.setAttribute('aria-expanded', String(!collapsed));
    toggle.setAttribute('aria-label', collapsed ? 'Open demo panel' : 'Collapse demo panel');
    if (collapsed) toggle.focus();
  }
  document.querySelector('#demo-collapse').addEventListener('click', () => collapse(true));
  toggle.addEventListener('click', () => collapse(!panel.classList.contains('is-collapsed')));
  render();
})();
