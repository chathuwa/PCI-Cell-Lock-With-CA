'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const path = require('node:path');
const read = name => fs.readFileSync(path.join(__dirname, '../files', name), 'utf8');
const loadView = new Function('_', 'rpc', 'view', 'uci', 'ui', 'E', 'form', 'poll', 'L', 'window', read('auto-pci-cell.js'));
const pkgName = 'auto-pci-cell-ca';
class ListValue {}

// Run the real LuCI view with a small form, DOM and staged UCI store.
async function render(status = {}, rows = [], { readonly = false, restart = () => ({ result: 'ok' }), internet = () => ({ result: 'ok' }), confirm = () => true } = {}) {
	const options = {}, settings = {}, inputs = {}, calls = {}, requests = [], notifications = [];
	let applied = false, poll;
	const uci = {
		load(pkg) { assert.equal(pkg, pkgName); },
		sections(pkg, type) { assert.equal(pkg, pkgName); return type === 'cell' ? rows : []; },
		add(pkg, type) { assert.equal(pkg, pkgName); rows.push({ type }); return rows.length - 1; },
		set(pkg, id, key, value) { assert.equal(pkg, pkgName); rows[id][key] = value; },
		save: async () => {}
	};
	const ui = {
		changes: { apply() { applied = true; } },
		addNotification(_, message, kind) { notifications.push([kind, message.body]); },
		createHandlerFn: (ctx, fn, ...args) => () => fn.apply(ctx, args)
	};
	class DynamicList { async parse() {} }
	const section = {
		tab() {},
		taboption(tab, ...args) { return settings[args[1]] = Object.assign(this.option(...args), { tab }); },
		option(type, name, title, description) {
			return options[name] = {
				section: this, option: name, type, description, choices: [], dependencies: [],
				depends(key, val) { this.dependencies.push(typeof key === 'string' ? { [key]: val } : key); },
				value(key, label) { this.choices.push([key, label]); },
				formvalue: () => inputs[name],
				parse: DynamicList.prototype.parse
			};
		},
		formvalue: (id, name) => rows[id]?.[name] ?? inputs[name],
		cfgsections: () => rows.map((_, n) => n)
	};
	class FormMap {
		constructor(pkg) { assert.equal(pkg, pkgName); this.readonly = readonly; }
		section() { return section; }
		async save(callback) {
			if (inputs.edit) inputs.edit();
			await callback();
			await uci.save();
		}
		async render() {}
	}
	const E = (tag, attrs, body) => ({ tag, attrs, body, dataset: {} });
	const rpc = {
		declare({ object, method }) {
			calls[method] = object;
			return async (...args) => {
				requests.push([method, ...args]);
				if (method === 'restart_search') return restart();
				if (method === 'test_internet') return internet();
				return method === 'ports' ? [] : { running: true, port: 'qmodem', ...status };
			};
		}
	};
	const view = loadView(x => x, rpc, { extend: x => x }, uci, ui, E,
		{ Map: FormMap, DynamicList, ListValue }, { add(callback) { poll = callback; } }, { resolveDefault: x => x }, { confirm });
	const page = await view.render(await view.load());
	const contents = el => Array.isArray(el) ? el.flatMap(contents)
		: el?.tag ? [el, ...contents(el.body)] : [el];
	const box = page.body[1], nodes = contents(box);
	Object.defineProperty(box, 'firstChild', { get: () => box.body[0] });
	box.removeChild = () => box.body.shift();
	box.appendChild = el => box.body.push(el);
	return {
		refresh: async changes => { Object.assign(status, changes); await poll(); },
		get internet() { return contents(box).find(el => el?.tag === 'button' && el.attrs.class.includes('apcca-test-internet')); },
		get start() { return contents(box).find(el => el?.tag === 'button' && el.body === 'Start search'); },
		get summary() { return contents(box).filter(el => typeof el === 'string').join(' '); },
		pills: nodes.filter(el => el?.attrs?.class?.startsWith('apcca-pill ')),
		network: contents(nodes.find(el => el?.attrs?.class?.split(' ').includes('apcca-network')))
			.filter(el => typeof el === 'string' && el).join(' '),
		calls, requests, notifications, styles: page.body[0].body,
		historyId: nodes.find(el => el?.attrs?.id)?.attrs.id,
		heading: nodes.find(el => el?.tag === 'h2')?.body,
		footer: contents(page.body[3]).filter(el => typeof el === 'string').join(' '),
		badgeGroups: nodes.filter(el => el?.attrs?.class === 'apcca-badges')
			.map(el => el.body.filter(Boolean).map(pill => pill.body)),
		button: nodes.find(el => el?.tag === 'button'),
		search: nodes.find(el => el?.tag === 'button' && el.body === 'Search again'),
		text: nodes.filter(el => typeof el === 'string').join(' '),
		applied: () => applied, inputs, options, settings
	};
}

const mainCells = n => Array.from({ length: n }, (_, i) =>
	({ enabled: i ? '1' : '0', pci: String(i + 1), earfcn: '500' }));
const timed = { list: '0', nearby: '525:175:-80' };

