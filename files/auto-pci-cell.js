'use strict';
'require view';
'require form';
'require poll';
'require rpc';
'require ui';
'require uci';

var PKG = 'auto-pci-cell-ca';
var VERSION = '0.9.3';
var callStatus = rpc.declare({ object: PKG, method: 'status', expect: {} });
var callPorts = rpc.declare({ object: PKG, method: 'ports', expect: { ports: [] } });
var callTest = rpc.declare({ object: PKG, method: 'test_port', params: [ 'port' ], expect: {} });
var callClear = rpc.declare({ object: PKG, method: 'clear_history', expect: {} });
var callRestartSearch = rpc.declare({ object: PKG, method: 'restart_search', expect: {} });
var callTestInternet = rpc.declare({ object: PKG, method: 'test_internet', expect: {} });

var REPO = 'https://github.com/chathuwa/PCI-Cell-Lock-With-CA';

var CSS = '\
.apcca { --apcca-ok:#16a34a; --apcca-warn:#d97706; --apcca-bad:#dc2626; --apcca-info:#2563eb; --apcca-line:rgba(127,127,127,.28); --apcca-soft:rgba(127,127,127,.08); margin-bottom:1.5em; min-width:0; container:apcca / inline-size; }\
.apcca-head, .apcca-title.apcca-ca { display:flex; flex-wrap:wrap; align-items:center; justify-content:flex-start; gap:.625em 1em; line-height:1.4; margin-bottom:1em; }\
.apcca-head h2 { margin:0; padding:0; border:0; font-size:1.4em; line-height:1.3; }\
.apcca-head > *, .apcca-ca > * { min-width:0; max-width:100%; white-space:normal; overflow-wrap:anywhere; }\
.apcca-badges { display:flex; flex:0 0 auto; flex-wrap:wrap; align-items:center; gap:.5em; }\
.apcca-badges .apcca-pill { flex:0 0 auto; box-sizing:border-box; max-width:100%; white-space:normal; line-height:1.45; text-align:center; }\
.apcca-time { margin-left:auto; opacity:.65; font-size:.85em; }\
.apcca-pill { display:inline-block; padding:.2em .7em; border-radius:999px; font-size:.82em; font-weight:600; color:#fff; background:#6b7280; white-space:nowrap; }\
.apcca-pill.ok { background:var(--apcca-ok); } .apcca-pill.warn { background:var(--apcca-warn); } .apcca-pill.bad { background:var(--apcca-bad); } .apcca-pill.info { background:var(--apcca-info); }\
.apcca-grid { display:grid; grid-template-columns:repeat(auto-fit,minmax(min(100%,220px),1fr)); gap:.75em; margin-bottom:1em; }\
.apcca-card { border:1px solid var(--apcca-line); border-radius:10px; background:var(--apcca-soft); padding:.9em 1em; min-width:0; overflow-wrap:anywhere; }\
.apcca-card h4 { margin:0 0 .5em; padding:0; border:0; background:none; font-size:.78em; font-weight:600; text-transform:uppercase; letter-spacing:.05em; opacity:.7; }\
.apcca-big { font-size:1.45em; font-weight:700; line-height:1.25; font-variant-numeric:tabular-nums; }\
.apcca-sub { margin-top:.3em; font-size:.88em; opacity:.8; font-variant-numeric:tabular-nums; }\
.apcca-network { display:grid; grid-template-columns:minmax(18em, 1fr) minmax(0, 2fr); gap:1em 1.5em; align-items:center; margin-bottom:.75em; }\
.apcca-network .apcca-sub { font-size:.95em; }\
.apcca-internet { grid-column:1/-1; display:flex; align-items:center; flex-wrap:wrap; gap:.5em 1em; padding-top:.75em; border-top:1px solid var(--apcca-line); font-size:.9em; line-height:1.45; }\
.apcca-internet > div { flex:1 1 27em; min-width:0; }\
.apcca-internet .apcca-test-internet { max-width:100%; white-space:normal; }\
.apcca-internet small { display:block; font-size:.95em; opacity:.8; }\
@container apcca (max-width:30em) { .apcca-internet .apcca-test-internet { width:100%; } }\
.apcca-radios { min-width:0; }\
.apcca-radio { display:grid; grid-template-columns:1.45fr repeat(4,1fr); align-items:center; gap:.75em; padding-left:1.5em; border-left:1px solid var(--apcca-line); font-variant-numeric:tabular-nums; }\
.apcca-radio + .apcca-radio { margin-top:1em; }\
.apcca-radio strong { font-size:1.1em; line-height:1.4; }\
.apcca-level { display:flex; align-items:center; gap:.5em; }\
.apcca-bars { display:inline-flex; gap:2px; align-items:flex-end; height:1.2em; color:var(--apcca-ok); }\
.apcca-bars.fair { color:var(--apcca-warn); } .apcca-bars.weak { color:var(--apcca-bad); }\
.apcca-bars span { display:block; width:.32em; border-radius:1px; background:var(--apcca-line); }\
.apcca-bars span.on { background:currentColor; }\
@container apcca (max-width:64em) {\
.apcca-network { grid-template-columns:minmax(0,1fr); }\
.apcca-radio { padding:1em 0 0; border-left:0; border-top:1px solid var(--apcca-line); }\
}\
@container apcca (max-width:39em) {\
.apcca-radio { grid-template-columns:repeat(4,minmax(0,1fr)); }\
.apcca-strength { grid-column:1/-1; display:flex; align-items:center; gap:1em; flex-wrap:wrap; }\
.apcca-strength h4 { margin:0; }\
}\
@container apcca (max-width:28em) { .apcca-radio { grid-template-columns:repeat(2,minmax(0,1fr)); } }\
.apcca-scroll { overflow-x:auto; border:1px solid var(--apcca-line); border-radius:10px; margin-bottom:1em; }\
.apcca table { width:100%; border-collapse:collapse; margin:0; }\
.apcca th, .apcca td { padding:.5em .75em; text-align:left; border-top:1px solid var(--apcca-line); white-space:nowrap; }\
.apcca tr:first-child th { border-top:0; }\
.apcca th { font-size:.78em; text-transform:uppercase; letter-spacing:.04em; opacity:.7; }\
.apcca tr.now td { font-weight:600; background:rgba(37,99,235,.1); }\
.apcca-title { display:flex; align-items:center; justify-content:space-between; font-size:1em; font-weight:600; margin:1em 0 .5em; }\
.apcca-ca-total { margin-left:auto; font-variant-numeric:tabular-nums; }\
.apcca-search { display:flex; flex-wrap:wrap; align-items:center; gap:.5em 1em; margin:0 0 1em; font-size:.9em; line-height:1.45; font-variant-numeric:tabular-nums; }\
.apcca-search > div { flex:1 1 25em; min-width:0; overflow-wrap:anywhere; }\
.apcca-search small { display:block; opacity:.8; }\
@container apcca (max-width:50em) { .apcca-badges { flex-basis:100%; order:1; } }\
@container apcca (max-width:30em) { .apcca-time, .apcca-ca-total { flex-basis:100%; order:2; margin-left:0; } }\
.apcca-foot { text-align:center; font-size:.85em; opacity:.7; margin:1.5em 0 .5em; }\
.apcca-move { padding:0 .6em !important; min-width:0 !important; }\
.apcca-empty { padding:.9em 1em; opacity:.7; }\
.apcca-warn { border:1px solid var(--apcca-warn); border-radius:10px; padding:.7em 1em; margin:0 0 1em; }\
.apcca-note { font-size:.9em; opacity:.8; margin:0 0 1em; }\
.apcca-trial { display:block; margin-top:.25em; font-weight:400; opacity:.85; white-space:normal; }\
@container apcca (max-width:36em) {\
.apcca-cells table, .apcca-cells tbody { display:block; width:100%; }\
.apcca-cells tr { display:grid; grid-template-columns:24% 14% 25% 37%; font-size:min(1em,5cqi); }\
.apcca-cells th, .apcca-cells td { padding:.5em .3em; }\
.apcca-cells th:last-child { display:none; }\
.apcca-cells td:last-child { grid-column:1/-1; border-top:0; padding-top:0; white-space:normal; }\
.apcca-cells td:last-child::before { content:attr(data-label); font-size:.85em; opacity:.8; margin-right:.65em; }\
}\
';

