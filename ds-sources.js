'use strict';

// 从 DeepSeek 官方文档页和公开节假日数据源拉取峰谷时段、价格与法定节假日。
// 网络不可用时上层会退回 package.json 里的本地默认值。

const https = require('https');

const PRICING_URL = 'https://api-docs.deepseek.com/zh-cn/quick_start/pricing';
// jsDelivr 在国内明显比 raw.githubusercontent 稳定(实测 raw 会 10s+ 后 ECONNRESET)
const HOLIDAY_URL_TEMPLATE = 'https://cdn.jsdelivr.net/gh/NateScarlet/holiday-cn@master/{year}.json';
const HOLIDAY_URL_FALLBACKS = [
  'https://fastly.jsdelivr.net/gh/NateScarlet/holiday-cn@master/{year}.json',
  'https://raw.githubusercontent.com/NateScarlet/holiday-cn/master/{year}.json'
];

const PRICE_METRICS = [
  { key: 'cacheHit', label: '缓存命中' },
  { key: 'cacheMiss', label: '缓存未命中' },
  { key: 'output', label: '输出' }
];

function notFoundError(message) {
  const err = new Error(message);
  err.notFound = true;
  return err;
}

function fetchText(url, timeoutMs) {
  return new Promise((resolve, reject) => {
    const request = https.get(url, { headers: { 'user-agent': 'vscode-deepseek-peak-status' } }, res => {
      if (res.statusCode >= 300 && res.statusCode < 400 && res.headers.location) {
        res.resume();
        resolve(fetchText(new URL(res.headers.location, url).toString(), timeoutMs));
        return;
      }
      if (res.statusCode === 404) {
        res.resume();
        reject(notFoundError('HTTP 404 未发布'));
        return;
      }
      if (res.statusCode !== 200) {
        res.resume();
        reject(new Error(`HTTP ${res.statusCode}`));
        return;
      }
      let body = '';
      res.setEncoding('utf8');
      res.on('data', chunk => {
        body += chunk;
      });
      res.on('end', () => resolve(body));
    });
    request.on('error', reject);
    request.setTimeout(timeoutMs || 15000, () => request.destroy(new Error('请求超时')));
  });
}

