'use strict';
'require view';
'require form';
'require tools.widgets as widgets';

return view.extend({
	render: function() {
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

		return m.render();
	}
});