var PHONE_CSS = '@keyframes apcca-amber-pulse{0%,100%{opacity:1;transform:scale(1);box-shadow:0 0 0 0 rgba(234,179,8,0.55)}50%{opacity:0.35;transform:scale(0.86);box-shadow:0 0 0 4px rgba(234,179,8,0)}}@keyframes apcca-rj11-rock{0%,100%{transform:rotate(0deg)}15%{transform:rotate(-3.4deg)}30%{transform:rotate(3.4deg)}45%{transform:rotate(-2.8deg)}60%{transform:rotate(2.8deg)}75%{transform:rotate(-1.5deg)}}@keyframes apcca-rj11-wave-in{0%,100%{opacity:0.18}35%,65%{opacity:1}}@keyframes apcca-rj11-wave-out{0%,20%,100%{opacity:0.1}55%,80%{opacity:0.95}}@keyframes apcca-rj11-key-blink{0%,100%{fill:#8e96a0;r:3.3px}50%{fill:#eab308;r:4.1px}}.apcca-rj11-widget{flex:0 0 auto;display:flex;flex-direction:column;align-items:center;justify-content:center;min-width:118px;user-select:none}.apcca-rj11-svg{width:90px;height:62px;overflow:visible;display:block}.apcca-rj11-phone{transform-origin:90px 85px}.apcca-rj11-base{fill:#393e46;stroke:#8e96a0;stroke-width:2.6;stroke-linejoin:round}.apcca-rj11-plunger{fill:#8e96a0;transition:transform 0.22s ease}.apcca-rj11-key{fill:#8e96a0;transition:fill 0.15s ease}.apcca-rj11-cord{fill:none;stroke:#8e96a0;stroke-width:2.6;stroke-dasharray:4 4.5;stroke-linecap:round}.apcca-rj11-handset{transform-origin:90px 34px;transition:transform 0.24s cubic-bezier(0.34,1.56,0.64,1)}.apcca-rj11-handset-path{fill:#57606a;stroke:#9ca3af;stroke-width:2.6;stroke-linejoin:round;transition:fill 0.2s ease,stroke 0.2s ease}.apcca-rj11-wave{fill:none;stroke:#c58e11;stroke-width:3;stroke-linecap:round;opacity:0;transition:opacity 0.18s ease}.apcca-rj11-widget.st-dialtone .apcca-rj11-handset,.apcca-rj11-widget.st-dialing .apcca-rj11-handset,.apcca-rj11-widget.st-calling .apcca-rj11-handset,.apcca-rj11-widget.st-connected .apcca-rj11-handset{transform:translate(-3px,-11px) rotate(-11deg)}.apcca-rj11-widget.st-dialtone .apcca-rj11-handset-path,.apcca-rj11-widget.st-dialing .apcca-rj11-handset-path,.apcca-rj11-widget.st-calling .apcca-rj11-handset-path,.apcca-rj11-widget.st-connected .apcca-rj11-handset-path{fill:#c58e11;stroke:#cbd5e1}.apcca-rj11-widget.st-dialtone .apcca-rj11-plunger,.apcca-rj11-widget.st-dialing .apcca-rj11-plunger,.apcca-rj11-widget.st-calling .apcca-rj11-plunger,.apcca-rj11-widget.st-connected .apcca-rj11-plunger{transform:translateY(-2.5px)}.apcca-rj11-widget.st-dialing .apcca-rj11-key.k1{animation:apcca-rj11-key-blink 1.2s infinite 0.0s}.apcca-rj11-widget.st-dialing .apcca-rj11-key.k5{animation:apcca-rj11-key-blink 1.2s infinite 0.25s}.apcca-rj11-widget.st-dialing .apcca-rj11-key.k9{animation:apcca-rj11-key-blink 1.2s infinite 0.5s}.apcca-rj11-widget.st-dialing .apcca-rj11-key.k3{animation:apcca-rj11-key-blink 1.2s infinite 0.75s}.apcca-rj11-widget.st-dialing .apcca-rj11-key.k7{animation:apcca-rj11-key-blink 1.2s infinite 1.0s}.apcca-rj11-widget.st-ringing .apcca-rj11-phone{animation:apcca-rj11-rock 0.55s infinite ease-in-out}.apcca-rj11-widget.st-ringing .apcca-rj11-wave.w-inner{animation:apcca-rj11-wave-in 0.9s infinite ease-in-out}.apcca-rj11-widget.st-ringing .apcca-rj11-wave.w-outer{animation:apcca-rj11-wave-out 0.9s infinite ease-in-out}.apcca-rj11-pill{margin-top:4px;display:inline-flex;align-items:center;gap:5px;padding:2px 9px;border-radius:999px;background:rgba(127,127,127,0.12);border:1px solid rgba(127,127,127,0.24);font-size:0.74em;font-weight:600;line-height:1.32;white-space:nowrap}.apcca-rj11-dot{width:6.5px;height:6.5px;border-radius:50%;background:#22c55e;flex-shrink:0}.apcca-rj11-widget.st-off .apcca-rj11-dot{background:#6b7280}.apcca-rj11-widget.st-dialtone .apcca-rj11-dot,.apcca-rj11-widget.st-dialing .apcca-rj11-dot,.apcca-rj11-widget.st-calling .apcca-rj11-dot,.apcca-rj11-widget.st-ringing .apcca-rj11-dot,.apcca-rj11-widget.st-connected .apcca-rj11-dot{background:#eab308;animation:apcca-amber-pulse 1.15s infinite ease-in-out}.apcca-rj11-peer{margin-top:2px;font-size:0.73em;font-weight:600;font-variant-numeric:tabular-nums;font-family:monospace;opacity:0.86;line-height:1.2;max-width:124px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}' +
	'.apcca-card-phone { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:12px; }' +
	'.apcca-card-phone > div:first-child { min-width:0; flex:1 1 6em; }';

var CORD_ONHOOK = 'M 42 50 C 20 66, 20 94, 37 108';
var CORD_OFFHOOK = 'M 38 36 C 17 58, 19 92, 37 108';

var PHONE_LOOK = [
	[ /ring|incoming/, 'st-ringing', _('Ringing') ],
	[ /calling|outgoing|alerting|ringback|progress/, 'st-calling', _('Calling') ],
	[ /dial(ing)?$|digits|dtmf/, 'st-dialing', _('Dialing') ],
	[ /connected|in_?call|talking|answered|sipcall/, 'st-connected', _('In call') ],
	[ /hold|held/, 'st-dialtone', _('On hold') ],
	[ /^idle$/, 'st-idle', _('Idle (on hook)') ],
	[ /^(none|unknown|)$/, 'st-off', _('No phone') ],
	[ /./, 'st-dialtone', _('Off hook') ]
];

