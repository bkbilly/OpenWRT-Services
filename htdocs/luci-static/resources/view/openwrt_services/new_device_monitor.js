'use strict';
'require view';
'require form';
'require fs';
'require ui';
'require uci';

return view.extend({
	load: function() {
		return uci.load('openwrt_services').then(function() {
			var knownFile = uci.get('openwrt_services', 'new_device_monitor', 'known_devices_file') ||
				'/etc/new_device_monitor/known_devices.txt';
			var logFile = uci.get('openwrt_services', 'new_device_monitor', 'log_file') ||
				'/var/log/new_device_monitor.log';

			return Promise.all([
				fs.read(knownFile).catch(function() { return ''; }),
				fs.read(logFile).catch(function() { return ''; }),
				knownFile
			]);
		});
	},

	render: function(data) {
		var knownDevices = (data[0] || '').trim();
		var logContent = (data[1] || '').trim();
		var knownFile = data[2];

		var logLines = logContent ? logContent.split('\n').slice(-50).join('\n') : _('No log entries yet.');

		var m = new form.Map('openwrt_services', _('New Device Monitor'),
			_('Detects new devices joining the network via DHCP leases and the ARP neighbor table, publishing JSON notifications via MQTT.'));

		var s = m.section(form.NamedSection, 'new_device_monitor', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'arp_scan_interval', _('ARP Scan Interval (seconds)'));
		o.datatype = 'and(uinteger,min(5))';
		o.default = '60';
		o.rmempty = false;

		o = s.option(form.Value, 'topic', _('MQTT Topic'));
		o.default = 'openwrt/network/new_device';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		o = s.option(form.Value, 'known_devices_file', _('Known Devices File'));
		o.default = '/etc/new_device_monitor/known_devices.txt';
		o.rmempty = false;

		o = s.option(form.Value, 'log_file', _('Log File'));
		o.default = '/var/log/new_device_monitor.log';
		o.rmempty = false;

		var extraSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Known Devices')),
			E('div', { 'class': 'cbi-section-descr' },
				_('MAC addresses currently recorded in %s.').format(knownFile)),
			E('textarea', {
				'class': 'cbi-input-textarea',
				'style': 'width: 100%; font-family: monospace;',
				'rows': 6,
				'readonly': 'readonly'
			}, knownDevices || _('No known devices recorded yet.')),
			E('div', { 'style': 'margin-top: 8px; margin-bottom: 16px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-reset',
					'click': function() {
						return fs.write(knownFile, '').then(function() {
							ui.addNotification(null, E('p', _('Known devices list cleared.')));
							window.location.reload();
						}).catch(function(err) {
							ui.addNotification(null, E('p', _('Failed to clear known devices: %s').format(err.message)));
						});
					}
				}, _('Clear Known Devices'))
			]),
			E('h3', {}, _('Recent Log (last 50 lines)')),
			E('textarea', {
				'class': 'cbi-input-textarea',
				'style': 'width: 100%; font-family: monospace;',
				'rows': 12,
				'readonly': 'readonly'
			}, logLines)
		]);

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, extraSection]);
		});
	}
});