test('the CA menu, settings, view, RPC calls and permissions are independent of Auto Pci Cell', async () => {
	const menu = JSON.parse(read('menu.json')), acl = JSON.parse(read('acl.json'));
	const route = 'admin/services/' + pkgName, grant = 'luci-app-' + pkgName;
	assert.deepEqual(Object.keys(menu), [route]);
	const entry = menu[route];
	assert.equal(entry.title, 'Auto Pci Cell with CA');
	assert.equal(entry.order, 62);
	assert.deepEqual(entry.action, { type: 'view', path: pkgName });
	assert.deepEqual(entry.depends, { acl: [grant], uci: { [pkgName]: true } });
	assert.deepEqual(Object.keys(acl), [grant]);
	const page = await render();
	assert.equal(page.heading, entry.title);
	assert.match(page.footer, /LuCI v\d+\.\d+\.\d+\b/);
	assert.deepEqual(page.calls, { status: pkgName, ports: pkgName, test_port: pkgName, clear_history: pkgName, restart_search: pkgName, test_internet: pkgName });
	for (const [access, methods] of [['read', ['status', 'ports', 'test_port']], ['write', ['clear_history', 'restart_search', 'test_internet']]]) {
		const rule = acl[grant][access];
		assert.deepEqual(rule.uci, [pkgName]);
		assert.deepEqual(rule.ubus, { [pkgName]: methods });
	}
});

test('the CA style rules and history element do not target the original view', async () => {
	const page = await render();
	assert.doesNotMatch(page.styles, /\bapc\b/);
	assert.equal(page.historyId, 'apcca-hist');
});

test('when the original app owns the lock the CA page explains how to resume safely', async () => {
	for (const enabled of ['0', '1']) {
		const page = await render({ state: 'peer_lock', enabled, data: 'up' });
		assert.match(page.text, /CA locking paused.*original Auto Pci Cell.*enabled or restoring.*modem polling.*disable.*original.*wait/i);
		assert.doesNotMatch(page.text, /peer_lock|Switching Allowed|not running|AT port|Data working|No service|Unavailable|modem not found/i);
	}
	assert.doesNotMatch((await render({ state: 'locked' })).text, /original Auto Pci Cell/i);
});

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

test('the mobile badge reserves red for confirmed disconnection and never claims PassWall works', async () => {
	for (const [data, label, color] of [
		['up', 'Mobile data reachable', 'ok'], ['failed', 'Verification failed', 'warn'],
		['unknown', 'Verification failed', 'warn'], ['down', 'Disconnected', 'bad']
	]) {
		const page = await render({ state: 'locked', serving: 'lte', data });
		assert.equal(page.pills.find(el => el.body.endsWith(label))?.attrs.class, 'apcca-pill ' + color);
		assert.match(page.text, /mobile link.*PassWall/i);
		assert.doesNotMatch(page.text, /Data working|Data failed|Internet working/);
	}
	for (const status of [{ data: '' }, { running: false, data: 'up' }, { state: 'peer_lock', data: 'up' }])
		assert.doesNotMatch((await render(status)).text, /Mobile data reachable|Verification failed|Disconnected/);
});

test('the mobile test shows the last success separately from a later failed attempt', async () => {
	const old = 1700000000, last = old + 120;
	for (const [data_detail, reason] of [
		['no_web', /curl/i], ['no_tools', /curl.*ping/i], ['no_device', /mobile interface/i],
		['address', /address/i], ['probes', /probe|respond/i]
	]) {
		const page = await render({ state: 'locked', serving: 'lte', data: 'unknown', data_detail,
			data_success_time: String(old), data_test_time: String(last) });
		assert.match(page.text, reason);
		assert.ok(page.text.includes('Last success ' + new Date(old * 1000).toLocaleString()));
		assert.ok(page.text.includes('Last attempt ' + new Date(last * 1000).toLocaleString()));
		assert.doesNotMatch(page.text, /Disconnected/);
	}
	for (const data_success_time of ['0', '-1', '', 'bad', '1e100']) {
		const page = await render({ state: 'locked', serving: 'lte', data: 'up', data_detail: 'no_device', data_success_time });
		assert.doesNotMatch(page.text, /Invalid Date|Last success|mobile interface/i);
	}
});

test('Test internet requires write access and a usable mobile connection with no lock conflict', async () => {
	const base = { state: 'locked', serving: 'lte' };
	for (const state of ['locked', 'monitoring', 'off', 'other_radio', 'no_cells', 'no_list', 'recovery', 'unlisted_lock', 'list_change', 'wrong_cell', 'weak_signal']) {
		const page = await render({ state, serving: state === 'other_radio' ? 'other' : 'lte' });
		assert.equal(page.internet.body, 'Test internet');
		assert.equal(page.internet.attrs.type, 'button');
	}
	for (const state of ['switching', 'peer_lock', 'other_lock', 'lock_unknown', 'lock_conflict', 'modem_mismatch', 'backup_unbound', 'starting', 'no_modem', 'no_answer', 'signal_lost'])
		assert.equal((await render({ ...base, state })).internet, undefined);
	for (const changes of [{ running: false }, { port: '' }, { serving: 'err' }, { serving: 'idle' }, { serving: 'none' }, { ca_search: 'testing' }, { ca_search: 'restoring' }])
		assert.equal((await render({ ...base, ...changes })).internet, undefined);
	assert.equal((await render(base, [], { readonly: true })).internet, undefined);
});