function phoneBadge(phone) {
	var p = String(phone || '').toLowerCase(), i, look, keys = [], k = 1, cord, svg;

	for (i = 0; i < PHONE_LOOK.length; i++)
		if (PHONE_LOOK[i][0].test(p)) { look = PHONE_LOOK[i]; break; }

	[ 68, 79, 90, 101 ].forEach(function(y) {
		[ 76, 90, 104 ].forEach(function(x) {
			keys.push('<circle class="apcca-rj11-key k' + (k++) + '" cx="' + x + '" cy="' + y + '" r="3.3"/>');
		});
	});
	cord = /st-(dialtone|dialing|calling|connected)/.test(look[1]) ? CORD_OFFHOOK : CORD_ONHOOK;

	svg = E('div', {});
	svg.innerHTML = '<svg class="apcca-rj11-svg" viewBox="0 0 180 124" aria-hidden="true">' +
		'<path class="apcca-rj11-wave w-inner" d="M 25 46 A 20 20 0 0 1 28 19"/>' +
		'<path class="apcca-rj11-wave w-outer" d="M 17 50 A 28 28 0 0 1 21 12"/>' +
		'<path class="apcca-rj11-wave w-inner" d="M 155 46 A 20 20 0 0 0 152 19"/>' +
		'<path class="apcca-rj11-wave w-outer" d="M 163 50 A 28 28 0 0 0 159 12"/>' +
		'<g class="apcca-rj11-phone">' +
		'<path class="apcca-rj11-cord" d="' + cord + '"/>' +
		'<rect class="apcca-rj11-plunger" x="48" y="45" width="11" height="7" rx="2"/>' +
		'<rect class="apcca-rj11-plunger" x="121" y="45" width="11" height="7" rx="2"/>' +
		'<path class="apcca-rj11-base" d="M 57 50 L 123 50 C 133 50, 139 55, 141 64 L 150 107 C 151 113, 147 117, 140 117 L 40 117 C 33 117, 29 113, 30 107 L 39 64 C 41 55, 47 50, 57 50 Z"/>' +
		keys.join('') +
		'<g class="apcca-rj11-handset">' +
		'<path class="apcca-rj11-handset-path" d="M 34 34 C 34 22, 43 18, 58 18 L 122 18 C 137 18, 146 22, 146 34 L 146 43 C 146 47, 142 49, 135 49 L 119 49 C 113 49, 111 46, 111 40 L 111 33 L 69 33 L 69 40 C 69 46, 67 49, 61 49 L 45 49 C 38 49, 34 47, 34 43 Z"/>' +
		'</g>' +
		'</g>' +
		'</svg>';

	return E('div', { 'class': 'apcca-rj11-widget ' + look[1] }, [
		svg.firstChild,
		E('div', { 'class': 'apcca-rj11-pill' }, [ E('span', { 'class': 'apcca-rj11-dot' }), E('span', {}, look[2]) ])
	]);
}

var PORT_NAMES = { mm: 'ModemManager', '5gmodem': _('5G Modem app'), qmodem: 'QModem' };

var STATES = {
	starting: [ _('Starting'), '' ],
	off: [ _('Off'), '' ],
	no_cells: [ _('No cells set'), 'warn' ],
	no_list: [ _('No list active'), 'warn' ],
	other_lock: [ _('Paused, firmware PCI lock is on'), 'warn' ],
	peer_lock: [ _('CA locking paused'), 'warn' ],
	unlisted_lock: [ _('Existing lock is outside the active list'), 'warn' ],
	lock_unknown: [ _('Cannot verify the 4G lock'), 'warn' ],
	lock_conflict: [ _('Lock changed during trial'), 'warn' ],
	modem_mismatch: [ _('Cannot verify the original modem'), 'warn' ],
	backup_unbound: [ _('Saved lock needs confirmation'), 'warn' ],
	weak_signal: [ _('Weak signal'), 'warn' ],
	other_radio: [ _('5G standalone, waiting for 4G'), 'info' ],
	list_change: [ _('Changing list'), 'warn' ],
	no_modem: [ _('Modem not found'), 'bad' ],
	no_answer: [ _('Waiting for a valid modem reading'), 'warn' ],
	locked: [ _('Locked'), 'ok' ],
	monitoring: [ _('Monitoring'), 'info' ],
	switching: [ _('Switching'), 'warn' ],
	signal_lost: [ _('Signal lost'), 'warn' ],
	wrong_cell: [ _('On another cell'), 'warn' ],
	recovery: [ _('Lock open, all cells lost'), 'bad' ]
};

var DATA_CHECKS = {
	up: [ _('Mobile data reachable'), 'ok' ],
	failed: [ _('Verification failed'), 'warn' ],
	unknown: [ _('Verification failed'), 'warn' ],
	down: [ _('Disconnected'), 'bad' ]
};

var DATA_DETAILS = {
	no_web: _('Ping did not respond. Install curl to enable web checks.'),
	no_tools: _('Install curl or ping to test the mobile link.'),
	no_device: _('No mobile interface was identified. Check the modem connection.'),
	address: _('The modem address is missing or does not match the mobile interface. Check the IP settings.'),
	probes: _('The test endpoints did not respond. Check routing and firewall rules, then retry.')
};

var RESULTS = {
	ok: [ _('Done'), 'ok' ],
	failed: [ _('Failed'), 'bad' ],
	data_failed: [ _('Switched, verification failed'), 'warn' ],
	data_unknown: [ _('Switched, data unverified'), 'warn' ]
};

var CA_RESULTS = {
	ok: [ _('Target reached'), 'ok' ],
	failed: [ _('Could not lock'), 'bad' ],
	ca_miss: [ _('Target not reached'), 'warn' ],
	ca_unknown: [ _('CA reading unavailable'), 'warn' ],
	ca_data: [ _('Mobile data unverified'), 'warn' ]
};

var CA_ERRORS = {
	timeout: _('No response to AT+QCAINFO. If this continues, test the AT port.'),
	modem: _('The modem was busy or rejected AT+QCAINFO.'),
	changed: _('The primary cell changed during the CA check.'),
	invalid: _('The modem returned an invalid or incomplete CA reading.')
};

var CA_SEARCH = {
	manual: _('Monitoring the current cell. No search is running.'),
	observing: _('Checking which listed neighbours are reachable'),
	scheduled: _('Waiting for the scheduled search window'),
	waiting: _('Waiting for the next try'),
	protected: _('Waiting for calls or SMS to finish'),
	testing: _('Testing primary cell'),
	complete: _('Pass complete. No reachable cell met the target'),
	paused: _('Search paused after upgrade. No new cell attempts are scheduled.'),
	interrupted: _('Stopped because the modem lock changed during a trial'),
	no_candidates: _('No other eligible listed cells are nearby'),
	met: _('Stopped after reaching the target'),
	disabled: _('Turn on “Try better cells” under Timing to search.'),
	unavailable: _('Waiting for a valid CA reading or neighbour scan'),
	restoring: _('Restoring the previous lock')
};

var CELL_STATES = {
	active: [ _('Active'), 'ok' ],
	available: [ _('Available'), 'info' ],
	unavailable: [ _('Unavailable'), 'warn' ],
	unknown: [ _('Unknown'), '' ]
};

var CARRIER_STATES = {
	active: [ _('Active'), 'ok' ],
	inactive: [ _('Inactive'), '' ],
	deconfigured: [ _('Deconfigured'), '' ]
};

var REASONS = {
	cell_lost: _('Cell lost'),
	higher_returned: _('Better cell returned'),
	ca_preferred: _('Preferred cell for CA'),
	ca_probe: _('Tested cell for CA'),
	probe: _('Tried better cell'),
	all_cells_lost: _('All cells lost'),
	cell_returned: _('Cell returned'),
	lock_lost: _('Lock was changed')
};

var PROTECT = {
	phone: _('Phone in use'),
	sip: _('SIP call'),
	call: _('SIM call'),
	sms: _('SMS'),
	unknown: _('Cannot read call state')
};

function pill(label, kind) {
	return E('span', { 'class': 'apcca-pill ' + (kind || '') }, label);
}

function card(title, big, sub) {
	return E('div', { 'class': 'apcca-card' }, [
		E('h4', {}, title),
		E('div', { 'class': 'apcca-big' }, big),
		E('div', { 'class': 'apcca-sub' }, sub || ' ')
	]);
}

function table(heads, rows, id) {
	return E('div', { 'class': 'apcca-scroll', 'id': id || null }, E('table', {}, [
		E('tr', {}, heads.map(function(h) { return E('th', {}, h); }))
	].concat(rows)));
}

