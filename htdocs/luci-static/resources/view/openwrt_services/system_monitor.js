'use strict';
'require view';
'require form';
'require fs';
'require rpc';
'require ui';
'require tools.widgets as widgets';

var callRunOnce = rpc.declare({
	object: 'openwrt_services',
	method: 'run_once',
	params: ['service'],
	expect: { '': {} }
});

function renderSystemBox(raw) {
	if (!raw) {
		return E('div', { 'class': 'cbi-value-description' }, _('No snapshot recorded yet. Click "Publish Now" or enable the service.'));
	}
	try {
		var d = JSON.parse(raw);
		return E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('CPU Load (1m)')),
				E('th', { 'class': 'th' }, _('Memory Used')),
				E('th', { 'class': 'th' }, _('Disk Free')),
				E('th', { 'class': 'th' }, _('Uptime (s)')),
				E('th', { 'class': 'th' }, _('Temp (°C)')),
				E('th', { 'class': 'th' }, _('WAN IP')),
				E('th', { 'class': 'th' }, _('DHCP Leases')),
				E('th', { 'class': 'th' }, _('Last Updated'))
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, String(d.cpu_load != null ? d.cpu_load : '-')),
				E('td', { 'class': 'td' }, d.memory_used_pct != null ? d.memory_used_pct + '%' : '-'),
				E('td', { 'class': 'td' }, d.disk_free_pct != null ? d.disk_free_pct + '% (' + d.disk_free_mb + ' MB)' : '-'),
				E('td', { 'class': 'td' }, String(d.uptime_seconds != null ? d.uptime_seconds : '-')),
				E('td', { 'class': 'td' }, d.temperature_c != null ? String(d.temperature_c) : '-'),
				E('td', { 'class': 'td' }, d.wan_ip || '-'),
				E('td', { 'class': 'td' }, String(d.dhcp_leases != null ? d.dhcp_leases : '-')),
				E('td', { 'class': 'td' }, d.timestamp || '-')
			])
		]);
	} catch (e) {
		return E('div', {}, _('Unable to parse status.'));
	}
}

return view.extend({
	load: function() {
		return fs.read('/tmp/openwrt_services_system_monitor.json').catch(function() { return ''; });
	},

	render: function(rawStatus) {
		var statusContainer = E('div', {}, renderSystemBox(rawStatus));

		var liveSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Latest System Snapshot')),
			statusContainer,
			E('div', { 'style': 'margin-top: 10px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						return callRunOnce('system_monitor').then(function(res) {
							if (res && !res.ok)
								ui.addNotification(null, E('p', res.message));
							return fs.read('/tmp/openwrt_services_system_monitor.json').catch(function() { return ''; });
						}).then(function(updated) {
							statusContainer.innerHTML = '';
							statusContainer.appendChild(renderSystemBox(updated));
						});
					}
				}, _('Publish Now'))
			])
		]);

		var m = new form.Map('openwrt_services', _('Router System Monitor'),
			_('Publishes CPU load, memory usage, uptime, temperature, WAN IP, and DHCP lease count to MQTT.'));

		var s = m.section(form.NamedSection, 'system_monitor', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'interval', _('Sampling Interval (seconds)'));
		o.datatype = 'and(uinteger,min(5))';
		o.default = '30';
		o.rmempty = false;

		o = s.option(form.Value, 'topic', _('MQTT Topic'));
		o.default = 'openwrt/system';
		o.rmempty = false;

		o = s.option(widgets.NetworkSelect, 'wan_interface', _('WAN Interface'),
			_('Logical interface used to read the WAN IPv4 address.'));
		o.default = 'wan';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, liveSection]);
		});
	}
});
