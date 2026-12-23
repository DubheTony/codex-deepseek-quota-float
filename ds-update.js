const fs = require('node:fs');
const path = require('node:path');
const sources = require('./ds-sources');
const file = path.join(__dirname, 'ds-calendar.json');

async function update() {
  const rules = JSON.parse(fs.readFileSync(file, 'utf8'));
  const year = new Date(Date.now() + 8 * 3600000).getUTCFullYear();
  const [pricing, ...calendars] = await Promise.allSettled([
    sources.fetchPricing(sources.PRICING_URL, 8000),
    ...[year, year + 1].map(y => sources.fetchHolidayYear(y, null, 8000))
  ]);
  if (pricing.status === 'fulfilled' && pricing.value.windows.length) {
    rules.windows = pricing.value.windows;
    rules.weekendOffPeak = pricing.value.weekendOffPeak !== false;
  }
  for (const result of calendars) {
    if (result.status === 'fulfilled') rules.years[result.value.year] = result.value.dates;
  }
  const data = JSON.stringify(rules, null, 2);
  if (data !== fs.readFileSync(file, 'utf8')) {
    const temporary = file + '.' + process.pid + '.tmp';
    try { fs.writeFileSync(temporary, data); fs.renameSync(temporary, file); }
    finally { fs.rmSync(temporary, {force:true}); }
  }
}
update().catch(() => { process.exitCode = 1; });
