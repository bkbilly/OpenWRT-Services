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

function renderStatusBox(raw) {
	if (!raw) {
		return E('div', { 'class': 'cbi-value-description' }, _('No measurement recorded yet. Click "Measure Now" or enable the service.'));
	}
	try {
		var d = JSON.parse(raw);
		return E('table', { 'class': 'table' }, [
			E('tr', { 'class': 'tr table-titles' }, [
				E('th', { 'class': 'th' }, _('Interface')),
				E('th', { 'class': 'th' }, _('Download (Mbit/s)')),
				E('th', { 'class': 'th' }, _('Upload (Mbit/s)')),
				E('th', { 'class': 'th' }, _('Last Updated'))
			]),
			E('tr', { 'class': 'tr' }, [
				E('td', { 'class': 'td' }, d.interface || '-'),
				E('td', { 'class': 'td' }, String(d.download_mbps != null ? d.download_mbps : '-')),
				E('td', { 'class': 'td' }, String(d.upload_mbps != null ? d.upload_mbps : '-')),
				E('td', { 'class': 'td' }, d.timestamp || '-')
			])
		]);
	} catch (e) {
		return E('div', {}, _('Unable to parse status.'));
	}
}

return view.extend({
	load: function() {
		return fs.read('/tmp/openwrt_services_network_speed.json').catch(function() { return ''; });
	},

	render: function(rawStatus) {
		var statusContainer = E('div', {}, renderStatusBox(rawStatus));

		var liveSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Latest Measurement')),
			statusContainer,
			E('div', { 'style': 'margin-top: 10px;' }, [
				E('button', {
					'class': 'btn cbi-button cbi-button-action',
					'click': function(ev) {
						ev.preventDefault();
						return callRunOnce('network_speed').then(function(res) {
							if (res && !res.ok)
								ui.addNotification(null, E('p', res.message));
							return fs.read('/tmp/openwrt_services_network_speed.json').catch(function() { return ''; });
						}).then(function(updated) {
							statusContainer.innerHTML = '';
							statusContainer.appendChild(renderStatusBox(updated));
						});
					}
				}, _('Measure Now'))
			])
		]);

		var m = new form.Map('openwrt_services', _('Network Speed Monitor'),
			_('Samples WAN interface byte counters and publishes real-time upload/download speeds (Mbit/s) via MQTT.'));

		var s = m.section(form.NamedSection, 'network_speed', 'service', _('Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(widgets.DeviceSelect, 'interface', _('Interface'),
			_('Network device to monitor (e.g. wan, eth0, pppoe-wan).'));
		o.noaliases = false;
		o.nobridges = false;
		o.default = 'wan';
		o.rmempty = false;

		o = s.option(form.Value, 'interval', _('Sampling Interval (seconds)'));
		o.datatype = 'and(uinteger,min(1))';
		o.default = '5';
		o.rmempty = false;

		o = s.option(form.Value, 'topic_down', _('Download MQTT Topic'));
		o.default = 'openwrt/speed/download';
		o.rmempty = false;

		o = s.option(form.Value, 'topic_up', _('Upload MQTT Topic'));
		o.default = 'openwrt/speed/upload';
		o.rmempty = false;

		o = s.option(form.Flag, 'retain', _('Retain MQTT Messages'));
		o.rmempty = false;

		return m.render().then(function(formEl) {
			return E('div', {}, [liveSection, formEl]);
		});
	}
});