function renderHead(s) {
	var st = !s.running ? [ _('Service stopped'), 'bad' ] : (STATES[s.state] || [ s.state || '-', '' ]);
	var on = s.enabled == '1';
	var data = s.running && s.state != 'peer_lock' && DATA_CHECKS[s.data];
	var measured = new Date(+s.signal_time * 1000);
	var last = +s.signal_time > 0 && isFinite(measured.getTime()) ?
		_('Last signal reading') + ' ' + measured.toLocaleString() : '';

	return E('div', { 'class': 'apcca-head' }, [
		E('h2', {}, _('Auto Pci Cell with CA')),
		E('div', { 'class': 'apcca-badges' }, [
			pill(on ? _('ON') : _('OFF'), on ? 'ok' : ''),
			pill(st[0], st[1]),
			data ? pill(_('Last check') + ' · ' + data[0], data[1]) : ''
		]),
		E('span', { 'class': 'apcca-time' }, last)
	]);
}

function networkTechnology(s, nr) {
	if (s.serving == 'other')
		return '5G SA' + (nr ? ' | n' + nr : '');

	var primary = s.band, secondary = [];
	if (s.ca_state == 'active' && +s.ca_count > 1) {
		(s.carriers || []).forEach(function(c) {
			if (c.state != 'active' || !/^[1-9]\d*$/.test(c.band))
				return;
			if (c.role == 'PCC')
				primary = c.band;
			else if (c.role == 'SCC')
				secondary.push('B' + c.band);
		});
	}
	// Parallel carriers can share a band. Keep every active EARFCN.
	var bands = /^[1-9]\d*$/.test(primary) ? 'B' + primary : '';
	if (secondary.length && bands)
		bands += ' + ' + secondary.join(' / ');
	if (nr)
		bands += (bands ? ' · ' : '') + 'n' + nr;
	return (nr ? '5G NSA' : (secondary.length ? '4G+' : '4G')) + (bands ? ' | ' + bands : '');
}

function signalNumber(value, min, max) {
	return /^-?\d+$/.test(value) && +value >= min && +value <= max ? +value : null;
}

function signalMetric(label, value, unit) {
	return E('div', {}, [
		E('h4', {}, label),
		E('strong', {}, value == null ? '—' : value + ' ' + unit)
	]);
}

function signalRow(s, nr, dual) {
	var rsrp = signalNumber(nr ? s.nr_rsrp : s.rsrp, -140, -44);
	var rsrq = signalNumber(nr ? s.nr_rsrq : s.rsrq, -20, -3);
	var sinr = nr ? signalNumber(s.nr_sinr, -20, 30) : signalNumber(s.sinr, 0, 25);
	// Quectel QENG encodes LTE SINR on a 0–25 scale. NR already reports dB.
	if (!nr && sinr != null)
		sinr = 2 * sinr - 20;
	var level = rsrp == null ? 0 : rsrp >= -80 ? 4 : rsrp >= -90 ? 3 : rsrp >= -100 ? 2 : 1;
	var ratings = [ '—', _('Weak'), _('Fair'), _('Good'), _('Excellent') ];
	var heading = dual ? (nr ? _('5G signal') : _('LTE signal')) : _('Signal level');
	var fields = [
		E('div', { 'class': 'apcca-strength' }, [
			E('h4', {}, heading),
			E('div', { 'class': 'apcca-level' }, [
				E('span', { 'class': 'apcca-bars' + (level == 1 ? ' weak' : level == 2 ? ' fair' : ''), 'aria-hidden': 'true' },
					[ 1, 2, 3, 4 ].map(function(i) {
						return E('span', { 'class': i <= level ? 'on' : '', 'style': 'height:' + (i * 25) + '%' });
					})),
				E('strong', {}, ratings[level])
			])
		]),
		signalMetric('RSRP', rsrp, 'dBm'),
		signalMetric('RSRQ', rsrq, 'dB'),
		signalMetric('SINR', sinr, 'dB')
	];
	if (!nr)
		fields.push(signalMetric('RSSI', signalNumber(s.rssi, -140, -1), 'dBm'));
	return E('div', { 'class': 'apcca-radio' }, fields);
}

function testInternet(ev, map, status) {
	if (map._apccaTest || status.data_pending == '1')
		return;
	// Polling replaces the button. Keep the request on this view's form
	// until a fresh snapshot shows the queue or a completed test.
	var request = map._apccaTest = { button: ev.currentTarget, before: status.data_test_time, posting: true };
	request.button.disabled = true;
	request.button.textContent = _('Requesting test…');
	return callTestInternet().then(function(reply) {
		if (!reply || reply.result != 'ok')
			throw new Error(_('Wait for a fresh mobile reading and try again.'));
		request.posting = false;
		request.expires = Date.now() + 90000;
		request.button.textContent = _('Test queued');
	}).catch(function(e) {
		map._apccaTest = null;
		if (!request.pending) {
			request.button.disabled = false;
			request.button.textContent = _('Test internet');
		}
		ui.addNotification(null, E('p', {}, _('Could not queue the internet test.') + ' ' + e.message), 'warning');
	});
}

function dataTime(value) {
	var date = new Date(+value * 1000);
	return /^[1-9]\d*$/.test(value) && isFinite(date.getTime()) ? date.toLocaleString() : '';
}

function renderInternet(s, map) {
	if (!s.running)
		return '';
	var canTest = !map.readonly && s.port && (s.serving == 'lte' || s.serving == 'other') &&
		['locked', 'monitoring', 'off', 'other_radio', 'no_cells', 'no_list', 'recovery', 'unlisted_lock', 'list_change', 'wrong_cell', 'weak_signal'].includes(s.state) &&
		s.ca_search != 'testing' && s.ca_search != 'restoring';
	var success = dataTime(s.data_success_time), attempt = dataTime(s.data_test_time);
	var request = map._apccaTest, pending = s.data_pending == '1';
	var button = '', details = [], reason = DATA_DETAILS[s.data_detail];

	if (request) {
		request.pending = pending;
		if (!request.posting && (pending || request.before != s.data_test_time || Date.now() >= request.expires))
			request = map._apccaTest = null;
	}
	if (canTest) {
		button = E('button', {
			'class': 'btn cbi-button apcca-test-internet',
			'type': 'button',
			'disabled': pending || request ? '' : null,
			'click': function(ev) { return testInternet(ev, map, s); }
		}, pending ? _('Test queued') : request ? (request.posting ? _('Requesting test…') : _('Test queued')) : _('Test internet'));
		if (request)
			request.button = button;
	}
	if ((s.data == 'failed' || s.data == 'unknown') && typeof reason == 'string')
		details.push(E('strong', {}, reason));
	if (success)
		details.push(_('Last success') + ' ' + success);
	if (attempt && attempt != success)
		details.push(_('Last attempt') + ' ' + attempt);
	if (!button && !details.length && !DATA_CHECKS[s.data])
		return '';

	return E('div', { 'class': 'apcca-internet' }, [
		E('div', {}, [
			E('div', { 'aria-live': 'polite' }, details.map(function(item, index) {
				return E('span', {}, [ index ? ' · ' : '', item ]);
			})),
			E('small', {}, _('This test checks the mobile link. Check PassWall separately to confirm proxy access.'))
		]),
		button
	]);
}

function renderNetwork(s, map) {
	var live = s.running && s.state != 'switching' && (s.serving == 'lte' || s.serving == 'other');
	var nr = live && /^[1-9]\d{0,2}$/.test(s.nr_band) ? s.nr_band : '';
	var code = /^\d{3}$/.test(s.mcc) && /^\d{2,3}$/.test(s.mnc) ? s.mcc + '-' + s.mnc : '';
	var operator = s.operator && !/[<>]/.test(s.operator) ? s.operator : '';
	var summary = !s.running ? _('Service stopped') : s.state == 'switching' ? _('Switching cells') :
		s.serving == 'none' ? _('No service') : s.serving == 'idle' ? _('Waiting for a fresh reading') : _('Waiting for modem');
	var radios = [];
	if (live) {
		summary = networkTechnology(s, nr);
		if (s.serving == 'lte')
			radios.push(signalRow(s, false, !!nr));
		if (nr || s.serving == 'other')
			radios.push(signalRow(s, true, s.serving == 'lte'));
	}
	return E('div', { 'class': 'apcca-card apcca-network' }, [
		E('div', {}, [
			E('h4', {}, _('Network')),
			E('div', { 'class': 'apcca-big' }, summary),
			live ? E('div', { 'class': 'apcca-sub' }, [
				_('Operator') + ' · ', operator || code || '—', operator && code ? ' (' + code + ')' : ''
			]) : ''
		]),
		E('div', { 'class': 'apcca-radios' }, radios),
		renderInternet(s, map)
	]);
}

