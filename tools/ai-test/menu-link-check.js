// Can the app's server read a pasted delivery-app link (2 Jan)? The same web_fetch tool the ai function's "menu" job uses,
// so the page is opened from the same place it would be for the app. node menu-link-check.js [url...]
const fs = require('fs'), path = require('path'), Anthropic = require('@anthropic-ai/sdk').default;
const urls = process.argv.slice(2).length ? process.argv.slice(2) : ['https://www.doordash.com/store/1076445', 'https://www.doordash.com/store/30827925', 'https://www.doordash.com/store/38040661',
  'https://www.doordash.com/store/30827925?utm_source=mx_share'];
(async () => {
  const client = new Anthropic({ baseURL: 'https://api.anthropic.com' }), f = path.join(__dirname, 'results/ledger.json'); let spent = 0;
  await Promise.all(urls.map(async url => { const t = Date.now(); try {
    const r = await client.messages.create({ model: 'claude-haiku-5-5', max_tokens: 6000, tools: [{ type: 'web_fetch_20250910', name: 'web_fetch', max_uses: 1, max_content_tokens: 60000 }],
      messages: [{ role: 'user', content: 'Open this page and list every dish on its menu with its price, one a line. If it did not open or shows no dishes, say exactly what came back. Never fill in from memory.\n' + url }] });
    spent += (r.usage.input_tokens * 0.10 + r.usage.output_tokens * 0.50) / 1e6;
    const got = r.content.filter(b => b.type === 'web_fetch_tool_result').map(b => b.content.type === 'web_fetch_result' ? 'OPENED, ' + ((b.content.content.source || {}).data || '').length + ' characters, ' + (((b.content.content.source || {}).data || '').match(/A?\$\d/g) || []).length + ' prices: ' + b.content.url : 'ERROR ' + b.content.error_code);
    const said = r.content.filter(b => b.type === 'text').map(b => b.text).join('');
    console.log('\n## ' + url + '\n' + (Date.now() - t) + ' ms | ' + got.join(' ; ') + '\n' + said.slice(0, 700) + '\n(' + said.split('\n').length + ' lines)');
  } catch (e) { console.log('\n## ' + url + '\nFAILED ' + e.message.slice(0, 300)); } }));
  const l = JSON.parse(fs.readFileSync(f)); l.spent = +(l.spent + spent).toFixed(6); l.calls += urls.length; fs.writeFileSync(f, JSON.stringify(l, null, 1)); console.log('\n$' + spent.toFixed(4) + ', total $' + l.spent.toFixed(2));
})();
