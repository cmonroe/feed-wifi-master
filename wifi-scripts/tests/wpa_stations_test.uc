// Host test of the wpa_psk_file that ap.uc writes for wifi-station sections,
// through generate(), with the stub modules in tests/stubs. The code under
// test comes from a patch, so the test needs the ap.uc of a prepared build
// directory. Run make package/wifi-scripts/prepare. Then, from the
// wifi-scripts package directory, with BUILD_DIR set to the absolute path of
// build_dir/target-<arch> of the OpenWrt tree:
//   ucode -L "$PWD/tests/stubs/*.uc" \
//     -L "$BUILD_DIR/wifi-scripts-1.0/src/usr/share/ucode/*.uc" \
//     tests/wpa_stations_test.uc
import * as ap from 'wifi.ap';
import * as common from 'wifi.common';
import { files } from 'fs';
import { opts } from 'uci';

let checks = 0, fails = 0;
function check(cond, what) {
	checks++;
	if (!cond) { fails++; printf("FAIL: %s\n", what); }
}

const PSK_FILE = '/var/run/hostapd-w5g.psk';
const SAE_FILE = '/var/run/hostapd-w5g.sae';
const WILD = '00:00:00:00:00:00';
const HEX = 'ab0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcd';
const L_STROKE = 'ł';

function repeat(s, n) {
	let out = '';
	for (let i = 0; i < n; i++)
		out += s;
	return out;
}

function bss(extra) {
	return { mode: 'ap', ifname: 'w5g', ssid: 'T', encryption: 'psk2', key: 'mainpass1', network: [ 'lan' ], ...extra };
}

function sta(key, macs, vid) {
	return { config: { key, mac: macs ?? [ WILD ], vid } };
}

function file_lines(path) {
	let text = files[path];
	if (text == null)
		return null;
	return length(text) ? split(rtrim(text, '\n'), '\n') : [];
}

function run(config, stas) {
	opts.configs = {};
	common.flush_config();
	delete files[PSK_FILE];
	delete files[SAE_FILE];
	let data = { config: { band: '5g', htmode: 'HE80' }, ap_start_disabled: null };
	let refusal = ap.generate({}, data, config, {}, stas, {});
	return { refusal, psk: file_lines(PSK_FILE), sae: file_lines(SAE_FILE) };
}

const PSK_LINE = /^(vlanid=[0-9]+ )?[0-9a-fA-F:]{17} (.*)$/;

function psk_keys(r) {
	return map(r.psk ?? [], l => match(l, PSK_LINE)?.[2]);
}

let r;
r = run(bss({}), { s1: sta('vlanpass1', null, 100), s2: sta('my') });
check(!r.refusal, "a good and a short key: no refusal");
check(join(',', r.psk) == `vlanid=100 ${WILD} vlanpass1`, "a good and a short key: only the good line");

r = run(bss({}), { s1: sta('my') });
check(!r.refusal, "a short key only: no refusal");
check(r.psk != null && length(r.psk) == 0, "a short key only: an empty psk file");

const kept = [ repeat('a', 8), repeat('a', 63), HEX, uc(HEX), repeat(L_STROKE, 4), 'café au lait' ];
const left_out = [ repeat('a', 7), repeat(L_STROKE, 3), repeat('z', 64), substr(HEX, 0, 63) + 'g', repeat('a', 65), HEX + '0' ];

let stas = {};
for (let i, key in kept)
	stas[`k${i}`] = sta(key);
for (let i, key in left_out)
	stas[`o${i}`] = sta(key);
r = run(bss({}), stas);
check(!r.refusal, "the boundaries: no refusal");
for (let key in kept)
	check(index(psk_keys(r), key) >= 0, `kept: a key of ${length(key)} bytes`);
for (let key in left_out)
	check(index(psk_keys(r), key) < 0, `left out: a key of ${length(key)} bytes`);
check(length(r.psk) == length(kept), "the boundaries: one line for each good key");

r = run(bss({}), { s1: sta('my', [ '02:00:00:00:00:01', '02:00:00:00:00:02' ]), s2: sta('boundpass', [ '02:00:00:00:00:03' ]) });
check(join(',', r.psk) == '02:00:00:00:00:03 boundpass', "a short key with two MACs: no line for either MAC");

r = run(bss({ encryption: 'sae-mixed' }), { s1: sta('my', null, 100) });
check(!r.refusal, "sae-mixed, a short key: no refusal");
check(r.psk != null && length(r.psk) == 0, "sae-mixed, a short key: not in the psk file");
check(index(r.sae, `my|mac=ff:ff:ff:ff:ff:ff|vlanid=100`) >= 0, "sae-mixed, a short key: kept in the SAE file");

// hostapd skips the empty line that the newline at the end makes
r = run(bss({}), { s1: sta('abcdefgh\n') });
check(join(',', psk_keys(r)) == 'abcdefgh', "a key that ends with a newline: kept");

r = run(bss({ encryption: 'sae' }), { s1: sta('my', null, 100) });
check(!r.refusal, "sae, a short key: no refusal");
check(r.psk == null, "sae, a short key: no psk file");
check(index(r.sae, `my|mac=ff:ff:ff:ff:ff:ff|vlanid=100`) >= 0, "sae, a short key: kept in the SAE file");

printf("%s: %d checks, %d failed\n", fails ? 'FAIL' : 'ok', checks, fails);
exit(fails ? 1 : 0);