test('an internet test survives stale polls, queues once and resets after a result', async () => {
	let accept;
	const page = await render({ serving: 'lte', state: 'locked', data_test_time: '100' }, [],
		{ internet: () => new Promise(resolve => { accept = resolve; }) });
	const first = page.internet;
	const sent = first.attrs.click({ currentTarget: first });
	assert.equal(first.disabled, true);
	await page.refresh({ data_pending: '0' });
	assert.notEqual(page.internet.attrs.disabled, null);
	await page.internet.attrs.click({ currentTarget: page.internet });
	accept({ result: 'ok' });
	await sent;
	await page.refresh({ data_pending: '0' });
	assert.match(page.summary, /Test queued/);
	await page.refresh({ data_pending: '1' });
	assert.notEqual(page.internet.attrs.disabled, null);
	await page.internet.attrs.click({ currentTarget: page.internet });
	assert.equal(page.requests.filter(([cmd]) => cmd === 'test_internet').length, 1);
	assert.equal(page.applied(), false);
	await page.refresh({ data_pending: '0', data: 'up', data_test_time: '115' });
	assert.equal(page.internet.body, 'Test internet');
	assert.equal(page.internet.attrs.disabled, null);
	assert.match(page.summary, /Mobile data reachable/);
});

test('an internet test recovers from a declined RPC or a network error', async () => {
	for (const internet of [() => ({ result: 'unavailable' }), () => { throw new Error('offline'); }]) {
		const page = await render({ serving: 'lte', state: 'off' }, [], { internet });
		await page.internet.attrs.click({ currentTarget: page.internet });
		assert.equal(page.internet.disabled, false);
		assert.equal(page.notifications[0][0], 'warning');
		assert.match(page.notifications[0][1], /internet test/i);
	}
});

const carriers = [
	{ role: 'PCC', band: '1', pci: '175', earfcn: '400', bandwidth: '15', rsrp: '-85', state: 'active' },
	{ role: 'SCC', band: '3', pci: '115', earfcn: '1650', bandwidth: '20', rsrp: '-91', state: 'active' },
	{ role: 'SCC', band: '8', pci: '175', earfcn: '3600', bandwidth: '10', rsrp: '-95', state: 'active' },
	{ role: 'SCC', band: '20', pci: '0', earfcn: '6300', bandwidth: '5', rsrp: '', state: 'active' }
];
const aggregated = {
	serving: 'lte', pci: '175', earfcn: '400', band: '1', rsrp: '-85',
	ca_state: 'active', ca_count: '3', ca_bandwidth: '45', carriers: carriers.slice(0, 3)
};

const network = {
	...aggregated, mcc: '413', mnc: '01', operator: 'Example Mobile',
	rsrp: '-90', rsrq: '-11', sinr: '16', rssi: '-59'
};

test('an idle monitor shows the last measured signal time without reviving stale readings', async () => {
	const last = 1700000000;
	const page = await render({ ...network, serving: 'idle', enabled: '0', state: 'off', signal_time: String(last), updated: String(last + 3600) });
	assert.ok(page.text.includes('Last signal reading ' + new Date(last * 1000).toLocaleString()));
	assert.doesNotMatch(page.network, /Example Mobile|4G|B1|-90/);
	assert.match(page.network, /Waiting for a fresh reading/);
	assert.doesNotMatch(page.text, /Updated |Invalid Date/);
});

test('protected and conflicting lock states explain why changes are paused', async () => {
	for (const [state, expected] of [
		['lock_conflict', /lock changed.*restart/i],
		['modem_mismatch', /verify.*modem/i],
		['backup_unbound', /bind-backup/],
		['weak_signal', /weak signal/i]
	]) {
		const page = await render({ ...network, state, protect: state == 'weak_signal' ? 'phone' : 'none' });
		assert.match(page.text, expected);
		assert.match(page.text, /Switching Paused/);
	}
});

test('Network displays operator, active bands in primary order and advanced signal readings', async () => {
	const rows = carriers.map((c, i) => ({ ...c, band: ['1', '40', '7', '3'][i] }));
	const { network: summary } = await render({ ...network, ca_count: '4', carriers: [rows[1], rows[0], ...rows.slice(2)] });
	assert.match(summary, /Network 4G\+ \| B1 \+ B40 \/ B7 \/ B3/);
	assert.match(summary, /Operator.*Example Mobile.*413-01/);
	assert.match(summary, /Good/);
	for (const metric of ['RSRP -90 dBm', 'RSRQ -11 dB', 'SINR 12 dB', 'RSSI -59 dBm'])
		assert.ok(summary.includes(metric), summary);
});

