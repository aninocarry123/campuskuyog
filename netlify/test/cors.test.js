// Browser access to the functions: only the hosted app and localhost.
const test = require('node:test');
const assert = require('node:assert');
const { corsHeaders } = require('../lib/cors');

test('hosted web app is allowed and echoed back', () => {
  const h = corsHeaders('https://campuskuyog-app.netlify.app');
  assert.equal(h['Access-Control-Allow-Origin'], 'https://campuskuyog-app.netlify.app');
  assert.equal(h.Vary, 'Origin');
});

test('localhost and 127.0.0.1 (any port) are allowed for development', () => {
  for (const o of ['http://localhost:8765', 'http://127.0.0.1:8766', 'http://localhost']) {
    assert.equal(corsHeaders(o)['Access-Control-Allow-Origin'], o);
  }
});

test('other websites get no Access-Control-Allow-Origin, never "*"', () => {
  for (const o of ['https://evil.example', 'https://campuskuyog-app.netlify.app.evil.example',
    'http://localhost.evil.example', 'https://localhost:8765', 'null', '', undefined]) {
    const h = corsHeaders(o);
    assert.equal(h['Access-Control-Allow-Origin'], undefined, String(o));
  }
});