function renderCards(s) {
	var isLte = s.serving == 'lte';
	var prio = +s.priority;
	var cell = isLte ? s.pci + ' / ' + s.earfcn : (s.serving == 'other' ? _('Not on 4G') : (s.serving == 'none' ? _('No service') : '-'));
	var protect = PROTECT[s.protect] || (['modem_mismatch', 'lock_conflict', 'backup_unbound', 'other_lock'].includes(s.state) ? STATES[s.state][0] : '');
	var manual = s.switch_mode == 'manual' || s.state == 'monitoring';
	var pending = +s.pending;
	var phone = s.phone == 'none' || !s.phone ? _('Not installed or off') : s.phone;

	return E('div', { 'class': 'apcca-grid' }, [
		card(_('Current cell (PCI / EARFCN)'), cell, isLte ? (s.list && s.list != 'main' && s.list != 'none' ? (s.list_name || _('Timed list')) + ', ' : '') + (prio > 0 ? _('Priority') + ' ' + prio : _('Not on the list')) + (s.band ? ', ' + _('band') + ' ' + s.band : '') : ''),
		E('div', { 'class': 'apcca-card apcca-card-phone' }, [
			E('div', {}, [
				E('h4', {}, _('Switching')),
				E('div', { 'class': 'apcca-big' }, protect ? _('Paused') : (manual ? _('Manual only') : _('Allowed'))),
				E('div', { 'class': 'apcca-sub' }, protect ? protect : (pending > 0 ? _('Waiting to go to priority') + ' ' + pending : _('Phone') + ': ' + phone))
			]),
			phoneBadge(s.phone)
		]),
		card(_('AT port'), PORT_NAMES[s.port] || s.port || '-', (s.port_mode == 'manual' ? _('Manual') : _('Auto')) + (PORT_NAMES[s.port] ? '' : (s.atd ? ', at-daemon' : (s.smstool ? ', sms_tool' : ', ' + _('at-daemon not running')))))
	]);
}

function caTarget(s) {
	return /^[234]$/.test(s.ca_target) ? +s.ca_target : 0;
}

function renderCATarget(s, count) {
	var target = caTarget(s);
	if (!target)
		return '';
	var label = _('Minimum') + ' ' + target + 'CA';
	if (count == null)
		return pill(label);
	label += ' · ';
	if (s.enabled != '1')
		return pill(label + _('Locking off'));
	return count >= target ? pill(label + _('Reached'), 'info') : pill(label + _('Below target'), 'warn');
}

function renderCAError(s, reason) {
	var time = new Date(s.ca_last_time * 1000);
	var last = '';
	if (/^[1-9][0-9]*$/.test(s.ca_last_count) && time.getTime() > 0) {
		var reading = s.ca_last_count == '1' ? _('no active CA') : s.ca_last_count + 'CA';
		last = _('Last confirmed') + ' ' + reading + ' ' + _('at') + ' ' + time.toLocaleTimeString();
	}
	return E('div', { 'class': 'apcca-note' }, [
		E('div', {}, reason),
		last ? E('div', {}, last) : ''
	]);
}

function restartSearch(ev, map, manual, state) {
	var button = ev.currentTarget;
	if (button.disabled || map._apccaSearch)
		return;
	if (manual && !window.confirm(_('Start one search through the listed cells? Each trial can briefly interrupt your WAN connection and PassWall. This can happen several times.')))
		return;
	if (manual)
		map._apccaSearch = { state: state, expires: Date.now() + 90000 };
	button.disabled = true;
	return callRestartSearch().then(function(reply) {
		if (reply.result != 'ok')
			throw new Error(reply.error || _('The service did not accept the request.'));
		button.textContent = _('Search requested');
	}).catch(function(e) {
		map._apccaSearch = null;
		button.disabled = false;
		ui.addNotification(null, E('p', {}, _('Could not start the CA search.') + ' ' + e.message), 'warning');
	});
}

function renderCASearch(s, map, count) {
	var target = caTarget(s), state = s.ca_search, message = CA_SEARCH[state];
	var manual = s.state == 'monitoring' && s.switch_mode != 'auto';
	var automatic = s.state == 'locked' && s.switch_mode != 'manual';
	if (!target || !s.running || s.enabled != '1' || !message || (count == null && state == 'unavailable') ||
	    (!manual && !automatic && state != 'testing' && state != 'restoring'))
		return '';

	var stopped = state == 'complete' || state == 'no_candidates' || state == 'met' || state == 'interrupted' ||
		(manual ? state == 'manual' : state == 'paused');
	var below = count != null && count < target;
	var alternative = /^[1-5]$/.test(s.count) && /^[0-5]$/.test(s.priority) &&
		+s.priority <= +s.count && (+s.count > 1 || +s.priority == 0);
	var validReading = s.ca_state == 'active' ? /^[23]$/.test(s.ca_count) :
		s.ca_state == 'inactive' && (!s.ca_count || s.ca_count == '1');
	var canRestart = stopped && below && !map.readonly &&
		(automatic || (manual && s.serving == 'lte' && s.port && !+s.pending && alternative && validReading));
	// A pass may already have finished by the first poll after the request.
	var request = map._apccaSearch;
	if (request && (!manual || state != request.state || Date.now() >= request.expires))
		map._apccaSearch = null;
	if (state == 'met' && below)
		message = _('Stopped when the target was reached earlier');
	if (manual && stopped && below && !alternative)
		message = _('Add another cell to the active list before starting a search.');
	if (state == 'paused' && canRestart)
		message = _('Search paused after upgrade. Choose Search again to try other cells.');
	if (state == 'waiting' && +s.ca_wait > 0)
		message = _('Next try in') + ' ' + s.ca_wait + ' s';
	if (s.ca_next && !stopped && state != 'restoring')
		message += (state == 'testing' ? ' ' : ' · ' + _('PCI/EARFCN') + ' ') + s.ca_next;
	if (+s.ca_checked > 0 && +s.ca_checked <= +s.count && +s.count <= 5) {
		var watching = automatic && (state == 'complete' || state == 'no_candidates') && +s.ca_checked < +s.count;
		if (watching && state == 'complete')
			message = _('No tested cell met the target');
		message += ' · ' + s.ca_checked + ' ' + _('of') + ' ' + s.count + ' ' + _('cells checked');
		if (watching)
			message += ' · ' + _('Watching for untested cells');
	}
	else if (+s.ca_tried > 0)
		message += ' · ' + _('Alternatives tried') + ' ' + s.ca_tried;

	if (map._apccaSearch)
		message = _('Search requested');
	var warning = manual ? _('A search can briefly interrupt internet access over WAN and PassWall several times.') :
		_('Each try briefly interrupts internet access.');
	return E('div', { 'class': 'apcca-search' }, [
		E('div', {}, [
			E('strong', {}, _('CA search') + ' · '), message,
			canRestart ? E('small', {}, warning) : ''
		]),
		canRestart && !map._apccaSearch ? E('button', {
			'class': 'btn cbi-button', 'type': 'button',
			'click': function(ev) { return restartSearch(ev, map, manual, state); }
		}, manual ? _('Start search') : _('Search again')) : ''
	]);
}