test('Network keeps different carriers on B1 and excludes parked, stale and unconfirmed bands', async () => {
	const rows = [...carriers.slice(0, 2), { ...carriers[2], band: '1' }, { ...carriers[3], state: 'inactive' }];
	const live = await render({ ...network, carriers: rows });
	assert.match(live.network, /4G\+ \| B1 \+ B3 \/ B1/);
	assert.doesNotMatch(live.network, /B20/);
	for (const ca_state of ['inactive', 'unavailable', 'waiting']) {
		const { network: summary } = await render({ ...network, operator: '', ca_state, ca_last_count: '4' });
		assert.match(summary, /4G \| B1/);
		assert.match(summary, /Operator.*413-01/);
		assert.doesNotMatch(summary, /4G\+|B3|B8/);
	}
	for (const changes of [{ state: 'switching' }, { serving: 'none' }, { running: false }, { state: 'peer_lock' }, { serving: 'err' }])
		assert.doesNotMatch((await render({ ...network, ...changes })).network, /4G|B1|413|Example|-90/);
});

test('Network gives RSRP a level and hides missing, malformed and out of range readings', async () => {
	for (const [rsrp, rating] of [['-80', 'Excellent'], ['-90', 'Good'], ['-100', 'Fair'], ['-101', 'Weak']])
		assert.ok((await render({ ...network, rsrp })).network.includes(rating));
	const bad = await render({ ...network, rsrp: '-32768', rsrq: '-', sinr: '255', rssi: undefined });
	assert.doesNotMatch(bad.network, /-32768|255|undefined|NaN|Weak|Excellent|[—-] dBm/);
	assert.match((await render({ ...network, sinr: '0' })).network, /SINR -20 dB/);
});

test('5G NSA keeps LTE aggregation and NR measurements separate, SA hides the LTE anchor', async () => {
	const nsa = { ...network, nr_band: '78', nr_rsrp: '-96', nr_sinr: '13', nr_rsrq: '-12' };
	const mixed = await render(nsa);
	assert.match(mixed.network, /5G NSA \| B1 \+ B3 \/ B8.*n78/);
	assert.match(mixed.network, /LTE.*RSRP -90 dBm.*SINR 12 dB.*5G.*RSRP -96 dBm.*SINR 13 dB/);
	const only = await render({ ...nsa, serving: 'other' });
	assert.match(only.network, /5G SA \| n78.*RSRP -96 dBm/);
	assert.doesNotMatch(only.network, /B1|LTE|RSSI|4G|B3|B8|-90/);
});

test('app and CA badges can wrap independently of headings and bandwidth', async () => {
	const page = await render({ ...aggregated, enabled: '1', state: 'locked', data: 'up', ca_target: '4' });
	assert.deepEqual(page.badgeGroups, [
		['ON', 'Locked', 'Last check · Mobile data reachable'],
		['3CA active', 'Minimum 4CA · Below target']
	]);
	assert.match(page.text, /Total active bandwidth 45 MHz/);
});

test('LTE aggregation shows the active count, total and each carrier without adding controls', async () => {
	for (const [count, mhz] of [[2, '35'], [3, '45'], [4, '50']]) {
		const page = await render({ ...aggregated, ca_count: String(count), ca_bandwidth: mhz, carriers: carriers.slice(0, count) }, [carriers[0]]);
		assert.match(page.text, new RegExp('Carrier aggregation.*' + count + 'CA active.*Total active bandwidth ' + mhz + ' MHz'));
		assert.match(page.text, /Primary B1 175 400 15 MHz -85 dBm Active/);
		assert.match(page.text, /Secondary 1 B3 115 1650 20 MHz -91 dBm Active/);
		assert.equal(page.text.match(/Secondary \d/g).length, count - 1);
		assert.equal(page.button, undefined);
	}
});

test('inactive and deconfigured carriers stay visible without inflating the active total', async () => {
	const { text } = await render({
		...aggregated, ca_count: '2', ca_bandwidth: '35',
		carriers: [...carriers.slice(0, 2), { ...carriers[2], state: 'inactive' }, { ...carriers[3], state: 'deconfigured' }]
	});
	assert.match(text, /2CA active.*Total active bandwidth 35 MHz/);
	assert.match(text, /Secondary 2 B8 175 3600 10 MHz -95 dBm Inactive/);
	assert.match(text, /Secondary 3 B20 0 6300 5 MHz - Deconfigured/);
});

test('missing bandwidth never displays a partial total and bare OK shows no active CA', async () => {
	const unknown = await render({ ...aggregated, ca_bandwidth: '', carriers: [...carriers.slice(0, 2), { ...carriers[2], bandwidth: '' }] });
	assert.match(unknown.text, /3CA active.*Total active bandwidth -/);
	assert.match(unknown.text, /Secondary 2 B8 175 3600 - -95 dBm/);
	for (const rows of [[], [carriers[0]]]) {
		const { text } = await render({ serving: 'lte', ca_state: 'inactive', ca_count: String(rows.length), carriers: rows });
		assert.match(text, /Carrier aggregation.*No active CA/);
		assert.doesNotMatch(text, /\dCA active|Secondary 1/);
	}
});

