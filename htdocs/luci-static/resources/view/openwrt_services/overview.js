'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';
'require fs';

var callServiceList = rpc.declare({
	object: 'service',
	method: 'list',
	params: ['name'],
	expect: { '': {} }
});

var callInitAction = rpc.declare({
	object: 'luci',
	method: 'setInitAction',
	params: ['name', 'action'],
	expect: { result: false }
});

var callTestMqtt = rpc.declare({
	object: 'openwrt_services',
	method: 'test_mqtt',
	params: ['host', 'port', 'username', 'password'],
	expect: { '': {} }
});

var SERVICES = [
	{ id: 'network_speed', label: _('Network Speed') },
	{ id: 'ip_monitor', label: _('IP Presence Monitor') },
	{ id: 'new_device_monitor', label: _('New Device Monitor') },
	{ id: 'system_monitor', label: _('System Monitor') },
	{ id: 'wifi_monitor', label: _('Wi-Fi Clients') },
	{ id: 'vpn_monitor', label: _('VPN / WireGuard') },
	{ id: 'mqtt_commands', label: _('MQTT Commands') }
];

function isServiceRunning(serviceData, name) {
	try {
		var instances = serviceData[name].instances;
		for (var key in instances) {
			if (instances[key].running)
				return true;
		}
	} catch (e) {}
	return false;
}

function renderMqttLastStatus(raw) {
	var text = (raw || '').trim();
	if (!text) {
		return E('span', { 'class': 'label' }, _('No publish recorded yet'));
	}
	var parts = text.split('|');
	var state = parts[0];
	var ts = parts[1] || '';
	var topic = parts[2] || '';
	var err = parts[3] || '';

	if (state === 'ok') {
		return E('span', {}, [
			E('span', { 'class': 'label success' }, _('Connected')),
			' ',
			E('span', {}, _('%s — %s').format(ts, topic))
		]);
	}
	return E('span', {}, [
		E('span', { 'class': 'label important' }, _('Failed')),
		' ',
		E('span', {}, _('%s — %s (%s)').format(ts, topic, err || _('unknown error')))
	]);
}

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('openwrt_services'),
			callServiceList(),
			fs.read('/tmp/openwrt_services_mqtt_status').catch(function() { return ''; })
		]);
	},

	handleAction: function(serviceName, action) {
		return callInitAction(serviceName, action).then(function() {
			window.location.reload();
		}).catch(function(err) {
			ui.addNotification(null, E('p', _('Failed to %s %s: %s').format(action, serviceName, err.message)));
		});
	},

	render: function(data) {
		var serviceData = data[1] || {};
		var mqttStatusRaw = data[2] || '';
		var self = this;

		var statusRows = SERVICES.map(function(svc) {
			var enabled = uci.get('openwrt_services', svc.id, 'enabled') === '1';
			var running = isServiceRunning(serviceData, svc.id);

			var badge = running
				? E('span', { 'class': 'label success' }, _('Running'))
				: E('span', { 'class': 'label' }, _('Stopped'));

			var enabledText = enabled ? _('Enabled') : _('Disabled');

			return E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, svc.label),
				E('td', { 'class': 'td' }, enabledText),
				E('td', { 'class': 'td' }, badge),
				E('td', { 'class': 'td' }, [
					E('button', {
						'class': 'btn cbi-button cbi-button-apply',
						'click': function() { return self.handleAction(svc.id, 'restart'); }
					}, _('Restart')),
					' ',
					E('button', {
						'class': 'btn cbi-button cbi-button-reset',
						'click': function() { return self.handleAction(svc.id, 'stop'); }
					}, _('Stop'))
				])
			]);
		});

		var statusTable = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Service Status')),
			E('div', { 'class': 'cbi-section-descr' },
				_('Enable or disable individual services on their respective tabs, then click Save & Apply.')),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr table-titles' }, [
					E('th', { 'class': 'th' }, _('Service')),
					E('th', { 'class': 'th' }, _('Config')),
					E('th', { 'class': 'th' }, _('Status')),
					E('th', { 'class': 'th' }, _('Actions'))
				])
			].concat(statusRows)),
			E('div', { 'style': 'margin-top: 12px;' }, [
				E('strong', {}, _('Last MQTT Publish: ')),
				renderMqttLastStatus(mqttStatusRaw)
			])
		]);

		var m = new form.Map('openwrt_services', _('OpenWrt Services — MQTT & Home Assistant'),
			_('Shared MQTT broker and Home Assistant discovery settings used by all OpenWrt Services.'));

		var s = m.section(form.NamedSection, 'mqtt', 'mqtt', _('MQTT Broker'));
		s.anonymous = true;

		var oHost = s.option(form.Value, 'host', _('Broker Host / IP'));
		oHost.datatype = 'host';
		oHost.default = '192.168.1.1';
		oHost.rmempty = false;

		var oPort = s.option(form.Value, 'port', _('Broker Port'));
		oPort.datatype = 'port';
		oPort.default = '1883';
		oPort.rmempty = false;

		var oUser = s.option(form.Value, 'username', _('Username'));
		oUser.optional = true;

		var oPass = s.option(form.Value, 'password', _('Password'));
		oPass.password = true;
		oPass.optional = true;

		var oHa = s.option(form.Flag, 'ha_discovery', _('Home Assistant Discovery'),
			_('Automatically publish retained MQTT discovery configs for enabled services on startup.'));
		oHa.rmempty = false;

		var oPrefix = s.option(form.Value, 'ha_prefix', _('Discovery Prefix'));
		oPrefix.default = 'homeassistant';
		oPrefix.depends('ha_discovery', '1');

		var oDevName = s.option(form.Value, 'device_name', _('Device Name (optional)'),
			_('Name shown in Home Assistant (defaults to router hostname).'));
		oDevName.optional = true;
		oDevName.depends('ha_discovery', '1');

		var testResultBox = E('div', { 'style': 'margin-top: 10px;' });

		var testSection = E('div', { 'class': 'cbi-section' }, [
			E('button', {
				'class': 'btn cbi-button cbi-button-action',
				'click': function(ev) {
					ev.preventDefault();
					var host = oHost.formvalue('mqtt') || uci.get('openwrt_services', 'mqtt', 'host') || '';
					var port = oPort.formvalue('mqtt') || uci.get('openwrt_services', 'mqtt', 'port') || '1883';
					var user = oUser.formvalue('mqtt');
					var pass = oPass.formvalue('mqtt');
					if (user === undefined) user = uci.get('openwrt_services', 'mqtt', 'username') || '';
					if (pass === undefined) pass = uci.get('openwrt_services', 'mqtt', 'password') || '';

					testResultBox.innerHTML = '';
					testResultBox.appendChild(E('span', { 'class': 'spinning' }, _('Testing MQTT connection...')));

					return callTestMqtt(host, port, user, pass).then(function(res) {
						testResultBox.innerHTML = '';
						var ok = res && res.ok;
						testResultBox.appendChild(E('div', {
							'class': ok ? 'alert-message success' : 'alert-message warning'
						}, (res && res.message) ? res.message : _('No response from rpcd.')));
					}).catch(function(err) {
						testResultBox.innerHTML = '';
						testResultBox.appendChild(E('div', { 'class': 'alert-message warning' },
							_('Test failed: %s').format(err.message)));
					});
				}
			}, _('Test MQTT Connection')),
			testResultBox
		]);

		return m.render().then(function(formEl) {
			return E('div', {}, [statusTable, formEl, testSection]);
		});
	}
});