function renderCA(s, map) {
	var label, kind = '', carriers = [], secondary = 0, count = null, error;
	var active = s.ca_state == 'active' && +s.ca_count > 1;

	if (!s.running)
		label = _('Service stopped');
	else if (s.state == 'switching')
		label = _('Switching cells');
	else if (s.serving == 'none')
		label = _('No service');
	else if (s.serving == 'other')
		label = _('5G standalone');
	else if (s.serving == 'lte' && s.ca_state == 'unavailable') {
		error = typeof CA_ERRORS[s.ca_error] == 'string' ? CA_ERRORS[s.ca_error] :
			_('The modem returned no usable CA reading. The app will check again automatically.');
		label = _('Retrying');
		kind = 'warn';
	}
	else if (s.serving == 'lte' && (active || s.ca_state == 'inactive')) {
		count = active ? +s.ca_count : 0;
		label = active ? s.ca_count + 'CA ' + _('active') : _('No active CA');
		kind = active ? 'ok' : '';
		carriers = s.carriers || [];
	}
	else
		label = s.serving == 'lte' ? _('Waiting for a CA reading') : _('Waiting for LTE service');

	var rows = carriers.map(function(c) {
		var primary = c.role == 'PCC';
		var st = CARRIER_STATES[c.state] || [ _('Unknown'), '' ];

		return E('tr', { 'class': primary ? 'now' : '' }, [
			E('td', {}, primary ? _('Primary') : _('Secondary') + ' ' + (++secondary)),
			E('td', {}, c.band ? 'B' + c.band : '-'),
			E('td', {}, c.pci || '-'),
			E('td', {}, c.earfcn || '-'),
			E('td', {}, c.bandwidth ? c.bandwidth + ' MHz' : '-'),
			E('td', {}, c.rsrp ? c.rsrp + ' dBm' : '-'),
			E('td', {}, pill(st[0], st[1]))
		]);
	});

	return E('div', {}, [
		E('div', { 'class': 'apcca-title apcca-ca' }, [
			E('span', {}, _('Carrier aggregation (LTE)')),
			E('div', { 'class': 'apcca-badges' }, [
				pill(label, kind),
				renderCATarget(s, count)
			]),
			rows.length ? E('span', { 'class': 'apcca-ca-total' }, _('Total active bandwidth') + ' ' + (s.ca_bandwidth ? s.ca_bandwidth + ' MHz' : '-')) : ''
		]),
		error ? renderCAError(s, error) : renderCASearch(s, map, count),
		rows.length ? table([ _('Carrier'), _('Band'), 'PCI', 'EARFCN', _('Bandwidth'), 'RSRP', _('Status') ], rows) : ''
	]);
}

function renderCellCA(c, target) {
	var best = /^[0-9]+$/.test(c.ca_best) ? +c.ca_best : null;
	var trial = c.ca_result == 'testing' ? [ _('Checking'), 'info' ] : CA_RESULTS[c.ca_result];
	var seen;

	if (best >= target)
		seen = pill(best + 'CA ' + _('seen'), 'info');
	else if (best > 1)
		seen = _('Best') + ' ' + best + 'CA';
	else if (best == 1)
		seen = _('Single carrier only');
	else if (c.ca_met == '1' || c.ca_result == 'ok')
		seen = pill(_('Target seen'), 'info');

	if (!seen) {
		if (trial)
			return pill(trial[0], trial[1]);
		if (c.state == 'active')
			return _('Awaiting reading');
		return best == null ? _('No record') : _('Not checked yet');
	}
	if (!trial || c.ca_result == 'ok')
		return seen;

	var detail = c.ca_result == 'testing' ? trial[0] : _('Last try') + ' · ' + trial[0];
	return [ seen, E('small', { 'class': 'apcca-trial' }, detail) ];
}

function renderCells(s) {
	var target = s.running && s.enabled == '1' && s.state != 'peer_lock' && caTarget(s);
	var heads = [ _('Priority'), 'PCI', 'EARFCN', _('Status') ];
	if (target)
		heads.push(target + 'CA ' + _('or more'));

	var rows = (s.cells || []).map(function(c, i) {
		var st = CELL_STATES[c.state] || [ c.state, '' ];
		var fields = [
			E('td', {}, String(i + 1)), E('td', {}, c.pci), E('td', {}, c.earfcn), E('td', {}, pill(st[0], st[1]))
		];
		if (target)
			fields.push(E('td', { 'data-label': heads[4] }, renderCellCA(c, target)));
		return E('tr', { 'class': c.state == 'active' ? 'now' : '' }, fields);
	});

	if (!rows.length)
		return E('div', { 'class': 'apcca-scroll' }, E('div', { 'class': 'apcca-empty' }, _('No cells yet. Add them below.')));
	if (!target)
		return table(heads, rows);
	return E('div', { 'class': 'apcca-cells' }, [
		E('div', { 'class': 'apcca-note' }, _('Available means the modem can hear the signal. The app checks for') +
			' ' + target + 'CA ' + _('while the cell is primary. Counts show the best reading since boot.')),
		table(heads, rows)
	]);
}

function cellKey(pci, ear) {
	return +pci + '/' + +ear;
}

// Status describes the active list. Nearby additions always go into the
// main list, including when a different schedule is active.
function mainList() {
	var rows = uci.sections(PKG, 'cell'), have = {};

	rows.forEach(function(c) { have[cellKey(c.pci, c.earfcn)] = true; });
	return { have: have, full: rows.length >= 5 };
}

function addCell(map, pci, ear) {
	// Recheck after LuCI has parsed pending edits. Leave applying to the user.
	return map.save(function() {
		var main = mainList(), sid;
		if (main.full || main.have[cellKey(pci, ear)]) {
			ui.addNotification(null, E('p', {}, main.full ? _('The main list can hold 5 cells.') : _('This cell is already on the main list.')), 'warning');
			return;
		}
		sid = uci.add(PKG, 'cell');
		uci.set(PKG, sid, 'enabled', '1');
		uci.set(PKG, sid, 'pci', pci);
		uci.set(PKG, sid, 'earfcn', ear);
	});
}

function renderNearby(s, map) {
	var main = mainList(), seen = {}, cells = [];

	if (s.serving == 'lte' && s.pci && s.earfcn)
		cells.push({ pci: s.pci, ear: s.earfcn, rsrp: s.rsrp, now: true });
	String(s.nearby || '').split(' ').forEach(function(n) {
		var f = n.split(':');
		if (f.length >= 2)
			cells.push({ pci: f[1], ear: f[0], rsrp: f[2] });
	});
	cells = cells.filter(function(c) {
		if (!/^\d+$/.test(c.pci) || !/^\d+$/.test(c.ear) || +c.pci > 503 || +c.ear > 262143)
			return false;
		var k = cellKey(c.pci, c.ear);
		return seen[k] ? false : (seen[k] = true);
	}).sort(function(a, b) { return (+b.rsrp || -999) - (+a.rsrp || -999); });

	if (!cells.length)
		return E('div', { 'class': 'apcca-scroll' }, E('div', { 'class': 'apcca-empty' }, _('No cells heard yet. The list fills in within a minute.')));
	return table([ 'PCI', 'EARFCN', 'RSRP', '' ], cells.map(function(c) {
		var on = main.have[cellKey(c.pci, c.ear)];

		return E('tr', { 'class': c.now ? 'now' : '' }, [
			E('td', {}, c.pci + (c.now ? ' (' + _('current') + ')' : '')),
			E('td', {}, c.ear),
			E('td', {}, /^-\d/.test(c.rsrp || '') ? c.rsrp + ' dBm' : '-'),
			E('td', {}, on ? _('On main list') : E('button', {
				'class': 'btn cbi-button cbi-button-add',
				'disabled': main.full || map.readonly ? '' : null,
				'title': main.full ? _('The main list can hold 5 cells.') : null,
				'click': ui.createHandlerFn(this, addCell, map, c.pci, c.ear)
			}, _('Add to main list')))
		]);
	}));
}

function renderHistory(s) {
	var rows = (s.history || []).slice().reverse().map(function(h) {
		var result = (h.reason == 'ca_probe' ? CA_RESULTS : RESULTS)[h.result] || [ h.result || '-', 'warn' ];
		return E('tr', {}, [
			E('td', {}, new Date(h.time * 1000).toLocaleString()),
			E('td', {}, h.from),
			E('td', {}, h.to),
			E('td', {}, REASONS[h.reason] || h.reason),
			E('td', {}, h.secs + ' s'),
			E('td', {}, pill(result[0], result[1]))
		]);
	});

	if (!rows.length)
		return E('div', { 'class': 'apcca-scroll', 'id': 'apcca-hist' }, E('div', { 'class': 'apcca-empty' }, _('No switches since the last restart.')));
	return table([ _('Time'), _('From'), _('To'), _('Reason'), _('Took'), _('Result') ], rows, 'apcca-hist');
}

