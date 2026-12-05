'use strict';
'require view';
'require form';
'require fs';
'require rpc';
'require ui';

var callRunOnce = rpc.declare({
	object: 'openwrt_services',
	method: 'run_once',
	params: ['service'],
	expect: { '': {} }
});

function formatBytes(bytes) {
	if (bytes == null) return '-';
	if (bytes < 1024) return bytes + ' B';
	if (bytes < 1048576) return (bytes / 1024).toFixed(1) + ' KB';
	if (bytes < 1073741824) return (bytes / 1048576).toFixed(1) + ' MB';
	return (bytes / 1073741824).toFixed(2) + ' GB';
}

function renderVpnTable(raw) {
	if (!raw) {
		return E('div', { 'class': 'cbi-value-description' }, _('No scan recorded yet. Click "Scan Now" or enable the service.'));
	}
	try {
		var d = JSON.parse(raw);
		var peers = d.peers || [];
		var rows = peers.map(function(p) {
			var age = p.handshake_age_s >= 0 ? p.handshake_age_s + 's ago' : _('Never');
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, p.interface || '-'),
				E('td', { 'class': 'td' }, p.peer || '-'),
				E('td', { 'class': 'td' }, p.endpoint || '-'),
				E('td', { 'class': 'td' }, age),
				E('td', { 'class': 'td' }, formatBytes(p.rx_bytes) + ' / ' + formatBytes(p.tx_bytes)),
				E('td', { 'class': 'td' }, E('span', {
					'class': p.connected ? 'label success' : 'label'
				}, p.connected ? _('Connected') : _('Idle')))
			]);
		});

		return E('div', {}, [
			E('div', { 'class': 'cbi-value-description', 'style': 'margin-bottom: 6px;' },
				_('Last scan: %s — %d / %d peer(s) connected').format(d.timestamp || '-', d.connected || 0, d.total || 0)),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Interface')),
					E('th', { 'class': 'th' }, _('Peer')),
					E('th', { 'class': 'th' }, _('Endpoint')),
					E('th', { 'class': 'th' }, _('Last Handshake')),
					E('th', { 'class': 'th' }, _('RX / TX')),
					E('th', { 'class': 'th' }, _('Status'))
				])
			].concat(rows))
		]);
	} catch (e) {
		return E('div', {}, _('Unable to parse status.'));
	}
}

return view.extend({
	load: function() {
		return fs.read('/tmp/openwrt_services_vpn_monitor.json').catch(function() { return ''; });
	},

	render: function(rawStatus) {
		var statusContainer = E('div', {}, renderVpnTable(rawStatus));

		var liveSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('WireGuard Peers')),
			statusContainer,
			E('div', { 'style': 'margin-top: 10px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						return callRunOnce('vpn_monitor').then(function(res) {
							if (res && !res.ok)
								ui.addNotification(null, E('p', res.message));
							return fs.read('/tmp/openwrt_services_vpn_monitor.json').catch(function() { return ''; });
						}).then(function(updated) {
							statusContainer.innerHTML = '';
							statusContainer.appendChild(renderVpnTable(updated));
						});
					}
				}, _('Scan Now'))
			])
		]);

		var m = new form.Map('openwrt_services', _('WireGuard / VPN Monitor'),
			_('Monitors WireGuard tunnel peers, handshake times, and traffic counters, publishing status to MQTT.'));

		var s = m.section(form.NamedSection, 'vpn_monitor', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'interval', _('Scan Interval (seconds)'));
		o.datatype = 'and(uinteger,min(5))';
		o.default = '30';
		o.rmempty = false;

		o = s.option(form.Value, 'topic', _('MQTT Topic'));
		o.default = 'openwrt/vpn';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, liveSection]);
		});
	}
});