function decodeEntities(text) {
  return text
    .replace(/&nbsp;/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#(\d+);/g, (m, code) => String.fromCharCode(Number(code)));
}

function stripTags(html) {
  return decodeEntities(html.replace(/<[^>]*>/g, ' ')).replace(/\s+/g, ' ').trim();
}

function cellsOf(rowHtml) {
  const cells = [];
  const re = /<t([dh])\b[^>]*>([\s\S]*?)<\/t\1>/g;
  let m;
  while ((m = re.exec(rowHtml)) !== null) {
    cells.push(stripTags(m[2]));
  }
  return cells;
}

function rowsOf(tableHtml) {
  const rows = [];
  const re = /<tr\b[^>]*>([\s\S]*?)<\/tr>/g;
  let m;
  while ((m = re.exec(tableHtml)) !== null) {
    rows.push(cellsOf(m[1]));
  }
  return rows;
}

function normaliseWindow(hour, minute) {
  return `${String(hour).padStart(2, '0')}:${String(minute).padStart(2, '0')}`;
}

// 表头列: 第 1 行末尾两格是模型名
function parseModels(rows) {
  const header = rows.find(row => row.some(cell => /^deepseek-/i.test(cell)));
  if (!header) {
    return [];
  }
  return header
    .filter(cell => /^deepseek-/i.test(cell))
    .map(cell => cell.replace(/\(\d+\)/g, '').trim());
}

// 只认"百万tokens输入/输出"这种完整标签, 避免被同表的"输出长度"误判
function metricOf(text) {
  if (/百万\s*tokens\s*输入[\s\S]*缓存命中/.test(text)) {
    return 'cacheHit';
  }
  if (/百万\s*tokens\s*输入[\s\S]*缓存未命中/.test(text)) {
    return 'cacheMiss';
  }
  if (/百万\s*tokens\s*输出/.test(text)) {
    return 'output';
  }
  return null;
}

// 表格用 rowspan 合并同一指标的峰/空闲两行, 指标名只出现在第一行,
// 所以指标要按行序继承; 解析从"价格"那一行开始, 到"并发限制"结束
function parsePriceRows(rows, models) {
  const table = {};
  models.forEach(model => {
    table[model] = { peak: {}, offPeak: {} };
  });

  let inPriceSection = false;
  let metric = null;

  for (const row of rows) {
    if (row.length === 0) {
      continue;
    }
    const joined = row.join(' ');

    if (!inPriceSection) {
      if (!/价格/.test(row[0])) {
        continue;
      }
      inPriceSection = true;
    }
    if (/并发限制/.test(joined)) {
      break;
    }

    const rowMetric = metricOf(joined);
    if (rowMetric) {
      metric = rowMetric;
    }
    if (!metric) {
      continue;
    }

    const tier = joined.indexOf('空闲时段') >= 0 ? 'offPeak' : (joined.indexOf('高峰时段') >= 0 ? 'peak' : null);
    if (!tier) {
      continue;
    }

    const values = row
      .filter(cell => /^[\d.,]+\s*元$/.test(cell))
      .map(cell => cell.replace(/\s*元$/, '').trim());
    if (values.length < models.length) {
      continue;
    }

    models.forEach((model, i) => {
      table[model][tier][metric] = values[i];
    });
  }

  return table;
}

// 脚注(2): "北京时间周一至周五（不含中国法定节假日）9:00 - 12:00、14:00 - 18:00 为高峰时段"
function parseWindows(html) {
  const match = /<p>\(2\)([\s\S]*?)<\/p>/.exec(html);
  const source = match ? stripTags(match[1]) : stripTags(html);
  const windows = [];
  const re = /(\d{1,2}):(\d{2})\s*[-–—~至]\s*(\d{1,2}):(\d{2})/g;
  let m;
  while ((m = re.exec(source)) !== null) {
    const start = normaliseWindow(Number(m[1]), Number(m[2]));
    const end = normaliseWindow(Number(m[3]), Number(m[4]));
    const value = `${start}-${end}`;
    if (windows.indexOf(value) < 0) {
      windows.push(value);
    }
  }
  return {
    windows,
    weekdaysOnly: /周一至周五|工作日/.test(source),
    weekendOffPeak: /周末[\s\S]*空闲/.test(source),
    holidayExcluded: /法定节假日/.test(source),
    text: source
  };
}

function parsePricing(html) {
  const tableMatch = /<table\b[\s\S]*?<\/table>/.exec(html);
  if (!tableMatch) {
    throw new Error('页面结构没有找到价格表格');
  }
  const rows = rowsOf(tableMatch[0]);
  const models = parseModels(rows);
  if (models.length === 0) {
    throw new Error('页面结构没有找到模型列表');
  }
  const table = parsePriceRows(rows, models);
  // 与本地设置里 prices.models 保持同一种形状: 以模型 id 为键的对象
  const modelMap = {};
  let filledCount = 0;
  for (const id of models) {
    const entry = table[id];
    const complete = PRICE_METRICS.every(metric => entry.peak[metric.key] && entry.offPeak[metric.key]);
    if (complete) {
      filledCount++;
    }
    modelMap[id] = {
      label: id,
      peak: entry.peak,
      offPeak: entry.offPeak
    };
  }

  if (filledCount === 0) {
    throw new Error('页面结构解析出的价格为空');
  }

  const schedule = parseWindows(html);
  if (schedule.windows.length === 0) {
    throw new Error('页面结构没有找到峰时区间');
  }

  return {
    currency: 'CNY',
    unit: '元 / 百万 tokens',
    models: modelMap,
    windows: schedule.windows,
    weekendOffPeak: schedule.weekendOffPeak,
    holidayExcluded: schedule.holidayExcluded,
    scheduleText: schedule.text
  };
}

function parseHolidays(json, year) {
  if (!json || !Array.isArray(json.days)) {
    throw new Error(`${year} 年节假日数据格式不正确`);
  }
  const dates = json.days.filter(day => day.isOffDay).map(day => day.date);
  if (dates.length === 0) {
    // 源里会提前放一个空占位文件(HTTP 200)。这和 404 一样属于"尚未公布",
    // 标记成 notFound 才能提前结束镜像轮询, 并给出更准确的说法
    throw notFoundError(`${year} 年节假日尚未公布`);
  }
  return {
    year,
    dates,
    source: Array.isArray(json.papers) && json.papers.length > 0 ? json.papers[0] : ''
  };
}

async function fetchPricing(url, timeoutMs) {
  const html = await fetchText(url || PRICING_URL, timeoutMs);
  return parsePricing(html);
}

// 依次尝试主源与镜像; 404 说明该年份还没发布, 换镜像也没用, 直接结束
async function fetchHolidayYear(year, template, timeoutMs) {
  const candidates = holidayUrlCandidates(year, template);
  const errors = [];
  for (const url of candidates) {
    try {
      const body = await fetchText(url, timeoutMs);
      const result = parseHolidays(JSON.parse(body), year);
      result.url = url;
      return result;
    } catch (err) {
      errors.push(`${hostOf(url)}: ${err.message}`);
      if (err.notFound) {
        const notPublished = notFoundError(errors.join(' | '));
        notPublished.year = year;
        throw notPublished;
      }
    }
  }
  const err = new Error(errors.join(' | '));
  err.year = year;
  throw err;
}

function hostOf(url) {
  try {
    return new URL(url).host;
  } catch (e) {
    return url;
  }
}

function holidayUrlCandidates(year, primaryTemplate) {
  const templates = [];
  if (primaryTemplate) {
    templates.push(primaryTemplate);
  } else {
    templates.push(HOLIDAY_URL_TEMPLATE);
  }
  for (const extra of HOLIDAY_URL_FALLBACKS) {
    if (templates.indexOf(extra) < 0) {
      templates.push(extra);
    }
  }
  const urls = [];
  for (const template of templates) {
    const url = template.replace('{year}', String(year));
    if (urls.indexOf(url) < 0) {
      urls.push(url);
    }
  }
  return urls;
}

module.exports = {
  PRICING_URL,
  HOLIDAY_URL_TEMPLATE,
  HOLIDAY_URL_FALLBACKS,
  fetchText,
  parsePricing,
  parseHolidays,
  holidayUrlCandidates,
  fetchPricing,
  fetchHolidayYear
};