function clearHistory(ev) {
	ev.target.disabled = true;
	return callClear().then(function() {
		var t = document.getElementById('apcca-hist');
		if (t)
			t.replaceWith(renderHistory({}));
	}).catch(function(e) {
		ui.addNotification(null, E('p', {}, _('Could not clear the list') + ': ' + e.message), 'warning');
	}).finally(function() {
		ev.target.disabled = false;
	});
}

function renderAll(s, map) {
	var content = [ renderHead(s) ];
	var paused = s.state == 'peer_lock';

	if (paused)
		content.push(E('p', { 'class': 'apcca-warn' }, _('The original Auto Pci Cell is enabled or restoring its lock. Modem polling and lock changes are paused. Disable the original app under Services → Auto Pci Cell first and wait for it to finish restoring the lock.')));
	else {
		if (s.state == 'other_lock')
			content.push(E('p', { 'class': 'apcca-warn' }, _('Auto Pci Cell with CA pauses lock changes while the firmware’s PCI lock is on.')));
		if (s.state == 'lock_conflict')
			content.push(E('p', { 'class': 'apcca-warn' }, _('The modem lock changed during a trial. The app left the new lock in place. Check it before restarting the service to resume switching.')));
		if (s.state == 'modem_mismatch')
			content.push(E('p', { 'class': 'apcca-warn' }, _('The saved lock is protected. Reconnect the original modem and check its AT port.')));
		if (s.state == 'backup_unbound')
			content.push(E('p', { 'class': 'apcca-warn' }, _('An older backup has no modem identity. Only after confirming that it belongs to this modem, run /usr/sbin/auto-pci-ca bind-backup on the router.')));
		content.push(renderNetwork(s, map), renderCards(s), renderCA(s, map));
	}

	content.push(E('div', { 'class': 'apcca-title' }, _('Cells')), renderCells(s));
	if (!paused)
		content.push(
			E('div', { 'class': 'apcca-title' }, _('Cells the modem can hear')),
			E('div', { 'class': 'apcca-note' }, _('Adding a cell saves this form. Use Save & Apply to activate the changes.')),
			renderNearby(s, map)
		);

	content.push(
		E('div', { 'class': 'apcca-title' }, [
			E('span', {}, _('Recent switches')),
			(s.history || []).length ? E('button', { 'class': 'btn cbi-button', 'click': clearHistory }, _('Clear')) : ''
		]),
		renderHistory(s)
	);
	return content;
}

