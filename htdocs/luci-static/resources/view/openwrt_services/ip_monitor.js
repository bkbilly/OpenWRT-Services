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

function renderIpTable(raw) {
	if (!raw) {
		return E('div', { 'class': 'cbi-value-description' }, _('No scan recorded yet. Click "Scan Now" or enable the service.'));
	}
	try {
		var d = JSON.parse(raw);
		var devices = d.devices || [];
		var rows = devices.map(function(dev) {
			var online = dev.status === 'online';
			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, dev.ip || '-'),
				E('td', { 'class': 'td' }, dev.hostname || '-'),
				E('td', { 'class': 'td' }, dev.mac || '-'),
				E('td', { 'class': 'td' }, dev.arp_status || '-'),
				E('td', { 'class': 'td' }, E('span', {
					'class': online ? 'label success' : 'label important'
				}, online ? _('Online') : _('Offline')))
			]);
		});

		return E('div', {}, [
			E('div', { 'class': 'cbi-value-description', 'style': 'margin-bottom: 6px;' },
				_('Last scan: %s').format(d.timestamp || '-')),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('IP Address')),
					E('th', { 'class': 'th' }, _('Hostname')),
					E('th', { 'class': 'th' }, _('MAC')),
					E('th', { 'class': 'th' }, _('ARP State')),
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
		return fs.read('/tmp/openwrt_services_ip_monitor.json').catch(function() { return ''; });
	},

	render: function(rawStatus) {
		var statusContainer = E('div', {}, renderIpTable(rawStatus));

		var liveSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Monitored Devices Status')),
			statusContainer,
			E('div', { 'style': 'margin-top: 10px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						return callRunOnce('ip_monitor').then(function(res) {
							if (res && !res.ok)
								ui.addNotification(null, E('p', res.message));
							return fs.read('/tmp/openwrt_services_ip_monitor.json').catch(function() { return ''; });
						}).then(function(updated) {
							statusContainer.innerHTML = '';
							statusContainer.appendChild(renderIpTable(updated));
						});
					}
				}, _('Scan Now'))
			])
		]);

		var m = new form.Map('openwrt_services', _('IP Presence Monitor'),
			_('Tracks device presence by querying the ARP/neighbor table and publishes JSON payloads via MQTT.'));

		var s = m.section(form.NamedSection, 'ip_monitor', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'interval', _('Scan Interval (seconds)'));
		o.datatype = 'and(uinteger,min(1))';
		o.default = '10';
		o.rmempty = false;

		o = s.option(form.Value, 'debounce_time', _('Offline Debounce Time (seconds)'),
			_('How long a device that was online must remain unreachable before being marked offline. Set to 0 to disable.'));
		o.datatype = 'uinteger';
		o.default = '0';
		o.rmempty = false;

		o = s.option(form.Value, 'topic', _('Base MQTT Topic'),
			_('Payloads are published to <topic>/<ip_with_underscores>.'));
		o.default = 'openwrt/presence';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		o = s.option(form.DynamicList, 'target_ip', _('Target IP Addresses'),
			_('IPv4 addresses to monitor for presence.'));
		o.datatype = 'ip4addr';

		o = s.option(form.Value, 'home_latitude', _('Home Latitude (optional)'),
			_('Optional Home zone latitude. When both latitude and longitude are set, online devices include coordinates so they appear in Home Assistant zones.'));
		o.datatype = 'float';
		o.optional = true;

		o = s.option(form.Value, 'home_longitude', _('Home Longitude (optional)'),
			_('Optional Home zone longitude. Leave empty to omit coordinates.'));
		o.datatype = 'float';
		o.optional = true;

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, liveSection]);
		});
	}
});