test('aggregation hides obsolete readings when the modem or sample is unavailable', async () => {
	for (const [status, reason] of [
		[{ running: false }, 'Service stopped'], [{ state: 'switching' }, 'Switching'],
		[{ serving: 'none' }, 'No service'], [{ serving: 'other' }, '5G standalone'],
		[{ ca_state: 'waiting' }, 'Waiting'], [{ ca_state: 'unavailable' }, 'Retrying'],
		[{ ca_state: undefined }, 'Waiting for a CA reading']
	]) {
		const { text } = await render({ ...aggregated, ...status });
		assert.match(text, new RegExp('Carrier aggregation.*' + reason));
		assert.doesNotMatch(text, /3CA active|45 MHz|Primary B1|Secondary 1/);
	}
});

test('the General tab defaults to 4CA and preserves Auto, 2CA, 3CA and 4CA preferences', async () => {
	const { options } = await render();
	const target = options.ca_target;
	assert.equal(target.tab, 'general');
	assert.equal(target.type, ListValue);
	assert.equal(target.default, '4');
	assert.equal(target.rmempty, false);
	assert.deepEqual(target.choices, [['0', 'Auto'], ['2', '2CA'], ['3', '3CA'], ['4', '4CA']]);
	assert.match(target.description, /Auto.*minimum.*Start search.*network.*permanent/i);
	assert.match(options.probe.description, /one pass.*interval.*schedule.*interrupt.*internet/i);
});

test('monitoring is opt-in, manual search is the safe default and probe persists as off', async () => {
	const { settings } = await render();
	assert.equal(settings.enabled.default, '0');
	assert.equal(settings.enabled.rmempty, false);
	assert.equal(settings.switch_mode.type, ListValue);
	assert.equal(settings.switch_mode.tab, 'general');
	assert.deepEqual(settings.switch_mode.choices.map(v => v[0]), ['manual', 'auto']);
	assert.equal(settings.switch_mode.default, 'manual');
	assert.equal(settings.switch_mode.rmempty, false);
	assert.match(settings.switch_mode.description, /monitor.*Start search.*automatic/i);
	assert.match(settings.off_action.description, /restor.*WAN.*PassWall/i);
	assert.equal(settings.probe.default, '0');
	assert.equal(settings.probe.rmempty, false);
	assert.deepEqual(settings.probe.dependencies, [{ switch_mode: 'auto' }]);
	for (const name of ['probe_interval', 'probe_timeout', 'ca_observe', 'probe_schedule']) {
		assert.deepEqual(settings[name].dependencies, [{ switch_mode: 'manual' }, { switch_mode: 'auto', probe: '1' }]);
		assert.equal(settings[name].retain, true);
	}
});

test('the applied minimum is compared with live carrier count including bare OK', async () => {
	const selected = { ...aggregated, enabled: '1', ca_target: '3' };
	assert.match((await render(selected)).text, /3CA active Minimum 3CA · Reached/);
	assert.match((await render({ ...selected, ca_count: '4', carriers, ca_bandwidth: '50' })).text, /4CA active Minimum 3CA · Reached/);
	assert.match((await render({ ...selected, ca_target: '4' })).text, /3CA active Minimum 4CA · Below target/);
	assert.match((await render({ ...selected, ca_state: 'inactive', ca_count: '', carriers: [] })).text, /No active CA Minimum 3CA · Below target/);
	for (const status of [
		{ state: 'switching' }, { running: false }, { ca_state: 'waiting' }, { ca_state: 'unavailable' },
		{ serving: 'none' }, { serving: 'other' }, { ca_state: undefined }, { ca_state: 'legacy' },
		{ enabled: '0', ca_state: 'waiting' }
	]) {
		const page = await render({ ...selected, ...status });
		assert.equal(page.badgeGroups[1][1], 'Minimum 3CA');
		assert.doesNotMatch(page.text, /Unavailable|Unknown|3CA active|Below target|Reached/);
	}
});

test('legacy cell flags distinguish a confirmed minimum from missing records without guessing a count', async () => {
	const cells = [
		{ pci: '175', earfcn: '400', state: 'active', ca_met: '0' },
		{ pci: '115', earfcn: '1650', state: 'available', ca_met: '1' }
	];
	const selected = { ...aggregated, enabled: '1', cells, ca_target: '4' };
	assert.match((await render(selected)).text, /Below target.*4CA or more 1 175 400 Active Awaiting reading 2 115 1650 Available Target seen/);
	const off = await render({ ...selected, enabled: '0' });
	assert.match(off.text, /3CA active Minimum 4CA · Locking off/);
	for (const status of [{ enabled: '0' }, { running: false }, { state: 'peer_lock' }, { ca_target: '0' }, { ca_target: undefined }, { ca_target: '5' }])
		assert.doesNotMatch((await render({ ...selected, ...status })).text, /4CA or more|Available means|No record|Target seen/);
});

test('the active primary awaits a reading while unchecked neighbours and old records stay distinct', async () => {
	const cells = [
		{ pci: '175', earfcn: '400', state: 'active', ca_best: '0', ca_result: '' },
		{ pci: '115', earfcn: '1650', state: 'available', ca_best: '0', ca_result: '' },
		{ pci: '33', earfcn: '1500', state: 'available' }
	];
	const page = await render({ ...aggregated, ca_state: 'unavailable', enabled: '1', ca_target: '4', cells });
	assert.match(page.text, /Active Awaiting reading.*Available Not checked yet.*Available No record/);
});

