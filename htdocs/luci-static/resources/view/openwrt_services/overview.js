'use strict';
'require view';
'require form';
'require rpc';
'require uci';
'require ui';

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

var SERVICES = [
	{ id: 'network_speed', label: _('Network Speed') },
	{ id: 'ip_monitor', label: _('IP Presence Monitor') },
	{ id: 'new_device_monitor', label: _('New Device Monitor') }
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

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('openwrt_services'),
			callServiceList()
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
			].concat(statusRows))
		]);

		var m = new form.Map('openwrt_services', _('OpenWrt Services — MQTT Configuration'),
			_('Shared MQTT broker settings used by all OpenWrt Services.'));

		var s = m.section(form.NamedSection, 'mqtt', 'mqtt', _('MQTT Broker'));
		s.anonymous = true;

		var o = s.option(form.Value, 'host', _('Broker Host / IP'));
		o.datatype = 'host';
		o.default = '192.168.1.1';
		o.rmempty = false;

		o = s.option(form.Value, 'port', _('Broker Port'));
		o.datatype = 'port';
		o.default = '1883';
		o.rmempty = false;

		o = s.option(form.Value, 'username', _('Username'));
		o.optional = true;

		o = s.option(form.Value, 'password', _('Password'));
		o.password = true;
		o.optional = true;

		return m.render().then(function(formEl) {
			return E('div', {}, [statusTable, formEl]);
		});
	}
});
