(() => {
  const panel = document.querySelector('#avw');
  if (!panel) return;
  const collator = new Intl.Collator(document.documentElement.lang || undefined, {
    numeric: true, sensitivity: 'base'
  });
  panel.querySelectorAll('#avw_tracker, .avw-state-picker').forEach(select => {
    const choices = [...select.options].filter(option => option.value);
    const value = select.value;
    select.append(...choices.sort((a,b) => collator.compare(a.text,b.text)));
    select.value = value;
    if (select.id === 'avw_tracker' || select.hasAttribute('data-reload-roles')) {
      select.addEventListener('change', () => {
        if (select.value) select.form.requestSubmit();
      });
    }
    if (choices.length < 12) return;
    const search = document.createElement('input');
    search.type = 'search';
    search.className = 'avw-select-search';
    search.placeholder = panel.dataset.search;
    search.setAttribute('aria-label', search.placeholder + ' · ' + select.labels[0].textContent);
    search.setAttribute('aria-controls', select.id);
    select.before(search);
    search.onkeydown = event => {
      if (event.key === 'Enter') { event.preventDefault(); select.focus(); }
    };
    search.oninput = () => {
      const term = search.value.trim().toLocaleLowerCase();
      for (const option of choices) {
        option.hidden = !option.selected && !option.text.toLocaleLowerCase().includes(term);
      }
    };
  });

  const dialog = panel.querySelector('dialog[aria-labelledby=avw-heading]');
  if (!dialog) return;
  const search = dialog.querySelector('input');
  const filter = panel.querySelector('#avw_filter');
  const matches = (node, query) => node.textContent.toLowerCase().includes(query.trim().toLowerCase());

  filter?.addEventListener('input', () => {
    const rows = [...panel.querySelectorAll('tbody tr')];
    rows.forEach(row => { row.hidden = !matches(row.cells[0], filter.value); });
    panel.querySelector(':scope > .avw-empty').hidden = rows.some(row => !row.hidden);
  });

  function showItems(list, ids) {
    const items = [...list.children];
    items.forEach(item => {
      item.hidden = !ids.has(item.dataset.id) || !matches(item, search.value);
    });
    dialog.querySelector('.avw-empty').hidden = items.some(item => !item.hidden);
  }

  panel.querySelectorAll('.avw-count').forEach(button => {
    button.addEventListener('click', () => {
      const ids = new Set(button.dataset.ids.split(','));
      const list = dialog.querySelector('#avw-' + button.dataset.kind);
      dialog.querySelectorAll('ul').forEach(other => { other.hidden = other !== list; });
      dialog.querySelector('h3').textContent = button.getAttribute('aria-label');
      search.value = '';
      search.oninput = () => showItems(list, ids);
      showItems(list, ids);
      dialog.showModal();
      list.scrollTop = 0;
    });
  });
})();