test('the minimum column reports the best observed count for each primary separately from current CA', async () => {
	const cells = ['0', '1', '3', '4', '5'].map((ca_best, i) => ({
		pci: String(i), earfcn: '500', ca_best, ca_result: '', state: 'available'
	}));
	const { text } = await render({ ...aggregated, enabled: '1', cells, ca_target: '4' });
	assert.match(text, /3CA active Minimum 4CA · Below target/);
	assert.match(text, /Available means.*signal.*4CA.*primary.*since boot/i);
	assert.match(text, /4CA or more.*0 500 Available Not checked yet.*1 500 Available Single carrier only.*2 500 Available Best 3CA.*3 500 Available 4CA seen.*4 500 Available 5CA seen/);
	assert.doesNotMatch(text, /Available -|4CA active|5CA active/);
});

test('the minimum column explains the latest cell trial even without a verified carrier count', async () => {
	for (const [ca_result, expected] of [
		['testing', /Checking/], ['failed', /Could not lock/], ['ca_unknown', /CA reading unavailable/],
		['ca_data', /Mobile data unverified/], ['ca_miss', /Target not reached/], ['ok', /Target seen/]
	]) {
		const cells = [{ pci: '115', earfcn: '1650', state: 'available', ca_best: '0', ca_result }];
		const page = await render({ ...aggregated, enabled: '1', ca_target: '4', cells });
		assert.match(page.text, expected);
		assert.doesNotMatch(page.text, /Available -|Not checked yet|4CA active/);
	}
	const cells = [
		{ pci: '115', earfcn: '1650', state: 'available', ca_best: '4', ca_result: 'ca_unknown' },
		{ pci: '175', earfcn: '3600', state: 'available', ca_best: '2', ca_result: 'testing' }
	];
	const page = await render({ ...aggregated, enabled: '1', ca_target: '4', cells });
	assert.match(page.text, /4CA seen.*Last try.*CA reading unavailable.*Best 2CA.*Checking/);
});

test('CA preference is explained in switch history', async () => {
	const history = [{ result: 'ok', reason: 'ca_preferred', from: 'open', to: '1/500', secs: '3', time: '10' }];
	assert.match((await render({ history })).text, /Preferred cell for CA/);
});

const searching = { ...aggregated, enabled: '1', state: 'locked', ca_target: '4', ca_tried: '1' };
const monitoring = { ...aggregated, enabled: '1', state: 'monitoring', switch_mode: 'manual',
	ca_target: '4', ca_search: 'manual', priority: '1', count: '5' };

test('manual mode reports the actual primary and minimum without claiming an automatic lock', async () => {
	const page = await render({ ...monitoring });
	assert.deepEqual(page.badgeGroups[0], ['ON', 'Monitoring']);
	assert.match(page.text, /Switching Manual only/);
	assert.match(page.text, /3CA active Minimum 4CA · Below target/);
	assert.match(page.text, /CA search.*monitor.*current cell/i);
	assert.doesNotMatch(page.text, /Locked|Switching Allowed|Watching for untested|Search again/);
	assert.equal(page.start.attrs.type, 'button');
	assert.match(page.text, /interrupt.*internet.*WAN.*PassWall/i);
	assert.deepEqual(page.requests, [['status'], ['ports']]);
	await page.refresh({ ca_state: 'inactive', ca_count: '1' });
	assert.ok(page.start);
	assert.deepEqual(page.requests.at(-1), ['status']);
});

test('Start search requires current LTE below the target, a candidate and writable manual mode', async () => {
	for (const ca_search of ['manual', 'complete', 'no_candidates', 'met', 'interrupted']) {
		const page = await render({ ...monitoring, ca_search, ca_checked: '2' });
		assert.ok(page.start, ca_search);
		assert.doesNotMatch(page.text, /Watching for untested|Search again/);
	}
	for (const changes of [
		{ state: 'peer_lock' }, { state: 'other_lock' }, { state: 'switching' }, { state: 'lock_conflict' },
		{ ca_search: 'scheduled' }, { ca_search: 'testing' }, { ca_search: 'waiting' }, { ca_search: 'observing' },
		{ ca_search: 'restoring' }, { ca_search: 'protected' }, { ca_state: 'waiting' }, { ca_state: 'unavailable' },
		{ running: false }, { enabled: '0' }, { ca_target: '0' }, { ca_target: '3' }, { ca_target: '2' },
		{ serving: 'other' }, { serving: 'none' }, { port: '' }, { count: '0' }, { count: '1', priority: '1' },
		{ pending: '2' }, { count: '6' }, { count: '2', priority: '3' }, { priority: '' },
		{ ca_state: 'inactive', ca_count: '3' }, { ca_count: '2.5' }
	]) assert.equal((await render({ ...monitoring, ...changes })).start, undefined, JSON.stringify(changes));
	assert.equal((await render(monitoring, [], { readonly: true })).start, undefined);
	assert.ok((await render({ ...monitoring, count: '1', priority: '0' })).start);
	assert.match((await render({ ...monitoring, count: '1' })).text, /add.*another.*cell/i);
	assert.match((await render({ ...monitoring, ca_search: 'waiting', ca_wait: '39' })).text, /Next try in 39 s/);
});

