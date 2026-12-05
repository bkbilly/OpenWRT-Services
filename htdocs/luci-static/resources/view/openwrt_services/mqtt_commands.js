'use strict';
'require view';
'require form';
'require uci';
'require fs';
'require tools.widgets as widgets';

return view.extend({
	load: function() {
		return Promise.all([
			uci.load('wireless').catch(function() { return null; }),
			uci.load('network').catch(function() { return null; }),
			uci.load('firewall').catch(function() { return null; }),
			fs.read('/tmp/openwrt_services_commands.log').catch(function() { return ''; })
		]);
	},

	render: function(data) {
		var cmdLog = (data[3] || '').trim();
		var logLines = cmdLog ? cmdLog.split('\n').slice(-30).join('\n') : _('No commands executed yet.');

		var m = new form.Map('openwrt_services', _('MQTT Two-Way Commands'),
			_('Subscribes to MQTT command topics so Home Assistant or MQTT clients can trigger allowlisted router actions and toggle switches.'));

		var s = m.section(form.NamedSection, 'mqtt_commands', 'service', _('General Settings'));
		s.anonymous = true;

		var o = s.option(form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.option(form.Value, 'topic_prefix', _('Command Topic Prefix'));
		o.default = 'openwrt/command';
		o.rmempty = false;

		o = s.option(form.Value, 'state_prefix', _('State Topic Prefix'));
		o.default = 'openwrt/state';
		o.rmempty = false;

		var sb = m.section(form.NamedSection, 'mqtt_commands', 'service', _('Allowed Buttons (One-Shot Actions)'));
		sb.anonymous = true;

		sb.option(form.Flag, 'allow_reboot', _('Reboot Router')).rmempty = false;
		sb.option(form.Flag, 'allow_wan_restart', _('Restart WAN')).rmempty = false;

		var oWan = sb.option(widgets.NetworkSelect, 'wan_interface', _('WAN Interface'));
		oWan.default = 'wan';
		oWan.depends('allow_wan_restart', '1');

		sb.option(form.Flag, 'allow_wifi_reload', _('Reload Wi-Fi')).rmempty = false;
		sb.option(form.Flag, 'allow_scan_now', _('Scan Monitors Now')).rmempty = false;

		var ss = m.section(form.NamedSection, 'mqtt_commands', 'service', _('Exposed Switches (On / Off)'));
		ss.anonymous = true;

		ss.option(form.Flag, 'allow_leds', _('Router LEDs (Night Mode)')).rmempty = false;

		var oWifiIface = ss.option(form.MultiValue, 'wifi_iface', _('Wi-Fi SSIDs / Interfaces'));
		oWifiIface.optional = true;
		uci.sections('wireless', 'wifi-iface', function(sec) {
			var label = (sec.ssid ? sec.ssid + ' ' : '') + '(' + sec['.name'] + (sec.mode ? ', ' + sec.mode : '') + ')';
			oWifiIface.value(sec['.name'], label);
		});

		var oWifiRadio = ss.option(form.MultiValue, 'wifi_radio', _('Wi-Fi Radios'));
		oWifiRadio.optional = true;
		uci.sections('wireless', 'wifi-device', function(sec) {
			var label = sec['.name'] + (sec.band ? ' (' + sec.band + ')' : '');
			oWifiRadio.value(sec['.name'], label);
		});

		var oWg = ss.option(form.MultiValue, 'wireguard_iface', _('WireGuard Interfaces'));
		oWg.optional = true;
		uci.sections('network', 'interface', function(sec) {
			if (sec.proto === 'wireguard') {
				oWg.value(sec['.name'], sec['.name']);
			}
		});

		var oFwRule = ss.option(form.MultiValue, 'firewall_rule', _('Firewall Rules'));
		oFwRule.optional = true;
		uci.sections('firewall', 'rule', function(sec) {
			var label = (sec.name || sec['.name']) + (sec.src ? ' [' + sec.src + ']' : '');
			oFwRule.value(sec['.name'], label);
		});

		var oPortFwd = ss.option(form.MultiValue, 'port_forward', _('Port Forwards'));
		oPortFwd.optional = true;
		uci.sections('firewall', 'redirect', function(sec) {
			var portInfo = sec.src_dport ? ' (' + sec.src_dport + (sec.dest_port ? ' → ' + sec.dest_port : '') + ')' : '';
			var label = (sec.name || sec['.name']) + portInfo;
			oPortFwd.value(sec['.name'], label);
		});

		var logSection = E('div', { 'class': 'cbi-section' }, [
			E('h3', {}, _('Recent Executed Commands')),
			E('textarea', {
				'class': 'cbi-input-textarea',
				'style': 'width: 100%; font-family: monospace;',
				'rows': 10,
				'readonly': 'readonly'
			}, logLines)
		]);

		return m.render().then(function(formEl) {
			return E('div', {}, [formEl, logSection]);
		});
	}
});
