'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const read = name => fs.readFileSync(path.join(__dirname, '../files', name), 'utf8');
const loadView = new Function('_', 'rpc', 'view', 'uci', 'ui', 'E', 'form', 'poll', read('auto-pci-cell.js'));

// Run the real LuCI view with a small form, DOM and staged UCI store.
async function render(status = {}, rows = []) {
	const options = {}, inputs = {};
	let applied = false;
	const uci = {
		sections: (pkg, type) => type === 'cell' ? rows : [],
		add(pkg, type) { rows.push({ type }); return rows.length - 1; },
		set(pkg, id, key, value) { rows[id][key] = value; },
		save: async () => {}
	};
	const ui = {
		changes: { apply() { applied = true; } },
		addNotification() {},
		createHandlerFn: (ctx, fn, ...args) => () => fn.apply(ctx, args)
	};
	class DynamicList { async parse() {} }
	const section = {
		tab() {},
		taboption(tab, ...args) { return this.option(...args); },
		option(type, name) {
			return options[name] = {
				section: this, option: name, value() {}, depends() {},
				formvalue: () => inputs[name],
				parse: DynamicList.prototype.parse
			};
		},
		formvalue: (id, name) => rows[id]?.[name] ?? inputs[name],
		cfgsections: () => rows.map((_, n) => n)
	};
	class FormMap {
		section() { return section; }
		async save(callback) {
			if (inputs.edit) inputs.edit();
			await callback();
			await uci.save();
		}
		async render() {}
	}
	const E = (tag, attrs, body) => ({ tag, attrs, body, dataset: {} });
	const view = loadView(x => x, { declare() {} }, { extend: x => x }, uci, ui, E,
		{ Map: FormMap, DynamicList }, { add() {} });
	const page = await view.render([{ running: true, ...status }, []]);
	const contents = el => Array.isArray(el) ? el.flatMap(contents)
		: el?.tag ? [el, ...contents(el.body)] : [el];
	const nodes = contents(page.body[1]);
	return {
		button: nodes.find(el => el?.tag === 'button'),
		text: nodes.filter(el => typeof el === 'string').join(' '),
		applied: () => applied, inputs, options
	};
}

const mainCells = n => Array.from({ length: n }, (_, i) =>
	({ enabled: i ? '1' : '0', pci: String(i + 1), earfcn: '500' }));
const timed = { list: '0', nearby: '525:175:-80' };

test('a short timed list cannot bypass the main limit including disabled rows', async () => {
	const page = await render({ ...timed, cells: mainCells(1) }, mainCells(5));
	assert.notEqual(page.button.attrs.disabled, null);
});

test('a full timed list leaves room in an empty main list', async () => {
	const page = await render({ ...timed, cells: mainCells(5) });
	assert.equal(page.button.attrs.disabled, null);
	assert.match(page.button.body, /main/i);
});

test('nearby Add stages a main cell without applying unrelated changes', async () => {
	const rows = [];
	const page = await render(timed, rows);
	await page.button.attrs.click();
	assert.deepEqual(rows, [{ type: 'cell', enabled: '1', pci: '175', earfcn: '525' }]);
	assert.equal(page.applied(), false);
});

test('a disabled main entry still counts as a duplicate', async () => {
	const page = await render(timed, [{ enabled: '0', pci: '175', earfcn: '0525' }]);
	assert.equal(page.button, undefined);
});

test('out-of-range reports cannot be added to the list', async () => {
	const page = await render({ nearby: '500:504:-88 262144:22:-85' });
	assert.equal(page.button, undefined);
});

test('Add checks pending edits after parsing the form', async () => {
	const rows = mainCells(4);
	const page = await render(timed, rows);
	page.inputs.edit = () => rows.push({ pci: '51', earfcn: '100' });
	await page.button.attrs.click();
	assert.equal(rows.length, 5);
	assert.equal(rows[4].pci, '51');
});

test('timed lists cannot silently exceed five entries or repeat the same cell', async () => {
	const { options, inputs } = await render();
	inputs.cell = ['1,400', '2,400', '3,400', '4,400', '5,400'];
	await options.cell.parse('id');
	inputs.cell.push('6,400');
	await assert.rejects(options.cell.parse('id'), /5/);
	inputs.cell = ['001,400', '1,0400'];
	await assert.rejects(options.cell.parse('id'), /duplicate|already|repeat/i);
});

test('integer fields cannot silently accept decimal values', async () => {
	const { options } = await render();
	for (const name of ['interval', 'pci', 'earfcn', 'min_rsrp'])
		assert.match(options[name].datatype, /integer/);
});

test('the first nearby cell added on a new installation gets first priority', async () => {
	const rows = read('auto-pci-cell.config').split(/^config\s+cell\b/m).slice(1).map(cell => ({
		pci: cell.match(/option\s+pci\s+'(\d+)'/)?.[1],
		earfcn: cell.match(/option\s+earfcn\s+'(\d+)'/)?.[1]
	}));
	const page = await render({ nearby: '500:21:-90' }, rows);
	await page.button.attrs.click();
	assert.equal(rows[0].pci, '21');
	assert.equal(rows[0].earfcn, '500');
});

for (const prefix of ['', 'probe_']) {
	test((prefix ? 'probe' : 'list') + ' times reject invalid or zero-length windows and allow overnight', async () => {
		const { options, inputs } = await render();
		const from = options[prefix + 'from'], to = options[prefix + 'to'];
		inputs[prefix + 'from'] = '18:00';
		assert.notEqual(to.validate('id', '18:00'), true);
		assert.notEqual(to.validate('id', '24:00'), true);
		assert.notEqual(from.validate('id', '18:60'), true);
		assert.equal(to.validate('id', '05:00'), true);
		assert.equal(from.rmempty, false);
		assert.equal(to.rmempty, false);
	});
}

test('timing hints match the defaults when the fields are cleared', async () => {
	const { options } = await render();
	assert.equal(options.interval.placeholder, '5');
	assert.equal(options.neighbour_interval.placeholder, '30');
});

test('lock states are explained without claiming an open lock', async () => {
	for (const [state, expected] of [
		['unlisted_lock', /lock.*outside/i], ['lock_unknown', /verify.*lock/i], ['other_radio', /5G standalone/i]
	]) {
		const { text } = await render({ state });
		assert.doesNotMatch(text, new RegExp(state));
		assert.match(text, expected);
	}
});

test('last data check distinguishes verified, failed and unverified connectivity', async () => {
	for (const [data, expected] of [['up', /data.*working/i], ['failed', /data.*failed/i], ['unknown', /data.*unverified/i]])
		assert.match((await render({ data })).text, expected);
	assert.doesNotMatch((await render({ data: '' })).text, /data (working|failed|unverified)/i);
});

test('history distinguishes a failed lock from data checks after a switch', async () => {
	for (const [result, expected] of [['data_unknown', /data unverified/i], ['data_failed', /data failed/i]]) {
		const history = [{ result, reason: 'probe', from: 'open', to: '1/500', secs: '3', time: '10' }];
		assert.match((await render({ history })).text, expected);
	}
});