test('a manual search must be explicitly confirmed and cannot repeat during a stale poll', async () => {
	let accepted = false, prompts = [];
	const page = await render({ ...monitoring }, [], { confirm: msg => { prompts.push(msg); return accepted; } });
	await page.start.attrs.click({ currentTarget: page.start });
	assert.match(prompts[0], /interrupt.*WAN.*PassWall/i);
	assert.deepEqual(page.requests, [['status'], ['ports']]);
	accepted = true;
	await page.start.attrs.click({ currentTarget: page.start });
	await page.refresh({});
	assert.match(page.summary, /Search requested/);
	assert.equal(page.start, undefined);
	await page.refresh({ ca_search: 'observing' });
	assert.match(page.summary, /Checking which listed neighbours/i);
	await page.refresh({ ca_search: 'complete' });
	assert.ok(page.start);
	assert.equal(page.requests.filter(([method]) => method === 'restart_search').length, 1);
	assert.equal(page.applied(), false);
	await page.start.attrs.click({ currentTarget: page.start });
	await page.refresh({ ca_search: 'no_candidates' });
	assert.match(page.summary, /No other eligible/);
	assert.ok(page.start);
	const rejected = await render({ ...monitoring }, [], { restart: () => ({ result: 'unavailable' }) });
	await rejected.start.attrs.click({ currentTarget: rejected.start });
	assert.equal(rejected.start.disabled, false);
	assert.equal(rejected.notifications[0][0], 'warning');
});

const retrying = {
	...searching, ca_state: 'unavailable', ca_search: 'unavailable', ca_error: 'timeout',
	ca_last_count: '3', ca_last_time: '1774000000'
};

test('CA retries explain each LTE query failure once without comparing a stale count', async () => {
	for (const [ca_error, reason] of [
		['timeout', /no response.*AT port/i], ['modem', /modem.*busy.*rejected/i],
		['changed', /primary cell changed/i], ['invalid', /invalid or incomplete/i]
	]) {
		const page = await render({ ...retrying, ca_error });
		assert.deepEqual(page.badgeGroups[1], ['Retrying', 'Minimum 4CA']);
		assert.match(page.text, reason);
		assert.ok(page.text.includes('Last confirmed 3CA at ' + new Date(+retrying.ca_last_time * 1000).toLocaleTimeString()));
		assert.doesNotMatch(page.text, /Unknown|Below target|Reached|3CA active|45 MHz|Primary B1|Secondary 1|Waiting for a valid CA|Search again/);
	}
});

test('last confirmed readings are informational for Auto and cannot restart a stopped manual search', async () => {
	const auto = await render({ ...retrying, ca_target: '0', ca_last_count: '1' });
	assert.deepEqual(auto.badgeGroups[1], ['Retrying']);
	assert.match(auto.text, /Last confirmed no active CA at /);
	assert.doesNotMatch(auto.text, /Minimum|CA search|Search again/);
	for (const ca_last_count of ['1', '3', '4']) {
		const page = await render({ ...retrying, ca_last_count, ca_search: 'complete' });
		assert.equal(page.search, undefined);
		assert.doesNotMatch(page.text, /Below target|Reached|Total active bandwidth/);
	}
});

test('CA retry details require usable data and disappear on fresh readings or a change of service', async () => {
	for (const status of [{ ca_last_count: '' }, { ca_last_count: '0' }, { ca_last_time: '' }, { ca_last_time: 'bad' }]) {
		const { text } = await render({ ...retrying, ...status });
		assert.match(text, /Retrying/);
		assert.doesNotMatch(text, /Last confirmed|Invalid Date/);
	}
	for (const status of [{ running: false }, { state: 'switching' }, { serving: 'other' }, { serving: 'none' }, { ca_state: 'active' }])
		assert.doesNotMatch((await render({ ...retrying, ...status })).text, /Retrying|Last confirmed|No response/i);
	for (const ca_error of [undefined, 'legacy', 'constructor']) {
		const { text, badgeGroups } = await render({ ...searching, ca_state: 'unavailable', ca_search: 'unavailable', ca_error });
		assert.deepEqual(badgeGroups[1], ['Retrying', 'Minimum 4CA']);
		assert.match(text, /no usable CA reading/i);
		assert.doesNotMatch(text, /legacy|Last confirmed|Unavailable|Unknown|Waiting for a valid CA|Search again/);
	}
});

