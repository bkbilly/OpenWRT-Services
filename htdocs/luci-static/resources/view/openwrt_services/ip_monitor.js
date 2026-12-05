'use strict';
'require view';
'require form';

return view.extend({
	render: function() {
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

		o = s.option(form.Value, 'topic', _('Base MQTT Topic'),
			_('Payloads are published to <topic>/<ip_with_underscores>.'));
		o.default = 'openwrt/presence';
		o.rmempty = false;

		o = s.option(form.DynamicList, 'target_ip', _('Target IP Addresses'),
			_('IPv4 addresses to monitor for presence.'));
		o.datatype = 'ip4addr';

		return m.render();
	}
});
