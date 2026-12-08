'use strict';
'require view';
'require fs';
'require ui';
'require poll';

function parseSn(text) {
	if (!text) return '';
	var m = text.match(/manucode=([^\r\n]+)/);
	return m ? m[1].trim() : '';
}

function parseVersion(text) {
	if (!text) return '';
	var m = text.match(/version=([^\r\n]+)/);
	return m ? m[1].trim() : '';
}

function fetchStatus() {
	return Promise.all([
		fs.exec_direct('/bin/sh', [ '-c', 'pidof uuplugin 2>/dev/null || true' ]).catch(function() { return ''; }),
		fs.read_direct('/usr/share/uu_h3c/h3c_info').catch(function() { return ''; }),
		fs.read_direct('/var/tmp/uu/uu.conf').catch(function() { return ''; })
	]).then(function(res) {
		var pid = (res[0] || '').trim().split(/\s+/)[0] || '';
		var sn = parseSn(res[1]);
		var ver = parseVersion(res[2]);
		return {
			running: !!pid,
			pid: pid,
			sn: sn,
			version: ver,
			url: 'https://router.uu.163.com/h3c/#/acce?type=h3c&gwSn=' + encodeURIComponent(sn)
		};
	});
}

return view.extend({
	load: function() {
		return fetchStatus();
	},

	handleAction: function(action, btn) {
		btn.disabled = true;
		return fs.exec('/etc/init.d/uuplugin', [ action ]).then(function() {
			return new Promise(function(resolve) { setTimeout(resolve, 1500); });
		}).then(function() {
			return fetchStatus();
		}).then(L.bind(function(st) {
			this.updateStatus(st);
			ui.addNotification(null, E('p', _('操作已执行：') + action), 'info');
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', _('执行失败：') + (err.message || err)), 'error');
		}).finally(function() {
			btn.disabled = false;
		});
	},

	updateStatus: function(st) {
		var badge = document.getElementById('uu-status-badge');
		var meta = document.getElementById('uu-meta');
		if (badge) {
			badge.textContent = st.running ? ('运行中 (PID ' + st.pid + ')') : '已停止';
			badge.style.background = st.running ? '#16a34a' : '#dc2626';
		}
		if (meta) {
			meta.textContent = '机型标识: h3c-bx54' +
				(st.version ? ('  |  插件版本: ' + st.version) : '') +
				(st.sn ? ('  |  SN: ' + st.sn) : '');
		}
	},

	render: function(st) {
		var self = this;

		var btnStart = E('button', {
			'class': 'cbi-button cbi-button-apply',
			'style': 'margin-right:8px;',
			'click': function(ev) { self.handleAction('start', ev.currentTarget); }
		}, '启动');

		var btnRestart = E('button', {
			'class': 'cbi-button cbi-button-action',
			'style': 'margin-right:8px;',
			'click': function(ev) { self.handleAction('restart', ev.currentTarget); }
		}, '重启');

		var btnStop = E('button', {
			'class': 'cbi-button cbi-button-reset',
			'style': 'margin-right:8px;',
			'click': function(ev) { self.handleAction('stop', ev.currentTarget); }
		}, '停止');

		var btnOpen = E('a', {
			'class': 'cbi-button cbi-button-positive',
			'href': st.url,
			'target': '_blank',
			'rel': 'noopener noreferrer'
		}, '新标签页打开原厂 UU 页面');

		var iframe = E('iframe', {
			'id': 'uu-frame',
			'src': st.url,
			'style': 'width:100%;height:720px;border:1px solid rgba(128,128,128,0.25);border-radius:10px;background:#fff;'
		});

		poll.add(function() {
			return fetchStatus().then(function(cur) {
				self.updateStatus(cur);
			});
		}, 5);

		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, '网易 UU 游戏加速（H3C 原厂插件）'),
			E('div', { 'class': 'cbi-section', 'style': 'padding:16px;' }, [
				E('div', { 'style': 'display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:12px;' }, [
					E('div', {}, [
						E('span', {
							'id': 'uu-status-badge',
							'style': 'display:inline-block;padding:3px 10px;border-radius:999px;color:#fff;font-size:12px;font-weight:600;margin-right:10px;background:' + (st.running ? '#16a34a' : '#dc2626')
						}, st.running ? ('运行中 (PID ' + st.pid + ')') : '已停止'),
						E('span', { 'id': 'uu-meta', 'style': 'font-size:13px;opacity:0.85;' },
							'机型标识: h3c-bx54' +
							(st.version ? ('  |  插件版本: ' + st.version) : '') +
							(st.sn ? ('  |  SN: ' + st.sn) : ''))
					]),
					E('div', {}, [ btnStart, btnRestart, btnStop, btnOpen ])
				])
			]),
			E('div', { 'class': 'cbi-section', 'style': 'padding:12px;' }, [
				E('p', { 'style': 'margin:0 0 10px 0;font-size:12px;opacity:0.75;' },
					'下方内嵌为 H3C 原厂网易 UU 加速管理页。如浏览器因安全策略拦截内嵌页访问局域网插件，可点击右上角“新标签页打开原厂 UU 页面”或使用手机端网易 UU App 绑定。'),
				iframe
			])
		]);
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});