test('one-pass progress explains delays, testing and restoring without changing the live badges', async () => {
	for (const [ca_search, expected] of [
		['observing', /checking.*neighbours/i], ['scheduled', /scheduled.*window/i],
		['waiting', /next try in 37 s/i], ['protected', /calls.*SMS/i],
		['testing', /testing primary cell.*115\/1650/i], ['restoring', /restoring.*previous lock/i],
		['disabled', /turn on.*Try better cells/i], ['unavailable', /valid CA reading/i]
	]) {
		const switching = ['testing', 'restoring'].includes(ca_search);
		const page = await render({ ...searching, state: switching ? 'switching' : 'locked', ca_search, ca_next: '115/1650', ca_wait: '37' });
		assert.match(page.text, expected);
		assert.equal(page.search, undefined);
		if (ca_search === 'waiting') {
			assert.match(page.text, /3CA active Minimum 4CA · Below target.*Total active bandwidth 45 MHz.*CA search.*115\/1650.*Alternatives tried 1.*Primary B1/);
		} else {
			assert.doesNotMatch(page.text, /37 s/);
		}
	}
});

test('search progress counts checked primary cells and explains late arrivals', async () => {
	const page = await render({ ...searching, ca_search: 'complete', ca_tried: '3', ca_checked: '4', count: '5' });
	assert.match(page.text, /4 of 5 cells checked.*watching.*untested/i);
	assert.doesNotMatch(page.text, /Pass complete|Alternatives tried/);
	assert.equal(page.options.ca_observe.tab, 'timing');
	assert.equal(page.options.ca_observe.datatype, 'and(uinteger,range(5,120))');
	const done = await render({ ...searching, ca_search: 'complete', ca_checked: '5', count: '5' });
	assert.match(done.text, /Pass complete.*5 of 5 cells checked/i);
	assert.doesNotMatch(done.text, /watching.*untested/i);
});

test('a stopped search can be restarted only below target with an active writable lock', async () => {
	const stopped = { ...searching, ca_search: 'met' };
	const paused = await render({ ...stopped, ca_search: 'paused', ca_target: '2' });
	assert.match(paused.text, /Search paused after upgrade.*No new cell attempts are scheduled/);
	assert.doesNotMatch(paused.text, /Search again/);
	for (const [ca_search, expected] of [
		['met', /stopped.*reached.*earlier/i], ['complete', /complete.*no reachable.*target/i],
		['paused', /paused after upgrade.*Search again/i],
		['no_candidates', /no other eligible.*nearby/i], ['interrupted', /stopped.*lock changed/i]
	]) {
		const page = await render({ ...stopped, ca_search });
		assert.match(page.text, /3CA active Minimum 4CA · Below target/);
		assert.match(page.text, expected);
		assert.match(page.text, /interrupt.*internet/i);
		assert.equal(page.search.attrs.type, 'button');
	}
	assert.ok((await render({ ...stopped, ca_state: 'inactive', ca_count: '', carriers: [] })).search);
	assert.equal((await render(stopped, [], { readonly: true })).search, undefined);
	for (const status of [
		{ ca_target: '3' }, { ca_state: 'unavailable' }, { serving: 'none' }, { state: 'switching' },
		{ state: 'recovery' }, { state: 'other_lock' }, { state: 'peer_lock' }
	]) assert.equal((await render({ ...stopped, ...status })).search, undefined);
	for (const status of [{ ca_target: '0' }, { enabled: '0' }, { running: false }, { state: 'peer_lock' }])
		assert.doesNotMatch((await render({ ...stopped, ...status })).text, /CA search|Search again|Alternatives tried/);
});

test('Search again requests one pass without saving settings and handles declined or failed requests', async () => {
	const stopped = { ...searching, ca_search: 'complete' };
	const page = await render(stopped);
	await page.search.attrs.click({ currentTarget: page.search });
	assert.deepEqual(page.requests, [['status'], ['ports'], ['restart_search']]);
	assert.equal(page.applied(), false);
	assert.equal(page.search.disabled, true);
	assert.match(page.search.textContent, /requested/i);
	for (const restart of [() => ({ result: 'error' }), () => { throw new Error('offline'); }]) {
		const error = await render(stopped, [], { restart });
		await error.search.attrs.click({ currentTarget: error.search });
		assert.equal(error.search.disabled, false);
		assert.equal(error.notifications[0][0], 'warning');
	}
});

test('CA search history distinguishes target, lock, reading and data outcomes', async () => {
	for (const [result, expected] of [
		['ok', /target reached/i], ['failed', /could not lock/i], ['ca_miss', /target not reached/i],
		['ca_unknown', /CA reading unavailable/i], ['ca_data', /mobile data unverified/i]
	]) {
		const history = [{ result, reason: 'ca_probe', from: '1/400', to: '2/500', secs: '3', time: '10' }];
		const { text } = await render({ history });
		assert.match(text, /tested cell for CA/i);
		assert.match(text, expected);
		assert.doesNotMatch(text, /ca_probe|ca_miss|ca_unknown|ca_data/);
	}
});

test('history distinguishes a failed lock from data checks after a switch', async () => {
	for (const [result, expected] of [['data_unknown', /data unverified/i], ['data_failed', /verification failed/i]]) {
		const history = [{ result, reason: 'probe', from: 'open', to: '1/500', secs: '3', time: '10' }];
		const page = await render({ history });
		assert.match(page.text, expected);
		assert.equal(page.pills.find(el => expected.test(el.body))?.attrs.class, 'apcca-pill warn');
	}
});
