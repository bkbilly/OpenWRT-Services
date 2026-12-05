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

function renderWifiTable(raw) {
	if (!raw) {
		return E('div', { 'class': 'cbi-value-description' }, _('No scan recorded yet. Click "Scan Now" or enable the service.'));
	}
	try {
		var d = JSON.parse(raw);
		var clients = d.clients || [];
		var rows = clients.map(function(c) {
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, c.hostname || '-'),
				E('td', { 'class': 'td' }, c.ip || '-'),
				E('td', { 'class': 'td' }, c.mac || '-'),
				E('td', { 'class': 'td' }, c.ssid || '-'),
				E('td', { 'class': 'td' }, c.interface || '-'),
				E('td', { 'class': 'td' }, c.channel || '-'),
				E('td', { 'class': 'td' }, c.rssi != null ? c.rssi + ' dBm' : '-')
			]);
		});

		return E('div', {}, [
			E('div', { 'class': 'cbi-value-description', 'style': 'margin-bottom: 6px;' },
				_('Last scan: %s — %d connected client(s)').format(d.timestamp || '-', d.count || 0)),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Hostname')),
					E('th', { 'class': 'th' }, _('IP Address')),
					E('th', { 'class': 'th' }, _('MAC')),
					E('th', { 'class': 'th' }, _('SSID')),
					E('th', { 'class': 'th' }, _('Interface')),
					E('th', { 'class': 'th' }, _('Channel')),
					E('th', { 'class': 'th' }, _('Signal'))
				])
			].concat(rows))
		]);
	} catch (e) {
		return E('div', {}, _('Unable to parse status.'));
	}
}

return view.extend({
	load: function() {
		return fs.read('/tmp/openwrt_services_wifi_monitor.json').catch(function() { return ''; });
	},

	render: function(rawStatus) {
		var statusContainer = E('div', {}, renderWifiTable(rawStatus));

		var liveSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Connected Wi-Fi Clients')),
			statusContainer,
			E('div', { 'style': 'margin-top: 10px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						return callRunOnce('wifi_monitor').then(function(res) {
							if (res && !res.ok)
								ui.addNotification(null, E('p', res.message));
							return fs.read('/tmp/openwrt_services_wifi_monitor.json').catch(function() { return ''; });
						}).then(function(updated) {
							statusContainer.innerHTML = '';
							statusContainer.appendChild(renderWifiTable(updated));
						});
					}
				}, _('Scan Now'))
			])
		]);

		var m = new form.Map('openwrt_services', _('Wi-Fi Client Monitor'),
			_('Scans connected Wi-Fi clients via iwinfo and publishes client count, SSID, channel, and RSSI to MQTT.'));

		var s = m.section(form.NamedSection, 'wifi_monitor', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'interval', _('Scan Interval (seconds)'));
		o.datatype = 'and(uinteger,min(5))';
		o.default = '30';
		o.rmempty = false;

		o = s.option(form.Value, 'topic', _('MQTT Topic'));
		o.default = 'openwrt/wifi';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, liveSection]);
		});
	}
});
