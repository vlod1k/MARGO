'use strict';

const byId = (id) => document.getElementById(id);
const checks = [
  ['api', 'API'],
  ['database', 'Подключение к базе'],
  ['scheduler', 'Планировщик'],
  ['assign_daily', 'Назначение рекомендаций'],
  ['replenish', 'Пополнение каталога'],
  ['backup', 'Проверка резервной копии'],
];
const states = {
  ok: 'В норме',
  degraded: 'Частично доступен',
  error: 'Ошибка',
  stale: 'Данные устарели',
  unknown: 'Нет данных',
  disabled: 'Отключено',
};
const tableNames = {
  users: 'Пользователи',
  articles: 'Статьи',
  topics: 'Темы',
  subtopics: 'Подтемы',
  daily_recommendations: 'Рекомендации',
  interactions: 'Взаимодействия',
};
const dateFormat = new Intl.DateTimeFormat('ru-RU', { dateStyle: 'medium', timeStyle: 'medium' });

function element(tag, value) {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

async function get(url) {
  const response = await fetch(url, { cache: 'no-store' });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  return response.json();
}

async function refresh() {
  if (byId('refresh').disabled) return;
  byId('refresh').disabled = true;
  try {
    const data = await get('/api/status');
    byId('checks').replaceChildren(...checks.map(([key, label]) => {
      const { state, timestamp } = data.checks[key];
      const card = document.createElement('article');
      const badge = element('span', states[state]);
      badge.className = `badge ${state}`;
      card.append(element('h2', label), badge);
      if (timestamp) card.append(element('p', dateFormat.format(timestamp * 1000)));
      return card;
    }));
    byId('updated').textContent = `Обновлено ${dateFormat.format(data.checked_at * 1000)}`;
  } catch {
    byId('checks').replaceChildren();
    byId('updated').textContent = 'Не удалось получить состояние сервера';
  } finally {
    byId('refresh').disabled = false;
  }
}

let page = 1;
let filter = '';
let currentRequest = 0;
let tablesLoaded = false;

function formatCell(value) {
  if (value === null) return '—';
  return typeof value === 'object' ? JSON.stringify(value) : String(value);
}

async function loadRows() {
  const table = byId('table').value;
  if (!table) return;
  const request = ++currentRequest;
  byId('row-status').textContent = 'Загрузка строк…';
  byId('table-region').hidden = true;
  byId('previous').disabled = true;
  byId('next').disabled = true;
  byId('page').textContent = `Страница ${page}`;
  try {
    const params = new URLSearchParams({ page, q: filter });
    const data = await get(`/api/tables/${encodeURIComponent(table)}?${params}`);
    if (request !== currentRequest) return;
    const heading = document.createElement('tr');
    heading.append(...data.columns.map((column) => {
      const cell = element('th', column);
      cell.scope = 'col';
      return cell;
    }));
    byId('columns').replaceChildren(heading);
    byId('rows').replaceChildren(...data.rows.map((row) => {
      const line = document.createElement('tr');
      line.append(...data.columns.map((column) => element('td', formatCell(row[column]))));
      return line;
    }));
    byId('table-region').hidden = data.rows.length === 0;
    byId('row-status').textContent = data.rows.length ? `Строк на странице · ${data.rows.length}` : 'Записи не найдены';
    byId('next').disabled = !data.has_more;
  } catch {
    if (request !== currentRequest) return;
    byId('row-status').textContent = 'Не удалось прочитать таблицу';
  }
  byId('previous').disabled = page === 1;
}

async function openDatabase() {
  if (tablesLoaded) return;
  tablesLoaded = true;
  try {
    const tables = await get('/api/tables');
    const select = byId('table');
    select.replaceChildren(...tables.map((name) => new Option(tableNames[name] || name, name)));
    select.disabled = false;
  } catch {
    tablesLoaded = false;
    byId('row-status').textContent = 'Не удалось загрузить список таблиц';
    return;
  }
  await loadRows();
}

function showSection() {
  const database = location.hash === '#database';
  byId('database').hidden = !database;
  byId('server').hidden = database;
  for (const link of document.querySelectorAll('nav a')) {
    if (link.hash === (database ? '#database' : '#server')) link.setAttribute('aria-current', 'page');
    else link.removeAttribute('aria-current');
  }
  if (database) openDatabase();
  else refresh();
}

if (location.protocol === 'http:' || location.protocol === 'https:') {
  byId('launch').hidden = true;
  byId('sections').hidden = false;
  byId('refresh').addEventListener('click', refresh);
  byId('table').addEventListener('change', () => {
    byId('query').value = '';
    filter = '';
    page = 1;
    loadRows();
  });
  byId('search').addEventListener('submit', (event) => {
    event.preventDefault();
    filter = byId('query').value.trim();
    page = 1;
    if (tablesLoaded) loadRows();
    else openDatabase();
  });
  byId('previous').addEventListener('click', () => {
    page -= 1;
    loadRows();
  });
  byId('next').addEventListener('click', () => {
    page += 1;
    loadRows();
  });
  window.addEventListener('hashchange', showSection);
  setInterval(() => {
    if (!document.hidden && !byId('server').hidden) refresh();
  }, 30_000);
  showSection();
}
