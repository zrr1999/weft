const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');
const worker = fs.readFileSync(path.join(__dirname, 'Fixtures/TabsCreateExtension/worker.js'), 'utf8');

function event() {
    const listeners = new Set();
    return {
        addListener: fn => listeners.add(fn),
        removeListener: fn => listeners.delete(fn),
        emit(...args) { for (const fn of listeners) fn(...args); },
        listeners,
    };
}

// The fixture behind #292 and #621 must observe the returned id's completion in either order.
for (const order of ['early', 'late', 'missing']) {
    test('tabs.create with ' + order + ' completion', async () => {
        let click, answer, expire;
        const onCreated = event(), onUpdated = event();
        const tabs = {
            onCreated, onUpdated,
            async create({ url }) {
                if (url.includes('n=answer-')) { answer = url; return; }
                onCreated.emit({ id: 7 });
                onUpdated.emit(8, { status: 'complete' });
                onUpdated.emit(7, { status: 'loading' });
                if (order === 'early') onUpdated.emit(7, { status: 'complete' });
                return { id: 7 };
            },
            async get(id) { assert.equal(id, 7); },
        };
        vm.runInNewContext(worker, {
            chrome: { tabs, action: { onClicked: { addListener(fn) { click = fn; } } }, runtime: { onMessage: event() } },
            URL, setTimeout(fn, ms) { assert.equal(ms, 5000); expire = fn; }, clearTimeout() { expire = undefined; },
        });
        const run = click({ url: 'https://example.test/' });
        await new Promise(setImmediate);
        onUpdated.emit(8, { status: 'complete' });
        if (order !== 'early') {
            assert.equal(answer, undefined);
            assert.equal(typeof expire, 'function');
        }
        if (order === 'late') onUpdated.emit(7, { status: 'complete' });
        expire?.();
        await run;
        assert.equal(answer, 'https://example.test/page.html?n=answer-loaded-' + (order !== 'missing') + '-get-found-created-1');
        assert.equal(onCreated.listeners.size + onUpdated.listeners.size, 0);
    });
}