return view.extend({
	load: function() {
		return Promise.all([
			L.resolveDefault(callStatus(), {}),
			L.resolveDefault(callPorts(), []),
			uci.load(PKG)
		]);
	},

	render: function(data) {
		var box;
		var ports = data[1];
		var m, s, o;

		m = new form.Map(PKG, null,
			_('Monitor your current cell and LTE carrier aggregation. Switching changes only the 4G lock and can briefly interrupt WAN and PassWall.'));

		s = m.section(form.NamedSection, 'main', 'settings', _('Settings'));
		s.tab('general', _('General'));
		s.tab('timing', _('Timing'));

		o = s.taboption('general', form.Flag, 'enabled', _('Turn on'),
			_('Keep monitoring the current cell and carrier count even when this page is closed.'));
		o.default = '0';
		o.rmempty = false;

		o = s.taboption('general', form.ListValue, 'switch_mode', _('Switching mode'),
			_('Manual mode monitors the current cell and changes cells only when you choose Start search. Automatic mode manages locks and can switch cells on signal loss.'));
		o.value('manual', _('Manual search only'));
		o.value('auto', _('Automatic cell management'));
		o.default = 'manual';
		o.rmempty = false;

		o = s.taboption('general', form.ListValue, 'off_action', _('When turned off'),
			_('If the app saved a lock, restoring or clearing it may briefly interrupt WAN and PassWall. Choose Keep the current lock to avoid a change.'));
		o.value('restore', _('Put back the lock from before the app started'));
		o.value('keep', _('Keep the current lock'));
		o.value('clear', _('Remove the 4G lock'));

		o = s.taboption('general', form.ListValue, 'ca_target', _('LTE carrier aggregation target'),
			_('Auto sets no minimum. Select 2CA, 3CA or 4CA and apply settings to use Start search in manual mode when below target. The network controls carrier activation. The app cannot force permanent CA.'));
		o.value('0', _('Auto'));
		o.value('2', '2CA');
		o.value('3', '3CA');
		o.value('4', '4CA');
		o.default = '4';
		o.rmempty = false;

		o = s.taboption('general', form.ListValue, 'at_port_mode', _('AT port'));
		o.value('auto', _('Automatic'));
		o.value('manual', _('Manual'));

		o = s.taboption('general', form.ListValue, 'manual_at_port', _('Manual port'));
		ports.forEach(function(p) { o.value(p, PORT_NAMES[p] || p); });
		if (!ports.length)
			o.value('/dev/ttyUSB2');
		o.depends('at_port_mode', 'manual');

		o = s.taboption('general', form.Button, '_test', _('Test the port'),
			_('Only reads from the modem. It does not change the lock.'));
		o.inputtitle = _('Test');
		o.onclick = function(ev, sid) {
			var mode = this.section.getUIElement(sid, 'at_port_mode');
			var man = this.section.getUIElement(sid, 'manual_at_port');
			var port = (mode && mode.getValue() == 'manual' && man) ? man.getValue() : (box.dataset.port || '/dev/ttyUSB2');

			return callTest(port).then(function(r) {
				if (r.ok)
					ui.addNotification(null, E('p', {}, port + ': ' + _('works') + (r.model ? ', ' + r.model : '') + (r.lock ? ', ' + _('4G lock') + ' ' + r.lock : '')), 'info');
				else
					ui.addNotification(null, E('p', {}, port + ': ' + (r.error || _('no answer'))), 'warning');
			});
		};

		function num(tab, name, title, desc, lo, hi, def) {
			var v = s.taboption(tab, form.Value, name, title, desc);

			v.datatype = 'and(uinteger,range(' + lo + ',' + hi + '))';
			v.placeholder = String(def);
			v.rmempty = true;
			return v;
		}

		num('timing', 'interval', _('Check every (s)'), null, 1, 60, 5);
		o = num('timing', 'lost_secs', _('Signal gone for (s) before moving'), null, 3, 300, 10);
		o.retain = true;
		o.depends('switch_mode', 'auto');
		o = s.taboption('timing', form.Value, 'min_rsrp', _('Treat as lost below RSRP (dBm)'));
		o.datatype = 'and(integer,range(-140,-44))';
		o.placeholder = '-125';
		num('timing', 'verify_timeout', _('Wait for a new cell (s)'), null, 5, 120, 20);
		num('timing', 'retry_delay', _('Wait before retrying a failed cell (s)'), _('Doubles after each failure, up to 15 minutes.'), 10, 900, 60);
		num('timing', 'neighbour_interval', _('Read neighbour list every (s)'), null, 5, 600, 30);
		o = s.taboption('timing', form.Flag, 'probe', _('Try better cells'),
			_('Automatic mode can try higher priority cells. With a CA target it makes one pass using the interval and schedule below, including untested cells that become reachable later. Each try briefly interrupts internet access and can disrupt PassWall.'));
		o.default = '0';
		o.rmempty = false;
		o.depends('switch_mode', 'auto');

		function trialTiming(option) {
			// A manual pass uses these options even when automatic probing is off.
			option.depends('switch_mode', 'manual');
			option.depends({ switch_mode: 'auto', probe: '1' });
			option.retain = true;
		}

		trialTiming(num('timing', 'probe_interval', _('Time between cell trials (s)'), null, 60, 3600, 300));
		trialTiming(num('timing', 'probe_timeout', _('Wait for a trial cell to connect (s)'), null, 5, 120, 12));
		trialTiming(num('timing', 'ca_observe', _('CA observation time (s)'),
			_('After connecting, wait this long for the CA target and working data. Leave blank to use the trial connection timeout.'), 5, 120, 12));
		o = s.taboption('timing', form.Flag, 'probe_schedule', _('Only try at set times'),
			_('A requested search waits for the scheduled hours. In automatic mode, signal-loss recovery can still switch cells outside these hours.'));
		trialTiming(o);
		o = s.taboption('timing', form.Value, 'probe_from', _('Start trying at'));
		o.placeholder = '01:00';
		o.retain = true;
		o.rmempty = false;
		o.depends('probe_schedule', '1');
		o.validate = hhmm;
		o = s.taboption('timing', form.Value, 'probe_to', _('Stop trying at'));
		o.placeholder = '06:00';
		o.retain = true;
		o.rmempty = false;
		o.depends('probe_schedule', '1');
		o.validate = hhmm;
		num('timing', 'call_grace', _('Wait after a call ends (s)'), null, 0, 120, 5);
		num('timing', 'sms_hold', _('Wait after a new SMS (s)'), null, 0, 120, 20);

		s = m.section(form.NamedSection, 'main', 'settings', _('Main list switch'));
		o = s.option(form.Flag, 'main_list', _('Use the main priority list'),
			_('Used whenever no timed list covers the current time. When off and no timed list is active, the app leaves the lock as it is.'));
		o.default = '1';
		o.rmempty = false;

		s = m.section(form.GridSection, 'cell', _('Main priority list'),
			_('Add up to 5 cells. A search prefers primary cells that met the minimum since boot on the same AT port, PCI and EARFCN. List order breaks ties. Use the arrows or drag rows to change the order.'));
		s.anonymous = true;
		s.addremove = true;
		s.sortable = true;
		s.nodescriptions = true;
		s.renderRowActions = function(section_id) {
			var td = form.GridSection.prototype.renderRowActions.call(this, section_id);
			var div = td.querySelector('div') || td;
			var list = this.cfgsections(), i = list.indexOf(section_id), self = this;
			var move = function(d) {
				return function() {
					uci.move(PKG, section_id, list[i + d], d > 0);
					return self.map.save(null, true);
				};
			};

			div.insertBefore(E('button', { 'class': 'btn cbi-button apcca-move', 'title': _('Move up'), 'disabled': i == 0 ? '' : null, 'click': ui.createHandlerFn(this, move(-1)) }, '\u25b2'), div.firstChild);
			div.insertBefore(E('button', { 'class': 'btn cbi-button apcca-move', 'title': _('Move down'), 'disabled': i == list.length - 1 ? '' : null, 'click': ui.createHandlerFn(this, move(1)) }, '\u25bc'), div.children[1]);
			return td;
		};
		s.handleAdd = function(ev) {
			if (this.cfgsections().length >= 5) {
				ui.addNotification(null, E('p', {}, _('The list can hold 5 cells.')), 'warning');
				return Promise.resolve();
			}
			return form.GridSection.prototype.handleAdd.apply(this, arguments);
		};

		o = s.option(form.Flag, 'enabled', _('Use'));
		o.default = '1';
		o.editable = true;
		o.rmempty = false;

		function pair(section_id, name, value) {
			var sec = this.section, list = sec.cfgsections(), i, a, b;
			var pci = name == 'pci' ? value : sec.formvalue(section_id, 'pci');
			var ear = name == 'earfcn' ? value : sec.formvalue(section_id, 'earfcn');

			for (i = 0; i < list.length; i++) {
				if (list[i] == section_id)
					continue;
				a = sec.formvalue(list[i], 'pci') || uci.get(PKG, list[i], 'pci');
				b = sec.formvalue(list[i], 'earfcn') || uci.get(PKG, list[i], 'earfcn');
				if (a && b && pci && ear && cellKey(a, b) == cellKey(pci, ear))
					return _('This cell is already on the list');
			}
			return true;
		}

		o = s.option(form.Value, 'pci', 'PCI');
		o.datatype = 'and(uinteger,range(0,503))';
		o.rmempty = false;
		o.modalonly = false;
		o.editable = true;
		o.validate = function(id, v) { return pair.call(this, id, 'pci', v); };

		o = s.option(form.Value, 'earfcn', 'EARFCN');
		o.datatype = 'and(uinteger,range(0,262143))';
		o.rmempty = false;
		o.modalonly = false;
		o.editable = true;
		o.validate = function(id, v) { return pair.call(this, id, 'earfcn', v); };

		s = m.section(form.TypedSection, 'schedule', _('Timed priority lists'),
			_('Each list applies between its start and end time, using the router clock. If two overlap, the higher one wins. Outside these times the main list is used. Going to a new list waits for calls and SMS to finish.'));
		s.anonymous = true;
		s.addremove = true;

		o = s.option(form.Flag, 'enabled', _('Use this list'));
		o.default = '1';
		o.rmempty = false;
		o = s.option(form.Value, 'name', _('Name'));
		o.placeholder = _('Night');
		o.datatype = 'maxlength(24)';
		function hhmm(id, v) {
			if (!/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(v || ''))
				return _('Use 24 hour time, like 18:30');
			if ((this.option == 'to' || this.option == 'probe_to') &&
			    v == this.section.formvalue(id, this.option == 'to' ? 'from' : 'probe_from'))
				return _('Start and end times must be different.');
			return true;
		}
		o = s.option(form.Value, 'from', _('Start time'));
		o.placeholder = '18:00';
		o.rmempty = false;
		o.validate = hhmm;
		o = s.option(form.Value, 'to', _('End time'));
		o.placeholder = '08:00';
		o.rmempty = false;
		o.validate = hhmm;
		o = s.option(form.DynamicList, 'cell', _('Cells, first choice on top'),
			_('Write each as PCI,EARFCN, like 175,400. Up to 5.'));
		o.placeholder = '175,400';
		o.validate = function(id, v) {
			var r = /^([0-9]{1,3}),([0-9]{1,6})$/.exec(v || '');
			if (!v)
				return true;
			if (!r || +r[1] > 503 || +r[2] > 262143)
				return _('Write it as PCI,EARFCN, like 175,400');
			return true;
		};
		// DynamicList validates the text being typed. Also check the whole
		// list on save, including previously added items.
		o.parse = function(id) {
			var cells = this.formvalue(id) || [], seen = {}, i, pair, key, error;
			if (cells.length > 5)
				return Promise.reject(new TypeError(_('A timed list can hold 5 cells.')));
			for (i = 0; i < cells.length; i++) {
				error = this.validate(id, cells[i]);
				if (error !== true)
					return Promise.reject(new TypeError(error));
				pair = cells[i].split(',');
				key = cellKey(pair[0], pair[1]);
				if (seen[key])
					return Promise.reject(new TypeError(_('This timed list contains a duplicate cell.')));
				seen[key] = true;
			}
			return form.DynamicList.prototype.parse.call(this, id);
		};

		return m.render().then(function(node) {
			box = E('div', { 'class': 'apcca' }, renderAll(data[0], m));
			box.dataset.port = data[0].port || '';
			poll.add(function() {
				return L.resolveDefault(callStatus(), {}).then(function(st) {
					box.dataset.port = st.port || '';
					while (box.firstChild)
						box.removeChild(box.firstChild);
					renderAll(st, m).forEach(function(n) { box.appendChild(n); });
				});
			}, 5);
			return E('div', {}, [ E('style', {}, CSS + PHONE_CSS), box, node,
				E('div', { 'class': 'apcca-foot' }, [
					E('a', { 'href': REPO, 'target': '_blank', 'rel': 'noopener' }, _('Auto Pci Cell with CA on GitHub')),
					' · LuCI v' + VERSION
				]) ]);
		});
	}
});
